# HTTP/1.1 Conformance Tests — Build Log

The chronological working notes for this repository: every step, the reasoning
behind it, what was found along the way, and how each thing was verified. For
the architecture and conventions see [`../CLAUDE.md`](../CLAUDE.md); for the
reader-facing specification matrix see [`../README.md`](../README.md); for the
work plan see [`../PLAN.md`](../PLAN.md).

Unlike the sibling repositories, this log does **not** start with "wrote the
stack". Hermod's HTTP/1.x implementation predates this repository by years. It
starts with finding out what is actually in it.

---

## 2026-08-13 — State analysis (A0)

### The starting position

The repository existed as two submodule pointers and a `redo.sh`. The question
was not "what should we build" but "what is already true", and the honest answer
turned out to be more interesting than expected in both directions.

**More is implemented than the sibling repos' framing suggested.**
`Hermod/HTTP1/` is ~55 000 lines across 100 files — a complete client *and*
server, chunked transfer coding in both directions and both roles, SSE with
history and replay, a full RFC 6455/7692 WebSocket subsystem, and 440 NUnit
tests. Two READMEs already sit next to the code. This was never a greenfield.

**Less is verified than the test count suggests.** All 440 tests are .NET
against .NET — Hermod against Hermod, Hermod against Kestrel/`HttpClient`. Two
stacks sharing a runtime also share assumptions, so the count measures internal
consistency more than conformance. Nothing external has ever been pointed at
this stack, and the Autobahn results quoted in the WebSocket README (296 + 242 +
126 + 126, 0 failed) are not reproducible from a clean checkout — they are a
claim about a run that happened somewhere, once.

That is the gap this repository exists to close, and it set the shape of the
plan: the third-party tracks are not a nice-to-have appendix, they are the point.

### Counting honestly

The first attempt counted `[Test` per file with grep and produced 424 — wrong,
because the pattern also matches `[TestFixture]` and `[TestCase(...)]`, which
are a class attribute and a parameterized case respectively, not tests. The
numbers in the README come from `dotnet test --list-tests` against this checkout
instead:

| Filter | Tests |
|---|---:|
| `Tests.HTTP.*` | **440** |
| the HTTP/1.x protocol regression selection (the filter in Hermod's own README) | **300** |
| `Tests.HTTP.WebSockets` | **42** |

Hermod's `HTTP1/README.md` recorded 295 for the regression selection on
2026-07-18; it has since grown to 300. Also worth noting: a bare
`--filter "FullyQualifiedName~WebSocket"` returns 60, because it picks up the
HTTP/2 (RFC 8441) and HTTP/3 (RFC 9220) WebSocket tests too. The README uses the
namespace-qualified filter for that reason.

`dotnet build` on the submodule: 0 errors, 358 warnings (pre-existing, mostly
`CS8604` nullability in `HTTPExtAPI.cs`).

### What the source said that the docs did not

The per-RFC matrix was built by reading the source, not the two existing
READMEs — which turned out to matter, because four things were not in them:

- **No content coding at all.** `Content-Encoding` and `Accept-Encoding` are
  typed header fields with nothing behind them: neither the client nor the
  server compresses or decompresses anything. Meanwhile
  `HTTP2/Core/HTTPContentCoding.cs` implements `br`/`gzip`/`deflate` complete
  with a zlib-vs-raw-deflate sniffer. The capability exists in the same
  assembly, one namespace over. (H-2)
- **`HTTPDigestAuthentication` is not RFC 7616.** It parses and emits
  `Digest base64(username):base64(secret)` — no realm, nonce, qop, nc, cnonce or
  response. The class name promises an interoperable scheme and delivers a
  bespoke one; `curl --digest` will never talk to it. A stray comment at line 46
  (`realm="example", nonce="xyz", …`) suggests the real thing was intended.
  (H-3)
- **Status-code gaps, including one outright bug.** `308` is absent entirely.
  `425` exists but is named `NoCode` with the description "No code" — a leftover
  from the old WebDAV draft in which 425 was unassigned; RFC 8470 has since
  defined it as *Too Early*. Also missing: `103`, `421`, `451`, `511`, `208`,
  `508`. (H-1)
- **`Forwarded` (RFC 7239) is unimplemented** and already marked `//ToDo` at
  `HTTP1/Request/HTTPRequest.cs:1125` — only `X-Forwarded-For` is typed.  (H-4)

One finding went the other way and is worth recording as a *positive*: there is
no `Upgrade: h2c` support anywhere in the HTTP/1 server. That is correct — RFC
9113 removed h2c upgrade from the standard — and its absence is a defence
against a real attack class. `h2csmuggler` is therefore in the plan as a test
that must find **nothing**, pinned as a regression rather than left implicit.

### Why the matrix has six markers instead of a checkmark

Writing the first draft with implemented/missing produced a document that lied
in both directions. "Hermod has a `Range` header field" and "Hermod serves `206
Partial Content`" are not the same claim, and neither is "Hermod deliberately
leaves `206` to the handler because it is an origin server, not a framework".

So the matrix distinguishes: tested (✅), implemented but only indirectly
verified (🟢), **typed but no policy applied** (🟡), **deliberately the
handler's job** (🔵), genuinely absent (❌), and out of scope (⬜). The middle
two carry the actual information. Without them, every design decision in the
stack reads as a defect — and with ~55 specs in the table, that would have
produced a document nobody could act on.

This has a direct consequence for A2 that is easy to get wrong later:
`h1semantics` will find no automatic `206`/`304`, and that is not a bug. The
demo's handlers implement those, and the harness verifies **the demo**.

### Tooling reconnaissance

HTTP/1.1 has no h2spec. There is no single canonical conformance suite, so
coverage has to be assembled from independent real-world consumers — which is
arguably better, since each brings its own strictness. What is actually
available here:

- **Two curls, and they complement each other.** Windows ships 8.21 built
  against Schannel with *no* HTTP/2 at all; WSL/Debian has 8.14 with
  nghttp2/nghttp3. The first is a pure HTTP/1.1 witness that cannot accidentally
  upgrade. The second is the more interesting test: a client that *could*
  upgrade but does not proves ALPN negotiation in a way the first never can.
- **Docker is in WSL/Debian** (26.1.5), not Docker Desktop — so Autobahn, the
  proxy matrix and http-garden are all reachable. The daemon is not running
  after a reboot (WSL has no systemd), so the runner scripts must start it. And
  since the demo host runs on Windows, containers reach it via the host IP, not
  `localhost` — a detail that would otherwise cost an hour in A5.
- Python 3, Node, `gh`, and a WSL `dotnet` are all present.

### Repository setup

Scaffolding modelled on HTTP2ConformanceTests: `LICENSE`, `.gitattributes`
(`*.sh` forced to LF so scripts survive a clone on Linux), `.gitignore`,
`HTTP1.slnx` (dependencies only for now — builds clean in 1.9 s), `README.md`,
`PLAN.md`, `CLAUDE.md`, this log.

Remotes follow the house convention: `origin` → GitHub, plus `git1`/`git2` on
graphdefined.com, upstream tracking on `origin/master`. Initial commit `df70c43`,
signed, pushed to all three.

---

## 2026-08-13 — The demo host (A1)

Three listeners — cleartext `:8080`, TLS `:8443` with a certificate generated at
startup, WebSocket echo `:8081` — and fourteen routes, registered identically on
the cleartext and TLS APIs so a harness result never depends on which port it
happened to hit.

### Why the routes look the way they do

They deliberately mirror the HTTP/2 demo's surface (`/`, `/echo`, `/large`,
`/slow`, `/files/…`, `/secret`, `/search`, `/events`), so the two conformance
suites stay comparable, plus the HTTP/1-specific ones the h2 demo has no need
for: `/chunked`, `/trailers`, `/expect`, `/redirect/{code}`, `/status/{code}`.

`/files/resource.txt` serves fixed content with a **fixed** ETag and
`Last-Modified` (`"hermod-h1-demo-resource-v1"`, 2026-01-01). A demo whose
validator changes per run cannot be asserted against, and conditional-request
tests are exactly the ones that would silently start passing for the wrong
reason.

`308` is missing from `/redirect/{code}` — not an oversight, there is no
`HTTPStatusCode` for it (H-1). The route falls back to `302`. Once H-1 lands the
entry gets added and the harness picks it up.

*(H-1 landed 2026-09-23. The entry is in, and the harness did pick it up: two
checks in `h1semantics` and two in the curl matrix, which is where 257 became
261. See the entry of that date on the bookkeeping.)*

### The handlers implement semantics on purpose

`ServeResource` does conditional evaluation and Range slicing by hand — 304 with
validators and no body, 206 with `Content-Range`, 416 with `bytes */42`,
including the suffix form `bytes=-N`. This looks like it belongs in the library
until you remember the design: Hermod exposes the fields and applies no policy,
because the resource decides what its own preconditions mean.

Recording it here because it is the thing most likely to be "fixed" by a future
reader: a harness reporting *no automatic 206* is reporting a design decision.
The demo is the thing under test there, not the stack.

### Two findings, both from being the first outside consumer

**H-22 — a chunked response can silently produce an empty body.** Setting
`TransferEncoding = "chunked"` and a `ChunkWorker` yields a response with
perfectly correct headers and *nothing after them*. No exception, no log line.
The server dispatches the worker on `httpResponse.HTTPBodyStream is
ChunkedTransferEncodingStream` (`AHTTPServer.cs:731`), so the header field alone
is not the trigger — you must also pass
`ContentStream = new ChunkedTransferEncodingStream(request.NetworkStream!, true)`.

The existing regression tests all set both, which is why nothing caught it: they
were written by someone who already knew. Silent-empty-body is the worst of the
three possible behaviours here (wire it up implicitly, or fail loudly, or this),
so it is filed rather than merely documented.

**H-21 — `Accept-Ranges` is on the wrong side of the request/response split.**
It is defined in `HTTPRequestHeaderField`, but RFC 9110 §14.3 makes it a
*response* field; `HTTPResponse.Builder` has no property for it. The demo falls
back to the generic `SetHeaderField("Accept-Ranges", "bytes")`.

Both are exactly the class of finding this repository exists to produce. The
demo is the first consumer of these APIs that is not also a test written by the
author of the API.

### Verified end to end

Not "it compiles" — every route driven with curl 8.21 over `--http1.1` and
`--http1.0`, plus a hand-written raw-socket RFC 6455 handshake for the
WebSocket. The full transcript is in [`../Demo/README.md`](../Demo/README.md).
The results worth calling out:

- **HTTP/1.0 gets `Connection: close`** and HTTP/1.1 does not — the version
  negotiation is real, not cosmetic.
- **chunk extensions reach the wire** as `A;kind=demo;flag`, i.e. a token
  extension and a valueless one in the same chunk header — the two shapes RFC
  9112 §7.1.1 allows and a parser is most likely to conflate.
- **trailers arrive after the terminal chunk**, `0\r\nX-Demo-Checksum: deadbeef`.
- **`Expect: 100-continue`** produces `100 Continue` and *then* `200 OK` — two
  status lines on one connection, which is where clients most often break.
- **keep-alive** — three requests, `num_connects` 1/0/0.
- **WebSocket** — `101`, a correct `Sec-WebSocket-Accept` (verified against a
  locally computed SHA-1 of key + GUID rather than trusting the server's word
  for it), subprotocol `echo` negotiated, and the payload echoed back.

Build: 0 warnings, 0 errors.

---

## 2026-08-13 — The raw-wire harnesses (A2)

Six harnesses plus a diagnostic, on a shared `H1Core`, driven by
`tests/run-tests.sh`. **199/199 checks pass over both transports** — ~97 s
cleartext, ~300 s over TLS.

The runner is bash rather than PowerShell: CI runs on Linux, and Git Bash makes
the same script work on Windows. One script, no drift between two copies. (The
HTTP/2 repo maintains both variants and says so in its conventions; this repo
does not repeat that.)

`H1Core` exists because Hermod's own `HTTPRawSocketClient` is `internal` to
`HermodTests` and cannot be referenced from here — and because six copies of a
raw-socket client is how six subtly different raw-socket clients happen.

### The first run: 192/199, and none of the seven were what they looked like

Every one of the seven failures needed a decision — real finding, or harness
bug? Getting that wrong in either direction is expensive: filing a harness bug
upstream wastes someone's afternoon, and dismissing a real finding as "my test
is wrong" is worse. So each was reproduced by hand with `h1raw` before being
classified. The tally came out four harness bugs, two real findings, one demo
gap — which is roughly the ratio to expect when a harness is younger than the
thing it tests.

**Not a smuggling vulnerability (harness bug).** Two `h1attack` checks failed
with "smuggled request executed": a duplicate `Transfer-Encoding: chunked`
followed by `0\r\n\r\nGET /status/418`, and the 418 came back. It looks alarming
until you read the bytes: after a well-formed terminal chunk, those trailing
bytes *are* a legitimate pipelined request, and answering them is correct
HTTP/1.1. My assertion conflated "the bytes after the body were parsed as a
request" with "a desync occurred".

The deeper point is that a single origin server **cannot** exhibit a TE.TE
desync at all — smuggling is a disagreement between two parsers, and there is
only one here. What one server can be held to is that the boundary is
*deterministic*: refuse the message, or read it as chunked and treat the rest as
exactly one pipelined request. Never a third answer. The checks now assert that,
with a comment pointing at http-garden (A6) for the real differential.

The CL.TE and TE.CL checks stay as they were, and they are meaningful, because
RFC 9112 §6.1 forbids that combination outright: a smuggled request answered
*there* would prove the server picked one field and ignored the other.

**408 after 30 s (harness bug).** Two truncated-body checks failed because the
server was right and the harness impatient — a truncated body is not malformed,
the sender has merely stopped, so the only correct response is to wait out the
read deadline and answer 408. It did, at 30.0 s; the harness gave up at 3.

Rather than widen the windows and accept a two-minute suite, the demo gained
`--fast-timeouts` (3 s instead of 30 s), which the runner passes. That changes
how long the harness waits, not what it asserts: the claim is "an incomplete
message eventually yields 408", never a particular number of seconds. The
default run keeps Hermod's real defaults, so the demo stays representative.

**HTTP/1.0 keep-alive (demo gap, and a documentation lesson).** A `GET / HTTP/1.0`
with `Connection: keep-alive` was answered `Connection: close`. Hermod's README
says keep-alive is honoured "only when it is explicitly negotiated in both
directions", and `HTTP_1_0_KeepAlive_Is_Honoured_When_Negotiated_In_Both_Directions`
turns out to construct its server with `ConnectionType.KeepAlive` — so "both
directions" means the *response* has to opt in too, per handler. Defensible, and
security-conservative: HTTP/1.0 persistence is off unless the application asks.
The demo's `/` handler now asks. Note what did *not* change: the HTTP/1.0
request without a `Connection` field still gets `close`, which is the check that
proves the version logic is real rather than a blanket setting.

**HEAD is not derived from GET (H-23, real).** `HEAD /` returned `405` with
`Allow: GET`. RFC 9110 §9.3.2: "a server SHOULD support HEAD for any resource it
supports GET for". Worse than the 405 is the `Allow` — a client that consults it
to find out what *is* supported is told `GET` and not `HEAD`, which is the one
field that exists to prevent exactly that confusion. Filed upstream; meanwhile
every GET route in the demo registers `HEAD` by hand.

### Then the TLS run hung, which was the best bug of the day

With cleartext green, `--tls` never finished. `h1attack` sat there. The cause was
in the harness, and it is the kind that only shows up on one transport:

`SendAsync` had no deadline. These harnesses deliberately send payloads the
server is supposed to reject — and a server that rejects a large body *stops
reading it*. Over cleartext the socket then errors out almost immediately and
the write fails fast, hiding the problem entirely. Over TLS the extra buffering
means the write simply blocks once the send buffer fills, forever.

So the same code was correct-looking and broken depending on the transport,
which is a good argument for running the suite over both. `SendAsync` is now
bounded and treats a refused write as *data* (`WriteWasRefused`) rather than an
error — because for most of these checks, "the server stopped listening" is the
pass condition.

### And then the suite was too slow, for a reason worth writing down

At 236 s cleartext it was already tedious; TLS blew past ten minutes. The cause
was not TLS and not the server:

**HTTP/1.1 connections are persistent, so the server does not close after
answering.** A read that waits for the peer to close therefore waits out its
entire window on *every single check*. With ~200 checks and a 3 s default, that
is up to ten minutes of pure harness delay, and none of it measuring anything.

The fix is a real response reader — `ReadResponseAsync` returns as soon as the
response is complete *by its own framing*: bodyless statuses (1xx/204/304) and
HEAD replies immediately, chunked bodies at the terminal chunk, otherwise
`Content-Length` bytes, falling back to close-delimited. 236 s → 97 s, with TLS
finishing at 300 s.

HEAD needed an explicit flag: the reply carries a `Content-Length` describing
content it must not send, so a reader that trusts the field waits for bytes that
will never arrive. The response alone cannot tell you which method produced it —
only the caller knows.

One more measurement bug fell out of the same area: a check asserting "oversized
`Content-Length` is rejected without reading the body" was timing `ReadAsync`,
which meant it measured the harness's own window rather than the server's
latency, and reported exactly 10.0 s of a 10 s window. It now sends headers
only — not one byte of the declared 10 GiB — and measures with
`ReadHeadersAsync`, which returns on the header terminator.

### What the harnesses establish, and what they do not

Recorded in `tests/README.md` too, because it is the thing most likely to be
misread six months from now:

`h1semantics` verifies **the demo** as much as the library. The 304s, 206s and
negotiated variants come from `Demo/Program.cs`, because Hermod applies no
resource policy of its own by design. What these 63 checks can honestly
establish is that an origin server built on this library *can* implement RFC
9110 correctly — not that the library does it for you.

Build: 0 warnings, 0 errors. Both transports green.

---

## 2026-08-13 — The curl matrix (A3)

58 checks in `tests/curl-matrix.sh`, wired into the runner. The gate now stands
at **257/257 over both transports** — ~103 s cleartext, ~270 s TLS.

This is the first thing here that is not our own code. Everything before it
establishes something about an implementation written in this repository; curl
establishes that an independent one agrees.

### The checks that only a real client can make

Most of the matrix restates what the C# harnesses already cover, which is the
point — restated by a different implementation. Three go further:

- **`--anyauth`** makes curl probe, parse `WWW-Authenticate`, and choose a
  scheme. Passing means the challenge is not merely present but *parseable* by
  something that did not write it.
- **`--etag-save` / `--etag-compare`** round-trips the validator through curl's
  own store instead of a string we constructed and handed back to ourselves.
- **`-T -`** makes curl chunk the *request*: with no length known up front it
  must reach for `Transfer-Encoding`. A real client emitting real chunks is a
  different claim from our harness emitting hand-written ones.

One check is a **pinned expected failure**: `--digest` returns 401, because
`HTTPDigestAuthentication` is not RFC 7616 (H-3). Asserting the 401 rather than
skipping it means the day H-3 is fixed, the check turns red and says so. An
expected failure that is not asserted is just a gap nobody wrote down.

Also worth recording as a *negative* result: `--compressed` succeeds and returns
identity content with no `Content-Encoding`. The server has no codec at all
(H-2), and degrading cleanly rather than claiming a coding it cannot produce is
the correct behaviour for that gap.

### Three curl quirks, none of them ours

Each cost a failing check before being understood, and all three are curl's own
surface rather than anything on the wire:

- `%{http_version}` reports HTTP/1.0 as **`1`**, not `1.0`.
- `-o` applies **per URL**. With three URLs and one `-o /dev/null`, the second
  and third bodies land on stdout and contaminate `--write-out`.
- `--write-out` is emitted once per URL **with no separator of its own**, so a
  multi-URL format string has to supply one. The connection-reuse check now
  asks for `%{num_connects},` and expects `1,0,0,` — one connection, two reuses.

The Windows build also terminates `--write-out` newlines with CRLF, which would
make any multi-line expectation match on Linux and fail on Windows; the helper
strips CRs once so the checks stay identical across builds.

### The 41-minute hang, and what it was not

The TLS run appeared to hang and was left running far too long. It looked like
the A2 pattern — something that fails fast over cleartext and blocks over TLS —
and it was not. It was a single curl with no `--max-time`, connecting to a
listener whose process had died: the socket was still in LISTEN, owned by a PID
that no longer existed, so connections were accepted and then went nowhere.

Two lessons, both already learned once in A2 and not carried across the language
boundary:

- **Every request needs a deadline.** `curl-matrix.sh` now sets `--max-time` and
  `--connect-timeout` once in `$TIMEOUTS`, applied by every helper. With that in
  place the TLS run finishes in **26 s** — the same work that appeared to hang
  forever.
- **A wait loop needs a sleep and a bound.** An ad-hoc `until grep -q Ready; do
  :; done` spun a core for 53 minutes when the demo failed to start at all. The
  runner already does this properly (60 attempts, 0.5 s apart, checking the
  process is still alive); the shell one-liner did not.

### The bug the curl work uncovered in A2

Wiring the matrix into the runner turned `h1attack` red at 15/17 — two TE.TE
checks that had passed the day before, with nothing between them but the A2
performance work.

The cause was `ReadResponseAsync`, introduced to stop every check waiting out
its window: it returns at the end of the **first** complete response. That is
right for almost everything here and exactly wrong for the smuggling checks,
whose entire question is *did a second response appear*. A reader that stops
after the first can never see one.

So the two checks that still counted responses failed honestly — and the ones
asserting `DoesNotContain("418")` had quietly become **tautologies that pass
whatever the server does**. That is the worse half: a check that breaks tells
you something, a check that silently stops testing does not. Those now use an
explicit `ReadEverythingAsync`, with the reasoning written next to it, because
the fast reader will look like an obvious cleanup to someone in six months.

### The second curl, after all — and no firewall rule

The section below was written when the Debian leg was still skipped. It is kept
because the reasoning still holds for *why* it is opt-in; what changed is that
enabling it turned out to cost far less than expected.

Binding the demo to `0.0.0.0` (`--bind-any`, opt-in, default stays loopback) was
enough on its own: WSL's vSwitch reaches the host at `172.23.32.1` without any
firewall rule. So the system-settings change I had proposed — and asked for
sign-off on, since it opens a listener — was simply not needed. Worth recording
as a reminder to measure the actual barrier before negotiating about it.

`tests/run-tests.sh --wsl` now runs both curl builds: **315/315**.

Getting there cost three failures on the Debian leg, and **none of them were the
server**. All three came from running a Linux binary through Git Bash and
`wsl.exe`, which mangle arguments in two different ways:

- **MSYS path rewriting.** Git Bash turns POSIX-looking arguments into Windows
  paths — exactly right for the Windows curl (`$TMP/etag` must become
  `C:/Users/…/etag`) and fatal for the Linux one, which then wrote its ETag to a
  path that does not exist inside WSL and *silently saved nothing*.
  `MSYS2_ARG_CONV_EXCL='*'` switches it off for that leg.
- **Glob expansion on the far side.** `wsl.exe` hands its arguments to a shell,
  which expands them: `wsl -d Debian -- echo '*'` prints the repo's directory
  listing. So `--request-target '*'` became a list of filenames, and curl dialled
  out to whatever resolved — the transcript contains 400s from two *different*
  nginx versions that are not ours. Escaping it (`\*`) survives the expansion.

Both are needed together; either alone leaves the other. Stdin redirection is
untouched by both, which is why the `-T -` chunked-upload check kept working —
a pipe is not a path.

The same mangling had already left a landmine: a file literally named `nul` in
the repository root, 26 bytes containing a demo response body, created when
`-o /dev/null` was rewritten to `nul` and landed as a real file rather than the
null device. git cannot index it at all (`short read while indexing nul`), so it
broke `git add -A` outright. Deleting it needs the `\\?\` device prefix, and it
is now in `.gitignore` so an accidental one cannot break staging again.

None of this is conformance work. It is recorded because every one of these
presented as a failing conformance check first, and the cost of misreading one
as a server finding is an afternoon spent in the wrong repository.

### (historic) The Debian curl leg is skipped, deliberately visibly

Debian's curl 8.14 has nghttp2/nghttp3 and is the more interesting witness: a
client that *could* upgrade and does not proves ALPN negotiation in a way the
Windows build (no HTTP/2 at all) structurally cannot.

It does not run, because the demo binds loopback only and the WSL VM has no
route to it. The runner prints `SKIP … (loopback-only bind)` rather than
omitting it, since a silent skip is indistinguishable from a pass. Fixing it
needs the demo bound to all interfaces plus a firewall rule — not done on my own
initiative, since it opens a listener to the LAN. **A5 and A6 need the same
thing**, so it is one decision rather than three.

---

## 2026-09-22 — A gate, at last (A11)

Until this day nothing here ran automatically — no `.github` at all. The seven
harnesses and 257 checks happened when somebody typed the command, and the
HTTP/1.x tests that ship with Hermod were run by nothing in this repository:
`CLAUDE.md` documented the filter, and that was the whole of it.

Two legs, matching the siblings: `windows-latest`, and Debian 13 in a container
on an Ubuntu runner. `fail-fast` off, because "red on exactly one platform" is
the most valuable signal a two-leg matrix produces — in the HTTP/2 sibling that
signal turned out to be a real server bug rather than a platform quirk.

### The trailing dot in the filter is not cosmetic

Measured rather than assumed:

```
FullyQualifiedName~Hermod.Tests.HTTP     →  910 tests
FullyQualifiedName~Hermod.Tests.HTTP.    →  449
  … plus Tests.HTTPS.                    →  450 listed, 447 run
```

The obvious shorthand swallows `Hermod.Tests.HTTP2` and `Hermod.Tests.HTTP3` as
substrings and would gate the other two protocols under this repository's name.
`HTTPS` needs naming separately because `Tests.HTTPS.` does not contain
`Tests.HTTP.`. The HTTP/2 sibling learned this the expensive way, with a filter
that matched all 2085 tests in the assembly.

One runner for both legs. `run-tests.sh` is bash and runs under the Git Bash on
GitHub's Windows images, so there is no second implementation to drift.

### The step name counts harnesses, not checks

Deliberately, and it paid off the next day: the total is platform-dependent. The
curl matrix reported 58 checks against the Windows curl and 59 against Debian's,
so a hard-coded 257 would have been wrong on one leg immediately.

*Why* they differ went unexamined, and this comment is the only place the
asymmetry was recorded at all. Not chasing it down cost an hour the next day,
when a published figure had to be corrected twice — see the entry on the counts
below.

---

## 2026-09-22 — Autobahn against the server (A4, first half)

**481 / 517**, 36 declined, zero hard failures, against the demo host's
WebSocket echo server on `:8081`.

The widely-quoted "Autobahn 517/517" belongs to the HTTP/2 sibling, and what it
certifies there is `HTTP2/WebSocket` — six files, ~860 lines — driven through a
plain-TCP tunnel behind an HTTP/1.1 handshake, because Autobahn does not speak
RFC 8441. Hermod carries three separate WebSocket implementations and the
largest by far is this one: `HTTP1/WebSocket`, 24 files and ~12 000 lines, with
its own frame type and its own permessage-deflate. No foreign suite had ever
touched it.

The target needed no building. `Demo/Program.cs` has had that echo server all
along, with the comment "the Autobahn fuzzingclient target". It was never driven.

### What the first run found

All 301 non-compression cases passed before anything was changed, which is a
real result for code this size that nothing external had ever exercised.

Sections 12 and 13 — all 216 cases — came back `UNIMPLEMENTED`, because the demo
never offered permessage-deflate. `AWebSocketServer.EnablePerMessageDeflate`
exists and is documented "Disabled by default": the right default for a library
and the wrong one for a conformance target. One line in the demo took the score
from 301 to 481, and the existing suite was still 7/7 afterwards.

### The parameter I named wrong, and the conclusion I drew from it

The first write-up said `client_max_window_bits`. It is `server_max_window_bits`,
read off the wire from the `httpRequest` recorded in each case report rather than
inferred from Autobahn's case description, which calls it only
"requestMaxWindowBits":

```
13.3.1   permessage-deflate; … server_max_window_bits=9     UNIMPLEMENTED
13.5.1   permessage-deflate; … server_max_window_bits=9     UNIMPLEMENTED
13.4.1   permessage-deflate; … server_max_window_bits=15    OK
```

`server_max_window_bits=N` is the client capping the *server's* compression
window. `DeflateStream` exposes no `windowBits` control, so the server cannot
comply with 9, and RFC 7692 §7.1.2.1 *requires* declining an offer that cannot be
satisfied. `UNIMPLEMENTED` is Autobahn's word for "declined", not for "broken".

The comparison that went with it was backwards too. I had written that the HTTP/2
sibling "does accept 9", as though that were the better result. It accepted
anything whose value merely contained the string `permessage-deflate`, never
parsed the parameters, and would then compress with a 15-bit window against a
peer that had allocated a 9-bit inflate window. Autobahn does not catch it
because Python's zlib inflates with a large window regardless. 481/517 was the
stricter of the two results, not the weaker one.

That has since closed from the other side: the sibling was taught to parse the
offer, and its run now reports 481/517 with a breakdown identical to this one to
the digit — 476 `OK`, 3 `INFORMATIONAL`, 2 `NON-STRICT`, 36 `UNIMPLEMENTED`. Two
implementations written independently, 24 files against six, sharing no code,
converging on the same number against the same 517 cases. That says more than
either of them scoring 517 ever did.

### A floor, not a checkmark

Three buckets, because "not passing" is not one thing here:

```
passing    OK, NON-STRICT, INFORMATIONAL
declined   UNIMPLEMENTED — a refusal RFC 7692 requires rather than permits
hard       FAILED, WRONG CODE, UNCLEAN
```

The run fails on a single hard failure whatever the count says, or if passing
drops below the floor. So the floor can absorb a change in how many offers we
decline and can never launder a real failure into a pass. Excluding sections 13.3
and 13.5 to buy a green badge was the other option and is the worse one: an
exclusion hides the cases, a floor keeps counting them. The script also says so
when the number goes *up* — a floor nobody raises is a ratchet that has rusted.

### Diagnostics carried over rather than rediscovered

Four, taken from what the HTTP/2 sibling had to learn the hard way:
`PYTHONUNBUFFERED` so a hang names the real case instead of a flush boundary; a
run cap so a hang fails inside the script instead of eating the caller's whole
budget; `docker inspect` on the container's corpse to separate a kernel OOM kill
from anything else; and the demo host's own log kept beside the report.

Three of the four earned their keep. The fourth is the subject of the 12.4.18
entry below, because a log that is kept and empty is not a diagnostic.

*(The first nightly then died on line 3: the script had been committed mode
100644. Recorded because the failure looked like a harness bug for a minute and
was a file mode.)*

---

## 2026-09-23 — Autobahn against the client (A4, second half)

**445 / 517**, 72 declined, **zero hard failures**, on the first run this client
was ever pointed at the suite, with no change to the library.

The topology is the mirror of the server driver. There the suite connects to our
echo server; here the suite **listens** and `tests/autobahn-client/` — a driver
over Hermod's `WebSocketClient` — connects into it. The fuzzingserver protocol is
three kinds of connection: `/getCaseCount`, `/runCase?case=N&agent=A`, and
`/updateReports?agent=A`. A case is one connection, and "the case ended" is "the
server hung up".

### A4 was half done, and I called it done

Recorded because it is the failure this repository keeps catching in its own
numbers. Earlier that day I marked A4 complete in `CLAUDE.md` on the strength of
the server half alone, and dropped "server & client suites" from the README's
coverage row while replacing its stale figures. Two places then claimed a
finished track of which half had never been started, while `PLAN.md` still said
"A4 next" in two other places — the same repository disagreeing with itself in
both directions at once.

The half that was missing was the more interesting one, not the leftover:
481/517 certifies `WebSocketServer`, and `WebSocketClient` is part of the same
24-file subsystem, is not exercised by this repository's demo either, and was
therefore covered by no foreign suite at all.

### The 72 declines are not the server's 36

They are sections **13.3, 13.4, 13.5 and 13.6**, eighteen cases each, and they
are declined by the **suite**, not by us. Those sections expect a client offer
carrying `server_max_window_bits`; ours is the fixed constant
`WebSocketPerMessageDeflate.ClientOfferHeader`, which never carries it, so the
suite answers with no `Sec-WebSocket-Extensions` at all and the compression they
wanted to exercise is never negotiated. 13.1 and 13.2 expect no such parameter
and pass; 13.7 offers a list with one entry that carries none, and that entry
matches.

Nothing is wrong on the wire. The server's 36 and the client's 72 are the same
fact — `DeflateStream` exposes no window-size control — seen from its two
opposite ends: a refusal the RFC requires, and an offer we do not know how to
make.

### Two false leads, both in the measuring apparatus

Worth the space, because neither was in the thing being measured:

- The driver reported **HTTP 408** on the very first handshake, which reads
  exactly like a client bug. With `-p`, `docker-proxy` binds the host port the
  moment the container is *created* — seconds before `wstest` has loaded its spec
  and started listening inside — so a plain TCP connect succeeds against nothing.
  The readiness probe now performs a real handshake and waits for a 101.
- That probe then reported "never came up" against a server whose own log said it
  was ready. Autobahn answers a `Host` header without a port with
  `400 missing port in HTTP Host header`, and a probe looking only for 101 reads
  that as not-ready until it gives up.

### `OK` and `NON-STRICT` trade places between runs

The first local measurement was 440 `OK` / 3 `INFORMATIONAL` / 2 `NON-STRICT`;
the nightly reported 430 / 3 / 12. Both sum to the same 445 passing. The split
moves with timing, the total does not — worth knowing before someone reads a drop
in `OK` as a regression.

---

## 2026-09-23 — The 12.4 stalls, and a fix I cannot claim

Two red nightlies in a row on the client job, neither of them about conformance.

### The deadline was tighter than the thing it was driving

The first: case 500 — 13.7.1, a thousand compressed messages — was still
connected after the driver's 30 s deadline, so the driver hung up on it. That
forced disconnect left the fuzzingserver unable to serve the seventeen cases
after it, `/updateReports` wrote nothing, and the run reported no result at all.
**One case over its deadline cost 517 cases their report.**

30 s was never defensible: every case in sections 12 and 13 says "Timeout case
after 60 secs" in its own description, so the driver's deadline was tighter than
the thing it was driving, and a slow case could only ever be reported as a stall.
It is 120 s now, bounded from below by the suite rather than picked. Locally all
517 had finished with zero stalls, which is why this reached CI at all: a deadline
that is wrong by construction still passes wherever it happens to be generous
enough.

Two smaller fixes went with it — a stalled case settles for two seconds before the
next one starts, and `--first`/`--last` clear the floor, since a slice cannot
reach a number that counts the whole suite.

### Then it failed at 120 s, which rules out the deadline

Cases 12.4.12, 12.4.14 and 12.4.17 each sat past 120 s. They take 1.1 s, 2.1 s and
3.5 s on this machine, and all eighteen cases of section 12.4 run in 37 s. A
hundredfold gap is not a slow runner; it is a hang that a fast machine races past.
The first failure stalled at 13.7.1 and the second at three cases in 12.4, so it
moves: timing, not a case.

### The mechanism, and what was not established

The echo no longer happens inside the receive handler. It goes into an unbounded
`Channel` drained by a task of its own.

The old shape could deadlock by construction, and the comment above it asserted
the opposite — that awaiting the send inside the handler was what kept ordering
right. The read loop awaits that handler, so a blocking send parks the reader.
With a thousand messages of up to 128 KiB in flight the peer's receive buffer
fills while it is still sending; our write blocks on a socket nobody drains, and
we cannot drain theirs because we are parked inside the handler. A channel keeps
the order the handler saw and takes the send off the read path. Unbounded is
deliberate: bounding it would push the blocking back into the handler and rebuild
the deadlock one layer up.

**It did not reproduce.** Section 12.4 was run pinned to a single core with
`taskset -c 0`, against both the new code and the old, and both passed 18/18 in
~38 s. So the deadlock is a mechanism that fits the evidence, not a diagnosis that
was demonstrated. Calling it "the fix" would claim more than was measured.

So the branch that gives up on a case now prints what it was holding:

```
case N: received 1000, echoed 1000, queued 0
```

`received` far ahead of `echoed` means the send side is wedged, which is the
hypothesis above. The two close together means we are waiting on a peer that
stopped talking, which is a different bug entirely. The next occurrence decides
it instead of leaving it open.

In CI the stalls went from three to zero and the floor held exactly at 445. That
is the outcome, and it is still not the proof.

---

## 2026-09-23 — H-1 and H-2, the first Track B fixes upstream

Two findings fixed in Hermod rather than merely reported, shipped as
[Hermod#29](https://github.com/Vanaheimr/Hermod/pull/29) and pinned here the same
day. Track B had stood at 23 findings and none fixed since it was written.

### H-1: a status line that would have read `425 No code`

`HTTPResponseBuilder` builds the status line as
`{ProtocolName}/{ProtocolVersion} {Code} {Name}`, so `Name` is the reason phrase
**on the wire**. 425 was defined as `NoCode = new (425, "No code")`.

RFC 8470 assigns 425 to Too Early, and Hermod's own HTTP/2 stack already answers
425 for exactly that reason — it simply never went through `HTTPStatusCode` to do
it, which is how the misnomer survived. Renamed; no use of `.NoCode` exists
anywhere under `D:\Coding\Vanaheimr`, checked before breaking the API.

Nine codes added — 102, 103, 208, 226, 308, 421, 451, 508, 511. The finding named
seven; 102 and 226 came along because the goal is testable only as a set. After
this, every code in the IANA registry resolves to a defined field rather than to
the synthesized fallback, and "seven of nine" would have meant a coverage test
with two hand-written exceptions in it.

And a second defect, found by reading the file rather than by looking for it:

```csharp
public Boolean IsNotSuccessful
    => Code < 200 && Code >= 300;
```

No number satisfies both, so the property was a constant `false` for every status
code, 404 and 500 included. Nothing in these repositories calls it, which is why
it survived.

### H-2: the finding was half wrong

It read "no content coding for HTTP/1 bodies — neither client nor server
compresses or decompresses". The first half is not true: `SinglePageAppHandler`
has compressed static files on the fly for a long time, with `Vary` and
coding-specific entity tags. What was genuinely missing was **decoding**, in
either role.

`HTTPContentCoding` moved from `HTTP2/Core/` to `HTTP/General/`. It was already
being used from the shared tree — `SinglePageAppHandler.cs` carried a
`using …Hermod.HTTP2;` for no reason other than to reach it, which is the shared
layer depending on one version's layer. It is now wired into `AHTTPPDU`, so a
gzipped request body a handler receives and a gzipped response body a client
receives take the same path.

Three decisions worth naming:

- The coding list is undone in **reverse**. `Content-Encoding: gzip, br` means
  gzip was applied first and Brotli to its output (RFC 9110 §8.4). With one
  coding — every case in practice — the two orders are indistinguishable, which
  is why it is a test and not a comment.
- An unsupported coding is **refused** rather than passed through. Returning
  encoded octets as if they were the representation is the one answer that would
  actually be dangerous.
- The 64 MiB ceiling bites *during* decompression rather than after, or the
  memory is already gone by the time anyone looks at the size.

### Verified by breaking it, one assertion at a time

Fifteen tests. Reverting the `&&`, renaming Too Early back to "No code" and
moving 508 to 5080 fails six of the seven status-code tests; the seventh is the
duplicate-code test, which none of those three breakages should trip, and does
not. Walking the coding list forwards, dropping the `identity` filter and
ignoring the caller's ceiling each fail exactly one content-coding test and no
others. Restored: 1016/1016 across `Hermod.Tests.HTTP*`, which includes the
HTTP/2 tests that use the moved file.

What is still open is written down rather than left to be discovered: the client
offers no `Accept-Encoding` of its own and does not decode a *streamed* response
body, and there is no general server-side compression filter outside the SPA
handler. The streamed half belongs inside `HTTPBodyStream`, not after it, and
that path carries chunked, SSE, close-delimited and keep-alive cases.

---

## 2026-09-23 — 12.4.18: the server drops, and the log says nothing

The nightly's server job went red for the first time, on case **12.4.18** — "send
1000 compressed messages each of payload size 131072", the heaviest case in the
suite at 128 MiB of payload each way. Three other runs the same day passed it.

The report, read rather than summarised:

| | |
|---|---|
| `behavior` | `FAILED` |
| `duration` | 1504 ms — locally the same case passes in ~3700 ms |
| `txFrameStats` | `{"1": 717}` — the suite sent 717 text frames |
| `rxFrameStats` | `{"1": 716}` — it got 716 back, and **no** opcode 8 |
| `droppedByMe` | `false` |
| `wasNotCleanReason` | "peer dropped the TCP connection without previous WebSocket closing handshake" |

We echoed 716 of 717 messages correctly and the connection was then simply gone,
no close frame, about 40 % into a case that normally finishes. A drop, not a hang
— which is what rules out the read loop merely being slow.

### The instrument was there and switched off

`demo-host.log` was in the artifact. It is listed among the four diagnostics
carried over in the A4 entry above, and `tests/TestingAgainst_Autobahn.md` calls
it "the only view of a failure from our side of the wire". It contained the
startup banner and nothing else.

Not because nothing went wrong. Hermod's servers take an `ILoggerFactory` and
default it to `NullLoggerFactory.Instance`. Exactly two code paths can end that
read loop without a close frame — `AWebSocketServer.cs:1211` at Debug ("Read
error on WebSocket connection") and `:2213` at Error ("Exception in HTTP
WebSocket server connection loop") — and both formatted their record into a null
sink.

A file that exists, is collected, is named in the documentation and is empty of
everything that matters is worse than no file: it answers "did we keep evidence?"
with yes.

### Forty lines and a flag

`Demo/ConsoleLogger.cs` — an `ILoggerFactory` writing to the console, no package,
in the spirit of the HTTP/2 demo's `ConsoleEventListener`. `--log[=<level>]`
passes it to all three servers, and `tests/autobahn.sh` starts the demo with
`--log=debug`. Debug rather than Warning because the read-error record is a Debug
record, and it is cheap: the WebSocket server has two Debug statements in total
and logs nothing per frame. The demo prints one line stating that logging is on,
because "was the instrument even switched on" is a question a silent log cannot
answer.

### The proof that first looked like a failure

A two-case slice produced no records at all, which looked exactly like broken
wiring. It was not: the Debug line that seemed guaranteed — `RemoveConnection`,
"Removing HTTP WebSocket connection with …" — sits on a method **nothing calls**.
A passing case logs nothing because a passing case has nothing to say.

The real proof is a full 517-case run: **128 warning records** where there had
been none, every one a correct refusal of a protocol violation the suite commits
deliberately. CI agrees to the digit — the next nightly's artifact carries 151
lines against the failing run's 22, and the same 128 records. The same cases
provoke the same number of refusals on two different machines.

### Reproduction: 14 attempts, all green

Ten runs of section 12.4 with the demo host pinned to two CPUs, harsher than the
runner's four: 18/18 every time, not one record. Three full 517-case runs
likewise squeezed, of which one was spoiled by a port collision with a slice
started alongside it and is not counted. One full run unconstrained. The first
nightly with the instrument on.

12.4.18 is **not diagnosed**. What changed is that the next occurrence names
itself — the same move the HTTP/2 sibling made with `PYTHONUNBUFFERED` after two
wrong diagnoses drawn from a flush boundary, and for the same reason: an
intermittent failure is worth one instrument, not three hypotheses.

---

## 2026-09-23 — Bookkeeping that turned out to be work

Three corrections that read like tidying and were not.

### A11 had been finished for a day and marked open

Its section asked for "build + Hermod HTTP/WS suites + `run-tests.ps1` + curl
matrix", and I read the absence of a curl-matrix *step* in `ci.yml` as the matrix
not running. It runs: `run-tests.sh` calls `curl-matrix.sh` itself, three times,
and `ci.yml`'s own comment puts it at 61 of the Debian leg's 262. There was
nothing to build.

What that workflow does lack is the proxy, smuggling and browser jobs the section
listed — but those are A5, A6 and A8, which do not exist to be run. That is a
dependency, not unfinished CI work. It also asked for a `run-tests.ps1`, which
this repository has never had.

### Numbers that nothing checked

Every published NUnit figure had drifted, and for one reason: none of them said
which filter produced it, so none could be checked. Re-measured, each by running
the filter in its own row, then measured again as a check:

```
~Hermod.Tests.HTTP.                         536  →  551
~Hermod.Tests.HTTP. + ~Hermod.Tests.HTTPS.  537  →  552   (what CI gates on)
~Hermod.Tests.HTTPS.                          -  →    1
the regression selection                    299  →  319
~Hermod.Tests.HTTP.WebSockets                49  →   49
```

The single test in `Tests.HTTPS.` is the whole of the off-by-one that had made
this repository's table and a CI log disagree for what looked like no reason.

The regression selection is the interesting one: +20, of which only 15 are new
tests. The filter itself gained two files, one of which brought five pre-existing
tests into a selection they had never been in. Run the five-file filter the old
figure named and it still answers 299. The README says so in a paragraph rather
than letting a reader conclude that twenty tests were written.

The table gained a **"Measured by"** column. That is the actual fix; the numbers
are this week's value of it.

### 308, and a stale build that nearly sold a green

H-1 gave 308 a status code, so `/redirect/{code}` gained it. Worth being precise
about what that did: 307 and 308 are identical on the wire from a server's point
of view — both preserve the method and body — and differ only in permanence. The
pair that really differ in method handling are 301 and 308, and that difference
lives in the client that follows. So this adds a code for the drivers to see, not
behaviour.

Verified by deleting the mapping again and rebuilding: `h1semantics` 64/65, curl
59/60. Exactly one of each pair fails, which is the honest result — the `Location`
field and the `-L` follow both survive a fallback to 302, so those two checks
assert properties rather than the code.

That deliberate breakage produced a false green first. The rebuild was chained
behind `grep -c … &&`, grep found zero matches, returned 1, the build never ran,
and the harnesses passed against the old binary. Seventh time this pattern has
cost time in this project, and the reason it keeps working is that everything
about the output looks right.

### And then the curl matrix turned out to have three counts

An hour after publishing "60/60 per build", CI answered 61 on the Debian leg and
60 on Windows. Two of the matrix's checks are conditional, one per block:
`--http1.1 honoured by an HTTP/2-capable curl` needs a curl built with nghttp2,
and `curl stored the ETag` needs a local target so `--etag-save` writes somewhere
the script can read. Fifty-nine always run:

| Context | HTTP/2 | local target | curl | suite |
|---|---|---|---:|---:|
| Windows / Git Bash, and the CI Windows leg | no | yes | 60 | **261** |
| the Debian curl through WSL (`--wsl`) | yes | no | 60 | — |
| the CI `debian:13` container | yes | yes | 61 | **262** |

The first two agree at 60 **for opposite reasons**, each gaining one check and
losing the other. Two identical numbers that mean different things are exactly
what someone reconciles into one, and then the reconciliation is the bug.

There was no defect, and that is worth recording too. The suspicion was that
`HAS_H2` is detected before `--curl` is parsed, which would mean the WSL Debian
leg silently skipping the one check it exists to provide. Parsing is at line 24,
detection at line 49, and running the detection by hand against
`wsl -d Debian -- curl` answers yes. The harness was right; the documentation was
not. The one place that had recorded the asymmetry all along was `ci.yml`'s own
comment from 2026-09-22, and it is the only reason the mismatch was noticed.

---

## 2026-09-24 — The job that watches Hermod master, and what it is for

Both sibling repositories have carried an `against-hermod-master` nightly job for
a while; this one did not, and it is the repository where the gap costs most:
Track B's whole workflow ends in "bump the pin", and nothing here asked whether
the pin was safe to move onto.

The gap showed the same day. Hermod master had taken a breaking rename —
`HTTPStatusCode.NoCode` → `TooEarly` — and a type had moved namespace, both from
work driven out of *this* repository, and nothing here would have said a word if
either had broken it. What existed instead was me grepping for the old names by
hand.

One leg, `windows-latest`. The question is whether a library change breaks this
repository, which is not platform-specific, so a second leg buys a second copy of
the same answer; the only check the Debian leg has and this one does not measures
curl rather than Hermod.

### Not a copy of the sibling's job, and that is the interesting part

The HTTP/3 version builds `--configuration Release` and then runs its harnesses
with `--no-build`. That works there because its `tests/run-tests.sh` reads
`bin/Release`. This repository's runner reads `bin/Debug` (`run-tests.sh:106`), so
the same two steps would have failed with "Demo host not built" — a job red for a
reason that has nothing to do with Hermod, which is precisely what this job must
never be. Checked before copying rather than after the first red night.

Green on its first run, and the three nightlies that day (this one, HTTP/2's and
HTTP/3's) all passed `against-hermod-master`, which answered the question the
merge had opened.

---

## 2026-09-24 — RFC 7616 Digest (H-3), by moving the framework where it belonged

**H-3** read "`HTTPDigestAuthentication` is not RFC 7616 — it is
`Digest base64(user):base64(secret)`". True, and worse than it reads: a password
in the clear under the name of the one scheme whose entire purpose is not to send
one, and the type's own documentation called the second field "a time-based
one-time password", which it was not either.

It was also completely dead — referenced by nothing, not even the `Authorization`
dispatcher, in any of the ten Hermod checkouts on this machine.

### Why it was never just "write RFC 7616"

A correct implementation already existed, three directories away and unreachable.
`HTTP2/Auth/DigestAuthenticationScheme.cs` has done stateless signed nonces,
`qop=auth` with `nc`/`cnonce`, the legacy RFC 2069 form, `-sess`, SHA-256 and MD5
for a long time. What kept HTTP/1.x from it was *where it lived*.

So the RFC 9110 §11 framework moved to `HTTP/Authentication/` — the scheme
interface, four schemes, the authenticator, the credential parser, the identity.
It is version-independent by construction, and `HTTPAuthenticator`'s own summary
said so ("this is version-independent (RFC 9110), so it lives in the shared
library") while sitting under `HTTP2/`. One file stayed behind, the HTTP/2 wiring.
1016/1016 immediately after the move, before anything else was touched.

### Three things the demo's routes were forced into

curl 8.21 answers a `WWW-Authenticate` field only when it carries **exactly one
challenge**. Measured, all five combinations: `Digest(MD5)` alone → 200;
`Digest(SHA-256)` alone → 401 with no `Authorization` sent at all;
`Digest(SHA-256), Digest(MD5)` → 401; the same reversed → 401; `Digest(MD5),
Basic` → 401. RFC 9110 §11.6.1 permits several challenges per field and observes
in the same breath that parsing them is ambiguous, because auth-params are
comma-separated too.

So Digest could not join `/secret`: it would have broken the `--anyauth` check
that passes there today. It lives at `/secret/digest` (SHA-256) and
`/secret/digest-md5`, two routes because the algorithm is the point — publishing
one would hide either the capability or the gap.

And the gap is one build's, not ours: the Debian curl the `--wsl` leg drives is
8.14.1/OpenSSL and authenticates with **SHA-256**, 200. That is the load-bearing
measurement — a foreign implementation computes the RFC 7616 response and this
server recomputes it. The curl matrix's SHA-256 check is therefore a third
conditional, *predicted* from the TLS backend in the version banner and then
asserted both ways: a probe that read the outcome and asserted it would agree
with whatever happened, which is not a check.

### A test that could not fail

Three deliberate breakages should have failed three tests and failed two. The
nonce assertion passed against the broken code, because the nonce is
`base64(ticks:HMAC(secret,ticks))` and two calls inside the same tick return the
same value — "one nonce shared" and "two minted simultaneously" were
indistinguishable. A `TimeProvider` that advances one tick per read separates
them, and the third breakage then failed as it should.

---

## 2026-09-24 — H-25: the TCP Warden was killing connections that were alive

The nightly of 02:37 failed case **12.5.15** — not 12.4.18, the same signature to
the letter. And this time the log added the day before turned it into an answer.
Three lines, one socket:

```
02:34:56.847   case 12.5.15 starts
02:35:00.198   dbug  Read error on WebSocket connection 127.0.0.1:41346.
               System.ObjectDisposedException: NetworkStream
                 at WebSocketServerConnection.ReadAsync  :706
                 at AWebSocketServer.RunConnectionAsync  :1203
02:35:00.210   dbug  ATCPServer: Cleaned up stale client 127.0.0.1:41346.
```

`ATCPServer`'s Warden decided what to reap by asking
`TCPConnection.IsConnectionClosed()`:

```csharp
socket.Poll(0, SelectMode.SelectRead) && socket.Available == 0
```

the textbook "has the peer vanished" idiom, and a race against the connection's
own reader. `Poll(SelectRead)` is true when the socket is readable — data arrived
*or* the peer closed — and `Available` separates the two. The read loop drains the
socket in between; the Warden sees "readable, nothing available" and closes a live
connection.

Every property followed and none had to be guessed: it needs a busy reader
(section 12 sends a thousand large compressed messages), it is the gap between two
statements, it lands mid-case because the Warden runs on its own timer, there is no
close frame because the socket is gone before the loop notices, and it was silent
because the record is a Debug one that used to go into a `NullLoggerFactory`.

**Wider than WebSocket:** `AHTTPServer : ATCPServer` too, so every long-lived
HTTP/1.1 connection was exposed — a large download, a keep-alive connection
mid-body, an SSE stream. Autobahn found it because section 12 keeps a reader
busier than anything else here runs.

### The fix asks something that cannot race

The Warden already held the answer and awaits it two lines further down: the
handler task. Completed means finished; running means owned, and the owner
notices a vanished peer — `AWebSocketServer` by ping, `AHTTPServer` by its idle
and Slowloris deadlines. Both know what their protocol expects; a timer looking at
a socket does not. The trade is in the safe direction.

### The verification that had to be thrown away, twice

Forcing the Warden to a one-second period — some five hundred chances per run
instead of eight — and running sections 12.4 and 12.5 gave **one** hard failure in
four runs of the old code and none in four of the new. One in four is the base rate
the nightly already had; four clean runs prove nothing against it.

The attempt before that was worse than inconclusive. The two variants were copied
from Git Bash's `/tmp` while the script ran in WSL, so every `cp` failed, six runs
of one build were labelled three-and-three, and all six came back clean. It was
caught only because `cp` printed its errors to the same log. The rerun prints the
md5 of the source file it installed on every line — a label that carries its
evidence rather than asserting it.

So the verification is a test that asks the predicate directly instead of hoping a
517-case suite trips it. `HermodTests/TCP/ConnectionLivenessTests.cs` stands up a
real `TCPEchoTestServer`, lets a peer flood it so the handler is genuinely reading,
and samples `IsConnectionClosed()` until it lies. **It lies in 160–250 ms, five runs
out of five** — and it asserts the peer was still connected, because a "closed"
reading on a connection that had really closed would prove nothing.

It asserts a defect on purpose, the way the curl matrix pins an expected failure.
If it ever fails, the predicate stopped lying.

### And two more in the same corner, deliberately left

One defect per commit. `ATCPServer` registers its check as `EveryMinutes(1, …)` and
ignores the `WardenCheckEvery` property it documents — which is exactly why the
reproduction above needed a source edit rather than a constructor argument — and
`Warden.EverySeconds(N, …)` tests `timestamp.Minute % N` rather than `Second`, so it
has never done what its name says. Its only caller was the line briefly written
during this work. **H-26.**

## 2026-09-24 — H-16, and a finding that outlived what it described

**H-16** read: "General HTTP server has no `Upgrade` dispatch — WebSocket is a
separate listener. Blocks a `/ws` route on the main demo port." The estimate was
M, and it sat at P2 for weeks.

It was already done. Hermod grew `WebSocketUpgrade.For(...)` on **2026-09-16**,
commit `3bc56fdb`, "A WebSocket can live on an HTTP path", complete with
`HermodTests/WebSocket/WebSocketOnAnHTTPPathTests.cs` and a usage example in its
own doc comment. The row described the state of a pin that had not moved since
2026-08-13; the bump of 2026-09-23 brought the fix in, and nobody re-read the
finding.

That is the third time this week — after A11, which had been complete for a day
while marked open, and after H-2, half of whose text was wrong about what the
code did. The lesson is cheap and worth writing down: **a pin bump is not
finished until the findings it might have closed have been re-read.** 182 commits
arrived on 2026-09-23 and the Track B table was not part of what that change
touched.

### What was actually left

The demo's own route, which is the A1 item the finding blocked. Three lines:

```csharp
API.AddHandler(HTTPMethod.GET,
               HTTPPath.Root + "ws",
               HTTPDelegate: WebSocketUpgrade.For(upgradeWebSocketServer));
```

The lent server is a second `WebSocketServer` instance with `AutoStart: false` —
not the one on `:8081`, because that one is started and the contract says the lent
one must not be. It never accepts anything; the HTTP server borrows its protocol
for one path, and the handshake itself stays in the WebSocket server's single
implementation of RFC 6455 §4.2.1. Two copies of a security negotiation is how the
older one ends up a version behind.

`ConfigureAPI` runs once per listener, so the upgrade is reachable over cleartext
and over TLS without saying so twice.

### Verified from outside, three ways

**The handshake, deterministically.** RFC 6455 §1.3 works its example through:
`base64(SHA-1(key + GUID))` for `dGhlIHNhbXBsZSBub25jZQ==` is
`s3pPLMBiTxaQ9kYGzzhZRbK+xOo=`. That exact value came back with the 101, which
makes it a check of the handshake rather than of the status line.

**The frames, by a foreign suite.** `tests/autobahn.sh` gained a `--ws-path`, and
`--ws-port 8080 --ws-path /ws` pointed the fuzzingclient at the upgraded path:
sections 1, 2 and 7 — framing, ping/pong, close handling — **64/64**. Real frames
through a connection that began as HTTP.

**The refusals.** A plain `GET /ws` is **426**, not 404: the resource is there and
the protocol is wrong (RFC 9110 §15.5.23). `Upgrade: websocket` *without* the
`Connection` token is also 426, which is the strict reading of RFC 6455 §4.1 and
the one that stops a stray header from switching protocols by accident.

Four of those are now curl-matrix checks, so they run on both transports and both
curl builds. Deleting the route again fails exactly those four and nothing else.

The gate goes 266 → **270**, `--wsl` 331 → **339**, curl 65 → **69** per build.

## 2026-09-24 — H-2, the other three quarters

H-2 was estimated **S** and read "no content coding for HTTP/1 bodies". The first
pass, on 2026-09-23, made `AHTTPPDU` decode a body it already held, and the row
was left at 🔶 with an honest note about what remained. What remained was three
more fixes, each larger than the one that had been done.

### Decoding a body that is not an array

`DecodeBody(...)` works on `HTTPBody`. A chunked, close-delimited or
event-stream body is not `HTTPBody` — it is a stream that has not finished
arriving, and buffering one in order to decode it undoes the reason it was
streamed. So `TryDecodeBodyStream(...)` puts the reversal *inside*
`HTTPBodyStream`, where everything downstream gets it for free.

Two field lines have to go with it, and the second is not a tidiness question:

- `Content-Encoding`, because the body is the identity representation from there
  on. What it arrived as is kept in the new `DecodedContentEncoding`, so nothing
  is lost.
- `Content-Length`, because it counted the **encoded** octets — and the
  buffering loop in `TryReadHTTPBodyStreamAsync` stops reading at it. Leave it in
  place and a gzip body is truncated at its compressed size: a silently short
  body, which is the worst failure mode on the menu. There is a test that builds
  64 KiB of text, checks that it really did compress by a factor of ten, and then
  requires all 64 KiB back.

`RawHTTPHeader` keeps both, deliberately. It is the record of what came off the
socket, which does not change because we decoded it — and since the parsed view
and the raw text now disagree on purpose, a test pins the disagreement rather
than leaving it to be discovered by somebody grepping a log.

Four smaller things surfaced while doing it, and each is the kind that hides:

- **Wrapping a stream hides what it is.** The buffering loop recognises a chunked
  body by the *type* of the stream in order to collect its trailers, so a decoder
  in front of it costs the trailers. The chunked stream is remembered before it
  disappears. Reverting that one line fails one test, and only that one.
- **`RemoveHeaderField` removed nothing.** It dropped the raw field and left the
  parsed copy in the cache that `GetHeaderField` consults first — so the field
  vanished for anything reading the header text and stayed for everything reading
  the typed property. It had had no callers until this.
- **`InvalidDataException` is not an `IOException`.** A body that is not valid for
  its declared coding reached the catch-all at the bottom of the read loop, and
  the caller got a null body with no reason for it.
- **The decoders disagree about their own exception.** gzip, zlib and deflate
  raise `InvalidDataException`; `BrotliStream` raises `InvalidOperationException`
  for the identical condition. `ContentDecodingStream` translates it, so "this
  body is not what it said it was" has one answer. That class also holds the
  deflate sniff — RFC 9110 names zlib, much of the web sends raw — which a stream
  cannot do at construction time, because the two bytes it needs have not
  necessarily arrived.

### A bound that a well-formed chain cannot justify

Every decoding step is bounded separately, not just the last one. That looks
redundant, and against an honest peer it is: `Content-Encoding: c0, c1` means the
intermediate is `c0` applied to the final output, so with a real compressor the
intermediate is never the bigger of the two. Nothing obliges a peer to be honest.

A gzip member made of empty stored deflate blocks (RFC 1951 §3.2.4 — five bytes
each, no output) is four megabytes that decode to nothing, and it compresses to
almost nothing itself. Wrapped in a second gzip layer it is a few kilobytes on
the wire, four megabytes in the middle, and zero bytes at the end: a ceiling that
watched only the final output would see an empty body and be satisfied. The test
builds exactly that member by hand, in a dozen lines, and bounding only the
outermost layer fails it and nothing else.

### The client asks

`AutomaticDecompression`, off by default — it changes what goes out on the wire
and what the caller gets back, which makes it the caller's decision. Named after
the HTTP/2 client's option, because it is the same decision. Never written over a
caller's own `Accept-Encoding`: `identity` is how compression is switched off for
one request, and a client that overwrote it would make that impossible to say.

It decodes in three places, because a body arrives in three shapes and only one
is an array. The ordinary case wraps the stream *before* the body is read, so the
buffered and the streamed path are one implementation. An event stream has no
alternative — it is not supposed to end, so there is no later. And a chunked body
consumed the moment it arrives was already an array before anything could wrap
it, so that one takes `TryDecodeBodyInPlace`, which corrects `Content-Length`
rather than dropping it, the length being known there. Two routes to one result
is the arrangement that drifts, so both are driven from outside — and the test
tells them apart by exactly that field.

The client tests run against a bare `TcpListener` rather than a Hermod server,
because what is under test is what the *client* does with a response, including
framings no well-behaved server would produce. A gzipped event stream is not
exotic: it is what nginx puts in front of one.

### The server offers

`AutomaticContentCompression`, off by default, on `AHTTPServer` — so every
handler in the process gets it without knowing about it. `SinglePageAppHandler`
has compressed static files all along and keeps doing it the better way,
compressing each once at startup rather than once per response; a response that
already carries a coding is left alone.

The list of things it declines to compress is longer than the compressing, and
every entry is a way to be **wrong** rather than merely slow: a body still being
streamed, a chunked response whose length must not be restated, a handler's own
coding, a `206` (a range is part of the selected representation; a coding applies
to the whole of it), an already-compressed media type, anything under a kilobyte,
a `q=0` refusal, and a result that came out no smaller.

Three fields follow the octets. `Vary` gains `Accept-Encoding`, merged rather
than overwritten, or a cache hands gzip to a client that never asked. A strong
`ETag` gains the coding, because encoded and identity are two representations and
a range request against a cached identity copy must not be answered out of the
compressed one. And `HEAD` is compressed exactly like `GET`: there is no body to
send, but §9.3.2 asks for the fields a `GET` would have sent, and
`Content-Length` is the field a `HEAD` is usually asked for.

It rebuilds the response rather than editing it. An `HTTPResponse` serialises
from the header text it was built with, so a field changed afterwards reaches the
log and not the wire — which makes "did everything else come along" the thing
most likely to break, so a header nothing else cares about is asserted on the far
side.

### The thing nineteen unit tests missed and six wire checks caught

The filter went in green: nineteen tests, and a falsification pass showing that
turning it off failed the seven asserting compression and none of the twelve
asserting restraint. Then `tests/run-tests.sh` reported **5/7**, with `/chunked`
and `/trailers` answering `200` with no `Transfer-Encoding`, no chunks and no
trailers.

`ShouldCompress` asked "is there a body worth compressing" before "is this
response still being written". Both answers were right. The first question
consumed the response.

`HTTPBody` is not a field. It is a property that *makes* the body an array if it
is not one yet, by draining `HTTPBodyStream` to the end and then running
`CloseActionAfterBodyWasRead`. For a live chunked response or an event source
that stream is the connection, and the worker that was about to write to it found
it gone.

So the order of the checks is correctness rather than arrangement now, and the
code says so: everything decidable from the header is decided first — the body
stream, `text/event-stream`, an upgrade worker, the status, chunked, an existing
coding, a `206`, the media type — and the body is not looked at until looking is
harmless. Two of those guards are new rather than moved: `text/event-stream` is
`text/*`, so the media-type test would have waved an event source through, and an
`UpgradeWorker` means what is on this connection has stopped being HTTP.

The interesting part is not the bug. It is that nineteen tests could not see it,
because every one of them handed the filter a response whose body was already an
array — which is the only shape you reach for when you are writing unit tests for
a compression filter. The harnesses drive a real demo over a real socket, and a
route that stops being chunked is visible there and nowhere else. The regression
test that now exists therefore asserts the thing that was wrong rather than the
verdict, which was right all along: it hands `ShouldCompress` a body stream that
counts its reads, and requires the count to stay at zero.

### Numbers

Hermod's gate filter 562 → **611**; `Tests.HTTP.` 561 → **610**; the HTTP/1
regression selection 329 → **372**, the three new fixtures joining the eight it
already named. Six of those are not this work: `SSEProxyTests` landed on Hermod
master while #32 was open, and the merge brought it along. Measured before the
merge the gate read 605, and publishing that would have been a figure that was
true of a branch and of nothing else. This repo: gate 270 → **279**, `--tls` **279**, `--wsl` 339 →
**357**, curl 69 → **78** per build (79 in the CI Debian container).

One number here was wrong before this touched it and is worth naming: the demo
was described as having "14 routes" in two places, and had eighteen. The `/ws`
route of 2026-09-23 had not moved it either. Nothing measures that one, so it is
corrected rather than claimed.

The demo gained `/prose`, because `/large` is `application/octet-stream` and
rightly stays identity however hard a client asks — the filter decides on the
media type, not on how well the bytes would happen to compress.

Track B: **26 findings, 5 fixed upstream** — and all five whole.

## 2026-09-25 — H-26, and a schedule that was three different numbers

H-26 was written down on 2026-09-24 as two things, while H-25 was being fixed:
`ATCPServer` registers its connection check as `EveryMinutes(1, …)` and ignores
the `WardenCheckEvery` property it documents, and `Warden.EverySeconds(N, …)`
tests `timestamp.Minute % N`. Estimated XS. It was three, and the third one was
the reason the other two had never been caught.

### AllWardenChecks returned itself

```csharp
public IEnumerable<IWardenCheck>  AllWardenChecks
    => AllWardenChecks;
```

No caller, no compiler warning. And no test can report it as a failure: a
`StackOverflow` cannot be caught, so reverting the line does not turn a test red
— it takes the test host down, "Testlauf abgebrochen" with NUnit's dispatcher
still on the stack. That is the falsification, and it is also the argument for
fixing it before something first enumerates the checks in anger.

It goes first because the other two defects are only testable by reading the
registered checks back and asking each one when it would run.

### EverySeconds measured minutes

Six of the eight overloads asked `timestamp.Minute % Seconds == Offset`. The
other two ask about `timestamp.Second`, which is what was meant and which is what
makes this a copy-and-paste slip rather than a design.

So `EverySeconds(30, …)` did not run every thirty seconds. It ran on every Warden
tick during minutes 0 and 30 of each hour, and never otherwise — a schedule that
depended on what time it happened to be. No callers, so it has never worked.

### The interval the server documents, and the two that it used instead

Two ways of not honouring `WardenCheckEvery`, in the same block.

**The defaults resolved twice.** The properties took `DefaultWardenCheckEvery`,
30 seconds. Then the Warden constructor resolved the *parameters* again, against
literals `FromMinutes(3)` and `FromMinutes(1)` sitting in the call. So
`WardenCheckEvery` read 30 s while the Warden ticked once a minute, and
`WardenInitialDelay` read 30 s while the first tick was three minutes away. The
public documented properties win now, and the constructor uses them rather than
re-deriving them.

**The check had an interval of its own.** `EveryMinutes(1, …)` reads like "once a
minute" and is two separate things: a predicate, `Minute % 1 == 0`, which is true
on every tick, and a one-minute `SleepTime`, which was the actual schedule — and
which no constructor argument can reach. Ask for a five-second Warden and you got
a five-second timer and a reaper still running once a minute. The reaper is a
plain check with no debounce now, so the tick is the interval.

### Two tests about things that were never broken

Ten tests, none of which waits for anything: the schedules are sampled over a
synthetic timeline, so a figure here is a statement about the predicate and not
about how long a test slept. Seven of them are the obvious ones — the slots of
each family, the offset, the answer not depending on which minute it is.

The two that are not about a defect are the ones worth having, because both were
load-bearing and written down nowhere:

- **`SleepTime` is what turns a slot into one run.** The predicate alone would
  fire on every tick inside a matching slot, and "minute 0" is sixty seconds
  wide. Four runs an hour instead of twenty-four is the debounce's doing, and the
  two halves live in different files.
- **The predicate is *sampled*.** A slot narrower than the Warden's own
  `CheckEvery` is a slot that can be missed: at seconds divisible by three there
  are twenty slots a minute, and a Warden ticking every ten seconds visits two.
  Not a defect — it is what "run the checks every `CheckEvery`" means — but it is
  why `EverySeconds` needs a Warden ticking at least that often, and why the
  minute- and hour-aligned schedules were never in danger.

### The same wall, hit from the other side, while this was open

Hermod master gained 28 commits between the branch point and the merge, and one
of them was `1ad3f3b8`, "A connection whose handler is still starting is not
reaped" — a second fix to the same reaper, found by running a real gateway with
"the Warden made to look every millisecond — **a source edit, the same in every
build**".

That is H-26's own symptom, written independently by someone who was not fixing
H-26. A finding confirmed from a second direction while it was being fixed is
worth more than the finding was.

It also means the merge mattered more than usual: a textually clean merge of a
change to the reaper's *schedule* into a change to the reaper's *criterion* is
exactly where a semantic conflict would sit, and neither PR's CI had seen the
other's code. So the suites were re-run against the merged tree rather than
against the branch — including master's own `AConnectionWhoseHandlerIsStillStartingIsNotReaped`,
which arranges for the Warden to look exactly once, a second after the server is
made, and would have noticed a schedule that now looks sooner or oftener. It
passes.

That is yesterday's lesson applied one day later: a number, or a green run, that
is true of a branch is not yet true of master.

### Numbers

Hermod's gate filter 611 → **657**; `Tests.HTTP.` 610 → **656**; WebSockets
49 → **65**; the HTTP/1 regression selection unchanged at **372**. This repo's own
gate is unchanged at **279/279**, 7/7, and Autobahn against the merged tree is
**481/517** with 0 hard failures — the same floor, with the reaper now looking
twice as often. That run happened to overlap a full NUnit suite on the same box,
which makes it a slightly harder test than the clean one it was meant to be.

**None of the +46 is this work.** The ten tests H-26 added live in
`Tests.Warden` and `Tests.TCP`, and the filter this repository gates on selects
`Tests.HTTP.` and `Tests.HTTPS.` — so they run in Hermod's CI and not in ours. The
whole +46 is Hermod master's own growth over one day.

That is worth writing down rather than quietly fixing, because it is a gap with an
argument on both sides. `AHTTPServer` derives from `ATCPServer`; "wider than
WebSocket" was the sharp end of H-25 precisely because of that inheritance. The
layer that argument was about is the layer this gate does not cover. Widening the
filter changes what CI means, so it belongs in a decision rather than in a commit
that was about something else.

Track B: **26 findings, 6 fixed upstream** — and all six whole.

## 2026-09-26 — Five findings at once, and two tests that could not fail

H-21, H-22, H-4, H-6 and H-8, one commit each on one branch
([Hermod#43](https://github.com/Vanaheimr/Hermod/pull/43)), in that order for a
reason: H-8 is a sweep over stale RFC citations, and doing it first would have
left it stale again by the time the other four landed.

**H-21 — `Accept-Ranges` on the wrong side of the request/response split.** The
finding was found while building A1, when the demo had to fall back to
`SetHeaderField("Accept-Ranges", …)`. The field was defined as a *request*
header field, and the summary on that very definition began "The Accept-Ranges
**response**-header field": the code had been documenting the mistake while
making it. The response side has it now; the three request-side members are
`[Obsolete]` rather than removed, because deleting them breaks every downstream
Vanaheimr project and a warning says the same thing without doing that. C#
suppresses obsolete warnings inside obsolete members, so Hermod's own build
gained none — measured, not assumed.

Reading the field next door turned up a second one. The builder's `AcceptPatch`
setter wrote `Allow`:

    set { SetHeaderField(HTTPResponseHeaderField.Allow, value); }

A handler advertising patch formats therefore replaced the set of methods it
claims to support, with media types. `SetHeaderField` takes an `Object`, so the
mismatch between `IEnumerable<HTTPContentType>` and `IEnumerable<HTTPMethod>`
never reaches the compiler, and `Allow: application/json` is something the wire
is perfectly happy to carry.

**H-22 — the chunked response that ended nowhere.** Announcing the coding took
two steps that look independent: `Transfer-Encoding` on the builder, and a
`ChunkedTransferEncodingStream` as the body. The dispatch keyed on the second.
A handler that wrote the first plus a `ChunkWorker` — which is what the API
reads as though it wants — got correct headers, no body, no terminating chunk
and no error, which a recipient can only diagnose as a timeout. The demo's
`/chunked` route carried a comment saying exactly this, and a line constructing
the stream from `request.NetworkStream` to work around it. Both are gone now.

The fix is that the layer which knows about the connection is the layer that can
supply the framing: the server builds the stream, and writes the terminal chunk
whether or not the worker did. The client had the mirror image in its request
path, found while fixing the response one.

What it deliberately does *not* do is frame everything that says "chunked". That
was the first attempt, and it failed 6 tests in the wider suite — correctly. A
byte array or plain stream on a chunked response is taken to be **framed
already**; `AutomaticallyChunkContent` is how a handler says otherwise, and
`Chunked_Response_Content_And_Stream_Must_Be_Sent` had been pinning that
contract since long before. Nineteen unit tests would not have found it; the
675-test selection did, on the first run. Same shape as the compression filter
two days earlier, and the fixture's summary now records the constraint so the
next reader does not repeat the attempt.

**H-4 — `Forwarded`, and the address `X-Forwarded-For` was throwing away.**
RFC 7239 is what the `X-Forwarded-For` family became when it was standardised,
and its advantage is not politeness: one element holds all four facts about one
hop, instead of four independent lists that can differ in length and then have
to be lined up by guesswork. `ForwardedElement` and `ForwardedNode` parse it,
serialize it, and keep `unknown` and obfuscated identifiers opaque rather than
inventing an address for a node that declined to give one.

Then the part that was already there. The server built its `HTTPSource` as

    new HTTPSource(HTTPRequest.RemoteSocket, httpSources.Skip(1))

which for `client, proxy1, proxy2` records the proxies and discards the client —
the one address the field exists to carry — with the socket it keeps being the
*immediate* peer rather than a stand-in for it. It reads like the leftover of a
different intent, in which the first entry was going to become the socket. That
intent would have been worse: `X-Forwarded-For` is client-controllable, so the
socket stays the socket and the header goes beside it.

**H-6 — Structured Fields, strictly.** RFC 9651 is the grammar most HTTP fields
defined since 2021 are written in, so the alternative to implementing it once is
hand-rolling `split(',')` per field, forever. Three top-level types over eight
bare types, Section 4.2 parsing one method per algorithm and in the
specification's order, Section 4.1 serialization, byte-for-byte round trips.

Being liberal is the temptation and the wrong one: two implementations that each
repair a different malformed field are two implementations that disagree about
what the field said. So a trailing comma fails, a sixteenth digit fails rather
than saturating, an upper-case key is a syntax error rather than something to
fold, `@1659578233.0` is not a date, and a display string that is not valid
UTF-8 fails rather than handing the caller U+FFFD where the sender wrote a byte.

**H-8 — 69 citations, 62 of them rewritten.** Mostly one line copied down a
file, `<seealso cref="http://tools.ietf.org/html/rfc2616"/>`, which names a
document that has not existed for eleven years and no section at all. Each is
now the field's own defining document and section, read off the IANA HTTP Field
Name registry rather than recalled: 45 lookups, where being confident about 44
is not the same as being right about all 45.

Seven are left on purpose. Six are RFC 4918 quoting RFC 2616 inside text this
codebase quotes in turn — rewriting those would misquote RFC 4918, which does
say `[RFC2616]` and cannot be made to say otherwise, so each of the three blocks
now carries a remark naming the current reference. The seventh is inside
commented-out code under `HTTP1/Server/URLMapping_old/`, where tidying a
citation would be tidying around the thing that actually needs deciding, which
is H-18.

### Two tests that could not fail

The falsification pass is the part of this worth keeping, because twice it said
"no test failed" and twice that was the interesting answer rather than a
formality.

*One rule, two guards.* The first version of H-22 had both a `Finished` property
on the chunked stream and an idempotence guard inside `Finish`. Reverting the
guard changed no test — the property was covering for it. Two mechanisms that
each make the other unobservable are two mechanisms neither of which is tested,
so the property went and the call sites now simply finish. The reversal then
failed three tests, as it should.

The same shape appeared in H-6, where relaxing `IsLowerHexDigit` to accept
upper-case percent escapes changed nothing: `HexValue` still computed nonsense
for `'C'`, and the strict UTF-8 decoder refused the result. One rule, two
guards again — and there the honest answer was to say so and relax both, rather
than to pretend a one-line reversal had demonstrated anything.

*And a measurement that was not a measurement.* Two early falsification runs
reported zero failures because the reversal did not compile — a name collision
between the `IPAddress` property and the `IPAddress` type — so `dotnet test`
failed the build and ran nothing, while a grep for failing test names found
none. A green number from a run that never happened is exactly the thing this
repository keeps paying for. The loop counts build errors now.

The claim that quote-aware parsing matters "because an IPv6 node is written
`for="[2001:db8:cafe::17]:4711"`" went the same way: reverting the
quote-awareness broke nothing, because an address contains neither a comma nor
a semicolon. The rule is real — a *quoted value* may contain both separators —
but the reason written in the comment was wrong, and only measuring it said so.

### Numbers

Gate filter 657 → **738**; `Tests.HTTP.` 656 → **737**; WebSockets 65 → **87**.
Of the 81 added, 59 are these five findings and 22 are Hermod master's own
WebSocket work, which arrived in [#44](https://github.com/Vanaheimr/Hermod/pull/44)
and [#45](https://github.com/Vanaheimr/Hermod/pull/45) plus the two commits the
previous pin was already behind. Nothing is unaccounted for this time — which is
worth saying, since the last two bumps each had a remainder that took an hour to
explain.

This repo's own gate is unchanged at **279/279**, 7/7 harnesses — including
after the demo's H-22 workaround was removed, which is the end-to-end proof that
the fix replaces it rather than merely coexisting with it.

The protocol regression selection stays at **372**: the four new fixtures are
not in its eleven-file filter. Adding them makes it **431**, measured. Whether
they belong there is a one-line change upstream and has not been made — noted
rather than done, because widening a documented filter silently is how a
published number stops meaning what its name says.

Three PRs were merged in one sitting, and none of their CI runs had seen the
others: #44 and #45 were both computed against a master without #43, and #45
did not know about #44, though the two touch the same six WebSocket files.
After the second merge GitHub put #45 back to `UNKNOWN` until it had recomputed.
The combination was therefore re-run locally before anything was pinned — 738
and 7/7 — rather than inferred from three green runs of three different trees.

Track B: **26 findings, 11 fixed upstream** — and all eleven whole.

## 2026-09-26 — A7 and A9: five foreign stacks, and a control

### A7 — the direction that had no witness

Every interop check in this repository before today was .NET against .NET, or
curl. curl is a good witness and it is one witness, which leaves the question
of whether the server matches HTTP/1.1 or matches curl. And the *client* had
nothing at all: it had only ever talked to a server from the same source tree,
so every wire-visible assumption the two share was invisible to both.

`tests/interop.sh` closes both halves. **58/58 checks, 3 skips.**

Five clients — Go `net/http`, Java `java.net.http`, Node `node:http`, Python
`http.client`, and wget — each running the *same* ten checks against the demo
host, so the matrix is comparable rather than a pile of anecdotes: baseline,
chunked body, trailers, gzip round-trip, HEAD-matches-GET, `Range` → 206,
`Accept-Ranges`, 404, redirect, reuse. Go passed all ten on the first run,
which is the answer one hopes for and not the interesting part; the interesting
part is that the checks can fail, which was measured rather than assumed.

Two peers earned a skip apiece and one earned two, and the skips are the honest
half of the table. `java.net.http` and `http.client` discard the trailer
section without exposing it; `node:http` follows no redirects. Those say SKIP
with the reason on the line, because a check quietly measuring something else
is worse than a check that is not there.

The gzip check decodes by hand in every language. Letting the transport do it
would have measured four different things: Go switches off its transparent
decompression precisely when the header is set by hand, so the four peers would
have disagreed about what was even being tested.

The second direction is `tests/h1peer` — our `HTTPClient` against
`tests/peers/server.go` and `server.mjs`. Their Content-Length framing, their
chunked framing, their trailer section collected by us, their gzip undone by
ours. 7/7 against each. Two foreign servers rather than three: Python's stdlib
cannot frame chunked itself, so a Python server would have been testing our
framing wearing a Python hat.

Everything is stdlib-only, deliberately. `go run`, `java Client.java`, `node`,
`python3` — no package fetch, no lockfile, no build step, so a clean checkout
needs the runtimes and nothing else. Rust's `hyper` is the one peer left out
for exactly this reason: it would need crates.io.

**Falsified.** Breaking the Go client's expected chunked body fails
`go/chunked` and takes the driver to 16/17 with exit 1; breaking the Go
server's trailer value fails `h1peer/go` at 6/7. Both were needed: the first
attempt at this changed nothing, because the `perl -pi` that was supposed to
break the expectation matched zero times and said nothing about it. An edit
that did not apply looks exactly like a change that had no effect — the third
time today that pattern cost a measurement.

### A9 — numbers, and something to compare them to

`tests/h1bench`, modelled on the HTTP/2 sibling's `h2bench`. Not a gate, not in
CI: the baseline an optimisation has to beat.

| | |
|---|---|
| request header parsing | 48,795 parses/s, **18,696 bytes allocated** per parse of a 376-byte header |
| chunked coding | 2,225 MiB/s encode, 1,921 MiB/s decode |
| small GET, one client | ~5,000 req/s at 1, 8 and 64 concurrent |
| small GET, a client each | 21,657 req/s at 8, 20,245 at 64 |
| 64 MiB download / upload | 987 / 958 MiB/s, 3.00× the payload allocated |
| kept-open connection | p50 0.197 ms |
| control: `HttpClient` → Hermod | p50 **0.240 ms** |
| control: `HttpClient` → Kestrel | p50 **0.252 ms** |

**The control is the point.** Our server is the marginally faster of the two on
the same loopback, in the same process, driven by the same client. Without that
column, 0.24 ms is a number with no scale, and this is the second Vanaheimr
stack where the honest reading turned out to be "latency is fine" while a
throughput shape looked alarming.

**A fresh client costs 39 ms and none of it is the connection.** This is the
finding A9 existed to produce. The first measurement said "fresh connection:
39.4 ms p50 against 0.20 ms kept open", which is a suspicious number on
loopback, where a TCP handshake is microseconds. Splitting it gave 38.3 ms in
the `HTTPClient` *constructor* and 1.06 ms in its first request — so it is not
the connection at all.

Naming the cause took one more measurement rather than a guess: the same loop
with a single shared `DNSClient` runs at **0.449 ms**, 86× faster. The line is
`ATCPClient.cs:319`, `DNSClient ?? new DNSClient(...)`, and that default
searches the machine's network configuration for resolvers — once per client,
including when the URL is a literal IP address that will never be resolved.
Filed as **H-27**, with `tests/h1bench -- connect` as its regression test.

**Flat throughput on one client is the protocol.** 64 callers on one connection
queue, because HTTP/1.1 has no multiplexing: req/s stays flat and latency rises
linearly. Give each caller its own client and the server does four times the
work. This is written down because the HTTP/2 sibling has a curve of the same
shape that *is* a defect, and the two must not be read as one finding.

18.7 KB allocated to parse a 376-byte header, and ~63 KB per small request, are
both high — the HTTP/2 sibling allocates 9.3–9.9 KiB per trivial request. Not
chased today; recorded so that the next person to look has a starting point
rather than an impression.

### Numbers

This repository's gate is unchanged at **279/279**, 7/7 harnesses — A7 is
nightly and A9 is not a gate at all. With `--wsl` the local run is now
**415/415** across **9/9** harnesses: 279, plus the Debian curl's 78, plus the
peers' 58.

Two repo-side follow-ups from yesterday's pin landed with this: the demo's
three `SetHeaderField("Accept-Ranges", …)` calls became the typed property that
H-21 added, and the comment saying the field "is only modeled as a *request*
field in Hermod" went with them.

## 2026-09-26 — A10: a fuzzer that is honest about being the weaker one

The plan asked for SharpFuzz driven by AFL++. That is not what landed, and the
reason is worth the paragraph rather than being discovered later from a diff.

AFL++ is a system install and Linux-only. A clean checkout on Windows could not
run it; CI would need a package step for a job measured in hours; and
coverage-guided fuzzing has no budget at which it is a *gate* — its findings
arrive days later, which is a fine thing to have and a useless thing to block a
push on.

`tests/h1fuzz` is the cheaper instrument, described as such: a deterministic
mutation fuzzer needing nothing installed, against three parsers.

| Target | Promise |
|---|---|
| `HTTPRequest.TryParse` | a Boolean — so *any* exception is a finding |
| `HTTPResponse.TryParse` | the same, on the client's side |
| `ChunkedTransferEncodingStream` | to refuse malformed framing *as* malformed framing |

Roughly one to two million inputs per target per minute. The mutators are
chosen for HTTP rather than for generality: bare CR and LF injection, digit
runs turned into enormous ones (which is where `Content-Length` and chunk-size
live), truncation, line duplication, and splicing two corpus entries — the
shape a smuggling bug has.

What makes it gateable is that it is reproducible. Every run is `--seed N`;
every finding prints the seed and the iteration that produced it, saves the
exact bytes, and `--replay <file>` reproduces the stack trace. In the gate the
seed is fixed and the budget is five seconds per target, so the same inputs run
every time and red means this change broke something — a fuzzer with a moving
seed in a push gate is a coin toss with a build attached. The nightly moves the
seed with the date and runs ten minutes per target.

### It found something in thirty seconds

`System.Exception: "Expected CRLF"`, out of the chunked decoder.

That is **H-28**, and the shape of it is the interesting part. The decoder has
its own `HTTPInvalidChunkException`, which derives from `FormatException`, and
uses it at ten of its eleven throw sites. The eleventh —
`ChunkedTransferEncodingStream.cs:665`, thirty lines below a sibling that
throws `HTTPInvalidChunkException` for the same condition — throws a bare
`System.Exception`. A caller wanting to tell "this input was malformed" from
"the decoder lost its footing" has to catch `Exception` and gets both.

The fuzzer isolated exactly the inconsistent one because the allowlist it
checks against is the promise, not the implementation: `FormatException` is
expected, so the ten correct throws passed silently and the one leak did not.
H-2's `ContentDecodingStream` exists for this exact reason — the stack already
decided elsewhere that callers should have one exception type to catch.

### Two mechanisms the first run demanded

**Deduplication.** The first run reported 42,472 findings, all the same defect.
A report nobody reads is not a report. Findings are now keyed by
`(kind, message)`, the first input producing each signature is the one saved —
usually the smallest — and the count goes on the line. The same run now says
"1 distinct finding from 386,214 inputs".

**A known-findings list.** With H-28 open, a fuzzer in the gate is permanently
red, which is how a suite stops being read. `tests/h1fuzz/known-findings.txt`
holds the signatures already filed: printed loudly with their count, not
failing the run. It is the same bargain `tests/autobahn.sh` strikes with its
floor, and deleting a line is how a fix gets verified.

Falsified all three: with H-28 listed the run exits 0; with the line removed it
exits 1 and says "1 NEW finding"; and `--replay` on the saved input reproduces
the exception with a stack trace naming line 665.

### What the numbers say in passing

The request parser runs ~10–34 k inputs/s against the response parser's
~62–98 k, and the slowest single input in a run has been 40–175 ms. For a
*parse* — no sockets, no I/O — that is a long time, and it is the same
neighbourhood as A9's 18.7 KB allocated per parse. Not chased today; recorded
so the next person starts from a number rather than an impression.

### Numbers

The gate is 279/279 checks over **8/8** harnesses now, the eighth being the
fuzzer's fixed-seed pass, at roughly 120 s. With `--wsl` it is 415/415 over
10/10.

Track A: A5, A6 and A8 remain. Track B: **28 findings, 11 fixed** — H-28 is
this entry's.

## 2026-09-27 — A6: a gadget needs two parsers, so measure two

`h1attack` has asked since A0 whether our server can be desynchronised, and
the answer has always been no. Today that turned out to be a smaller claim
than it reads as.

A single origin server cannot smuggle a request past itself. The attack *is* a
disagreement — one parser reads one message where the next reads two, and
nobody authorised the second one — so an instrument pointed at one
implementation can, in principle, never see one. RFC 9112 §11.2 says as much
in its first sentence, and it took building the thing to notice that the
section's own wording had been sitting in `h1attack`'s comments for weeks:
*"The real TE.TE differential needs two implementations disagreeing — that is
http-garden, PLAN.md A6."*

Four instruments, and the whole write-up is
[`TestingAgainst_Smuggling.md`](TestingAgainst_Smuggling.md).

### The line between asserting and observing

`tests/h1desync` sends 38 ambiguously framed messages. What makes it worth
having is not the count but the split.

**24 carry a normative sentence**, quoted in the source next to the payload it
governs. §6.3 item 4 gives a Transfer-Encoding whose final coding is not
chunked a MUST *and* a status code. §6.3 item 5 does the same for an invalid
Content-Length, §5.1 for whitespace before a colon, §7.1 for a chunk-size that
is not `1*HEXDIG`. Hermod: 24/24.

**14 do not**, and there the harness says nothing. §6.1:

> A server MAY reject a request that contains both Content-Length and
> Transfer-Encoding or process such a request in accordance with the
> Transfer-Encoding alone. Regardless, the server MUST close the connection
> after responding to such a request to avoid the potential attacks.

Asserting a preference on the first half would be this repository's taste
wearing conformance's clothes. What *is* asserted is the second half, the
close — and that is a requirement nothing here had been checking.

Three of the 24 run the other way on purpose. `te-ows-spaces`, `te-ows-htab`
and `te-mixed-case` are well-formed chunked requests in unusual but legal
clothing, and they **must** be decoded. A harness that only ever demands
rejection gives its best score to a server that rejects everything, which is
not conformance either.

### Ten disagreements

`tests/smuggle.sh` runs the same probes against Hermod, Go's `net/http` and
Node's `node:http` and joins on the probe id. 28 rows agree. The vocabulary is
deliberately coarse — how many responses, which codes, did it hang up —
because two servers never produce identical bytes and anything richer would
report a difference on every row.

**Six of the ten are Go's**, and two are a MUST violation rather than a
divergence. `net/http` answers the CL.TE and TE.CL shapes with 200, then
serves the hidden request, and **leaves the connection open**. Verified by
hand outside the harness against go1.24.4, because a claim about somebody
else's widely used code deserves more than a table cell:

```
HTTP/1.1 200 OK … Content-Length: 0
HTTP/1.1 404 Not Found … 404 page not found        ← the hidden request
(connection still open)
```

`chunk-bws` is the same door from another angle: Go accepts `5 ` as a
chunk-size where the grammar is `1*HEXDIG` and an extension must begin with
`;`. `lf-only-headers` is not a defect at all — §2.2 permits a bare LF — and
is exactly as useful for building a chain.

**Three are ours, and they are one finding.** `te-dup`, `te-obf-sp` and
`te-chunked-chunked` all reduce, via RFC 9110 §5.3's rule that repeated field
lines combine, to `Transfer-Encoding: chunked, chunked`, which §6.1 forbids a
sender to produce. `AHTTPPDU.cs:422` asks only whether the **last** coding is
chunked — right for `chunked, gzip`, where §6.3 item 4 then requires the 400
we give it, and silently dropping the duplicate here. Not a violation: §6.1
binds senders and item 4 does not fire. But it is accepting a framing no
conforming client may send, on the one field smuggling is made of, while both
peers refuse it. Filed as **H-29**.

### Two defects in our own instrument

A6 is the first thing here that needs the response count to be exactly right
rather than roughly right, and it found that it was neither.

`Checks.ResponseCount` counted occurrences of `"HTTP/1."`. The demo's error
responses carry `Server: Hermod HTTP/1.1 Demo`, so a single 400 counted as two
responses — and only on the code paths that set that field, which is why
nothing had noticed. Anchoring the match to the start of a line fixed that and
broke pipelining instead: a response whose predecessor's body does not end in
CRLF — `helloHTTP/1.1 404`, straight off Go's wire — became invisible, and
**six rows of the first differential table were wrong because of it**. It
parses the framing now: status line, header section, the body the framing
announces, on to the next, and it stops rather than guess. Falsified both
ways, which is the only reason to believe the third version: the substring
count fails 4 `h1desync` checks, the line-anchored count fails 2 `h1conn`
ones.

`RawConnection` could not tell "the peer hung up" from "the read window
expired" — which is the entire content of §6.1's close requirement.
`PeerClosed` says which.

### The Garden

`tests/http-garden/` is Hermod as a target in
[the HTTP Garden](https://github.com/narfindustries/http-garden): 45 HTTP
implementations in Docker, each answering with a JSON description of the
request **as it parsed it**, so a disagreement is visible field by field
rather than inferred from a response count. A Dockerfile on the Garden's own
pattern, and `HermodGarden`, which runs Hermod on `0.0.0.0:80` and answers in
that format.

It runs. Against `tornado`, the `chunked, chunked` payload produces two
clusters, and the parse tree shows the mechanism instead of implying it:

```
hermod: [ HTTPRequest(method=b'POST', uri=b'/echo', version=b'1.1',
                      headers=[(b'host', b'a'),
                               (b'transfer-encoding', b'chunked, chunked')],
                      body=b'') ]
tornado: [ HTTPResponse(version=b'1.1', method=b'400', reason=b'Bad Request') ]
    0. hermod
    1. tornado
```

That is H-29 from a third implementation, corroborating `smuggle.sh` from an
instrument that shares no code with it.

What is *not* automated is the other forty-four targets. The Garden builds
every one from source with clang and ASan; that is compiler-hours and
gigabytes, so `--build --with <target>` takes them one at a time and the thing
is run by hand. Three limitations of our target are written down rather than
left to be discovered later: Hermod's parsed headers are a case-insensitive
dictionary, so field order and duplicate field lines are not reportable; an
exotic method is answered 405 rather than described; and there is no ASan for
managed code.

### Three traps, since they each cost real time

**The URL in `PLAN.md` was wrong.** `narf-industries/http-garden` does not
exist; the organisation is `narfindustries`, no hyphen. GitHub answers 404 for
a missing repository the same way it answers for a private one, so `git clone`
sat waiting for credentials instead of failing — twenty minutes spent
diagnosing WSL networking for a typo.

**The checkout directory name is load-bearing.** `tools/targets.py` hardcodes
`_NETWORK_NAME = "http-garden_default"` and Compose derives the network from
the directory, so a checkout in `/tmp/hg` gives `hg_default`, the repl finds
no containers, prints one warning naming all fifty services, and then answers
every payload with nothing. An empty result that looks like a result.
`tests/http-garden.sh` refuses a directory that is not named `http-garden`.

**A tool that did not run reports no findings.** The first `tests/smuggler.sh`
printed a green "no CL.TE or TE.CL issue reported" for a run that had died on
its first line with `Cannot find config file` — `-c` takes a bare name,
because smuggler tests `configfile[1] == '/'` to decide whether a path is
absolute, which `D:/…` fails. The no-findings check is now gated on coverage,
and coverage is counted from the config file rather than assumed: 134/134 for
the default set, 966/966 for `--config doubles`. Pointed at a dead port it now
says "not established" twice in red.

### Numbers

The gate is **303/303 over 9/9 harnesses**, ~135 s. With `--wsl`, **477/477
over 12/12**. smuggler: 134/134 mutations, nothing found. h2csmuggler: no h2c
surface, now a pinned regression.

Track A: **A5 and A8 remain**. Track B: **29 findings, 11 fixed** — H-29 is
this entry's, and the Go one is not ours to fix.

## 2026-09-27 — H-29 fixed, and the two defects underneath it

A6 found it in the morning; it is pinned by the afternoon
([Hermod#54](https://github.com/Vanaheimr/Hermod/pull/54), two commits). The
short version is one predicate. The longer version is why fixing one predicate
took three files.

### The predicate

`IsChunkedTransferEncoding` asked whether the **last** transfer coding is
chunked. Right question for `chunked, gzip`, where RFC 9112 §6.3 item 4 then
requires the 400 we already gave it. Wrong question for `chunked, chunked`,
which it accepted and de-chunked once.

§6.1 forbids a *sender* to apply chunked more than once and states no
recipient rule, so accepting it violated nothing — which is exactly the
argument for refusing. No conforming client can produce the message; a
recipient that accepts it disagrees about where the body ends with every
recipient that does not; and that disagreement is the whole of what request
smuggling is. Go says 501, Node says 400.

The server's 400 is a check of its own, with its own message, because being
stricter than the RFC is a **choice** and putting it in the same clause as the
MUST above it would have hidden that. Same discipline as `h1desync`'s split
between the 24 probes that carry a rule and the 14 that do not.

### Three parse paths, three answers — H-30

Getting the two-line spellings (`Transfer-Encoding: chunked` twice, which RFC
9110 §5.3 makes identical to `chunked, chunked`) to reach that predicate meant
finding where repeated field lines are combined. The answer was: in one place
out of three.

Only `HTTPRequest.TryParse`'s server overload joined them. The public
`TryParse(text, out request)` and **every HTTP response** went through the
`AHTTPPDU` constructor, which kept them as a `String[]` — and
`GetHeaderField<String>` cannot cast a `String[]` to a `String`, so it
returned null:

> a message carrying `Transfer-Encoding: chunked` twice was read as declaring
> **no transfer coding whatsoever**.

Not an odd one. None. Measured across all three paths before and after, in a
throwaway program that printed the same eight inputs three times; that table
is the reason this was found at all, rather than the predicate being fixed on
its own and the two-line case quietly continuing to do something else.

### The client half: wrong, then right

The prediction was that the client would mis-frame such a response. It does
not: `TryValidateResponseFraming` reads the raw header lines and has always
refused a transfer coding it cannot frame. Measured on unmodified master, and
the prediction had been flagged as unverified precisely because it came from
reading code rather than running it.

What the measurement *did* show is a real defect one step further on: the
refusal **kept the connection**. The reason for refusing is that the body's
end is unknown, so the body was never consumed, and the next response read on
that connection begins inside it —

    response 1      : 0 - ClientError          (correctly refused)
    IsHTTPConnected : True                     (and kept)
    response 2      : 0 - ClientError - "Invalid HTTP response status line"

— because what it read was `5\r\nhello`. One line to fix.

It only happens when the body arrives in a **later TCP segment** than the
head. Written the obvious way, with the response in one write, the leftovers
land in the client's own buffer and are dropped with it: the first version of
the test was green before the fix. It flushes head and body separately now,
and that arrangement is most of what the test is.

### Verification, and one trap in it

17 tests, walking all three parse paths, with five legal single-chunked
spellings alongside — a rule that rejects too much is not an improvement on
one that accepts too much. Each change reverted on its own: the server check
costs 4 tests, the exactly-once rule 2, the line combining 2, the client line
1. 832/832 in `Tests.HTTP.` + `Tests.HTTPS.`

The trap was in the falsification harness rather than the code.
`shutil.copy2` preserves mtime, and MSBuild decides what to recompile from
mtime, so a restored file **older** than the assembly built from the reverted
one was silently not rebuilt — each case could have been measuring the one
before it. Re-run with an explicit `os.utime`; the figures above are from the
clean pass. Nothing about the earlier numbers changed, which is luck rather
than vindication.

### The outside witness

The differential that found this reported the fix without being asked:

```
no longer disagreeing — delete these lines from tests/smuggle-known.txt:
  te-dup              (was TWO,REJECT,REJECT, now all agree on REJECT)
  te-obf-sp           (was TWO,REJECT,REJECT, now all agree on REJECT)
  te-chunked-chunked  (was TWO,REJECT,REJECT, now all agree on REJECT)
```

**10 disagreements down to 7**, and the remaining seven are all Go's. That
second half of the known-file bargain — reporting a row that *stopped*
disagreeing — is the easy one to leave out, and it is the only thing that
keeps such a list from growing forever.

### And one more empty result that looked like a result

Re-running the differential against the patched build with the demo host down
produced a full table: every row disagreeing, ten NEW findings, "0 agree, 38
disagree". `h1desync` prints `OBS…ERROR` per probe when it cannot connect, so
the file is not empty — and "not empty" was the whole of the check. It counts
non-ERROR rows now and refuses outright.

That is the third time in two days: the empty `FAIL` line from
`tests/interop.sh`, `smuggler.sh` reporting no findings for a scan that never
ran, and this. The pattern is always the same — an instrument that cannot
reach its subject produces output shaped exactly like a measurement.

### Numbers

Pin: `c85de5a2` → `531c0ed5`. Hermod's gate filter **832** (was 738; 17 are
this fixture, the other 77 came with master). This repo: **303/303 over 9/9**,
and **477/477 over 12/12** with `--wsl`.

Track A: A5 and A8 remain. Track B: **30 findings, 13 fixed**.

## 2026-09-27 — A5: the chain, and a detector that has never fired

A6 ended with seven probes on which Hermod, Go and Node place the end of a
message differently, and with the observation that a disagreement is only an
attack when two implementations are chained. A5 builds the chain: nginx 1.27,
HAProxy 3.0, Caddy 2, Apache httpd 2.4 and Envoy 1.31, each reverse-proxying
the demo host. All pulled, none built — the deliberate opposite of the HTTP
Garden, which compiles every target from source with clang and ASan.

`tests/proxy.sh` measures four things and they are not equally strong. The
write-up is [`TestingAgainst_Proxies.md`](TestingAgainst_Proxies.md).

### The easy half: the demo still works behind all five

The whole 78-check curl matrix through each chain, against 78/78 direct —
which is what makes the column readable, since a difference is then the
proxy's doing and not a pre-existing failure. nginx 72, HAProxy 77, Caddy 75,
Apache 73, Envoy 71.

The 26 differences cluster into four recognisable behaviours: answering an
HTTP/1.0 request as 1.1, refusing or rewriting `OPTIONS *`, declining to
forward an `Upgrade` nobody configured them for, and — Envoy alone — refusing
an unregistered method, which takes out `QUERY`. None is a Hermod defect, and
each is recorded by name so that a *new* one fails.

### The informative half: what a proxy does with an ambiguous message

`h1desync --observe` through each chain against the same run made directly,
in A6's vocabulary. 40 rows differ across the five, and three are worth
keeping:

**`chunk-bws` goes through all five.** A chunk-size followed by a bare space —
`5 \r\n`, where the grammar is `1*HEXDIG` and an extension has to begin with
`;`. Hermod alone answers 400; every one of the five forwards it in a shape
that gets the hidden request executed. A6 had found Go accepting it and filed
it as Go's; it turns out to be near-universal.

**Caddy splits `cl-te` and `te-cl` into two requests.** Caddy is Go's
`net/http` underneath, and this is exactly the behaviour A6 measured in Go
directly — the same finding arriving through a different door, which is the
sort of corroboration a differential is for.

**Apache answers 500 where Hermod answers 400.** For the three chunked-twice
spellings Hermod refuses with 400 and closes, and Apache turns that upstream
close into a `500 Internal Server Error` of its own. Apache's translation, not
ours — and visible only *because* H-29 landed that morning: before it, Hermod
would have answered 200 and then served the hidden request.

### The part that matters: a detector with no evidence behind it

The response count on the attacking connection answers the wrong question
through a proxy. Two responses mean the *front end* saw two requests and
forwarded both — that is pipelining, and its policy engine saw both. The
attack is the front end seeing one where the back end sees two, and on the
attacking connection that is invisible.

Where it shows is the next connection: the extra response sits in the proxy's
pooled upstream connection and goes to whoever asks next. So
`tests/proxy-poison.py` sends the payload, then asks innocent questions on
fresh connections.

No chain poisons. That would have been a comfortable place to stop.

**Calibration.** A back end was built that answers one request with two
responses — verified on the wire, one request in and `200 OK` plus `418 I'm a
teapot` out, which is exactly the state a successful desync leaves behind —
and put behind each of the five proxies in turn.

    haproxy   clean - the proxy absorbed it
    nginx     clean - the proxy absorbed it
    caddy     clean - the proxy absorbed it
    httpd     clean - the proxy absorbed it
    envoy     clean - the proxy absorbed it

All five discard the upstream connection rather than pass the extra response
on. **The detector has never been seen to fire through any of them.** So
"clean" means "no chain here produced an attack, and these five would have
absorbed one in any case" — a real statement about the chain and a weak one
about the origin.

It stays in the suite. It is the right instrument, it costs seconds, and the
day a sixth proxy is added that does not absorb, it starts meaning something.
What changed is that the write-up says this rather than quoting 32/32 and
moving on.

The honest summary of A5 is that the chain is safe for two independent reasons
and neither was arranged: Hermod refuses the ambiguous framings and hangs up,
and the proxies would have absorbed the consequences if it had not.

### Two traps

**`MSYS_NO_PATHCONV=1` must not be exported.** It is needed so Git Bash does
not rewrite `/mnt/d/...` before `wsl.exe` sees it — the path arrived as
`C:/Program Files/Git/mnt/d/...`. Exported, it also stops `/dev/null` being
translated for native Windows binaries, so every `curl -s -o /dev/null` in the
driver began to fail. The first of those is the check for the demo host, which
duly reported the demo down while it was answering 200 in the next shell
along. Per-command now, the way `autobahn.sh` has always done it.

**And one I walked straight into.** The first `proxy-poison.py` reported the
status codes on the attacking connection by anchoring `HTTP/1.` to the start
of a line — the exact under-counting mistake diagnosed and rejected in
`Checks.ResponseCount` the same morning, where the other cheap trick,
counting substrings, over-counts instead. Doing it right means walking the
framing. The verdict needs only the first status of a single-response
follow-up, so the wrong thing was removed rather than the walker duplicated.

### What is not done, deliberately

The reverse direction from the original sketch — Hermod's `HTTPClient`
through a proxy to a foreign origin. `tests/interop.sh` already points that
client at Go's and Node's servers directly; putting a proxy in between
measures the proxy. Left out on purpose rather than forgotten.

### One run in five that nobody can explain

Four runs of 32/32 and one of 14/32 — everything from `poison/haproxy`
onwards. Not reproduced, and three explanations tested and discarded: not
Hermod under proxy load (the same workload passes repeatedly against the same
binary, and the demo was answering afterwards), not a stale upstream pool
(kill the demo all five are pooled against, start another, and all five
answer 200 at once), not the driver owning the demo's lifetime (re-run
exactly, 32/32). The failing run was the one whose predecessor had been killed
mid-flight, which is the likeliest story and is not evidence.

It is written down rather than rounded off. What was done about it is not a
fix: the eighteen crosses said nothing about their common cause, so the driver
now checks between sections that the demo still answers and stops with
"the demo host stopped answering on :8080 after the framing section",
keeping its log. The next occurrence names itself; the suite is no more
correct and a good deal easier to believe.

### Numbers

`tests/proxy.sh`: **32/32**, about ten minutes, nightly on `ubuntu-latest`.
63 recorded differences — 22 curl, 40 framing, 1 via (Apache drops the
trailer section, which is allowed).

Track A is **done but for A8**. Track B: 30 findings, 13 fixed.

## 2026-09-27 — A8: the one consumer that was not written to be a test

Everything else in this repository judges the demo with code somebody chose to
point at it: our harnesses, curl, five foreign stdlib clients, five reverse
proxies. A browser is not that, and it is the least forgiving HTTP/1.1
consumer in daily use.

Three engines through Playwright — Chromium, Firefox and WebKit. WebKit is the
reason for the dependency: the only way to reach Safari's engine from a
script, and the engine nobody tests. **27 checks, 24 pass, all three engines
agreeing on every one.** Write-up:
[`TestingAgainst_Browsers.md`](TestingAgainst_Browsers.md).

### The battery runs in the page

The driver navigates to the demo's own `/` document and evaluates the battery
inside it, so every `fetch`, `EventSource` and `WebSocket` is a same-origin
request from a real page — the only arrangement in which CORS, connection
reuse and Resource Timing mean anything. No page is served for the occasion.
A `/browser` route would have made this convenient and would have measured
that route.

Four of the nine checks are things nothing else here can establish:

| | |
|---|---|
| `performance.nextHopProtocol` | the browser saying it spoke `http/1.1`. Everything else is us asserting the protocol we believe we used |
| `EventSource` | curl can read an SSE body; only a browser has the client half — event-type dispatch, `id`, `retry` |
| `connectStart === connectEnd` | the browser's own account of keep-alive |
| CORS | curl cannot test it at all. It sends the request and is answered |

### The three failures are one finding

H-10, and it has sat in the table since A0 marked it "Browser-visible (A8)".

The demo grew a `/cors` route that sets `Access-Control-Allow-Origin`, so the
simple cross-origin GET works — Hermod can set the field. A POST carrying a
custom request header is not simple, so the browser sends a preflight:

```
> OPTIONS /cors          (the browser)      < 405 Method Not Allowed
                                            < Allow: GET, POST
> POST /cors             (the same, curl)   < 200 OK
```

Chromium says `Failed to fetch`, Firefox `NetworkError when attempting to
fetch resource.`, WebKit `Load failed`, and all three mean the preflight.

`OPTIONS` is deliberately not registered on that route. A handler there would
answer the preflight and hide the gap the route exists to show — the same
reasoning as the demo's hand-written `HEAD` registrations, which H-23 is
about.

### Three checks that were wrong before they were right

Each looked like a server defect for a few minutes, and each was mine:

- **The chunked body ends with a newline** — 33 octets, measured.
  `tests/interop.sh` compares through a `$(...)`, which strips trailing
  newlines on both sides and so never had to know. A string comparison in
  JavaScript does.
- **`/large` does not serve ranges.** It is deliberately a plain
  octet-stream, so a Range check pointed at it measured that choice.
  `/files/resource.txt` is the route that answers 206.
- **The demo's events are named.** It sends `event: tick`, and `onmessage`
  fires only for unnamed events — so the first version waited twenty seconds
  for a message type the server never sends.

Three for three: every failure in the first run was the harness, not the
server. That is the usual ratio for a new instrument and the reason none of
them was recorded before being chased.

### And one in the driver

`grep -E '^DIFF\t'` does not match a tab. GNU grep leaves `\t` undefined in
ERE and treats it as a literal `t`, so the join lines the runner emits for
`tests/browser-known.txt` would have passed straight through into the report.
Caught by testing the pattern rather than the script; `$(printf '\t')` now.

### A deviation from the plan, stated

The plan asked for `tools/browser-interop.ps1` on the HTTP/3 model. This is
bash plus a Node module, because this repository removed its PowerShell
runners on purpose: two implementations of one runner produce two numbers that
look like agreement, and the siblings paid for that twice — once with an
`$Args` parameter that silently never bound. What was taken from the HTTP/2
script is its good idea: the page runs the battery and reports a verdict,
rather than the driver scraping a DOM and guessing when the run finished.

### Numbers

`tests/browser.sh`: **24/27**, nightly on `ubuntu-latest`, no Docker and no
WSL. The demo stays on loopback — the cross-origin twin is `http://localhost`,
which reaches a loopback listener perfectly well, and a test run has no
business widening a listener it did not have to.

**Track A is complete.** Track B: 30 findings, 13 fixed.

## 2026-10-01 — Advance the pin, and a bodiless response that now states its length

Hermod `531c0ed5` → `5ab74d7f` (55 commits), Styx `67cc7495` → `ba317094` (5).
All three repositories in the family now pin the same pair; the HTTP/2 and
HTTP/3 siblings moved to it earlier the same day.

`against-hermod-master` had been green five nights running and tested exactly
this pair on `windows-latest`, build + the 877-test filter + the harness suite.
That covers the gate. What it does not run is the eight nightly-only suites, so
those were measured here before the push — **all of them**, which makes this the
best-evidenced bump of the three.

| | |
|---|---|
| build | 0 errors |
| in-process | **877** = 876 `Tests.HTTP.` + 1 `Tests.HTTPS.` (was 832) |
| ↳ WebSockets | **148** (was 87) |
| ↳ regression selection | **372**, unchanged |
| gate harnesses | **9/9** |
| `--wsl` | **12/12** — Debian curl 78/78, foreign peers 58/58, smuggling differential 38/38 |
| Autobahn, server | **481/517**, 36 declined, 0 hard failures — floor exactly |
| Autobahn, client | **445/517**, 72 declined, 0 hard failures — floor exactly |
| proxies (A5) | **32/32**, every difference already in `proxy-known.txt` |
| browsers (A8) | **24/27**, unchanged — still H-10 on all three engines |
| smuggler (A6) | **3/3**, 134/134 mutations, nothing found |
| fuzz (A10) | no findings, seed 20260926 |

Not one known-findings file changed: `smuggle-known.txt`, `proxy-known.txt` and
`browser-known.txt` all came back byte-identical, so nothing newly differs and
nothing stopped differing.

### What was actually in it for HTTP/1

Only six of the 55 commits touch code this repository exercises — the rest is
HTTP/2, DNS and Modbus. Two groups matter.

**`46d38b38`: a response without a body says that its length is 0.** Before it,
a bodiless 401, 404 or redirect stated neither `Content-Length` nor
`Transfer-Encoding`, so by RFC 9112 §6.3 its body ended when the connection
did — and a client on a kept-alive connection waited for the rest of an empty
body until the server gave up, thirty seconds a request. The carve-out is the
part worth reading: 1xx, 204 and 205 as before, plus 304 and the answer to a
HEAD, whose length would be that of a representation they do not carry, plus
event streams, plus anything with a `Transfer-Encoding`. That is exactly what
RFC 9110 §8.6 requires, and it is why this is wire-visible without being a
conformance change. The framing walk in `tests/H1Core/Checks.cs` and the three
known-findings files are the things that could have noticed; none did.

**The WebSocket trio** — `ab95dc28`, `4766b74e`, `079a74f5`: a refused upgrade
is one HTTP message and is closed without a close frame; no close frame on a
connection that was never upgraded; a handshake is parsed once its header has
ended rather than from its first read. `AWebSocketServer.cs` gained 250 lines
and the WebSocket test count went 87 → 148. Both Autobahn directions came back
at their floors with zero hard failures, which is the witness that matters for
a change to the server's close behaviour.

### One failure, and it is not this bump

`HTTPServerSocketRegressionTests.Slow_TLS_Handshake_Does_Not_Block_Following_Accepts`
failed in the full run. Its second assertion gives a loopback accept **500 ms**
while a half-open TLS handshake is pending, and the fixture was run three times
at each pin: **1 of 3 failed at `531c0ed5`, 2 of 3 at `5ab74d7f`.** Flaky at
both. No production code on the TLS/TCP accept path changed in the range, the
test file is byte-identical across it, and the nightly reported 877/877 for this
pair on a GitHub `windows-latest` runner the same morning. Alone it passes in a
second.

The first reading of this was wrong and is worth recording as such: a single
run at the old pin came back 832/832, which looked like the bump having broken
something. It was luck. Three runs a side is what turned a suspected regression
into a measured pre-existing flake — the same lesson as the `h2priority`
harnesses in the HTTP/2 repository, where an assertion that depended on the
scheduler being quick was rewritten to depend on an ordering instead. Filed
upstream; it is `HermodTests` code, not ours.

Worth knowing about the box it was measured on: it was running test suites from
two unrelated repositories at the same time, under other sessions. A 500 ms
budget is not a property of the server.

### Two stale claims, neither caused by the pin

`CLAUDE.md` said the differential had **10** pinned rows and 28 of 38 agreeing.
`smuggle-known.txt` has held **7** since `71b0633` let the differential delete
its own lines — the file was right, the prose was three commits behind its own
commit. And the counts appeared in two places, only one of which anyone had been
updating. Both fixed, and the coverage table in `README.md` now names the
revision it was measured against rather than a date alone.

## 2026-10-02 — Advance the pin to bd34db7c: the accept loop moves to the thread pool, and the header timeout covers the whole header

Hermod `5ab74d7f` → `bd34db7c`, the merge of Hermod PR #79. Styx stays at
`ba317094`. All three repositories in the family pin that pair again: the HTTP/2
sibling moved to it in `a30a3eb`, the HTTP/3 sibling in `e758979`.

**Two pins, one measurement — and why that is honest here.** The suites were
started at `65b26095`, the commit both siblings pinned when this bump began.
While they ran, the HTTP/2 sibling moved on to `bd34db7c`, which settles a
deadlock in Hermod's HTTP/2 client tests (#69 × #72; see that repository's log).
Outside `Hermod/HTTP2` and `HermodTests/HTTP2`, `65b26095..bd34db7c` touches
four test files only — test-CA cleanup in `HermodTests/Helpers`, `Modbus`,
`PKI` and `TCP`, none in this repository's filters — and no product code. So
for HTTP/1 the two pins compile the same code, and the split below says which
pin each figure was measured at rather than pretending all of it ran twice.

| | | at |
|---|---|---|
| build | 0 errors | both |
| in-process, the gate's filter | **896/896** = 895 `Tests.HTTP.` + 1 `Tests.HTTPS.` (was 877) | both, identical |
| ↳ WebSockets | **149/149** (was 148) | both, identical |
| ↳ regression selection | **374/374** (was 372) | both, identical |
| harnesses, `--wsl` | **12/12** — curl 78/78 on both builds, foreign peers 58/58, smuggling differential 38/38, `h1fuzz` deterministic | both, identical |
| Autobahn, server | **481/517**, 36 declined, 0 hard — floor exactly | `65b26095` |
| Autobahn, client | **445/517**, 72 declined, 0 hard — floor exactly | `65b26095` |
| proxies (A5) | **32/32** | `bd34db7c` |
| smuggler (A6) | **3/3**, 134/134 mutations, nothing found | `bd34db7c` |
| browsers (A8) | **24/27**, unchanged — still H-10 on all three engines | `65b26095` |
| fuzz (A10), exploring | **not run**: no commit in the range touches the request, response or chunked parsers | — |

Not one known-findings file changed: `smuggle-known.txt`, `proxy-known.txt` and `browser-known.txt` came back byte-identical, in the Windows checkout and in the WSL clone the container suites ran from (a Linux-side clone, so that a WSL build could not overwrite the `bin/` the Windows runs were using).

**What was in it for HTTP/1.** Unlike the last two sibling bumps, this one is
not shared code only. Of the commits outside `HTTP2/`, the ones this repository
exercises:

- `e5a19bc7` — the TCP server builds and starts a new connection on the thread
  pool, not on the accept loop (`ATCPServer.cs` +481/−). A slow constructor or
  TLS setup no longer delays the next accept, which is exactly what
  `HTTPServerSocketRegressionTests.Slow_TLS_Handshake_Does_Not_Block_Following_Accepts`
  — the test the last entry recorded as flaky at both pins — asserts.
- `7665292c` — `AHTTPServer`'s `HeaderReadTimeout` bounds a request's header
  section as a whole, from when the server starts waiting for it, rather than
  each read. A client trickling one byte per read used to reset the clock on
  every byte; that is the Slowloris shape, and `h1attack` and `h1conn` came back
  unchanged.
- `8d8823b2` — a server with open event streams stops at once (`SSEServerStopTests`, new).
- `1781a088` — an HTTPS client made from an IP address, a port or a DNS name
  speaks TLS (`HTTPSClientTLSByDefaultTests`, new).
- `f3b1e2fe`, `c515e3b0` — the WebSocket and TCP servers report each closed
  connection once, and say who closed it.

**895 / 374 / 149.** `Tests.HTTP.` went 876 → 895 and the gate's filter
877 → 896 (`Tests.HTTPS.` is still one test, counted on its own). The
regression selection went 372 → 374 because `HTTPServerSocketRegressionTests`,
one of its eleven files, gained the accept-loop and header-timeout cases; its
filter in `HTTP1/README.md` did not change. WebSockets 148 → 149. The "431"
the README gave for the selection plus the four 2026-09-26 fixtures was measured
against `5ab74d7f` and is now labelled as such rather than re-measured.

## Next

**Track A is complete.** A8 landed on 2026-09-27, and with it every
third-party suite the plan asked for: curl, Autobahn both directions, five
foreign stdlib peers, five reverse proxies, two smuggling scanners, the HTTP
Garden, a parser fuzzer and three browser engines.

A5 and A6 landed the same day and are worth reading together: A6 found seven
probes on which Hermod, Go and Node place the end of a message differently,
and A5 took them into a chain, which is the only shape in which they are
attacks. None of them is, through those five proxies — with the caveat that
the detector for the final step has never been seen to fire, because all five
absorb a poisoned upstream connection whatever the origin does.

**What is left is Track B**: 15 open findings — this paragraph said 17 and
named H-27 and H-23 as the two with the widest reach; H-27 closed on
2026-10-03, and H-10, which this paragraph said a browser now demonstrated
rather than described, closed the day before. H-23 (`HEAD` is not derived from
`GET`) is the one of the two still open.

The pin moved to Hermod `5ab74d7f` on 2026-10-01, measured against every suite
this repository has rather than only the gate's — see the entry above.

**A7, A9 and A10 landed on 2026-09-26, A6 on 2026-09-27.** A7 is five
foreign clients and two foreign servers, 58/58, nightly on `ubuntu-latest`. A9
is `tests/h1bench`, not a gate, whose control column says our per-request
latency beats Kestrel's on the same loopback and whose `connect` scenario
produced finding **H-27**. A10 is `tests/h1fuzz`, deterministic in the gate
and exploring nightly, which produced **H-28** thirty seconds into its first
run. A6 is the smuggling differential — 24 assertions in the gate, three
implementations compared nightly, two third-party suites, and Hermod added to
the HTTP Garden — which produced **H-29** and a MUST violation in Go's
`net/http`.

**Track B: 30 findings, 13 fixed upstream, all of them whole.** H-1; H-2 as of
2026-09-24, which took four fixes against an estimate of one; H-3, which moved the
RFC 9110 §11 framework into the shared library on the way; H-16, which had been
fixed upstream for a week before anybody re-read the row; H-25, the Warden killing
live connections; H-26, its scheduling, which was three defects against an
estimate of two; and on 2026-09-26 the five of [#43](https://github.com/Vanaheimr/Hermod/pull/43)
— H-21, H-22, H-4, H-6 and H-8 — of which three turned up a second defect
sitting next to the one they were about.

What that leaves, roughly by value: **H-23** (`HEAD` not derived from `GET`),
**H-24** (six reason phrases that predate RFC 9110 — a decision rather than a
fix), **H-5** (the RFC 9111 cache, the one genuinely large item), **H-7**
(`Alt-Svc`, the bridge to the h2/h3 stacks), **H-10** (CORS preflight, which A8
would see) and nine more. **H-13** is newly unblocked: the structured-fields
parser a `Content-Digest` needs now exists. Then A5–A10.

One decision is still open and is not a finding: the CI gate here selects
`Tests.HTTP.` and `Tests.HTTPS.`, and reaches neither `Tests.TCP` nor
`Tests.Warden` — the layer `AHTTPServer` is built on, and the layer H-25 and
H-26 were about. Widening the filter changes what CI means, so it belongs in a
decision rather than in a commit that was about something else.

**Three lessons from these two weeks are worth keeping in view. All three cost
real time and all three are cheap to avoid.**

*A bump is not finished until the findings it might have closed have been
re-read.* H-16 read "the general HTTP server has no `Upgrade` dispatch" while
Hermod had grown exactly that on 2026-09-16, with its own tests. The row described
the state of a pin that had not moved since 2026-08-13; the bump of 2026-09-23
brought the fix in and nobody looked. Third time in a week a finding outlived the
thing it described, after A11 and after H-2's first half.

*Unit tests reach for the shape that is easy to construct.* Nineteen tests for the
server-side compression filter all handed it a response whose body was already a
byte array, which is the only shape you naturally build in a test — and the defect
was in the path where the body is still a stream. The wire harnesses found it on
the first run.

*A number that is true of a branch is not yet true of master.* The H-2 commit
published a gate of 605, measured before the merge; CI printed 611, and the six
were a commit that had landed on Hermod master while the PR was open. A day later
the same thing happened with code rather than a count: 28 commits arrived under
the H-26 branch, one of them a second fix to the very reaper H-26 reschedules. The
merge was textually clean, which is not the same as correct, so everything was
re-run against the merged tree — including master's own test for that other fix.

---

## 2026-10-02 — Dependencies, and what the bump found

A maintenance pass, with one result worth more than the housekeeping.

### The pin

Hermod `bd34db7c` → **`0a3f2b8f`**, three commits, all already in master. The one
that matters here is *"the TLS certificate context is built when the server
starts, not by its first client"* — it touches `ATCPServer`, which is what both
our listeners stand on. **895/895** under `Tests.HTTP.` and the gate at
**303/303**; Styx needed no bump, it was already at master tip.

### The proxies got stricter, and that is the finding

nginx 1.27→1.31, HAProxy 3.0→3.4, Envoy v1.31→v1.39. Caddy and httpd float on
their major tags and were current already.

A5 still reports **32/32** — but three recorded differences *disappeared*, and
the script said so itself rather than leaving them to rot:

```
no longer differing — delete these lines from tests/proxy-known.txt:
    framing	envoy	chunk-lf-only
    framing	haproxy	cl-list-diff
    framing	nginx	chunk-lf-only
```

Both `chunk-lf-only` rows were `direct=REJECT chain=TWO`: Hermod refused the
message, and the chain turned it into **two requests**. That is the shape a
smuggling gadget actually takes, and nginx and Envoy have stopped producing it.
Caddy still does (`chain=ONE`), on an image that was not bumped — which is the
control that makes the other three mean something.

The three lines are deleted. A future version that reintroduces one now fails
the run instead of matching a stale entry.

### Two environment traps, neither of them a conformance result

Both presented as failures and cost time before being understood, which is the
only reason they are written down.

**All five proxies "never answered".** Including the two whose images had not
changed — which is what identified it as the environment rather than the bump.
WSL2's localhost relay had gone stale: containers answered inside WSL and not
from Windows, and `tests/proxy.sh` probes `127.0.0.1` from the Windows side.
`wsl --shutdown` fixed it. The daemon then has to be restarted by hand, and
`sudo service docker start` is the wrong recipe here — it wants a password and
hangs with no tty. `wsl -d Debian -u root service docker start` needs none.
CLAUDE.md said the runner scripts start the daemon themselves; **no script
does**, and that claim is now corrected rather than left to mislead the next
reader.

**`✗ poison/httpd`, "Python wurde nicht gefunden".** The Windows Store alias
stub intercepting `python` for exactly one probe while the other four in the
same run were fine. Clean on re-run. Worth noting only because a red line on the
*poison* detector is the one result here nobody should wave through.

### Stale numbers, found by reading rather than by failing

Nothing caught these, which is the point of recording them:

- **H-29 appeared twice in the findings table** — once `⬜` as originally
  reported, once `✅` as fixed. The fix added a row instead of updating one, so
  the plan claimed an open finding that had been closed five days earlier.
- `CLAUDE.md` said **561** NUnit tests in its header and **895** thirty lines
  later; the gate was **279/279** in one place and **303/303** in another; the
  findings were "tracked as H-1…H-26" when they run to H-30.
- `PLAN.md`'s sequence diagram still showed `⬜A5` and `⬜A8` after both closed,
  and its second milestone read "two of three" when it was three.

The headings were kept current and the prose underneath was not. Markers make
staleness *visible*, not impossible.

### Also current, for the record

`actions/setup-node` v4→v7 (the only Action behind; checkout, setup-dotnet and
upload-artifact were current), Node 22→24 in the nightly, Playwright's floor
raised to `^1.63.0` to match what the lockfile already resolves.

**Not done, deliberately:** NUnit **4.6.1 → 5.0.0** in `HermodTests` and
`StyxTests`. A major version across two foreign repositories and ~1 500 tests is
not a maintenance pass, and this repository has no NuGet dependencies of its own
to update — every package here lives in a submodule. `Grpc.Net.Client`
2.83→2.84 and `Microsoft.NET.Test.Sdk` 18.10.0→18.10.1 are likewise upstream.

### The known-file bargain, and a hole in it

A peer session reviewing the above made the sharper point: three rows left
`tests/proxy-known.txt` for a reason outside this repository, and **the file
alone cannot tell "we got stricter" from "they got stricter."** It recorded a
date and not a version, so a reader six months from now sees fewer lines and no
way to attribute them.

So the file now carries the images it was measured against, `--update` writes
them from the compose file rather than leaving it to whoever remembers, and this
particular prune says in the header that it was them: nginx and Envoy stopped
splitting `chunk-lf-only` downstream while an unbumped Caddy still does.

Chasing that turned up a real bug one level up. Running
`tests/proxy.sh --only nginx --filter framing` printed:

```
no longer differing — delete these lines from tests/proxy-known.txt:
    curl	nginx	--http1.0 downgrades the exchange
    curl	nginx	HTTP/1.0 status line echoes the version
    …
```

Every one of those is a *valid* row. The curl section had not run — it was
filtered out — so nothing matched it, and the staleness check read "not found"
as "no longer differs". Following that advice would have deleted six recorded
differences the run never looked at.

The loop already guarded against one version of this: a proxy that failed to
come up is skipped, with a comment saying so. The author saw the proxy case and
not the section case, one level up. Now `section "$kind" || continue` sits
beside it: **a row is stale when it was looked for and not found, never when it
was never looked for.** Verified both ways — the filtered run proposes nothing,
and the full run still reports 32/32 with no stale rows.

Also worth recording, since the peer reported it and it was wrong: `proxy.sh`
does **not** have six bare `exit 1` paths. Five print a diagnosis first, and the
sixth is inside `demo_still_up()`, which prints three lines and fifteen of the
demo's log. The symptom it was reported from — a log containing the demo banner
and nothing after — remains unexplained, and is not that.

### The driver that started the wrong binary

The peer chased its own unexplained `exit 1` to the end and the answer turned
out to be ours, in four scripts rather than one.

A tree built under Windows carries **both** apphosts side by side:
`Demo/bin/Debug/net10.0/HTTP1.Demo` is an ELF binary and `HTTP1.Demo.exe` a PE
one. Every driver selected between them like this:

```bash
DEMO_EXE="$ROOT/Demo/bin/Debug/net10.0/HTTP1.Demo"
[ -f "$DEMO_EXE.exe" ] && DEMO_EXE="$DEMO_EXE.exe"
```

— preferring the `.exe` *because it exists*, with no idea what it is running on.
Driven from inside WSL, that launches a **Windows** process through binfmt
interop. It starts perfectly, binds the Windows host's `0.0.0.0`, prints
`Ready.` into the log, and then the readiness poll on the VM's own `127.0.0.1`
times out against a demo that is running on a different machine. The log
therefore contains both a clear diagnostic *and* a healthy-looking startup
banner, which is how it read as a silent failure to someone looking at the tail.

Now `case "$(uname -s)"` guards it, in `run-tests.sh`, `proxy.sh`, `browser.sh`
and `smuggler.sh`. Verified on both sides: Git Bash resolves to `HTTP1.Demo.exe`
and WSL to `HTTP1.Demo`, and the Windows gate is unchanged at 9/9.

**Why CI never caught it:** a Linux build produces no `.exe` for the line to
prefer, so on `ubuntu-latest` the bug is unreachable. It needs a Windows-built
tree driven from Linux — which is not a configuration CI has, and is exactly
the one a developer on this machine reaches for. A green CI leg was never
evidence about this path.

Worth separating from the peer's hypothesis, which did not hold: it proposed
that the host-side readiness check polls the container-facing hostname
(`host.docker.internal`). It does not — the poll is on `127.0.0.1`, and
`DEMO_HOST` is only handed to `docker compose` and printed. Right symptom, right
instinct that the Linux branch was at fault, wrong mechanism. The evidence it
supplied was what made the real one findable.

### The shape all three had in common

Worth separating from the fixes, because the fixes are small and this is not.

Three defects surfaced in two days, found three different ways, and they are the
same defect:

| | The signal | Why it could not fail |
|---|---|---|
| `tests/proxy-known.txt` | "every difference already recorded" | pruning a row was indistinguishable from never looking for it — the file recorded a date, not a version, so it could not say whether we got stricter or the proxy did |
| `--filter framing` | "no longer differing — delete these lines" | a section that did not run matched nothing, and *not found* was read as *no longer differs* |
| the `.exe` preference | a green nightly proxies leg | a Linux build produces no `.exe`, so the faulty line was **unreachable on CI**. The leg was never evidence about that path at all |

Each was green for as long as it existed. None of them was a test that passed
when it should have failed — they were checks **structurally incapable** of
failing, read for weeks as passes.

That is a different failure mode from a bug, and it is not caught by running the
suite more often: running it again reproduces the same vacuum. It is caught by
asking of a green check *what would have to be true for this to go red*, and
noticing when the answer is "nothing reachable from here".

The third one is the sharpest, because CI is exactly where this instinct is
weakest. `ubuntu-latest` was green on the proxies job every night while the line
that broke a developer's run could not execute there. A passing CI leg is
evidence about the configuration CI runs, and about no other.

(The first two were found and fixed here, `788554e` and `8c7372d`. A peer
session reports a fourth of the same shape in a sibling repository — a `$Args`
parameter that silently never bound — which I have not verified and record as
theirs rather than as a finding of ours.)

Also checked, so it is not left ambiguous: **neither sibling needs the apphost
fix.** HTTP2ConformanceTests runs the built `.dll` through `dotnet`
(platform-neutral IL, no apphost to prefer) and HTTP3ConformanceTests names the
extensionless apphost and lets each platform resolve it. Zero hits for the
pattern in either repository's `tests/` or `tools/`.

### A fourth of the shape, in our own code, found by applying the rule

The peer opened the `$Args` case from source and it turned out to be a *third*
disease rather than either of the two above: the harness verdict was live and
honest about what it ran, but a function-level `[string[]] $Args` collided with
PowerShell's automatic variable, so the caller's arguments never landed and
eleven of twelve scenarios never executed. The label was built independently of
the arguments, so the report named twelve subjects and had run one — a positive
claim of coverage that was false, where ours were absences of signal.

Its sharper form of the rule: ask not only what would make a green check go red,
but **whether the thing it names is the thing it ran.**

Applied here, by falsification rather than by reading:

| | |
|---|---|
| `--port 18999` (dead) | throws instead of quietly passing against 8080 — the argument binds |
| `--tls --port 8080` | fails the handshake against the cleartext listener — `--tls` binds |
| `--tls --port 8443` | 32/32 — and the TLS leg really is TLS |
| `--base http://127.0.0.1:18999` | **5 of 78 still green** |

Those five are the find. All of them assert an *absence* — four `hasnt()` checks
and one `size_download == 0` — and against a server that is not running,
everything is absent. They could not fail for the one reason that should have
failed them hardest.

Harmless in a full run, since a dead server fails everything else in the same
breath. Not harmless as evidence: a `hasnt()` line quoted on its own carries
none. `hasnt()` now refuses to judge an empty exchange, and the HEAD check pairs
the status with the size, because a dead server also downloads zero bytes.
Against a dead port the matrix now scores **0/78** where it scored 5/78; against
the demo it is unchanged at 78/78, gate 9/9.

Four instances now, three distinct mechanisms: unreachable by configuration,
unreachable by filtering, unreachable by argument loss, and vacuously true
against nothing at all.

---

## 2026-10-03 — H-10 closed: the preflight, and the pin that carries it

The one open finding that was holding a gate red, and the only one no driver
here but a real browser could reach. Fixed upstream in three commits
([Hermod#81](https://github.com/Vanaheimr/Hermod/pull/81)), pin advanced,
**browser 27/27** where it read 24/27 since A8 landed.

### Why it could not be a handler

The objection that shaped the design was the right one: in this stack everything
is manual — the resource decides what its own semantics mean. So what business
does a preflight have being automatic?

The answer is that the rule presupposes the request *reaches* the resource, and
a preflight never does. It is an `OPTIONS` for a method the route has no handler
for, so routing answers it — `405` — before any handler is consulted. The
handler is not declining to deal with it; it is never offered the chance.

Which makes the real question not "should Hermod automate this" but **"routing
already automates a rejection; where does the application get to intervene?"**
And the seam for that already existed: `AHTTPPipeline` runs before routing and
short-circuits on a non-null response, which is exactly the shape. So the fix is
a component the application *installs*, like `HTTPAuthPipeline` — not behaviour
baked into the server. A server that adds none behaves as before.

### Three commits, and the first one does not fix it

Separating them mattered, because the first is independently correct and the
temptation is to call it the fix:

1. **Resource-level `OPTIONS`** (RFC 9110 §9.3.7). An unregistered `OPTIONS` was
   answered `405` *while the rejection carried `Methods.Keys`* — routing
   refusing a question it had the answer to. **This alone does not fix a
   preflight**: the browser gets `204` instead of `405` and is refused all the
   same, for want of `Access-Control-Allow-*`.
2. **`HTTPCORSPipeline` + `CORSPolicy`**, the policy stated by the application.
3. **The pipeline asking the router** for the methods the route actually has, so
   `Access-Control-Allow-Methods` cannot promise what no handler answers.

Commit 1 also produced an inconsistency of my own making, caught before it
shipped: appending `OPTIONS` to the `204`'s `Allow` alone left one resource
giving two accounts of itself — `OPTIONS / → 204` beside
`DELETE / → 405, Allow: GET, HEAD`. The `405`'s `Allow` is the field a client
consults *because* it was refused, so it is the one that must not lie.

### Two of my own errors, both caught by measuring

**The browser stayed red after commit 2.** curl got a correct preflight answer;
all three engines still failed. Cause: I had *guessed* the allowed header name
(`X-Demo`) instead of reading the test, which sends `X-Demo-Preflight`. The
refusal worked exactly as designed — I had configured the wrong list. The
lesson is small and keeps recurring: the driver's source is the specification of
what the driver does, and guessing at it produces a failure that looks like the
server's.

**The test for commit 3 was falsified rather than trusted.** A test for a
*narrowing* that passes under both the narrowed and the unnarrowed version
measures nothing — the exact failure mode this repository hit four times in the
preceding days. So the intersection was disabled and the test re-run: it goes
red, because the policy allows `DELETE`, the route does not have it, and only
the router knows the difference. Then restored.

### The pin carries more than the fix

The bump is to master's tip `285dadd4`, not to my merge `a5737489`, and that is
worth naming rather than glossing: between this repository's previous pin and
the new one sit **two SSH commits, one shared-HTTP change by someone else
(`22768a4a`, which is where the +1 test comes from), and HTTP/2 + HTTP/3
WebSocket work (#82)** — none of it mine.

What was measured against the new pin is HTTP/1: **907** under `Tests.HTTP.`,
the gate at 9/9 and 303/303, browser 27/27. #82's HTTP/2 and HTTP/3 code is not
exercised by this repository at all, which is a true statement and not a claim
that it is fine.

Measuring against the *merged* pin rather than against the branch is the whole
point of doing it after the merge: until now everything had been verified
against code that was not yet what this repository tests.

## 2026-10-03 — H-27 closed: a resolver nobody asked for, and the control that stopped paying

A9 had measured it on 2026-09-26 and the number sat in `PLAN.md` for a week: a
fresh `HTTPClient` per request cost 39.4 ms p50, of which **38.3 ms was the
constructor** and 1.06 ms the request it then made. `ATCPClient` built the
default `DNSClient` there, and that default searches the machine's network
configuration for resolvers — two sweeps of every network interface,
`GetIPProperties()` on each.

The work was not merely early. A client dialling a literal IP address resolves
nothing: `Connect` fills `ResolvedIPAddresses` from `RemoteIPAddress` and never
reaches the branch that queries, so the resolver just paid for is never touched.
A long-lived client paid once and nobody noticed; one client per request paid
every time.

The DNS client is now a `Lazy<IDNSClient>` — one handed in wrapped as a value,
one of the client's own making built when the property is first read. The detail
that matters as much as the Lazy is the disposal: `if (ownsDNSClient &&
DNSClient is not null)` would have **built the very client it then throws
away**, moving the whole cost from the way in to the way out. It asks
`dnsClient.IsValueCreated` instead.

### What the number is, and what the control is

Measured on one machine the same day, before and after, 500 iterations:

| p50 | without the fix | with the fix |
|---|---|---|
| constructing the client | **57.654 ms** | **0.009 ms** |
| a fresh client per request, whole | 59.324 ms | 2.347 ms |
| the same with one shared `DNSClient` | 1.645 ms | 2.406 ms |

The third row is the evidence; the first is only the speed-up. `h1bench`'s
`connect` scenario runs that row precisely so a figure cannot be read as "the
connection is expensive" — and handing in a shared `DNSClient`, which had been a
36-fold win, is now worth nothing at all. There is nothing left to share. What
remains, about 2 ms, is the handshake and the request, which no resolver can
account for.

57.7 ms where September had said 38.3 ms, on the same stack: more interfaces are
up on this machine now than then — WSL, Docker — and the sweep scales with them.
The finding got worse while sitting in the plan, which is an argument for the
`h1bench` row existing at all.

### The test suite defended itself against me

`DisposeStopsTimersTests` went red, and that is the best thing that happened all
day:

```
timers running while 20 HTTP clients were alive
```

It counts the timers twenty clients run while alive against those still running
after disposal — and a DNS client that was never made has no cache timer to
leave behind. With the constructor no longer making one, the test's assertion
about *disposal* would have passed over nothing at all. `TimerCount.AssertNoneLeft`
checks the first count before the second for exactly this reason, in a comment
written long before this change: *"Without a timer of their own while alive,
there would be nothing to leave behind, and the second check would pass without
having looked at anything."*

So this is the fifth instance of the theme this log keeps returning to — and the
first from the other direction. The four earlier ones were checks of mine that
could not fail. This was someone else's guard catching **my** change in the act
of hollowing out their test. The two tests now ask for the DNS client, which
both gives them something to count and is independent evidence that the laziness
is real: `Timer.ActiveCount` rather than a clock, twenty clients starting zero
cache timers between them.

### The new tests, falsified before being believed

`HTTPClientLazyDNSClientTests` observes construction through the **logger
factory**, not through a stopwatch: the default DNS client is made with a logger
of its own, and `ATCPClient` asks for an `IDNSClient` logger at exactly one
place. A counting `ILoggerFactory` therefore reports construction exactly, with
no timing bound to be flaky about.

Run against the unfixed library, three of its five tests fail — the constructor,
the disposal, and a whole request to a literal address — and the two that hold
in both worlds stay green. The request test asserts `200` and `"pong"` *before*
asserting that no resolver was made, because a request that never happened
resolves nothing either, and would make the real check true for a reason that
has nothing to do with DNS.

### H-31, found by reading the thing being fixed

`DNSClient`'s two constructors declare **opposite** defaults for the search:
`false` where manual servers are given, `true` where none are — without manual
servers a client that does not search has no servers at all. Both forwarded to
one body reading `?? true`.

I first described this as "the declared `false` is a lie", and that was too
strong; checking it corrected it. C# takes the *callee's* declared default for
an omitted argument, so the overloads that chain without passing the flags got
`false` and behaved correctly, and an existing test depends on it: three IPv6
addresses in, exactly one server out, "so that what is counted is only what this
test put in". What actually broke was an **explicitly passed `null`** — which is
what forwarding an optional setting does, and the only way a `Boolean?` reaches
there from configuration.

Narrow, and worth fixing anyway, because the consequence is not merely cost:
multi-server queries race and the fastest valid response wins, so a resolver
that joins the set unasked can answer before the one the caller named. The body
now reads `?? false` and the constructor without manual servers coalesces its
own `true` before forwarding, so each default is resolved where it was declared
and read.

Its seven tests each first ask what the search finds on the machine they run on
and call `Assert.Ignore` when that is nothing: on a container naming no
resolvers, "searched" and "did not search" look identical, and a green check
there would be one that could not have gone red. On this machine they run for
real — seven passed, none skipped — and against the unfixed library exactly the
`null`-with-manual-servers case fails, the other six passing because the old
body agreed with the declared default wherever the argument was omitted.

### The pin carries more than the fix, again — including a test framework

[Hermod#87](https://github.com/Vanaheimr/Hermod/pull/87) merged as `77c79106`,
and master had already moved three merges past it by the time of the bump. The
pin is master's tip `8c3ac23e`, and what sits between the old pin `285dadd4` and
it is: #86 (WebSocket over HTTP/2 and HTTP/3 reading a frame in one copy), my
#87, #88 (NUnit 5 warning follow-up) and #89 (HTTP/3 requests ending with their
connection). Of library code, only `Hermod/HTTP3/` — nothing under `HTTP1/`,
`HTTP/`, `TCP/` or `DNS/` outside my own two commits.

One of those deserves singling out, because it changed the ground under this
repository's measurements rather than its code: **`f96ede7d` moved HermodTests
from NUnit 4.6.1 to NUnit 5.0.0**, and it is an *ancestor of my own merge
commit* — master had taken it before GitHub merged #87. Everything I measured
locally while writing the fix ran under NUnit 4. My two new test files had never
been compiled, let alone run, under the framework the merged tree actually uses.
That is precisely the shape of gap this log has a convention about: a green run
is evidence about the configuration it ran in and about no other.

So it was measured against the pin, and the test project builds with **0
warnings and 0 errors** under NUnit 5 — the standard #88 had just established
for every other file — with all tests passing.

### Measured against `8c3ac23e`

| | |
|---|---|
| `Tests.HTTP.` | **912** (907 + the five new) |
| the filter CI gates on | **913** |
| the protocol regression selection | **377** (374 + H-10's three) |
| WebSockets | 149, unmoved |
| `Tests.DNS` | **502** (including H-31's seven) |
| `Tests.TCP` / `Timers` / `Warden` / `HTTPS` | 113 |
| WebSocket, Modbus, SMTP, Rendezvous, HTTP/2, HTTP/3 | **1287** (1183 against the old pin — #86 and #89 brought the rest) |
| this repository's gate | 9/9 harnesses, **303/303** |

H-27's five tests went into a new file and so are in `Tests.HTTP.` but not in
the regression selection, while H-10's three went into a file that selection
does name. That is the same eleven-file gap seen from both sides in one week,
and still a one-line change upstream that nobody has made.

Track B is now **16 of 31** — H-31 is the finding this fix produced, numbered
rather than buried in the one above it. Of the fifteen still open, none holds a
gate red.

## 2026-10-03 — H-23 closed, and the sentence it was filed on

H-23 said: `HEAD` is not derived from `GET`, an unregistered `HEAD` is answered
`405`, and the `Allow` field omits `HEAD` as well. It had sat open since A2 with
a citation — RFC 9110 §9.3.2 — and a quotation:

> A server SHOULD support HEAD for any resource it supports GET for

**That sentence is not in RFC 9110.** Not in §9.3.2, not anywhere else. I had
been asked whether HEAD really must be offered wherever GET is, went to check
rather than answer from memory, and found the quotation was mine rather than the
RFC's. The same misquote sat in a comment in `Demo/Program.cs`, where it had
been justifying the hand-registered `HEAD` handlers for two years of commits.

What the specification actually says, extracted from the section text:

| | |
|---|---|
| §9.1 | "All general-purpose servers MUST support the methods GET and HEAD." |
| §9.1 | a method recognized and implemented but not allowed for the target resource → SHOULD 405 |
| §9.3.2 | HEAD is GET except the server MUST NOT send content |
| §9.3.2 | the server SHOULD send the same header fields GET would have, and MAY omit those determined only while generating the content |

So the answer to the question was **no**: there is no per-resource rule, and a
resource may allow `GET` and not `HEAD` — §9.1 names the `405` as how it says
so. The requirement is one level up and it is a **MUST**: a general-purpose
server must support `HEAD`. A server answering `405` to `HEAD` on every route
whose handler had not registered one by hand was per-resource conformant and
server-level in breach, which is a more precise finding than the one that had
been written down, and a weaker one per resource.

The row in `PLAN.md` now carries the correction rather than a quietly swapped
citation. A wrong reference that supports the right conclusion is the kind of
error that survives review, because nobody re-reads a section they agree with.

### §9.3.2 also had an opinion about the implementation

The obvious implementation is to run the `GET` handler and drop the body, and
§9.3.2 names exactly that:

> These minor inconsistencies are considered preferable to generating and
> discarding the content for a HEAD request

That is rationale rather than a requirement, and it is the only place the
specification expresses a preference about cost. It did not change the decision
— automatic correctness is worth more here than automatic frugality — but it
changed what had to be written down: the derivation costs what the `GET` costs,
a 64 MiB download answered as `HEAD` allocates 64 MiB to send nothing, and a
handler that cares can read `Request.HTTPMethod` and return the header fields
alone. That is in `HTTP1/README.md` now, where a handler author will meet it.

### What the fix turned out not to need

Nothing for the body. `AHTTPServer.HasNoResponseBody` has always suppressed it
for a `HEAD` request, and three things follow from that one predicate: no static
content is copied, no chunk worker starts, and no event-stream worker starts. So
the header fields that go out are the ones `GET` would have sent — §9.3.2's
SHOULD, for free — and a chunked `GET` answered as `HEAD` carries
`Transfer-Encoding: chunked`, no body, and a reusable connection. RFC 9112 §6.3
item 1 ends any response to `HEAD` at the blank line "regardless of the header
fields present", so that is unambiguous rather than lucky.

The routing change is one condition at each of the two sites where H-10's
automatic `OPTIONS` answer already sat, and `PathNode.AdvertisedMethods` is now
the single definition of what a resource offers. That last part came out of the
H-10 work rather than this one: appending `OPTIONS` inside `ProcessRequest` was
right for the two answers beside it and reached nothing else, so anything asking
routing what a resource offers — `GetRegisteredMethods`, and through it the CORS
preflight — saw the registered set and never the added ones. One definition,
three readers.

### The demo was hiding the finding from the harness

This is the part worth keeping. `h1semantics` has had three `HEAD` checks since
A2 and the curl matrix two more, and all five were green all along — against
`/` and `/files/resource.txt`, the only two routes where the demo registered
`HEAD` by hand. Seventeen `GET` routes, two of them covered.

So the harness that found H-23 could not see it. The finding lived in a sentence
in `PLAN.md`, and the gate it belonged to said nothing, because the consumer had
worked around the gap before the gate could notice. That is a third variety of
the vacuum this log keeps cataloguing: not a check that cannot fail, but a check
whose subject had been quietly repaired underneath it.

Both registrations are gone. Against the library without the fix `h1semantics`
now reads **67/73**, and the six red checks include the plain `HEAD /` that had
been green since A2.

Two of the three original checks stay green even against a `405`, incidentally:
"HEAD keeps representation metadata → contains Content-Type:" and "HEAD has no
body → does not contain the demo's greeting" are both true of the JSON error
body. Only the status check distinguishes them, which is why it sits first.

### One harness bug of my own

The upstream test for connection reuse after a chunked `HEAD` sends two requests
on one connection. The first version stopped as soon as a second status line had
arrived — and a header section and a body need not arrive in one read, so it
returned a complete header section and no body. Which looks exactly like a
server that answers and then fails to send the content: I was two minutes from
filing a finding against the thing I had just fixed.

"Two status lines have arrived" is not "the second response is complete". It
reads to EOF now, the second request being the one that asks for the close.

### Measured against `416fcd06`

| | |
|---|---|
| `Tests.HTTP.` | **918** (912 + six) |
| the filter CI gates on | **919** |
| the protocol regression selection | 377, unmoved — the new tests are in a new file |
| this repository's gate | 9/9 harnesses, **311/311** (303 + eight probes) |

The pin is my own merge commit this time, with #91 and #92 (HTTP/3) behind it
and nothing of theirs under `HTTP1/`, `HTTP/`, `TCP/` or `DNS/`.

**And the ground moved again.** Between the branch point and the merge,
`NUnit.Analyzers 4.15.0` was added to `HermodTests` — so the merged tree runs
analyzers my files had never been compiled against, exactly as NUnit 5 had been
added under H-27 a few hours earlier. Measured: **no NUnit analyzer warnings at
all**, and none of any kind in the three files these two findings added.

That measurement needed a second attempt. The first build after the checkout
reported "0 warnings" — from an incremental build that had compiled nothing,
because the previous command had already built the same tree. A no-op build
reports a clean one. `-t:Rebuild` is what actually runs the analyzers, and the
honest figure for the solution is 358 warnings, all of them in the submodule's
own projects.

A third attempt, in fact: the first `-t:Rebuild` of the whole solution failed
with four `MSB3021`/`MSB3027` errors, because a background `dotnet test` still
held `testhost` open on the output directory. Four errors that were mine and not
the code's — worth the line, because "the build is broken" was the first thing
I thought.

### Three numbers this repository had stopped checking

The counts above are the ones H-23 moved. Re-measuring them turned up three
that nothing had moved and nobody had re-read:

| Claim | Said | Says now |
|---|---|---|
| `dotnet build HTTP1.slnx` | 0 warnings, 0 errors | 0 errors, **286 warnings** — all in the submodules' own projects, none in this repository's |
| `tests/run-tests.sh --tls` | 279/279, "`h1desync` drives the cleartext listener only" | **311/311, 9/9** — `h1desync` runs in either leg, and its 24 are the same 24 twice |
| the filter CI gates on | 832 | **919** — the row had stood through three pins |

The first is the interesting one, because it is how the claim survived: an
incremental build that compiles nothing reports no warnings, so every casual
check confirmed it. `-t:Rebuild` is the only form of that command which answers
the question the row was asking.

The `--wsl` leg is **485/485** over 12/12, measured rather than derived: 311
plus the Debian curl's 78, the five foreign peers' 58 and the smuggling
differential's 38.

And 1610 passing across HTTP/2, HTTP/3, WebSocket, TCP, Timers, Warden and DNS
against the same pin — which is #91's and #92's work, not this repository's, and
is reported here as "nothing broke" rather than as coverage.

## 2026-10-03 — Three small ones, and two notes that were wrong about themselves

H-28, H-11 and H-24, the XS group, in one branch and three commits
([Hermod#97](https://github.com/Vanaheimr/Hermod/pull/97)). What they have in
common is not their size: **two of the three had a note in `PLAN.md` explaining
why they were not being fixed, and in both cases the note was wrong.** That is
now the third such correction in two days, after H-23's citation, and it is
worth naming as a pattern rather than as three accidents.

### H-28 · the finding that verifies itself

Ten of eleven throw sites in `ChunkedTransferEncodingStream` raise
`HTTPInvalidChunkException`, a `FormatException`, so a caller can catch
"malformed input" without catching defects as well. `ReadCRLF` raised a bare
`System.Exception` for the same condition its asynchronous sibling thirty lines
above handled correctly.

The interesting part is the verification, and the harness had specified it in
advance. `tests/h1fuzz/known-findings.txt` says in its own header: *"Deleting a
line is how a fix gets verified: the finding comes back as NEW and the run goes
red if it was not actually fixed."* So the line came out, and the run that had
been reporting

```
chunked   known: Exception: Expected CRLF  (×165,015)
```

now reports `h1fuzz: no findings`. 165,015 inputs per budget reach that code
path, so this is a fix that was *measured* rather than inspected — and the file
is empty again, for the first time since A10 was built.

Its two tests went into `HTTP11AuditRegressionTests`, which the eleven-file
regression selection does name, so that count moved 377 → 379. H-27's five,
H-23's six and H-11's fourteen all went into new files and did not. Three times
in one week the same one-line gap in that filter, still unmade.

### H-11 · the right parser, in the wrong place, again

RFC 9110 §5.6.7 obliges a recipient to accept all three HTTP-date formats. The
date fields used `DateTimeOffset.TryParse`, which takes neither obsolete one —
and names no culture either, so what a `Date` field accepted depended on the
machine.

And a correct three-format parser already existed: in
`WebSocketClientReconnectPolicy.RetryAfter`, written for §5.6.7, reachable from
exactly one caller. **That is H-3's shape precisely** — RFC 7616 Digest was
unreachable for sitting in `HTTP2/` — and the reason `HTTPDate` went into
`Hermod/HTTP/` rather than `HTTP1/`: HTTP/2 and HTTP/3 carry the same fields
with the same semantics.

Two things a format string cannot do, and both came out of reading the section
rather than the code:

**The two-digit year.** §5.6.7: a timestamp "more than 50 years in the future"
means the most recent past year with the same last two digits — a window that
moves with the clock. `InvariantCulture`'s `TwoDigitYearMax` is 2049, so "55"
is 1955 whatever year it is read in; in 2060 that reads a timestamp five years
past as one a hundred and five years past. The century is chosen in `HTTPDate`
now, and `Now` is a parameter so the rule can be asserted instead of waited
for.

**The day name of the RFC 850 format is dropped rather than matched**, and that
one I found by writing a test that failed. `Saturday, 06-Nov-55` was refused,
and the reason was not the year logic: .NET validates a `dddd` against the
date, and the weekday it checks against belongs to whichever century the pivot
guessed. 6 November 1955 and 6 November 2055 are not the same day of the week,
so a correct timestamp is refused for the wrong century's calendar. The two
formats carrying a four-digit year stay strict, where the check means what it
says. The asymmetry is deliberate and has a test that states it.

A third thing turned up on the way out: `Last-Modified`'s serializer said
`ToISO8601()`, which is not an HTTP-date at all. Before changing it I measured
what the demo actually sends — `Last-Modified: Thu, 01 Jan 2026 00:00:00 GMT` —
and then found why: `AHTTPPDUBuilder.cs:157` serializes *every*
`DateTimeOffset`-valued header field with the `Date` field's serializer,
whichever field it is. So the wrong serializer was dead for the socket and
waiting for the first caller to serialize the field itself. A trap rather than a
bug, and worth the two minutes it took to tell the difference instead of
filing it as one.

### H-24 · a field name is not a reason phrase

Six status lines carried phrases predating RFC 9110. The row had been closed as
*a decision rather than a fix* for this reason:

> Renaming the fields is breaking for every downstream Vanaheimr project

`HTTPStatusCode` keeps the identifier and the phrase in two different places.
Downstream code compiles against `HTTPStatusCode.RequestEntityTooLarge`; the
status line carries `Name`, a string nothing links against. Five corrections
landed without one identifier changing:

| | was | is |
|---|---|---|
| 413 | Request Entity Too Large | **Content Too Large** (§15.5.14) |
| 414 | Request-URI Too Long | **URI Too Long** (§15.5.15) |
| 416 | Requested Range Not Satisfiable | **Range Not Satisfiable** (§15.5.17) |
| 422 | Unprocessable Entity | **Unprocessable Content** (§15.5.21) |
| 306 | Switch Proxy | **(Unused)** (§15.4.7) |

418 keeps `I'm a teapot`. RFC 9110 does not mention 418; the phrase is RFC
2324's, every stack implementing the code implements that phrase, and the
registry's `(Unused)` would discard the only thing anybody uses 418 for. The
line between the two reserved codes is whether the RFC has an opinion: for 306
§15.4.7 does, and it is followed. `HTTPStatusCodeTests` still pins the exact
divergence set, now `{418}`.

Before changing a single phrase I grepped the library, its tests, the harnesses
and the scripts for all six strings. A reason phrase is exactly the kind of
thing something matches on, and the answer — only the definitions and the test
that pins them — is what made this a five-minute change rather than a risk.

### Measured against `0044ecf7`

| | |
|---|---|
| `Tests.HTTP.` | **937** (918 + sixteen of these three, plus two from #94) |
| the filter CI gates on | **938** |
| the protocol regression selection | **379** (377 + H-28's two) |
| HTTP/2, HTTP/3, WebSocket, TCP, Timers, Warden, DNS, SMTP | **1726** |
| this repository's gate | 9/9, **311/311**, and `h1fuzz: no findings` |
| `dotnet build HTTP1.slnx -t:Rebuild` | 0 errors, 286 warnings, none in this repository's own projects, no NUnit analyzer warnings |

The 1726 is the row that had to be run rather than assumed: `HTTPStatusCode` and
`HTTPDate` are shared with HTTP/2 and HTTP/3, and a reason phrase is a string
something may well match on.

The pin also carries foreign HTTP/1 work for the first time in a while: **#94**,
"the upgrade request knows its connection", touched
`HTTP1/Request/HTTPRequest.cs` and `WebSocket/Server/AWebSocketServer.cs` —
which is the path the gate's four `/ws` upgrade checks run through, and they are
green. The rest between the pins is SMTP (#95, #96, #98–#100), which this
repository does not execute, and saying so is a statement about coverage rather
than about that code.

Track B is **20 of 31**, and the eleven still open are what is left of the state
analysis: H-5, H-7, H-9, H-12, H-13, H-14, H-15, H-17, H-18, H-19, H-20. None
holds a gate red; none is XS any more.

## 2026-10-04 — A red nightly that was about a race, and a stub that lied about Python

The scheduled nightly of 2026-10-03 failed its `autobahn-client` leg, and had
been red since. It was the first thing to look at when asked what was left to
do, and it is worth the entry because **nothing was wrong with the client**:

```
09:35:11.312  Asking the fuzzingserver to write its reports...
09:35:11.324  Ran 517 cases. Stalled: 0, threw: 0.
09:35:11.466  No index.json in .../reports-client -- the suite never wrote a report
```

`/updateReports` returned in **11 ms** for a 517-case report; the driver looked
for the file **142 ms** later and declared it missing. All 517 cases had run,
none stalled, none threw. The leg was red about a race, in a step that cannot
tell "the verdict is bad" from "there is no verdict" — the same conflation this
log keeps finding in its own checks, this time in the reporting of one.

The fix is in `tests/autobahn-client.sh`: wait for `index.json`, up to 120 s at
two polls a second, with readiness defined as *it parses* rather than *it
exists* — a half-written report exists too, and would come apart in the parser
below with a message about JSON instead of about timing. A report that never
arrives now exits **3**, not 1, and says that this is not a verdict about the
client.

The server-side driver keeps its single existence check, and that asymmetry is
now written down beside it so nobody levels it: there `docker run` is in the
foreground, so the container has exited before the check; here it stays up and
serving, and the report is written after `/updateReports` returns. Nine other
single-shot `[ -f ... ]` checks across `tests/*.sh` were looked at: seven are
build outputs, where nothing writes concurrently, and the only two about a file
a container writes are these.

### The race would not reproduce, so the branch was tested instead

Locally the suite came back 445/517 with 72 declined and no hard failures — the
documented figures — and the new "the report took *N*s" line **did not print at
all**. The file was there on the first look. The GitHub runner is slower and
more contended; this machine is not.

A guard whose trigger will not reproduce is a guard that has not been
exercised, which is the thing this repository has a convention about. So the
loop was driven directly against the four states it has to separate:

| | |
|---|---|
| a report already there | ready at once |
| none at all | times out, exit 3 |
| a half-written one | times out, exit 3 |
| one that appears after 3 s | **ready after 3.0 s** |

The third row is why readiness is a parse, and the fourth is the case the
nightly needed.

### And the test found what the suite run could not

On the first attempt **all four states failed**, including the one that should
pass immediately. The probe was fine; `python3` was not. On Windows,
`command -v python3` finds the Microsoft Store stub in `WindowsApps/`, which
prints an advertisement and exits 49 rather than running Python — so the
readiness check read it as "not ready yet", would have waited the full two
minutes, and would then have reported that the suite wrote no report.

A wrong answer rather than a missing one, and it only showed because the branch
was tested in the environment that has the stub. The script now asks python3 to
*run* rather than to exist, before anything else happens, which covers all
three of its uses at once: the container's port probe, this wait, and the
report's parse.

Verified end to end afterwards in WSL, where `python3` is real: a three-case
slice goes green through the new prerequisite check, the wait and the parse, and
the container log shows "Updating reports, requested by peer ... / Report
generation complete." for a report that needs no waiting at all.

The next scheduled nightly is at 03:37 UTC, about three hours after this
landed, which is where the fix meets the machine that produced the race.

### The nightly that followed, and the clock that is six hours off

2026-10-04, 10:04 UTC: **9/9 jobs green**, and the leg that had been red reports
445/517 passing, 72 declined, 0 hard failures — `INFORMATIONAL 3, NON-STRICT 12,
OK 430, UNIMPLEMENTED 72`, at the floor exactly.

**The new guard did not fire.** No "the report took *N*s" line in the log, so
the leg is green for the same reason it was green before the fix, not because of
it. One green run shows the fix broke nothing; it does not show that it works.
What shows that is the four-state test of the loop — the evidence has to come
from where the condition can be made to happen.

The timestamps are the interesting part, and they refine the diagnosis:

| | 2026-10-03 (red) | 2026-10-04 (green) |
|---|---|---|
| `/updateReports` → returned | **11 ms** | **596 ms** |
| report present when checked | no | yes |

Fifty-four times longer for the same call. That looks less like "the suite needs
a moment to write 517 cases" and more like the failing run's request having
returned without being processed — the 11 ms being the symptom rather than the
cause. The guard covers either reading, because it waits on the artefact instead
of trusting the call, which is why it was written that way and not as a fixed
sleep.

One failure in seven nights is the base rate, so the condition may not recur for
weeks.

### And while looking at the run times

`nightly.yml` asks for 03:37 UTC. It has never once run then. Measured across
the seven preceding scheduled runs of each of the four repositories:

| | cron | observed, 2026-10-04 |
|---|---|---|
| Hermod | 02:17 | 08:27 |
| HTTP/3 | 02:43 | 08:45 |
| HTTP/2 | 03:11 | 09:37 |
| HTTP/1 | 03:37 | 10:04 |

About **six hours** late, every night, all four. The comment on the `cron` line
had claimed GitHub's scheduler "delays runs by tens of minutes", which is what
being off the hour was supposed to mitigate; the measurement says otherwise and
the comment now says what was measured.

The useful half of that: **the stagger survives.** The four slip together and in
order, still 18–52 minutes apart, so the thing the stagger exists for — four
repositories not contending for runners — still holds, and these times are not
worth changing for that reason. What does change is a reader's expectation: a
"nightly" result is waiting at mid-morning UTC, not before breakfast. Also
worth knowing before anyone shifts one of the four by itself, which would walk
it into a neighbour.

Three documents said 03:37 as if it were when the run happens. They now say what
it asks for and what it gets.

## 2026-10-04 — Both submodules forward, and a TLS handshake that can now time out

Hermod `0044ecf7` → `d2d608d2`, **27 PRs** (#101–#127), and Styx `ba317094` →
`c530de16`, six commits. Almost all of the Hermod range is SMTP, which this
repository does not execute. Four files in it are ours, from three commits of
one idea:

| | |
|---|---|
| `HTTP1/Client/AHTTPClient.cs` | `TLSHandshakeTimeout => ConnectTimeout` |
| `HTTP1/WebSocket/Client/WebSocketClient.cs` | the same for WSS |
| `TCP/TCPClient/ATLSClient.cs` | where the timeout is applied |
| `DNS/Client/DNSTLSClient.cs` | and for DNS-over-TLS |

The reasoning upstream is worth repeating here, because it is the shape of
defect this repository has met twice: *"nothing else ended a handshake that the
server never answered: SendRequest waited for as long as its caller's token
allowed, and the background renewal, which passes none, for good."* An unbounded
wait on a peer that stops talking — the same mechanism as the harness hang of
2026-09-21, from the other end.

So the **TLS leg** was the measurement that mattered, not the cleartext one, and
a handshake timeout that is too tight would show up there as flakiness rather
than as a failure. It did not:

| | |
|---|---|
| `Tests.HTTP.` | **940** |
| the filter CI gates on | **941** |
| the protocol regression selection | 379, unmoved |
| gate, cleartext | 9/9, **311/311** |
| gate, `--tls` | 9/9, **311/311** |
| gate, `--wsl` | 12/12, **485/485** |
| HTTP/2, HTTP/3, WebSocket, TCP, Timers, Warden, DNS, SMTP | **1927** |
| `dotnet build HTTP1.slnx -t:Rebuild` | 0 errors, **273** warnings — 286 at the previous pin, and still none in this repository's own projects |

The three tests the handshake commits brought with them are in `Tests.HTTP.`
(`HTTPSClientHandshakeTimeoutTests`, `WebSocketClientHandshakeTimeoutTests` and
a `SilentTLSServer` helper to go with them), which is where 938 became 941.

Styx carries NUnit 5 and `NUnit.Analyzers` into `StyxTests` — the same move
HermodTests made on 2026-10-03 — and *"Every ParseOptional of a JObject keeps
one contract"*, which is shared Illias code this stack parses JSON with. Nothing
here reads it directly; it is in the 1927 by way of Hermod.

## 2026-10-04 — The XS group, and a fix that arrived from the other direction

H-17, H-9, H-12 and H-20 — the four XS findings left of the state analysis — in
one branch and one commit each ([Hermod#132](https://github.com/Vanaheimr/Hermod/pull/132)),
plus H-32, which this work produced and somebody else fixed while I was writing
it.

**Two of the four were not what their row said**, which is now the fourth and
fifth time in three days:

| | the row said | it was |
|---|---|---|
| H-12 | "No HSTS" | emission has existed for years through `SecurityHeaderOptions`, with a two-year default. The **value** was missing: nothing could read the field and nothing checked what was written into it |
| H-20 | "IPv6 zone identifiers in URIs" | not unsupported — **read wrongly**. `[fe80::a%25en1]` yielded zone `25en1`, a success with the wrong answer rather than a refusal |

H-20's is the worse kind. A refusal is a message; a link-local address dialled
through an interface that does not exist is a connection that fails somewhere
else, later, for a reason nobody can see from here.

### H-9 is now a decision, which is what the row asked for

It said: "deliberately not implemented is a valid answer, but then document
it". So TRACE stays unimplemented, and the answer changed from 405 to **501**:
§9.1 keeps 405 for a method "recognized and implemented, but not allowed for
the target resource", and this refusal is the server's for every resource at
once — a 405 whose `Allow` named GET, HEAD and OPTIONS invited a client to go
looking for a resource that allows TRACE.

The reason not to implement it is §9.3.8's own, and it is the sort of sentence
worth quoting at the code: a TRACE response carries the request's fields back,
so the recipient "SHOULD exclude any request fields that are likely to contain
sensitive data". That is a judgement about `Authorization`, `Cookie` and
whatever an application invented, which a library would make once, for
everybody, and wrong. A registered TRACE handler still decides — the default is
a default and not a prohibition.

### H-32: reported, and fixed by someone else within the hour

While giving the server an ALPN answer, `AllowedTLSProtocols` turned up next to
it: accepted by `HTTPServer`, kept, passed down to `ATCPServer` — and read from
a property of `TCPConnection` that **nothing anywhere assigned**. Null on every
connection ever made, so a server configured for TLS 1.3 alone went on
accepting 1.2. The doc comments admitted it: *"kept in AllowedTLSProtocols, but
not read yet"*, which is the honest version of a setting that does nothing, and
still a setting that does nothing.

It was not one of the four, so it went into #132's description rather than into
#132. That turned out to be the fast path: `7dc1d593` landed with the same
design — down to the default interface member "as `TLSApplicationProtocols`
is", which is #132's own ALPN property — before I had finished testing mine.

So my implementation went in the bin. **Its tests did not**, because that
commit says of itself *"built, not tested here"* and names a downstream OCPI
test as its evidence. A conformance finding closed by a test in another
repository is closed on somebody else's schedule, and nothing in `HermodTests`
touched `AllowedTLSProtocols` before or after. Three tests, in
[Hermod#133](https://github.com/Vanaheimr/Hermod/pull/133).

That is the second time this week that reporting a thing beside the thing was
worth more than fixing it: the first was #82's shared-HTTP change showing up as
a test count I could not explain until I looked.

### Two of my own errors

**A test that was green alone and red in the suite.** Not flakiness: I had
built `Hermod.csproj` and then run the tests with `--no-build`, so the run used
the older copy of the library sitting in `HermodTests/bin`. The same stale-binary
trap as this morning's "0 warnings" from an incremental build, in a different
costume. Build the project you are about to run.

**RFC 6874 §3 is not normative.** I had taken "remove the ZoneID before
including that URI in an HTTP request" for a MUST and was about to write that
into a comment; the section opens by saying it makes no normative statements.
It is "highly desirable", the code says so, and the difference matters because
the next reader would have believed me.

### Measured against `23d0dfd2`

| | |
|---|---|
| `Tests.HTTP.` / the filter CI gates on | **975** / **976** |
| the protocol regression selection | 379, unmoved — all five findings' tests are in new files |
| gate, cleartext | 9/9, **313/313** |
| gate, `--tls` | 9/9, **314/314** |
| gate, `--wsl` | 12/12, **487/487** |
| HTTP/2, HTTP/3, WebSocket, TCP, Timers, Warden, DNS, SMTP | **2000** — 1927 at the previous pin |
| `dotnet build HTTP1.slnx -t:Rebuild` | 0 errors, 278 warnings, none in this repository's projects, no NUnit analyzer warnings |

Two probes landed here as well: `TRACE → 501` in `h1semantics`, with a second
check asserting that the refusal reflects **no** header back out of the
request — a 501 that echoed one would be the §9.3.8 hazard without the
feature; and
the ALPN answer in the curl matrix, on the TLS leg alone. That last one is why
the two legs now differ by one — ALPN exists only inside a TLS handshake, so
there is no cleartext equivalent to run, and a matrix that pretended otherwise
would be the kind of symmetry this repository keeps warning itself about.

Track B is **25 of 32**. The seven open are H-5, H-7, H-13, H-14, H-15, H-18
and H-19 — one L and six S, and none of them XS any more, which this time is
measured rather than asserted.

## 2026-10-04 — H-18: the modernisation had happened to the copy

H-18's row said *"~4 000 lines of probable dead code"*, P3, clarify before the
harnesses depend on either. That is the sixth row in four days to be wrong
about itself, and the first where the error pointed the dangerous way: what it
called dead was partly the opposite.

`HTTP1/Server/URLMapping_old/` held 3 727 lines in seven files:

| | lines | live |
|---|---|---|
| `ContentTypeNode`, `HTTPMethodNode`, `HTTPStandardHandlers`, `HostnameNode`, `URL_Node` | 2 228 | one each — the `namespace` line |
| `HTTPStandardHandlersX.cs` | 1 453 | **848** |
| `URLReplacement.cs` | 46 | **19** |

`62edf0a3` (2026-04-20, *"Deprecated old HTTP implementation in favour of new
one!"*) had created the directory by moving `URLMapping/` into it, every file
already commented out; the two commits since only carried it along in tree-wide
moves. One file came back to life as a copy called `HTTPStandardHandlersX`, and
the modernisation then happened **to the copy** — extension methods on today's
`HTTPAPI`, `HTTPExtAPI` and `HTTPServer` — while the deprecated twin kept the
plain name. That was the suspicion when the two member lists were laid side by
side — there should only ever have been one `HTTPStandardHandlers.cs` — and the
lists bore it out: the copy has every member of the twin but two `IHTTPServer`
overloads it replaced with `HTTPAPI` ones, plus `Logger`, a third redirect
handler and a fourth folder overload.

### A search that could not have found anything

My first check for callers searched for the class names, found none outside
the directory, and I reported "six of seven are unreachable". For five that was
true. For `HTTPStandardHandlersX` the search was **structurally incapable** of
finding a caller: extension methods are called as `httpAPI.MapSomething(…)` and
never by the name of their class. Searching for the member names instead found
eight files in five other repositories — Norn's three among them, committed
yesterday — and four tests in Hermod itself, one of them inside the 975 CI
gates on. The code in `_old` was being executed by the gate.

The anti-vacuity check that made the *other* zeros trustworthy was cheap: the
same globs on `URLReplacement`, a type known to be live, returned seven
downstream files. A filter that sees nothing would have returned none.

### Two PRs, because the first was merged while I was correcting it

[Hermod#138](https://github.com/Vanaheimr/Hermod/pull/138) moved the two live
files into `URLMapping/`, renamed the class back to `HTTPStandardHandlers`, and
deleted the five comment-only files — and with them the seventh RFC 2616
citation that H-8 had left because it sat in commented-out code. The rename is
invisible to every caller: extension methods resolve by namespace and
signature, and the namespace is the same on both sides.

The tests are surface tests, because a move cannot change behaviour but can
lose an overload, and that breaks a caller in another repository at compile
time where this suite never looks. They reach the class **by name** rather
than through `typeof`, so the fixture compiles against the old assembly and
"red before" is a measurement rather than "would not have built": renaming the
class back turned 4/4 red.

It was merged as `6dae1d9d` while I was amending it, because recounting the
coverage gap for this entry had shown my own figure wrong: I had written that
four of the eleven overloads have no caller. My count had included the new
fixture's list of expected names — the test pinning the methods was the only
thing "calling" them. It is four *methods* and **seven** *overloads*.

[Hermod#143](https://github.com/Vanaheimr/Hermod/pull/143) carried that
correction, and Achim's two follow-ups:

- **the last `X`.** `HTTPRequestHandlersX` → `HTTPRequestHandlers`, fourteen
  occurrences in five files and no name anywhere outside Hermod. The one thing
  that looked like a conflict was not: `MethodNode` already has a *property*
  of exactly that name, which C# allows, since one is read in type position and
  the other in expression position.
- **Apache 2.0 throughout.** Three files were GPL v3. A fourth,
  `HTTPEventSourceTests.cs`, was **AGPL** — found only on a second pass,
  because the first searched for the GPL's wording and the Affero header is
  worded differently. Seven had no header at all, all written in Hermod by
  git's own record. Six files of `Hermod/IP/` stay headerless on purpose: added
  in 2011 as *"Some RAW IP stuff..."*, they read like the Windows SDK's
  raw-socket samples, and whether they are GraphDefined's to license is not
  something a script can settle.

### H-33, the gap the fixture names

Seven of `HTTPStandardHandlers`' eleven overloads — the file and
embedded-resource serving, and all three on `HTTPExtAPI` — have no caller in
Hermod's tests, while Norn and HTTPSSETests call them. That would be a P3
coverage note but for two of them mapping URLs onto the file system, where the
classic defect is a security defect. On reading, `MapFileSystemFolder`'s
traversal guard is `GetFullPath(Combine(root, path)).StartsWith(root)`, which
without a trailing separator also lets a sibling directory sharing the prefix
through; `RegisterFileSystemFile` opens whatever path a caller-supplied builder
makes of the raw URL parameters. Both are hypotheses, not results: whether
`..` reaches them at all depends on what the request-target parser has
normalised first, and that is the first thing a test has to establish. Filed
P2.

### My own mess

Every Python patch in this session read files as `utf-8-sig` and wrote them
back the same way, which **adds a byte-order mark** to any file that had none.
Found when the first three bytes of `PLAN.md` stopped matching `HEAD`: here,
`CLAUDE.md`, `PLAN.md` and this log, all stripped again in this commit; in
Hermod, its `HTTP1/README.md` and six `.cs` files, already merged with #138 and
#143. Hermod's `.cs` files are split 643 to 1033 on BOMs, so those six are
harmless; the README is the odd one out of sixteen. They go back in the next
Hermod PR rather than in a pin bump of their own.

They went back in [Hermod#145](https://github.com/Vanaheimr/Hermod/pull/145),
checked against the first three bytes each file had before #138, together with
the Apache header for the six raw-IP files under `Hermod/IP/` that were the last
sources without one. Those six have a BOM of their own, and they keep it.

### Measured against `04dca36d`

The pin is not `a0abb530`, the merge of #143, but two merges further on. #145
was merged while the measurement ran, and another session's
[Hermod#144](https://github.com/Vanaheimr/Hermod/pull/144) (SMTP, DANE)
landed between the two. Nothing was pinned unmeasured, so everything below was
run again against `04dca36d`.

| | |
|---|---|
| `Tests.HTTP.` / the filter CI gates on | **980** / **981** — H-18's five |
| the protocol regression selection | 379, unmoved |
| `Tests.HTTP.WebSockets` | **154** — the README said 149 since `bd34db7c`. Two WebSocket commits of 2026-10-03 added to it, and three pin bumps since then never re-ran that row |
| gate, cleartext | 9/9, **313/313** |
| gate, `--tls` | 9/9, **314/314** |
| gate, `--wsl` | 12/12, **487/487** |
| HTTP/2, HTTP/3, WebSocket, TCP, Timers, Warden, DNS, SMTP | **2083 of 2084** |

The one failure in that last row is `DANE_EE_authenticates_the_next_hop`. It
fails five times out of five on its own, always after 17 s, with `TempFail`,
"All MX hosts unreachable", and the connection aborted by the host. It fails
the same way at `a0abb530`, so neither #144 nor #145 caused it. It did not
exist yet at `23d0dfd2`. It came with `aa5daed3`, merged as
[Hermod#136](https://github.com/Vanaheimr/Hermod/pull/136) in the other
session's work, so this is the first time it has run on this machine, and it
has never passed here. That is SMTP, and outside what this repository measures
for. It is recorded here, and in the row in
`CLAUDE.md`, rather than fixed here.

A first run of the CI filter here read 980 of 981. The one was
`SendTwoTextFrames_Slow_Test`, failing after 114 ms while I was building and
testing in a second worktree beside it. Alone it passed twenty times out of
twenty. Its asserts read server-side event flags right after the client's
`Connect()` returns, which is a race that only load can lose. The run above is
the clean one; nothing else ran beside it.

Two measurement scripts of mine also failed. The first printed only the last
lines of each gate leg and lost the check counts. The second piped through
`tee /dev/stderr` into a file that stdout already wrote to, so the second
handle wrote from offset zero over everything before it. Only the WSL leg
survived. Everything above comes from the third script, which ran each step on
its own.

### H-33, measured instead of read

Both hypotheses in the H-33 row were wrong, and the defect was somewhere
else. `..` never reaches the handler: the request parser answers `400` to
every spelling tried. A colon does reach it, and on Windows
`GET /files/C:secret.txt` served a file from the sibling directory, by way of
`Path.Combine` and the separator-less `StartsWith` together. Any missing file
was a `500` carrying the absolute path on the server. The fix is in review
as [Hermod#152](https://github.com/Vanaheimr/Hermod/pull/152). Its full story
belongs to the pin bump that includes it.

## 2026-10-08 — A red nightly whose driver could not count down

The scheduled nightly of 2026-10-08 failed the `autobahn-client` leg with exit 3,
no report. Nothing had changed: the same commit `c6653e3`, the same runner image
(ubuntu-24.04 20261004.327.1) and the same fuzzingserver image digest
(`519915fb…`) had been green on 10-05, 10-06 and 10-07.

What happened on the suite's side: case 500, 13.7.1, took about 35 s where a
13.7 case takes about one, and after it the fuzzingserver served nothing more.
Its log, unbuffered since `PYTHONUNBUFFERED=1`, ends at `Running test case ID
13.7.1`. What the driver said about it: the remaining seventeen cases took
80 ms, and then `Ran 517 cases. Stalled: 0, threw: 0.` The script then waited
120 s for a report that the server had never been asked to write.

### The line that could not go red

`WebSocketClient.Connect()` does not throw when the connection or the handshake
fails. It returns the failure response, or a synthetic `400 Timeout ... reached`,
and leaves the client disconnected. `RunCase` ignored that return value and read
`!client.Connected` as "the server hung up, the case is done". A case that never
reached the server therefore counted as one that ran, and "Stalled: 0, threw: 0"
was a line no failure of the server could change. That makes it the fourth
check in this repository that was structurally unable to fail. The first three
are listed under *Ask of a green check what would make it red* in `CLAUDE.md`.
`UpdateReports` had the same blind spot, which is how "the suite wrote no
report" came to be printed about a request that never arrived.

Since then a case counts as begun only on a **101**. The first case that does
not get one stops the run, and the driver exits 4 without asking for a report:
a report of a partial run would be read by the floor as a verdict about the
client. The script turns 4 into 3 immediately. `/updateReports` checks its own
handshake. The container's state, meaning status, exit code and `OOMKilled`, is
now printed on every run. The container had been started without `--rm`
expressly so that this state would survive, and nothing had ever read it.

### Tested by causing it

The fuzzingserver ran in WSL on the slice 495..517, and its container was
`docker kill`ed once 13.7.3 had started. Each run used the driver DLL built on
Windows, and `--no-build`, so that WSL wrote nothing into the Windows `obj/`.

| | old driver | new driver |
|---|---|---|
| driver says | `Ran 23 cases. Stalled: 0, threw: 0.` | `case 503: never connected — the handshake answered HTTP 400`; `8 of 23 cases ran, 15 did not` |
| container | not recorded | `status=exited exit=137 oomkilled=false` |
| script | 120 s wait, "the suite wrote no report", exit 3 | "stopped accepting connections", exit 3 |
| duration | 128 s | 8 s |

The old row is the nightly, reproduced on demand. The case the kill lands in
still counts as finished, because from the client's side a server that dies
mid-case looks like one that closes at the end of it. The next case is where the
difference shows.

### Not a one-off: the manual re-run

Run by hand ([37775444364](https://github.com/Vanaheimr/HTTP1ConformanceTests/actions/runs/37775444364),
still with the old driver), the leg failed again, and this time with
evidence. 13.7.1 to 13.7.7 took seven minutes where they take seven seconds,
and two cases stalled. The counters added on 2026-09-23 for exactly this
reported:

| stalled case | received | echoed | queued |
|---|---|---|---|
| 427 | 699 | 699 | 0 |
| 507 (13.7.8) | 935 | 935 | 0 |

Everything received had been echoed. So it was **the fuzzingserver that
stopped talking**, not our send side that jammed, which settles the question
the counters were added to answer. A case that has said "Timeout case after
60 secs" was still open after 120 s, which suggests the server process was not
running its own timers either. After our forced disconnect at 13.7.8 it served
nothing more. That is the pattern of 2026-09-23.

A full local run with the new driver came out unchanged: **445/517**, 72
declined, 0 hard failures, `Ran 517 of 517`. The new container line read
`status=running … oomkilled=false`, which is the baseline for the next failure.

### Still open

Why the fuzzingserver stopped is still unknown. There is no traceback, and the
cases afterwards failed within milliseconds, which points to a process killed
from outside, the OOM killer for instance, rather than one that crashed in
Python. That is an inference. The container line will settle it the next time.
13.7.1 is also where the run of 2026-09-23 broke, though that time it was our
own forced disconnect.

It settled it on 2026-10-21, and the other way: see the pin bump of
2026-10-28.

## 2026-10-28 — Both submodules forward: H-33 pinned, and a server that was not killed

Hermod `04dca36d` → `b38805ec`, 63 merges (81 commits); Styx `c530de16` →
`1262aa28`, 32 commits. Both move together because Hermod's own CI builds
against Styx master, and so does this repository's `against-hermod-master`
leg. Pinning Hermod alone would have measured a combination nobody else
builds.

By the files each merge touched, the range is mostly not HTTP/1.x: 21 merges
touch `Hermod/HTTP`, nearly all of them `HTTPExtAPI` (SSH keys, API keys bound
to addresses, a hash chain per database file, rationed password guesses,
`ConfirmPassword`, passkeys behind the password), 15 touch SMTP, 7 DNS, and
8 `Hermod/HTTP1`. Those eight are the ones this repository is for:

- **#152**, H-33's fix, merged 2026-10-04 and pinned only now;
- **`AWebSocketEndpoint`**: the WebSocket protocol taken out of
  `AWebSocketServer` into an endpoint without a TCP server of its own,
  +3388/−3485 lines between the two files, plus a connection that equals only
  itself and a removal that removes only that connection;
- **`QueryString`**: a value kept whole, commas and all, split at `&` and at the
  first `=` before decoding; reals and timestamps read and written as on the
  wire whatever the server's culture, and a timestamp whose `+` arrived
  unencoded keeping its offset;
- the method **`COMMIT`**, not safe but idempotent; `application/cbor`;
  `HTTPEventSource.LastEventId`; `Secure` cookies and HSTS decided per request
  behind a proxy; and a `SameOrigin` pipeline that judges by `Origin`.

### Measured against `b38805ec` and `1262aa28`

Each row on its own, one after the other, nothing else running beside them.
That last part is the lesson of `SendTwoTextFrames_Slow_Test` on 2026-10-04.

| | before | now |
|---|---:|---:|
| the filter CI gates on | 981 | **1063** |
| `Tests.HTTP.` | 980 | **1062** |
| the protocol regression selection | 379 | **381** |
| `Tests.HTTP.WebSockets` | 154 | **161** |
| HTTP/2, HTTP/3, WebSocket, TCP, Timers, Warden, DNS, SMTP | 2083 of 2084 | **2321 of 2321** |
| gate, cleartext | 9/9, 313/313 | 9/9, **313/313** |
| gate, `--tls` | 9/9, 314/314 | 9/9, **314/314** |
| gate, `--wsl` | 12/12, 487/487 | 12/12, **487/487** |
| Autobahn, server | 481/517 + 36 declined | **481/517** + 36 declined, 0 hard |
| Autobahn, client | 445/517 + 72 declined | **445/517** + 72 declined, 0 hard |

67 of the 82 new `Tests.HTTP.` tests are six new fixtures:
`QueryStringValueTests` 24, `MapFileSystemFolderTests` 13,
`HTTPExtAPISSHKeyTests` 12, `HTTPExtAPIDatabaseHashChainTests` 10,
`LicenseJSONTests` 6, `HTTPExtAPIUserUpdateTests` 2. The other 15 went into
existing ones. The regression selection's two are one in `HTTPClientTests`
and one in `HTTP11AuditRegressionTests`, both files its filter names. The
seven WebSocket tests are three new fixtures under `HermodTests/WebSocket/`,
whose namespace is `Tests.HTTP.WebSockets` although their directory is not.

Every wire-level count is identical, and so are both Autobahn directions. For
the server that is the result that mattered. Half of `AWebSocketServer` moved
into a new class, and the demo's `:8081` echo server is an `AWebSocketServer`.
The suite that drives it case by case found nothing different.

### DANE_EE passes, and why

`DANE_EE_authenticates_the_next_hop` failed five times out of five here at the
last pin, always after 17 s. It passes now, in 2.4 s. The range contains
`09da8f3f`, *"Under DANE the server's chain is built offline"*: Windows built
the server's chain with the default policy, went looking for missing issuers
by their AIA URLs, waited about fifteen seconds, and came back without the
certificates the server had sent. Seventeen seconds is that wait plus the
test. The commit message is about DANE-TA. The EE test went through the same
chain building, and its time is the evidence that it was the same cause.

### H-33 closed, H-34 and H-35 opened

With #152 in the pin, H-33 is ✅ for what made it P2: `GET /files/C:secret.txt`
no longer leaves the root, and a miss is a `404` that names no path. It is not
✅ for what its title said. Six of the eleven overloads still have no caller in
Hermod's tests, and that is **H-34** now, P3.

**H-35** is what the fixture found beside the hole. `/files` and `/files/`
answer `405`, so `MapFileSystemFolder` never serves the `DefaultFilename` it
takes as a parameter. That was measured on 2026-10-04, and reading the code at
`b38805ec` gives the reason: the `HTTPAPI` overload registers only
`URLTemplate/{ResourceName..}`, where `MapResourceAssemblyFolder` registers the
template itself as well.

### The autobahn-client failure of 2026-10-21: running, not killed

Nineteen scheduled nights have run the driver of 2026-10-08, and one was red:
[39572449206](https://github.com/Vanaheimr/HTTP1ConformanceTests/actions/runs/39572449206).
It is the first failure the new driver reported, and it reported the opposite
of what the entry of 2026-10-08 had inferred:

```
case 427: received 954, echoed 954, queued 0
case 427: still connected after 120s — disconnected by us
case 503: received 179, echoed 179, queued 0
case 503: still connected after 120s — disconnected by us
case 504: never connected — the handshake answered HTTP 408 - Request Timeout
fuzzingserver container: status=running running=true exit=0 oomkilled=false restarts=0 …
```

The container was running. Its own log ends at `Running test case ID 13.7.5`,
case 504: it had accepted the connection and begun the case, and then never
answered the opening handshake in the 89 s the client waits. Before that,
13.2.18 (case 427) and 13.7.4 (case 503) had stalled with every message
received also echoed, and 13.7.1 to 13.7.3 had taken about a minute and a
half. A server that is alive, slow, and finally silent is not one the OOM
killer took. The manual re-run of 2026-10-08 stalled at the same 13.2.18 and
then in 13.7, and the scheduled run that day stopped at 13.7.1. These are the
sections that compress the largest messages, in Python, on a two-core runner.
That the fuzzingserver falls behind there and does not recover is the
remaining inference. That nothing kills it is now a measurement. The case
numbers were mapped to their ids against the local report of this pin, where
the same run went through `Ran 517 of 517` with nothing stalled.

The leg stays as it is. One red night in nineteen is red for a reason the
driver now names. Hiding 13.7 to buy the green would cost the cases where the
client's inflate path does the most work.

### Housekeeping

The two scratchpad worktrees from #152 are gone, along with the merged local
branch `http1/h33-file-system-traversal`.

## 2026-10-28 — The specification matrix catches up with the findings

`README.md`'s matrix is the reader-facing statement of what Hermod does per
RFC, and 27 of its rows still described the state analysis of September. The
fixes had been recorded where they were made, in `PLAN.md`'s row for each
finding, and the matrix row beside the RFC was never revisited. A reader who
looked up RFC 7616 was told that `HTTPDigestAuthentication` was not RFC 7616,
five weeks after H-3 had made it so; a reader who looked up ALPN was pointed
at a "plan item" that H-17 had closed.

Each row was checked against its finding and against the source at this pin
rather than copied from `PLAN.md`:

| findings | rows |
|---|---|
| H-1 | `103`, `308`, `421`, `425`, `451`, the `511` of RFC 6585, the `208`/`508` of RFC 5842, and a note on `226` |
| H-2 | content codings, ZLIB/DEFLATE/GZIP, Brotli; Zstandard stays ❌, the BCL having no codec |
| H-3 | Digest |
| H-4, H-6, H-11, H-20 | `Forwarded`, Structured Fields, HTTP-date, IPv6 zone identifiers |
| H-8 | RFC 2616: six citations remain on purpose, RFC 4918 quoting it |
| H-9, H-23 | the methods row: `TRACE` is `501` by decision, `HEAD` derived from `GET` |
| H-10 | CORS, and the browser side of SSE and WebSocket, which A8 runs nightly |
| H-12, H-16, H-17 | HSTS, `Upgrade`, ALPN |
| H-29, H-30 | the smuggling row named one finding; there were two |
| — | `h2c`: h2csmuggler is a pinned regression, not a plan item. RFC 6455: this repository's Autobahn figures beside Hermod's own |

The markers were set by the legend, not by "fixed". HSTS is 🟡, not ✅:
`StrictTransportSecurity` parses and has a typed field, and whether to send
one stays the application's, with nothing as the default. 103 is 🟡 too: the
code is defined, and sending it ahead of a final response is not something
anything here has measured.

**One row was wrong the other way.** CSP read ❌, and `SinglePageAppHandler`
sends a `Content-Security-Policy` on every HTML document it serves — from
`SecurityHeaderOptions`, same-origin throughout with `frame-ancestors 'none'`,
and asserted in `SinglePageAppTests`. It is 🟢 now: a string a handler sends,
with no policy model and no parser. That is H-12's shape, a field the code
carried while the matrix said it was absent, and it is the reason this pass
read the source rather than the findings alone.

The rows still marked ❌ were read too. Each is either an open finding (H-5, H-13,
H-14, H-15, H-19) or a specification no finding has been filed for.

## 2026-10-28 — Hermod to `e128267d`: H-35 and H-7 pinned

Three merges past `b38805ec`: [Hermod#160](https://github.com/Vanaheimr/Hermod/pull/160)
(H-35), [Hermod#161](https://github.com/Vanaheimr/Hermod/pull/161) (H-7), and
#159, a QUIC stream-reassembly fix whose two files are under `QUIC/` and whose
test is in `Tests.QUIC`, which none of the filters below selects. Styx stays at
`1262aa28`; nothing was merged there.

### Measured against `e128267d` and `1262aa28`

Each row on its own, one after the other.

| | before | now |
|---|---:|---:|
| the filter CI gates on | 1063 | **1085** |
| `Tests.HTTP.` | 1062 | **1084** |
| the protocol regression selection | 381 | **381** |
| `Tests.HTTP.WebSockets` | 161 | **161** |
| HTTP/2, HTTP/3, WebSocket, TCP, Timers, Warden, DNS, SMTP | 2321 | **2321** |
| gate, cleartext | 9/9, 313/313 | 9/9, **313/313** |
| gate, `--tls` | 9/9, 314/314 | 9/9, **314/314** |
| gate, `--wsl` | 12/12, 487/487 | 12/12, **487/487** |
| Autobahn, server | 481/517 + 36 declined | **481/517** + 36 declined, 0 hard |
| Autobahn, client | 445/517 + 72 declined | **445/517** + 72 declined, 0 hard |

The 22 are H-35's five in `MapFileSystemFolderTests` and H-7's seventeen in
the new `AlternativeServicesTests`, all under `Tests.HTTP.` and none in a file
the regression filter names. The HTTP/2 suite is unchanged at the count it had,
with `HTTPAlternativeService` moved out of `HTTP2/Core` beneath it: its six
`AlternativeServiceTests` needed one `using` and nothing else.

### H-35 and H-7 closed, H-34 down to five

H-35 is ✅: `/files` and `/files/` serve the folder's `DefaultFilename`, a
folder without one answers `404` rather than `405`, and on `HTTPExtAPI` both
routes share one delegate, so the index is behind the same authentication as
every file. That test also calls the `HTTPExtAPI` overload of
`MapFileSystemFolder`, which takes it out of H-34: five uncalled overloads now,
not six.

H-7 is ✅ and is the third finding of its shape — a correct grammar stranded in
`HTTP2/`, after H-3's authentication framework and H-11's date parser. Moving
it is what found three departures from RFC 7838 §3 in it, fixed for HTTP/2 as
well: `clear` beside alternatives was skipped rather than clearing them,
`Clear` was not `clear`, and `http/1.1` went out unencoded. Whether the demo
should announce an alternative, and what curl's `--alt-svc` then records, is
the open question after it. Nothing here sends `Alt-Svc` yet, so nothing here
has measured it on the wire against a client that is not Hermod's.

## 2026-10-28 — `Alt-Svc` on the wire: curl ignores the spelling the RFC requires

H-7 closed with nothing here sending the field, so nothing had seen it from a
client that is not Hermod's. The demo now has `/alt-svc`, announcing the one
alternative it can truthfully name — the same routes, over HTTP/1.1, on the
TLS listener: `Alt-Svc: http%2F1.1=":8443"; ma=60`. On that route only, so
that a client with an alt-svc cache does not carry it into another check.

### What curl records

Before writing a check, a temporary route served six fixed values, and both
curl builds were asked what they put into their `--alt-svc` cache:

| sent | 8.21 Schannel | 8.14 OpenSSL |
|---|---|---|
| `h2=":8443"`, `h3=":8443"` | `h2`, `h3` | `h2`, `h3` |
| `h1=":8443"` | `h1` | `h1` |
| `http/1.1=":8443"` | `h1` | `h1` |
| `http%2F1.1=":8443"` | nothing | nothing |
| any, over cleartext | nothing | nothing |

`http/1.1` is not a token, `/` not being a `tchar`, and RFC 7838 §3 has the
sender percent-encode it. curl accepts the forbidden spelling and ignores the
required one. Its source says why: `Curl_altsvc_parse` (`lib/altsvc.c`) passes
the text before `=` unchanged to `Curl_alpn2alpnid` (`lib/connect.c`), which
compares it with the literals `h1`, `h2`, `h3` and `http/1.1`. Read on master
today, so it is not fixed upstream either. It is curl's to fix, not ours, and
was reported the same day as [curl/curl#23654](https://github.com/curl/curl/issues/23654).

### The checks

Two, in `tests/curl-matrix.sh`:

- **always**: the field arrives as `http%2F1.1=":8443"; ma=60` — the bytes
  H-7's encoding fix put there;
- **TLS, local target only**: curl's cache exists with curl's own header in
  it, and holds no entry. Pinned as a known curl deviation, not counted as
  a pass of ours.

Falsified with the demo sending `http/1.1` unencoded: **79/81**, exactly these
two red, and the second names what curl wrote —
`h1 127.0.0.1 8443 h1 127.0.0.1 8443 …`. It goes red the same way if curl
learns to decode, and should then be turned into a pass.

**The falsification cost a false red first.** Restoring `Program.cs` with
`Copy-Item` kept the copy's older timestamp, MSBuild found the falsified
assembly newer than its source, and the next `--wsl` run drove the falsified
demo: 78/79 on both curls, for a reason that was mine. A restored source file
needs touching before the build that is meant to see it.

### Through the proxies

`tests/proxy.sh` ran the new check through all five chains. nginx, HAProxy,
httpd and Envoy pass the field through unchanged; **Caddy removes it** — it
lists `Alt-Svc` in `hopHeaders` (`modules/caddyhttp/reverseproxy/reverseproxy.go`)
and strips the list in both directions. RFC 9110 §7.6.1 does not make the field
hop-by-hop. But an alternative with no host names the host the *client* sees,
which through a proxy is the proxy's, and nothing listens on its `:8443`: the
four that pass it through relay a claim that stopped being true at the hop.
Recorded in `tests/proxy-known.txt` as Caddy's, and written up in
`docs/TestingAgainst_Proxies.md`.

The count of recorded differences is 61: 23 curl, 37 framing, 1 via. README
and PLAN said 63, the figure of 2026-09-27, three framing rows having been
pruned on 2026-10-02 without the count following.

### Measured

| | before | now |
|---|---:|---:|
| curl matrix, cleartext / TLS | 78 / 79 | **79 / 81** |
| gate, cleartext | 313/313 | **314/314** |
| gate, `--tls` | 314/314 | **316/316** |
| gate, `--wsl` | 487/487 | **489/489** |
| proxies | 32/32 | **32/32**, Caddy's one new difference recorded |

Demo routes: 20.

## 2026-10-29 — Hermod to `32e34504`: H-13 pinned

Five commits past `e128267d`: [Hermod#164](https://github.com/Vanaheimr/Hermod/pull/164)
(H-13) and four of Hermod's own. Two of those reach the filters below:
`0fff6c9c` keeps API keys and session tokens as their SHA-256 alone, with three
new tests under `Tests.HTTP.`, and `ca91a551` gives `ATCPClient` a
`RemoteNetworkAcl`, null by default and so not consulted by anything here. The
other two are DNS and SSH. [Hermod#163](https://github.com/Vanaheimr/Hermod/pull/163)
(H-34) is still open and not in the pin. Styx stays at `1262aa28`: two
commits arrived there, both about the command line's history, and nothing
here needs them.

### Measured against `32e34504` and `1262aa28`

Each row on its own, one after the other.

| | before | now |
|---|---:|---:|
| the filter CI gates on | 1085 | **1114** |
| `Tests.HTTP.` | 1084 | **1113** |
| the protocol regression selection | 381 | **381** |
| `Tests.HTTP.WebSockets` | 161 | **161** |
| HTTP/2, HTTP/3, WebSocket, TCP, Timers, Warden, DNS, SMTP | 2321 | **2324** |
| gate, cleartext | 9/9, 314/314 | 9/9, **314/314** |
| gate, `--tls` | 9/9, 316/316 | 9/9, **316/316** |
| gate, `--wsl` | 12/12, 489/489 | 12/12, **489/489** |
| Autobahn, server | 481/517 + 36 declined | **481/517** + 36 declined, 0 hard |
| Autobahn, client | 445/517 + 72 declined | **445/517** + 72 declined, 0 hard |

The 29 are H-13's 26 and `0fff6c9c`'s three, one in `HTTPExtAPIAPIKeyTests`
and two in `SessionStoreTests`. Of H-13's, 25 are the new `DigestFieldsTests`
and one is in `StructuredFieldsTests`, and none is in a file the regression
filter names. The neighbours' three are `925c80d5`'s `RootZoneNSEC3_Tests`. I
expected four there, and the fourth was the `[TestFixture]` line my count of
attributes had matched. The two `HTTP2/DigestFieldTests` H-13 changed assert
the strict reading now, and the HTTP/2 suite passes with them at the same
count.

### H-13 closed

H-13 is ✅. It is the fourth finding of H-7's shape: `HTTPDigest` had been
written for HTTP/2, in `HTTP2/Core`, where HTTP/1.x could not reach it, and
it moved to `Hermod/HTTP/`. `Content-Digest`, `Repr-Digest` and the two `Want-`
fields are now typed on both requests and responses. Producing and checking
them is opt-in on each end, `AutomaticContentDigests` on the server and
`VerifyDigests` on the client.

The move found three defects:

- **The compression filter, from H-2.** It copied a handler's `Content-Digest`
  and `Repr-Digest` verbatim onto the gzipped response, so they described
  octets it no longer carried. Both are now computed again over the octets it
  sends. A digest that cannot be computed again, an `md5` one or a field that
  does not parse, keeps the response uncompressed.
- **The grammar.** It kept whatever it could read, so
  `md5=:junk!:, sha-256=:…:` was verified against its second half. RFC 9651
  §4.2 has a field that fails to parse ignored whole, and it does not let a
  specification loosen that. The fields are read with H-6's parser now, its
  first user, and HTTP/2 gets the strict reading too.
- **H-6's parser itself.** It failed a Byte Sequence without its `=` padding,
  where §4.2.7 says it SHOULD NOT.

Reverting each fix on its own turns five of the six red. The sixth computes
the server's digest before its compression instead of after, and stays green.
The compression computes a digest it finds again, so either order puts a true
digest on the wire. The comments now say the order does not matter.

Nothing here has looked at a digest on the wire yet. The demo sends none, and
none of the checks would notice a false one. That is the next commit.

## 2026-10-29 — Digests on the wire: `/digest`, checked by coreutils

The pin entry above ended with nothing here having looked at a digest on the
wire. `/digest` is the demo's twenty-first route. Its handler digests the
representation it built, in the algorithm the `Want-` fields prefer, and puts
`Content-Digest` and `Repr-Digest` on the response. Then the compression
filter takes over. The route is the handler's half, because
`AutomaticContentDigests` would digest every response this host sends, and
the benchmarks measure this host.

### The checks

Six, in `tests/curl-matrix.sh`. Five compare a digest field with `sha256sum`
or `sha512sum` of the octets curl received in the same response, and assert
that response's `Content-Encoding` too. A digest that matches an identity body
says nothing about compressing, so the coding is part of the check:

- identity: `Content-Digest` is the digest of what arrived;
- gzip: so is `Content-Digest`, now over the gzip octets;
- gzip: and so is `Repr-Digest`, because the coding is part of the
  representation;
- `Want-Content-Digest: sha-512=10, sha-256=3` gets sha-512, under gzip;
- a bare `Want-Content-Digest: sha-512` is a Boolean, which makes the field
  invalid. It is ignored whole, and the answer is sha-256.

The sixth asks for `sha-256=0, sha-512=0` and gets no `Content-Digest`.

Falsified with both H-13 fixes reverted together: **81/85**. The three
under gzip each got the identity digest, `lbyVuSuh…` where the gzip body's is
`fsHkW+Qj…`, which is the defect as it was. The bare key got sha-512 back.
Against a dead port all six are red, the `hasnt` among them, which refuses an
empty response as evidence.

### Two things that cost a run

The script computes digests with coreutils and nothing else, because neither
`openssl` nor `xxd` is on every machine this runs on. Turning hex into base64
with `sed 's/../\x&/g'` came out differently in Git Bash and in GNU sed.
Git Bash's dropped the backslash and printed `x00x25`. A bash loop does the
same job in both.

The `--wsl` leg then failed 80/85: all five digest checks, with the digests
correct. The two fields had been separated by `\n` in `--write-out`, and the
backslash did not survive the way into WSL, so the Debian curl wrote
`gzipnsha-256=:…:`. They are separated by `/` now, which is not a `tchar`
and so cannot occur in a content coding. The body crosses `wsl.exe` on
stdout, and the gzip digest matching on that leg shows that its octets
arrive unchanged.

### Through the proxies

`tests/proxy.sh` ran the six checks through all five chains. nginx, HAProxy,
httpd and Envoy pass both fields through, with bodies that match them. **Caddy
fails the two that request identity.** Caddy 2.11.4 sends the demo an
`Accept-Encoding: gzip` the client never sent, decodes the answer and sends
the 10 290 identity octets on, chunked. It removes `Content-Encoding` and
`Content-Length` and keeps everything else the gzip variant came with: a
`Content-Digest` and a `Repr-Digest` over 579 gzip octets, and on `/prose`
`ETag: "prose-1-gzip"`. That `ETag` is the reason for a row
`tests/proxy-known.txt` has carried since 2026-09-27, `the identity one keeps
the plain ETag`, which nobody had explained.

RFC 9110 §7.7 lets a proxy transform content, and RFC 9530 says nothing about
what an intermediary owes the digest fields when it does. It lists
"transforming proxies" among what they exist to detect, and this one is
detected. Recorded as Caddy's, two rows, and written up in
`docs/TestingAgainst_Proxies.md`. Recorded differences: 63, 25 of them curl.

### `Vary` on an identity response: not a finding

`/digest` and `/prose` answer a request without `Accept-Encoding` with no
`Vary` at all. The filter adds `Accept-Encoding` only to what it compresses. I
had this down as a SHOULD violation, quoting §12.5.5 from memory, but the text
I remembered was RFC 7231's: a server SHOULD send `Vary` whenever its
selection depends on the request. RFC 9110 rewrote it. The SHOULD now covers
a response the server wants "selectively reused", and an identity body suits
every client. A cache that stores it without `Vary` loses the compression for
as long as the copy is fresh, and serves nobody anything wrong. So this is not
H-36. Read the RFC before filing.

### Measured

| | before | now |
|---|---:|---:|
| curl matrix, cleartext / TLS | 79 / 81 | **85 / 87** |
| gate, cleartext | 314/314 | **320/320** |
| gate, `--tls` | 316/316 | **322/322** |
| gate, `--wsl` | 489/489 | **501/501** |
| proxies | 32/32 | **32/32**, Caddy's two new differences recorded |

The CI Debian container should read 86 and 321. That is a prediction until
the push runs.

`tests/README.md` had `h1semantics` at 65 checks in its table. The harness
reports 75, and 32 + 51 + 20 + 75 + 16 + 17 = 211, the raw-wire figure every
other table here uses. It is 75 now.

## 2026-10-29 — Hermod to `35b6b88e`: H-34 pinned

One merge past `32e34504`: [Hermod#163](https://github.com/Vanaheimr/Hermod/pull/163)
(H-34), and nothing else. Styx stays at `1262aa28`.

### Measured against `35b6b88e` and `1262aa28`

Each row on its own, one after the other.

| | before | now |
|---|---:|---:|
| the filter CI gates on | 1114 | **1133** |
| `Tests.HTTP.` | 1113 | **1132** |
| the protocol regression selection | 381 | **381** |
| `Tests.HTTP.WebSockets` | 161 | **161** |
| HTTP/2, HTTP/3, WebSocket, TCP, Timers, Warden, DNS, SMTP | 2324 | **2324** |
| gate, cleartext | 9/9, 320/320 | 9/9, **320/320** |
| gate, `--tls` | 9/9, 322/322 | 9/9, **322/322** |
| gate, `--wsl` | 12/12, 501/501 | 12/12, **501/501** |
| Autobahn, server | 481/517 + 36 declined | **481/517** + 36 declined, 0 hard |
| Autobahn, client | 445/517 + 72 declined | **445/517** + 72 declined, 0 hard |

The 19 are `RegisterFileSystemFileTests`' 12 and `ResourceAssemblyHandlersTests`'
7. One of them, the file another process holds open, is `[Platform("Win")]`,
because `FileShare.None` keeps a reader out only there. The Debian leg of CI
already skipped two tests for the same reason, both H-33's, and this makes
three. PLAN's CI row says so now instead of "both legs" alone.

### H-34 closed

All eleven `HTTPStandardHandlers` entry points have a caller now. Before any
test was written, each of the five that had none was sent raw requests.
`RegisterFileSystemFile` had four defects:

- a directory was a `500` whose body was the access-denied message, path
  included. That is the leak H-33 closed in `MapFileSystemFolder`, still open
  in this method;
- `nul` on Windows was a `200` with an empty body;
- every file went out as `application/octet-stream`;
- a file another process held was a `500` carrying the exception's message.

The four embedded-resource overloads had nothing wrong. Two things about them
are written down now, because a caller would not guess either:

- a manifest name is flat, so `assets/app.js` and `assets.app.js` are one
  resource;
- six overloads take a `Hostname` they never use.

## 2026-10-29 — What is left in `HTTP2/Core`: H-36, H-37, H-38

Four findings have had the same shape so far: H-3's authentication framework,
H-11's date parser, H-7's `Alt-Svc` and H-13's digests. Each was correct code
written for HTTP/2 and left in `HTTP2/Core`, where HTTP/1.x could not reach
it. So I read the rest of `HTTP2/Core` for more of the same. Fifteen types
there are about HTTP semantics, not frames. Two of them HTTP/1.x already
uses: `HTTPAuthentication`, and an `HTTPSemantics` of its own name. The rest
are used by nothing outside HTTP/2:

| type | what it is | HTTP/1.x |
|---|---|---|
| `HTTPAuthority` | is this server authoritative for the origin a request names, `421` if not | **nothing** → H-36 |
| `HTTPSemantics`, `HTTPResource`, `HTTPValidators`, `HTTPContentRange` | RFC 9110 §12–14 and QUERY as a layer in front of a resource handler | the handler's job, 🔵 → H-37 |
| `HTTPRedirect`, `HTTPClientAuthenticator`, `HTTPClientCredentials` | the client following redirects and answering challenges | **nothing** → H-38 |
| `HTTPCache` and five more | RFC 9111 | H-5, already filed |

### H-36 is a MUST, and measured

The demo's `:8443` presents a certificate for `localhost`, `127.0.0.1` and
`::1`. A request for `https://evil.example/` gets a `200` there, with
`Host: evil.example` alone and with SNI `evil.example` as well. RFC 9110 §7.4
says that, unless the connection is from a trusted gateway, a request for an
`https` resource MUST be rejected "unless it has been received over a
connection that has been secured via a certificate valid for that target
URI's origin". The rejection is `421`. `HTTP2Server` makes it, and by
default: its predicate comes from the Origin Set, or failing that from the
certificate.

The matrix had this row as 🟢, "SNI/`Host` cross-check not enforced". That
wording describes a MUST that is not met as a nicety that is missing, and 🟢
claims it is implemented. It is ❌ now. I read the RFC text for this one
first, after the `Vary` entry above, and quote it here.

### H-37 is a question, not a defect

`HTTPSemantics.Wrap` is a 1 285-line layer for HTTP/2. In front of a handler
that only says what a resource currently is, it does:

- `GET`, `HEAD` and `OPTIONS`;
- negotiation, with `Vary`;
- all five preconditions, answered with `304` or `412`;
- ranges, as `206`, `multipart/byteranges` and `416`;
- QUERY.

On HTTP/1.x every handler that wants any of this writes it itself. The demo's
`ServeResource` does. `HTTPStandardHandlers` serves files with no `ETag` and no
`Last-Modified` at all. `SinglePageAppHandler` has its own `If-None-Match`,
which is a third implementation of part of the same rules.

The matrix calls §13 and §14 🔵, the handler's job, and that is a design
decision. But the stack made it twice, in opposite directions. H-37 asks
which way HTTP/1.x should go. It does not claim the current one is wrong.

### H-38 is not a conformance defect

The HTTP/2 client follows redirects by §15.4's rewriting rules, answers
challenges and resumes downloads. The HTTP/1.x client does none of these.
§15.4 permits a client to follow a redirect automatically but does not
require it, so this one conforms. It is filed for completeness, so that H-5
is not the only listed piece of what the HTTP/2 client has and this one does
not.

## 2026-10-29 — H-36 upstream as Hermod#167, and H-39 on the way

H-36 is [Hermod#167](https://github.com/Vanaheimr/Hermod/pull/167).
`HTTPAuthority` moves to `Hermod/HTTP/`. `AHTTPServer` asks it about the
certificate each TLS connection presented, and refuses a `Host` that
certificate does not cover with `421`, closing the connection. It is on by
default, which the user decided. `IsAuthorityServed` is the way out for a
server behind a trusted gateway.

Before any new test was written, the existing suites were run with the check
on. One test went red. `HTTPSClientTests`' server certificate had no
subjectAltName and was reached at `127.0.0.1`. It now carries the names its
client uses. Of the 17 new tests, 9 go red with the check disabled.

Measured against the branch:

| | |
|---|---|
| the CI filter | 1150/1150 |
| the neighbours | 2324/2324 |
| the gate, cleartext / TLS | 320/320, 322/322 |

On the demo's `:8443`, `Host: evil.example` now gets `421`, with SNI and
without. It got `200` before. `localhost` and `127.0.0.1` still get `200`,
and cleartext is unchanged. None of the gate's checks sends a `Host` the
demo's certificate does not cover, so nothing here measures the `421` yet.
After the pin moves, a check on the TLS leg will.

**H-39** turned up while writing one of those tests. The test gave each
connection a different certificate by counting selector calls, and every
handshake got the first one, because three connections made six calls. The
`TCPConnection` constructor asks the selector for the handshake's
certificate. Then `HTTPConnection`, which wraps that connection and has the
same constructor as its base, asks again. The two answers sit in
`TCPConnection.ServerCertificate` and `HTTPConnection.ServerCertificate`, and
a selector that does not always return the same certificate can make them
disagree. The handshake and H-36's check use the first. P3, filed rather
than folded into #167.

## 2026-10-29 — Hermod to `de9b5652`: H-36 pinned

Two merges past `35b6b88e`: [Hermod#167](https://github.com/Vanaheimr/Hermod/pull/167)
(H-36), and [Hermod#166](https://github.com/Vanaheimr/Hermod/pull/166), in
which QUIC's congestion window stops growing while the application leaves it
unused (RFC 9002 §7.8). Nothing here reaches the second. Styx stays at
`1262aa28`.

### The first push was red, and the entry above is wrong about it

The entry above says one test went red when the existing suites ran with the
check on. It was seven. What ran was `Tests.HTTP.`, `Tests.HTTPS.` and the
eight neighbouring namespaces: 3474 of the 4826 tests Hermod's own CI runs.
Hermod's CI runs all of them. Six tests in `Tests.PKI.Mutual_TLS_Tests` were
red on both legs. Their server certificates name `server.example.org` and
`127.0.0.1`, their clients dial `https://localhost`, and their validators
check the chain but not the name. That is `HTTPSClientTests`' shape again, in
a namespace not run here.

`c0a09305` gave the six certificates `localhost` as well. Then the whole suite
ran the way `ci.yml` runs it, Release and `TestCategory!=LiveDNS`: 4825/4826
on Windows. The one skip is a TOTP vector that C#'s types cannot express, and
CI skips it too. After that, both CI legs passed.

The filter this repository gates on is not the one Hermod gates on. A changed
default inside the stack can break a test in any namespace that uses it, and
only the whole suite shows it did not. Measuring the neighbours was meant to
cover that, but it covered a list, and `Tests.PKI` was not on it.

### Measured against `de9b5652` and `1262aa28`

Each row on its own, one after the other.

| | before | now |
|---|---:|---:|
| the filter CI gates on | 1133 | **1150** |
| `Tests.HTTP.` | 1132 | **1149** |
| the protocol regression selection | 381 | **381** |
| `Tests.HTTP.WebSockets` | 161 | **161** |
| HTTP/2, HTTP/3, WebSocket, TCP, Timers, Warden, DNS, SMTP | 2324 | **2324** |
| curl matrix, cleartext / TLS | 85 / 87 | **85 / 91** |
| gate, cleartext | 9/9, 320/320 | 9/9, **320/320** |
| gate, `--tls` | 9/9, 322/322 | 9/9, **326/326** |
| gate, `--wsl` | 12/12, 501/501 | 12/12, **501/501** |
| Autobahn, server | 481/517 + 36 declined | **481/517** + 36 declined, 0 hard |
| Autobahn, client | 445/517 + 72 declined | **445/517** + 72 declined, 0 hard |

The 17 are `MisdirectedRequestTests`. They sit under `Tests.HTTP.`, in a file
the regression filter does not name, so that row stays at 381. #166's tests
are under `Tests.QUIC`, outside the neighbours' filter.

### The `421` on the wire

The curl matrix has a new section, `misdirected requests`, and only the TLS
leg runs it. A cleartext connection presents no certificate, so there is
nothing for a `Host` to be valid for. There are four checks:

- `Host: evil.example` gets `421`;
- so does `https://evil.example/` through `--connect-to`, where the SNI names
  that origin as well;
- the `421` carries `Connection: close`, because its body was never read;
- `Host: localhost` gets `200`.

The last one is green either way. Every other TLS check dials `127.0.0.1`, so
without it the three `421`s could mean "any `Host` but the address dialled".
`localhost` is a second name the certificate carries.

They were written before the pin moved, and run against `35b6b88e` first:
88/91, with the three `421` checks red and `localhost` green. Against
`de9b5652` they pass, 91/91.

No CI leg and no nightly job runs `run-tests.sh --tls`. These four checks,
like the TLS leg's other 322, are evidence from this machine only.

`Demo/README.md` now says what the certificate names, and that any other
`Host` gets `421` over TLS. With `--bind-any` that includes the host address
WSL dials. Measured from the Debian side: `https://172.23.32.1:8443/` is a
`421`, and `http://172.23.32.1:8080/` a `200`. The same should hold for a LAN
address. The one tried here, `10.5.0.2`, did not answer from Windows at all
(curl `000`), so it tells us nothing either way.

## 2026-10-29 — The TLS leg in the nightly

Writing H-36's entry turned up a gap. Nothing in CI ran `run-tests.sh --tls`.
`ci.yml` drives the cleartext listener on both legs, and the nightly drove
nothing over TLS at all. So every check that only a TLS connection carries was
evidence from one Windows machine: ALPN, curl's alt-svc cache, and as of
today H-36's four.

The nightly now has a `tls` job, on the same two legs as `ci.yml`. Before
writing it, I ran the leg where it had never run, on Linux. The Windows tree
driven from WSL would not have counted, because it is a configuration CI does
not run. So this was a fresh clone inside WSL at `26c5681`, with its
submodules fetched at the pins, built there by Debian 13's .NET 10.0.401 and
driven by its own curl 8.14.1 (OpenSSL):

| | Windows, curl 8.21 (Schannel) | Debian 13, curl 8.14 (OpenSSL) |
|---|---:|---:|
| raw-wire + desync | 235 | 235 |
| curl matrix over TLS | 91 | **92** |
| gate, `--tls` | 9/9, 326/326 | 9/9, **327/327** |

The one extra is `--http1.1 honoured by an HTTP/2-capable curl`, which the
Debian build runs because it has nghttp2. That is the same reason the
cleartext legs differ by one, 320 against 321. Nothing came up that only
Linux sees. The TLS listener, the harnesses' `SslStream` client, and the
self-signed certificate the demo makes at startup all work there.

The job's first run is the first time CI has driven this repository's TLS
listener. PLAN's row stays 🔶 until that run is green.

## 2026-10-29 — H-15 upstream as Hermod#173

H-15 is [Hermod#173](https://github.com/Vanaheimr/Hermod/pull/173). Hermod
had nothing for RFC 9457. Every error the server makes itself went out as
`application/json` with a `description`, and `Accept: application/problem+json`
changed nothing. Measured on the demo before the change: 404, 405, 417 and the
TLS listener's 421 all looked like that.

RFC 9457 does not ask a server to format its own errors this way. Section 4
calls generic problems better expressed as plain status codes, and names
content negotiation as the way to add problem details to an API that already
has a format. So two decisions were the user's, and both went to the
recommendation:

- **The server's errors are negotiated.** They stay as they were unless
  `Accept` names `application/problem+json` itself, with a quality above 0 and
  no lower than the one the most specific matching range gives
  `application/json`. A wildcard alone does not ask.
- **JSON only.** Appendix B's XML is optional.

Reading `Accept` on an error path found a bug that had never shown.
`AcceptType.TryParse` threw on `q=abc` and on an empty element, and
`GetHeaderField` does not catch, so `Request.Accept` threw. With the
negotiation in place and the old parser, `GET /nowhere` with
`Accept: application/json;q=abc` got nothing back at all. With the
negotiation disabled the 404 came back. The new code exposed the bug; master
was not broken. Fixed in the same PR.

Measured against the branch, `d1effa2a`:

| | |
|---|---|
| `ProblemDetailsTests` | 63/63; with the negotiation disabled 7 red, with the old `AcceptType` 4 red |
| all of `HermodTests`, as Hermod's `ci.yml` runs it | 4893/4894, the one skip CI has too |
| the gate, cleartext / TLS | 320/320, 326/326, unchanged |

This time the whole suite ran before the push, not after. That is the lesson
from #167, which went to CI having run 3474 of 4826.

On the demo, curl sends `*/*` and gets the old form. With
`Accept: application/problem+json` it gets
`{"title":"Not Found","status":404,"detail":"Unknown path segment!","request":"GET /nowhere HTTP/1.1"}`
as `application/problem+json`. Once the pin moves, the curl matrix can check
both forms.

## 2026-10-29 — H-39 upstream as Hermod#179

H-39 was filed as one selector call too many. Reading the code turned it into
the general case: `HTTPConnection(TCPConnection)` called the full
`TCPConnection` constructor, so it built a second connection object for the
same socket. That object:

- asked the `ServerCertificateSelector`, the `ServerCertificateChainSelector`
  and the `ConnectionIdBuilder` a second time;
- started its own `Created` and `Runtime`;
- never learned the client certificate, because `ATCPServer` runs the
  handshake on the accepted connection before `HandleConnection` wraps it.

So on a mutual-TLS connection a handler reading
`request.TCPConnection.ClientCertificate` got `null`, while
`request.ClientCertificate` had it. Nothing in Hermod's tests had looked at the
connection's own field.

[Hermod#179](https://github.com/Vanaheimr/Hermod/pull/179) gives
`TCPConnection` a protected constructor that takes an accepted connection
over, and `HTTPConnection` uses it. Before any of this went into a doc
comment, `AcceptedConnectionTests` measured each claim against the old
constructor. All 5 were red:

- 6 selector calls and 6 chain selector calls for 3 connections;
- the second certificate where the handshake presented the first;
- `none` beside `request.ClientCertificate`'s thumbprint;
- `connection 2` where the server accepted `connection 1`.

`MisdirectedRequestTests` dropped its per-connection workaround, and counts
calls now.

Against the branch, `171c15a6`: the whole suite as Hermod's `ci.yml` runs it,
4835/4836, the TOTP skip CI has too; the gate 320/320 and 326/326.

On the way, a one-line `sed -i` in Git Bash rewrote Hermod's CRLF
`HTTP1/README.md` to LF, all 812 lines. Caught by counting line endings before
the commit, and recorded where the BOM rule already was.

## 2026-10-29 — Hermod to `7946ad01`: H-15 pinned

Nine pull requests past `de9b5652`, and one of them is about HTTP/1.x:
[Hermod#173](https://github.com/Vanaheimr/Hermod/pull/173), H-15. The rest, and
the mDNS querier, come with it:

- SSH: #168, #170 and #172, on forwarding, `ssh -R` and the server's limits;
- SFTP: #178, `SETSTAT`;
- QUIC: #174, #175 and #176, on header protection keys, ACK ranges and UDP
  batching on Windows;
- HTTP/3: #177, where a finished stream gives its send buffer back;
- DNS: `b4f1e201`, the mDNS querier.

Nothing here reaches any of them. Styx stays at `1262aa28`.

### Measured against `7946ad01` and `1262aa28`

Each row on its own, one after the other.

| | before | now |
|---|---:|---:|
| the filter CI gates on | 1150 | **1213** |
| `Tests.HTTP.` | 1149 | **1212** |
| the protocol regression selection | 381 | **381** |
| `Tests.HTTP.WebSockets` | 161 | **161** |
| HTTP/2, HTTP/3, WebSocket, TCP, Timers, Warden, DNS, SMTP | 2324 | **2337** |
| curl matrix, cleartext / TLS | 85 / 91 | **89 / 95** |
| gate, cleartext | 9/9, 320/320 | 9/9, **324/324** |
| gate, `--tls` | 9/9, 326/326 | 9/9, **330/330** |
| gate, `--tls`, Debian 13 in a Linux-built clone | 9/9, 327/327 | 9/9, **331/331** |
| gate, `--wsl` | 12/12, 501/501 | 12/12, **509/509** |
| proxies | 32/32 | **32/32** |
| Autobahn, server | 481/517 + 36 declined | **481/517** + 36 declined, 0 hard |
| Autobahn, client | 445/517 + 72 declined | **445/517** + 72 declined, 0 hard |

The 63 are `ProblemDetailsTests`. They sit under `Tests.HTTP.`, in a file the
regression filter does not name, so that row stays at 381. The neighbours'
13 more are in DNS and HTTP/3, from the mDNS querier and #176 and #177. The
SSH, SFTP and QUIC tests are outside that filter.

### Problem details on the wire

The curl matrix has a new section, `problem details`, after `misdirected
requests`. It runs on every leg, because nothing in it depends on the
transport. Each check asks the demo for `/nowhere`, a path with no route:

- with curl's own `Accept: */*`, the `404` stays `application/json`;
- with `Accept: application/problem+json` it is `application/problem+json`;
- so it is with `Accept: application/json, application/problem+json`, the
  header RFC 9457 §4 shows a client sending;
- the problem's `status` member is `404`, the status it is sent with, which
  §3.1.2 requires.

They were written before the pin moved, and run against `de9b5652` first:
86/89, with the first green and the other three red. The first is meant to be
green either way. A client that never asked for problem details must see the
same error it always did, and if that check went red, the fix would have
broken the other three's premise. Against `7946ad01` they pass, 89/89.

All five proxies pass the four checks through. `proxy-known.txt` needed no new
line, and each chain's figure moved by exactly four: nginx 83/89, HAProxy
88/89, Caddy 83/89, httpd 84/89, Envoy 82/89.

The Debian row is the nightly `tls` job's leg, measured ahead of its first
run as before: a fresh clone inside WSL, its Hermod checked out at
`7946ad01`, built by Debian 13's .NET and driven by its own curl 8.14.

## 2026-10-29 — H-14 upstream as Hermod#182

H-14 was one line in PLAN: no `Link` header. Hermod had nothing for RFC 8288,
and nothing in it sent or read the field.

[Hermod#182](https://github.com/Vanaheimr/Hermod/pull/182) adds `HTTPLink`
and `HTTPLinks` in `Hermod/HTTP/`, the typed response field, and
`HTTPResponse.Builder.Link` and `HTTPResponse.Link`. The getter joins repeated
field lines, which Section 3.5 calls equivalent to one line with commas.
Constructing a link checks what a sender must get right: URI references for
the target and the anchor, and registered or absolute-URI relation types.
Parsing follows Appendix B.

Appendix B has a flaw when read literally. B.3 stops at the comma between two
link-values and does not consume it. B.2 then looks for `<`, finds `,`, and
returns. So every field would end after its first link-value, and Section
3.5's own comma-separated example would parse as one link. The appendix is
advisory, so the comma is consumed, and the deviation is written down in the
doc comment and the README.

`title*` is an RFC 8187 value, so the PR needed RFC 8187. `HTTPExtendedValue`
encodes UTF-8 and decodes UTF-8 and ISO-8859-1, and refuses everything else.
That is the half of H-19 that is not `Content-Disposition`.

The 50 tests were written before the code was compiled, and all 50 passed on
the first run. That made the mutations matter more. Each was applied on its
own, rebuilt and run:

| mutation | red |
|---|---:|
| the comma between link-values not consumed | 7 |
| the getter reads one field line | 1 |
| `title*` ignored | 5 |
| any charset read as Latin-1 | 2 |
| relation types not checked | 3 |
| quoted-pairs not unescaped | 1 |
| a `name*` does not replace its `name` | 2 |

The one red under "one field line" is the test that sends two `Link` lines
from a raw socket. No `HTTPServer` test could catch it, because the builder
writes one line.

Against the branch, `b39135b4`: the whole suite as Hermod's `ci.yml` runs it,
4982/4983, the TOTP skip CI has too; the gate 324/324 and 330/330. The gate
does not change, because the demo sends no `Link` yet. A demo route and a curl
check come with the pin.

The worktree was a second checkout of the submodule, `libs/Hermod-h14`, on
`7946ad01`, while the pin bump to that same commit was measured in
`libs/Hermod`. The gate ran against the branch by detaching `libs/Hermod` at
`b39135b4` and putting it back afterwards.

## 2026-10-29 — Hermod to `2b6eecc2`: H-39 and H-14 pinned

Three merges past `7946ad01`: [Hermod#179](https://github.com/Vanaheimr/Hermod/pull/179)
(H-39), [Hermod#182](https://github.com/Vanaheimr/Hermod/pull/182) (H-14),
and [Hermod#171](https://github.com/Vanaheimr/Hermod/pull/171), HyStart++
for QUIC's slow start, which nothing here reaches. Styx stays at `1262aa28`.

### Measured against `2b6eecc2` and `1262aa28`

Each row on its own, one after the other.

| | before | now |
|---|---:|---:|
| the filter CI gates on | 1213 | **1268** |
| `Tests.HTTP.` | 1212 | **1267** |
| the protocol regression selection | 381 | **381** |
| `Tests.HTTP.WebSockets` | 161 | **161** |
| HTTP/2, HTTP/3, WebSocket, TCP, Timers, Warden, DNS, SMTP | 2337 | **2337** |
| curl matrix, cleartext / TLS | 89 / 95 | **92 / 98** |
| gate, cleartext | 9/9, 324/324 | 9/9, **327/327** |
| gate, `--tls` | 9/9, 330/330 | 9/9, **333/333** |
| gate, `--tls`, Debian 13 in a Linux-built clone | 9/9, 331/331 | 9/9, **334/334** |
| gate, `--wsl` | 12/12, 509/509 | 12/12, **515/515** |
| proxies | 32/32 | **32/32** |
| Autobahn, server | 481/517 + 36 declined | **481/517** + 36 declined, 0 hard |
| Autobahn, client | 445/517 + 72 declined | **445/517** + 72 declined, 0 hard |

The 55 are `LinkFieldTests`' 50 and `AcceptedConnectionTests`' 5, both under
`Tests.HTTP.` and outside the regression filter. #171's tests are under
`Tests.QUIC`, so the neighbours stay at 2337.

### Links on the wire

The demo has a 22nd route, `/pages/{n}`: three pages, each linking to its
neighbours with `prev` and `next` and to both ends with `first` and `last`.
The first page's title is "Übersicht". It is not ASCII, so it can only travel
as `title*` in UTF-8, which puts RFC 8187 on the wire as well.

The curl matrix has a `links` section with three checks. Each compares
`%header{link}`, the field value exactly as curl received it, with the whole
expected string:

- page 2: `prev`, `next`, `first` with its `title*`, and `last`;
- `HEAD` on page 2 gets the same field (RFC 9110 §9.3.2), because the server
  derives `HEAD` from `GET` (H-23);
- page 3 links back and not on.

They could not run against `7946ad01`, because the route needs the API that
H-14 adds and the demo does not build without it. They were checked against
two broken routes instead:

| the route | red |
|---|---:|
| sends no `Link` | 3 of 3 |
| also sends `next` on the last page | 1, the last-page check |

The third check was first written as `hasnt 'rel="next"'` on page 3. That
would have stayed green with no `Link` field at all, so it became an exact
comparison before anything was measured.

Through the proxies, each chain's figure moved by exactly three: nginx 86/92,
HAProxy 91/92, Caddy 86/92, httpd 87/92, Envoy 85/92. All five forward the
field untouched, on `HEAD` too, and `proxy-known.txt` needed no new line.

### What is left of Track B

Four findings are open: H-5, H-19, H-37 and H-38. H-19 is half done, since
`HTTPExtendedValue` came with H-14, and what remains is `Content-Disposition`
(RFC 6266).

## 2026-10-29 — H-40: Early Hints, which HTTP/1.x can neither send nor pass on

With H-14 the stack can send and read `Link`. Pagination is one of its two
common uses. The other is preload hints, sent in a `103 Early Hints` (RFC 8297)
before the final response, so that a browser starts fetching a stylesheet
while the server is still building the page. For that the server has to send a
`1xx`, and the client has to keep what was in it. HTTP/1.x does neither.

**The server.** The only interim response the HTTP/1.x server ever writes is
`AHTTPServer.SendContinueResponse`, one fixed `100 Continue` for
`Expect: 100-continue`. A handler returns its final response and nothing
before it. HTTP/2 has `IHTTP2ResponseStream.WriteInterimResponseAsync`, and
HTTP/3 has `Http3Response.InterimResponses`.

**The client.** The only test of a `103` was
`GET_Skips_Headerless_InformationalResponses_And_Returns_Final_Response`, and
its `103` has no fields. So I added two cases for the length of one run: a
`103` with `Link: </style.css>; rel=preload; as=style`, once in the same
segment as the final `200` and once in its own. Both passed. `AHTTPClient`
skips a `1xx` other than `101` and returns the final response, as RFC 9110
§15.2 requires. It also drops the `103`'s fields, and nothing on
`HTTPResponse` keeps them. The two cases were removed again, since the test
they would belong with is the fix's. HTTP/2's client keeps interim responses
on `HTTP2Response.InformationalResponses`.

The README's RFC 8297 row read 🟡, "not something this matrix has verified".
That was true, but there was nothing on HTTP/1.x to verify, and the row is ❌
now.

Neither half is a conformance defect. RFC 8297 lets a server send hints and
does not require it, and a client that skips them is conformant. Whatever
fixes it has to keep sending opt-in, per response. RFC 8297's security
considerations warn about an HTTP/1.1 client that takes a `1xx` for the final
response: it will misread everything after it on the same connection. They
suggest not sending hints over HTTP/1.1 unless the client is known to handle
them.

Filed as **H-40**, P3. Track B is at 40 findings, 35 fixed, and five open:
H-5, H-19, H-37, H-38 and H-40.

## 2026-10-30 — H-40 and H-19 upstream as Hermod#185 and Hermod#187

Two PRs, one after the other, each branched from Hermod's master.

**H-40, [Hermod#185](https://github.com/Vanaheimr/Hermod/pull/185).**

- A handler sends a `103 Early Hints` with `request.SendEarlyHints(links)`, or
  any other `1xx` with `SendInformationalResponse`.
- It goes out at once. The server answers a connection's requests one after
  the other, so while a handler runs the connection is its own.
- The server closes that way before it writes the final response. A write in
  progress finishes first and a later one is refused.
- HTTP/1.0 gets nothing (RFC 9110 §15.2). So do a status that is not `1xx`, a
  field with a line break in it, and `Content-Length`, which all throw.
- The client keeps what arrives on `HTTPResponse.InformationalResponses`, up to
  16.

H-40's row said a handler had no way to send one. That was too strong: it
could write raw octets on `Request.NetworkStream`, and get the framing and the
HTTP/1.0 rule right itself.

Seven mutations, each run on its own, each turned some of the 7 tests red. Two
of them show what the tests are for:

- With the writer never closed, a hint sent after the handler returned landed
  between two responses on the same connection. That is the hazard RFC 8297's
  security considerations describe.
- With hints held back until the final response, only one test noticed: the
  one whose handler waits until the client has read the `103`. That is the
  test RFC 8297's purpose needs.

**H-19, [Hermod#187](https://github.com/Vanaheimr/Hermod/pull/187).**

`Content-Disposition` was a string. It is typed now, as
`HTTPContentDisposition`. That breaks code that set a string, and the user
chose it over keeping the string beside a typed accessor. A search of
`D:\Coding` for other callers ran out of time after five minutes, so whether
any exist outside Hermod and this repository is open. The gate built the demo
against the branch without a change.

- Parsing follows RFC 6266 §4.1, where a repeated parameter makes the value
  invalid.
- Sending follows Appendix D: `filename` alone where ASCII carries it, and
  otherwise an ASCII fallback first and `filename*` after it. In the fallback
  `Grüße` becomes `Gruesse`.
- `SafeFileName` is §4.3 for a recipient. It keeps the last path segment,
  turns the `:` of `C:name` into `_` (H-33's hole, in another place), and
  refuses `nul.txt`.

Eight mutations, each run on its own, each turned 1 to 12 of the 54 cases red.

The full suite for H-19 had one red test, `AQueryOverTCP_EndsWithItsClient`.
It is a DNS test from Hermod#184, which H-19's branch was the first here to include.
It reported a timeout instead of a failure once under load, and passed 5 of 5
times on its own. Reading `ATCPClient.Close()` suggests why. The connection is
closed before the client's cancellation source is cancelled, and a query that
fails between the two is classified as having timed out. That is not
confirmed, and not this repository's. It is filed as a task of its own.

Against each branch the gate stayed at 327/327 and 333/333. Each PR's own
checks come with the pin: a `103` and an HTTP/1.0 request through curl, and
`curl -OJ`, which saves under the name the field gives, against a download
route.

## 2026-10-30 — the DNS flake: Hermod#186, and Hermod#190 for what it left

The red `AQueryOverTCP_EndsWithItsClient` from H-19's full suite run was
already being fixed when it was picked up here. [Hermod#186](https://github.com/Vanaheimr/Hermod/pull/186)
had come from the DNS side that night, with the same diagnosis this log
gave and one step further: a reconnect inside the gap between closing the
connection and cancelling the token put a fresh token source in the field,
and the query, asking the field, saw nothing cancelled.

So the work here was measuring it. Abandoning queries eight at a time
instead of one made the race show reliably. Of 800, 22 TCP and 34 DoH
queries on master came back as a timeout, and every one of them had
reconnected. With #186 none did.

Two things came out of that which #186 had not covered:

- **#186 changes three things, and any one of them alone prevents the
  timeouts.** Reverted one or two at a time in `DNSTCPClient`, 800 of 800
  still came back right. Only with all three reverted did 11 time out.
- **DoH still reconnected**, in 32 of 800 cases. The query is inside
  `AHTTPClient.SendRequest`, whose retry loop reconnects by itself. And
  `AHTTPClient.DisposeAsync` takes the HTTP stream down before the token
  is cancelled. #186's guard on the IOException catch never sees it.

[Hermod#190](https://github.com/Vanaheimr/Hermod/pull/190) is stacked on
#186. DoH's `DisposeAsync` now cancels the client's token before anything
is torn down, and 0 of 2400 reconnected. It also adds two tests that abandon
400 queries each and ask about the reconnect too.

- **What they catch:** each mutation turns the test for its client red.
  The single test that started this passed against the clients as they were
  before #186, every time.
- **Linux:** run by hand in WSL/Debian, since Hermod's CI only builds pull
  requests into master. Before #186 there, 391 and 397 of 400 queries
  reconnected but only one timed out. A test asking about the timeout alone
  would have rested on that one query.
- **Something tried and dropped:** cancelling first in `ATCPClient.Close`
  for every client at once. The DoH reconnects stayed, and one TCP query
  threw a `NullReferenceException`.

## 2026-10-30 — Hermod to `b27d6483`: H-40 and H-19 pinned

Twelve merges past `2b6eecc2`. Two of them are this repository's:
[Hermod#185](https://github.com/Vanaheimr/Hermod/pull/185) (H-40) and
[Hermod#187](https://github.com/Vanaheimr/Hermod/pull/187) (H-19).
[#184](https://github.com/Vanaheimr/Hermod/pull/184),
[#186](https://github.com/Vanaheimr/Hermod/pull/186) and
[#190](https://github.com/Vanaheimr/Hermod/pull/190) are the DNS flake from
the entry before. The rest is Hermod's own work, which the gate does not
reach: DNS (#180, #191, #192), HTTP/2's writer (#189), QUIC flow control
(#188) and SSH (#181, #183). Styx stays at `1262aa28`.

### Measured against `b27d6483` and `1262aa28`

Each row on its own, one after the other.

| | before | now |
|---|---:|---:|
| the filter CI gates on | 1268 | **1329** |
| `Tests.HTTP.` | 1267 | **1328** |
| the protocol regression selection | 381 | **381** |
| `Tests.HTTP.WebSockets` | 161 | **161** |
| HTTP/2, HTTP/3, WebSocket, TCP, Timers, Warden, DNS, SMTP | 2337 | **2392** |
| curl matrix, cleartext / TLS | 92 / 98 | **99 / 105** |
| gate, cleartext | 9/9, 327/327 | 9/9, **334/334** |
| gate, `--tls` | 9/9, 333/333 | 9/9, **340/340** |
| gate, `--tls`, Debian 13 in a Linux-built clone | 9/9, 334/334 | 9/9, **341/341** |
| gate, `--wsl` | 12/12, 515/515 | 12/12, **536/536** |
| reference peers, inside `--wsl` | 58/58 | **65/65** |
| proxies | 32/32 | 28/32, and **32/32** with ten rows recorded |
| Autobahn, server | 481/517 + 36 declined | **481/517** + 36 declined, 0 hard |
| Autobahn, client | 445/517 + 72 declined | **445/517** + 72 declined, 0 hard |

The 61 are `EarlyHintsTests`' 7 and `ContentDispositionTests`' 54, both under
`Tests.HTTP.` and outside the regression filter. The neighbours' 55 come
from the DNS and HTTP/2 merges. The QUIC and SSH tests are outside that
filter.

The nightly's `tls` job ran for the first time that morning, at `e7593f41`.
Both legs were green, with 333 and 334, the figures measured here before
the job existed. PLAN.md's row for it is ✅ now.

### Early hints and a download, on the wire

The demo has a 23rd and a 24th route:

- **`/early-hints`** sends a `103` with
  `Link: </prose>; rel="preload"; as=fetch`, works for 100 ms, and then
  sends the `200` with the same `Link`. The body says whether the `103` went
  out, which is what `SendEarlyHints` returned. It returns false for
  HTTP/1.0.
- **`/download`** is an attachment named `Grüße.txt`.
  `HTTPContentDisposition.Attachment` sends it as `filename="Gruesse.txt"`,
  followed by `filename*=UTF-8''Gr%C3%BC%C3%9Fe.txt`.

The curl matrix has seven new checks:

| check | how |
|---|---|
| a `103` goes first, once, then the `200` | every status line curl writes to `-D`, in order: `103,200` |
| the `103` carries the hint | the status and the `Link` of the first header block, so that the final response's `Link` cannot satisfy it |
| HTTP/1.0 gets no `103` | the same status list over `--http1.0`: `200` |
| and the handler is told it was not sent | the body, over `--http1.0` |
| the connection stays in step after a `103` | `/early-hints` and then `/` in one curl: two `200`s on one connection, 17 and 26 octets |
| an attachment, named in ASCII and in UTF-8 | `%header{content-disposition}`, compared exactly |
| `curl -J` saves under the fallback | `-OJ`, and the name it saved under. curl reads `filename=` and never `filename*` |

The fifth check's label said RFC 8297 §4 when it was written. Section 4 is
the IANA considerations, and the security considerations are §3. It was
corrected before the commit.

Six mutations, each run on its own against a rebuilt demo:

| mutation | red |
|---|---|
| X1: Hermod sends a `1xx` to HTTP/1.0 as well | both HTTP/1.0 checks: `103,200`, and a body saying it went |
| X2: the `103` goes out without its empty line | the status list (`103` alone) and the connection check (`103/1/0,200/1/26`) |
| X3: `filename*` alone, with no fallback | both `Content-Disposition` checks. `curl -J` saves as `download` |
| X4: the raw name in `filename=`, with no `filename*` | both. `curl -J` saves as `Grüße.txt` |
| X5: a request has no way to send a `1xx` | the three `103` checks over HTTP/1.1 |
| X6: the demo's handler sends no `103` | the same three |

X1 came back in the proxy run below, from Caddy.

### The peers

Each client reads `/early-hints` and then `/` on the same connection. A
client that took the `103` for the answer only shows it on the next
request. Go also parses `/download`'s field with `mime.ParseMediaType`, and
wget does both, the second with `--content-disposition`. That is seven
checks, and 58 became 65.

| peer | the `103` | `Content-Disposition` |
|---|---|---|
| Go 1.24.4 | skipped, and `httptrace.Got1xxResponse` sees it with its `Link` | `Grüße.txt`, from `filename*` |
| Node | skipped, and the `'information'` event has it | — |
| Java | skipped. `HttpClient` exposes no `1xx` | — |
| wget 1.25 | skipped | saved as `Grüße.txt`, from `filename*` |
| Python 3.13.5, `http.client` | **taken for the final response** | — |

Python does what RFC 8297 §3 warns about. `HTTPResponse.begin()` skips a
`100` and nothing else, so `getresponse()` returns status `103` with an
empty body. The `200` stays in the buffer and answers the next request. It
is [python/cpython#72756](https://github.com/python/cpython/issues/72756),
bpo-28570, opened in 2016 and still open, and the loop is the same in 3.14
and on `main`. The check is pinned as a known CPython deviation: it expects
the misreading and goes red when that stops. Nothing has been posted
upstream.

Python's `email` parser was tried on the field as well. `get_filename()`
returns the first `filename` parameter, which is the fallback. That is not an
implementation of RFC 6266, so it is not a check.

Mutations against the peers:

| mutation | red |
|---|---|
| X2: no empty line after the `103` | Go: `malformed MIME header: missing colon: "HTTP/1.1 200 OK"`. wget stayed green. Java, Node and Python printed no early-hints line at all, and the run counted 63 checks instead of 65. The log kept only the new labels, so what they printed instead is not recorded |
| X3: `filename*` alone | none. wget and Go read `filename*` and do not need the fallback |
| X4: raw UTF-8 in `filename=` | none. Both take the raw name as the name, and only the curl matrix's exact comparison catches it |
| X6: the handler sends no `103` | the early-hints checks of Go, Java, Node, Python and wget |
| X7: the fallback alone, with no `filename*` | the `Content-Disposition` checks of Go and wget |

The nightly runs these on `ubuntu-latest`, which last night's log shows
with Go 1.26.10, Java 25.0.5, Python 3.14.4 and wget 1.25.0. wget is the
same version as here, and Python 3.14's `begin()` is the same loop. That
was read in the source, not run there, so the next nightly is the first
run on that image.

### Through the proxies

The first run was 28/32. Four of the five proxies read the new checks
differently, in ten places, and every one of them is about the `103`:

| | HTTP/1.1 client gets | HTTP/1.0 client gets | the origin, for that 1.0 client |
|---|---|---|---|
| HAProxy 3.4.6 | `103`, `200` | `200` | sent no `103`: the request arrived as HTTP/1.0 |
| httpd 2.4.68 | `103`, `200` | `200` | sent one, and httpd withheld it |
| nginx 1.31.6 | `200` | `200` | sent one, and nginx dropped it |
| Envoy 1.39.2 | `200` | `426` | not reached: this chain refuses HTTP/1.0 |
| Caddy 2.11.4 | `103`, `200` | **`103`, `200`** | sent one, and Caddy passed it on |

RFC 9110 §15.2 requires two things of a proxy here: forward a `1xx` it did
not ask for, and send none to an HTTP/1.0 client. HAProxy and httpd meet
both. nginx and Envoy drop the `103` for every client, by configuration.
nginx needs its `early_hints` directive (1.29.0 and later), and Envoy needs
`proxy_100_continue`. Neither chain sets it.

Caddy breaks the second rule as it ships, and the fault is in Go. Caddy
relays a `1xx` through `ResponseWriter.WriteHeader`. Go's `net/http`
server writes any `1xx` other than `101` without checking the request's
version, and uses the version only to choose the status line's
`HTTP/1.0`. On go1.24.4 a five-line handler calling `WriteHeader(103)`
sends `HTTP/1.0 103 Early Hints` to `curl --http1.0`. The same line is on
Go's `master`, and the Caddy image is built with go1.26.3. No Go issue
turned up for it. It is the second MUST that `net/http` misses in this
repository, after A6's CL.TE connection that stays open, and it has not
been filed. `docs/TestingAgainst_Proxies.md` has the detail. That
document's version table still showed the images from before the bump of
2026-10-02, and it has been corrected.

The ten rows went into `tests/proxy-known.txt` by hand, all with the reason
above.

### What is left of Track B

37 of the 40 findings are fixed and pinned. Three are open: H-5 (no RFC 9111
cache), H-37 (RFC 9110's core mechanics are a library layer on HTTP/2 and
the handler's job on HTTP/1.x) and H-38 (the client follows no redirect,
answers no challenge and resumes no download).

## 2026-10-31 — Go's `1xx` to HTTP/1.0, filed as golang/go#82743

The entry before ends with Caddy handing a `103` to an HTTP/1.0 client,
traced to Go's `net/http`, and not filed. It is filed now, as
[golang/go#82743](https://github.com/golang/go/issues/82743).

Before filing, the claim was measured again on the latest release, go1.27.3,
pulled with `GOTOOLCHAIN` in WSL. The issue's reproduction is one program
with no external peer. An `httptest` server writes `WriteHeader(103)` and
then its body, a second one runs `httputil.NewSingleHostReverseProxy` in
front of it, and a raw `GET / HTTP/1.0` goes to each. On go1.24.4 and on
go1.27.3, both answer `HTTP/1.0 103 Early Hints` before the `200`. The proxy
is what turns this into a proxy's problem. `ReverseProxy` relays a backend's
`1xx` through `rw.WriteHeader(code)` in its `Got1xxResponse` hook, and its
outbound request is HTTP/1.1. The backend therefore sends a `103` that it
would have to withhold from the HTTP/1.0 client itself.

The issue quotes two places in `server.go`, by permalink at `67ced031`. The
first is the `1xx` branch of `(*response).WriteHeader`, where
`ProtoAtLeast(1, 1)` only picks the status line's version. The second is the
condition for the automatic `100 Continue`, which does check the version.
The automatic path keeps the rule and the explicit path does not.

Searched first: #26089 and #26088, which added arbitrary `1xx` to the server
and to `ReverseProxy`, #80949, the `1xx` race fixed in August, which last
touched that branch, and #67555 on `100-continue`. None of them mentions
HTTP/1.0.

A6's CL.TE connection that Go leaves open is still not filed. Neither is a
comment on python/cpython#72756.

## 2026-11-01 — Go's CL.TE connection: already golang/go#80942, not filed

A6's other Go finding was to be filed next. Go answers a request with both
`Content-Length` and `Transfer-Encoding` per Transfer-Encoding, which RFC 9112
§6.1 allows, and then leaves the connection open, where §6.1 says it MUST
close it. The search for an existing issue found one:
[golang/go#80942](https://github.com/golang/go/issues/80942). Go's
maintainers opened it on 2026-08-18 and closed it two days later with
`b2b97b9496`, milestone Go 1.28. On `master`, `determineBodyLength` in
`transfer.go` sets `t.Close` when a message carries both fields, and quotes
§6.1 beside it. There is no backport.

So the fix was on Go's `master` five weeks before A6 measured the behaviour on
2026-09-27, and it is in no release. That was measured, not inferred. A
program with an `httptest` server and one raw request,
`POST /first` with `Content-Length: 5` and `Transfer-Encoding: chunked` and
`GET /second` hidden behind its `0` chunk, gets two `200`s and a connection
still open a second later. That holds on go1.24.4 and on go1.27.3, the latest
release, pulled with `GOTOOLCHAIN`. The fix itself was read in the source and
not run. No build of Go's `master` has been made here.

Nothing was filed, since it would have been a duplicate. The docs that said
"not ours to fix" now name the issue: `docs/TestingAgainst_Smuggling.md`,
`docs/TestingAgainst_Proxies.md`, PLAN.md and CLAUDE.md.

What the fix will do here, written down before it happens:

- **The nightly differential goes red** once the Go on its runner is 1.28 or
  later. `cl-te` and `te-cl` should change from `TWO` to `ONE` in Go's
  column, and `tests/smuggle.sh` fails a known row that changes shape. The
  two lines of `tests/smuggle-known.txt` are then rewritten, not deleted,
  because Hermod and Node still refuse what Go processes. Other rows of Go's
  may move with them, since `master` also has `cff1e3df74`, which closes after
  invalid trailers.
- **Caddy should stop splitting `cl-te` and `te-cl`** once it is built with Go
  1.28. `tests/proxy.sh` will not notice. It matches a framing row by kind,
  proxy and probe, and the `direct=REJECT chain=TWO` beside it is a note that
  nothing compares. A chain that went from `ONE` to `TWO`, which is the
  dangerous direction, would pass just as quietly. That is a gap in the
  instrument, not in Go, and it is left as its own task.
- **`tests/thirdparty/poscontrol.sh` loses its lenient back end.** This is
  the positive control for A5's poison probe, and it is untracked. It uses
  Go's `net/http` because that serves the hidden request. Under Go 1.28 the
  control poisons nothing and proves nothing. Its header now says to run it
  with an older Go.

## 2026-11-01 — `tests/proxy.sh` compares a framing row's shape

The entry before found this gap while writing down what Go 1.28 will do to
Caddy. `tests/proxy-known.txt` records a framing difference as
`framing  caddy  cl-te  direct=REJECT chain=TWO`. `is_known` compared only the
first three fields, so the shape beside them was never read. A chain that went
from `ONE` to `TWO` would have passed as "already recorded", and that is the
direction in which a proxy starts to execute the hidden request. The opposite
change, which Go 1.28 should bring to Caddy, would have passed unremarked as
well. It is the fifth check in this repository that was structurally unable to
fail, and CLAUDE.md's list now names it.

`record` passes the shape to `is_known` for framing rows, and `is_known`
compares the fourth field whenever it is given a shape. Curl and via rows are
matched on three fields as before, because their fourth field is prose: empty
for curl, a sentence for via. The stale-row report reads the shape too. A
framing row whose probe still differs, but differs in another way, is not
reported as "no longer differing", since that would invite deleting it. It is
listed under a heading of its own, "differing differently", above the new
line that failed the run. `--update` writes what it wrote before, because the
rows it writes were never changed.

Measured against Hermod `b27d6483` and the five images of 2026-10-02:

| run | result |
|---|---|
| `--filter framing`, three times | 6/6 each time. All 37 framing rows matched with their shapes, the same counts every run: nginx 4, HAProxy 8, Caddy 12, httpd 8, Envoy 5 |
| M1: Caddy's `cl-te` recorded as `chain=ONE`, new script | **red**, 1/2. `framing/caddy` fails with "1 not in", the old line listed as differing differently and the new one as not in the file |
| M2: the same file, the script as it was at `7141e0b` | green, 2/2. This is the blindness |
| M3: httpd's via note rewritten | green, 3/3. Prose is still not compared |
| the whole matrix | 31/32 once, Envoy's curl check below; **32/32** on the run after. 73 differences, and no row reported stale |
| `--update --filter framing --only caddy`, on a copy | the same 12 rows, tabs included, under the header with its new line |

The shapes were recorded on 2026-09-27, and all 37 still matched on
2026-11-01, in all five runs that reached them. That is the evidence that comparing them adds
no flakiness. `h1desync --observe` stops reading after two quiet slices, and a
slow chain could in principle turn a `TWO` into a `ONE`. None did.

The 31/32 was not this change. The check that failed was a curl row, and curl
rows are matched as before. Envoy failed "the identity one keeps the plain
ETag" once, a check it had always passed, against the same images that were
green on 2026-10-30. It was not reproduced. The curl section through Envoy
alone gave 88/99, sixty pairs of the check's two requests all came back
right, and so did sixty-three requests timed around the demo's 3 s idle close,
the one explanation tried. The run's curl output had been deleted with the
work directory, so what Envoy answered is unknown.
`docs/TestingAgainst_Proxies.md` records it beside the earlier unexplained run.

## 2026-11-01 — A red Autobahn nightly, and two diagnostics for next time

The nightly of 2026-11-01
([41298989967](https://github.com/Vanaheimr/HTTP1ConformanceTests/actions/runs/41298989967))
failed one job, the server-side Autobahn leg. The kernel had killed the suite:
`exit=137 oom-killed=true` in case 13.4.13, with the demo host still alive. It
was the first such line in 37 nights of that leg. The runner image
(20261025.179.1), the suite image (`519915fb…`) and the Hermod pin were the
ones that had been green the night before. The job's re-run was green,
481/517, 36 declined, 0 hard, and slower than the red run was: 12.x took
5:08 against 4:17. A slow runner alone does not explain it.

Where the memory goes, measured over a whole local run every two seconds:

| | fuzzingclient | demo host |
|---|---|---|
| up to 9.x | up to 235 MiB | 100–240 MB |
| after 12.1 | 2.9 GiB | 120 MB |
| the end | 3.6 GiB | 118 MB |

It is the suite's Python heap and not page cache. With the container capped at
300 MiB its `memory.stat` read 270 MiB anonymous against 4 MiB of file pages,
and 2 GiB had gone to swap by the end of 12.3. The demo stays flat. But a
public repository's `ubuntu-latest` has 16 GB by GitHub's own table, and
3.6 GiB does not reach that. What held the rest at the moment of the kill was
not recorded anywhere, and that is what changed.

**`tests/autobahn.sh` and `tests/autobahn-client.sh`** print, when the
container's state says OOM-killed, `free -m` and a digest of the kernel's last
OOM report. The digest has the invoking task, the eight largest tasks by
resident size, the constraint line and the kill. `CONSTRAINT_MEMCG` is a
container at its own limit; `CONSTRAINT_NONE … global_oom` is a machine that
ran out. `dmesg` needs root on the runner, so the drivers fall back to
`sudo -n`, and where neither works they say so.

Tested by causing it. Docker in WSL cannot limit swap, so `--memory` alone
gave a container that swapped and crawled for ten minutes instead of dying.
Writing `0` to that container's own `memory.swap.max`, as root, made the kill
land in seconds. One mistake on the way: the first attempt went through
`wsl -u root -- sh -c '…'`, the shell `wsl.exe` spawns expanded `$d` early,
and the result was a stray `/memory.swap.max` holding `0` in the WSL root. It
was removed straight away, and every command after that ran from a script file.

| | driver | result |
|---|---|---|
| server, `--memory 300m`, `--cases '12.*'` | `autobahn.sh` | `oom-killed=true`, report with `wstest` at 333 MiB and `CONSTRAINT_MEMCG`, exit 1 |
| client, `--memory 200m` | `autobahn-client.sh` | killed at case 275, `oomkilled=true`, the same report after the container line, exit 3 |
| server, no cap, `--cases '1.*'` | `autobahn.sh` | green, no report |
| client, no cap, cases 1–20 | `autobahn-client.sh` | 20/20, no report |
| dmesg unreadable and `sudo -n` refused, stubbed | both | "kernel log: not readable here" |
| a kernel log with no OOM report in it | both | "kernel log: no OOM report in it" |

**`tests/proxy.sh`** stops losing what a chain answered. The entry before
records Envoy failing a curl check once, and the run had deleted the only
record of the answer. A new curl difference is now followed in the log by the
line `tests/curl-matrix.sh` wrote under the check. The log is all the nightly
keeps. A failed run keeps its work directory and names it, and a clean run
still leaves nothing behind. Tested by deleting Envoy's row for "the 103
carries the hint": red, with
`expected '103 </prose>; rel="preload"; as=fetch', got '200 </prose>; …'`
under the check, and the directory kept. `proxy-known.txt` came back
byte-identical.

## 2026-11-01 — Java ran two of its eleven checks for four nights

PLAN.md said the reference peers were 65/65, "nightly on `ubuntu-latest`".
The nightly said 56/56. The difference had been there since before H-40.
Locally it was 58 against the nightly's 50, then 65 against 56, so of H-40's
seven new checks six reached the nightly.

Nothing was installed differently. The runner had all five runtimes: go1.26.10,
OpenJDK 25.0.5, Node v24.22.1, Python 3.14.4 and wget 1.25.0. `interop.sh` run
natively in WSL, on the Linux path the nightly takes, gave 65/65. Each peer
client under the runner's version, in the official image, then showed it:

```
=== eclipse-temurin:25: java Client.java
PASS	baseline
PASS	chunked
Exception in thread "main" java.net.ProtocolException: CR expected
	at java.net.http/jdk.internal.net.http.ResponseContent$ChunkedBodyParser.tryConsumeCRLF(…)
```

Node 24, Python 3.14 and Go 1.26 ran through.

**The JDK.** `/trailers` answers with a well-formed trailer section,
`0\r\nX-Demo-Checksum: deadbeef\r\nX-Demo-Duration: 0ms\r\n\r\n`. That is
RFC 9112 §7.1's `last-chunk trailer-section CRLF`. Measured on the same
response:

| JDK | `/trailers` |
|---|---|
| 17.0.20.1 | read |
| 25.0.1 | read |
| 25.0.4.1 (Debian) | read |
| 21.0.13 | `ProtocolException: CR expected` |
| 25.0.5 | `ProtocolException: CR expected` |
| 25.0.5, `/chunked` without trailers | read |

The cause is JDK-8383439, "Enhance HTTP Client Response Handling", in the
October 2026 updates, 17.0.21, 21.0.13 and 25.0.5 by
[apache/druid#20717](https://github.com/apache/druid/pull/20717)'s account.
Since that update the client wants a CRLF straight after the last chunk, where
older ones skipped two bytes unchecked. JDK-8383439 is not public, and Druid
found no public report of the regression; neither was one found here. Druid
now sends trailers only after `TE: trailers`. RFC 9110 permits that and does
not require it, and Hermod is conformant without it.

Read back through the nightlies, it dates itself exactly:

| nightlies | runner image | JDK | peers |
|---|---|---|---|
| to 10-22 | ubuntu-24.04 | 17.0.20.1 | 58/58 |
| 10-23 to 10-28 | ubuntu-26.04, 20261012 | 25.0.4.1 | 58/58 |
| 10-29 to 11-01 | ubuntu-26.04, 20261025 | 25.0.5 | 50/50, then 56/56 |

**The driver.** `run_peer_client` counted the `PASS` and `FAIL` lines a
program printed and never read its exit status. A stack trace is neither, so
it showed as a note, and nine checks that never ran were a shorter list
rather than a failure. That makes it the sixth check in this repository that
was structurally unable to fail, and CLAUDE.md's list now names it. A program
that exits non-zero without having printed a `FAIL` now counts as one that
died. The failure names the check count and the first line it died with.
Measured with a `Client.java` mutated to throw "CR expected" where the runner's
does:

| | old `interop.sh` | new `interop.sh` |
|---|---|---|
| `--only java` | green, `2/2 checks passed` | red, `✗ java — the program died after 2 check(s), exit 1: Exception in thread "main" java.net.ProtocolException: CR expected` |

**The pin.** `Client.java`'s trailers check accepts exactly two outcomes: the
body as before, as `trailers-body`, or that exception with that message, as
`trailers-body-rejected (known JDK deviation, JDK-8383439)`. Anything else
fails. It is the CPython pin's shape, except that it has to hold on both
sides of a JDK update. Under 25.0.5 and 21.0.13 the program now prints
eleven results with the pinned name. Under 25.0.1 and 25.0.4.1 it prints
eleven with the plain one.

**The log.** `tests/run-tests.sh` printed only the verdict for a peer run
that passed, so the nightly could not say what it had skipped. It now prints
the skips under the verdict, as it already did for `h1fuzz`. `run-tests.sh
--peers --filter peers` on Linux and `--wsl --filter peers` on Windows both
read:

```
  PASS  peers          interop (peers): 65/65 checks passed
      ~ java/trailers (java.net.http does not expose the trailer section)
      ~ node/redirect (node:http follows no redirects; the 302 itself is checked instead)
      ~ python/trailers (http.client does not expose the trailer section)
```

With the runner on 25.0.5 the next nightly should read 65/65 too, with Java's
fourth check under its pinned name. That is a prediction, and the nightly will
show whether it holds.

## 2026-11-03 — The shape check's first catch, and what `TWO` does not say

The nightly of 2026-11-02
([41438513358](https://github.com/Vanaheimr/HTTP1ConformanceTests/actions/runs/41438513358))
was the first to compare a framing row's shape, and it failed one job on it:

```
✗ framing/caddy — 12 of 38 read differently
    1 not in tests/proxy-known.txt
framing	caddy	chunk-ext-quoted-crlf	direct=REJECT chain=TWO     (recorded: chain=ONE)
```

Nothing in this repository had changed. `caddy:2-alpine` had: the nightly
pulls it fresh, and it now resolves to Caddy 2.11.7 built with Go 1.26.8, an
image from 2026-10-21. The row was recorded against 2.11.4 built with Go
1.26.3. Measured both ways on the same checkout, with the old image kept under
a tag of its own:

| `caddy:2-alpine` | `tests/proxy.sh --only caddy` |
|---|---|
| 2.11.4, Go 1.26.3 | 8/8, every difference recorded |
| 2.11.7, Go 1.26.8 | 7/8, `chunk-ext-quoted-crlf` `ONE` → `TWO` |

When it began is not knowable from the nightly logs: until 05f225b the match
ignored the shape, and a row that matched printed nothing.

**What `TWO` was.** The probe is `5;x="a\r\nb"\r\nhello\r\n0\r\n\r\n` with a
hidden request after it, a CRLF inside a quoted chunk extension. The kept
`obs-caddy` has the answers:

```
OBS	chunk-ext-quoted-crlf	TWO	502,400	closed
OBS	chunk-trailer-cl	TWO	200,418	open
```

Caddy reads `5;x="a` as the chunk line, the five bytes after it do not end in
CRLF, and it answers 502. 2.11.4 then closed. 2.11.7 reads what is left on the
connection as a request of its own and refuses it with 400. The hidden request
is not executed; one that is reads `200,418`, as `chunk-trailer-cl` does
through the same proxy. A shape counts responses and says nothing more. The
comment in `tests/proxy.sh` and the paragraph in
`docs/TestingAgainst_Proxies.md` both said that `ONE` turning into `TWO` meant
a chain had begun to execute the hidden request. That was written on
2026-11-01 as the reason for the check, and the first thing the check found
contradicts it. Both now say that a changed shape is a reason to read the
status codes, which a failed run keeps in its working directory.

Whether Caddy or Go made the change was not separated. The poison column
stayed clean with either image.

**The row** is `chain=TWO` now, and the header of `tests/proxy-known.txt`
records what each floating tag resolved to when it was measured. It had the
tags alone, though its own text says the version is the only thing that tells
"we got stricter" from "the proxy did". All five tags had moved since the
images here were pulled; the four besides Caddy changed no row:

| tag | resolved 2026-11-03 |
|---|---|
| `nginx:1.31-alpine` | nginx 1.31.8 |
| `haproxy:3.4-alpine` | HAProxy 3.4.7 |
| `caddy:2-alpine` | Caddy 2.11.7, Go 1.26.8 |
| `httpd:2.4-alpine` | Apache 2.4.69 |
| `envoyproxy/envoy:v1.39-latest` | Envoy 1.39.6 |

`tests/proxy.sh` against those five, before the change: 31/32, the Caddy row
the only difference, as in the nightly. After it: 32/32. With the row changed
and the old Caddy image tagged back: red, 7/8 for Caddy, the new row listed as
"differing differently". So the row holds the shape in both directions.

The peer prediction of 2026-11-01 held: the same nightly read
`interop (peers): 65/65` on Temurin 25.0.5, a JDK on which Java's trailers
check can only pass under its pinned name. The log has the verdict and the
skips, not the names of the checks that passed, so that last part is
inferred from the JDK and not read.

## 2026-11-03 — Hermod to `b8d24be3`: the regression selection names its fixtures

Twenty-eight merges past `b27d6483`, and one commit straight to master. One
merge is this repository's:
[Hermod#221](https://github.com/Vanaheimr/Hermod/pull/221), which rewrites the
regression selection in `Hermod/HTTP1/README.md` and changes no code. The rest
is Hermod's own, and none of it touches `Hermod/HTTP1`, `Hermod/HTTP` or
`Hermod/TCP`:

- SSH: fourteen merges, #193 to #220;
- HTTP/2: #195, #197, #200, #202, #217 and #222;
- HTTP/3: #194, #196, #208, and #213 for its tests under load;
- QUIC: #201;
- DNS: #209, #210 and `0f595ac4`.

Styx stays at `1262aa28`. It
has thirteen new commits, about COSE, `CBORJSON` and the command line's
history. Hermod uses none of the types they change: its WebAuthn code parses a
`COSE_Key` with `CBORValue` itself.

### The regression selection

Until #221 the selection was eleven `FullyQualifiedName~` names, the last
three added on 2026-09-24 for H-2. A fixture counted only once a name in that
filter matched it. So a finding whose tests went into a file already named
moved the figure, as H-10's and H-28's did, and one that brought a fixture
of its own did not. That happened to the four of 2026-09-26, then to H-11 and
H-23 (2026-10-03), H-36 (2026-10-29) and H-40 (2026-10-30). On 2026-09-26
this log called adding them "a one-line change upstream" and left it there.
Five weeks later 27 protocol fixtures were outside the filter, not four.

#221 names thirty-eight fixtures, grouped by concern. A fixture is in when its
tests drive the HTTP/1.x client or server over the wire, or test a field or
coding the stack writes or reads. The README lists what stays out and why:

- the URL, query, hostname and method models;
- the `HTTPAPI` and `HTTPExtAPI` layer and the static-file handlers;
- the `HTTPTestServer`;
- SSE and WebSockets, which have rows of their own;
- `HTTPClientLazyDNSClientTests` (H-27), which measures what a client costs,
  not what it sends;
- `HTTPSClientTests`, the one test under `Tests.HTTPS.`, so that the
  selection stays inside `Tests.HTTP.`.

Measured on one tree:

| filter | names | tests |
|---|---:|---:|
| before #221 | 11 | 381 |
| #221 | 38 | **782** |

The 401 between them equal the sum of the `[Test]` and `[TestCase]` counts in
the 27 files that were added. `FullyQualifiedName~` matches substrings, and
`HTTPClientTests` already reaches four other classes. So the check that
mattered was that no new name reaches into a class it was not meant for, and
none does.

### Measured against `b8d24be3` and `1262aa28`

Each row on its own, one after the other. The whole set ran twice. The first
time was on #221's head before the merge, which is `e0a9413e` plus the README,
while waiting for it. By the time #221 was merged, #220 and `0f595ac4` had gone
in ahead of it and #222 after it, with SSH, DNS and HTTP/2 changes. So the
first set measured a tree that no commit on master has, and the pin's figures
come from the second run.

| | before | now |
|---|---:|---:|
| the filter CI gates on | 1329 | **1329** |
| `Tests.HTTP.` | 1328 | **1328** |
| the protocol regression selection | 381 | **782** |
| `Tests.HTTP.WebSockets` | 161 | **161** |
| HTTP/2, HTTP/3, WebSocket, TCP, Timers, Warden, DNS, SMTP | 2392 | **2465** |
| gate, cleartext | 9/9, 334/334 | 9/9, **334/334** |
| gate, `--tls` | 9/9, 340/340 | 9/9, **340/340** |
| gate, `--wsl` | 12/12, 536/536 | 12/12, **536/536** |
| reference peers, inside `--wsl` | 65/65 | **65/65** |

The first run gave the same figure in every row but one: the neighbours read
2464 there. #222 adds the 2465th, an HTTP/2 test. The 73 more are 32 for
HTTP/2, 25 for HTTP/3 and 16 for DNS. Of HTTP/3's 25, 21 are attributes. Four
tests in `WebTransportReleaseTests` take a `[Values] Closer` and run twice.
SSH's 110 new tests and QUIC's 10 are outside every filter here.

The proxies, Autobahn in both directions and the Debian clone were not run
again for this pin. Nothing they reach changed: no file under `Hermod/HTTP1`,
`Hermod/HTTP`, `Hermod/TCP` or the WebSocket code. The nightly runs all of
them against the new pin, and its proxies job is also the first check of
f605365's Caddy row against Caddy 2.11.7.

## 2026-11-19 — Sixteen red nightlies, and Caddy back to `ONE`

The nightly has been red every night since 2026-11-03, sixteen runs up to
[44301650948](https://github.com/Vanaheimr/HTTP1ConformanceTests/actions/runs/44301650948).
It failed for three reasons, none of them in the HTTP/1.x code:

| job | red | why |
|---|---|---|
| `proxies` | every night from 2026-11-05 | Caddy's `chunk-ext-quoted-crlf` read `chain=ONE` against the recorded `TWO` |
| `against-hermod-master` | every night from 2026-11-11 | Hermod `62704cc1` and Styx `2874a327` moved every project to `net11.0`. The job installs the SDK 10.0.x and stops at `NETSDK1045` |
| `autobahn`, `autobahn-client` | 2026-11-03 (client), 2026-11-04 and 2026-11-06 (server) | the kernel OOM-killed `wstest`, the suite itself, at about 15 GB resident. The demo was not killed. The diagnostics added on 2026-11-01 reported exactly that |

This entry is about the first row. The second needs this repository on
.NET 11 and is the next entry. The third is still open.

**Caddy.** The official image for Caddy 2.11.8 was published on 2026-11-04
at 17:51 UTC, after that day's nightly, and 2.11.9 followed the next day.
From 2.11.8 on, its release notes say, the release builds use Go 1.27.
`caddy:2-alpine` is now 2.11.9 built with go1.27.3. With that image the kept
`obs-caddy` reads:

```
OBS	chunk-ext-quoted-crlf	ONE	502	closed
```

That is a `502` followed by a close, as 2.11.4 with go1.26.3 behaved. The
`502,400` of 2026-11-03 was 2.11.7 with go1.26.8 and no other build. The row
is `chain=ONE` again.

**HAProxy.** The same run printed `framing haproxy cl-dup-diff` as no longer
differing. HAProxy 3.4.8 came out on 2026-11-18. It now refuses two
`Content-Length` fields that disagree, as the direct run does, where 3.4.7 sent
no answer at all. The row is deleted. A row that stops differing only prints;
it does not fail the run.

The four other tags moved too. The header of `tests/proxy-known.txt` lists
them as of today:

| tag | resolved 2026-11-19 |
|---|---|
| `nginx:1.31-alpine` | nginx 1.31.9 |
| `haproxy:3.4-alpine` | HAProxy 3.4.8 |
| `caddy:2-alpine` | Caddy 2.11.9, Go 1.27.3 |
| `httpd:2.4-alpine` | Apache 2.4.71 |
| `envoyproxy/envoy:v1.39-latest` | Envoy 1.39.6 |

Two runs of `tests/proxy.sh` against these images. Before the change: 7/8 for
Caddy, with the row listed as "differing differently". After it: 32/32.

## 2026-11-19 — .NET 11, and Hermod to `5dfbd920`

On 2026-11-11 Hermod (`62704cc1`) and Styx (`2874a327`) moved every project
to `net11.0`. From that night on the nightly's `against-hermod-master` job
stopped at `NETSDK1045`. Raising the job's SDK alone would not have fixed it:
a `net10.0` project cannot reference a `net11.0` one, and the demo host and all
of `tests/` were `net10.0`. This repository follows the move now, and so does
any further pin. HTTP3ConformanceTests made the same move the same day
(`b6ab0d3`).

- `net10.0` → `net11.0` in the demo, the thirteen projects under `tests/` and
  `tests/http-garden/app`;
- `dotnet-version: '11.0.x'` at all eleven `setup-dotnet` steps in `ci.yml`
  and `nightly.yml`;
- `bin/Debug/net11.0` in the eight scripts that start a build product;
- `DOTNET_CHANNEL=11.0` in the HTTP Garden image;
- README, CLAUDE.md: .NET 11.

The old `bin/Debug/net10.0` directories were deleted before measuring, so that
a path left behind would find nothing rather than last week's binary.

**The pins.** Hermod `b8d24be3` → `5dfbd920`, 121 commits; Styx `1262aa28` →
`a6b9f9fb`, 29. Unlike the last bump, this one reaches the stack:

- **WebSockets:** a connection that closes now waits for the peer's close
  frame, so what it sent before its own is no longer lost to a reset (#249,
  `f48f6b0d`, `7162f145`). The same client and server also open WebSockets
  over HTTP/2 (RFC 8441) and HTTP/3 (RFC 9220). One-time passwords (TOTP)
  can be bound to the connection.
- **TCP:** neither end holds writes back for Nagle's algorithm any more
  (`19db5cad`). A message with a body cost 40 ms on Linux.
- **TLS:** a second stack beside `SslStream` for raw public keys
  (RFC 7250), chosen per connection, in `TCPConnection` and `ATLSClient`.
- `AHTTPClient`, and `WWWAuthenticate` for one-time passwords.
- **DNS:** a referral is no longer cached as a NODATA answer (`f5f7640d`).
  `HTTPClient` resolves through `DNSClient`, which is why the bump was
  measured again on `5dfbd920` rather than on `4b8be28a`, where it began.

Styx moves with it: Hermod master builds against Styx master, both on
`net11.0`.

### Measured against `5dfbd920` and `a6b9f9fb`

| | before | now |
|---|---:|---:|
| the filter CI gates on | 1329 | **1409** |
| `Tests.HTTP.` | 1328 | **1408** |
| the protocol regression selection | 782 | **786** |
| `Tests.HTTP.WebSockets` | 161 | **234** |
| HTTP/2, HTTP/3, WebSocket, TCP, Timers, Warden, DNS, SMTP | 2465 | **2735** |
| gate, cleartext | 9/9, 334/334 | 9/9, **334/334** |
| gate, `--tls` | 9/9, 340/340 | 9/9, **340/340** |
| gate, `--tls`, Debian 13 in a Linux-built clone | 9/9, 341/341 | 9/9, **341/341** |
| gate, `--wsl` | 12/12, 536/536 | 12/12, **536/536** |
| proxies, in the clone | 32/32 | **32/32** |
| Autobahn, server, in the clone | 481/517 + 36 declined | **481/517** + 36 declined, 0 hard |
| Autobahn, client, in the clone | 445/517 + 72 declined | **445/517** + 72 declined, 0 hard |

`Tests.HTTP.`'s 80 more:

- 73 WebSocket tests: the close handshake, and WebSockets over HTTP/2 and
  HTTP/3;
- `NagleTests`' 4;
- `CaseInsensitiveIdTests`' 1;
- 2 more in fixtures that already existed.

The neighbours' 270 are mostly DNS: 252 by attribute count on `4b8be28a`,
and `f5f7640d`'s one more. Autobahn did not
notice the new close handshake; both directions read exactly as before.

`NagleTests` drives the HTTP/1.1 client and server over real sockets, which is
the selection's criterion. It arrived on 2026-11-18 without its name in the
filter, so on `4b8be28a` the selection still read 782. #221 was meant to stop
exactly that.
[Hermod#256](https://github.com/Vanaheimr/Hermod/pull/256) added the name, and
the 39 names select 786 — the selection's four more are `NagleTests`' four.

Everything in the table was first measured on `4b8be28a`, then #256 and
`f5f7640d` landed, and all of it was measured again on `5dfbd920`. The two runs
differ only in the selection (782 → 786) and the neighbours (2734 → 2735).

**The `--wsl` leg and the firewall.** The first `--wsl` run read 372/373 and
10/11. The peers saw the demo as unreachable, and the Debian curl was skipped
for the same reason. Windows Defender Firewall keys its inbound rule to the
executable's path. For `Demo\bin\Debug\net10.0\HTTP1.Demo.exe` it holds two
Allow rules. For the new `net11.0` path it had recorded two **Block** rules.
The cleartext and TLS legs stayed green because they never leave loopback.
The containers reach the demo the same way the WSL peers do, which is why
the proxies and Autobahn were measured in the Linux clone above. CLAUDE.md
and tests/README said no firewall rule was needed. That was true only while
one path had been allowed. Both now say what the rule is keyed to. With the
two rules switched to Allow, `--wsl` read 12/12 and 536/536, peers 65/65 and
the Debian curl 99/99 included.

## 2026-11-19 — The HTTP Garden and the benchmark on .NET 11

Two things had not yet run on .NET 11 after the move above: the HTTP Garden
image and `tests/h1bench`.

**The Garden.** `tests/http-garden.sh --build`, then `--contract`, against
Hermod `5dfbd920` and Styx `a6b9f9fb`. The image installs .NET 11.0.0 from
`DOTNET_CHANNEL=11.0`, the app's runtimeconfig names `net11.0`, and both
contract checks pass: the target starts and answers on `:80`, and it answers
the Garden's parse-tree contract. The targets were stopped afterwards.

**The benchmark.** Two full runs and a series of `connect control` runs, all
in Release, recorded in A9 of PLAN.md beside September's table. The
throughput rows are within a run's noise of September's. The control is not:
`HttpClient` → Hermod 0.296 ms p50 against `HttpClient` → Kestrel 0.244 ms, the
median of seven runs, where September read 0.240 against 0.252. Kestrel was
ahead in eleven of twelve runs at this pin.

Before writing that down as a regression, the old pin was measured the same
evening: `b8d24be3` from a worktree, on .NET 10.0.15. Kestrel was ahead in
three runs of four there too, and Hermod by 0.003 ms in the fourth. So the
order did not turn with the runtime or with the 121 commits. September's
order simply did not reproduce on this machine. The same build of the old pin
on .NET 11 failed at restore and was not pursued, because the .NET 10 run had
already answered the question. PLAN.md, tests/README and CLAUDE.md quote both
orders now, with dates, instead of "marginally faster".

## 2026-11-19 — Autobahn's memory: not PyPy's heap, and not yet explained

The third cause of the red November, still open in the entry above. Three
nights lost an Autobahn leg to the kernel's OOM killer, and the logs saved
from them before the runs were deleted say:

| night | leg | killed in | `wstest` resident | demo host |
|---|---|---|---|---|
| 2026-11-03 | client | 13.2.17 | 14 516 MiB | — |
| 2026-11-04 | server | 13.4.13 | 15 132 MiB | 31 MiB |
| 2026-11-06 | server | 13.4.13 | 15 147 MiB | 30 MiB |

All three are `CONSTRAINT_NONE … global_oom`: the runner ran out, and `wstest`
held almost all of it. Locally a whole run peaks at about 3 600 MiB.

**A curve, locally.** Sampled every second with the case it is on, in the
Linux-built clone: up to 241 MiB through 9.x, then 400 to 2 417 MiB within
12.1, 2 856 MiB by the end of 12.x, 3 607 MiB in 13.6. It never went down.

**Not PyPy's heap.** `wstest` runs on PyPy 2.7.18, and its source shows the
compression cases sending one message, waiting for its echo, and switching the
wirelog off, so there is no unbounded queue in the suite. PyPy honours
`PYPY_GC_MAX`: at 100 MB a test allocation raised `MemoryError` at 107 MiB. A
whole server run with `PYPY_GC_MAX=1GB` peaked at 3 594 MiB, 481/517, against
3 607 MiB without. Most of the memory is outside the GC heap.

**glibc, partly.** 12.1 alone, 18/18 each time:

| variant | peak |
|---|---:|
| unchanged | 1 749 MiB |
| `MALLOC_MMAP_THRESHOLD_=65536` | 1 068 MiB |
| the same, with `PYPY_GC_MAX=512MB` | 1 190 MiB |
| `MALLOC_MMAP_THRESHOLD_=16384` | 941 MiB |
| 64 KiB threshold, `MALLOC_TRIM_THRESHOLD_=131072` | 1 029 MiB |
| 16 KiB threshold, trim, `PYPY_GC_MAX=512MB` | 1 128 MiB |

A fixed threshold also let the memory go down between cases. Whole runs:

| | server | client |
|---|---:|---:|
| unchanged | 3 607 and 3 692 MiB | 3 551 MiB |
| 64 KiB threshold | 3 463 MiB | 2 846 MiB |

Lower by about 5 % on the server and 20 % on the client, one run each, and
nowhere near the factor of four between this machine and the runner. It was
left out, so that the first curves from the runner show the suite as it was
on the nights it died. It is the first thing to try once they are in.
Splitting the run into several `wstest` processes, the other idea, would not
help much: one compression section climbs to about 3 000 MiB on its own.

**What changed.** Both drivers now sample the suite's container every five
seconds with the case it is on, keep the samples as `wstest-memory.tsv` in the
report directory, which the nightly already uploads, and print a peak per
section at the end of every run, green or red. Why the runner reaches four
times what this machine does is the question, and the next red night will have
a curve beside its OOM report. With the sampler and nothing else, in the
Linux-built clone: the server 481/517, peak 3 692 MiB over 82 samples, and
the client 445/517, peak 3 551 MiB over 73.

The first run with the sampler went red here: a literal newline inside an
`awk` string, put there by the script that wrote the patch, and under
`set -e` the failing summary ended the server driver with exit 2 before it
read the report. The summary now reports its own failure and returns, tested
by pointing `awk` at a program file that does not exist under
`set -euo pipefail`. TestingAgainst_Autobahn.md said "Python heap" since
2026-11-01; it now says what was measured.

## 2026-11-20 — The client answers a 401 and follows a redirect, and Hermod to `b83e7d41`

H-38's first half and a finding it turned up, both fixed upstream and pinned:
41 commits from `5dfbd920`, most of them SMTP.

**H-38, challenges and redirects ([Hermod#265](https://github.com/Vanaheimr/Hermod/pull/265)).**
The HTTP/2 client could already answer a `401` and follow a `3xx`, and the
HTTP/1.x client could do neither. The classes for both sat in `HTTP2/Core`,
the shape H-3, H-7, H-11, H-13 and H-36 had before:
`HTTPClientAuthenticator`, `HTTPClientCredentials` and `HTTPRedirect` moved
to `Hermod/HTTP/`, with only their namespace changed.

- `AHTTPClient.Credentials` answers a `401` once, with the strongest scheme
  offered: Digest, then Bearer, Token, Basic.
- `AHTTPClient.MaxRedirects` follows a `3xx` on the client's own origin.
- Both are off by default.

Three decisions are worth more than the feature:

- **Each hop starts from the request that was redirected.** It does not start
  from the request that answered a challenge, because Digest signs the
  request-target, and an `Authorization` field for `/a` is wrong for `/b`. A
  test with two Digest-protected paths pins this: built from the answered
  request, the second hop carries the wrong credential and comes back `401`.
- **A response whose body is still a stream is handed back.** The first
  version read a leftover redirect body before the next hop, and its test
  passed with the reading removed. Moving the body into a later TCP segment
  did not change that. The client reads every body before it returns except
  an event stream's, so there was never anything to drain, and draining the
  one body it does leave would wait for good. A `3xx` or `401` whose body is an
  event stream now comes back as it is, and two cases pin that.
- **Downloads that resume are the second half, still open.** They need a
  partial body to resume from. This client has none to offer until it has a
  streaming path for bodies with a `Content-Length`.

25 tests in two fixtures, both named in the regression selection. Eight
mutations each turn at least one of them red. The commit message says nine:
the ninth was the drain, which is no longer in the code, and amending a pushed
commit was not an option.

**H-41, `Content-Length: 0` on a `GET` ([Hermod#266](https://github.com/Vanaheimr/Hermod/pull/266)).**
Found writing the redirect tests. A `GET` the client had not rewritten arrived
with the field, and one it had rewritten from a `POST` did not. Measured
against a raw listener, all five of `GET`, `HEAD`, `DELETE`, `OPTIONS` and
`POST` without content said `Content-Length: 0`. RFC 9110 §8.6 has a user
agent send the field when the method defines a meaning for content, and not
send it when the request has no content and the method anticipates none. The
cause was `AHTTPPDUBuilder.Content`, which writes `0` for `null`. The request
builder now drops it for `GET`, `HEAD`, `DELETE`, `CONNECT`, `OPTIONS` and
`TRACE`. Responses keep theirs on purpose, see `46d38b38` above. The two
mutations go red from opposite sides: without the fix, the five methods
without content fail; with the field dropped for every method, `POST`, `PUT`
and `PATCH` fail.

**The selection's count needed a third PR.** #265 wrote 811 into
`HTTP1/README.md`, the 786 and its own 25. #266 merged sixteen seconds later
with eight cases in a fixture already named. Measured on the merged
`7d821a1c`, the selection is **819**, and [Hermod#267](https://github.com/Vanaheimr/Hermod/pull/267)
says so. `b83e7d41` differs from the tree measured only in that file.

**This repository's own README printed a stale filter.** Under "The
Hermod-side regression suites" it gave five names, while the table above it
counted thirty-nine. It now prints the forty-one, copied from
`HTTP1/README.md`.

| | `5dfbd920` | `b83e7d41` |
|---|---:|---:|
| `Tests.HTTP.` | 1408 | **1444** |
| ↳ regression selection | 786 | **819** |
| ↳ WebSockets | 234 | **237** |
| CI's filter, `+ Tests.HTTPS.` | 1409 | **1445** |
| the neighbours (HTTP/2, HTTP/3, WebSocket, TCP, Timers, Warden, DNS, SMTP) | 2735 | **2863** |
| gate, cleartext / TLS / `--wsl` | 334 / 340 / 536 | **334 / 340 / 536** |
| Linux-built clone: TLS, proxies | 341, 32/32 | **341, 32/32** |
| Autobahn server / client | 481 / 445 | **481 / 445** |

The 36 more under `Tests.HTTP.` are H-38's 25, H-41's 8, and 3 WebSocket
tests net: `2c8a5d72` routes several WebSocket servers on one port by
subprotocol, adds six tests in `WebSocketRoutedBySubprotocolTests` and removes
three from `WebSocketOverHTTP3Tests`. Since that commit changes the WebSocket
server, both Autobahn directions ran again rather than being carried over.
They held their floors with no hard failures. The suite's own peak was
3 944 MiB on the server side, against 3 607 and 3 692 MiB in the two runs of
2026-11-19, and 3 518 MiB on the client side. The new memory line in both
drivers printed that with no extra step.

## 2026-11-20 — The client resumes a download, and Hermod to `62eae97e`

H-38's second half, fixed upstream and pinned. The pin is three commits from
`b83e7d41`: #268's one, and two in `ATCPClient` that came from elsewhere.

**H-38, downloads that resume ([Hermod#268](https://github.com/Vanaheimr/Hermod/pull/268)).**
The first half left this open because the client had no partial body to
resume from. It read every body except an event stream's into memory before
returning, and its retry loop answered a body that broke off by sending the
whole request again. `AHTTPClient.DownloadAsync` gives the body a sink: what
arrives goes to the destination as it arrives, and a body that breaks off
leaves what was written there.

- The rest is asked for with `Range: bytes=n-` and `If-Range`, guarded by a
  strong entity-tag or else `Last-Modified`. RFC 9110 §13.1.5 does not let a
  weak one guard it. With neither, a break is reported, not retried.
- A `200`, or a `206` that starts anywhere else, starts the destination over.
- A `416` whose `Content-Range` says `*/n`, with `n` what is already written,
  finishes it.
- The request asks for `identity`, so the octets written are the
  representation's own. With `VerifyDigests` the pieces are checked together
  against `Repr-Digest` at the end.
- The result is an `HTTPDownloadResult`, never an exception: what was written,
  how many attempts, resumes and restarts, and why it stopped if it did.

`HTTPContentRange` and `HTTPValidators` moved from `HTTP2/Core` to
`Hermod/HTTP/`, the same move the first half made for its two classes.

**A defect found on the way.** The chunked download test wrote nothing.
`ChunkedTransferEncodingStream` read on until the caller's buffer was full,
and when the connection ended inside a chunk, the exception took the octets
already in that buffer with it. A read now returns as soon as it has data,
which is what `Stream.Read` promises. The same stream reads chunked request
bodies on the server, so this pin is the first in a while whose change
reaches the server's framing: the gates, the proxy chains and the
Linux-built clone below all ran on it. `ChunkedFramingTests` has two cases
more, one synchronous and one asynchronous.

14 tests, twelve mutations each turning one or more of them red. The full
Hermod suite before the PR: 6275 passed, 6 skipped, 1 failed. The failure was
`MulticastDNSBrowser_Tests.QueryLoop_SendsAnInitialPTRQuery_AndRepeatsItWithADoublingInterval`,
a timing test that passed five runs out of five on its own.

**What else the pin carries.** `cc67b89e` and `76642b20` make `ATCPClient`
try every address it resolved, the preferred family first and the families
interleaved, with RFC 8305's 250 ms Connection Attempt Delay before the next
attempt. Before them it dialled one address and gave up when that failed.
That is the connect under `HTTPClient`, but its four tests are in
`Tests.TCP`, which CI's filter does not reach, as with H-27. They show in the
neighbours' row, not in ours.

| | `b83e7d41` | `62eae97e` |
|---|---:|---:|
| `Tests.HTTP.` | 1444 | **1458** |
| ↳ regression selection | 819 | **833** |
| ↳ WebSockets | 237 | **237** |
| CI's filter, `+ Tests.HTTPS.` | 1445 | **1459** |
| the neighbours (HTTP/2, HTTP/3, WebSocket, TCP, Timers, Warden, DNS, SMTP) | 2863 | **2867** |
| gate, cleartext / TLS / `--wsl` | 334 / 340 / 536 | **334 / 340 / 536** |
| Linux-built clone: TLS, proxies | 341, 32/32 | **341, 32/32** |
| Autobahn server / client | 481 / 445 | **481 / 445** |

Neither change touches WebSockets, and both Autobahn directions ran anyway
and held their floors with no hard failures. The suite peaked at 3 634 MiB
on the server side and 3 525 MiB on the client side, both within the range
of the runs before.

H-38 is done. Track B is 39 of 41, and the two left are H-5 and H-37.

## 2026-11-20 — RFC 9110's core mechanics on HTTP/1.x, and Hermod to `832a32cc`

H-37, fixed upstream and pinned. Apart from #275's two commits, the pin is
SMTP and OpenPGP.

**H-37 ([Hermod#275](https://github.com/Vanaheimr/Hermod/pull/275)).** The
finding was a question rather than a defect. HTTP/2 had negotiation,
preconditions, ranges and `QUERY` as a library layer, `HTTPSemantics.Wrap`.
HTTP/1.x left all of it to each handler. The stack had made one design
decision twice, in opposite directions, and the answer was to make it once.
The layer is now opt-in on both versions:

- `HTTPResourceSemantics` in `Hermod/HTTP/` is the version-neutral core.
  `Answer(...)` takes a method, a target, header fields and content, and
  returns header fields and content.
- It is `HTTPSemantics`' code with the HTTP/2 request handler taken off it,
  and no rule changed: the diff of that file, comments aside, is the
  lambda that became `Answer` and the overload that became `Variants`.
- The first commit is a pure move, so `git log --follow` reaches the code's
  history.
- `HTTP2.HTTPSemantics.Wrap` keeps both signatures, and the HTTP/2 tests
  run unchanged.
- `HTTPResourceHandlers` adapts it to HTTP/1.x, and `httpAPI.AddResource(…)`
  registers it.

Three things the adapter had to get right, each with a test that goes red
without it:

- **Field names go in lower case**, as HTTP/2 delivers them. Without that, a
  precondition spelled as a client spells it is silently not evaluated. That
  mutation turned 12 of the 47 tests red.
- **A `HEAD` reaches the layer as a `HEAD`**, not as the `GET` it was routed
  to. RFC 9110 §14.2 defines `Range` for `GET` alone.
- **`Content-Type` goes out verbatim.** The typed `HTTPContentType` keeps a
  charset and nothing else. A first test with a multipart boundary did not
  tell the two apart, because the typed parser fails on that boundary and the
  code falls back to the raw value anyway. A JSON-LD `profile` does.

Eleven mutations were tried, and ten went red. The eleventh joined a field
sent on two lines from only its first line. That cannot be seen from the wire:
the server's parser joins list fields itself and refuses other repeats. The
code comment says so instead of a test pretending otherwise.

**The demo's `/files/resource.txt` is the library's now.** It was the demo's
own `ServeResource`, which knew `If-None-Match`, `If-Modified-Since` and a
single range. So until today, `h1semantics` measured the demo there, and said
so in its header. The route is registered with `AddResource` now. To check
that the harness can tell, `If-None-Match` was disabled in the core: it read
72/75. `/files/greeting` still negotiates in its own handler.

The route answers differently in three places:

- an unknown range unit is ignored with a `200` rather than refused with a
  `416` (RFC 9110 §14.2);
- a `416` carries the `ETag`;
- several ranges are one `multipart/byteranges` body.

None of the gates, the peers or the five proxy chains noticed any of these as
a difference: `h1semantics` accepts either answer to `items=0-4`, and
`tests/proxy-known.txt` needed no new line.

| | `62eae97e` | `832a32cc` |
|---|---:|---:|
| `Tests.HTTP.` | 1458 | **1505** |
| ↳ regression selection | 833 | **880** |
| ↳ WebSockets | 237 | **237** |
| CI's filter, `+ Tests.HTTPS.` | 1459 | **1506** |
| the neighbours (HTTP/2, HTTP/3, WebSocket, TCP, Timers, Warden, DNS, SMTP) | 2867 | **3004** |
| gate, cleartext / TLS / `--wsl` | 334 / 340 / 536 | **334 / 340 / 536** |
| Linux-built clone: TLS, proxies | 341, 32/32 | **341, 32/32** |
| Autobahn server / client | 481 / 445 | **481 / 445** |

The 47 are `HTTPResourceSemanticsTests`, which joins the regression
selection as its forty-third name. The neighbours' 137 more are SMTP's. The
full Hermod suite before the PR: 6464 passed, 6 skipped, none failed.

Left open, deliberately:

- `HTTPStandardHandlers`' static files send no `ETag` or `Last-Modified`, and
  `SinglePageAppHandler` has an `If-None-Match` of its own. Routing them
  through the layer changes what static files answer, so it needs a change of
  its own.

Track B is 40 of 41. H-5, the client-side cache, is the one left.

## 2026-11-20 — H-42 and H-43 filed

Two findings that H-37 brought up, filed rather than fixed, at the user's
request. Neither changes a count yet.

**H-42, the absolute-form.** H-37's adapter had a case sending
`GET http://host/path`, and the server refused it with `400` before the
handler saw it. The refusal was written down as deliberate in three places:
`HTTPRequest.cs`, the matrix row for RFC 9112 §2–3, and `h1syntax`, which
asserts the `400`. The reason given was that Hermod is not a proxy, and that
accepting the form invites smuggling past a front end. RFC 9112 §3.2.2 says
otherwise: *"A server MUST accept the absolute-form in requests"*. The same
section tells an origin server to ignore `Host` and use the authority of the
target, which closes the smuggling gap that the refusal was meant to close.
The matrix row says ❌ and names H-42 now. `h1syntax` keeps asserting today's
`400` until the fix is pinned, so that the gate measures what the stack does.

**H-43, validators for static files.** The handlers in
`HTTPStandardHandlers` serve files with no `ETag` and no `Last-Modified`.
So no request for a static file can get a `304`, and none can resume with
`If-Range`. `SinglePageAppHandler` has an `ETag` and answers `If-None-Match`,
but has no `If-Match`, no `Last-Modified` and no `Range`. The fix is to route
both through `HTTPResourceSemantics`. The catch is that the layer reads the
whole body into memory, while these handlers stream it.

Track B is 40 of 43.

## 2026-11-21 — The absolute-form is accepted, and Hermod to `6011efc6`

H-42 is fixed, merged as [Hermod#278](https://github.com/Vanaheimr/Hermod/pull/278)
and pinned.

RFC 9112 §3.2.2 says *"A server MUST accept the absolute-form in requests"*.
The server refused it with `400` instead. Both parse paths now accept an `http`
or `https` target, and the target's authority replaces the `Host` field, as
the same section requires. Routing, H-36's `421` check and the handler
therefore all see one origin. The path is held to the origin-form rules.
These are still `400`:

- an HTTP/1.1 request without `Host`;
- userinfo;
- an empty host;
- any other scheme.

An `https` target on a cleartext connection is a `421` (RFC 9110 §7.4),
unless `IsAuthorityServed` says otherwise.

`h1syntax` asserted the old `400`. It now asserts four things:

- the `200`;
- that the target's authority wins over a `Host` of `evil.example`;
- the `421` for an origin that no certificate covers;
- the `400` for userinfo.

The second check is the one that can tell "ignored" from "agreed with". Over
TLS, a `Host` of `evil.example` alone gets a `421`, so a `200` there means
the server asked the target and not the field.

| | `832a32cc` | `6011efc6` |
|---|---:|---:|
| `Tests.HTTP.` | 1505 | **1529** |
| ↳ regression selection | 880 | **904** |
| ↳ WebSockets | 237 | **237** |
| CI's filter, `+ Tests.HTTPS.` | 1506 | **1530** |
| the neighbours | 3004 | **3019** |
| gate, cleartext / TLS / `--wsl` | 334 / 340 / 536 | **337 / 343 / 539** |
| Linux-built clone: TLS, proxies | 341, 32/32 | **344, 32/32** |
| Autobahn server / client | 481 / 445 | **481 / 445** |

The 24 are `AbsoluteFormTests`' 19, which joins the selection as its
forty-fourth name, four in `MisdirectedRequestTests` and one in
`HTTPServerSocketRegressionTests`. The neighbours' 15 more are SMTP's. The
Autobahn suite peaked at 3 728 MiB, about what it reached on this machine
before.

Track B is 41 of 43. H-5 and H-43 are left.

## 2026-11-21 — Static files carry validators, and Hermod to `cc4bd449`

H-43 is fixed, merged as [Hermod#283](https://github.com/Vanaheimr/Hermod/pull/283)
and pinned.

The static-file handlers sent a `200` with neither `ETag` nor
`Last-Modified`, so no request for a static file could be answered `304` or
`206`. RFC 9110, Sections 8.8.2.1 and 8.8.3 say an origin server SHOULD send
both where it can determine them, and for a file it can. They now go through
`HTTPResourceSemantics`, the layer H-37 opened to HTTP/1.x:

- a file on disk is dated by its last write and tagged by that time and its
  length, as nginx does, so that no request hashes it;
- an embedded resource and a templated page are tagged by their content;
- up to `HTTPStandardHandlers.MaxBufferedFileSize` (16 MiB) a file is answered
  by the layer: `304`, `412`, `206` and `416`;
- a larger one is streamed as before, with its validators and the `304` and
  `412` of its preconditions, but no ranges;
- `SinglePageAppHandler` keeps choosing its coding and hands the layer that
  one representation, `Vary: Accept-Encoding` on every answer.

No harness here sees it: the demo maps no folder. `StaticFileValidatorsTests`
is the evidence, sixteen tests over raw sockets, and thirteen mutations of the
fix each turned some of them red.

| | `6011efc6` | `cc4bd449` |
|---|---:|---:|
| `Tests.HTTP.` | 1529 | **1545** |
| ↳ regression selection | 904 | **920** |
| ↳ WebSockets | 237 | **237** |
| CI's filter, `+ Tests.HTTPS.` | 1530 | **1546** |
| the neighbours | 3019 | **3117** |
| gate, cleartext / TLS / `--wsl` | 337 / 343 / 539 | **337 / 343 / 539** |
| Linux-built clone: TLS, proxies | 344, 32/32 | **344, 32/32** |
| Autobahn server / client | 481 / 445 | **481 / 445** |

The 16 are `StaticFileValidatorsTests`, which joins the selection as its
forty-fifth name. The neighbours' 98 more are SMTP's: SPF, DKIM and the
next hop. One of the 3117 failed in the full run and passed alone three times out of three:
`MulticastDNSBrowser_Tests.QueryLoop_SendsAnInitialPTRQuery_AndRepeatsItWithADoublingInterval`
asserts that the second gap between two queries is longer than the first, at
about 100 ms each, and under the load of three thousand tests the second came
out 6 ms shorter. DNS, not this repository's, and a timing assertion rather
than a defect. The Autobahn suite peaked at 3 577 MiB.

Track B is 42 of 43. H-5, the cache, is left.

## 2026-11-21 — The HTTP/1.x client has a cache, and Hermod to `862434cc`

H-5 is fixed, merged as [Hermod#286](https://github.com/Vanaheimr/Hermod/pull/286) and pinned. It was the last open finding of
Track B.

`AHTTPClient.Cache` takes an `HTTPClientCache`. It is null by default, and
private when set. It works like this:

- it stores responses to `GET`;
- it serves fresh ones with their `Age`;
- it revalidates stale ones, and keys variants by `Vary`;
- it honours `stale-while-revalidate`, `stale-if-error` and `immutable`;
- it invalidates a target when an unsafe request to it succeeds.

The rules are `HTTPCache`'s, which moved from `HTTP2/Core/` to
`HTTP/Caching/`. Moving the rules was the larger part of the work. They had
been HTTP/2's alone and had never been read against RFC 9111 line by line.
That reading found these deviations:

- a fresh `must-revalidate` response was revalidated anyway;
- a request's `max-age` was parsed and never read;
- `Expires: 0` was left to the heuristic, which could make it fresh, where
  §5.3 says it has expired;
- a validator alone made a response storable;
- a `206` was stored as the whole representation;
- a `304` overwrote the stored `Content-Length` and was applied whatever its
  entity tag;
- `Cache-Control` kept the last occurrence of a directive and read an invalid
  `max-age` as absent;
- `Vary` compared the first line of a field only.

The HTTP/2 client's own wiring had three more:

- `only-if-cached` revalidated with the origin;
- a `HEAD` was answered from a stored `GET`, since entries are keyed by path;
- a `304` for another entity tag was applied.

All of them are fixed for both versions.

`HTTPClientCacheTests` share one clock between the cache and the origin's
`Date`. A cache reads the gap between its clock and `Date` as apparent age
(§4.2.3). The first draft advanced only the cache's clock, and every response
would then have looked as old as the time skipped. Thirty-three mutations,
one per fix, each turned a test red. One of them did so only after a second
value went into the test: a `max-age` of 2^63 wraps to a negative number,
while the first value had wrapped to a large positive one that the cap of
2^31 had hidden.

No harness here uses the client's cache, and none reaches it from outside.
`cache-tests.fyi` tests a cache standing in front of its own origin, so
measuring this one needs a forwarding harness here first.

| | `cc4bd449` | `862434cc` |
|---|---:|---:|
| `Tests.HTTP.` | 1545 | **1588** |
| ↳ regression selection | 920 | **963** |
| ↳ WebSockets | 237 | **237** |
| CI's filter, `+ Tests.HTTPS.` | 1546 | **1589** |
| the neighbours | 3117 | **3219** |
| gate, cleartext / TLS / `--wsl` | 337 / 343 / 539 | **337 / 343 / 539** |
| Linux-built clone: TLS, proxies | 344, 32/32 | **344, 32/32** |
| Autobahn server / client | 481 / 445 | **481 / 445** |

The selection adds `HTTPCacheTests` and `HTTPClientCacheTests` as its
forty-sixth and forty-seventh names. The neighbours are 3219,
whose 102 more are SMTP's 99, from Hermod#282, #284 and #285, and the three new HTTP/2 `CachingClientTests`. All of them passed on the first run, the mDNS timing test included. The Autobahn suite peaked at 3 634 MiB.

Track B is 43 of 43.

## 2026-11-22 — cache-tests: Hermod's client cache, behind a proxy of its own

H-5 left one thing unmeasured: `cache-tests.fyi`. Its suite,
[cache-tests](https://github.com/http-tests/cache-tests), tests a cache the way
a CDN is tested. Its client talks to the cache as if it were the origin, its
own Node origin answers what gets through, and a cached response is one whose
`Server-Request-Count` says the origin never saw the request. A client
library's cache does not stand anywhere a client can talk to, so
`tests/cache-proxy/` puts it there: an `HTTPServer` whose every route forwards
through an `HTTPClient`, and every client shares one `HTTPClientCache`.

Three things about the plumbing came out of building it.

- **`AHTTPClient` sends one request at a time.** The suite runs 25 tests at
  once, some with the origin's answer paused for seconds, so each request rents
  an idle client or makes a new one. A cache keyed by `Host` does not mind how
  many clients share it.
- **`MaxNumberOfRetries: 0` sends nothing.** The proxy wanted no retries, since
  the suite reports a retry as a result of its own, and every request came back
  `ClientError` with "Giving up on this HTTP request … after 0 attempts: no
  reason was recorded". The loop runs `while (retry <= maxNumberOfRetries)`
  from 1: the parameter counts attempts. **H-48.**
- **npm 11 refuses `npm run cli --base=…`** with `EUNKNOWNCONFIG`, the form the
  suite's README gives. The driver sets `npm_config_base` and starts the CLI
  with node directly, and sets `npm_package_config_id` as well as
  `npm_config_id`, because the CLI reads the second when the first is empty.

### Reading the result

The CLI writes `true` or the failed assertion for each test, and counting the
`true`s would be wrong four ways. A failed optimal test is a missed
optimisation, a check is a yes or a no, and a test whose dependency failed says
nothing about itself. `tests/cache-proxy/classify.mjs` asks the suite's own
`determineTestResult`, the function cache-tests.fyi renders with:

| | pass | yes | no | fail | optional_fail | setup_fail | dependency_fail | untested |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| Hermod, shared | **270** | 89 | 33 | **6** | 26 | 7 | 44 | 5 |
| Hermod, private | 250 | 89 | 33 | 9 | 26 | 7 | 61 | 5 |
| no cache | 22 | 13 | 22 | 6 | 23 | 5 | 384 | 5 |

The suite's own results, recorded 2026-11-17 and classified the same way, have
13 to 37 required failures for nginx, Squid, ATS, httpd, Varnish, Caddy,
HAProxy and Fastly.

The two calibration runs are what make the first row mean anything. Without a
cache 22 tests pass, those asking a cache not to store or serve. As a private
cache, `cc-resp-private-shared`, `freshness-s-maxage-shared`,
`other-authorization` and the 17 that depend on them turn red, and nothing
else does. Three shared runs gave the same 480 results.

### The record

All 121 results that are not a pass or a yes are rows in
`tests/cache-tests-known.txt`, each with its cause: 24 H-45, 23 CDN-Cache-Control
(RFC 9213, a CDN's field), 37 checks, 14 by design (`Range`, qualified
`no-cache`, an unknown transfer coding, a `304` for another entity tag), 8
optional, 4 H-47, 4 for the proxy's missing interim responses, 5 browser-only,
and H-44 and H-46. Any result that differs from its row fails the run,
improvements included. Falsified before it was trusted: a row deleted, a pass
recorded as a fail and a row invented gave three reports and exit 1.

The first version of `--update` wrote no rows at all. With an empty record as
its first file, `NR == FNR` holds for the second file too, and every line went
to the branch meant for the record. It is `FILENAME == ARGV[1]` now.

### What it found

- **H-44.** `Age: 7200, 0` on one line reads as invalid, so as 0. RFC 9111 §5.1
  says to use the first member.
- **H-45.** A request with preconditions of its own goes past the cache, where
  §4.3.2 says to evaluate them against a fresh stored response. This is 24 of
  the rows.
- **H-46.** `max-age=4294967295` is capped at 2^31, and an `Age` of 2147483646
  makes it stale. §1.2.2 caps only what the cache cannot represent.
- **H-47.** A `HEAD` neither freshens nor updates the stored `GET` (§4.3.5).
- **H-48**, see above.
- **H-49.** The client refuses status `999` as an invalid status line. RFC 9110
  §15 says to read it as a `5xx`. The suite's origin answers `999` when it
  expected a conditional request, which happens here after a `304` for another
  entity tag. RFC 9111 §4.3.4 forbids that `304` to update anything, and the
  cache asks again.

Nightly from today, in a job of its own. The suite is pinned to `3942fbfe`
(2026-11-17).

## 2026-11-22 — H-44: of an `Age` list, the first member counts; Hermod to `d27b68b0`

The first of A12's findings is fixed, merged as [Hermod#291](https://github.com/Vanaheimr/Hermod/pull/291) and pinned.
`HTTPStoredResponse.AgeValue` read one field line `Age: 7200, 0` as invalid,
so as 0, and served a response two hours old as fresh. RFC 9111 §5.1 says a
cache SHOULD use the first member of a list. It now takes the first non-empty
member across all `Age` lines, in order, and an invalid first member still
makes the field invalid. The same value on two lines had been read correctly
all along, because the stored response keeps lines apart. That is why
`age-parse-suffix-twoline` passed and `age-parse-suffix` did not.

The class is shared with HTTP/2 and HTTP/3, so their caches have the fix too.
Two tests, one in `HTTPCacheTests` with eleven cases and one in
`HTTPClientCacheTests` replaying the suite's exchange. Both turned red against
the old getter. On the branch, before the merge, `tests/cache-tests.sh`
reported exactly one result away from the record, `age-parse-suffix` now
passing, which is the record doing its job in the direction it had not yet
been seen to. Its row is deleted.

**The pin broke the demo's build.** Between `862434cc` and `d27b68b0` Hermod
merged `86b8b083`, which makes `IPAddress` one value, IPv4 or IPv6, in place of
the interface `IIPAddress`, and has a port handed over as an `IPPort` from its
source on. `Demo/Program.cs` used both: `(IIPAddress) IPv4Address.Any` for
`--bind-any`, and a `UInt16` for the `Alt-Svc` port. The first measurement
therefore failed all three gate legs and the clone's TLS, proxy and Autobahn
server runs at "solution build failed", while the NUnit suites, cache-tests and
the Autobahn client, none of which builds the demo, were green. Two lines fixed
it. `--bind-any` still binds `0.0.0.0`, which the `--wsl` leg, the only one that
uses it, confirms. Everything was then measured again from the gates on.

| | `862434cc` | `d27b68b0` |
|---|---:|---:|
| `Tests.HTTP.` | 1588 | **1594** |
| ↳ regression selection | 963 | **965** |
| ↳ WebSockets | 237 | **237** |
| CI's filter, `+ Tests.HTTPS.` | 1589 | **1595** |
| the neighbours | 3219 | **3310** |
| gate, cleartext / TLS / `--wsl` | 337 / 343 / 539 | **337 / 343 / 539** |
| Linux-built clone: TLS, proxies | 344, 32/32 | **344, 32/32** |
| Autobahn server / client | 481 / 445 | **481 / 445** |
| cache-tests: pass / required fails / rows | 270 / 6 / 121 | **271 / 5 / 120** |

`Tests.HTTP.` gains H-44's two and four `URLHostTests` from `86b8b083`. The
neighbours are 3310, whose 91 more are SMTP's, from Hermod#287 to #290.
`6010317f`'s Modbus test is in no filter here. cache-tests gave the same 480
results on Windows and in the Linux-built clone. As a private cache it gives
251 and 8, one better than before as well, and without a cache it is
unchanged. The Autobahn suite peaked at 3 732 MiB against the server and
3 473 MiB against the client.

Track B is 44 of 49.

## 2026-11-22 — H-46: delta-seconds beyond 2^31 are what they say; Hermod to `810fdfbd`

The second of A12's findings is fixed, merged as [Hermod#292](https://github.com/Vanaheimr/Hermod/pull/292) and pinned. RFC 9111
§1.2.2 has a cache read a delta-seconds value too large to represent as 2^31
"or the greatest positive integer it can conveniently represent". Hermod took
2^31 for every value, the limit of 32-bit arithmetic, although the values
become `TimeSpan`s. So `max-age=4294967295` lasted 68 years, and a response
that arrived with `Age: 2147483646` was stale three seconds later. That is
`y2038-age-generated-across-int32-max`, a required test that failed at setup.

`HTTPCacheControl.MaxDeltaSeconds` is 2^38 now, some 8 700 years. It is not
higher, because the age and staleness arithmetic of §4.2.3 must not overflow
a `TimeSpan`. That arithmetic adds a response delay and a resident time, and it
subtracts a freshness lifetime. An `Expires` far before its `Date` can make
that lifetime as negative as `DateTimeOffset`'s whole range, under 2^39
seconds. `AgeValue` parses with the same `DeltaSeconds` as `Cache-Control` now.

There are three tests, each falsified by mutation. Two turned red with the cap
back at 2^31. The third, at 2^40, failed with an `OverflowException`. On the
branch, `tests/cache-tests.sh` reported exactly one result away from the record,
the y2038 test now passing. This pin needed nothing beyond its row: `810fdfbd`
is `d27b68b0` plus this one change, and the solution built at once.

| | `d27b68b0` | `810fdfbd` |
|---|---:|---:|
| `Tests.HTTP.` | 1594 | **1597** |
| ↳ regression selection | 965 | **968** |
| ↳ WebSockets | 237 | **237** |
| CI's filter, `+ Tests.HTTPS.` | 1595 | **1598** |
| the neighbours | 3310 | **3310** |
| gate, cleartext / TLS / `--wsl` | 337 / 343 / 539 | **337 / 343 / 539** |
| Linux-built clone: TLS, proxies | 344, 32/32 | **344, 32/32** |
| Autobahn server / client | 481 / 445 | **481 / 445** |
| cache-tests: pass / required fails / rows | 271 / 5 / 120 | **272 / 5 / 119** |

cache-tests gave the same 480 results on Windows and in the Linux-built clone.
As a private cache it gives 252 and 8, one more pass, and without a cache it
is unchanged. The Autobahn suite peaked at 3 666 MiB against the server and
3 464 MiB against the client.

Track B is 45 of 49.

## 2026-11-24 — H-47: a 200 to a HEAD updates the stored GET; Hermod to `c9f237f7`

The third of A12's findings is fixed, merged as [Hermod#296](https://github.com/Vanaheimr/Hermod/pull/296) and pinned. RFC 9111
§4.3.5 has a cache that receives a `200` to a `HEAD` update each stored `GET`
it could have chosen, where the validators and `Content-Length` received are
the stored ones, and consider it stale otherwise. Hermod's client cache passed
every `HEAD` through untouched, so a stored response neither became fresh
again nor learned new header fields that way.

`HTTPCache.UpdateFromHEAD` now updates the stored response's header section
as a `304` does, with the same §3.2 exceptions, and resets its freshness. A
`HEAD` whose `ETag`, `Last-Modified` or `Content-Length` differs sets
`ConsideredStale` instead: the stored response stays, and the next `GET`
revalidates it with its validators, `max-stale` still applying. Only a `200`
counts, and only one that the cache could store. The HTTP/2 cache shares the
logic and does the same. A body stored decoded has its `Content-Length`
rewritten to the decoded length, so a `HEAD` for it does not match and costs
one conditional request. Nothing is served wrong.

Seven tests, each falsified by mutation, six of them in fixtures the
selection names. On the branch, `tests/cache-tests.sh` reported exactly three
results away from the record: `head-200-freshness-update` and
`head-200-update` answer yes, and `head-410-update` is a setup failure now,
because §4.3.5 covers a `200` only. `head-200-retain` stays no. It expects the
`HEAD` response filled in from the stored `GET`, which no published cache
does. The rest of `c9f237f7` is SMTP: Hermod#293 to #295, #297 and #298. The
solution built at once.

| | `810fdfbd` | `c9f237f7` |
|---|---:|---:|
| `Tests.HTTP.` | 1597 | **1603** |
| ↳ regression selection | 968 | **974** |
| ↳ WebSockets | 237 | **237** |
| CI's filter, `+ Tests.HTTPS.` | 1598 | **1604** |
| the neighbours | 3310 | **3455** |
| gate, cleartext / TLS / `--wsl` | 337 / 343 / 539 | **337 / 343 / 539** |
| Linux-built clone: TLS, proxies | 344, 32/32 | **344, 32/32** |
| Autobahn server / client | 481 / 445 | **481 / 445** |
| cache-tests: pass / yes / required fails / rows | 272 / 89 / 5 / 119 | **272 / 91 / 5 / 117** |

The neighbours' 145 more are 144 SMTP tests and H-47's one in the HTTP/2
`CachingClientTests`. In the measurement's WebSocket run, two HTTP/3 tests
timed out after 15 s, `AClientWithoutACertificateIsOneWithoutOverHTTP3` and
`TheServerKnowsTheClientByTheCertificateItShowsOverHTTP3`. The same two passed
in the same measurement under the two wider filters, three times alone
afterwards, and in a second run of the whole WebSocket filter, 237 of 237. The
change touches no WebSocket code, so the 237 stands, with this written down.

cache-tests gave the same 480 results on Windows and in the Linux-built clone.
As a private cache it gives 252 pass and 91 yes, two more yes, and without a
cache it is unchanged. The Autobahn suite peaked at 3 976 MiB against the
server and 3 565 MiB against the client.

Track B is 46 of 49.

## 2026-11-24 — H-45: a cache answers a caller's own preconditions; Hermod to `81ab1c86`

The fourth of A12's findings is fixed, merged as [Hermod#300](https://github.com/Vanaheimr/Hermod/pull/300) and pinned, and with
it all four the suite found in the cache. RFC 9111 §4.3.2 has a cache that
can answer a request with a stored `200` evaluate the request's own
`If-None-Match` and `If-Modified-Since` against it. H-5 had sent such a
request past the cache on purpose, a client's caller seldom having validators
of its own. Behind `tests/cache-proxy/`, where the caller is another cache,
that was every revalidation.

`HTTPCache.IsNotModified` evaluates them against the `200` the same request
without them gets: `If-None-Match` first, `*` or a weakly equal entity-tag,
an `ETag` that is not an entity-tag by the grammar matching nothing;
otherwise one valid `If-Modified-Since` against `Last-Modified`, else `Date`,
else the time of receipt. A stored response that has to be revalidated first
is revalidated with the cache's own validators in place of the caller's.
`HTTPCache.NotModifiedHeaders` gives the `304` the fields RFC 9110 §15.4.5
lists. With nothing stored, the request goes to the origin as it is, and
`If-Match`, `If-Unmodified-Since`, `If-Range` and `Range` still go past. The
HTTP/2 cache does the same.

Seven tests, falsified by ten mutations, six of the tests in fixtures the
selection names. On the branch and at the pin alike, cache-tests reports 13
more passes and 3 more yeses, and 16 rows leave the record. Eight stay with
new reasons. Six `ETag` checks answer no on purpose, the tag being malformed.
`conditional-lm-fresh-no-lm` is by design, the stored `Date` being later than
the `If-Modified-Since`. `conditional-etag-strong-respond-obs-text` gets its
`304`, but an octet above 0x7F in the `ETag` reaches the suite as two. The
`200` passed through before it shows the same: the server reads a request
head as Latin-1 and writes a response head as UTF-8. That is the stack's
and not the cache's, and it is written down here, not yet a finding.

The rest of `81ab1c86` is Hermod#299, an HTTP/2 connection rejected for its
TLS 1.2 cipher suite now waiting for the client's preface before it closes,
and the WebSocket server asking the certificate selector for every QUIC
connection. That one moved the WebSocket filter by seven. The solution built
at once.

| | `c9f237f7` | `81ab1c86` |
|---|---:|---:|
| `Tests.HTTP.` | 1603 | **1616** |
| ↳ regression selection | 974 | **980** |
| ↳ WebSockets | 237 | **244** |
| CI's filter, `+ Tests.HTTPS.` | 1604 | **1617** |
| the neighbours | 3455 | **3458** |
| gate, cleartext / TLS / `--wsl` | 337 / 343 / 539 | **337 / 343 / 539** |
| Linux-built clone: TLS, proxies | 344, 32/32 | **344, 32/32** |
| Autobahn server / client | 481 / 445 | **481 / 445** |
| cache-tests: pass / yes / required fails / rows | 272 / 91 / 5 / 117 | **285 / 94 / 5 / 101** |

The neighbours' 3 more are H-45's one test in the HTTP/2 `CachingClientTests`
and Hermod#299's two `TLSCipherSuiteTests`. Every filter passed on the first
run this time, the two HTTP/3 WebSocket tests that timed out once at
`c9f237f7` included.

cache-tests gave the same 480 results on Windows and in the Linux-built clone.
As a private cache it gives 265 pass and 94 yes, exactly the 20 shared-cache
tests below the shared mode, and without a cache it is unchanged at 22. The
Autobahn suite peaked at 3 648 MiB against the server and 3 280 MiB against
the client.

Track B is 47 of 49. H-48 and H-49, the two left, are in the client around
the cache.

## 2026-11-24 — H-48: `MaxNumberOfRetries` counts retries; a flaky HTTP/3 test explained; Hermod to `0800bcc7`

H-48 is fixed, merged as [Hermod#306](https://github.com/Vanaheimr/Hermod/pull/306) and pinned. `AHTTPClient`'s loop made
`MaxNumberOfRetries` attempts, so `0` sent nothing at all and answered
"Giving up … after 0 attempts". Now it makes `1 + MaxNumberOfRetries`.
`ATCPClient.DefaultMaxNumberOfRetries` went from 3 to 2, so a client that
leaves it alone makes the same three attempts as before. `tests/cache-proxy/`,
which wants exactly one attempt, now passes `0` instead of `1`. Five tests run
against a server that drops every connection, and four mutations each turned
them red. The tests are in `HTTPClientProtocolRegressionTests`, which the
selection names.

Not fixed and not yet filed: the same loop retries every method, `POST`
included. RFC 9110 §9.2.2 says a client SHOULD NOT retry a non-idempotent
request automatically unless it knows the request to be safe to repeat.

Hermod's full suite, run before that PR, failed one test in
`WebSocketOverHTTP3Tests`, and it was a different one in every bad run. This
had nothing to do with H-48 and was fixed first, as [Hermod#307](https://github.com/Vanaheimr/Hermod/pull/307). 1 in 12 runs of
the fixture failed on master, 3 in 25 under load. A WebSocket server on
"localhost" listens for HTTP/3 on `127.0.0.1` and on `[::1]`. A port it could
not take on one of them was left out as if the machine did not have that
family, and the server then said `HTTP3Port` while listening on `[::1]` alone.
`netstat` showed what held `127.0.0.1`: another program on this machine,
holding the port on `0.0.0.0` to itself, which Windows answers with
WSAEACCES. The test client tries IPv4 first, sent its handshake to that
program, and timed out after five seconds. A port taken on one loopback
address is a taken port now, as `ATCPServer` already treats it over TCP. The
new test also found a race. `WhyNoHTTP3` was set to `null` at the start of
every HTTP/3 start, and the listener restarts HTTP/3 in its own time. A caller
that read it in between got `null` from a server without HTTP/3, in 17 of 25
runs of the fixture. It keeps its value now until HTTP/3 is taken. With both
fixes the fixture passed 25 of 25 runs under the same load, and the full suite
passed: 7097 tests, none failed.

The rest of `0800bcc7` is SMTP: Hermod#301 to #305 and #308. The solution
built at once.

| | `81ab1c86` | `0800bcc7` |
|---|---:|---:|
| `Tests.HTTP.` | 1616 | **1623** |
| ↳ regression selection | 980 | **985** |
| ↳ WebSockets | 244 | **246** |
| CI's filter, `+ Tests.HTTPS.` | 1617 | **1624** |
| the neighbours | 3458 | **3527** |
| gate, cleartext / TLS / `--wsl` | 337 / 343 / 539 | **337 / 343 / 539** |
| Linux-built clone: TLS, proxies | 344, 32/32 | **344, 32/32** |
| Autobahn server / client | 481 / 445 | **481 / 445** |
| cache-tests: pass / yes / required fails / rows | 285 / 94 / 5 / 101 | **285 / 94 / 5 / 101** |

The 69 more neighbours are SMTP's. Every filter passed on the first run.
cache-tests gave the same 480 results on Windows and in the Linux-built clone.
As a private cache it gives 265 pass and 94 yes, exactly the 20 shared-cache
tests below the shared mode, and without a cache 22 pass, both unchanged. The
Autobahn suite peaked at 3 573 MiB against the server and 3 630 MiB against
the client.

Track B is 48 of 49. H-49, the client refusing a status code above 599
instead of reading it as a `5xx`, is the one left.

## 2026-11-25 — H-49: a status code outside 100–599 is a server error; Hermod to `51bdc7d5`

H-49 is fixed, merged as
[Hermod#310](https://github.com/Vanaheimr/Hermod/pull/310) and pinned. RFC
9110 §15 calls a status code outside 100–599 invalid, and a client SHOULD
process the response as if it had a `5xx`. `AHTTPClient` refused the status
line instead: a `999` came back as the client's own `ClientError`, and the
connection was dropped with the body unread. It reads any three digits now.
The response is framed and read like any final one, the connection carries the
next request, and the code is kept. `HTTPStatusCode.IsInvalid` is new, and
`IsServerError` holds for an invalid code too. `000` alone is still refused:
code 0 is `ClientError`, the sentinel for "no response came", and a server's
`000` must not read as one. `HTTPCache.IsStorable` refuses an invalid code,
for both caches. Seven tests, all in fixtures the selection names; five
mutations, each turning them red. The old rejection test gained a check of the
reason: without it, its `000` case passed either way, since a `000` read as a
code is a `ClientError` as well.

cache-tests moved by one row, on purpose. `304-etag-update-response-ETag`
went from `setup_fail` to `retry`. Its `304` names another entity tag, so it
selects nothing (RFC 9111 §4.3.4), and the cache, whose caller sent no
conditions, asks again without them. The suite's origin answers that request
with `999`. That came back as a `502` until now, and reaches the suite now,
which sees the same request number twice and calls it a retry.
`tests/cache-tests-known.txt` gained `retry` among its results, and its last
`H-n` reason.

The rest of `51bdc7d5` is SMTP, Hermod#309. The solution built at once.

| | `0800bcc7` | `51bdc7d5` |
|---|---:|---:|
| `Tests.HTTP.` | 1623 | **1630** |
| ↳ regression selection | 985 | **992** |
| ↳ WebSockets | 246 | **246** |
| CI's filter, `+ Tests.HTTPS.` | 1624 | **1631** |
| the neighbours | 3527 | **3538** |
| gate, cleartext / TLS / `--wsl` | 337 / 343 / 539 | **337 / 343 / 539** |
| Linux-built clone: TLS, proxies | 344, 32/32 | **344, 32/32** |
| Autobahn server / client | 481 / 445 | **481 / 445** |
| cache-tests: pass / yes / required fails / rows | 285 / 94 / 5 / 101 | **285 / 94 / 5 / 101** |

The 11 more neighbours are SMTP's. Every filter passed but CI's, where one
test failed once:
`WebSocketShutdownTests.AClientWhoseAnswerWasOnItsWayIsToldAsWell` failed with
its client never getting onto the WebSocket, "Unable to connect to the remote
server". It passed in the `Tests.HTTP.` and WebSocket runs of the same
measurement. Of 70 runs of its fixture alone, one failed without a log that
names the test, and the last 40 passed. The test arrived on 2026-11-06, and
this is its first failure recorded here. It races a server's shutdown against
the `101` it is sending, and neither H-49 nor Hermod#309 touches either. Not
filed; written down so that a second failure is not taken for the first.

cache-tests gave the same 480 results on Windows and in the Linux-built clone.
As a private cache it gives 265 pass and 94 yes, and without a cache 22 pass,
both as before. With H-49's, one setup failure becomes a retry in each cache
mode, `304-etag-update-response-ETag`, and without a cache two become optional
failures, `cc-resp-no-cache-revalidate` and its `-fresh`: their origin answers
`999` to a request that should have been conditional, and that reaches the
suite now instead of a `502`. The Autobahn suite peaked at 3 701 MiB against
the server and 3 461 MiB against the client.

Track B is 49 of 49. Two questions came out of H-49 and are not filed. The
retry loop retries a `POST` like any other method, which RFC 9110 §9.2.2
advises against, as noted under H-48. And HTTP/3's `Http3MessageValidator`
still refuses a `:status` outside 100–599, where HTTP/2's client takes it;
that one is HTTP/3's, which this repository does not test.

## 2026-11-25 — H-50 filed: the client retries a `POST`

Noticed while fixing H-48 and set aside then: `AHTTPClient`'s retry loop does
not look at the method. Measured at `51bdc7d5` with a probe outside both
repositories: a server that reads each request in full, body included, and
closes the connection without a response. With the default
`MaxNumberOfRetries` of 2, a `POST` arrived three times, and a `PUT` three
times; with `0`, once each. Each ended in the client's own `ClientError`.

RFC 9110 §9.2.2 has two client requirements here, both SHOULD NOT. A client
SHOULD NOT automatically retry a request with a non-idempotent method, unless
it knows the request to be idempotent or can detect that it was never
applied. And it SHOULD NOT automatically retry a failed automatic retry,
whatever the method, which the third attempt of the default does. RFC 9112
§9.3.1 adds no requirement of its own and refers to §9.2.2. A proxy MUST NOT
retry a non-idempotent request; `tests/cache-proxy/` passes `0`, so it never
did.

The fix has a model to ask, `HTTPMethod.IsIdempotent`, and one distinction to
keep: an attempt whose connection never opened sent nothing, and trying it
again is what "some means to detect that the original request was never
applied" allows. Filed as H-50 in `PLAN.md`, P2, and the RFC 9110 §9 row of
`README.md` says so.

## 2026-11-25 — H-50: a request that went out is sent again only if it may be; Hermod to `002cfd29`

H-50 is fixed, merged as [Hermod#313](https://github.com/Vanaheimr/Hermod/pull/313) and pinned, the day it was filed. RFC 9110
§9.2.2 has two client requirements here: a client SHOULD NOT automatically
retry a request with a non-idempotent method, and SHOULD NOT automatically
retry a failed automatic retry. `AHTTPClient` now tells two kinds of failed
attempt apart. One that fails before the request goes out, because the
connection or its TLS handshake fails, sent nothing, and is followed by
another as often as `MaxNumberOfRetries` allows, as before. One that fails
after the first octet went out is followed by another only if the method is
idempotent (`HTTPMethod.IsIdempotent`) or the request carries an
`Idempotency-Key`, and then only once. The answer names the rule that stopped
it. The probe that found it shows the difference: a `POST` to a server that
reads it and closes without an answer arrives once now, a `PUT` twice.

The second rule took a decision, because it undoes part of H-48's tests from
the day before. They counted `MaxNumberOfRetries` against a server that read
each request and closed, and with the default two retries a `GET` went out
three times. Under §9.2.2 it goes out twice. Go and .NET send a request that
went out again at most once, too. The tests count `MaxNumberOfRetries` on
connections that fail in the TLS handshake now, where nothing is sent, and
gained a case for four retries. Nine tests in all; four mutations, each
turning them red. Hermod's full suite passed before the PR: 7168 tests, none
failed.

What it means downstream: a `POST` whose connection closes after it went out
comes back as the client's `ClientError` at once, where it used to be sent
twice more. A caller that wants it sent again sets an `Idempotency-Key`. A
stale keep-alive connection is caught before the request is written to it in
all but a narrow race, because the client polls a pooled connection for a
close before every reuse. `tests/cache-proxy/` passes `0` and saw no change.

The rest of `002cfd29` is SMTP, Hermod#311. The solution built at once.

| | `51bdc7d5` | `002cfd29` |
|---|---:|---:|
| `Tests.HTTP.` | 1630 | **1639** |
| ↳ regression selection | 992 | **1001** |
| ↳ WebSockets | 246 | **246** |
| CI's filter, `+ Tests.HTTPS.` | 1631 | **1640** |
| the neighbours | 3538 | **3563** |
| gate, cleartext / TLS / `--wsl` | 337 / 343 / 539 | **337 / 343 / 539** |
| Linux-built clone: TLS, proxies | 344, 32/32 | **344, 32/32** |
| Autobahn server / client | 481 / 445 | **481 / 445** |
| cache-tests: pass / yes / required fails / rows | 285 / 94 / 5 / 101 | **285 / 94 / 5 / 101** |

Everything else measured as at `51bdc7d5`. All 480 cache-tests results are as
recorded, on Windows and in the Linux-built clone. The calibrations are
unchanged too: as a private cache 265 pass and 94 answer yes, and without a
cache 22 pass. The Autobahn suite peaked at 3654 MiB against the server and
3473 MiB against the client.

One test failed once, and it was H-50's own. In the run of CI's filter,
`A_POST_With_An_IdempotencyKey_Is_Sent_Again_Once` got a connection reset
(10054) on the second attempt, the one its server answers, instead of the
`200`; the same test passed in the runs of `Tests.HTTP.` and of the selection
that followed. Under `[Repeat(500)]` it failed within the first few
repetitions. The cause was the test server. `DroppingServer` read up to the
end of the header section and no further, and the client writes the body
separately. A socket closed with octets unread sends a reset rather than a FIN
(RFC 9293 §3.6.1), and on Windows the reset discards the answer before the
client reads it. No earlier test had both a body and an answer. The fix reads
the announced body before answering, closes the sending side first and waits
for the client's close: 5000 of 5000 under `[Repeat(5000)]`, and Hermod's full
suite passed, 7168 tests. In review as
[Hermod#315](https://github.com/Vanaheimr/Hermod/pull/315); test code only, so
nothing above changes when it is pinned.

Track B is 50 of 50.

## 2026-11-25 — Hermod to `5b6458e0`: H-50's test server reads the body

[Hermod#315](https://github.com/Vanaheimr/Hermod/pull/315) is merged and
pinned: `DroppingServer` reads the body a request announces before it answers,
and closes its sending side before it waits for the client's close. That was
the cause of the one failure at `002cfd29`, recorded above. Test code only.
Also in the pin: Hermod#312, SMTP's file mail store with 15 tests of its own,
and #314, which gives an SSH messaging test a second of slack. Neither touches
HTTP.

Measured at `5b6458e0`, one run after the other: `Tests.HTTP.` 1639, the
selection 1001, WebSockets 246, CI's filter 1640 with no failure this time,
the neighbours 3578, the gate 337 cleartext, 343 over TLS and 539 with
`--wsl`. The solution built at once. Nothing HTTP changed, so cache-tests, the
Linux-built clone and Autobahn were not run again; their figures stand as
measured at `002cfd29`, which `docs/TestingAgainst_CacheTests.md` still names.

## 2026-11-26 — Hermod to `852ec2d9`: a slow network is simulated at its pace

[Hermod#319](https://github.com/Vanaheimr/Hermod/pull/319) is merged and
pinned. It fixes the test recorded above at `51bdc7d5`,
`WebSocketShutdownTests.AClientWhoseAnswerWasOnItsWayIsToldAsWell`, which
failed now and then on Windows and never in the Debian leg. The test sets
`SlowNetworkSimulationDelay` to 1 ms, so that the server's `101` goes out a
byte at a time while the server shuts down. The simulation waited that 1 ms
after every byte, and on Windows a wait of 1 ms takes 15.6 ms, the timer's
resolution, unless some program asks for finer. The `101` of some 300 bytes
took close to five seconds instead of a third of one, and five seconds is
`DefaultCloseTimeout`, as long as a close waits for a `101` on its way out. A
close that gave up on it ended the connection in the middle of the `101`.
Timed over 300 repetitions on the old code, the shutdown took 5.8 s at the
median and 6.7 s at most, and the 76th failed: shut down after 5.1 s, the
connect given up after 5.15 s.

The simulation now keeps its pace by a stopwatch, in one helper the server and
the client share, `SlowNetworkSimulation`. A byte that is behind its time goes
out at once, and only one that is ahead of it waits; still one byte at a time.
The 5 s of `Close()` are unchanged. With the fix, 300 of 300 passed, each
shutdown in 2.21 to 2.32 s. The test still reaches its case: with `Close()` no
longer waiting for the `101`, it failed in its first run, after 160 ms. Two
new tests pin the pace, and both the old per-byte wait (4.57 s for 300 bytes)
and no wait at all turn them red. On Linux, where a wait of 1 ms takes about
that, the first of them cannot tell old from new, which it says. Hermod's full
suite passed before the PR, 7242 tests. Nothing the demo, the gate or Autobahn
runs sets the delay.

Also in the pin: SMTP's Hermod#316 and #317, a DNS request handler that
forwards (#320), `X509Certificate2.MatchesIPAddress`, and a fix to
`ANotification`'s message types with three tests of its own, which sit under
`Tests.HTTP.Entities` and so count in `Tests.HTTP.`. The solution built at
once.

| | `5b6458e0` | `852ec2d9` |
|---|---:|---:|
| `Tests.HTTP.` | 1639 | **1644** |
| ↳ regression selection | 1001 | **1001** |
| ↳ WebSockets | 246 | **248** |
| CI's filter, `+ Tests.HTTPS.` | 1640 | **1645** |
| the neighbours | 3578 | **3679** |
| gate, cleartext / TLS / `--wsl` | 337 / 343 / 539 | **337 / 343 / 539** |

Every filter passed, CI's included, and the 101 more neighbours are SMTP's 89
and the forwarding DNS handler's 12. The test the pin fixes passed in all
three runs that reach it, CI's filter, `Tests.HTTP.` and the WebSocket one.
Nothing the gate exercises changed, and it passed in all three legs.
cache-tests, the Linux-built clone and Autobahn were not run again: the
changed code runs only when the delay is set, which none of them does, and
their figures stand as measured at `002cfd29`.

## 2026-11-26 — Hermod to `3049728e`: HTTP/3 reads a `:status` from 600 to 999, as it always did

[Hermod#324](https://github.com/Vanaheimr/Hermod/pull/324) is merged and
pinned, and with it a correction of this log. The entry for `51bdc7d5` above
says that HTTP/3's `Http3MessageValidator` refuses a `:status` outside
100–599. It does not, and never did. It refuses a `:status` that is not three
digits or lies below 100, and hands 600 to 999 on with their code, and
`Http3Client` returns such a response as the `Http3Response` it is. That is
what RFC 9110 §15 asks: a code outside 100–599 is invalid, not malformed, and
a client SHOULD process the response as if it had a 5xx status. HTTP/3 reports
the status as a plain `int`, so the caller is the one to read a `999` as a
`5xx`. The claim came from the validator's comment, which said 100–599, and
not from its code.

The comment is corrected, and `Http3StatusCodeRangeTests` holds the range,
with 14 tests: 100, 199, 200, 599, 600 and 999 read with their code; 000, 099,
20, 1000, `+20`, ` 20` and the empty value refused; and a `999` over real
sockets reaching `Http3Client` with its code and content. All 14 passed
against the unchanged validator. Two mutations turned them red: refusing above
599, as the comment said, failed three, and dropping the lower bound two.
Hermod's full suite passed before the PR, 7380 tests. No library code changed,
and this repository runs no HTTP/3 filter, so only the neighbours move.

Where HTTP/2 and HTTP/3 do differ is the other end.
`HTTP2ClientConnection.CompleteResponse` checks a `:status` only with
`int.TryParse`, and so takes `42`, `1000`, `+200` or ` 200` as a status, which
HTTP/3 refuses as not three digits. That one is HTTP/2's, and is not filed
here.

Also in the pin: [Hermod#323](https://github.com/Vanaheimr/Hermod/pull/323),
which changes `SlowNetworkSimulation` from #319. In the Debian CI,
`NoByteGoesOutBeforeItsTime` saw byte 8 go out at 318.38 ms, below the 319 ms
its 1 ms of slack allowed: `Task.Delay` drops the fraction of a millisecond,
and a wait of 0.4 ms is no wait at all. The helper now starts its stopwatch
once the first byte is out and waits in whole milliseconds, rounded up, until
each byte's time has come. A byte that is behind its time still goes out at
once. A third test, `FractionalMillisecondDelayNeverGoesOutEarly`, holds it
with a delay of 20.7 ms. The rest is an ACME client, SSH's #321 and #322,
SMTP's #318, and a DNS server that tells a handler how a request came. The
solution built at once.

| | `852ec2d9` | `3049728e` |
|---|---:|---:|
| `Tests.HTTP.` | 1644 | **1645** |
| ↳ regression selection | 1001 | **1001** |
| ↳ WebSockets | 248 | **249** |
| CI's filter, `+ Tests.HTTPS.` | 1645 | **1646** |
| the neighbours | 3679 | **3728** |
| gate, cleartext / TLS / `--wsl` | 337 / 343 / 539 | **337 / 343 / 539** |

Every filter passed, CI's included. The 49 more neighbours are
`Http3StatusCodeRangeTests`' 14, SMTP's 34 from #318, and one for the DNS
server. The ACME and SSH tests are in none of the filters here. The gate
passed in all three legs. cache-tests, the Linux-built clone and Autobahn were
not run again: nothing they reach changed, and their figures stand as measured
at `002cfd29`.

## 2026-11-26 — Hermod to `c35782a8`: the HTTP/2 client reads a response's pseudo-header fields

[Hermod#327](https://github.com/Vanaheimr/Hermod/pull/327) is merged and
pinned. It is the HTTP/2 half of what the entry above left noted and not
filed. The HTTP/2 client checked none of a response's pseudo-header fields. It
read `:status` with `Int32.TryParse` wherever it needed it, and so took `42`,
`1000`, `+200` and ` 200` as status codes, the first of two `:status` fields,
a `:path` beside one, a `:status` after a regular field, and trailers with a
`:status`. A buffered response without one failed only once it had ended, with
its stream not reset, and a streamed one handed its reader a head with status
0. RFC 9113 §8.1.1 and §8.3.2 make each of these a malformed response, and
"Clients MUST NOT accept a malformed response". The server has always held
requests to the same rules, and the HTTP/3 client responses.

`TryReadStatus` now reads every response header block, interim and final,
before anything of it is handed over: exactly one `:status`, before every
regular field, three ASCII digits and no less than 100. A code from 600 to 999
is invalid, not malformed, and goes through with its code, as it does in the
HTTP/1.1 client since H-49 and in the HTTP/3 client. A header block that
breaks a rule, and trailers with a pseudo-header field, fail the response
there with `PROTOCOL_ERROR` and reset its stream, through the same path as a
malformed `content-length`; the connection goes on.
`ClientResponsePseudoHeaderTests` has 28 tests, of which 22 failed before; the
6 that stood before are the valid cases. Six mutations, each red: no lower
bound, `Int32.TryParse` again, a second `:status` taken, the order unchecked,
another pseudo-header taken, trailers unchecked. Hermod's full suite passed
before the PR, 7432 tests.

Not in it: the rules of RFC 9113 §8.2 for regular fields, lowercase names, no
connection-specific fields and `te` only with `trailers`, which the server
holds requests to and the client still does not hold responses to. That change
has more interop risk, and is left for one of its own. Nothing in this
repository drives the HTTP/2 client, so only the neighbours move. Also in the
pin: SMTP's #326 and SSH's #325. The solution built at once.

| | `3049728e` | `c35782a8` |
|---|---:|---:|
| `Tests.HTTP.` | 1645 | **1645** |
| ↳ regression selection | 1001 | **1001** |
| ↳ WebSockets | 249 | **249** |
| CI's filter, `+ Tests.HTTPS.` | 1646 | **1646** |
| the neighbours | 3728 | **3794** |
| gate, cleartext / TLS / `--wsl` | 337 / 343 / 539 | **337 / 343 / 539** |

Every filter passed, CI's included, with the counts of `3049728e`. The 66 more
neighbours are `ClientResponsePseudoHeaderTests`' 28 and SMTP's 38 from #326.
The gate passed in all three legs. cache-tests, the Linux-built clone and
Autobahn were not run again: none of them reaches the HTTP/2 client, and their
figures stand as measured at `002cfd29`.

## 2026-11-26 — Hermod to `ff0300bb`: the HTTP/2 client holds a response's regular fields to §8.2

[Hermod#330](https://github.com/Vanaheimr/Hermod/pull/330) is merged and
pinned. It is the second half of what the entry above left for one of its own:
the HTTP/2 client held a response's pseudo-header fields to RFC 9113 since
#327, and none of its regular fields. It handed over a response with
`Content-Type`, with `connection: keep-alive` or `transfer-encoding: chunked`,
with `te: gzip`, in its header block, an interim response's or its trailers.
§8.2.1 and §8.2.2 make each of these a malformed response.

`TryFindMalformedField` now checks every header block after `TryReadStatus`,
and every trailer block after the pseudo-header check: a field name is not
empty and has no uppercase letter, no connection-specific field is carried
(`connection`, `keep-alive`, `proxy-connection`, `transfer-encoding`,
`upgrade`), and `te` carries `trailers` and nothing else. These are the rules
the server holds a request's fields to, and nghttp2's
`http_response_on_header`, read from its source, a response's. One difference
from the server: the client reads `trailers` in any case, as nghttp2
(`lstrieq`) and RFC 9110's ABNF do; the server takes it in lowercase only. A
response that breaks one fails at that header block with `PROTOCOL_ERROR` and
its stream reset, through the same path as a malformed `:status`.
`ClientResponseFieldTests` has 26 tests, of which 22 failed before; the 4 that
stood are the valid cases. Seven mutations, each red at exactly the tests it
should be. Hermod's full suite passed before the PR, 7496 tests.

Found on the way and left in the PR as not in it: neither side holds a field
to §8.2.1's character rules. A value with NUL, CR or LF, or with whitespace at
either end, and a name with a control, a space, a colon or an octet above
0x7E, pass the server and the client alike; the HPACK decoder hands every
string over through `Encoding.ASCII`. Nor does the server check the fields it
sends, trailers apart, and its `te` refuses `Trailers`.

Also in the pin: SMTP's #329, SSH's #328, and three commits on master without
a PR, which leave no compiler warnings, give `HTTPExtAPI`'s notification
messages their tests, let a copied request keep what the server set on it, and
make ES256K -47. Their three new fixtures are the 5 more `Tests.HTTP.` tests;
none is the protocol's, and the regression selection does not move. The
solution built at once.

| | `c35782a8` | `ff0300bb` |
|---|---:|---:|
| `Tests.HTTP.` | 1645 | **1650** |
| ↳ regression selection | 1001 | **1001** |
| ↳ WebSockets | 249 | **249** |
| CI's filter, `+ Tests.HTTPS.` | 1646 | **1651** |
| the neighbours | 3794 | **3846** |
| gate, cleartext / TLS / `--wsl` | 337 / 343 / 539 | **337 / 343 / 539** |

Every filter passed, CI's included. The 52 more neighbours are
`ClientResponseFieldTests`' 26 and SMTP's 26 from #329, 22 in
`SMTPOutboundClientTests.Retries` and 4 in `SMTPSessionWireTests.Copies`. The
gate passed in all three legs. cache-tests, the Linux-built clone and Autobahn
were not run again: none of them reaches the HTTP/2 client or the three new
fixtures, and their figures stand as measured at `002cfd29`.

## 2026-11-26 — Hermod to `69096a60`: both sides of HTTP/2 hold a field's characters to §8.2.1

[Hermod#333](https://github.com/Vanaheimr/Hermod/pull/333) is merged and
pinned. Both entries before this one held HTTP/2's fields to the rules of RFC
9113 Section 8.2 that name fields; this one holds them to the rules on their
characters, Section 8.2.1, which neither side checked: a field name carries no
octet from 0x00 to 0x20, none from 0x7F to 0xFF, and no colon but the one that
opens a pseudo-header field's name, and a field value carries no NUL, CR or
LF, and no whitespace at either end. HPACK carries any octet. The server
handed a request's `x-id: a\r\nx-injected: 1`, a name with a space or a NUL, a
`:path` of `" /"` to the handler, and the client handed the same over in a
response.

`HTTP2FieldCharacters`, new in `Core`, holds the rules once. The server checks
a request's header block and its trailers, pseudo-header values included, and
resets the stream with `PROTOCOL_ERROR`; the client checks every header block
of a response, interim and trailers included, and fails it as for the rest of
Section 8.2. nghttp2 drops such a field, where the RFC makes the message
malformed; Hermod goes by the RFC. Whitespace inside a value and obs-text
stand. On the way, the HPACK decoder: it read a raw string literal as ASCII,
every octet above 0x7F a `?`, where a Huffman-coded one gave the octet, so the
same field read two ways, and a name with such an octet came through as a
legal one. It reads one character per octet now, both ways.

69 new tests, 36 in `ServerRequestFieldCharacterTests` and 33 in
`ClientResponseFieldTests`; 66 failed against the old code, and the 3 that
stood should have: the two valid cases coded with Huffman, which decoded right
before, and the server's `te: "trailers "`, which its te check refused
already. 16 mutations, each red at exactly the tests it should be.
`ClientContentLengthTests` traded `" 5"` and `"5 "` for `"5 5"`, since a value
with whitespace at either end now fails for its characters before it is read
as a length.

Left for later, in the PR as not in it: neither side checks the fields it
sends, and the HPACK encoder still writes ASCII; HTTP/3's QPACK reads a string
as ASCII too, raw and Huffman alike. The server's `te`, which took `trailers`
in lowercase only, is
[Hermod#336](https://github.com/Vanaheimr/Hermod/pull/336), open.

Also in the pin: SMTP's #331, #332, #334 and #335, and two commits on master
without a PR — one gives `HTTPExtAPINotificationMessageTests` its third test,
which is the one more `Tests.HTTP.` test, and one zeroes SSH's key-exchange
secrets and fixes `TLSWarden`'s disposal and expiry, with three
`TLSWardenTests` that no filter here selects. The regression selection does
not move. The solution built at once; Styx stays at `a6b9f9fb`.

| | `ff0300bb` | `69096a60` |
|---|---:|---:|
| `Tests.HTTP.` | 1650 | **1651** |
| ↳ regression selection | 1001 | **1001** |
| ↳ WebSockets | 249 | **249** |
| CI's filter, `+ Tests.HTTPS.` | 1651 | **1652** |
| the neighbours | 3846 | **3987** |
| gate, cleartext / TLS / `--wsl` | 337 / 343 / 539 | **337 / 343 / 539** |

Every filter passed, CI's included. The 141 more neighbours are HTTP/2's 68 —
36 in `ServerRequestFieldCharacterTests`, 33 in `ClientResponseFieldTests`,
one fewer in `ClientContentLengthTests` — and SMTP's 73, counted by their
attributes at both pins, which give the same 141. The gate passed in all three
legs. cache-tests, the Linux-built clone and Autobahn were not run again: none
of them reaches HTTP/2, and their figures stand as measured at `002cfd29`.

## 2026-11-26 — Hermod to `de34e4e5`: zstd, and the HTTP/2 server's `te`

Two PRs are merged and pinned, both from this session's list.
[Hermod#336](https://github.com/Vanaheimr/Hermod/pull/336): the HTTP/2 server
took `te: trailers` in lowercase only, and reset a request with `te: Trailers`
with `PROTOCOL_ERROR`; RFC 9110 reads a transfer coding's name in any case, as
nghttp2 and Hermod's own client read it, and so does the server now. Its rules
on a request's regular fields had no test of their own in Hermod, only
h2spec's in the conformance repositories; `ServerRequestFieldTests` holds all
three, in the header block and in the trailers — 22 tests, 4 of them red
against the old comparison, four mutations each red where it should be.

[Hermod#337](https://github.com/Vanaheimr/Hermod/pull/337) closes a row of the
matrix: zstd (RFC 8878) is a content coding now, in both directions and on
every path that takes br and gzip — the HTTP/1.x server's compression filter,
`SinglePageAppHandler`, HTTP/2's resource layer, and both clients, which
advertise `br, zstd, gzip, deflate`. The row read ❌ because the BCL had no
codec; .NET 11 brings `ZstandardStream`, and the stack still takes no
dependency. br stays the server's first choice. RFC 9659 holds zstd for HTTP
to a window of 8 MB, and the BCL makes that easy to get wrong:
`CompressionLevel.SmallestSize` writes a frame that needs 128 MB, measured.
The encoder sets zstd's default quality, 3, whose window is 2 MB, and states
the content size; the decoder takes no frame that needs more than 8 MB.

The decoder answers such a frame with an `IOException`, which `AHTTPPDU`, like
any caller, reads as the connection failing. It is translated into the
`InvalidDataException` every other coding raises, but only the decoder's own:
an `IOException` keeps its `Source` through a decoder, so one of the socket
goes on as it is, which a test pins for zstd and gzip, read and read
asynchronously. 27 tests, among them frames built byte by byte that need 1, 8,
9 and 16 MiB and 2 GiB; 24 red against the old code, 11 mutations each red
where it should be. 25 of them are in the regression selection, which goes
from 1001 to 1026, and the PR's second commit records that in
`HTTP1/README.md`, which the first had left at 1001.

Also in the pin: a commit on master without a PR, SSH's one-time password
bound with exporter material, which no filter here selects. The solution built
at once; Styx stays at `a6b9f9fb`.

| | `69096a60` | `de34e4e5` |
|---|---:|---:|
| `Tests.HTTP.` | 1651 | **1676** |
| ↳ regression selection | 1001 | **1026** |
| ↳ WebSockets | 249 | **249** |
| CI's filter, `+ Tests.HTTPS.` | 1652 | **1677** |
| the neighbours | 3987 | **4011** |
| gate, cleartext / TLS / `--wsl` | 337 / 343 / 539 | **337 / 343 / 539** |

Every filter passed, CI's included. The 25 more `Tests.HTTP.` tests are
zstd's, all of them in the regression selection: eight in
`ContentEncodingHeaderTests`, eleven in `ContentCodingStreamTests`, two in
`ClientContentDecodingTests`, four in `ServerContentCompressionTests`. The 24
more neighbours are HTTP/2's: `ServerRequestFieldTests`' 22, and the two zstd
tests in `ContentCodingTests`. The gate passed in all three legs. cache-tests,
the Linux-built clone and Autobahn were not run again: the cache proxy's
client advertises no coding of its own, none of the three reaches HTTP/2, and
their figures stand as measured at `002cfd29`.

## 2026-11-27 — Hermod to `82a4af48`: `aes128gcm`

[Hermod#339](https://github.com/Vanaheimr/Hermod/pull/339) closes another row
of the matrix: RFC 8188's encrypted content coding, `aes128gcm`.
`HTTPEncryptedContentCoding` encrypts and decrypts in records of a fixed size,
behind the header that carries the salt, the record size and a keyid; key and
nonce are derived with the BCL's `HKDF` and the records sealed with its
`AesGcm`, so the stack still takes no dependency. Both examples of RFC 8188 §3
are reproduced to the octet, through a seal of the fixture's own that
reproduces them first. Every body §2 makes a decrypter fail on is an
`InvalidDataException`: cut off, tampered with, reordered, under another key,
a record shorter than its tag, and a delimiter where none belongs, which is
what makes a body cut off at a record boundary fail. 39 tests, 13 mutations
each red where it should be.

The row reads ✅ with a 🔵, because RFC 8188 leaves the key to the application.
So `aes128gcm` is not one of the codings `HTTPContentCoding` undoes on its
own, no client advertises it, and a body in it is left as it came, as an
unknown coding is. For the same reason `EncryptedContentCodingTests` stays
outside the regression selection: it tests no field or coding the stack writes
or reads by itself. The solution built at once; Styx stays at `a6b9f9fb`.

| | `de34e4e5` | `82a4af48` |
|---|---:|---:|
| `Tests.HTTP.` | 1676 | **1715** |
| ↳ regression selection | 1026 | **1026** |
| ↳ WebSockets | 249 | **249** |
| CI's filter, `+ Tests.HTTPS.` | 1677 | **1716** |
| the neighbours | 4011 | **4011** |
| gate, cleartext / TLS / `--wsl` | 337 / 343 / 539 | **337 / 343 / 539** |

Every filter passed, CI's included. The 39 more `Tests.HTTP.` tests are
`EncryptedContentCodingTests`', none of them in the regression selection,
which stays at 1026. The gate passed in all three legs; it could not have
moved, as nothing on the wire changed. cache-tests, the Linux-built clone and
Autobahn were not run again: none of them reaches a coding no peer negotiates,
and their figures stand as measured at `002cfd29`.

The neighbours did not pass at the first attempt: SMTP's
`DANE_TA_does_not_depend_on_certificate_downloads` failed once, 4010 of 4011,
with a TLSA mismatch for a certificate whose issuer URL is unreachable on
purpose. Nothing in the pin touches SMTP. Alone it passed five times out of
five, and the whole filter, run again at the same pin, passed 4011 of 4011,
which is the figure in the table. The test's own remark is the likely reason:
on some Windows images the server side, SChannel, still builds its chain with
AIA retrieval and waits on its own, which a machine under the load of the full
filter makes long enough to matter. Recorded here so that a second time is a
pattern rather than news.

## 2026-11-27 — Hermod to `bd549e50`: RFC 9440, and `Content-Type` read by its grammar (H-51)

Two PRs are merged and pinned.
[Hermod#341](https://github.com/Vanaheimr/Hermod/pull/341) closes the RFC 9440
row of the matrix: `Client-Cert` and `Client-Cert-Chain`, the fields a
TLS-terminating reverse proxy uses to tell the server behind it which
certificate the client authenticated with. The proxy's side is
`HTTPRequest.Builder.ForwardClientCertificate`: it removes whatever the client
sent of either field, in any case, and then declares the certificate and chain
it is given, or with none only removes, which §2.4 asks of a connection
without one. The server's side is `ForwardedClientCertificate` and
`ForwardedClientCertificateChain`. A value is a certificate only when it is
one byte sequence of exactly one DER-encoded certificate; the BCL's loader
also takes PEM and trailing octets, so what it read is compared with what it
was given. The request parser now joins the chain over several field lines, as
§2.3 allows, where it refused the request before. Both fields stay claims: the
stack reads neither, and which proxy to believe is the application's (§4). 35
tests, Appendix A's certificates read and written to the octet; thirteen
mutations, twelve red, the thirteenth equivalent, and the code it guarded
went.

[Hermod#342](https://github.com/Vanaheimr/Hermod/pull/342) is H-51, found
while preparing a `multipart/form-data` parser, which needs the boundary of a
`Content-Type`. The old parser split the field on every `;` and read the
boundary from its first `----` on, so a boundary without four dashes in a row
made the field unreadable, among them RFC 7578's own `AaB03x`. It also handed
back a registered type without the field's charset, compared types
case-sensitively, and registered every type a peer named in a static table,
without bound and without a lock. The parser is now RFC 9110 §8.3's grammar,
and the registry is only read. 38 tests, 27 of the first 35 red against the
old parser, among them 20 000 parses at once; sixteen mutations, each red.

Both fixtures join the regression selection, which goes from forty-seven names
and 1026 tests to forty-nine and 1099. Also in the pin:
[Hermod#338](https://github.com/Vanaheimr/Hermod/pull/338), SMTP's `BDAT`
grammar, which no filter here selects but the neighbours. The solution built
at once; Styx stays at `a6b9f9fb`.

| | `82a4af48` | `bd549e50` |
|---|---:|---:|
| `Tests.HTTP.` | 1715 | **1788** |
| ↳ regression selection | 1026 | **1099** |
| ↳ WebSockets | 249 | **249** |
| CI's filter, `+ Tests.HTTPS.` | 1716 | **1789** |
| the neighbours | 4011 | **4024** |
| gate, cleartext / TLS / `--wsl` | 337 / 343 / 539 | **337 / 343 / 539** |

Every filter passed, CI's included. The 73 more `Tests.HTTP.` tests are
`ClientCertificateFieldsTests`' 35 and `ContentTypeFieldTests`' 38, all of
them in the regression selection. The 13 more neighbours are SMTP's, from
Hermod#338. The gate passed in all three legs. cache-tests ran again, because
H-51 changed how the client reads every response's `Content-Type`, and the
cache proxy's client is one: all 480 as recorded, 379 pass or yes. The
Linux-built clone and Autobahn were not run again; neither reaches a field
either PR touched, and their figures stand as measured at `002cfd29`.

The neighbours did not pass at the first attempt this time either: SMTP's
`A_quoted_local_part_is_one_local_part`, one of its five cases, failed once,
4023 of 4024. The session it drove was answered 250 at every step and the
server's storage held nothing afterwards. Alone it passed three times out of
three, and the whole filter, run again at the same pin, passed 4024 of 4024,
which is the figure in the table. With the DANE test at the last pin it is the
second SMTP test in a row that fails once under the full filter, and that is a
pattern now. Its likely cause is the tests' own: a server bound to the
wildcard address on a port chosen beforehand, which Windows lets another
listener hold on 127.0.0.1, and a test that leaves such a listener open. That
is investigated, and fixed in Hermod, separately.

## 2026-11-27 — Hermod to `5c4cbf93`: the SMTP tests' own ports

Nothing in this pin is HTTP. It is measured because the last two pins each
recorded one SMTP test that failed once under the full neighbour filter, and
this pin carries what came of looking at both.

The DANE test, `DANE_TA_does_not_depend_on_certificate_downloads`, had a cause
that could be shown. On Windows, `SslStreamCertificateContext.Create` puts the
issuers it is given into the intermediate CA store, and the chain engine sees
them there only about 100 ms after the call returns. A handshake that came
sooner found no trust anchor and deferred. With every core busy it failed four
runs of six, and none of six once the test's next hop waited until the
platform saw its chain. That wait is `8717b09a`, on Hermod's `master` from
another branch of work, and it is in this pin. `openssl s_client` against such
a next hop on Windows adds a fact the test did not state: SChannel sends the
certificate alone, because it sends no partial chain, so the client finds the
anchor in its own store and not on the wire. The DANE-TA tests check what a
server presents only on Linux, where OpenSSL sends the chain.
[Hermod#344](https://github.com/Vanaheimr/Hermod/pull/344) writes that next
to the test.

`A_quoted_local_part_is_one_local_part` did not fail again. Five runs of all
SMTP tests with every core busy passed. Its session was answered 250 at every
step while the server's storage stayed empty. The server stores before it
answers 250 to a local recipient, so some other server answered. The last
entry guessed at a test that leaves a listener open. That was wrong: the
fixture it suspected is disposed by every caller. What is left is the tests'
own way of choosing a port. Two fixtures bound the wildcard address to port 0,
read the port, released it and bound it again later, on the wildcard address.
Windows lets one listener hold `127.0.0.1` on a port another holds on
`0.0.0.0`, in either order (measured), and a connection to `127.0.0.1`, which
every one of these tests makes, then reaches the other. It does not hand out
a port held on `127.0.0.1` to a bind to `0.0.0.0:0` (0 of 2000 probes), so the
window between the probe and the bind was the way in. Hermod#344 closes it.
Both fixtures bind `127.0.0.1` itself to port 0 and read the ports the server
was given. The port is the server's alone, or the bind fails where it can be
seen. That is hardening, not a fix shown red before.

Also in the pin: [Hermod#340](https://github.com/Vanaheimr/Hermod/pull/340),
SMTP's submission agent, and
[Hermod#343](https://github.com/Vanaheimr/Hermod/pull/343), DKIM's tag lists.
The solution built at once; Styx stays at `a6b9f9fb`.

| | `bd549e50` | `5c4cbf93` |
|---|---:|---:|
| `Tests.HTTP.` | 1788 | **1788** |
| ↳ regression selection | 1099 | **1099** |
| ↳ WebSockets | 249 | **249** |
| CI's filter, `+ Tests.HTTPS.` | 1789 | **1789** |
| the neighbours | 4024 | **4051** |
| gate, cleartext / TLS / `--wsl` | 337 / 343 / 539 | **337 / 343 / 539** |

Every filter passed at the first attempt, the neighbours included, for the
first time in three pins. The 27 more neighbours are SMTP's, 12 from Hermod#340
and 15 from #343. The gate passed in all three legs. cache-tests, the
Linux-built clone and Autobahn were not run again. None of them reaches SMTP,
and their figures stand as measured at `bd549e50` and `002cfd29`.

## 2026-11-27 — Hermod to `e73d854c`: multipart/form-data (RFC 7578)

[Hermod#345](https://github.com/Vanaheimr/Hermod/pull/345) closes one of the
matrix's own gaps, not a finding. RFC 7578's row read "content type modeled, no
multipart parser", and that was too kind. There was a parser, `Hermod.MIME`,
behind `TryParseMultipartFormDataRequestBody`, and nothing else used it. Run
on the same bodies as its replacement, it kept the CRLF in front of every
delimiter as the end of the content before it, so no field or file came back
as it was sent. It threw on a preamble, on `--boundary` in the middle of a line
of content, on a header section without its blank line, and on two field names
that differ only in case. It read `name=token` as `oke`, lost a file name
containing a `;`, and dropped a part without a `Content-Disposition`, and a
body cut off, without a word. It is deleted.

`HTTPMultipartFormData` lives in `Hermod/HTTP/`, for HTTP/2 and HTTP/3 to use
as well. It frames a body as RFC 2046 §5.1.1 does: a delimiter only at the
start of a line and followed by padding and a CRLF, the CRLF in front of it
the delimiter's, the preamble and the epilogue ignored, and a body that ends
before its close delimiter refused. Each part needs one `Content-Disposition`
of `form-data` with a `name`. Its charset is its own, the form's `_charset_`
(§4.6), or UTF-8. In a quoted string a backslash quotes only a quotation mark
or a backslash, because that is how browsers write a Windows file name. The
request helper now undoes the request's content coding first. Without that a
gzip-compressed form would have been refused as malformed. A coding it cannot
undo gets `415`, one that does not decode `400`.

The tests' bodies are what real senders sent on 2026-11-27, copied octet for
octet: Chromium 153 and Firefox 155 through Playwright, curl 8.23, and
Python's requests 2.32 and urllib3 2.3. Each differs from the others in a way
a parser written from the RFC alone could miss. The browsers percent-encode a
quotation mark in a name and write a backslash as it is, curl adds a
`Content-Type` to every file, and urllib3 writes a bare hex boundary. 38
mutations, each red. `MultipartFormDataTests` joins the regression selection
as its fiftieth name.

| | `5c4cbf93` | `e73d854c` |
|---|---:|---:|
| `Tests.HTTP.` | 1788 | **1836** |
| ↳ regression selection | 1099 | **1147** |
| ↳ WebSockets | 249 | **249** |
| CI's filter, `+ Tests.HTTPS.` | 1789 | **1837** |
| the neighbours | 4051 | **4051** |
| gate, cleartext / TLS / `--wsl` | 337 / 343 / 539 | **337 / 343 / 539** |

Every filter passed at the first attempt, and the gate in all three legs. The
48 more are `MultipartFormDataTests`, all of them in the selection too. The
solution built at once; Styx stays at `a6b9f9fb`. No harness here sends a
form, so the gate had nothing new to measure, and cache-tests, the Linux-built
clone and Autobahn were not run again.

## 2026-11-27 — Hermod to `ffb926c7`: cookies (RFC 6265, 6265bis-22), and three tests the gate never ran

[Hermod#347](https://github.com/Vanaheimr/Hermod/pull/347) closes two of the
matrix's own rows. RFC 6265 read 🟢 with "attribute-parsing edge cases
untested", and 6265bis ❌. Measured before the change, on the pin before this
one:

- A response with two `Set-Cookie` lines read as one with no cookies. That is
  what `HTTPExtAPI` sends at every sign-in.
- A request with two `Cookie` lines read as one with no cookies. Hermod's own
  client wrote two such lines whenever it sent two cookies, each line with the
  cookie's attributes.
- `Expires` went through `DateTimeOffset.Parse`. An `Expires` that is no date
  threw, out of `TryParse` and out of reading the response; asctime's order
  was refused; a date without `GMT` was read in the machine's local time zone.
- `Value` was the name of the first of Hermod's own "crumbs", so `abc==` read
  as `abc`, and `a=b:b` was written back as `a=b`.
- `Max-Age`, `Domain`, the prefixes and `SameSite=None` were not modeled.

Now a `Set-Cookie` is read as 6265bis, Section 5.6 has a user agent read it,
with the cookie-date algorithm of Section 5.1.1, and what every user agent
ignores whatever the request (Section 5.7, steps 8 and 19 to 21) is no cookie
here either. A request carries one `Cookie` line without attributes.
`HTTPCookie.Create` makes a cookie held to Section 4.1. Hermod keeps no cookie
store, so `SameSite` enforcement stays a user agent's: 🔵 in the 6265bis row.
121 tests, 54 mutations, each red; `HTTPExtAPIAuthTests` passes unchanged.

The two lines that read as none were not a cookie bug. The header section
keeps a field that arrives on two lines as a `String[]`, and the typed lookup
parses only a `String`, so every typed field reads as absent on two lines:
`Cache-Control: no-store` beside a second `Cache-Control` line reads as no
`Cache-Control`, and `Accept` and `Connection` the same. The client cache is
not affected; it reads the raw lines. #347 gives a header field a
`FieldLinesParser` and the two cookie fields one each. The rest is **H-52**,
filed in PLAN.md and half fixed.

**Three tests the gate had never run.** Two of #347's own cases had U+0001 and
U+001F in their arguments. NUnit names a case after its arguments and writes
those as `\uXXXX`, and such a case runs in a full run but not under
`FullyQualifiedName~HTTPCookiesTests`: 126 ran of 128 listed. They were
rewritten before the merge. Looking for others at `1105a05e`, #347's merge
with #346 after it: `FullyQualifiedName~Hermod` ran all 8084 tests
`--list-tests` named, and `FullyQualifiedName~Tests.HTTP.` 1957 of 1960. The three are regression tests
for U+0001 in a response header value, a request header value and a chunk
extension, in two fixtures the regression selection names. They are the
"three" by which this repository's README has said `--list-tests` and
`dotnet test` disagree since 2026-09-24, and explained as three listing
entries that never become a test case. The explanation was wrong, and the gate
never ran them. A fourth, SaslPrep's U+FFFE, is under `Tests.SMTP`.
[Hermod#350](https://github.com/Vanaheimr/Hermod/pull/350) gives the four a
`TestName` and adds `FilterSafeTestNamesTests`, red on exactly those four
before and green after. It was merged while `1105a05e` was being measured
(`Tests.HTTP.` 1957, the selection 1268, CI's filter 1958), so the pin moved on
to `ffb926c7`, where listing and runs agree.

Also in the pin: [Hermod#346](https://github.com/Vanaheimr/Hermod/pull/346),
DKIM's white space, and [Hermod#348](https://github.com/Vanaheimr/Hermod/pull/348),
SSH's session recordings rotating. The solution built at once; Styx stays at `a6b9f9fb`.

| | `e73d854c` | `ffb926c7` |
|---|---:|---:|
| `Tests.HTTP.` | 1836 | **1960** |
| ↳ regression selection | 1147 | **1271** |
| ↳ WebSockets | 249 | **249** |
| CI's filter, `+ Tests.HTTPS.` | 1837 | **1961** |
| the neighbours | 4051 | **4085** |
| gate, cleartext / TLS / `--wsl` | 337 / 343 / 539 | **337 / 343 / 539** |

Every filter passed at the first attempt, and the gate in all three legs. The
124 more in `Tests.HTTP.` are the 121 cookie tests and the three that ran for
the first time, all of them in the selection. The 34 more neighbours are SMTP's, from Hermod#346. The neighbour
filter, eight terms long, had run SaslPrep's U+FFFE case all along: the listing
and the run grew by the same 34. Which filters lose such a case and which do not, I have not worked out:
the selection, fifty terms, lost the HTTP three, and `FullyQualifiedName~SaslPrepTests`,
one term, lost U+FFFE. `FilterSafeTestNamesTests` makes the question moot for
`[TestCase]`, and its remark that a narrower filter loses such a case says more
than was measured. No
harness here reads or writes a cookie through the typed fields: cache-tests'
one `Set-Cookie` test goes through `tests/cache-proxy/`, which forwards raw
field lines. So the gate had nothing new to measure, and cache-tests, the
Linux-built clone and Autobahn were not run again.

## 2026-11-27 — Hermod to `b536fa1e`: a list on more than one line is one list

[Hermod#351](https://github.com/Vanaheimr/Hermod/pull/351) fixes the rest of
**H-52**. [Hermod#347](https://github.com/Vanaheimr/Hermod/pull/347) had fixed
it for `Cookie` and `Set-Cookie`. The PLAN.md row filed with it said that
`Accept` and `Connection` on two lines read as absent too. That was measured on
`HTTPRequest.TryParse(Text)`, and it is not what the server does. Measured
again before the fix, field by field, on all three parses:

- **The server's own parse** joined seventeen fields by a list of its own, and
  `Accept` and `Connection` were among them. It answered `400` to every other
  field that came twice. That included `Sec-WebSocket-Extensions` and
  `Sec-WebSocket-Protocol`, which RFC 6455, Sections 11.3.2 and 11.3.4, says a
  request may repeat. It also included a request body's `Content-Encoding` and
  `Content-Language`, and `Prefer`, `Priority`, `Link`, `Pragma` and the
  `Want-*-Digest` fields.
- **A response, `HTTPRequest.TryParse(Text)`, and the WebSocket server on a
  port of its own** kept the lines as a `String[]`. A typed list on two lines
  read as absent: `Cache-Control`, `Allow`, `Link`, `Alt-Svc`,
  `WWW-Authenticate`, and `Content-Encoding` as an empty list. A field read by
  name read as the text `System.String[]`: `Vary`, `Accept-Ranges` and
  `Proxy-Authenticate`.

On the wire, that was:

- a WebSocket on a path of the HTTP server answering `400` to a handshake that
  offered `permessage-deflate` on a second line;
- the WebSocket server on its own port answering `101` without
  `permessage-deflate`, and without the one subprotocol it speaks;
- Hermod's client handing its caller the compressed octets of a response that
  said `Content-Encoding: br` and `Content-Encoding: gzip` on two lines.

`HTTPHeaderField.IsListBasedField` is now one set of the fields that are lists.
The server joins them, and every lookup joins them where the header section did
not. Any other field that comes twice is still refused by the server, as
`HTTP11AuditRegressionTests` pins. On two lines elsewhere it reads as absent,
by name too.

`RepeatedFieldLinesTests` brings 41 tests and is the regression selection's
fifty-first name. `WebSocketHandshakeFieldLinesTests` brings 5, over a raw
socket, and is red before the fix exactly as measured.
`ClientContentDecodingTests` gains one. 25 mutations, each red. In the same PR,
`FilterSafeTestNamesTests`' remark now says what was measured: that *some*
`FullyQualifiedName` filters lose a case named with `\uXXXX`.

Also in the pin: [Hermod#349](https://github.com/Vanaheimr/Hermod/pull/349),
DKIM's temperror and permerror. The solution built at once; Styx stays at
`a6b9f9fb`.

| | `ffb926c7` | `b536fa1e` |
|---|---:|---:|
| `Tests.HTTP.` | 1960 | **2007** |
| ↳ regression selection | 1271 | **1313** |
| ↳ WebSockets | 249 | **254** |
| CI's filter, `+ Tests.HTTPS.` | 1961 | **2008** |
| the neighbours | 4085 | **4100** |
| gate, cleartext / TLS / `--wsl` | 337 / 343 / 539 | **342 / 348 / 544** |

Until this pin, no harness here sent a field on two lines. The demo's `/ws` is
a path that answered `400`, so `h1syntax` now has five checks for it:

- `Sec-WebSocket-Extensions` on two lines, with `permessage-deflate` on the
  second, gets a `101`, and the offer is accepted;
- `Sec-WebSocket-Protocol` on two lines, with `demo` on the second, gets a
  `101`, and `demo` is selected;
- two `If-Modified-Since` lines get a `400`, the control that a field that is
  no list is still refused.

All green at the first attempt, and the gate grew by five: `h1syntax` now sends lists on two lines to the demo's `/ws`. Against a demo built on `ffb926c7` exactly the four that need the fix are red, a handshake offering `permessage-deflate` or the `demo` subprotocol on a second line answered `400`, and the control, two `If-Modified-Since` lines, is `400` on both pins. The Debian figures, 343 and 349, are the Windows ones plus the same five checks, which are not platform-conditional, until the nightly measures them. The 15 more neighbours are SMTP's, from Hermod#349.

## 2026-11-27 — Hermod to `488d0fb2`: the transfer codings other than chunked (H-53)

The matrix's last ❌ for RFC 9112 was §7's other transfer codings. Before
anything was changed, the demo was asked what it does with them. `POST /echo`
answered `Transfer-Encoding: gzip, chunked`, `deflate, chunked` and
`bogus, chunked` alike with `200`, and echoed the gzip octets. The server's
parse required only that `chunked` be the final coding, removed the chunks and
handed on the rest as the content, whatever the coding before `chunked` was
called. RFC 9112, Section 6.1, says a server that receives a transfer coding it
does not understand SHOULD answer `501`. That became **H-53**.

[Hermod#354](https://github.com/Vanaheimr/Hermod/pull/354) fixes it:

- `HTTPTransferCoding` undoes `gzip`, `x-gzip` and `deflate` below the framing,
  in reverse order of application, with the decoders and per-step limits of the
  content codings.
- The server answers `501` with `Connection: close` to any other coding before
  `chunked`. That covers `compress`, which is LZW and has no BCL decoder,
  `identity`, `br` and `zstd`, which are content codings only, and any made-up
  name.
- Octets that do not decode are a `400`, whether the handler reads them or the
  server does after it. A handler that reads them gets
  `HTTPInvalidTransferCodingException`, not an empty content to act on. What
  expands past the body limit is a `413`.
- The client used to refuse every `Transfer-Encoding` but a single `chunked`,
  which was safe. It now undoes the same codings, below a content coding and a
  digest check. It reads a response whose final coding is not `chunked` to the
  close (Section 6.3, item 4) and does not reuse that connection. `chunked`
  twice, or not last, is still refused.
- Neither role applies a coding other than `chunked` when sending.

`TransferCodingDecodingTests` brings 28 tests and is the regression selection's
fifty-second name. There were 21 mutations: 20 are red, and one is equivalent.
Removing both of `HTTPServer`'s catches still ends in `400`, because the
server's read of the rest of the body fails the same way after the handler.

Also in the pin: [Hermod#352](https://github.com/Vanaheimr/Hermod/pull/352),
DKIM and ARC signing `From` whatever the configuration names. The solution
built at once; Styx stays at `a6b9f9fb`.

| | `b536fa1e` | `488d0fb2` |
|---|---:|---:|
| `Tests.HTTP.` | 2007 | **2035** |
| ↳ regression selection | 1313 | **1341** |
| ↳ WebSockets | 254 | **254** |
| CI's filter, `+ Tests.HTTPS.` | 2008 | **2036** |
| the neighbours | 4100 | **4110** |
| gate, cleartext / TLS / `--wsl` | 342 / 348 / 544 | **346 / 352 / 548** |

`h1framing` gets four checks, after the one that sends an unknown coding:

- `gzip, chunked` on `/echo` gets a `200`;
- the handler gets the content rather than the gzip;
- `bogus, chunked` gets a `501`;
- `compress, chunked` gets a `501`.

Against a demo built on `b536fa1e`, `h1framing` read 52/55. The three red were
exactly the ones that need the fix: the echoed gzip octets, and `200` for the
two codings that should be `501`. The `200` itself was there before. The Debian
figures, 347 and 353, are the Windows ones plus the same four checks, which are
not platform-conditional, until the nightly measures them. The 10 more neighbours are SMTP's, from Hermod#352.

## 2026-11-28 — Hermod to `7a868082`: HTTP Message Signatures (RFC 9421, H-54)

RFC 9421 was the matrix's last ❌. The row said "`Argus` has its own non-RFC
signature verification". That was wrong: `Argus/SignatureVerification.cs` is
a record of the HTTPS monitor, `Present`, `Valid` and `Error`, and verifies
nothing. Hermod had none of RFC 9421. `Signature-Input`, `Signature` and
`Accept-Signature` were three names in the set of fields that are lists, since
H-52, and that was all.

[Hermod#357](https://github.com/Vanaheimr/Hermod/pull/357) adds it. The model
is version-neutral, in `Hermod/HTTP/MessageSignatures/`, and
`HTTPMessageSignatureExtensions` binds it to HTTP/1.x: `builder.TrySign(...)`
on a request or a response builder, and `VerifySignature(options)` on a request
or a response.

- The components come from `RawHTTPHeader`. That is the header as it arrived,
  or, for a builder, as it will go out. So a field on two lines stays two lines
  for `bs`, and `@path` and `@query` are the request line's, undecoded.
- The scheme is the one component an origin-form request does not carry. It is
  the absolute-form target's, else the client's `RemoteURL`'s, else the
  connection's. A builder knows none of these, so it takes the scheme as an
  argument.
- Every derived component of Section 2.2 is supported, and so is every
  component parameter of Section 2.1. Every error of Section 2.5 fails the
  signature base.
- `@query-param` writes a space as `%20`, as every example in Section 2.2.8
  does. The WHATWG serializer that the section cites writes `+`.
- All six registered algorithms are in. A key has the one algorithm it is for,
  and a signature whose `alg` names another fails before it is checked.
- What a signature must cover, how old it may be and which keys may make it
  are the application's to say (Section 3.2.1). Neither the server nor the
  client signs or verifies on its own.
- `AutomaticContentCompression` no longer compresses a signed response.

`MessageSignatureTests` brings 123 tests and is the regression selection's
fifty-third name. The RFC's examples are in `RFC9421Vectors`, taken from the
RFC's text by a script that undoes the line wrapping of RFC 8792, not typed:

- every example signature base matches the RFC's octet for octet;
- every example signature verifies, RSA-PSS and ECDSA included;
- HMAC and Ed25519, which are deterministic, sign exactly as the RFC does;
- the transformations of Appendix B.4 come out valid or invalid as the RFC
  says.

On the wire, the server verifies the B.4 request sent over a raw socket, and
refuses it once its two `Accept` lines are swapped. A client signs and the
server verifies. The server signs a response with `req` components, which the
client verifies against the request it sent. That response is not compressed,
where the same content unsigned is.

There were 50 mutations, and each is red. One survived at first. Without the
check that a label in `Signature-Input` is also in `Signature`, the next check
still refused the message as `Malformed`, but for the wrong reason, so the test
now checks the reason as well.

The private key of `test-key-rsa`, in Appendix B.1.1, has primes of 1088 and
960 bits. That is a valid RSA key, but not one the BCL can import, so its
public key verifies the proxy signature of Section 4.3.

Also in the pin: [Hermod#353](https://github.com/Vanaheimr/Hermod/pull/353), whose 29 tests are the neighbours' 29 more, DKIM's `t=`, `x=`, `l=` and `q=` of an unexpected value as a permanent error and the body hashed to `l=`, and [Hermod#355](https://github.com/Vanaheimr/Hermod/pull/355)
and [#356](https://github.com/Vanaheimr/Hermod/pull/356), SSH's one-time
password over keyboard-interactive and its README, which no filter here selects. The solution built at once.
Styx stays at `a6b9f9fb`.

| | `488d0fb2` | `7a868082` |
|---|---:|---:|
| `Tests.HTTP.` | 2035 | **2158** |
| ↳ regression selection | 1341 | **1464** |
| ↳ WebSockets | 254 | **254** |
| CI's filter, `+ Tests.HTTPS.` | 2036 | **2159** |
| the neighbours | 4110 | **4139** |
| gate, cleartext / TLS / `--wsl` | 346 / 352 / 548 | **346 / 352 / 548** |

No harness checks a signature yet: RFC 9421 is something an application does,
and the demo host does not do it. Hermod#357 was measured .NET against .NET.
The RFC's own examples come from other implementations, but a peer that signs
on the wire is the open part.

## 2026-11-28 — RFC 9421 against a peer that is not .NET

Hermod#357 was measured against the RFC's examples and against itself, .NET
against .NET. The same day, `tests/signatures.sh` puts pyauth's
[http-message-signatures](https://github.com/pyauth/http-message-signatures)
2.0.1 on the other end. It is installed into `tests/thirdparty/sig-venv` and
pinned. The demo has two new routes:

- `/signatures/verify` verifies the request's signature. `@method`,
  `@authority` and `@path` must be covered, and with a body `Content-Digest`,
  which is then checked against the body. `created` is required and may be
  five minutes old. It answers `200` with the signature's name or `403` with
  the step that failed. Not `401`: that one needs a `WWW-Authenticate`
  challenge, and a signature is no auth-scheme.
- `/signatures/signed/{keyid}` signs its response over `@status`,
  `Content-Type`, `Content-Digest` and `Content-Length`.

Both use the RFC's example keys (Appendix B.1), in `Demo/DemoSignatureKeys.cs`,
and the peer holds the same ones, so neither side hands the other a key.

**41 checks per listener, 82 in all, each passed.**

- The library is first held against the RFC: four example signatures verify,
  each with one covered field changed does not, and HMAC and Ed25519 sign as
  the RFC does.
- It then signs with all five keys, `@scheme` and `@target-uri` included,
  which the demo derives from the connection. The demo verifies, and refuses
  the requests it should, each for its own reason.
- The demo signs with four keys and the library verifies. The response is not
  compressed, although the peer asks for gzip.

Seven mutations, each red:

- forcing the scheme to `http` on the TLS listener;
- dropping the digest check, the maximum age or the required components;
- resolving every key identifier to one key;
- changing `Content-Type` after signing;
- removing the server's guard that keeps a signed response uncompressed.

What the library taught:

- **It calls `@query-param` `@query-params`.** RFC 9421 §2.2.8 has no such
  name, so the library can neither sign over a query parameter nor verify a
  signature that covers one. Hermod refuses `@query-params` as an unknown
  derived component (`SignatureBaseError`). Both are pinned as checks: the
  library's refusal of `@query-param`, and the demo's of `@query-params`.
- **2.0.1 imports `typing_extensions` without declaring it.** Only
  `SupportsIndex` is used, which `typing` has had since Python 3.8. The peer
  lends it from there rather than fetching a second package.
- **It has no `req`**, so the demo's signed response covers nothing of the
  request. Hermod's own `MessageSignatureTests` cover `req`, and no peer here
  does.

Neither finding was reported upstream.

Measured on Windows (Python 3.14.5, cryptography 50.0.2) and, for the peer
alone, on Debian in WSL (Python 3.13.5). From WSL the TLS leg gets `421`
throughout. That is H-36 working, not the peer failing: the demo's certificate
does not name the Windows host's address. The driver uses `127.0.0.1`, and the
nightly runs it on `ubuntu-latest` as `signatures-peer`.

## 2026-11-28 — WebSocket from Node's and Java's own clients

The matrix of tools marked "independent WS peers beyond Autobahn" as 🟡.
websocat, `ws` and Python's `websockets` all need installing, and
`tests/interop.sh` installs nothing. Two runtimes it already drives ship a
WebSocket client of their own:

- Node's global `WebSocket`, which is undici, since Node 22;
- the JDK's `java.net.http.WebSocket`.

`client.mjs` and `Client.java` now talk to `/ws` on the HTTP port, the
RFC 9110 §7.8 Upgrade path. Each makes six checks:

- the `echo` subprotocol;
- a text message;
- a message with two-, three- and four-octet UTF-8;
- 256 octets of binary;
- a message past 65535 octets, which takes the 64-bit payload length;
- a clean close with 1000.

Java sends the large message in three fragments. undici offers
permessage-deflate, and the server accepts it as
`permessage-deflate; client_no_context_takeover; server_no_context_takeover`,
so Node's checks run compressed in both directions.

**interop 77/77 + 3 skips, up from 65; `--wsl` 560/560 over 12/12, up from
548.**

The falsification was one mutation of the demo's echo: a text message lost or
gained a character, and a binary message lost its first octet. It turned eight
of the twelve red, four on each client. The subprotocol and the close do not
depend on the echo, and stayed green.

## 2026-12-05 — Pin Hermod 271cb978 and Styx e1b3feee, and h1bench's upload

Hermod `7a868082` → `271cb978`, 46 merges and direct commits; Styx `a6b9f9fb`
→ `e1b3feee`. Most of Hermod's are SMTP's, SSH's and ACME's. Four reach the
HTTP/1.x stack:

- `059b08a4` gives a request body two limits. `MaxHTTPBodySize` is what a
  handler that reads `HTTPBodyStream` may be sent, 64 bits and 4 GiB by
  default. `MaxBufferedHTTPBodySize` is what `HTTPBody` holds in memory, 8 MiB.
  `Content-Length` may be any number of 64 bits (RFC 9110 §8.6), and a `413`
  says in `maximumBytes` which limit the body went over.
- `081eeca4` reads a body its handler left unread and throws it away, up to
  `MaxDiscardedHTTPBodySize`, 1 MiB, to keep the connection. Beyond that the
  response says `Connection: close` and the connection ends, as RFC 9112 §9.6
  has it. Until then the rest was read to its end, gigabytes if the limit
  allowed them.
- [Hermod#361](https://github.com/Vanaheimr/Hermod/pull/361) lets the
  WebSocket client, and SSH over WebSocket, go through a forward proxy with
  `CONNECT` (RFC 9110 §9.3.6). `HTTPClient` does not offer it.
- [Hermod#373](https://github.com/Vanaheimr/Hermod/pull/373),
  [#374](https://github.com/Vanaheimr/Hermod/pull/374) and
  [#378](https://github.com/Vanaheimr/Hermod/pull/378) decide about a second
  WebSocket connection of the same identity, admit only a request that was
  parsed, and have the client try again after a `409`'s `Retry-After`.

Measured on the pinned commits:

| | before | now |
|---|---:|---:|
| `Tests.HTTP.` | 2158 | **2197** |
| the regression selection | 1464 | **1464** |
| WebSockets | 254 | **270** |
| the filter CI gates on | 2159 | **2198** |
| the neighbours | 4139 | **4370** |
| gate, cleartext / TLS / `--wsl` | 346 / 352 / 560 | **346 / 352 / 560** |
| `tests/signatures.sh` | 82/82 | **82/82** |

The 39 more under `Tests.HTTP.` are `HTTPBodyLimitsTests`, `ForwardProxyTests`
and `DefaultLoggingPathTests`, and sixteen WebSocket tests for the duplicate
connections. None of these fixtures is in the regression selection, which stays
at 1464. Most of the 231 more neighbours are SMTP's: address literals, SPF
macros, MTA-STS, DANE, TLS-RPT and the case of a local part. A few are DNS's,
TCP's and HTTP/3's, for a socket that systemd hands over and for QPACK.

**h1bench's upload had broken.** `tests/h1bench` posts 64 MiB to `/sink`, which
reads `HTTPBody`. It raised `MaxHTTPBodySize` to let that through, and since
`059b08a4` that is the limit for streaming, not for buffering. The 8 MiB of
`MaxBufferedHTTPBodySize` refused the body, and the client saw no response at
all: `status 0`. h1bench now raises both. It is not in the gate, so nothing
else would have said so.

**The first measurement was not clean.** It ran beside eight test runs of
other sessions, with the CPU at 97 %. Three NUnit tests went red, and six of the
TLS leg's checks, and every one of them waits on a deadline:

- a QUIC handshake within its timeout;
- a header deadline of 500 ms;
- an mDNS refresh at 80 % of a lifetime;
- a TLS response within the harnesses' one-second read window.

The three tests then passed on their own, three times each and still under
load, and the regression selection passed whole. The TLS leg failed twice more,
with five testhosts of other sessions beside it, each time on other checks;
`h1conn`'s first two were among them every time, which is too regular to wave
away. So the question went to the pins themselves, under the same load: the old
ones, Hermod `7a868082` with Styx `a6b9f9fb`, at 94 % CPU, and right after them
the new ones, three times in a row. All four runs were green, 352/352. What
fails is the load, not the pin. The figures above are from those runs, with
`Tests.HTTP.` and the neighbours run again whole.

The old Hermod does not build beside the new Styx: Styx's tests now want
`NUnit3TestAdapter` 6.4.0 and Hermod's at `7a868082` 6.3.1, which NuGet refuses
as a downgrade (NU1605). An A/B between two Hermod pins moves Styx with it.

**Pins.** Styx moved by eight commits: no compiler warnings left, a
copy-on-write `ConcurrentList`, a tokenizer for the CLI's quotes, central
package management, `NUnit3TestAdapter` 6.4.0, and
[Styx#5](https://github.com/Vanaheimr/Styx/pull/5), `coverlet.collector` 10.1.0
→ 10.1.1, the only package that `dotnet list package --outdated` reported for
either submodule. This repository still has no NuGet references of its own. The
solution built at once; h1bench broke only when it ran.

## 2026-12-05 — The nightly's cache-tests had never been green: Node 24's fetch

The `cache-tests` job joined the nightly on 2026-11-22, and the first nightly
to run it, on 2026-11-29, was red, as was every one after it: four of 480 not
as recorded, all four `interim-*`, all four `harness_fail` with `AbortError`.
Locally they were what `tests/cache-tests-known.txt` says, `optional_fail` and
`fail`, because the proxy forwards no interim response.

The difference was Node, not Hermod. For the interim tests the suite gives
`fetch` a dispatcher of its own undici, pinned to 8.12.3, composed with an
interceptor that collects the interim responses. That interceptor speaks only
undici 8's handler API, `onResponseStart` and the rest, and forwards each call
with `?.`. Node 24's `fetch` is undici 7.30, which hands a dispatcher a handler
of the older API, `onConnect` and `onHeaders`, so every call is forwarded to a
method that does not exist. The response never reaches `fetch`, which waits for
the suite's timeout and aborts. Node 26, which this machine runs, has undici
8.12.2 in its `fetch`.

Shown with the suite's own interceptor on Node 26, handed a handler of each
API against a server that writes `102` and then `200`: the new one answered,
the old one heard nothing in three seconds, while the interceptor had collected
the `102` either way. `fetch` of undici 7.30.5 calls `dispatch` with
`onConnect`/`onHeaders`, that of 8.14.1 with `onRequestStart`/`onResponseStart`.

The nightly sets up Node 26 now, and `tests/cache-tests.sh` refuses a Node whose
`fetch` is older than undici 8, as a failure that says why rather than as a
skip, which on a runner would be green. Falsified by raising the bar to 9: Node
26 was refused, exit 1. On Node 26 all 480 are as recorded, on the pin of
`271cb978`.

## 2026-12-05 — Autobahn's memory: the CPU sizes PyPy's nursery

The suite was killed by the kernel again on 2026-12-04 (client, in 13.2) and
2026-12-05 (server, in 13.4), both `global_oom`, with `wstest` near 15 GiB. This
time the drivers' sampler gave curves: 5 400 MiB after 12.1 on the server and
4 661 on the client, where a local run has 2 476.

Hermod negotiates permessage-deflate with `client_no_context_takeover` and
`server_no_context_takeover`, always. Without context takeover autobahn's
`compress_deflate.py` makes a fresh `zlib.compressobj` and `zlib.decompressobj`
per message, malloc that PyPy's GC does not count and that is freed only when a
minor collection frees the wrapper. So the nursery size sets how much of it is
alive at once, and PyPy takes that size from the `cache size` line of
`/proc/cpuinfo`: the L2 on an AMD CPU, the L3 on an Intel one. Asked with
`PYPYLOG=gc-set-nursery-size:-` in the suite's image, with that line faked by a
bind mount: 512 KB, as here, gives 4 MB; 32 768 KB 16 MB; 49 152 KB 24 MB.

A loop doing what `wstest` does per message, 54 000 times in the image: 2 464 MiB
with the default, 7 808 MiB and rising with 16 MB, flat at 214 MiB with 1 MB.
`MALLOC_ARENA_MAX=2` changed nothing, `MALLOC_MMAP_THRESHOLD_=65536` lowered the
peak by a quarter. Whole server runs, all 481/517, the last three capped at 8 GiB
without swap so that a runaway could kill only its own container:

| `PYPY_GC_NURSERY` | after 12.1 | peak | time |
|---|---|---|---|
| `1MB` | 2 204 MiB | 2 851 MiB | 679 s |
| unset, 4 MB here | 2 621 MiB | 3 605 MiB | 959 s |
| `16MB` | 4 408 MiB | 5 578 MiB | 1 108 s |
| `24MB` | 4 025 MiB | 6 916 MiB | 750 s |

The client with `1MB`: 445/517, 2 865 MiB, 810 s, against 3 551 MiB on
2026-11-19. The times are one run each with other sessions' load beside them.

Both drivers pass `PYPY_GC_NURSERY=1MB` to the suite's container now, and print
the CPU and its `cache size` line above the memory summary. What this does not
settle: 24 MB reached 6.9 GiB here, the runner 15 GiB, and whether the red nights
were the Xeon ones their logs cannot say. The next ones will.

The 2.8 GiB left at 1 MB, which this entry left unexplained in `f21dbd4`, are
the same zlib memory. Over section 12.1 alone with `PYPYLOG=gc-collect-done`, PyPy's own heap
stayed near 25 MB in arenas and 50 MB raw-malloced, the next major collection
due at about 74 MB, while the process held 1 320 MiB in glibc's `[heap]`: the
same zlib state, behind wrappers that outlived the nursery and wait for a major
collection whose threshold does not count it. Shown by moving that threshold,
with `PYPY_GC_MAJOR_COLLECT=1.2` instead of 1.82:

| | 12.1 alone | server | client |
|---|---|---|---|
| `1MB` | 1 367 MiB | 2 851 MiB, 679 s | 2 865 MiB, 810 s |
| `1MB`, major at 1.2 | 492 MiB | 1 769 MiB, over the 1200 s cap | 1 630 MiB, 1 071 s |
| `24MB`, major at 1.2 | 4 708 MiB | | |

The server run reached 13.7 and was stopped by the driver's cap, so it has no
report. Left out for that reason: the nursery is the setting that decides, and
2.8 GiB fits any runner.

## 2026-12-15 — RFC 9849, Encrypted Client Hello: a row that says no

The question was whether this stack can do ECH. It cannot, and the matrix now
says so under "TLS & transport" rather than by leaving the RFC out. TLS here
is `SslStream`, and the reference assembly of `System.Net.Security` in .NET
11.0.1 has no ECH API: the ClientHello-related members it does have,
`SslClientHelloInfo`, `TryGetClientHelloBytes` and `GetClientHelloLength`, read
a ClientHello and do not encrypt one. No ECH support in Schannel turned up;
OpenSSL has it since 4.0, and .NET does not reach it. Since `SslStream` builds
the ClientHello, ECH cannot be layered on from outside.

The place it could come from is Hermod's own TLS 1.3 handshake engine under
`QUIC/TLS/`, which builds its ClientHello itself and already has X25519 (from
BouncyCastle), HKDF and AES-GCM, the default HPKE suite's parts. That makes it
HTTP/3's first, and the work was handed to the HTTP/3 sibling. For HTTP/1.1 it
would also take a TLS record layer over that engine, on the path the raw public
keys already take past `SslStream` on the same port.

## 2026-12-16 — Ten nights with the nursery pinned

Read from the nightly logs, 2026-12-06 to 2026-12-15, nothing downloaded.

Autobahn passed every night on both sides, 481/517 and 445/517. The suite
peaked at 2 912–3 238 MiB as the server's peer and 2 584–3 188 MiB as the
client's, against 14 516–15 147 MiB on the nights it was killed. The CPU line
added on 2026-12-05 shows seven models: AMD EPYC 7763, 9V74 and 9V45, reporting
512 or 1 024 KB, and Intel Xeon Platinum 8370C and 8573C and Xeon 6975P-C and
6973P-C, reporting 49 152, 266 240 and 491 520 KB. Without the pin those would
have meant very different nurseries; with it the peaks do not sort by CPU. The
table is in `tests/TestingAgainst_Autobahn.md`.

cache-tests ran under Node 26.13.1, whose fetch is undici 8.12.4, and read
"all 480 as recorded" every night: 285 pass, 94 yes, 101 rows in
`tests/cache-tests-known.txt`.

The one red night, 2026-12-11, was `proxies`: Docker Hub's token endpoint
answered `500 Internal Server Error` while pulling `haproxy:3.4-alpine`, before
any proxy ran. Its other twelve jobs passed, and the four nights after it were
green.

## 2026-12-16 — RFC 9849: HTTP/3 has ECH, HTTP/1.1 still does not

The HTTP/3 sibling built what the 2026-12-15 entry handed it: HPKE and
ECHConfigList ([Hermod#513](https://github.com/Vanaheimr/Hermod/pull/513)), ECH in
the handshake for the client and a shared-mode server (#514), and the
configuration from DNS, the one retry and GREASE in `Http3Client` (#517), on
Hermod master `3e81892b`. Checked here only that the three are merged and that
`Hermod/QUIC/TLS/Ech/` and its four test fixtures are on that commit; the
measurement, including a live handshake against cloudflare-quic.com, is
HTTP3ConformanceTests'. This repository's pin, `271cb978`, predates all three,
and the README's row stays ❌ for HTTP/1.1: `SslStream` still has no ECH, and
reusing the QUIC engine over TCP needs a TLS record layer nobody has written.

## 2026-12-16 — Pin Hermod 3e81892b: ECH for HTTP/3, and for HTTP/1.x a stream closed once sent

Hermod `271cb978` → `3e81892b`, 296 commits; Styx stays at `e1b3feee`, against
which the new Hermod builds with no error and no warning. Most of them are
SMTP's, DNS's (DNS Push and DSO), ACME's and the QUIC TLS engine's, where
[Hermod#513](https://github.com/Vanaheimr/Hermod/pull/513),
[#514](https://github.com/Vanaheimr/Hermod/pull/514) and
[#517](https://github.com/Vanaheimr/Hermod/pull/517) put RFC 9849 for HTTP/3.
`e494e0be` turns on .NET 11's `runtime-async=on` in every Hermod project, which
changes how every `async` method in the stack is compiled. What reaches the
HTTP/1.x stack:

- `f4edb53b`: the server disposes a response's body stream once it is sent,
  sent halfway or not at all (`HEAD`, `304`). A handler's stream, a file over
  16 MiB from `ServeStatic` among them, stayed open until the garbage
  collector came, and on Windows such a file could then be neither replaced
  nor deleted. A `ChunkedTransferEncodingStream` is left alone.
- `bc8ad0fd`: `AHTTPServer.FormatRefusal` lets the application shape the body
  of a request refused while it is read, such as an encoded `/` in a path
  segment or a header that cannot be read. The status and the closing of the
  connection stay as before.
- `0e5a8b85`: `MaxHTTPBodySize` and `BodyReadTimeout` can change while the
  server runs.
- WebSockets: continuity tokens (`fd00b64f`), with which a client replaces its
  own earlier connection of the same identity at once; the channels of an EVQI
  channel session over HTTP/1.x (`c8864578`, `0d61e346`); and `tls-alpn-01` on
  a WebSocket server's own port (`425957bc`).

Measured on the pinned commits:

| | before | now |
|---|---:|---:|
| `Tests.HTTP.` | 2197 | **2248** |
| the regression selection | 1464 | **1465** |
| WebSockets | 270 | **315** |
| the filter CI gates on | 2198 | **2249** |
| the neighbours | 4370 | **5327** |
| gate, cleartext / TLS / `--wsl` | 346 / 352 / 560 | **346 / 352 / 560** |
| `tests/signatures.sh` | 82/82 | **82/82** |
| Autobahn, server / client | 481 / 445 | **481 / 445**, peaks 3 173 / 2 935 MiB |

The 51 more under `Tests.HTTP.` are 45 WebSocket tests, `ResponseBodyStreamDisposalTests`'
five, and one in `HTTP11AuditRegressionTests` for `FormatRefusal`, which is the
one more in the selection. `ResponseBodyStreamDisposalTests` drives the server
over the wire and is the kind of fixture the selection exists for, but
`f4edb53b` did not add its name to `Hermod/HTTP1/README.md`, so it is not in
it. About 670 of the 957 more neighbours are SMTP's and about 220 DNS's.

**Two legs were red first, and neither was the pin.**

- The TLS leg read 351/352 once, with two other sessions' testhosts running
  beside it: curl's "Bearer token → 200". Run alone, the TLS curl matrix passed
  three times, 105/105, and then the whole leg 352/352.
- The `--wsl` leg read 554/560. All six were `h1peer/go`, our `HTTPClient`
  against Go's `net/http`, reading 1/7. The Go server had never started:
  `bind: address already in use` on 127.0.0.1:18080, which a container of
  another project had held for 28 hours. `tests/interop.sh` waits for the
  server's `LISTENING` line, finds none, and runs h1peer anyway, here against
  that container's Apache. On 18095, with the same h1peer build, the Go peer
  read 7/7. So the 560 is 554 from the leg and the other six from a run of
  their own.

Autobahn ran in the Linux-built clone in WSL, as the nightly does, and reached
both floors with no hard failure.

## 2026-12-16 — interop.sh: a peer server that never listened is not a verdict on our client

The pin of `3e81892b` showed `h1peer/go (1/7)` because a container of another
project held 127.0.0.1:18080 inside WSL. `tests/interop.sh` waited up to 30 s
for the Go server's `LISTENING` line, did not get it, and ran h1peer anyway,
against that container's Apache: six checks failed that our client had not
failed against Go, and the run said nothing about Go at all.

h1peer now runs only after the line has come. Without it the driver records
one failure, labelled with the cause, and puts the server's own log under it:

    ✗ h1peer/go — the go server never listened on 18080, our client not run
        listen tcp 127.0.0.1:18080: bind: address already in use exit status 1

That label is also what the gate's summary shows, as it lists only the `✗`
lines. Checked against the same container still holding the port: the leg
read 70/71 with that one line, where it had read 71/77 with six checks
blamed on the client. Node's server on 18081 took the path that runs h1peer,
7/7. The ports stay fixed; a busy one is now said, not mismeasured.

[Hermod#518](https://github.com/Vanaheimr/Hermod/pull/518) names
`ResponseBodyStreamDisposalTests` in the regression selection, fifty-four
names, 1470 tests on the branch. The figures here move when it is merged and
pinned.

## 2026-12-16 — Pin Hermod f7c9eb2a: fifty-four names in the selection

[Hermod#518](https://github.com/Vanaheimr/Hermod/pull/518) is merged, and the
pin moves from `3e81892b` to its merge, `f7c9eb2a`. Between them are only
that README and SMTP's [#516](https://github.com/Vanaheimr/Hermod/pull/516),
a postmaster in quoted form. Measured on `f7c9eb2a`:

| | `3e81892b` | `f7c9eb2a` |
|---|---:|---:|
| `Tests.HTTP.` | 2248 | **2248** |
| the regression selection | 1465, 53 names | **1470**, 54 names |
| WebSockets | 315 | **315** |
| the filter CI gates on | 2249 | **2249** |
| the neighbours | 5327 | **5346** |
| gate, cleartext | 346 | **346** |

The 19 more neighbours are #516's. No HTTP code changed, so the TLS and
`--wsl` legs, the signatures and Autobahn were not run again; they stand as
measured on `3e81892b` the same morning.

The first run of CI's filter read 2248 of 2249:
`Each_Request_On_A_KeptAlive_Connection_Gets_Its_Own_Header_Deadline` found
its connection closed before its fifth request. The test waits 200 ms before
each request against a header deadline of 500 ms, which leaves 300 ms of
margin. Two testhosts of other sessions ran beside it. It had passed in the
`Tests.HTTP.` run minutes before. Alone it passed ten times out of ten, and
the whole filter right after it passed 2249 of 2249. This is the 2026-12-05
pattern again: a deadline under load, not the pin.

**The filter our README printed had 47 names.** "The Hermod-side regression
suites" under *Build & test* is a copy of the filter in
`Hermod/HTTP1/README.md`, and nobody had copied it again since 2026-11-21:
`ClientCertificateFieldsTests`, `ContentTypeFieldTests`,
`MultipartFormDataTests`, `RepeatedFieldLinesTests`,
`TransferCodingDecodingTests`, `MessageSignatureTests` and now
`ResponseBodyStreamDisposalTests` were missing. Anyone who ran it got 47
fixtures, not the selection the coverage table counts. It is the fifty-four
now, and the line above it says that it is a copy to compare at each pin.

## 2026-12-16 — Pin Hermod 9e527b6e: an HTTP/2 test that raced

The pin moves from `f7c9eb2a` to `9e527b6e`, the merge of
[Hermod#519](https://github.com/Vanaheimr/Hermod/pull/519). It changes two
files, both in `HermodTests/HTTP2/`: `ServerWriteBatchingTests` now waits
until the answer to its ping has been sent before the handler answers, so
that the response's HEADERS and DATA can no longer go out in one write. That
was the failure on the Linux runner of #515. No library code changed, and
nothing an HTTP/1.x filter selects did either. Measured on `9e527b6e`:

| | `f7c9eb2a` | `9e527b6e` |
|---|---:|---:|
| `Tests.HTTP.` | 2248 | **2248** |
| the regression selection | 1470, 54 names | **1470**, 54 names |
| WebSockets | 315 | **315** |
| the filter CI gates on | 2249 | **2249** |
| the neighbours | 5346 | **5346** |
| gate, cleartext | 346 | **346** |

All passed on the first run. As for `f7c9eb2a`, the TLS and `--wsl` legs,
the signatures and Autobahn were not run again: the demo host is built from
the same library code as on `3e81892b`, where they were measured this morning.

## 2026-12-17 — Pin Hermod c9fd1b68: the kept-alive header deadline test gets its margin

Yesterday's flake of
`Each_Request_On_A_KeptAlive_Connection_Gets_Its_Own_Header_Deadline` is
fixed upstream in [Hermod#521](https://github.com/Vanaheimr/Hermod/pull/521),
and the pin moves from `9e527b6e` to its merge, `c9fd1b68`. The test paused
200 ms before each request against a header deadline of 500 ms. That pause is
what the deadline bounds, so 300 ms was all the margin it had. Now the pause
is 100 ms against 1 000 ms. The requests no longer stop at a fixed five; they
go on until the connection is twice the deadline old. A deadline that ran for
the whole connection therefore still fails the test, however slow the
machine. With the reset in `AHTTPServer` commented out, it failed at request
9, 1 049 ms in.

Between the pins are also SMTP's
[#520](https://github.com/Vanaheimr/Hermod/pull/520), an Argus fix, and
`a942981b`: `ATCPServer.MaxConnectionsPerAddress`. It is off by default, but
the commit also moves the point at which a connection's slot is freed, on the
accept path the demo host uses too. So this pin was measured in full, not
only the NUnit side:

| | `9e527b6e` | `c9fd1b68` |
|---|---:|---:|
| `Tests.HTTP.` | 2248 | **2248** |
| the regression selection | 1470, 54 names | **1470**, 54 names |
| WebSockets | 315 | **315** |
| the filter CI gates on | 2249 | **2249** |
| the neighbours | 5346 | **5375** |
| gate, cleartext | 346 | **346** |
| gate, TLS | 352 | **352** |
| `--wsl` | 560 | **553 + 7** |

The 29 more neighbours are SMTP's 20, from #520, and the nine
`ConnectionsPerAddressTests`.

`--wsl` read 553 of 554. Port 18080 inside WSL was held again by another
project's container, and `tests/interop.sh` said so, as it has since
yesterday: "the go server never listened on 18080, our client not run".
Before that fix, the same cause had read as one failure of our client. On
port 18095, the same h1peer build passed Go's seven of seven.

Autobahn and the signatures were not run again. The nightly runs both on this
pin tonight.

## 2026-12-17 — interop.sh: the peer servers take a port the system gives them

`tests/interop.sh` started the Go and Node peer servers on the fixed ports
18080 and 18081. On 2026-12-16 and again on 2026-12-17, a container of
another project held 18080 inside WSL, so every `--wsl` run on this machine
was red. Since yesterday it was at least red for the right reason. Both
servers already picked a free port when given none and printed it on their
`LISTENING` line; `interop.sh` now gives them none and reads the port back
from that line. With the container still on 18080, `--wsl --filter peers`
reads 77/77: Go on 35761, Node on 46187, and no server left behind.

## 2026-12-20 — Four days of a red Debian leg, and a nightly job that could not build

Nobody had looked at CI since 2026-12-16. Every push since the pin of
`3e81892b` was red on the Debian leg, and every nightly since 2026-12-17 was
red too. The pin entries of `3e81892b`, `f7c9eb2a`, `9e527b6e` and
`c9fd1b68` each said "2249" for CI's filter. That was measured on Windows,
and PLAN.md's row said "both legs". It is corrected now.

**The Debian leg: `WebSocketConnectionTokenTests`, in Debug on Linux.**
`AnEndedConnectionLeavesNothingOnTheServersToken` and
`NorDoesOneLentToAnHTTPPath` arrived with `3e81892b`. Both report "1 of 25
ended connections are still held by the server's token". In the Linux-built
clone in WSL they failed three runs of three in Debug and passed three of
three in Release. Hermod's own CI tests Release and is green. This repository
tests Debug, because the demo host is built that way, and so is red. On
Windows they pass in Debug as well, which is why no local measurement saw it.

It is always the last of the 25, index 24, and it is no longer reachable once
a 26th connection has been opened. So something holds the most recently
accepted connection until the next one comes, and only in a Debug build: the
signature of an async method's local, which a Debug build keeps for the
lifetime of the method. Clearing `client` in `ATCPServer`'s accept loop after
handing it on changed nothing: the test still failed three of three. That
was read as "not the accept loop", and it was the accept loop after all; the
next entry has the GC root.

**The nightly's `against-hermod-master`: Styx's own submodule.** Since
2026-12-16, Styx's master has had a submodule of its own,
`libs/MetrologicalCBOR.NET`. The job moved each submodule to master with
`git submodule foreach 'git fetch origin master && git checkout FETCH_HEAD'`,
which left that one uninitialized, and Styx did not compile: CS0234 on
`MetrologicalCBOR`, CS0246 on `Meter`. The step now runs
`git submodule update --init --recursive` inside each master, and the summary
lists the submodules recursively. In a fresh clone in WSL the old step leaves
it `-` (uninitialized); the new one checks out `0254082c`, and `HTTP1.slnx`
builds against Hermod master `65efa8db` and Styx master `4d5a165f` with no
error and no warning.

**cache-tests, 2026-12-19 only:** `y2038-s-maxage-2147483648` read
`setup_fail` where `pass` is recorded, one run in three, with one `retry` in
the same run. It is watched rather than recorded.

## 2026-12-20 — Pin Hermod 8c63a529 and Styx 4d5a165f: the accept loop holds no client it handed on

The GC root of the previous entry, found with `dotnet-dump` in the Linux
Debug build in WSL, with the test paused once a token source was still
reachable:

```
TcpListener's socket -> pending AcceptOperation -> CallbackNode (server token)
  -> AwaitableSocketAsyncEventArgs -> RuntimeAsyncTask<TcpClient>   (the 26th accept)
  -> RuntimeAsyncTaskContinuation -> AcceptClientsAsync's continuation
  -> TcpClient (the 25th, disposed) -> Socket -> SocketAsyncContext
  -> cached BufferMemoryReceiveOperation -> CallbackNode -> Registrations
  -> the connection's Linked1CancellationTokenSource
```

No `WebSocketServerConnection` was left on the heap, only its token source.
Hermod is built with `runtime-async=on`. A suspended method keeps what it
needs after the await in one continuation object for as long as it runs, and
unoptimised, as in Debug, that is every local, the dead ones included.
`ATCPServer.AcceptClientsAsync` was such a method. Waiting for the next
client, it still held the last one in a compiler temporary of the await. That
is why clearing `client` changed nothing. On Windows the loop held the client
as well. Only Linux's `SocketAsyncContext`, whose cached receive operation
keeps its old registration, leads on from the disposed client to the token,
so the test only failed there.

Fixed upstream in [Hermod#528](https://github.com/Vanaheimr/Hermod/pull/528):
each accept runs in `AcceptClientAsync`, a call of its own, and the loop only
calls it. Its regression test, `Tests.TCP.AcceptLoopRetentionTests`, asks for
the client itself, so it fails on Windows too: without the fix, Debug, "1 of
3 clients of ended connections are still reachable", three runs of three. In
Release it passes either way, so Hermod's CI cannot see it go red, and our
CI's filter does not reach `Tests.TCP`. The token tests are what this
repository's Debian leg runs. In the Linux Debug build they failed three runs
of three before the fix and passed three of three after. The full Hermod
suite, Debug, Windows, `TestCategory!=LiveDNS`: 9 894 passed, 1 skipped.

Hermod's master needs Styx's master since
[Hermod#524](https://github.com/Vanaheimr/Hermod/pull/524), for the
`MetrologicalCBOR` namespace, so Styx moves from `e1b3feee` to `4d5a165f`,
with its own submodule `libs/MetrologicalCBOR.NET` at `0254082c`. CI and the
nightly check out `submodules: recursive` and get it. `tests/http-garden`'s
Dockerfile clones Styx itself and did not, and now runs
`git submodule update --init --recursive` after the checkout.

| | `c9fd1b68` | `8c63a529` |
|---|---:|---:|
| `Tests.HTTP.` | 2248 | **2254** |
| the regression selection | 1470, 54 names | **1470**, 54 names |
| WebSockets | 315 | **315** |
| the filter CI gates on | 2249 | **2255** |
| the neighbours | 5375 | **5385** |
| gate, cleartext | 346 | **346** |
| gate, TLS | 352 | **352** |
| `--wsl` | 553 + 7 | **560** |

The 6 more in `Tests.HTTP.` are `HTTPBodyLimitsTests`', from `92a80d7b`: a
body nobody reads is waited for no longer than the receive timeout. That
fixture is not in the selection. The 10 more neighbours are SMTP's 9, from
[Hermod#523](https://github.com/Vanaheimr/Hermod/pull/523), and
`AcceptLoopRetentionTests`. `--wsl` is whole again: the peer servers now take
a port the system gives them, and the other project's container on 18080 no
longer matters.

CI's first run on this pin is green on both legs: 2255 of 2255 on Windows,
and on Debian 2252 passed and 2 skipped of the 2254 it counts there, the same
shape as before the token tests arrived. Reading the red runs again for that
corrects the previous entry: they did not fail two tests each. From
2026-12-16 to 2026-12-20 a red run failed one, two or all three of the
fixture's tests, two in most of them, and the last one before the fix failed
all three. `NorDoesOneWhoseLoopFailed` had failed too. The fixture passed
whole in the Linux Debug build with the fix, so the one cause covers all
three. Autobahn and the signatures were not run again.

## 2026-12-29 — Pin Hermod 499ab033 and Styx 912fe0bb: two submodules more

Hermod moves by 113 commits and Styx by five. Two of those change the layout
of this repository. Styx no longer carries MetrologicalCBOR.NET as a submodule
of its own but references it beside itself, since 2026-12-20, and Hermod's
TOTP core moved into TOTP.NET on 2026-12-28, which Hermod references the same
way. Both are submodules here now, at `02d0f14b` and `e22aef5e`, and the
Dockerfile of `tests/http-garden` clones four repositories instead of two.

That layout is also why the nightly was red every night from 2026-12-21 to
2026-12-28, in one job, `against-hermod-master`, which did not compile. The fix
of 2026-12-20 brought in each master's own submodules and was right for one
day. `git submodule foreach` moves every submodule of this repository to its
master, so the two new ones come along. That is not yet proven in CI. Nobody
looked at those eight nights, as nobody had looked at the four before.

The CI run of `0f8b433`, the last commit of the previous entry, was red too, on
Windows: `ASecondCloseSendsNoSecondCloseFrame` expected the close frame "first"
and got "second". It is a race in the server and not in the test, and most
likely the one Hermod's `c1c269a1` (2026-12-27) closes: the first close is the
close, also while the `101` is being sent. The failure was not reproduced here
before the fix.

| | `8c63a529` | `499ab033` |
|---|---:|---:|
| `Tests.HTTP.` | 2254 | **2286** |
| the regression selection | 1470, 54 names | **1472**, 54 names |
| WebSockets | 315 | **320** |
| the filter CI gates on | 2255 | **2287** |
| the neighbours | 5385 | **5800** |
| gate, cleartext | 346 | **346** |
| gate, TLS | 352 | **352** |
| `--wsl` | 560 | **560** |

Of the 32 more in `Tests.HTTP.`, 25 are `HTTPExtAPI`'s: 14 for the rights of an
API key and 11 for who gets a 401 and who a 403. Five are WebSocket tests, two
for the close above and three for TOTP logins that are none. Two are in
`HTTPServerSocketRegressionTests`, waiting for a request ends with the
server's token, and those are in the selection. The neighbours' 415
are mostly SMTP's and DNS's; they were not counted by fixture.

The image of `tests/http-garden` was built at these pins and answers a `POST`
in the Garden's format on port 80. Two comments said 443, which holds only with
`GARDEN_TLS=1`, and are corrected. The differential against the other servers
was not run.

Playwright moves from 1.63.0 to 1.66.1 in `tools/browser`. Its browsers were not
downloaded here, so the nightly runs that version first. Autobahn, the proxies,
the caching suite and the signatures were not run again either.

Three statements were corrected on the way: no script starts the Docker daemon,
although the README and the plan said so, and Traefik, listed among the
proxies, is not in `tests/proxy.sh`.

## 2026-12-29 — A red nightly opens an issue

Twelve red nights in December told nobody. The nightly has a last job now,
`report`, which runs `.github/scripts/nightly-issue.sh`: a red run opens the
issue "The nightly is red" with the jobs and the steps that failed, a further
red night adds a comment, and a green run closes it. A run stopped by hand and
a run on another branch say nothing. The workflow's token is read-only but for
this job, which may write issues.

The script reads the run's jobs and not the workflow's `needs`, and fails if
one is still running, so a job added without being listed there is noticed. It
was tried against real runs, writing nothing: the red nightly of this morning
gives the issue with `against-hermod-master`, *Build*, and a green one gives
nothing. The first version looked the open issue up with
`gh issue list --author app/github-actions` and passed against a stand-in for
`gh`. Asked about a repository that has such issues, that finds none, so every
red night would have opened another one. The lookup goes through the REST
interface instead, and was tried on an issue the bot really opened.

The nightly was then started by hand at `4de8f0b5`, and all 13 jobs are green.
`against-hermod-master` compiles again, with the two new submodules, and passes
2288 tests at Hermod's `69df81a`. `report` ran and found nothing to say, so it
has not opened an issue in earnest yet. Playwright 1.66.1 gives 27/27,
Autobahn 481 and 445, the signatures 82/82, the caching suite its 480 as
recorded and the proxies 32/32. CI on the pin passes 2287 on Windows, and on
Debian 2284 with two skipped.

A green run can still ask for something. The proxies' log had said since
2026-12-19 that HAProxy no longer lets `chunk-bws` through, a chunk size with a
space after it, and that its row should go. It is deleted. HAProxy 3.4.10, of
2026-12-17, restricts the syntax of chunk extensions, which fits the date.

## 2026-12-29 — Actions pinned to commits, a read-only token, SECURITY.md

The four actions both workflows use are pinned to commits, the same ones Hermod
pins where it uses them, with the tag beside each. They are what the tags
resolved to today, so nothing that runs has changed. `ci.yml`'s token is
read-only, as the nightly's is since `report` came. A pinned action
no longer updates itself; `ci.yml` says how to ask for the next commit.

`SECURITY.md` sends reports to Hermod's private form or to the mail address
Hermod names, because this repository has no private reporting switched on and
the stack is not here anyway.

## 2026-12-29 — Pin Hermod `8edbf63a`: what a message costs

Two changes from here are in it, both found by asking what a small request
allocates, and neither changes what is accepted or answered.

[Hermod#556](https://github.com/Vanaheimr/Hermod/pull/556): a
`ConcurrentDictionary` made without a concurrency level has a lock for every
processor. A request and its response made nine of them, so the same `GET` cost
more on a larger machine. The status code of every response was looked up by
reflection, and is in a table now.
[Hermod#561](https://github.com/Vanaheimr/Hermod/pull/561): the server split
every header section three times and filled two dictionaries with it, and does
each once now.

| Release, server side only | before | after |
|---|---:|---:|
| `GET /ping`, 4 processors | 19.6 KB | 12.6 KB |
| `GET /ping`, 16 processors | 23.5 KB | 12.6 KB |
| `GET /ping`, 64 processors | 42.1 KB | 12.6 KB |
| parsing a header section of 376 bytes, 16 processors | 22,285 bytes | 9,080 bytes |

The processor counts are `DOTNET_PROCESSOR_COUNT` on one machine. The parser was
compared before and after #561 over 60 000 generated header sections, 40 026 of
them refused, and gave the same fields and the same refusals for all. The
comparison was a script and is in neither repository.

`h1bench` did not see any of this and would not have: its parsing row calls
another overload of `TryParse` than the server does. Its rows were not measured
again.

Measured at the pin: CI's filter 2301, `Tests.HTTP.` 2300, the regression
selection 1475, WebSockets 320, the neighbours 5942, all green. The gate gives
346 over cleartext, 352 over TLS and 560 with `--wsl`. Hermod's whole suite,
10 751 tests in Release, failed two on a fully loaded machine: an SSH and a DNS
test that measure keepalive intervals, both green on their own. A run before it
failed two others, one of them HTTP's
`Request_Target_Forms_Must_Be_Handled_Before_Application_Routing`, at its three
seconds for a request; it has passed in every run since. Hermod's CI is green
for #561 on Windows and Debian.

Not run again: Autobahn, the proxies, the browsers, the caching suite, the
signatures and the image of `tests/http-garden`. The nightly runs all but the
last.

`AGENTS.md` is new, the short version of `CLAUDE.md` for any coding agent. It
holds no figures, so that a pin does not make it stale.

## 2026-12-29 — Pin Hermod `2ef9df12`: a body is allocated once

[Hermod#570](https://github.com/Vanaheimr/Hermod/pull/570), the third and last
of the changes that came from asking what a message allocates. `HTTPBody`
collected a body in a `MemoryStream`, which made arrays for three times the
body, and for five times just above a power of two. The octets go into segments
borrowed from the array pool now, and the only array made is the one the body
ends up in.

| `POST`, read as `HTTPBody`, Release, server side only | before | after |
|---|---:|---:|
| 5 octets | 34.7 KB | 18.3 KB |
| 1 MiB | 3.01 × | 1.02 × |
| 8 MiB, the default limit | 3.00 ×, 28 ms | 1.00 ×, 12 ms |
| 64 MiB | 3.00 ×, 142 ms | 1.00 ×, 105 ms |

`Content-Length` is still never taken for the size of anything, which has a test
now. The times are from a busy machine.

The pin also brings [Hermod#565](https://github.com/Vanaheimr/Hermod/pull/565),
which is not from here: the HTTP client hands an event stream over while it
arrives, chunked as well. It read a chunked one to its end first, so one without
an end never returned.

Measured at the pin: CI's filter 2357, `Tests.HTTP.` 2356, the regression
selection 1475 as before, WebSockets 320, the neighbours 6012. One of the
neighbours, an SMTP test for DANE at a smart host, failed once with a connection
broken off and passed on its own; the machine was fully loaded. The gate gives
346 over cleartext, 352 over TLS and 560 with `--wsl`. Hermod's CI is green for
#570 on Windows, Debian and macOS.

Not run again: Autobahn, the proxies, the browsers, the caching suite, the
signatures and the image of `tests/http-garden`. The nightly runs all but the
last.

## 2026-12-30 — Pin Hermod `18e3a724`: a chunk size is not a buffer size

[Hermod#575](https://github.com/Vanaheimr/Hermod/pull/575), found while the
body's buffer was changed the day before: the one other place that collects a
body took its memory by what the peer announced. `ReadAllChunks`, with which the
client reads a chunked response unless told otherwise, made a `MemoryStream` of
the size in the chunk-size line, so an answer of about 130 octets had a client
allocate up to 2 GB. The server is affected only where a handler calls
`ReadAllChunks` itself.

One `GET` with default settings, against a local server that announces a chunk
and sends five octets of it:

| announced | before | after |
|---|---:|---:|
| 64 MiB | 64.3 MiB | 0.3 MiB |
| 512 MiB | 512.3 MiB | 0.3 MiB |
| 2 GiB | 2 048.3 MiB | 0.3 MiB |

None of the drivers here could have found it. They judge an answer by what is
on the wire, and on the wire nothing was wrong.

Measured at the pin: CI's filter 2371, `Tests.HTTP.` 2370, the regression
selection 1481, WebSockets 320, the neighbours 6017. Two of the neighbours, DNS
Push and DNS Stateful Operations, failed once on a fully loaded machine and
passed three times out of three on their own. The gate gives 346 over cleartext,
352 over TLS and 560 with `--wsl`.

The TLS run reported one finding of the fuzzer first, a request line of
`OPTIONS` and 107 commas past its two seconds. It was the machine: the parser
takes 37 µs of CPU for it, less than for an ordinary request, and grows linearly
up to a million commas, while an ordinary request stood still for 454 ms in the
same measurement. That run got through 4 108 requests in its five seconds, a
later one with the same seed through 107 071, without a finding. The fuzzer
judges by the clock on the wall, so on a loaded machine a finding of kind
`deadline` is to be replayed before it is believed.

Hermod's CI is green for #575 on Windows and Debian and red on macOS, where one
HTTP/2 test, `HandlersThatOutliveTheirStreams_AreBounded`, counted 199 handlers
of 200. It had failed here with the same number the night before. The test was at
fault and not the server: the handler of a request just answered could still
hold the last place. A fix is ready for Hermod.

Not run again: Autobahn, the proxies, the browsers, the caching suite, the
signatures and the image of `tests/http-garden`. The nightly runs all but the
last.

## 2026-12-30 — Pin Hermod `c25f0481`: the test that counted 199 of 200

[Hermod#580](https://github.com/Vanaheimr/Hermod/pull/580) is the fix the entry
above speaks of. The server counts a handler until its task has ended, a little
after its response, and the test sent a request that is answered before each one
that gets stuck. With 199 stuck, the last answered one could hold the 200th
place. The answered requests come first now, and an early refusal is followed by
another try. With a server that ends its handlers 50 ms late the test failed
always, and passes; with no bound, a bound of 150, or places never given back it
still fails. No server code changed. Hermod's CI is green for it on all three
systems, macOS among them.

A second fix of the same test reached Hermod's `master` minutes later, and the
merge kept the one of #580: `c7b8bdb5` has the same tree as this pin.

The pin brings three more changes to the library. The WebSocket server takes
HTTP/3 again when it is switched off and on at once, `Http3Client` resumes a
session and can send its first request early
([Hermod#573](https://github.com/Vanaheimr/Hermod/pull/573)), and a TLS client
can note what the server answered to its ClientHello, which is off unless asked
for.

Measured at the pin: CI's filter 2375, `Tests.HTTP.` 2374, the regression
selection 1481, WebSockets 324, the neighbours 6038. The gate gives 346 over
cleartext, 352 over TLS and 560 with `--wsl`.

No run of CI's filter was green as a whole here. The first ran beside the
neighbours and failed five tests, all of them waiting for an answer between
13:21:22 and 13:22:07, when tests that passed stood still for up to 64 seconds
too. The second ran without them and failed another one, a redirect that took
2.56 s of the 2 it is allowed. All six passed three times out of three on their
own. The machine was shared with other work all the while; the neighbours, 6038
of 6038, ran beside the first.

Not run again: Autobahn, the proxies, the browsers, the caching suite, the
signatures and the image of `tests/http-garden`. The nightly runs all but the
last.

## 2026-12-30 — Pin Hermod `c2814702`: a limit on what the client holds

[Hermod#581](https://github.com/Vanaheimr/Hermod/pull/581). The client read a
response body into memory whole and nothing bounded it, chunked, with a
`Content-Length` or to the end of the connection. `MaxResponseBodySize` does
now, 64 MiB by default, on `AHTTPClient` and on `HTTPClientPool`, as the option
of the same name has done for HTTP/2 since October. The caller gets a
`ClientError`, the connection is closed, and the request is not sent again.
`DownloadAsync` and event streams are not bound by it.

Found while Hermod#575 was written, and first taken for a matter of chunked
responses alone. Reading the code for the fix showed the other two, and a
measurement with a 200 MiB answer confirmed all three. As with #575, no driver
here could have found it: none looks at what the client keeps.

**A caller that takes more than 64 MiB with a plain `GET` now gets an error**,
and has to raise the limit or use `DownloadAsync`. A body of 60 MiB with a
`Content-Length` costs 61 MiB of arrays instead of 189.

Measured at the pin: CI's filter 2391, `Tests.HTTP.` 2390, the regression
selection 1497 with its fifty-fifth name, WebSockets 324, the neighbours 6038.
The gate gives 346 over cleartext, 352 over TLS and 560 with `--wsl`. The
caching suite, which drives the changed client, gives all 480 as recorded.

No run of CI's filter was green as a whole on this machine, which ran the test
suites of several other projects at the same time. The first failed 24 and the
second 7, no test in both, and the neighbours failed 9, on time limits as far as
their messages were read. Each of them passed three times out of three on its
own. The same code had passed as a whole before the merge, in Release, 11,001
tests with one skipped, and Hermod's CI is green for it on Windows, Debian and
macOS.

Not run again: Autobahn, the proxies, the browsers, the signatures and the image
of `tests/http-garden`. The nightly runs all but the last.

## 2026-12-30 — Pin Hermod `68592233`: a chunked body has a deadline

[Hermod#582](https://github.com/Vanaheimr/Hermod/pull/582). The client read a
chunked response body with its caller's token and not with the one that
`RequestTimeout` cancels, so a server that stopped in the middle of a chunk held
it for as long as the connection stood: with a timeout of 2 seconds it was still
waiting after 20. With a `Content-Length` it had always given up.

It came to light through a counter-check of Hermod#581: with the new limit taken
out, a test that should have failed hung instead, although it had a
`RequestTimeout`.

**A chunked response that takes longer than the timeout as a whole, 120 seconds
by default, is an error now.** An event stream only has to begin within it.

The pin also brings a change to the mDNS browser, which runs one maintenance at
a time.

Measured at the pin, everything green at the first go: CI's filter 2394,
`Tests.HTTP.` 2393, the regression selection 1500, WebSockets 324, the
neighbours 6041. The gate gives 346 over cleartext, 352 over TLS and 560 with
`--wsl`, and the caching suite all 480 as recorded.

Not run again: Autobahn, the proxies, the browsers, the signatures and the image
of `tests/http-garden`. The nightly runs all but the last.

## 2027-01-02 — Pin Hermod `eec82aa9`, Styx `bfea80b5`: NUnit 5.1.0, and the year 2027

All four libraries moved: TOTP.NET to `a75e6da7` and MetrologicalCBOR.NET to
`e808e129` as well. They ask for NUnit 5.1.0 and NUnit.Analyzers 4.17.0 now, and
their copyright runs to 2027, as it does in the 24 files of this repository that
name it. This repository references no NUnit of its own.

**The pins had to wait a day for each other.** Styx had NUnit 5.1.0 first, and
`HermodTests` references `StyxTests`: with Hermod still on 5.0.0 nothing that
contains `HermodTests` was restored, `NU1605`, a package downgrade. Hermod's own
CI was red for the same reason.

What the pin brings to HTTP/1.x, among 86 commits most of which are SMTP's, DNS's
and SSH's:

- **The client has a cookie jar**, `AHTTPClient.CookieJar`, off by default
  ([Hermod#584](https://github.com/Vanaheimr/Hermod/pull/584),
  [#586](https://github.com/Vanaheimr/Hermod/pull/586)). The README's two rows on
  cookies said that Hermod keeps no store, and say now what it keeps.
- **A server has its port for itself on Windows too.** Until now somebody else
  could bind `127.0.0.1` beside a server on `0.0.0.0` and take its local clients.
- **More than 200 clients can wait on Windows** to be accepted, as many as may
  connect.
- An application can let paths through that hold a percent triplet once they are
  decoded, `AHTTPServer.MayContainPercentTriplets`. The default refuses them as
  before.
- A WebSocket client says in a close frame `1002` why it ends a connection over
  its subprotocol.

Measured at the pin: CI's filter 2481, `Tests.HTTP.` 2480, the regression
selection 1579 under fifty-seven names, WebSockets 332, the neighbours 7448. The
gate gives 346 over cleartext, 352 over TLS and 560 with `--wsl`, and the caching
suite all 480 as recorded.

**Not at the first go.** The machine was at 100 % whenever it was looked at, and:

- Two SMTP tests that allow one second took longer, and passed alone.
- Node did not answer two of the 38 smuggling probes in time. Repeated, 38/38.
- **The TLS leg was red three times, each time at other checks, and green the
  fourth.** The client got no answer, and the server logged that the header had
  not come within the 3 seconds of `--fast-timeouts`. The time goes into the
  client's handshake: on this machine .NET's `SslStream` took 4 to 23 seconds now
  and then, mostly for the first one of a process, and by then the server had
  hung up. It is not the pin. A demo built at the old one, `68592233`, and
  measured in turn with the new showed the same, 12.7 seconds at worst against
  14.6. OpenSSL's client, through Python, got its answer from both every time,
  99 of 100 handshakes within 0.13 seconds. Where in Windows the time goes was
  not found; forbidding certificate downloads did not end it.

Not run again: Autobahn, the proxies, the browsers, the signatures and the image
of `tests/http-garden`. The nightly runs all but the last.
