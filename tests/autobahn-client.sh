#!/usr/bin/env bash
#
# Autobahn TestSuite, CLIENT side: drives Hermod's WebSocketClient through
# `wstest -m fuzzingserver`.
#
# This is the mirror of tests/autobahn.sh. There the suite is the client and our
# echo server is under test; here the suite is the server and our client is under
# test. They cover different code: WebSocketServer and WebSocketClient are
# separate implementations inside the same subsystem, and until this script
# existed only the first of them had ever met a foreign suite.
#
# Hermod's own WebSocket README has claimed "Client, sections 1-7, 10 - 242 OK /
# 0 FAILED" and "Client, compression 12/13 - 126 OK / 0 FAILED" for a long time,
# and PLAN.md recorded those as unreproducible from a clean checkout. This is
# where they become a command.
#
# Usage:
#   tests/autobahn-client.sh
#   tests/autobahn-client.sh --no-build
#   tests/autobahn-client.sh --no-deflate          # offer no permessage-deflate
#   tests/autobahn-client.sh --min-pass 0          # measure without a verdict
#   tests/autobahn-client.sh --first 1 --last 20   # a slice, for debugging
#
# The only prerequisite is Docker; the suite ships usably only as an image,
# because the native wstest is legacy Python 2.

set -u

port=9001
image="crossbario/autobahn-testsuite"
agent="Hermod.HTTP1.Client"
nobuild=0
deflate=1
first=0
last=0

# A ceiling on the whole run, so a hang fails inside this script with the report
# intact rather than as a step timeout - which GitHub counts as a *cancellation*
# and which therefore skips everything that would have explained it.
run_timeout=1200

# The floor this run must not fall below.
#
# 445 of 517, measured 2026-09-23, the first time Hermod's WebSocket CLIENT was
# ever pointed at a foreign suite. 440 OK, 3 INFORMATIONAL, 2 NON-STRICT, 72
# UNIMPLEMENTED, and -- the number that matters -- ZERO hard failures. Everything
# this client attempts, it gets right.
#
# The 72 are sections 13.3, 13.4, 13.5 and 13.6, eighteen cases each, and they
# are declined by the SUITE rather than by us. Read off the wire from each case
# report: those sections configure the fuzzingserver to expect a client offer
# carrying server_max_window_bits (9 or 15, with and without
# client_no_context_takeover). Our offer is the fixed constant
# WebSocketPerMessageDeflate.ClientOfferHeader --
#
#     permessage-deflate; client_no_context_takeover; server_no_context_takeover
#
# -- which never carries that parameter, so the server answers those four
# sections with no Sec-WebSocket-Extensions at all and the compression they
# wanted to exercise is never negotiated. 13.1, 13.2 (no parameter expected) and
# 13.7 (a list containing one offer without it) match our offer and pass.
#
# Nothing is wrong on the wire, and this is NOT the same thing as the 36 declines
# on the server side: those are an RFC 7692 Section 7.1.2.1 refusal we are
# REQUIRED to make, because DeflateStream cannot compress with a 9-bit window.
# These are an offer we do not know how to make. Both trace back to the same
# fact -- DeflateStream exposes no window-size control -- from the two opposite
# ends of it.
#
# Raise it when the number goes up. A floor that is never raised is a ratchet
# that has rusted.
min_pass=445

while [ $# -gt 0 ]; do
    case "$1" in
        --port)        port="$2";        shift 2 ;;
        --image)       image="$2";       shift 2 ;;
        --agent)       agent="$2";       shift 2 ;;
        --run-timeout) run_timeout="$2"; shift 2 ;;
        --min-pass)    min_pass="$2";    shift 2 ;;
        --first)       first="$2";       shift 2 ;;
        --last)        last="$2";        shift 2 ;;
        --no-deflate)  deflate=0;        shift ;;
        --no-build)    nobuild=1;        shift ;;
        -h|--help)     grep '^#' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) echo "Unknown argument: $1" >&2; exit 2 ;;
    esac
done

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
root="$(dirname "$here")"
repdir="$root/tests/autobahn/reports-client"

