#!/usr/bin/env bash
#
# Run the Autobahn TestSuite WebSocket conformance run against the demo host's
# echo server on :8081. Linux, macOS, WSL, and Windows under Git Bash.
#
# The Autobahn TestSuite (https://github.com/crossbario/autobahn-testsuite) is
# the canonical RFC 6455 conformance suite; its "fuzzingclient" drives ~500
# cases against a WebSocket ECHO server. We run it from the official Docker
# image (the native wstest is legacy Python 2), so the only prerequisite is
# Docker.
#
# WHY THIS REPOSITORY IS THE RIGHT HOME FOR IT
#
# Autobahn speaks WebSocket over an HTTP/1.1 Upgrade handshake, which is
# exactly what this stack does. The HTTP/2 sibling also runs Autobahn, but it
# cannot drive RFC 8441 with it — Autobahn does not speak WebSocket-over-HTTP/2
# — so there the suite is pointed at a plain-TCP tunnel behind an HTTP/1.1
# handshake, and what it certifies is the framing layer alone. Here the whole
# path is the real one: handshake, framing, permessage-deflate, close.
#
# The two stacks are also not the same code. Hermod carries three separate
# WebSocket implementations — HTTP1/WebSocket (24 files, ~12k lines, with its
# own WebSocketFrame and WebSocketPerMessageDeflate), HTTP2/WebSocket (~860
# lines), and an HTTP3/WebSocket that is a byte-identical copy of the HTTP/2
# one. Until this script existed, Autobahn's 517/517 certified the smallest of
# the three and the largest was covered by nothing.
#
# The demo host has served the target all along: Demo/Program.cs brings up a
# WebSocket echo server on :8081 with the comment "the Autobahn fuzzingclient
# target". It was simply never driven.
#
# Usage:
#   tests/autobahn.sh                      # build + run everything
#   tests/autobahn.sh --no-build
#   tests/autobahn.sh --ws-port 8081 --image crossbario/autobahn-testsuite
#   tests/autobahn.sh --run-timeout 1200   # cap the fuzzingclient (0 = off)
#   tests/autobahn.sh --cases '12.4.*'     # one slice, for chasing one case
#   tests/autobahn.sh --ws-port 8080 --ws-path /ws   # through the HTTP Upgrade
#
set -euo pipefail

ws_port=8081

# The path the suite connects to. Empty is the :8081 listener's root; "/ws" is
# the same WebSocket implementation reached through an HTTP Upgrade on the main
# port, which is what a deployment does (RFC 9110 Section 7.8).
ws_path=""
http_port=8080
tls_port=8443
image="crossbario/autobahn-testsuite"
nobuild=0

# Which cases to run. "*" is every one of the 517 and is what the nightly uses;
# anything else is a slice, for reproducing one case without paying four minutes
# per attempt. A slice zeroes the floor further down: a floor is a statement
# about the whole suite, and comparing a subset against it would either fail for
# the wrong reason or pass for none.
cases='"*"'
sliced=0

# A ceiling on the fuzzingclient itself, so a hang fails inside this script
# rather than hanging whatever called it. The HTTP/2 sibling learned this the
# hard way: without a cap its nightly step burned the whole 45-minute budget,
# and a step that overruns timeout-minutes counts as a *cancellation*, so the
# summary, the artifact and even the job log were all lost.
run_timeout=1200

# The floor this run must not fall below, and the reason it is a floor rather
# than an expected total.
#
# Measured 481/517 on 2026-09-22. The 36 that do not pass are sections 13.3
# and 13.5, where the client offers server_max_window_bits=9 and this server
# declines, because DeflateStream cannot set the window size.
#
# UNIMPLEMENTED is the one non-passing verdict tolerated, because it is not a
# failure: it means the server declined an extension offer it cannot satisfy,
# which RFC 7692 Section 7.1.2.1 requires rather than permits. Everything else
# -- FAILED, WRONG CODE, UNCLEAN -- fails the run outright no matter what the
# count says, so the floor can never launder a real regression into a pass.
#
# Raise it when the number goes up. A floor that is never raised is a ratchet
# that has rusted.
min_pass=481

