# Testing against the Autobahn TestSuite

[Autobahn|TestSuite](https://github.com/crossbario/autobahn-testsuite) is the canonical RFC 6455
WebSocket conformance suite. It runs 517 cases — framing, fragmentation, UTF-8 handling, the
close handshake, and `permessage-deflate` (RFC 7692) across a dozen parameter sets — and it runs
them in **both directions**, which is why this repository has two drivers.

```bash
tests/autobahn.sh              # fuzzingclient  vs. our SERVER   → 481/517
tests/autobahn-client.sh       # fuzzingserver  vs. our CLIENT   → 445/517
```

Both take `--no-build`, and both gate on a floor in the nightly. The only prerequisite is Docker;
the suite ships usably only as an image, because the native `wstest` is legacy Python 2.

`WebSocketServer` and `WebSocketClient` are separate implementations inside one subsystem, so
certifying one says nothing about the other. Until 2026-09-23 only the server had ever met a
foreign suite, while Hermod's WebSocket README quoted client numbers that no command in any
repository could reproduce.

## Why this suite belongs in *this* repository

Autobahn speaks WebSocket over an **HTTP/1.1 Upgrade handshake** — which is exactly what this stack
does. The whole path is under test here: handshake, framing, compression, close.

That is not true of the HTTP/2 sibling, which also runs Autobahn. Autobahn does not speak RFC 8441
(WebSocket over HTTP/2), so there the suite is pointed at a plain-TCP tunnel behind an HTTP/1.1
handshake and what it certifies is the framing layer alone.

The two are also not the same code. Hermod carries **three separate WebSocket implementations**:

| | Size | Covered by Autobahn |
|---|---|---|
| `HTTP1/WebSocket/` | 24 files, ~12 000 lines — own `WebSocketFrame`, own `WebSocketPerMessageDeflate`, server + client + applications | **this driver, since 2026-09-22** |
| `HTTP2/WebSocket/` | 6 files, ~860 lines | the HTTP/2 sibling's nightly |
| `HTTP3/WebSocket/` | 4 files — a byte-identical copy of the HTTP/2 one | nothing, but see below |

Until this driver existed, the widely-quoted "Autobahn 517/517" certified the *smallest* of the
three, and the largest — the one with the production server, client and applications on top — was
covered by nothing.

The HTTP/3 copy still has no suite pointed at it, but it is no longer uncovered on the point this
page is about: since 2026-09-23 `HermodTests/HTTP2/WebSocketDeflateNegotiationTests` asserts one
table of 21 extension offers against **both** the HTTP/2 and the HTTP/3 copy of `WebSocketDeflate`,
and compares the two against each other, so the negotiation cannot drift between them again
unnoticed.

## The target

`Demo/Program.cs` has served the target all along: a WebSocket echo server on `:8081`, with the
comment *"the Autobahn fuzzingclient target"*. It simply was never driven.

`tests/autobahn.sh` starts the demo host itself and stops it again, and deliberately **omits
`--fast-timeouts`**, which `tests/run-tests.sh` does pass. That flag shortens the demo's read
deadlines so the timeout harness resolves in seconds; several Autobahn cases pause mid-message on
purpose, and a shortened deadline would close those connections and report our own test
configuration as a conformance failure.

## The server side: fuzzingclient against our echo server — 481 / 517

Measured 2026-09-22, the first time this stack was ever pointed at the suite.

| Verdict | Count |
|---|---|
| `OK` | 476 |
| `INFORMATIONAL` | 3 |
| `NON-STRICT` | 2 |
| `UNIMPLEMENTED` | **36** |

**Everything except compression parameter negotiation passes.** All 301 non-compression cases were
clean on the very first run, before anything was changed — which is a real result for 12 000 lines
that no foreign suite had ever touched.

### What the first run found

Sections 12 and 13 — all 216 cases — came back `UNIMPLEMENTED`, because the demo never offered
`permessage-deflate`. `AWebSocketServer.EnablePerMessageDeflate` exists and is documented as
*"Disabled by default"*, which is the right default for a library and the wrong one for a
conformance target: the extension is implemented (`WebSocketPerMessageDeflate.cs`, 351 lines) and
was simply not switched on. One line in the demo took the score from 301 to 481.

### What remains: `server_max_window_bits = 9`, and it is correct behaviour

The 36 that are still `UNIMPLEMENTED` are sections **13.3** and **13.5**, and the pattern is exact:

| Case | What the client actually offers | Result |
|---|---|---|
| 13.1, 13.2 | no `server_max_window_bits` | OK |
| 13.4, 13.6 | `server_max_window_bits=15` | OK |
| **13.3, 13.5** | **`server_max_window_bits=9`** | **UNIMPLEMENTED** |
| 13.7 | a list including 9, but also an offer without it | OK — the server takes the other offer |

Read off the wire, from the `httpRequest` recorded in each case report — not inferred
from the case description, which names the parameter only as "requestMaxWindowBits".

`server_max_window_bits=N` is the client telling the **server** to cap its own compression window.
.NET's `DeflateStream` exposes no control over `windowBits`, so the server cannot comply with 9 —
and RFC 7692 §7.1.2.1 says a server that cannot satisfy an offer must **decline** it, falling back
to no compression. That is exactly what `TryNegotiateAsServer` does, and `UNIMPLEMENTED` is
Autobahn's accurate word for "the server declined the extension for this offer" — not `FAILED`.

**So there is nothing to fix here.** An earlier version of this file named the parameter
`client_max_window_bits` and suggested the HTTP/2 sibling handled it better because it reported
517/517. Both halves were wrong. The parameter is `server_max_window_bits`, and the sibling's
higher score came from the opposite of a better implementation: its `WebSocketDeflate.ShouldAccept`
accepted any offer whose value merely contained the string `permessage-deflate`, without parsing
the parameters at all. Faced with `server_max_window_bits=9` it answered "accepted" and then
compressed with a 15-bit window — which a client that had allocated a 9-bit inflate window could
not decode. Autobahn does not catch that, because Python's zlib inflates with a large window
regardless.

**That is now settled, and it settled in this file's favour.** Hermod `eb7bf410` taught the
sibling's `ShouldAccept` to parse the offer, `8405935e` mirrored the fix into the HTTP/3 copy and
pinned both with a test, and the HTTP/2 conformance repository bumped its pin on 2026-09-23. Its
Autobahn run now reports **481/517** with the same verdict breakdown as this one, to the digit:
476 `OK`, 3 `INFORMATIONAL`, 2 `NON-STRICT`, 36 `UNIMPLEMENTED`. Its floor was lowered from 517 to
481 deliberately, with the reason recorded in its `autobahn.sh`.

Two implementations written independently of each other — 24 files against 6, sharing no code —
converging on the same number against the same 517 cases is a stronger statement than either of
them scoring 517. `TryNegotiateAsServer` here was right the whole time; what changed is that the
sibling stopped disagreeing with it.

## The other direction: `fuzzingserver` against our client — 445 / 517

`tests/autobahn-client.sh` inverts the topology. There the suite connects to our echo server;
here the suite **listens** and `tests/autobahn-client/` — a driver over Hermod's
`WebSocketClient` — connects into it, case by case.

The fuzzingserver protocol is three kinds of connection: `/getCaseCount` returns the number of
cases, `/runCase?case=N&agent=A` runs one case against whatever connects (the client must echo
every message back with its type preserved, and the server hangs up when the case is done), and
`/updateReports?agent=A` makes the server write the report. A case is one connection, and "the
case ended" is "the server hung up".

| Verdict | Count |
|---|---|
| `OK` | 440 |
| `INFORMATIONAL` | 3 |
| `NON-STRICT` | 2 |
| `UNIMPLEMENTED` | **72** |
| **hard failures** | **0** |

Measured 2026-09-23, the first time this client was ever pointed at the suite. **Zero hard
failures**: everything the client attempts, it gets right — 445 of 517 on the first run, with no
change to the library.

### The 72 declines, and why they are not the server's 36

The server's 36 and the client's 72 look like the same finding and are not.

The 72 are sections **13.3, 13.4, 13.5 and 13.6**, eighteen cases each, and they are declined by
the **suite**, not by us. Read off the wire from each case report: those sections configure the
fuzzingserver to expect a specific client offer.

| Section | The offer the suite expects | Result |
|---|---|---|
| 13.1, 13.2 | `requestMaxWindowBits = 0` — no such parameter | OK |
| **13.3, 13.4** | `server_max_window_bits` = **9** / **15** | **UNIMPLEMENTED** |
| **13.5, 13.6** | the same, plus `client_no_context_takeover` | **UNIMPLEMENTED** |
| 13.7 | a list, one entry of which carries no parameter | OK — that entry matches |

Our client offers the fixed constant `WebSocketPerMessageDeflate.ClientOfferHeader`:

```
Sec-WebSocket-Extensions: permessage-deflate; client_no_context_takeover; server_no_context_takeover
```

It never carries `server_max_window_bits`, so in 13.3–13.6 the suite answers with **no**
`Sec-WebSocket-Extensions` header at all and the compression those sections wanted to exercise is
never negotiated. Nothing is wrong on the wire. What is missing is an offer we do not know how to
make.

So the two numbers are opposite ends of one fact. `DeflateStream` exposes no control over
`windowBits`, which means this stack can neither *honour* a constrained window (the server's
RFC-required refusal, 36 cases) nor meaningfully *request* one (the client's narrow offer, 72
cases). Making the client offer configurable would be the fix for the second half; the
`HTTPRequestBuilder` hook on `WebSocketClient` already lets a caller replace the header by hand,
so the gap is "not offered as a feature" rather than "impossible".

## In CI: the nightly, gated on a floor

[`.github/workflows/nightly.yml`](../.github/workflows/nightly.yml) asks for this every night at
03:37 UTC on `ubuntu-latest` — and gets it at about 10:00 UTC, GitHub's scheduler running all four
repositories of the family some six hours late and in order; see the comment on the `cron` line. It
**fails on the result** — a nightly that reports a number
without failing on it is a report nobody reads. It is not in the push gate because of how the
suite is *acquired* rather than how it behaves: Autobahn ships usably only as a Docker Hub image,
and a registry rate limit turning a push red would teach people to ignore the gate.

The gate is a **floor, not a target**. `min_pass` in `tests/autobahn.sh` is 481, and the run
counts three buckets rather than two:

| Bucket | Verdicts | Effect |
|---|---|---|
| passing | `OK`, `NON-STRICT`, `INFORMATIONAL` | must stay at or above `min_pass` |
| declined | `UNIMPLEMENTED` | tolerated and counted — it is the RFC-required refusal, not a defect |
| hard | `FAILED`, `WRONG CODE`, `UNCLEAN` | **always fatal**, whatever the count says |

So the floor can only ever absorb a change in how many extension offers we decline. It cannot
launder a real failure into a pass, which is what made 481 gateable at all.

The alternative was excluding sections 13.3 and 13.5 to buy a green badge. That is the worse
trade: an exclusion hides the cases, a floor keeps counting them — and an allowance outlives the
reason it was granted. When the number goes *up*, the script says so out loud and asks for the
floor to be raised; a floor nobody raises is a ratchet that has rusted.

Both drivers are gated the same way, in two jobs rather than two steps of one — they bind
different ports and run for minutes each, and a failure in one should not cost the other its
result:

| Job | Driver | Floor |
|---|---|---|
| `autobahn` | `tests/autobahn.sh` | 481 |
| `autobahn-client` | `tests/autobahn-client.sh` | 445 |

### When the suite writes no report: a red leg about a race

The nightly of **2026-10-03** failed the `autobahn-client` leg, and nothing was wrong with the
client. From the log:

```
09:35:11.312  Asking the fuzzingserver to write its reports...
09:35:11.324  Ran 517 cases. Stalled: 0, threw: 0.
09:35:11.466  No index.json in .../reports-client -- the suite never wrote a report
```

`/updateReports` came back in **11 ms** for a 517-case report, and the driver checked for the file
**142 ms** after that. All 517 cases had run, none stalled, none threw. The leg was red about a
race, in a step that cannot distinguish "the verdict is bad" from "there is no verdict".

Both halves of that are now fixed in [`tests/autobahn-client.sh`](autobahn-client.sh):

- it **waits** for `index.json`, up to 120 s, polling twice a second, and readiness is *"it
  parses"* rather than *"it exists"* — a half-written report exists too, and would come apart in
  the parser with a message about JSON instead of about timing;
- a report that never arrives exits **3** rather than 1, and says in so many words that this is not
  a verdict about the client.

The server-side driver keeps its single existence check, and the asymmetry is the container
lifecycle rather than an oversight: there `docker run` is in the foreground, so the suite has
finished and the container has exited before the check runs. Here the container stays up and
serving while our driver drives it, and the report is written after `/updateReports` returns.

**The race did not reproduce locally** — 445/517 again, and the new "the report took *N*s" line did
not print at all, the file being there on the first look. A fix whose trigger will not reproduce is
a fix that has not been exercised, so the loop was driven directly against the four states it has
to tell apart: a report already there (ready at once), none at all (times out, 3), a half-written
one (times out, 3), and one that appears after three seconds (**ready after 3.0 s**). The last is
the case the nightly needed.

That test also found something the suite run never would have. The readiness probe failed on *all
four* states at first, including the one that should pass immediately — because on Windows
`command -v python3` finds the Microsoft Store stub in `WindowsApps/`, which prints an
advertisement and exits 49 instead of running Python. In the wait loop that reads as "the report is
not ready yet", for two minutes, and then as "the suite wrote no report": a wrong answer rather
than a missing one. So the script now asks python3 to *run* rather than to exist, up front, where
all three of its uses are covered at once.

### When the suite stops serving: a count that could not go down

The scheduled nightly of **2026-10-08** failed the same leg, with the same commit, runner image
and fuzzingserver image digest that had been green the three nights before. Case 500 — 13.7.1,
a thousand compressed messages — took about 35 s where a 13.7 case takes one, and after it the
fuzzingserver served nothing. Its own log, unbuffered, ends at `Running test case ID 13.7.1`.
The driver nevertheless went through the remaining seventeen cases in 80 ms, printed
`Ran 517 cases. Stalled: 0, threw: 0.`, and the script waited 120 s for a report that
`/updateReports` had never reached the server to request.

The 80 ms was the driver's defect. `WebSocketClient.Connect()` does not throw when the
connection or the handshake fails: it returns the failure response, or a synthetic
`400 Timeout ... reached`, and leaves the client disconnected. The driver ignored that return
value and read "not connected" as "the server has hung up, the case is done", so a case that
never reached the server counted as one that ran and finished. "Stalled: 0, threw: 0" was a line
that no failure of the server could change.

Now a case counts as begun only when its handshake answers **101**. The first one that does not
stops the run, since every case after it would fail the same way. The driver says where, and
exits **4** without asking for a report: a server that came back would write a report of a
partial run, and the floor would read its count as a verdict about the client. The script turns
4 into **3** at once, without the two-minute wait. `/updateReports` checks its own handshake, too.
And the script now prints the container's state on every run — status, exit code, `OOMKilled` —
which the container was started without `--rm` to preserve and which nothing had ever read.

**Tested by causing it.** The fuzzingserver ran locally on a slice through section 13.7, and its
container was `docker kill`ed once 13.7.3 had started:

| | before | after |
|---|---|---|
| driver | `Ran 23 cases. Stalled: 0, threw: 0.` | `case 503: never connected — the handshake answered HTTP 400`, then `8 of 23 cases ran, 15 did not` |
| container | not recorded | `status=exited exit=137 oomkilled=false` |
| script | 120 s wait, "the suite wrote no report", exit 3 | "stopped accepting connections", exit 3 |
| time | 128 s | 8 s |

The case the kill lands in still counts as finished. From the client's side, a server that dies
mid-case and one that closes at the end of it look the same. The case after it is where the
difference shows.

**Why the fuzzingserver stopped: not killed.** No traceback in its log, and cases failing
within milliseconds afterwards, had suggested a process killed from outside — an inference,
which the next failure refuted. On **2026-10-21**
([39572449206](https://github.com/Vanaheimr/HTTP1ConformanceTests/actions/runs/39572449206)),
the first red night since the fix and one of nineteen nights with this driver, the leg reported:

```
case 503: received 179, echoed 179, queued 0
case 503: still connected after 120s — disconnected by us
case 504: never connected — the handshake answered HTTP 408 - Request Timeout
The fuzzingserver stopped accepting connections at case 504: 503 of 517 cases ran, 14 did not. Stalled: 2, threw: 0.
fuzzingserver container: status=running running=true exit=0 oomkilled=false restarts=0 …
```

The container was **running**, never OOM-killed, never restarted. And its own log's last line is
`Running test case ID 13.7.5` — case 504. It had accepted the connection and begun the case, and
then not answered the opening handshake in the 89 s our client waits. The cases before it were
already slow. 13.7.1 to 13.7.3 took about a minute and a half, where they take seconds locally.
13.7.4 stalled after 179 of its messages, every one of them echoed. Case 427, which is 13.2.18,
had stalled the same way three minutes earlier, with 954 received and 954 echoed. That is a
process alive and not getting through its work. It is not a dead process, and it is not our send
side.

The pattern holds across all three red runs. The manual re-run of 10-08 stalled at 427 and then
in 13.7 too, and the scheduled one stopped at 13.7.1. These are the sections where the suite
compresses its largest messages, a thousand per case in 13.7, in Python on a two-core hosted
runner. That fits a server that falls behind and does not recover, but it is still an inference.
What is no longer open is that nothing kills it.

### When the kernel does kill it: 2026-11-01, and the suite's own memory

The other side, and this time the line came out the other way. The scheduled nightly of
**2026-11-01** ([41298989967](https://github.com/Vanaheimr/HTTP1ConformanceTests/actions/runs/41298989967))
failed the server leg in case 13.4.13:

```
fuzzingclient was killed (SIGKILL, exit 137) before the 1200s cap.
demo host (pid 2917) was still alive at this point.
container state: exit=137 oom-killed=true error=""
```

The first `oom-killed=true` in 37 nights of this leg, on the runner image, the suite image
(`519915fb…`) and the Hermod pin that had been green the night before. The re-run of the job was
green, 481/517, and slower than the red run, so a slow runner alone does not explain it.

Where the memory goes, measured locally over a whole run, the container by `docker stats` and the
demo host by its RSS, every two seconds:

| | fuzzingclient | demo host |
|---|---|---|
| up to 9.x | up to 235 MiB | 100–240 MB |
| after 12.1 | **2.9 GiB** | 120 MB |
| 13.4 | 3.4 GiB | 125 MB |
| the end | **3.6 GiB** | 118 MB |

It is the suite's own anonymous memory, not page cache: capped at 300 MiB, the container's
`memory.stat` showed 270 MiB anonymous and 4 MiB of file pages, with 2 GiB already in swap by the
end of 12.3. It grows through the compression sections and gives nothing back. The demo host stays
flat. But GitHub gives a public repository's `ubuntu-latest` 16 GB, and 3.6 GiB does not reach that.
What held the rest at 10:55:46 could not be reconstructed, because nothing was recorded at the
moment of the kill.

That paragraph called it the suite's Python heap. **It is not**, measured 2026-11-19. `wstest`
runs on PyPy 2.7, and PyPy honours `PYPY_GC_MAX`: at 100 MB a test allocation raises
`MemoryError` at 107 MiB. A whole server run with `PYPY_GC_MAX=1GB` still peaked at 3 594 MiB,
against 3 607 MiB without, 481/517 as before. So most of it lies outside the GC heap. A fixed glibc mmap threshold
(`MALLOC_MMAP_THRESHOLD_=65536`) cut 12.1 on its own from 1 749 MiB to 1 068 MiB, and let the
memory go down again between cases. A whole run peaked at 3 463 MiB on the server against 3 607 and
3 692 without, and at 2 846 MiB on the client against 3 551: about 5 % and 20 %, one run each, and
nowhere near the factor of four between this machine and the runner. It was left out, so that the
first curves from the runner show the suite as it was on the nights it died. Splitting the run into
several `wstest` processes would not help much either: one compression section on its own climbs
to about 3 000 MiB.

That left the question the three red nights of November asked unanswered, until 2026-12-05 (below): why the same suite
reaches 15 000 MiB on the runner when it reaches 3 600 MiB here. They died in 13.4.13 (twice,
server) and 13.2.17 (client), at 14 516–15 147 MiB, with the demo at 30 MiB. Both drivers now sample the
container every five seconds, with the case it is on, keep the samples as `wstest-memory.tsv`
beside the report, and print a peak per section at the end of every run:

```
suite memory, peak 3692 MiB over 82 samples; per section (MiB):
  5.x 68  9.x 227  12.1 2476  12.2 2795  12.3 2824  12.4 2838  12.5 2844  13.1 3391  13.2 3422
13.4 3500  13.6 3646  13.7 3692
```

That one is local. The next red night will have a curve next to its OOM report, and a green
night a curve to compare it with. The summary is diagnostic only: when it fails, it says so and
the run goes on, because under `set -e` a broken `awk` would otherwise end the server driver
before it read the report. That happened once, in the first run with the sampler.

So both drivers now ask the kernel. When the container's state says it was OOM-killed, they print
`free -m` and a digest of the kernel's last OOM report: the task that invoked the killer, the eight
largest tasks with their resident size, the constraint, and the kill. `dmesg` needs root on
GitHub's runner, so it falls back to `sudo -n`; where neither works it says so rather than printing
nothing. Forced locally, with the container capped at 300 MiB:

```
kernel OOM report, the last one:
  wstest invoked oom-killer: gfp_mask=0xcc0(GFP_KERNEL), order=0, oom_score_adj=0
  largest tasks at that moment, resident:
        333 MiB  pid 5606     wstest
  oom-kill:constraint=CONSTRAINT_MEMCG,…,task=wstest,pid=5606,uid=0
  Memory cgroup out of memory: Killed process 5606 (wstest) total-vm:683160kB, anon-rss:304768kB, …
```

The constraint line is the distinction the nightly lacked. `CONSTRAINT_MEMCG` is a container that
hit its own limit; `CONSTRAINT_NONE` with `global_oom` is a machine that ran out, and the task
table then says who else was holding memory.

Forcing it took a detail worth keeping. Docker in WSL cannot limit swap ("Your kernel does not
support swap limit capabilities"), so `--memory` alone produced a container that swapped and
crawled rather than one that was killed. Writing `0` to the container's own `memory.swap.max` in
`/sys/fs/cgroup/docker/<id>/`, as root and for that cgroup only, made the kill land in seconds.
The client driver was tested the same way: its `fuzzingserver`, capped at 200 MiB, was killed at
case 275, and the report followed the container line.

### The answer, 2026-12-05: the CPU sizes PyPy's nursery

Two more nights died the same way, the client on 2026-12-04 in 13.2 and the server on 2026-12-05
in 13.4, both `global_oom`, and this time with curves. The suite was at 5 400 MiB after 12.1 on
the server and at 4 661 on the client, against 2 476 here, and grew from there to 14 940 and
14 540.

Hermod's permessage-deflate is always negotiated with `client_no_context_takeover` and
`server_no_context_takeover`, and without context takeover autobahn's `compress_deflate.py` makes
a new `zlib.compressobj` and `zlib.decompressobj` for every message. Each holds a few hundred KiB
of malloc that PyPy's GC does not count and that is released only when a minor collection frees
its wrapper. How often that happens is set by the size of the nursery, and PyPy sizes the nursery
from the `cache size` line of `/proc/cpuinfo`. Asked in the suite's own image with
`PYPYLOG=gc-set-nursery-size:-`, the file bind-mounted with the line changed:

| `cache size` in `/proc/cpuinfo` | nursery |
|---|---|
| 512 KB, this machine's AMD CPU | 4 MB |
| 32 768 KB | 16 MB |
| 49 152 KB | 24 MB |

An AMD CPU reports its L2 on that line and an Intel CPU its L3, and GitHub's runners are both.
A loop doing what `wstest` does per message, 54 000 times, peaked at 2 464 MiB with the default,
was at 7 808 MiB and still rising with 16 MB, and stayed flat at 214 MiB with 1 MB. Whole server
runs, 481/517 each time, the last three capped at 8 GiB without swap so that a runaway would kill
its own container and nothing else:

| `PYPY_GC_NURSERY` | after 12.1 | peak |
|---|---|---|
| `1MB` | 2 204 MiB | 2 851 MiB |
| unset, 4 MB here | 2 621 MiB | 3 605 MiB |
| `16MB` | 4 408 MiB | 5 578 MiB |
| `24MB` | 4 025 MiB | 6 916 MiB |

The client with `1MB` peaked at 2 865 MiB, against 3 551 on 2026-11-19.

So the CPU decides a large part of it, which would also explain why only some nights died; the
logs of those nights do not say which CPU they had. It is not all of it: 24 MB reached 6.9 GiB
here and the runner 15 GiB. Both drivers now pin `PYPY_GC_NURSERY=1MB`, which takes the CPU out of
it, and print the CPU and its `cache size` line above the memory summary, so the next night says
what it ran on. The 1 MB runs were not slower: 679 s for the server and 810 s for the client.

The ten nights after it, 2026-12-06 to 2026-12-15, ran on seven CPU models with five different
`cache size` lines, and the pin held on all of them, at 481/517 and 445/517 every time:

| `cache size` in `/proc/cpuinfo` | CPU | server peak | client peak |
|---|---|---|---|
| 512 KB | AMD EPYC 7763 | 3 238 MiB | 2 798, 2 811 MiB |
| 1 024 KB | AMD EPYC 9V74, 9V45 | 2 919–3 168 MiB | 2 584–3 188 MiB |
| 49 152 KB | Intel Xeon Platinum 8370C | | 3 017 MiB |
| 266 240 KB | Intel Xeon Platinum 8573C | 3 031, 3 202 MiB | |
| 491 520 KB | Intel Xeon 6975P-C, 6973P-C | 2 912–3 191 MiB | 3 006 MiB |

The spread within one CPU is as wide as the spread between them. Why 24 MB reached 6.9 GiB here
and the runner 15 GiB stays unexplained; with the nursery pinned, nothing depends on it any more.

What is left at 1 MB is the same zlib memory, waiting for a major collection instead of a minor
one. With `PYPYLOG=gc-collect-done` over section 12.1 alone, PyPy's own heap never passed about
25 MB in its arenas and 50 MB raw-malloced, and its next major collection was due at about 74 MB,
while the process held 1 320 MiB in glibc's `[heap]`. The wrappers that outlive the nursery are
freed only by a major collection, and the zlib state behind them does not count toward its
threshold. `PYPY_GC_MAJOR_COLLECT=1.2` instead of the default 1.82 brought 12.1 from 1 367 to
492 MiB and whole runs to 1 769 MiB (server) and 1 630 MiB (client), but the server run took
longer than the driver's 1200 s cap, and with a 24 MB nursery 12.1 still reached 4 708 MiB. So it
was left out: the nursery is the lever that matters, and 2.8 GiB fits any runner.

## When *we* are the one that fails: 12.4.18, and a log that said nothing

On 2026-09-23 the nightly's server job went red for the first time, on case **12.4.18** — "send
1000 compressed messages each of payload size 131072", the heaviest case in the suite at 128 MiB
of payload each way. Three other runs the same day passed it.

What the case report says, and it is worth reading precisely:

| | |
|---|---|
| `behavior` | `FAILED` |
| `duration` | 1504 ms — locally the same case passes in ~3700 ms |
| `txFrameStats` | `{"1": 717}` — the suite sent 717 text frames |
| `rxFrameStats` | `{"1": 716}` — it got 716 back, and **no** opcode 8 |
| `droppedByMe` | `false` |
| `wasNotCleanReason` | "peer dropped the TCP connection without previous WebSocket closing handshake" |

So: we echoed 716 of 717 messages correctly and then the connection was simply gone, with no
close frame, about 40 % of the way through a case that usually finishes. Not a hang — a drop.

**And the log said nothing.** `demo-host.log` was in the artifact, exactly as the section above
promises, and it contained the startup banner and not one further line. That is not because
nothing went wrong; it is because Hermod's servers take an `ILoggerFactory` and default it to
`NullLoggerFactory.Instance`. Only two code paths can end that read loop without a close frame,
and *both* log — one at Debug ("Read error on WebSocket connection"), one at Error ("Exception in
HTTP WebSocket server connection loop"). Both records were formatted into a null sink.

A file that exists, is collected, is named in the documentation, and is empty of everything that
matters is worse than no file: it answers "did we keep evidence?" with yes.

### The demo host now has a voice

`Demo/Program.cs` takes `--log[=<level>]` and passes a small console `ILoggerFactory`
(`Demo/ConsoleLogger.cs`, forty lines, no package) to all three servers. `tests/autobahn.sh`
starts it with `--log=debug`, and the demo also prints one line saying so — "was the instrument
even switched on" is a question a silent log cannot answer.

Debug rather than Warning, because the read-error path is a Debug record, and it costs nothing:
the WebSocket server has two Debug statements in total and logs nothing per frame.

Verified by running the full suite with it on: **128 warning records** where there had been none,
every one of them a correct refusal of a protocol violation the suite deliberately commits —

```
  18:18:06.566  WARN  WebSocketServer: WebSocket protocol violation from 127.0.0.1:56648:
                      Control frame payload length must not exceed 125 bytes!
  18:18:06.687  WARN  WebSocketServer: WebSocket protocol violation from 127.0.0.1:56726:
                      A frame has RSV2 or RSV3 set, but no such extension was negotiated!
```

The first attempt at this proof was inconclusive and worth recording: a two-case slice produced
no records at all, which looked like broken wiring. It was not. The Debug line that seemed
guaranteed — `RemoveConnection`, "Removing HTTP WebSocket connection with …" — is on a method
**nothing calls**. A passing case logs nothing because a passing case has nothing to say.

### Reproduction: failed, 14 attempts — and then the instrument answered

Stated plainly, because a mechanism that fits is not a mechanism that was demonstrated:

- 10 × section 12.4 (18 cases) with the demo host pinned to two CPUs, harsher than the runner's
  four: 18/18 every time, and not one warning in the log.
- 2 full 517-case runs, likewise squeezed: 481/517, 0 hard failures, 128 records each. A third was
  spoiled by a port collision with a slice run concurrently, and is not counted.
- 1 full run unconstrained: the same.
- The CI nightly of 2026-09-23 16:37, the first with the instrument switched on: green — and its
  artifact carries 151 log lines where the failing run of 13:35 carried 22. Its 128 records match
  the local runs exactly, which is a consistency check worth having: the same 517 cases provoke the
  same number of refusals on both machines.

So 12.4.18 is **not diagnosed**. What changed is that the next occurrence names itself: the
record is written, the level captures it, and the file is in the artifact. That is the same move
the HTTP/2 sibling made with `PYTHONUNBUFFERED` after two wrong diagnoses drawn from a flush
boundary, and for the same reason — an intermittent failure is worth one instrument, not three
hypotheses.

`tests/autobahn.sh --cases '12.4.*'` exists for the next attempt: it runs a slice in under a
minute instead of eight. A slice does not carry the floor — a floor is a statement about the
whole suite — but a hard failure in one is still fatal, which is the half that matters when
chasing one case.

### The next occurrence, 2026-09-24 02:37 — and it named itself

Case **12.5.15** this time, not 12.4.18, and the same signature to the letter: `FAILED`,
`droppedByMe: false`, no opcode 8 in either direction, "peer dropped the TCP connection without
previous WebSocket closing handshake", 3342 ms into a case whose own deadline is 480 s.

The log the previous entry added is what turned that into an answer. Three lines, one socket:

```
02:34:56.847   case 12.5.15 starts
02:35:00.198   dbug  Read error on WebSocket connection 127.0.0.1:41346.
               System.ObjectDisposedException: Cannot access a disposed object.
               Object name: 'System.Net.Sockets.NetworkStream'.
                 at WebSocketServerConnection.ReadAsync  …/WebSocketServerConnection.cs:706
                 at AWebSocketServer.RunConnectionAsync  …/AWebSocketServer.cs:1203
02:35:00.210   dbug  ATCPServer: Cleaned up stale client 127.0.0.1:41346.
```

`AWebSocketServer.cs:1203` is one of the exactly two paths that can end that read loop without a
close frame — the one the previous entry found logs at Debug. It is reached because something
disposed the socket underneath an in-flight read, and twelve milliseconds later the TCP server
says what that something was: its Warden reaped the connection as *stale* while the case was
running.

### The cause: a liveness check racing the reader it is checking on

`ATCPServer`'s Warden walks its active connections and closes the ones it believes are gone
(`ATCPServer.cs:570`). What it believes is `TCPConnection.IsConnectionClosed()`:

```csharp
return socket.Poll(0, SelectMode.SelectRead) &&
      (socket.Available == 0);
```

This is the textbook idiom for "has the peer vanished", and it is a **race against the
connection's own reader**. `Poll(SelectRead)` is true when the socket is readable — which means
either data has arrived *or* the peer closed. `Available == 0` is what separates the two. Between
those two statements the WebSocket read loop drains the socket, so the Warden sees "readable, and
nothing available", concludes the peer is gone, and calls `TCPClient.Close()` on a connection that
is very much alive.

Every property of the failure follows from that and none of them had to be guessed:

| observed | because |
|---|---|
| only under load | the window needs a reader actively consuming — section 12.x sends a thousand large compressed messages |
| intermittent, ~1 run in 4 | it is the gap between two statements |
| mid-case, never at a boundary | the Warden runs on its own timer, unrelated to case boundaries |
| no close frame | the socket is already disposed when the loop notices |
| `droppedByMe: false` | correct — the suite did not drop it; we did |
| silent until 2026-09-23 | the record is a Debug one, and the demo host logged into a `NullLoggerFactory` |

**The exposure is wider than WebSocket.** `AHTTPServer : ATCPServer` too, so the same Warden with
the same predicate watches every plain HTTP/1.1 connection this stack serves: a large download, a
keep-alive connection mid-body, an SSE stream. Autobahn found it because section 12 keeps a reader
busier than anything else this repository runs, not because WebSocket is special.

Recorded as **H-25**.

### The fix, and the verification that had to be thrown away first

The Warden no longer asks the socket. It asks the **handler task** — which it already held, and
already awaits two lines further down. Completed means the connection is finished and its entry can
go; running means the connection is owned, and the owner is what notices a peer that went away
(`AWebSocketServer` pings and tears down a silent peer; `AHTTPServer` has its idle and Slowloris
deadlines). The trade is in the safe direction: a half-open connection is now held until its handler
times out, rather than a live one being killed while it works. [Hermod#31](https://github.com/Vanaheimr/Hermod/pull/31).

**The end-to-end evidence did not carry it, and saying so is the point.** Forcing the Warden to a
one-second period — roughly five hundred chances per run instead of eight — and running sections
12.4 and 12.5:

| | |
|---|---|
| old criterion | 1 hard failure (12.4.8) in **4** runs |
| new criterion | 0 in **4** runs |

One in four is the base rate the nightly already had. Four clean runs of anything proves nothing
against it. And the first attempt at that table was worse than inconclusive: the two variants were
copied from Git Bash's `/tmp` while the script ran in WSL, so every `cp` failed silently, six runs
of one build were labelled three-and-three, and all six came back clean. It was caught only because
`cp` printed its errors. The rerun prints the md5 of the source file it installed on every line —
a label that carries its evidence instead of asserting it.

So the verification is a test that asks the predicate directly rather than hoping a 517-case suite
trips it: `HermodTests/TCP/ConnectionLivenessTests.cs` stands up a real `TCPEchoTestServer`, lets a
peer flood it so the handler is genuinely reading, and samples `IsConnectionClosed()` until it lies.
**It lies in 160–250 ms, five runs out of five.** It also asserts that the peer was still connected,
because a "closed" reading on a connection that had really closed would prove nothing at all.

That test asserts a defect deliberately, the way the curl matrix pins an expected failure: if it
ever fails, the predicate stopped lying and the Warden could go back to asking it.

Two further defects turned up in the same corner and are **not** fixed with it, one per commit:
`WardenCheckEvery` is a documented property that the check registration ignores (`EveryMinutes(1,
…)`), which is why the reproduction above needed a source edit rather than a constructor argument;
and `Warden.EverySeconds(N, …)` tests `timestamp.Minute % N` rather than `Second`. **H-26.**

## Reading the report

`tests/autobahn/reports/index.html` (server) and `tests/autobahn/reports-client/index.html`
(client) are the human-readable reports: per case, the frames exchanged and the verdict.
`index.json` beside each is what the scripts parse, and the per-case JSON files are where the
actual handshake is recorded — `httpRequest` and `httpResponse` per case, which is how the
`server_max_window_bits` story above was read off the wire rather than inferred from the case
descriptions, whose wording ("requestMaxWindowBits") names the parameter differently.

The demo host's own log is kept beside the server report as `demo-host.log`, because it is the
only view of a failure from our side of the wire — see the section above for what it took to make
that sentence true. For the client run the equivalent is the
fuzzingserver container's log, whose tail the script prints.