is_windows() {
    case "$(uname -s 2>/dev/null)" in
        MINGW*|MSYS*|CYGWIN*) return 0 ;;
        *) return 1 ;;
    esac
}

command -v docker >/dev/null 2>&1 || {
    echo "docker not found. Install Docker and retry. See tests/TestingAgainst_Autobahn.md." >&2
    exit 127
}

# python3 is asked to *run* rather than merely to exist, because on Windows
# `command -v python3` finds the Microsoft Store stub at
# WindowsApps/python3, which is not an interpreter: it prints an advertisement
# and exits non-zero. Three things here need python3 — the readiness probe for
# the container's port, the wait for the report, and the report's own parse —
# and the middle one would read a stub as "the report is not ready yet" and,
# after two minutes, say the suite had written nothing. That is a wrong answer
# rather than a missing one, which is worse, so it is settled here instead.
python3 -c 'import json' >/dev/null 2>&1 || {
    echo "python3 does not run here (it is needed to read the suite's report)." >&2
    echo "On Windows, 'python3' is often the Microsoft Store stub; run this from WSL." >&2
    exit 127
}

# --- build -----------------------------------------------------------------
if [ "$nobuild" -eq 0 ]; then
    echo "Building the client driver..."
    dotnet build "$root/tests/autobahn-client/autobahn-client.csproj" --nologo --verbosity quiet || exit 1
fi

driver="$root/tests/autobahn-client/bin/Debug/net11.0/autobahn-client.dll"
[ -f "$driver" ] || {
    echo "Client driver not built (no autobahn-client.dll). Run without --no-build first." >&2
    exit 1
}

# --- how we reach the suite ------------------------------------------------
# The topology is the reverse of the server-side script, and so is the network
# fix. There the CONTAINER had to reach a listener on the host, which needs
# --network host on Linux and the host.docker.internal alias on Docker Desktop.
# Here the HOST has to reach a listener in the container, and publishing the port
# does that identically on both - so this script has no platform branch in the
# way autobahn.sh does. Only the bind-mount path still needs cygpath under Git
# Bash, because MSYS rewrites "src:/config" into a Windows path list.
if is_windows; then
    mount_src="$(cygpath -w "$repdir")"
else
    mount_src="$repdir"
fi

rm -rf "$repdir"; mkdir -p "$repdir"
cat >"$repdir/fuzzingserver.json" <<JSON
{
    "url": "ws://0.0.0.0:$port",
    "outdir": "/reports",
    "cases": ["*"],
    "exclude-cases": [],
    "exclude-agent-cases": {}
}
JSON

container="h1-autobahn-fuzzingserver-$port"
docker rm -f "$container" >/dev/null 2>&1 || true

cleanup() {
    [ -n "${sampler_pid:-}" ] && kill "$sampler_pid" 2>/dev/null || true
    docker rm -f "$container" >/dev/null 2>&1 || true
}
trap cleanup EXIT INT TERM

# What became of the container, in one line. The container is started without
# --rm so that this survives - and until 2026-10-08 nothing read it: that
# nightly's fuzzingserver stopped serving during case 13.7.1 with no traceback in
# its log, and whether it had exited, been OOM-killed or was still running was
# then gone with the `docker rm -f` above. Printed on every run, so that a
# failure has a healthy run's line to be compared with.
container_state() {
    docker inspect -f 'status={{.State.Status}} running={{.State.Running}} exit={{.State.ExitCode}} oomkilled={{.State.OOMKilled}} restarts={{.RestartCount}} finished={{.State.FinishedAt}} error="{{.State.Error}}"' \
        "$container" 2>&1 || true
}