while [ $# -gt 0 ]; do
    case "$1" in
        --ws-port)     ws_port="$2";     shift 2 ;;
        --image)       image="$2";       shift 2 ;;
        --run-timeout) run_timeout="$2"; shift 2 ;;
        --min-pass)    min_pass="$2";    shift 2 ;;
        --ws-path)     ws_path="$2";     shift 2 ;;
        --cases)       cases="$(printf '%s' "$2" | awk -F',' '{ for (i=1;i<=NF;i++) printf "%s\"%s\"", (i>1 ? ", " : ""), $i }')"
                       sliced=1;         shift 2 ;;
        --no-build)    nobuild=1;        shift ;;
        -h|--help)     grep '^#' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) echo "Unknown argument: $1" >&2; exit 2 ;;
    esac
done

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SLN="$ROOT/HTTP1.slnx"
REPDIR="$ROOT/tests/autobahn/reports"

command -v docker >/dev/null 2>&1 || {
    echo "docker not found. Install Docker and retry." >&2
    exit 127
}

is_windows() {
    case "$(uname -s)" in
        MINGW*|MSYS*|CYGWIN*) return 0 ;;
        *)                    return 1 ;;
    esac
}

# --- free the demo's ports -------------------------------------------------
# All three, because the demo brings them up as one set and a stale listener on
# any of them faults the whole startup.
#
# Neither fuser nor ss exists under Git Bash, and netstat there is *localized*
# (a German Windows prints "ABHÖREN", not "LISTENING"), so its state column is
# not safe to key on. Get-NetTCPConnection returns a typed State instead, which
# is why the Windows branch goes through powershell.exe — a system query, the
# counterpart of ss, not a second implementation of anything.
free_ports() {
    if is_windows; then
        local list pids pid
        list="$(printf '%s,' "$@" | sed 's/,$//')"
        pids="$(powershell.exe -NoProfile -NonInteractive -Command \
                  "Get-NetTCPConnection -LocalPort $list -State Listen -ErrorAction SilentlyContinue |
                   Select-Object -ExpandProperty OwningProcess" 2>/dev/null \
                | tr -d '\r' | grep -E '^[0-9]+$' | sort -u || true)"
        for pid in $pids; do
            # //PID, not /PID: MSYS rewrites a single leading slash into a path.
            taskkill //PID "$pid" //F >/dev/null 2>&1 || true
        done
        [ -n "$pids" ] && sleep 0.5
    elif command -v fuser >/dev/null 2>&1; then
        local p
        for p in "$@"; do fuser -k "${p}/tcp" >/dev/null 2>&1 || true; done
    elif command -v ss >/dev/null 2>&1; then
        local spec="" p pids
        for p in "$@"; do
            if [ -n "$spec" ]; then spec="$spec or "; fi
            spec="${spec}sport = :${p}"
        done
        pids="$(ss -ltnpH "$spec" 2>/dev/null | grep -oE 'pid=[0-9]+' | grep -oE '[0-9]+' | sort -u || true)"
        if [ -n "$pids" ]; then
            # shellcheck disable=SC2086
            kill $pids 2>/dev/null || true
            sleep 0.5
        fi
    fi
    return 0
}

# --- build -----------------------------------------------------------------
if [ "$nobuild" -eq 0 ]; then
    echo "Building the solution..."
    dotnet build "$SLN" -v quiet >/dev/null
fi

# --- locate the demo host --------------------------------------------------
# The extensionless apphost is preferred everywhere except a Windows shell.
# That ordering is deliberate and is the opposite of what a naive `.exe`-first
# check does: under WSL the Windows .exe is both present (via /mnt) and
# *executable* through binfmt interop, so it would start as a Windows process
# bound to Windows' loopback — which nothing inside the WSL network namespace
# can then reach. The failure looks like "the demo never became ready".
DEMO="$ROOT/Demo/bin/Debug/net11.0/HTTP1.Demo"
if is_windows && [ -f "$DEMO.exe" ]; then
    DEMO="$DEMO.exe"
fi
[ -f "$DEMO" ] || { echo "Demo host not built ($DEMO). Run without --no-build first." >&2; exit 1; }

free_ports "$http_port" "$tls_port" "$ws_port"

# NOT --fast-timeouts, which tests/run-tests.sh does pass: it shortens the
# demo's read deadlines so the timeout harness resolves in seconds. Several
# Autobahn cases deliberately pause mid-message, and a shortened deadline would
# close those connections and report our own test configuration as a
# conformance failure.
# --log=debug, and the log is kept as an artifact whatever the verdict.
#
# Not decoration. On 2026-09-23 this job failed case 12.4.18 — our server
# dropped the TCP connection after 716 of 1000 compressed 128 KiB messages,
# with no close handshake — and the artifact held 517 case reports next to a
# demo-host.log containing the startup banner and nothing else. Both code paths
# that can end that read loop without a close frame do log, one at Debug and one
# at Error, into the NullLogger the servers default to.
#
# Debug rather than Warning because the read-error path is a Debug record, and
# it is cheap: the WebSocket server has two Debug statements in total and logs
# nothing per frame, so a full 517-case run adds a few hundred lines.
DEMO_LOG="$(mktemp -t h1-autobahn-demo.XXXXXX.log)"
"$DEMO" --log=debug > "$DEMO_LOG" 2>&1 &
DEMO_PID=$!

cleanup() {
    [ -n "${SAMPLER_PID:-}" ] && kill "$SAMPLER_PID" 2>/dev/null || true
    kill "$DEMO_PID" 2>/dev/null || true
    wait "$DEMO_PID" 2>/dev/null || true
    free_ports "$http_port" "$tls_port" "$ws_port"
    # The demo's own log is the only view of a failure from OUR side of the
    # wire; keep it next to the report rather than discarding it.
    if [ -s "$DEMO_LOG" ] && [ -d "$REPDIR" ]; then
        cp "$DEMO_LOG" "$REPDIR/demo-host.log" 2>/dev/null || true
    fi
    rm -f "$DEMO_LOG"
    if [ -n "${CONTAINER:-}" ]; then
        docker rm -f "$CONTAINER" >/dev/null 2>&1 || true
    fi
    return 0
}
trap cleanup EXIT

# Wait for the WebSocket listener specifically. A bare TCP connect rather than
# an HTTP request: :8081 answers an Upgrade handshake, not a plain GET.
ready=0
for _ in $(seq 1 60); do
    if ! kill -0 "$DEMO_PID" 2>/dev/null; then
        echo "Demo host exited during startup:" >&2; cat "$DEMO_LOG" >&2; exit 1
    fi
    if (exec 3<>"/dev/tcp/127.0.0.1/$ws_port") 2>/dev/null; then
        exec 3>&- 3<&-; ready=1; break
    fi
    sleep 0.5
done
[ "$ready" -eq 1 ] || { echo "Demo host did not start listening on :$ws_port" >&2; cat "$DEMO_LOG" >&2; exit 1; }
echo "Demo host up (pid $DEMO_PID), WebSocket echo on ws://127.0.0.1:$ws_port/"

# --- how the container reaches the echo server -----------------------------
# `--network host` puts the container in the host's own network namespace, so
# 127.0.0.1 inside it *is* the host. That is a Linux-namespace feature: Docker
# Desktop either lacks it or offers it as an opt-in beta, so there the default
# bridge plus the host.docker.internal alias is the documented way in.
#
# The mounts need the same care under Git Bash: MSYS rewrites an argument
# beginning with a slash into a Windows path and treats the colon in
# "src:/config" as a path-list separator. MSYS_NO_PATHCONV=1 turns that off and
# cygpath hands docker the D:\... form it wants. Both are inert on Linux.
if is_windows; then
    docker_net=""
    ws_host="host.docker.internal"
    mount_src="$(cygpath -w "$REPDIR")"
else
    docker_net="--network host"
    ws_host="127.0.0.1"
    mount_src="$REPDIR"
fi

rm -rf "$REPDIR"; mkdir -p "$REPDIR"
cat >"$REPDIR/fuzzingclient.json" <<JSON
{
    "outdir": "/reports",
    "servers": [{ "agent": "Hermod.HTTP1", "url": "ws://$ws_host:$ws_port$ws_path" }],
    "cases": [$cases],
    "exclude-cases": [],
    "exclude-agent-cases": {}
}
JSON

CONTAINER="h1-autobahn-wstest-$ws_port"
docker rm -f "$CONTAINER" >/dev/null 2>&1 || true