# The kernel's own account of its last OOM kill: the tasks that held the
# memory, largest first, and the one it killed. `oomkilled=true` above says
# THAT the kernel killed the suite and nothing about why - the server-side
# driver learnt that on 2026-11-01, and tests/autobahn.sh carries the same
# function with the story. dmesg needs root on GitHub's runner, hence sudo -n;
# where neither works, this says so rather than printing nothing.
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
# The same sampler as tests/autobahn.sh, for the same open question: on
# 2026-11-03 the kernel killed this fuzzingserver at 14 516 MiB in 13.2.17, on
# a 16 GB runner. Every five seconds, the container's memory and the case it is
# on, kept as wstest-memory.tsv beside the report and summarised per section
# at the end of every run.
memlog="$repdir/wstest-memory.tsv"
sample_memory() {
    local m k
    while :; do
        m="$(docker stats --no-stream --format '{{.MemUsage}}' "$1" 2>/dev/null | cut -d/ -f1 | tr -d ' ' || true)"
        if [ -n "$m" ] && [ "$m" != "0B" ]; then
            k="$(docker logs --tail 3 "$1" 2>&1 | grep -oE 'case ID [0-9.]+' | tail -1 | cut -d' ' -f3 || true)"
            printf '%s\t%s\t%s\n' "$(date +%T)" "$m" "${k:--}" >> "$memlog"
        fi
        sleep 5
    done
}
# Diagnostics only: whatever goes wrong in here must never decide the run.
memory_summary() {
    # The CPU and the line PyPy sizes its nursery from; see tests/autobahn.sh.
    awk -F': *' '/^model name/ && m == "" { m = $2 } /^cache size/ && c == "" { c = $2 }
        END { sub(/[ \t]+$/, "", m); if (m != "") printf "cpu: %s, /proc/cpuinfo cache size %s\n", m, c }' /proc/cpuinfo 2>/dev/null || true
    if [ ! -s "$memlog" ]; then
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
        }' "$memlog" | fold -s -w 100 || echo "suite memory: the summary failed; the samples are in $memlog"
}

echo "Starting the Autobahn fuzzingserver (image $image) on :$port..."
# Deliberately not --rm: an auto-removed container takes its exit status and its
# logs with it, and those are the only view of the suite's own side of a failure.
#
# PYPY_GC_NURSERY=1MB makes wstest's memory independent of the CPU. Without
# context takeover it makes a fresh zlib compressor and decompressor per
# message, malloc that PyPy's GC does not see, freed only by a minor collection,
# and PyPy sizes the nursery from /proc/cpuinfo's "cache size", 4 MB on an AMD
# CPU and up to 24 MB on a Xeon. See tests/autobahn.sh.
MSYS_NO_PATHCONV=1 docker run -d --name "$container" -e PYTHONUNBUFFERED=1 -e PYPY_GC_NURSERY=1MB \
    -p "$port:$port" \
    -v "$mount_src:/config" \
    -v "$mount_src:/reports" \
    "$image" \
    wstest -m fuzzingserver -s /config/fuzzingserver.json >/dev/null || {
        echo "Could not start the fuzzingserver container." >&2
        exit 1
    }

# Wait until the suite actually answers a WebSocket handshake.
#
# A plain TCP connect is NOT enough here and cost an hour proving it. With -p,
# docker-proxy binds the host port the moment the container is created, so a
# connect succeeds immediately -- several seconds before wstest has loaded its
# spec, started Twisted and begun listening inside. The driver then handshakes
# into a socket nobody is reading and reports HTTP 408, which reads exactly like
# a client bug. This probes the thing we actually need: a 101.
ready=0
for _ in $(seq 1 60); do
    if python3 - "$port" <<'PYEOF' >/dev/null 2>&1
import socket, sys
port = int(sys.argv[1])
# The port belongs in the Host header: Autobahn answers a bare "Host: 127.0.0.1"
# with "400 missing port in HTTP Host header", which a probe looking only for a
# 101 would report as "not up yet" until it gave up.
request = (
    'GET /getCaseCount HTTP/1.1\r\n'
    'Host: 127.0.0.1:%d\r\n'
    'Upgrade: websocket\r\n'
    'Connection: Upgrade\r\n'
    'Sec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==\r\n'
    'Sec-WebSocket-Version: 13\r\n\r\n' % port
).encode()
s = socket.create_connection(('127.0.0.1', port), 2)
s.sendall(request)
s.settimeout(2)
sys.exit(0 if b'101' in s.recv(64) else 1)
PYEOF
    then
        ready=1
        break
    fi
    sleep 0.5
done

if [ "$ready" -ne 1 ]; then
    echo "The fuzzingserver did not come up on :$port" >&2
    docker logs "$container" 2>&1 | tail -30 >&2
    exit 1
fi
echo "fuzzingserver up on ws://127.0.0.1:$port/"
echo

sample_memory "$container" &
sampler_pid=$!

args="--host 127.0.0.1 --port $port --agent $agent"
[ "$deflate" -eq 1 ] && args="$args --deflate"
[ "$first" -gt 0 ] && args="$args --first $first"
[ "$last"  -gt 0 ] && args="$args --last $last"

# A slice cannot reach a floor that counts the whole suite, so applying one to it
# reports FAIL for a reason that has nothing to do with conformance. --first and
# --last exist for debugging one section; the gate always runs everything.
if [ "$first" -gt 0 ] || [ "$last" -gt 0 ]; then
    if [ "$min_pass" -gt 0 ]; then
        echo "Slice requested (--first/--last): the floor of $min_pass does not apply to a partial run."
        echo "Hard failures are still fatal."
        min_pass=0
    fi
fi

runner=""
if [ "$run_timeout" -gt 0 ] && command -v timeout >/dev/null 2>&1; then
    runner="timeout --signal=TERM --kill-after=30s ${run_timeout}s"
fi

driver_rc=0

# shellcheck disable=SC2086  # $runner and $args are fixed literals or empty
$runner dotnet "$driver" $args || {
    driver_rc=$?
    case "$driver_rc" in
        124) echo "The client driver exceeded the ${run_timeout}s cap." >&2 ;;
        *)   echo "The client driver returned $driver_rc" >&2 ;;
    esac
}

kill "$sampler_pid" 2>/dev/null || true
wait "$sampler_pid" 2>/dev/null || true
sampler_pid=""

echo
state="$(container_state)"
echo "fuzzingserver container: $state"
case "$state" in *oomkilled=true*) kernel_oom_report ;; esac
echo "fuzzingserver log (tail):"
docker logs "$container" 2>&1 | tail -5
memory_summary

# The driver returns 4 when a case's handshake was not answered with 101: the
# fuzzingserver stopped accepting connections mid-run. Nothing was asked to write
# a report then, so waiting two minutes for one below would only end in the same
# "no report" with a worse explanation - which is what the 2026-10-08 nightly
# printed, after a driver that could not yet tell this apart had reported all
# 517 cases as run.
if [ "$driver_rc" -eq 4 ]; then
    echo >&2
    echo "The fuzzingserver stopped accepting connections before the run was over, so" >&2
    echo "there is no report to read. This is not a verdict about the client, which is" >&2
    echo "why this exits 3 and a floor failure exits 1." >&2
    echo "Container log:" >&2
    docker logs "$container" 2>&1 | tail -40 >&2
    exit 3
fi

# --- wait for the report ---------------------------------------------------
#
# /updateReports is acknowledged long before the report exists, and this used to
# be a single existence check. The nightly of 2026-10-03 went red on it: the
# driver printed "Asking the fuzzingserver to write its reports..." at
# 09:35:11.312, came back 11 ms later, and this check ran 150 ms after that and
# declared that the suite had written nothing. All 517 cases had in fact run,
# 0 stalled and 0 threw. No conformance question was answered either way; the
# leg was red about a race.
#
# The container is detached and still serving at this point, so nothing tells us
# the suite has finished writing except the file itself. Readiness is "it
# parses", not "it exists": a half-written index.json exists too, and would come
# apart in the parser below with a message about JSON rather than about timing.
#
# The wait is not skipped when the driver reported that /updateReports failed.
# That failure can be the close handshake rather than the request, in which case
# the report is on its way regardless — so waiting can only turn a missing
# verdict into a readable one, and two minutes on a run that has already gone
# wrong is the cheapest thing here.
indexfile="$repdir/index.json"
report_wait=120                        # seconds
polls=$(( report_wait * 2 ))           # at 0.5s each
waited_halves=0
report_ready=0