# The kernel's own account of its last OOM kill: the tasks that held the
# memory, largest first, and the one it killed.
#
# `oom-killed=true` says THAT the kernel killed the suite, and nothing about
# why. The nightly of 2026-11-01 had only that line: the fuzzingclient was
# killed in 13.4.13, on a runner with far more memory than the 3.6 GiB a whole
# local run peaks at, and where the rest had gone could not be reconstructed.
# The report the kernel writes at the moment of the kill names every task and
# its resident size. dmesg needs root on GitHub's runner, hence sudo -n; where
# neither works, this says so rather than printing nothing.
#
# Every pipeline ends in `|| true`: this runs inside the `|| { ... }` below,
# where set -e still applies, and a grep that finds nothing must not end the
# script before the report it is part of has been written.
kernel_oom_report() {
    echo "memory after the kill (free -m):" >&2
    { free -m 2>/dev/null || echo "(free is not available here)"; } | sed 's/^/  /' >&2 || true

    local log report
    log="$(dmesg 2>/dev/null || sudo -n dmesg 2>/dev/null || true)"
    if [ -z "$log" ]; then
        echo "kernel log: not readable here (dmesg needs root, and sudo -n was refused)" >&2
        return 0
    fi

    # Only the last report: everything from the last "invoked oom-killer" on.
    report="$(printf '%s\n' "$log" | awk '/invoked oom-killer/ { found = 1; buf = "" } found { buf = buf $0 "\n" } END { printf "%s", buf }' || true)"
    if [ -z "$report" ]; then
        echo "kernel log: no OOM report in it" >&2
        return 0
    fi

    echo "kernel OOM report, the last one:" >&2
    printf '%s\n' "$report" | grep -m1 'invoked oom-killer' | sed 's/^\[[^]]*\] */  /' >&2 || true
    echo "  largest tasks at that moment, resident:" >&2
    # A task row is "[ pid ] uid tgid total_vm rss ... name", rss in 4 KiB pages.
    printf '%s\n' "$report" | awk '
        { line = $0; sub(/^\[[^]]*\][[:space:]]*/, "", line) }
        line ~ /^\[ *[0-9]+\]/ {
            pid = line; sub(/^\[ */, "", pid); sub(/\].*/, "", pid)
            sub(/^\[ *[0-9]+\][[:space:]]*/, "", line)
            n = split(line, f, /[[:space:]]+/)
            printf "%d\t%s\t%s\n", f[4] * 4 / 1024, pid, f[n]
        }' | sort -t "$(printf '\t')" -k1,1nr | head -8 \
           | awk -F'\t' '{ printf "    %7d MiB  pid %-8s %s\n", $1, $2, $3 }' >&2 || true
    printf '%s\n' "$report" | grep -E 'oom-kill:constraint=|Killed process' | tail -2 | sed 's/^\[[^]]*\] */  /' >&2 || true
}

# --- the suite's own memory, sampled --------------------------------------
#
# The OOM report above is a picture of one moment, the kill. What it cannot
# show is how the suite got there, and that is the question three nightlies
# left open (2026-11-03, -04, -06): wstest at about 15 000 MiB in 13.4.13 on
# a 16 GB runner, where a whole local run peaks at about 3 600 MiB. So the container's
# memory is sampled every five seconds with the case it is on, kept next to the
# report as wstest-memory.tsv, and summarised per section at the end of every
# run, green or red, so that a red night can be read against a green one.
MEMLOG="$REPDIR/wstest-memory.tsv"
sample_memory() {
    local m k
    while :; do
        m="$(docker stats --no-stream --format '{{.MemUsage}}' "$1" 2>/dev/null | cut -d/ -f1 | tr -d ' ' || true)"
        if [ -n "$m" ] && [ "$m" != "0B" ]; then
            k="$(docker logs --tail 3 "$1" 2>&1 | grep -oE 'case ID [0-9.]+' | tail -1 | cut -d' ' -f3 || true)"
            printf '%s\t%s\t%s\n' "$(date +%T)" "$m" "${k:--}" >> "$MEMLOG"
        fi
        sleep 5
    done
}
# Diagnostics only: whatever goes wrong in here must never decide the run, and
# under set -e a failing awk would end the script before the report is read.
memory_summary() {
    # The CPU and the line PyPy sizes its nursery from; see the docker run below.
    awk -F': *' '/^model name/ && m == "" { m = $2 } /^cache size/ && c == "" { c = $2 }
        END { sub(/[ \t]+$/, "", m); if (m != "") printf "cpu: %s, /proc/cpuinfo cache size %s\n", m, c }' /proc/cpuinfo 2>/dev/null || true
    if [ ! -s "$MEMLOG" ]; then
        echo "suite memory: no samples"
        return 0
    fi
    awk -F'\t' '
        {
            n = $2 + 0; u = $2; sub(/^[0-9.]+/, "", u)
            mib = (u ~ /^G/) ? n * 1024 : (u ~ /^M/) ? n : (u ~ /^K/) ? n / 1024 : n / 1048576
            split($3, c, ".")
            s = ($3 == "-") ? "-" : (c[1] >= 12) ? c[1] "." c[2] : c[1] ".x"
            if (!(s in peak)) order[++k] = s
            if (mib > peak[s]) peak[s] = mib
            if (mib > top) top = mib
        }
        END {
            printf "suite memory, peak %d MiB over %d samples; per section (MiB):\n", top, NR
            line = ""
            for (i = 1; i <= k; i++) line = line sprintf("  %s %d", order[i], peak[order[i]])
            print line
        }' "$MEMLOG" | fold -s -w 100 || echo "suite memory: the summary failed; the samples are in $MEMLOG"
}