while [ "$polls" -gt 0 ]; do

    if [ -f "$indexfile" ] &&
       python3 -c 'import json,sys; json.load(open(sys.argv[1]))' "$indexfile" >/dev/null 2>&1; then
        report_ready=1
        break
    fi

    sleep 0.5
    polls=$(( polls - 1 ))
    waited_halves=$(( waited_halves + 1 ))

done

if [ "$report_ready" -ne 1 ]; then
    echo >&2
    echo "No readable index.json in $repdir after ${report_wait}s -- the suite wrote no report." >&2
    echo >&2
    echo "This is not a verdict about the client: every case may have passed. It says the" >&2
    echo "verdict could not be read, which is why this exits 3 and a floor failure exits 1." >&2
    echo "Container: $(container_state)" >&2
    echo "Container log:" >&2
    docker logs "$container" 2>&1 | tail -40 >&2
    exit 3
fi

# Printed only when it actually had to wait, so that the next time this gets
# slower there is a number to compare against rather than a memory.
if [ "$waited_halves" -gt 0 ]; then
    echo "The report took $(( waited_halves / 2 )).$(( (waited_halves % 2) * 5 ))s to appear."
fi

# --- parse the report ------------------------------------------------------

# Three buckets, not two, exactly as on the server side:
#   passing  OK / NON-STRICT / INFORMATIONAL   must stay at or above min_pass
#   declined UNIMPLEMENTED                     tolerated and counted
#   hard     FAILED / WRONG CODE / UNCLEAN     always fatal, whatever the count
#
# Python does the counting; jq is not assumed.
summary="$(python3 - "$indexfile" <<'PYEOF'
import json, sys, collections

with open(sys.argv[1], encoding='utf-8') as f:
    report = json.load(f)

passing = declined = hard = 0
buckets = collections.Counter()
hard_cases = []

for agent, cases in report.items():
    for case, info in cases.items():
        behavior = info.get('behavior', 'MISSING')
        buckets[behavior] += 1
        if behavior in ('OK', 'NON-STRICT', 'INFORMATIONAL'):
            passing += 1
        elif behavior == 'UNIMPLEMENTED':
            declined += 1
        else:
            hard += 1
            if len(hard_cases) < 12:
                hard_cases.append('%s %s' % (case, behavior))

total = passing + declined + hard
print('PASSING=%d' % passing)
print('DECLINED=%d' % declined)
print('HARD=%d' % hard)
print('TOTAL=%d' % total)
print('BUCKETS=%s' % ', '.join('%s %d' % (k, v) for k, v in sorted(buckets.items())))
print('HARDCASES=%s' % '; '.join(hard_cases))
PYEOF
)" || { echo "Could not parse $indexfile" >&2; exit 1; }

passing=$(echo "$summary"  | sed -n 's/^PASSING=//p')
declined=$(echo "$summary" | sed -n 's/^DECLINED=//p')
hard=$(echo "$summary"     | sed -n 's/^HARD=//p')
total=$(echo "$summary"    | sed -n 's/^TOTAL=//p')
bucketline=$(echo "$summary"  | sed -n 's/^BUCKETS=//p')
hardcases=$(echo "$summary"   | sed -n 's/^HARDCASES=//p')

echo
echo "Autobahn (client): $passing/$total passing, $declined declined (UNIMPLEMENTED), $hard hard failures"
echo "  verdicts: $bucketline"
echo "Full HTML report: $repdir/index.html"
echo

if [ "$hard" -gt 0 ]; then
    echo "FAIL: $hard hard failure(s): $hardcases" >&2
    exit 1
fi

if [ "$passing" -lt "$min_pass" ]; then
    echo "FAIL: $passing passing is below the floor of $min_pass." >&2
    exit 1
fi

if [ "$min_pass" -gt 0 ] && [ "$passing" -gt "$min_pass" ]; then
    echo "NOTE: $passing passing is ABOVE the floor of $min_pass. Raise min_pass in this script"
    echo "      so the improvement cannot be lost again without a failure."
fi

echo "Autobahn (client): at or above the floor ($passing >= $min_pass), no hard failures."