runner=""
if [ "$run_timeout" -gt 0 ] && command -v timeout >/dev/null 2>&1; then
    runner="timeout --signal=TERM --kill-after=30s ${run_timeout}s"
fi

sample_memory "$CONTAINER" &
SAMPLER_PID=$!

echo "Running Autobahn fuzzingclient (image $image, ws://$ws_host:$ws_port$ws_path)..."
# PYTHONUNBUFFERED, because without it wstest's "Running test case ID X" lines
# arrive in blocks and the last one printed is NOT the case it is working on.
# That cost the HTTP/2 sibling a wrong diagnosis: three logs ended on the same
# case and it looked like one that reliably hangs, when a passing run showed
# that line sitting as the last flushed one for four minutes.
#
# Deliberately not --rm: an auto-removed container takes its exit status with
# it, and `docker inspect` below is what separates a kernel OOM kill from every
# other cause of a 137.
#
# PYPY_GC_NURSERY, because wstest's memory otherwise depends on the CPU it runs
# on. Our permessage-deflate is negotiated without context takeover, so wstest
# makes a fresh zlib compressor and decompressor for every message, a few
# hundred KiB of malloc each that PyPy's GC does not see and that is freed only
# when a minor collection frees their wrappers. PyPy sizes its nursery from the
# "cache size" line of /proc/cpuinfo, which is the L2 on an AMD CPU and the L3
# on an Intel one: 4 MB here, 16 or 24 MB on a Xeon. A whole server run peaked
# at 3 605 MiB with 4 MB, 5 578 MiB with 16 MB, and 2 851 MiB with 1 MB, 481/517
# each time. See docs/BUILD_LOG.md, 2026-12-05.
# shellcheck disable=SC2086  # $runner and $docker_net are fixed literals or empty
MSYS_NO_PATHCONV=1 $runner docker run --name "$CONTAINER" -e PYTHONUNBUFFERED=1 -e PYPY_GC_NURSERY=1MB $docker_net \
    -v "$mount_src:/config" \
    -v "$mount_src:/reports" \
    "$image" \
    wstest -m fuzzingclient -s /config/fuzzingclient.json || {
        rc=$?
        case "$rc" in
            124) echo "fuzzingclient exceeded the ${run_timeout}s cap -- stopping the container." >&2 ;;
            137) echo "fuzzingclient was killed (SIGKILL, exit 137) before the ${run_timeout}s cap." >&2 ;;
            *)   echo "docker run returned $rc" >&2 ;;
        esac

        if kill -0 "$DEMO_PID" 2>/dev/null; then
            echo "demo host (pid $DEMO_PID) was still alive at this point." >&2
        else
            echo "demo host (pid $DEMO_PID) had ALREADY EXITED -- see demo-host.log." >&2
        fi

        state="$(docker inspect \
                   --format 'exit={{.State.ExitCode}} oom-killed={{.State.OOMKilled}} error="{{.State.Error}}"' \
                   "$CONTAINER" 2>/dev/null || true)"
        if [ -n "$state" ]; then
            echo "container state: $state" >&2
            case "$state" in *oom-killed=true*) kernel_oom_report ;; esac
        else
            echo "container already gone; no state to inspect." >&2
        fi
    }

kill "$SAMPLER_PID" 2>/dev/null || true
wait "$SAMPLER_PID" 2>/dev/null || true
SAMPLER_PID=""
memory_summary

# --- parse the report ------------------------------------------------------
#
# One existence check is enough here, and deliberately so: `docker run` above is
# in the foreground, so the suite has finished and the container has exited
# before this line runs, and a bind mount has the file by then. The client-side
# driver cannot do this — there the container stays up and serving while our
# driver drives it, and the report is written after /updateReports returns, so
# tests/autobahn-client.sh waits for the file. The asymmetry is the container
# lifecycle and not an oversight in either of them.
INDEXFILE="$REPDIR/index.json"
[ -f "$INDEXFILE" ] || { echo "No Autobahn report at $INDEXFILE (did the container reach the server?)" >&2; exit 1; }

# Three buckets rather than two, because "not passing" is not one thing here.
#
#   passing  -- OK, NON-STRICT, INFORMATIONAL
#   declined -- UNIMPLEMENTED: the server refused an extension offer it cannot
#               satisfy. RFC 7692 Section 7.1.2.1 requires that refusal, so it
#               is correct behaviour, not a defect. Tolerated, but counted.
#   hard     -- anything else: FAILED, WRONG CODE, UNCLEAN. Always fatal.
#
# The verdict is then: no hard failures at all, and passing >= $min_pass. A
# floor cannot hide a regression into a *failure*, only a change in how many
# offers we decline -- and that number moving down is what the floor catches.
#
# Python does the counting; jq is not assumed, and the old grep fallback could
# only answer yes/no, which is useless once the answer is a number.
read -r passing declined hard total < <(
python3 - "$INDEXFILE" <<'PYEOF'
import json, sys, collections
PASS     = {"OK", "NON-STRICT", "INFORMATIONAL"}
DECLINED = {"UNIMPLEMENTED"}
d = json.load(open(sys.argv[1], encoding="utf-8"))
passing = declined = hard = total = 0
worst = collections.Counter()
for agent, cases in d.items():
    for cid, r in cases.items():
        total += 1
        b, bc = r.get("behavior"), r.get("behaviorClose")
        if b in PASS and bc in PASS:
            passing += 1
        elif b in DECLINED or bc in DECLINED:
            declined += 1
        else:
            hard += 1
            worst[f"  {cid}: behavior={b} close={bc}"] += 1
for line in sorted(worst):
    print(line, file=sys.stderr)
print(passing, declined, hard, total)
PYEOF
)

echo
echo "Autobahn: $passing/$total passing, $declined declined (UNIMPLEMENTED), $hard hard failures"
echo "Full HTML report: $REPDIR/index.html"
echo

if [ "$hard" -gt 0 ]; then
    echo "FAIL: $hard case(s) failed outright — see the lines above and the HTML report." >&2
    exit 1
fi

# A slice is measured, not gated: the floor describes the whole suite, so
# holding a subset to it would be an arbitrary comparison. Hard failures stay
# fatal either way — that is the half of the verdict a slice can still answer,
# and the half that matters when chasing one case.
if [ "$sliced" -eq 1 ]; then
    echo "NOTE: --cases given, so the floor of $min_pass does not apply; hard failures still do."
    echo "Autobahn: no hard failures."
    exit 0
fi

if [ "$passing" -lt "$min_pass" ]; then
    echo "FAIL: $passing passing is below the floor of $min_pass." >&2
    echo "      Either a regression, or the floor needs revisiting — deliberately, not silently." >&2
    exit 1
fi

if [ "$passing" -gt "$min_pass" ]; then
    echo "NOTE: $passing passing is ABOVE the floor of $min_pass. Raise min_pass in this script"
    echo "      so the improvement is held rather than merely enjoyed."
fi

echo "Autobahn: at or above the floor ($passing >= $min_pass), no hard failures."
exit 0
