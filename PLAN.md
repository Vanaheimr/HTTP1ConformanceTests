# Work plan — HTTP/1.1 Conformance Tests

Derived from the state analysis in [`README.md`](README.md). Two independent
tracks:

- **Track A — this repository**: demo host, raw-wire harnesses, third-party
  suite drivers, CI.
- **Track B — the Hermod submodule**: the gaps the analysis surfaced in the
  stack itself. Each is a change under `libs/Hermod/` that goes upstream — see
  the workflow below.

**Status legend:** ✅ done · 🔶 partial · ⬜ open · ❌ broken — markers are kept
current as work proceeds.

**Current state (2026-10-30):** **A0 ✅**, **A1 ✅** (demo host, 3 listeners,
24 routes), **A2 ✅** (6 harnesses), **A3 ✅** (curl) — **346 checks green over
cleartext and 352 over TLS**. **A4 ✅** — both directions driven and gated nightly: server 481/517, client
445/517, zero hard failures either way. **A7 ✅** — five foreign clients and two
foreign servers, 77/77, nightly. **A9 ✅** — `tests/h1bench`, with Kestrel as the
control. **A10 ✅** — `tests/h1fuzz`, deterministic in the gate and exploring
nightly; it found **H-28** on its first run, ✅ fixed 2026-10-03. **A6 ✅** — the smuggling
differential: `tests/h1desync` in the gate, three implementations compared
nightly, two third-party probe suites, and Hermod added to the HTTP Garden; it
found **H-29** and **H-30**, and a MUST violation in Go's `net/http` that is
not ours to fix and is fixed on Go's `master` for 1.28. **A11 ✅** — CI per push
on two legs, nightly for both Autobahn directions. **A8 ✅** — three browser engines, **27/27** since H-10 closed; it read 24/27 before, the three failures being H-10 shown from the only vantage point that can see it. **A12 ✅** — Hermod's client cache through cache-tests, the suite behind cache-tests.fyi: **480 tests as recorded**, 5 required failures, and it found **H-44** to **H-49**, all six fixed, the four in the cache and the two in the client around it. Track B: **50 findings, all 50 fixed upstream**
and pinned here, all of them whole — H-4, H-6, H-8, H-21 and H-22 landed
together with [Hermod#43](https://github.com/Vanaheimr/Hermod/pull/43) on 2026-09-26, one commit each and the
citation sweep last so that it covered what the other four added.

| Gate | State |
|---|---|
| `dotnet build HTTP1.slnx` | ✅ 0 errors. 286 warnings, every one of them in the submodules' own projects (`Hermod`, `HermodTests`, `Styx`, `StyxTests`) and none in this repository's — this row claimed 0 warnings until 2026-10-03, which an incremental build will tell you, because one that compiles nothing reports nothing. Measured with `-t:Rebuild` |
| `tests/run-tests.sh` | ✅ 346/346 + the fuzzer's fixed-seed pass, 9/9 harnesses, ~135 s |
| `tests/run-tests.sh --tls` | ✅ 352/352, 9/9, ~270 s — six more than the cleartext leg: the ALPN check, curl's alt-svc cache and H-36's four misdirected requests have no cleartext equivalent. `h1desync` drives the cleartext listener in either leg, so its 24 are the same 24 twice |
| Hermod, the filter CI gates on (`Tests.HTTP.` + `Tests.HTTPS.`) | ✅ **2481** at `eec82aa9` (2027-01-02), measured on Windows. At `8c63a529` it was 2255 on both legs: CI's first run passed all 2255 on Windows, and on Debian 2252 with two skipped of the 2254 it counts there, as before. From `3e81892b` (2026-12-16) to `8c63a529` (2026-12-20) the Debian leg failed one, two or all three of `WebSocketConnectionTokenTests`, two in most runs: an ended connection still reachable, in a Debug build on Linux only, never in Release, which Hermod's own CI tests. `ATCPServer`'s accept loop held the last client it had accepted until the next came, which a Debug build with runtime-async does; fixed in [Hermod#528](https://github.com/Vanaheimr/Hermod/pull/528). Nobody looked at the leg for four days; see BUILD_LOG 2026-12-20. Of the rest, the Debian leg skips three marked `[Platform("Win")]`: two of H-33's in `MapFileSystemFolderTests`, a drive-relative path and an alternate data stream, and H-34's held file — this row said 832 for three pins, which is what a count nobody re-measures does. 537 before H-1, 657 at the pin before H-10, 896 before H-27's five and H-23's six, 976 before H-18's five, 981 before the 82 of 2026-10-28, 67 of them in six new fixtures, 1063 before H-35's 5 and H-7's 17 the same day, 1085 before H-13's 26 and the three of `0fff6c9c` on 2026-10-29, and 1114 before H-34's 19, 1133 before H-36's 17, 1150 before H-15's 63 and 1213 before H-14's 50 and H-39's 5, all four the same day, 1268 before H-40's 7 and H-19's 54 on 2026-10-30, 1329 before the pin of 2026-11-19, whose 80 more are 73 WebSocket tests (the close handshake, and WebSockets over HTTP/2 and HTTP/3), `NagleTests`' 4 and 3 more, and 1409 before the pin of 2026-11-20, whose 36 more are H-38's 25, H-41's 8 and 3 WebSocket tests net from `2c8a5d72`, six added and three removed, and 1445 before `62eae97e`, whose 14 more are H-38's second half: `HTTPClientDownloadTests`' 12 and 2 in `ChunkedFramingTests`, and 1459 before `832a32cc`, whose 47 more are H-37's `HTTPResourceSemanticsTests`, and 1506 before `6011efc6`, whose 24 more are H-42's: `AbsoluteFormTests`' 19 and 5 in fixtures already named, and 1530 before `cc4bd449`, whose 16 more are H-43's `StaticFileValidatorsTests`, and 1546 before `862434cc`, whose 43 more are H-5's `HTTPCacheTests` and `HTTPClientCacheTests`, and 1589 before `d27b68b0`, whose 6 more are H-44's two and four `URLHostTests` from Hermod's `IPAddress` rework, and 1595 before `810fdfbd`, whose 3 more are H-46's, and 1598 before `c9f237f7`, whose 6 more are H-47's, and 1604 before `81ab1c86`, whose 13 more are H-45's 6 and 7 WebSocket tests for certificates over QUIC, and 1617 before `0800bcc7`, whose 7 more are H-48's 5 and 2 WebSocket tests for a UDP port taken on one loopback address ([Hermod#307](https://github.com/Vanaheimr/Hermod/pull/307)), and 1624 before `51bdc7d5`, whose 7 more are H-49's, and 1631 before `002cfd29`, whose 9 more are H-50's, and 1640 before `852ec2d9`, whose 5 more are the two `SlowNetworkSimulationTests` of [Hermod#319](https://github.com/Vanaheimr/Hermod/pull/319) and three `NotificationMessageTypesTests` of the `HTTPAPI` layer, and 1645 before `3049728e`, whose 1 more is the third `SlowNetworkSimulationTests`, from [Hermod#323](https://github.com/Vanaheimr/Hermod/pull/323), and 1646 before `ff0300bb`, whose 5 more are three new fixtures from commits on Hermod's master without a PR, none of them the protocol's: `HTTPExtAPINotificationMessageTests`, `HTTPRequestCopyTests` and `COSEAlgorithmIdentifiersTests`, and 1651 before `69096a60`, whose 1 more is a third `HTTPExtAPINotificationMessageTests`, from another commit on master without a PR, and 1652 before `de34e4e5`, whose 25 more are zstd's, from [Hermod#337](https://github.com/Vanaheimr/Hermod/pull/337), in four fixtures of the regression selection, which went from 1001 to 1026 with them, and 1677 before `82a4af48`, whose 39 more are RFC 8188's `EncryptedContentCodingTests`, from [Hermod#339](https://github.com/Vanaheimr/Hermod/pull/339), outside the regression selection, and 1716 before `bd549e50`, whose 73 more are RFC 9440's 35 from [Hermod#341](https://github.com/Vanaheimr/Hermod/pull/341) and H-51's 38 from [Hermod#342](https://github.com/Vanaheimr/Hermod/pull/342), both fixtures joining the regression selection, which went from 1026 to 1099 with them, and 1789 before `e73d854c`, whose 48 more are RFC 7578's `MultipartFormDataTests`, from [Hermod#345](https://github.com/Vanaheimr/Hermod/pull/345), which joined the selection too, 1147 with them, and 1837 before `1105a05e`, which was not pinned but measured, whose 121 more are the cookies of [Hermod#347](https://github.com/Vanaheimr/Hermod/pull/347) in `HTTPCookiesTests`, already in the selection, 1268 with them, and 1958 before `ffb926c7`, whose 3 more are tests this filter had never run, named with a U+0001 this filter did not select, until [Hermod#350](https://github.com/Vanaheimr/Hermod/pull/350) gave them a `TestName` (see the README's note on `--list-tests`), 1271 in the selection with them, and 1961 before `b536fa1e`, whose 47 more are the second half of H-52, [Hermod#351](https://github.com/Vanaheimr/Hermod/pull/351): 41 in `RepeatedFieldLinesTests`, which joined the selection, one in `ClientContentDecodingTests` and five WebSocket tests, 1313 in the selection with them, and 2008 before `488d0fb2`, whose 28 more are H-53's `TransferCodingDecodingTests`, from [Hermod#354](https://github.com/Vanaheimr/Hermod/pull/354), which joined the selection, 1341 with them, and 2036 before `7a868082`, whose 123 more are RFC 9421's `MessageSignatureTests`, from [Hermod#357](https://github.com/Vanaheimr/Hermod/pull/357), which joined the selection, 1464 with them, and 2159 before `271cb978`, whose 39 more are `HTTPBodyLimitsTests`, `ForwardProxyTests`, `DefaultLoggingPathTests` and 16 WebSocket tests for a second connection of the same identity, none of them in the selection, which stays at 1464, and 2198 before `3e81892b`, whose 51 more are 45 WebSocket tests for continuity tokens and the channels of an EVQI channel session, `ResponseBodyStreamDisposalTests`' five, which drive the server over the wire and were not in the selection then, and one for `FormatRefusal` in `HTTP11AuditRegressionTests`, which makes the selection 1465, and 1470 since `f7c9eb2a`, when [Hermod#518](https://github.com/Vanaheimr/Hermod/pull/518) named the five, and 2249 before `8c63a529`, whose 6 more are `HTTPBodyLimitsTests`' for a body nobody reads, outside the selection, and 2255 before `499ab033`, whose 32 more are 25 of `HTTPExtAPI`'s, for the rights of an API key and for who gets a 401 and who a 403, five WebSocket tests, and two in `HTTPServerSocketRegressionTests`, which make the selection 1472, and 2287 before `8edbf63a`, whose 14 more are seven `HTTPExtAPIOrganizationLinkTests` and one in `HTTPExtAPIAuthTests`, three `HTTPMessageAllocationTests`, and two in `HTTPStatusCodeTests` and one in `AbsoluteFormTests`, which make the selection 1475, and 2301 before `2ef9df12`, whose 56 more are 35 `PooledBodyBufferTests` and two `HTTPMessageAllocationTests`, 18 `SSEClientStreamTests` and one in `HTTPExtAPIAuthTests`, none of them in the selection, and 2357 before `18e3a724`, whose 14 more are eight for `HTTPExtAPI` and six in `ChunkedFramingTests`, which make the selection 1481, and 2371 before `c25f0481`, whose 4 more are in `WebSocketOverHTTP3Tests`, for HTTP/3 switched off and on again at once, outside the selection, and 2375 before `c2814702`, whose 16 more are `HTTPClientResponseLimitTests`, from [Hermod#581](https://github.com/Vanaheimr/Hermod/pull/581), which joined the selection, 1497 with them, and 2391 before `68592233`, whose 3 more are in the same fixture, from [Hermod#582](https://github.com/Vanaheimr/Hermod/pull/582), 1500 with them, and 2394 before `eec82aa9`, whose 87 more are 78 for the client's cookie jar ([Hermod#584](https://github.com/Vanaheimr/Hermod/pull/584), [#586](https://github.com/Vanaheimr/Hermod/pull/586)) and one in `HTTP11AuditRegressionTests`, 1579 with them, and eight on WebSockets outside the selection. **The filter reaches neither `Tests.TCP` nor `Tests.Warden`**, so H-26's ten tests run in Hermod's CI and not in ours, and H-27's fix lives in `ATCPClient` — which is why its regression test was written through `HTTPClient` |
| ↳ `Tests.HTTP.` alone | ✅ **2480** — the missing one is all of `Tests.HTTPS.` |
| `tests/run-tests.sh --wsl` | ✅ **560/560** over 12/12 harnesses — adds the Debian curl (99), the foreign peers (A7, 77), the smuggling differential (A6, 38) and the fuzzer (A10) |
| third-party: curl | ✅ 99/99 per build over cleartext, 105/105 over TLS, two builds — 100 in the CI Debian container, see [`tests/README.md`](tests/README.md) for the conditional checks |
| third-party: Autobahn (server) | ✅ 481/517 + 36 declined, nightly, gated — the intermittent mid-case drop was **H-25**, fixed 2026-09-24 |
| third-party: Autobahn (client) | ✅ 445/517 + 72 declined, nightly, gated |
| third-party: reference peers (Go, Java, Node, Python, wget) | ✅ 77/77 + 3 skips, both directions — nightly on `ubuntu-latest`, and locally with `--wsl` |
| benchmarks | ✅ `tests/h1bench`, not a gate — see A9 for the figures and the three findings |
| parser fuzzing | ✅ `tests/h1fuzz` — fixed seed in the gate, ten minutes per target nightly; **no known findings**, ✅H-28 having been fixed and its line deleted on 2026-10-03 |
| smuggling: our differential | ✅ `tests/h1desync` 24/24 in the gate; `tests/smuggle.sh` 38/38 over 3 implementations, 10 known disagreements, nightly |
| smuggling: third-party | ✅ `tests/smuggler.sh` — smuggler 134/134 mutations, nothing found; h2csmuggler finds no h2c surface, pinned as a regression |
| third-party: RFC 9421 peer | ✅ `tests/signatures.sh` — 82/82, nightly: pyauth's http-message-signatures 2.0.1 signs and the demo verifies, the demo signs and it verifies, over both listeners |
| smuggling: http-garden | ✅ target built and contract-verified; the full 45-server differential is compiler-hours, run by hand — see [`docs/TestingAgainst_Smuggling.md`](docs/TestingAgainst_Smuggling.md) |
| third-party: proxies (A5) | ✅ five reverse proxies, 73 recorded differences, no chain poisons — and the detector is calibrated-unfired, see the write-up |
| third-party: browsers (A8) | ✅ Chromium, Firefox and WebKit — **27/27** since H-10 closed on 2026-10-03 |
| third-party: cache-tests (A12) | ✅ **480 as recorded**, nightly: 285 pass, 94 yes, 5 required failures, the other 101 results in `tests/cache-tests-known.txt` with their reasons |
| CI per push (`windows-latest` + `debian:13`) | ✅ build + Hermod tests + 9 harnesses |
| Nightly (Autobahn, both directions) | ✅ gated on floors 481 / 445 |
| Nightly (the gate's TLS leg, `windows-latest` + `debian:13`) | ✅ the `tls` job, added 2026-10-29 and green on its first run, the nightly of 2026-10-30 at `e7593f41`: 333 on Windows and 334 on Debian, the figures measured here beforehand. 326 and 327 before it existed, 330 and 331 since H-15's four checks, 333 and 334 since H-14's three, and 340 and 341 since H-40's five and H-19's two, the Debian figures in a Linux-built clone inside WSL. Until then nothing in CI drove the TLS listener |
| demo reachable from WSL containers | ✅ `--bind-any`, no firewall rule needed — unblocked A6, and A5 next |

## Upstream workflow (Track B)

Findings get **fixed in Hermod**, not just reported. Same flow as the other
Vanaheimr projects:

```bash
cd libs/Hermod
git checkout -b http1/<topic> master        # e.g. http1/missing-status-codes
# … fix + tests in HermodTests/HTTP/ …
git commit && git push -u origin http1/<topic>
gh pr create --repo Vanaheimr/Hermod
# after the merge:
cd ../.. && git submodule update --remote libs/Hermod
git commit -am "Bump Hermod to <sha>"       # pointer bump in this repo
```

Verified mechanics: the submodule sits on `master` tracking
`origin/master` at `6cbb0216`, identical to the standalone
`D:\Coding\Vanaheimr\Hermod` checkout; `gh` is authenticated as `ahzf` with SSH
for git operations. `.gitmodules` intentionally points at the **HTTPS** URL so
anonymous clones work — if a push from inside the submodule is refused, switch
only the *local* remote to SSH (`git remote set-url origin
git@github.com:Vanaheimr/Hermod.git`) and leave `.gitmodules` alone.

**Rule:** every Track B fix ships with a focused regression test in
`HermodTests/HTTP/`, and updates the support statement + verification date in
`Hermod/HTTP1/README.md` — that is the maintenance rule the stack's own README
already sets out.

Priorities: **P1** = needed for a credible HTTP/1.1 conformance claim ·
**P2** = substantial added confidence · **P3** = nice to have.

---

# Track A — this repository

## ✅ A0 · Scaffolding

| | |
|---|---|
| ✅ | `LICENSE`, `.gitattributes`, `.gitignore`, `HTTP1.slnx` |
| ✅ | `README.md` (the RFC matrix), `PLAN.md`, `CLAUDE.md`, `docs/BUILD_LOG.md` |
| ✅ | remotes `origin` / `git1` / `git2`, initial commit pushed to all three |

## ✅ A1 · Demo host

Everything downstream drives against it, so it came first. Built, running,
and every route verified with curl + a raw RFC 6455 handshake — see
[`Demo/README.md`](Demo/README.md) for the route table and the verification
transcript. Two new upstream findings fell out of building it, **H-21** and
**H-22**, both fixed and pinned on 2026-09-26 — and the workaround `/chunked`
and `/trailers` carried for the second one is gone with it.

`Demo/HTTP1.Demo.csproj` on top of `HTTPTestServer` / `HTTPServer`:

| Listener | Port | State |
|---|---|---|
| HTTP | `:8080` | ✅ cleartext — the main conformance target |
| HTTPS | `:8443` | ✅ TLS, self-signed cert generated at startup |
| WebSocket | `:8081` | ✅ `WebSocketServer` echo — the Autobahn target |

Routes, deliberately parallel to the HTTP/2 demo so the two suites stay
comparable. All ✅ and exercised by the A2 harnesses:

| Route | Exercises |
|---|---|
| `/` | baseline `GET`/`HEAD`, `Content-Length` framing, HTTP/1.0 keep-alive negotiation |
| `/echo` | request body round-trip, `POST`/`PUT`/`PATCH` |
| `/large` (128 KiB) | large fixed-length bodies |
| `/slow` (2 s) | timeouts, client patience, connection reuse after a slow response |
| `/chunked` | `Transfer-Encoding: chunked` responses incl. chunk extensions |
| `/trailers` | trailer fields after the terminal chunk |
| `/files/resource.txt` | `HEAD`, `OPTIONS`, conditional requests, `Range` → `206`/`416` |
| `/files/greeting` | content negotiation (en/de text + en JSON) + `Vary` |
| `/secret` | `401` + `WWW-Authenticate`, Basic and Bearer |
| `/search` | `QUERY` (RFC 10008), fixed-length and chunked |
| `/events` | SSE — history, `Last-Event-ID`, retry, heartbeat |
| `/expect` | `Expect: 100-continue` and `417` |
| `/redirect/{code}` | `301` `302` `303` `307` `308` — the last since H-1 landed on 2026-09-23 |
| `/status/{code}` | arbitrary status codes, for the third-party drivers |
| `/alt-svc` | RFC 7838 `Alt-Svc`, percent-encoded — since H-7, 2026-10-28 |

Also: `--fast-timeouts` shortens the read deadlines from 30 s to 3 s so the
timeout checks resolve quickly; the runner passes it.

✅ **`/ws` on the main port**, since 2026-09-24. `WebSocketUpgrade.For(...)` hands
the connection to the WebSocket server's own RFC 6455 §4.2.1 implementation —
there is deliberately no second copy of the handshake. Both HTTP listeners carry
it, so the upgrade works over cleartext and TLS; `:8081` stays as the Autobahn
fuzzingclient's target.

This was "blocked on H-16" for longer than it was blocked: Hermod grew the seam
on 2026-09-16 and the pin here only reached it on 2026-09-23, after which nobody
re-read the finding.

## ✅ A2 · Raw-wire harnesses

**223/223 checks pass over both transports** — `tests/run-tests.sh`, ~97 s
cleartext, ~300 s over TLS. It read 199 when A2 closed; twelve of the twenty-four since are the
two `308` redirect checks that H-1 unblocked, the eight `HEAD` probes that came
with H-23 — which this harness had been unable to see, the demo having
registered `HEAD` by hand on both routes it asked about — and the two for H-9's
`TRACE`. The three on the absolute-form came with H-42, the five on lists on
two lines with H-52's second half, and the four on the transfer codings with H-53. See [`tests/README.md`](tests/README.md) for the
per-harness breakdown and what the checks do and do not establish. One new
upstream finding: **H-23**, fixed on 2026-10-03 — and the harness that found
it could not see it, because the demo registered `HEAD` by hand on the two
routes it was asked about.

The original scope below is kept for reference; everything in it shipped except
the deferred items noted in `tests/README.md`.

<details><summary>original scope</summary>

The core of the repository: what no high-level client will emit. Model:
`h2attack`/`h2semantics`/`h2connect` — console apps, per-check `✓`/`✗`, one
process per scenario, driven by `tests/run-tests.ps1`.

| Harness | Covers | Spec |
|---|---|---|
| `h1raw` | diagnostic raw-socket client + wire logger (not in the pass/fail gate) | — |
| `h1syntax` | request line, field syntax, `obs-fold`, whitespace before `:`, control chars, non-canonical versions, request-target forms (origin/absolute/authority/asterisk), fragments, percent-escapes, dot segments | RFC 9112 §2–3, RFC 9110 §5 |
| `h1framing` | the §6.3 body-length algorithm as a full matrix: `Content-Length` duplicate/conflicting/overflow/signed/non-decimal, `CL`+`TE`, `TE` with `chunked` not final, unknown codings, truncated bodies, malformed chunk-size lines, chunk extensions (token/valueless/quoted/escaped/malformed), trailers incl. the forbidden list, metadata limits | RFC 9112 §6–7 |
| `h1conn` | persistence defaults per version, `Connection: close` vs. `keep-alive`, pipelining depth and ordering, chunked delimiting before the next pipelined request, invalid-leading-request close, half-close, reuse after `HEAD`/`204`/`304`, HTTP/1.0 keep-alive negotiation | RFC 9112 §9, RFC 1945 |
| `h1semantics` | `GET`/`HEAD`/`POST`/`PUT`/`DELETE`/`OPTIONS`/`QUERY`, `OPTIONS *`, `405` + `Allow`, `Expect: 100-continue` + `417`, conditional requests, `Range`/`206`/`416`/`multipart/byteranges`, negotiation + `Vary`, Basic/Bearer | RFC 9110 |
| `h1attack` | desync/smuggling vectors, slowloris (header + body), header floods, oversized request-target/field-line/field-count, chunk-metadata floods, early-abort cleanup, connection-table leaks | RFC 9112 §11.2 |
| `h1sse` | `text/event-stream` field parsing, multi-line `data`, comments, `retry`, `Last-Event-ID` replay, mid-stream abort, heartbeat | WHATWG HTML |
| `tests/run-tests.ps1` | build → start demo → run every scenario → summary, with `-NoBuild` / `-Filter` | — |

Note the split from Track B, as planned: `h1semantics` would find that
`206`/`304` are not generated automatically, which was **by design** (🔵 in the
matrix) — the demo's handlers implemented them, and the harness verified *the
demo*, not the library. H-37 changed that on 2026-11-20: `/files/resource.txt`
is registered with `AddResource`, and the harness measures the library there.

</details>

## ✅ A3 · curl matrix

**99/99 checks pass over cleartext and 105/105 over TLS**, wired into `tests/run-tests.sh` —
the gate stood at **279/279** (201 raw-wire + 78 curl) when this track closed,
at **303/303** since A6 added `h1desync`, at **311/311** since H-23 took the
raw-wire half to 209, at **313** cleartext / **314** over TLS since H-9's
`TRACE` probe and H-17's ALPN one, at **314** / **316** since H-7's
`Alt-Svc` on 2026-10-28, at **320** / **322** since RFC 9530's digest fields on 2026-10-29, at **320** / **326** since H-36's four misdirected requests the same day, at **324** / **330** since H-15's four on problem details, at **327** / **333** since H-14's three on links, at **334** / **340** since H-40's five on early hints and H-19's two on `Content-Disposition`, at **337** / **343** since H-42's three more on the absolute-form, at **342** / **348** since H-52's five on lists on two lines, and at **346** / **352** since H-53's four on the transfer codings. It read 257 when A3
closed; the twenty-two since are `308` joining `/redirect/{code}` once H-1
landed, the five Digest checks that H-3 made possible, four on the `/ws`
upgrade, and nine on content codings once H-2 was whole. See
[`tests/README.md`](tests/README.md#the-curl-leg).

✅ **The Debian curl leg runs too**, via `tests/run-tests.sh --wsl` → **560/560**.
That build has nghttp2 and is the more interesting witness: a client that *could*
speak HTTP/2 and does not proves ALPN negotiation in a way the Windows build
cannot. It needs the demo on `--bind-any`, which the flag does; **no firewall
rule was necessary**. Opt-in, so a plain run never widens a listener.

**This unblocks A5 and A6** — their containers need the same reachability, and
it is now one flag rather than an open question.

curl is the closest thing HTTP/1.1 has to a reference client, and the installed
build (8.21, no HTTP/2) is ideal: it cannot silently upgrade.

- `tests/curl.ps1` + `tests/curl.sh` — a matrix over `--http1.0` / `--http1.1`,
  `-I` (HEAD), `-X OPTIONS`, `--data` / `-T` (chunked upload), `-H 'Expect:'`,
  ranges, `--cookie`/`--cookie-jar`, `-u` (Basic), `--anyauth`, `--compressed`
  (which has something to negotiate against since **H-2**), `--raw`,
  `--keepalive-time`, several
  requests on one connection, `-k` against `:8443`
- assertions on both the status/body **and** the `-v` wire trace
- `docs/TestingAgainst_curl.md`

## ✅ A4 · Autobahn TestSuite · P1 · done 2026-09-23

Hermod's WebSocket README already claims 296 + 242 + 126 + 126 cases with 0
failures. Those numbers were unreproducible from a clean checkout — this
repository is where they become a command.

**Server side: done.** `tests/autobahn.sh` drives `fuzzingclient` against the
demo host's echo server on `:8081` and the nightly gates on a floor of 481 of
517, with the 36 declines being the RFC 7692 §7.1.2.1 refusals of
`server_max_window_bits=9`. The first run also found the real defect it was
built to find: the demo never offered `permessage-deflate`, which took the
score from 301 to 481 with one line.

**Client side: done 2026-09-23.** `tests/autobahn-client.sh` starts the suite in
`fuzzingserver` mode and drives `tests/autobahn-client/` — our `WebSocketClient`
— through all 517 cases: **445 passing, 72 declined, 0 hard failures**, gated on
a floor of 445 in the nightly. The 72 are sections 13.3–13.6, declined by the
suite because our client's offer is a fixed constant that never carries
`server_max_window_bits`; see min_pass in that script for the wire evidence.

- ✅ echo server for `fuzzingclient` — the demo host's `:8081`, not a separate project
- ✅ `tests/autobahn-client/` — client driver on `WebSocketClient` against `fuzzingserver`
- `tests/autobahn/fuzzingclient.json` + `fuzzingserver.json`
- `tests/autobahn.sh` (runs in WSL/Debian) + `tests/autobahn.ps1` (thin
  `wsl -d Debian` wrapper, so Windows and Linux drive the same script)
- both with and without `permessage-deflate` (sections 12/13)
- `docs/TestingAgainst_Autobahn.md`

Runs the official `crossbario/autobahn-testsuite` image under WSL/Debian's
Docker. No script starts the daemon (`service docker start`, by hand) —
WSL has no systemd, so it is not running after a reboot.

## ✅ A5 · Intermediary interop · P2 · done 2026-09-27

**Image bump 2026-10-02:** nginx 1.27→1.31, HAProxy 3.0→3.4, Envoy v1.31→v1.39
(Caddy and httpd float on their major tags and were already current). **32/32
unchanged**, and three recorded differences *disappeared* — the newer proxies
got stricter and now agree with us:

| | probe | was |
|---|---|---|
| nginx | `chunk-lf-only` | `direct=REJECT chain=TWO` — the chain split one ambiguous message into **two requests** |
| envoy | `chunk-lf-only` | `direct=REJECT chain=TWO`, likewise |
| haproxy | `cl-list-diff` | `direct=REJECT chain=NONE` |

Both `chain=TWO` rows are request-splitting gadgets that these versions no
longer produce. The lines are deleted from `tests/proxy-known.txt`, so if a
future version reintroduces one, the run fails rather than shrugging. Caddy
still differs on `chunk-lf-only` (`chain=ONE`) — its image was not bumped.

Reverse proxies are the strictest HTTP/1.1 consumers in existence, and they
are the only shape in which A6's findings are real: that work found seven
probes on which Hermod, Go and Node place the end of a message differently,
and a disagreement is only an attack when two of them are chained.

`tests/proxies/docker-compose.yml` brings up five — nginx 1.27, HAProxy 3.0,
Caddy 2, Apache httpd 2.4, Envoy 1.31 — each reverse-proxying the demo host.
All pulled, none built, which is the deliberate contrast with the HTTP Garden.
`tests/proxy.sh` drives them; the write-up is
[`docs/TestingAgainst_Proxies.md`](docs/TestingAgainst_Proxies.md).

Four measurements, and they are not equally strong:

| | what | |
|---|---|---|
| `curl` | all 99 curl checks through each chain, against 99/99 direct | every difference recorded by name, a new one fails |
| `framing` | `h1desync --observe` through each chain, against direct | says what each proxy does with an ambiguous message; recorded with its shape, and a changed shape fails |
| `poison` | the attack: send it, then ask innocent questions on fresh connections | **see the calibration below** |
| `via` | chunked bodies intact, trailers through a re-framing hop, `Connection: close` | |

**What it found.** No chain poisons a connection. Three readings are worth
keeping: `chunk-bws` — a chunk-size followed by a bare space — is forwarded by
**all five** in a shape that gets the hidden request executed, where Hermod
alone answers 400; Caddy splits `cl-te` and `te-cl` into two requests, which
is Go's `net/http` underneath it and the same behaviour A6 measured directly;
and Apache turns Hermod's 400-and-close for the chunked-twice spellings into a
500 of its own, which is only visible because **H-29** was fixed that morning.

**Since H-40 (2026-10-30)** the matrix also carries a `103` through each
chain, and RFC 9110 §15.2 asks two things of a proxy: forward it, and give
none to an HTTP/1.0 client. HAProxy and httpd do both. nginx and Envoy drop
it, each for want of one configuration line (`early_hints`,
`proxy_100_continue`). Caddy hands it to an HTTP/1.0 client. That is Go's
`net/http` again, which writes any `1xx` whatever the request's version:
measured on go1.24.4 and go1.27.3, unchanged on Go's `master`, and the second
MUST of Go's that this repository has met. Ten rows in `tests/proxy-known.txt`,
and filed as [golang/go#82743](https://github.com/golang/go/issues/82743) on 2026-10-31.

**The calibration, which matters more than the result.** A back end was built
that answers one request with two responses — the state a successful desync
leaves behind, verified on the wire — and put behind each proxy in turn. All
five discarded the upstream connection rather than pass the extra response on.
So the poison detector has never been seen to fire through any of them, and
"clean" means *"no chain here produced an attack, and these five would have
absorbed one anyway"*. A real statement about the chain, a weak one about the
origin, and it is written down as such rather than quoted as a pass.

What is **not** done from the original sketch: the reverse direction, Hermod's
`HTTPClient` through a proxy to a foreign origin. `tests/interop.sh` already
points that client at Go and Node directly, and putting a proxy between them
measures the proxy. Left out deliberately rather than forgotten.

## ✅ A6 · Request smuggling / differential fuzzing · P2 · done 2026-09-27

RFC 9112 §11.2 is the section where HTTP/1.1 implementations actually fail, and
it is also the one a single-server harness cannot test. Smuggling *is* a
disagreement — one parser reads one message where the next reads two — so
`h1attack` answering "our server cannot be desynchronised" was always a smaller
claim than it looked.

Four instruments, written up in
[`docs/TestingAgainst_Smuggling.md`](docs/TestingAgainst_Smuggling.md):

| | | |
|---|---|---|
| `tests/h1desync` | 38 ambiguously framed messages; asserts the 24 that RFC 9112 states a rule for, observes the 14 it leaves open | push gate, **24/24** |
| `tests/smuggle.sh` | the same probes against Hermod, Go `net/http` and Node `node:http`, joined on the probe id | nightly, **38/38**, 10 known disagreements |
| `tests/smuggler.sh` | [smuggler](https://github.com/defparam/smuggler) (134 Transfer-Encoding obfuscations, CL.TE and TE.CL each) and [h2csmuggler](https://github.com/BishopFox/h2csmuggler) (must find nothing) | nightly, **3/3** |
| `tests/http-garden/` | Hermod as a target in [the HTTP Garden](https://github.com/narfindustries/http-garden), which compares parse trees field by field across 45 implementations | by hand — see below |

The split between asserting and observing is the design. §6.3 item 4 states a
MUST *and* a status code for a Transfer-Encoding whose final coding is not
chunked; §6.1 says a server **MAY** reject a request carrying both
Content-Length and Transfer-Encoding "or process such a request in accordance
with the Transfer-Encoding alone" and only requires the close. Asserting a
preference on the second kind would be taste dressed as conformance, so those
probes are observed and go to the differential — which is where they belong,
because they are what a chain is built from.

**What it found.** Ten of 38 rows disagree. Three are ours and are one finding:
Hermod accepts `Transfer-Encoding: chunked, chunked`, which §6.1 forbids a
sender to produce, because `AHTTPPDU.cs:422` decides "is this chunked" from the
last coding alone — filed as **H-29**, fixed and pinned the same day
([Hermod#54](https://github.com/Vanaheimr/Hermod/pull/54)), along with **H-30**
which the fix's own verification turned up. Six are Go's, and two of those are a
MUST violation rather than a divergence: `net/http` answers the CL.TE and TE.CL
shapes with two responses and **does not close the connection**, where §6.1 says
"Regardless, the server MUST close the connection after responding to such a
request to avoid the potential attacks." Verified by hand against go1.24.4, and
on 2026-11-01 against go1.27.3, which still does it. Go had already fixed it on
its `master` for 1.28 ([golang/go#80942](https://github.com/golang/go/issues/80942),
closed 2026-08-20), so the nightly differential goes red when its Go gets there.

**The Garden is built but not fully run, and that is a cost decision rather
than an omission.** `tests/http-garden/` holds a Dockerfile on the Garden's own
pattern and `HermodGarden`, which runs Hermod on 0.0.0.0:443 and answers with
the JSON parse tree the Garden compares; `tests/http-garden.sh --contract`
verifies that contract on every run. What is not automated is the other
forty-four targets: the Garden builds every one from source with clang and
ASan, which is compiler-hours and gigabytes. `--build --with <target>` takes
them one at a time. Two limitations of our target are written down in the doc
rather than left to be discovered — Hermod's parsed headers are a dictionary,
so field order and duplicate field lines are not reportable, and an exotic
method is answered 405 rather than described.

The pin in the line above is worth one sentence: the URL this section carried
until today was `narf-industries/http-garden`, which does not exist. The
organisation is `narfindustries`, no hyphen, and the wrong URL made `git clone`
hang on a credential prompt rather than fail — twenty minutes spent on a
network diagnosis for a typo.

## ✅ A7 · Non-.NET reference peers · P2 · done 2026-09-26

Every interop test before this was .NET against .NET, or curl. Independent
implementations catch shared assumptions that two .NET stacks cannot — and the
*client* half had no independent witness at all, which is the asymmetry this
closes.

`tests/interop.sh` drives both directions; the peers live in `tests/peers/` and
are **stdlib-only on purpose**, so a clean checkout needs the runtimes and
nothing else — no package fetch, no lockfile, no build step.

| Peer | As client | As server |
|---|---|---|
| Go `net/http` | ✅ 12 checks | ✅ `server.go`, 7 checks via `tests/h1peer` |
| Node `node:http` | ✅ 12 checks, and 6 with its own `WebSocket` (undici) | ✅ `server.mjs`, 7 checks via `tests/h1peer` |
| Java `java.net.http` | ✅ 11 checks (+1 skip), and 6 with `java.net.http.WebSocket`, one of them a known JDK deviation pinned on the JDKs that have it | — the JDK ships no HTTP server worth pointing at |
| Python `http.client` | ✅ 11 checks (+1 skip), one of them a known CPython deviation pinned rather than passed | — the stdlib cannot frame chunked itself, so a Python server would be testing our framing rather than Python's |
| `wget` | ✅ 5 checks | — |
| Rust `hyper` | ⬜ needs crates.io, which breaks "clean checkout, nothing fetched" | ⬜ same |

**77/77 checks, 3 skips**, each with its reason on the line. The skips are the
honest part: `java.net.http` and `http.client` do not expose the trailer
section, and `node:http` follows no redirects, so those say SKIP instead of
passing on something else.

Each client runs the *same* ten checks, so the matrix is comparable across
stacks: baseline, chunked body, trailers, gzip round-trip, HEAD-matches-GET,
`Range` → 206, `Accept-Ranges`, 404, redirect, connection reuse. The gzip check
decodes by hand in every language rather than letting the transport do it — Go
switches off its own transparent decompression when the header is set by hand,
so leaving it to the transport would have the four peers measuring four
different things.

Since H-40 each also reads `/early-hints` — a `103` and then the `200` — and
asks for `/` on the same connection afterwards, because a client that took the
`103` for the answer only shows it on the next request. Go, Node and Java pass;
Python's `http.client` skips `100` and no other `1xx`, so its check is pinned
as a **known CPython deviation** that expects the misreading and goes red when
it stops ([python/cpython#72756](https://github.com/python/cpython/issues/72756),
open since 2016, unchanged in 3.14 and on `main`). Java's `trailers-body` is
pinned too, and only where it has to be: the October 2026 JDK updates carry
JDK-8383439, after which `java.net.http` fails any chunked response with a
trailer section with "CR expected", so on 21.0.13 and 25.0.5 the check
expects exactly that and passes as
`trailers-body-rejected (known JDK deviation, JDK-8383439)`. The nightly's
runner took 25.0.5 on 2026-10-29, and for four nights the Java client died
after two of its checks while the job read 50/50 and then 56/56. Since
2026-11-01 a peer program that dies is a failure. Go additionally parses H-19's
`Content-Disposition` with `mime.ParseMediaType`, and `wget` adds both: it skips
the `103`, and `--content-disposition` saves under the `filename*` name.

The other direction is `tests/h1peer`: our `HTTPClient` against `server.go` and
`server.mjs` — their Content-Length framing, their chunked framing, their
trailer section collected by us, their gzip undone by ours.

**Where it runs.** Linux natively. On Windows the toolchains live in the Debian
WSL distribution, the same one the second curl build comes from, so it needs
`--wsl` for the same reason: the demo has to be bound to `0.0.0.0` for the WSL
VM to have a route to it. Direction 2 is loopback *inside* the peer
environment, crosses no VM boundary, and therefore works unchanged in CI.

**CI:** a nightly job on `ubuntu-latest`, which ships all five runtimes. Not a
push gate — the Debian container ships none of them, and a gate whose check
count moves with the runner image is worse than no gate.

## ✅ A8 · Browser interop · P2 · done 2026-09-27

Every other consumer here was written to be a test. A browser was not, and it
is the least forgiving HTTP/1.1 consumer in daily use.

`tools/browser/interop.mjs` drives **Chromium, Firefox and WebKit** through
Playwright; `tests/browser.sh` is the driver. The battery runs *in the demo's
own `/` document*, so every fetch, `EventSource` and `WebSocket` is a
same-origin request from a real page — the only arrangement in which CORS,
connection reuse and Resource Timing mean anything. Write-up:
[`docs/TestingAgainst_Browsers.md`](docs/TestingAgainst_Browsers.md).

**27 checks, 24 pass**, all three engines agreeing on every one.

Four of the nine are things no other driver here can establish: the browser
naming the protocol itself (`performance.nextHopProtocol` = `http/1.1`, its
verdict rather than ours), a real `EventSource` rather than a read of the SSE
body, `connectStart === connectEnd` as the browser's own account of keep-alive,
and CORS — which curl cannot test at all, because curl simply sends the
request and is answered.

**The three failures were one finding, and it was H-10 — closed 2026-10-03,
so this now reads 27/27 and `tests/browser-known.txt` is empty.**

What it was: the demo's `/cors` route sets `Access-Control-Allow-Origin`, so the
simple cross-origin GET worked. A POST with a custom header is not simple — the
browser sends an `OPTIONS` preflight, and nothing answered it (`405`,
`Allow: GET, POST`), while the identical POST from curl was answered 200.

`OPTIONS` is *still* deliberately not registered on that route, and that is now
the point rather than the gap: the preflight is answered by `HTTPCORSPipeline`
ahead of routing, which is the only place it can be answered. A hand-written
`OPTIONS` handler there would prove nothing about the mechanism — the same
reasoning that kept it unregistered while the gap was open.

This is the track's whole justification in one line: three engines agreed on a
defect that curl, the raw-wire harnesses, the foreign peers and five reverse
proxies all structurally could not see, because none of them sends a preflight.

**Deviation from the sketch above, stated rather than quiet:** bash plus a
Node module, not `tools/browser-interop.ps1`. This repository removed its
PowerShell runners on purpose — two implementations of one runner produce two
numbers that look like agreement, and the sibling projects paid for that
twice. What was taken from the HTTP/2 script is its good idea: the page runs
the battery and reports a verdict, rather than the driver scraping a DOM and
guessing when the run finished.

## ✅ A9 · Benchmarks · P3 · done 2026-09-26

`tests/h1bench`, model: `h2bench`. Not a gate and not in CI: it is the baseline
an optimisation has to beat, and the thing to re-run before believing one
worked. Client and server share one process over loopback, so every figure
covers both roles.

Measured 2026-09-26, 16-core Windows box, .NET 10.0.12, Release:

| | |
|---|---|
| request header parsing | **48,795 parses/s**, **18,696 bytes allocated** per parse of a 376-byte header |
| chunked coding | **2,225 MiB/s** encode, **1,921 MiB/s** decode |
| small GET, one client | **~5,000 req/s** at 1, 8 and 64 concurrent — flat, because one client is one connection |
| small GET, a client each | **21,657 req/s** at 8, **20,245** at 64 · p50 0.29 ms / 2.07 ms |
| 64 MiB download | **987 MiB/s**, 3.00× the payload allocated |
| 64 MiB upload | **958 MiB/s**, 3.01× the payload allocated |
| request on a kept-open connection | p50 **0.197 ms** |
| **control**: .NET `HttpClient` → Hermod | p50 **0.240 ms** |
| **control**: .NET `HttpClient` → Kestrel | p50 **0.252 ms** |

**Since `8edbf63a` (2026-12-29)** the server parses that header with 9,080
bytes, where 16 processors took 22,285, and a small `GET` costs its side 12.6 KB on any number
of processors, where it cost 19.6 KB on 4 and 42.1 KB on 64
([Hermod#556](https://github.com/Vanaheimr/Hermod/pull/556),
[#561](https://github.com/Vanaheimr/Hermod/pull/561)). Since `2ef9df12`, the
same day, a body read as `HTTPBody` is allocated once and not three times
([#570](https://github.com/Vanaheimr/Hermod/pull/570)). Since `18e3a724`,
2026-12-30, `ReadAllChunks`, and with it the client, takes memory for a chunk as
it arrives and not as announced
([#575](https://github.com/Vanaheimr/Hermod/pull/575)), and since `c2814702`,
the same day, it holds no more than 64 MiB of a response in memory unless told
otherwise ([#581](https://github.com/Vanaheimr/Hermod/pull/581)). The rows below are older
and were not measured again. Their parsing row is another overload of
`TryParse` than the one the server calls.

Measured again 2026-11-19, same box, .NET 11.0.0, Hermod `5dfbd920`, Release:

| | |
|---|---|
| request header parsing | **46,780 parses/s**, **18,439 bytes allocated** per parse |
| chunked coding | **2,060 MiB/s** encode, **1,716 MiB/s** decode |
| small GET, one client | **4,350 req/s** at 1, **5,328** at 8 and 64 |
| small GET, a client each | **21,248 req/s** at 8, **19,518** at 64 · p50 0.29 ms / 1.80 ms |
| 64 MiB download | **933 MiB/s**, 3.00× the payload allocated |
| 64 MiB upload | **918 MiB/s**, 3.01× the payload allocated |
| request on a kept-open connection | p50 **0.197 ms** |
| **control**: .NET `HttpClient` → Hermod | p50 **0.296 ms**, the median of seven runs (0.265–0.370) |
| **control**: .NET `HttpClient` → Kestrel | p50 **0.244 ms**, the median of the same seven (0.226–0.296) |

The throughput rows are within a run's noise of September's: a second full run
the same evening read 49,288 parses/s and 2,242 / 1,916 MiB/s, and 759 / 699
MiB/s for the 64 MiB bodies, in a run slower in every networked row. The
control is not. Kestrel was ahead in every one of the seven, and in eleven of
the twelve runs at this pin; in the twelfth, from a slower series, Hermod led
by 0.002 ms. The old pin `b8d24be3` on .NET 10.0.15, built from a worktree and
run the same evening, put Kestrel ahead in three runs of four, and Hermod ahead
by 0.003 ms in the fourth. So neither .NET 11 nor the 121 commits of the bump
made the difference: September's order did not reproduce on this machine,
whatever the pin.

Three things the numbers say that the code did not:

**Per-request latency is not a problem.** Against Kestrel on the same loopback,
in the same process, driven by the same `HttpClient`, our server was the
marginally faster of the two on 2026-09-26. On 2026-11-19 it was the
marginally slower, by about 0.05 ms at p50, and the old pin was no different.
Either way the two are in the same range. That is what a control is for: an
absolute number with nothing beside it is how "slower than I expected" becomes "slow".

**A fresh client costs 39 ms, and none of it is the connection.** Split: 38.3 ms
constructing the `HTTPClient`, 1.06 ms for its first request. One shared
`DNSClient` takes the whole thing to **0.449 ms** — 86× — which names the cause
instead of guessing at it. Filed as **H-27**, and ✅ fixed upstream on
2026-10-03: construction is now **0.009 ms**, and the shared-`DNSClient` control
no longer helps at all — 2.347 ms against 2.406 ms in the same run, where it had
been a 36-fold win. That the control stopped paying is the part that confirms the
diagnosis; the speed-up alone would not have.

**Flat throughput on one client is the protocol, not a defect.** HTTP/1.1 has no
multiplexing, so 64 callers on one connection queue: req/s stays put and latency
rises linearly, exactly as it should. Give each caller its own client and the
server does four times the work. Worth stating, because the HTTP/2 sibling has a
superficially identical curve that *is* a defect (`requestStartLock`), and the
two must not be read as the same finding.

Still open here: the external load generators (`h2load --h1`, `bombardier`,
`oha`), which would also stress keep-alive reuse and connection-table cleanup
from outside this process.

## ✅ A10 · Parser fuzzing · P3 · done 2026-09-26

`tests/h1fuzz` — a deterministic mutation fuzzer against three parsers, needing
nothing installed:

| Target | Entry point | What it promises |
|---|---|---|
| `request` | `HTTPRequest.TryParse` | a Boolean, so *any* exception is a finding |
| `response` | `HTTPResponse.TryParse` | the same, on the client's side of the wire |
| `chunked` | `ChunkedTransferEncodingStream` | to refuse malformed framing *as* malformed framing |

Roughly 1–2 million inputs per target per minute, seeded from the request,
response and chunk shapes the harnesses already use, mutated by operators
chosen for HTTP rather than for generality: bare CR and LF injection, digit
runs turned into enormous ones (`Content-Length`, chunk-size), truncation,
line duplication, and splicing two corpus entries together — the shape a
smuggling bug lives in.

**Not SharpFuzz + AFL++, which is what this section asked for.** Written down
so it is a decision and not a drift: AFL++ is a system install and Linux-only,
so a clean checkout on Windows could not run it and CI would need a package
step for a job measured in hours; and coverage-guided fuzzing has no budget at
which it is a *gate*. What is here is weaker and cheap enough to gate on —
every run is `--seed N`, every finding prints the seed and iteration that
produced it and saves the exact bytes, and `--replay <file>` reproduces it with
a stack trace. If AFL++ is ever installed, these three functions are the entry
points to instrument and the saved corpus is the seed set to hand it.

**In the gate** it runs with a fixed seed and five seconds per target, which
makes it a regression test rather than a fuzzer: the same inputs every run, so
red means this change broke something and not that today's dice were unkind.
**Nightly** it runs ten minutes per target with a seed that moves with the
date, which is where the exploring happens.

A finding is not "the parser rejected it" — that is the right answer to almost
all of this input. It is an exception the target does not promise, an input
over the deadline, or output out of all proportion to input. Findings are
deduplicated by signature: one defect reached by 386,214 inputs is one defect,
and `tests/h1fuzz/known-findings.txt` holds the ones already filed, reported
loudly but not failing the run — the same bargain `tests/autobahn.sh` strikes
with its floor. Deleting a line there is how a fix gets verified.

**First run, first finding: H-28**, in thirty seconds. ✅ Fixed on
2026-10-03, and verified the way this harness says to: the line came out of
`known-findings.txt` and the run reports **no findings at all**, where it had
been reporting that one 165,015 times per budget.

## ✅ A11 · CI · P2 · done 2026-09-23

`.github/workflows/ci.yml` runs per push on the same two legs as the sibling
repositories — `windows-latest` and a `debian:13` container — with
`fail-fast: false`, because "red on exactly one platform" is the signal a
two-leg matrix exists to produce, and in the HTTP/2 sibling that signal was a
real server bug rather than a platform quirk. Three steps: build, the pinned
Hermod's `Tests.HTTP.*`, and `tests/run-tests.sh` (7 harnesses — the curl
matrix among them, driven through the container's own curl on the Debian leg).
The `.trx` files upload on `always()` rather than `success()`: a red run is when
they matter most, and a step killed by `timeout-minutes` counts as a
*cancellation*, so `!cancelled()` would drop the evidence in exactly the case
that needs it.

`.github/workflows/nightly.yml` runs both Autobahn directions, in two jobs
rather than two steps of one, each gated on a floor: `autobahn` at 481,
`autobahn-client` at 445. Its `tls` job runs `tests/run-tests.sh --tls` on the
same two legs as `ci.yml`, because the per-push gate drives the cleartext
listener only.

What the nightly does **not** have is the proxy, smuggling and browser jobs this
section originally listed. That is not unfinished CI work — A5, A6 and A8 do not
exist to be run, and they bring their own jobs when they land.

This section also used to ask for `run-tests.ps1`. There has never been one in
this repository, and after the HTTP/2 and HTTP/3 repos each paid for keeping a
second runner — one of them with a `$Args` parameter that silently never bound,
so twelve harness labels ran one scenario twelve times and reported 48/48 —
there will not be one.

## ✅ A12 · Caching · P2 · done 2026-11-22

`tests/cache-tests.sh` — Hermod's HTTP/1.x client cache (H-5) against
[cache-tests](https://github.com/http-tests/cache-tests), the suite behind
cache-tests.fyi, about 480 tests over RFC 9111, 5861, 8246 and 9213.

The suite tests a cache standing in front of an origin: its client talks to
the cache as if it were the origin, the suite's own Node origin answers what
gets through, and a cached response is one the origin never counted. Hermod is
not a proxy, so `tests/cache-proxy/` is one: an `HTTPServer` whose every route
forwards through an `HTTPClient`, every client sharing one `HTTPClientCache`.
What it changes on the way is listed in its `Program.cs`, the one consequence
being that no interim response reaches the suite.

Each raw outcome is classified by the suite's own `determineTestResult`
(`tests/cache-proxy/classify.mjs`): required, optimal, check, setup and
dependency failures are different things, and cache-tests.fyi tells them apart.
**285 pass, 94 checks answer yes, 5 required tests fail**, against 13 to 37
for the seven proxies and the CDN the suite publishes results for. The 101
results that are not a pass or a yes are recorded with their reasons in
`tests/cache-tests-known.txt`, and the run fails on any test whose result
differs from the record, in either direction.

Calibrated twice. Without a cache (`--mode none`) 22 tests pass, so 263 are the
cache's. As a private cache, exactly the 20 shared-cache tests turn red. The
record was falsified with three mutations, each reported and each failing the
run. Nightly, in its own job. See [`docs/TestingAgainst_CacheTests.md`](docs/TestingAgainst_CacheTests.md).

**Found H-44 to H-49**, four in the cache and two in the client around it: an
`Age` list read as invalid, preconditions of the caller's own never evaluated,
delta-seconds capped at 2^31 although representable, a `HEAD` that does not
freshen the stored `GET`, `MaxNumberOfRetries` counting attempts, and a status
code above 599 refused rather than read as a `5xx`. H-44 and H-46 were fixed
the same day ([Hermod#291](https://github.com/Vanaheimr/Hermod/pull/291), [Hermod#292](https://github.com/Vanaheimr/Hermod/pull/292)), and H-47, H-45 and H-48 on
2026-11-24 ([Hermod#296](https://github.com/Vanaheimr/Hermod/pull/296), [Hermod#300](https://github.com/Vanaheimr/Hermod/pull/300), [Hermod#306](https://github.com/Vanaheimr/Hermod/pull/306)), and H-49 on 2026-11-25
([Hermod#310](https://github.com/Vanaheimr/Hermod/pull/310)). Before them, 270 tests passed, 89 checks answered yes,
6 required tests failed, and 121 results were recorded.

---

# Track B — gaps in Hermod itself

Each of these is an upstream change under `libs/Hermod/`, shipped via the
workflow above: branch → fix + regression test → PR → merge → submodule pointer
bump here.

Two of them may end as "documented as deliberately out of scope" rather than
implemented — **H-9** (`TRACE` has a real XST security history) and the
never-standardized parts of **H-5**. Everything else is a fix.

A finding is 🔶 once the fix and its regression test are merged into Hermod, and
✅ only once the submodule pointer here moves onto it: until then this repository
still builds against the pin, so nothing is verified from a clean checkout.

| | # | Gap | Spec | P | Effort | Note |
|---|---|---|---|---|---|---|
| ✅ | **H-1** | Missing status codes: `103` `308` `421` `451` `511` `208` `508`; **`425` is defined but named `NoCode`** | RFC 8297, 9110 §15.4.9/§15.5.20, 7725, 6585, 8470, 5842 | P1 | XS | **Fixed 2026-09-23, merged and pinned, [Hermod#29](https://github.com/Vanaheimr/Hermod/pull/29).** `NoCode` → `TooEarly`; 102 and 226 added alongside the seven, so the whole IANA registry is now defined rather than all-but-two. `IsNotSuccessful` was `Code < 200 && Code >= 300` — constant false for every code — and is fixed with it. 7 tests |
| ✅ | **H-2** | No content coding for HTTP/1 bodies — *decoding* was missing in both roles; the "neither compresses" half of this finding was wrong, see the note | RFC 9110 §8.4, 1952, 7932, 8878 | P1 | S→M | **Whole, 2026-09-24, merged and pinned, [Hermod#29](https://github.com/Vanaheimr/Hermod/pull/29) + [Hermod#32](https://github.com/Vanaheimr/Hermod/pull/32).** Estimated S, turned out to be four fixes. *Decoding a buffered body* (#29): `HTTPContentCoding` lifted to `HTTP/General/`, wired into `AHTTPPDU` as `DecodeBody`/`TryDecodeBody` — reverse order, unknown codings refused, 64 MiB ceiling. *Decoding a streamed one* (#32): `TryDecodeBodyStream` puts the reversal inside `HTTPBodyStream`, which is the only thing that works for chunked, close-delimited and SSE bodies; `Content-Length` has to go with `Content-Encoding` there, because the buffering loop stops reading at it. *The client* (#32): `AutomaticDecompression`, off by default, offers `br, gzip, deflate` and undoes what comes back. *The server* (#32): `AutomaticContentCompression`, off by default, on every handler at once — `SinglePageAppHandler` keeps compressing static files the better way. 43 tests; +9 curl checks here |
| ✅ | **H-3** | `HTTPDigestAuthentication` is *not* RFC 7616 — it is `Digest base64(user):base64(secret)`, no realm/nonce/qop/nc/cnonce/response | RFC 7616 | P1 | M | **Fixed 2026-09-24, merged and pinned, [Hermod#30](https://github.com/Vanaheimr/Hermod/pull/30)** — the row stayed 🔶 for a few hours after the pin had already moved past it, which is the same lapse H-16 is a monument to. It was dead code, referenced by nothing, not even the `Authorization` dispatcher. The RFC 9110 §11 framework moved from `HTTP2/` to `HTTP/Authentication/` (it was version-independent all along and said so in its own summary), which is what had made the existing correct `DigestAuthenticationScheme` unreachable from HTTP/1.x. 10 tests, and curl 8.14 authenticates with **SHA-256**. See the note on multiple challenges in `HTTP1/README.md` |
| ✅ | **H-4** | `Forwarded` not implemented (only `X-Forwarded-For`) | RFC 7239 | P2 | S | Already marked `//ToDo` at `HTTP1/Request/HTTPRequest.cs:1125`. **Fixed 2026-09-26, merged and pinned, [Hermod#43](https://github.com/Vanaheimr/Hermod/pull/43).** `ForwardedElement` and `ForwardedNode` in `HTTP/General/`, parsed and serialisable, preferred over the `X-Forwarded-For` family where both arrive (§7.4) and recorded *beside* the peer socket rather than instead of it, because all of it is hearsay (§8.1). Quote-aware out of necessity rather than taste: a quoted value may contain both the comma that separates elements and the semicolon that separates pairs — the first version of that claim in the comments blamed IPv6 and was wrong, which measuring it is what showed. A second defect found on the way and fixed with it: the existing `X-Forwarded-For` path did `.Skip(1)`, discarding the client — the one address the field exists to carry, with the socket it kept being the *immediate* peer rather than a stand-in. 17 tests |
| ✅ | **H-5** | No RFC 9111 cache (client- or server-side) | RFC 9111, 5861, 8246 | P2 | L | **Fixed 2026-11-21, merged and pinned at `862434cc`, [Hermod#286](https://github.com/Vanaheimr/Hermod/pull/286).** The client's half: `AHTTPClient.Cache` takes an `HTTPClientCache`, null by default and private by default. It stores responses to `GET`, serves fresh ones with their `Age`, revalidates stale ones, keys variants by `Vary`, honours the request's `no-cache`, `Pragma: no-cache`, `max-age`, `min-fresh`, `max-stale`, `only-if-cached` and `no-store`, serves stale within `stale-while-revalidate` and `stale-if-error` (RFC 5861), keeps an `immutable` response from a reload's revalidation (RFC 8246) and invalidates a target on a successful unsafe request. `HTTPResponse.CacheStatus` says where an answer came from. The logic moved from `HTTP2/Core/` to `HTTP/Caching/` and lost its deviations on the way, which the HTTP/2 cache had too: a fresh `must-revalidate` response revalidated anyway, a request's `max-age` ignored, `Expires: 0` left to the heuristic, a validator alone making a response storable, a `206` stored as the whole, a `304` overwriting `Content-Length` and applied whatever its entity tag, `Cache-Control` keeping the last directive, and `Vary` comparing a field's first line only. `HTTP2CachingClient` also stopped revalidating for `only-if-cached` and answering a `HEAD` from a stored `GET`. `HTTPCacheTests` (20) and `HTTPClientCacheTests` (23) join the selection as its forty-sixth and forty-seventh names, 963 with them, and `CachingClientTests` gains 3; 33 mutations, each red; the full suite 6673 passed. No harness here uses the client's cache, and the gate stayed at 337/343/539. **The server's half is out of scope by design**: Hermod is an origin, not an intermediary, and RFC 9111 is a cache's specification. Not yet measured against `cache-tests.fyi`, which tests a cache in front of its own origin, so it needs a forwarding harness here first. Originally: `HTTP2/Core/HTTPCache.cs` + `HTTPCacheControl`/`HTTPCacheDecision`/`HTTPStoredResponse` exist. Same lift as H-2, much larger. Verifiable against `cache-tests.fyi` |
| ✅ | **H-6** | No Structured Field Values parser/serializer | RFC 9651 | P2 | M | Prerequisite for most modern fields (9530, 9211, 9213, 9218, Client Hints). **Fixed 2026-09-26, merged and pinned, [Hermod#43](https://github.com/Vanaheimr/Hermod/pull/43).** Lists, Dictionaries and Items over all eight bare types, including the Date and Display String that RFC 8941 did not have; Section 4.2 parsing, Section 4.1 serialization, byte-for-byte round trips for every canonical form — which is the property RFC 9421 signatures would need. Strict on purpose: a trailing comma, a sixteenth digit, an upper-case key, an upper-case percent escape and a display string that is not valid UTF-8 all fail rather than get repaired, because two implementations that each repair a different malformed field are two implementations that disagree. Nothing uses it yet; it is the prerequisite H-13 and the rest are defined in terms of. 33 tests |
| ✅ | **H-7** | No `Alt-Svc` | RFC 7838 | P2 | S | **Fixed 2026-10-28, merged and pinned, [Hermod#161](https://github.com/Vanaheimr/Hermod/pull/161), and the third of its shape.** The grammar existed: `HTTPAlternativeService`, written for HTTP/2's ALTSVC frame, in `HTTP2/Core` where HTTP/1.x could not reach it — as H-3's authentication framework and H-11's date parser had been. It moved to `Hermod/HTTP/`, and beside it `AlternativeServices`, the field value: the alternatives in order of preference, or `clear`. Typed `Alt-Svc` on the response and its builder, `Alt-Used` on the request. The response getter joins repeated field lines before parsing, because the field is a list (RFC 9110 §5.3) and the generic typed lookup returns null for the array two lines leave. A value with nothing usable in it is refused rather than read as an empty list, which a client could not tell apart from `clear`. **The move found three departures from §3, fixed for HTTP/2 as well:** `clear` beside alternatives was skipped as an entry without `=` and the alternatives kept, where §3 has it invalidate all of them "including those specified in the same response"; `Clear` was not `clear`, although an ABNF literal is case-insensitive; and an ALPN id outside the token alphabet went out as it was, `http/1.1` where §3 wants `http%2F1.1`. 17 tests, 7 red with the three fixes reverted and one more with the generic getter. **Announcing an alternative stays the application's**, as with HSTS: it claims the origin is served there too, which only the application knows. The client records alternatives and does not act on them. **Driven with curl 2026-10-28**: the demo's `/alt-svc` announces `http%2F1.1=":8443"`, the field arrives exactly so, and neither curl build records it — curl does not percent-decode the protocol-id and matches the literal `http/1.1` instead, which is not a token. A curl deviation, reported as [curl/curl#23654](https://github.com/curl/curl/issues/23654) and pinned in the TLS leg of the curl matrix, not ours to fix; see [`tests/README.md`](tests/README.md) |
| ✅ | **H-8** | ~70 source comments still cite RFC 2616 / RFC 7230-series | — | P2 | S | Mechanical; the HTTP1 README already flags it. **Fixed 2026-09-26, merged and pinned, [Hermod#43](https://github.com/Vanaheimr/Hermod/pull/43).** 62 of 69 rewritten to each field's current defining document *and section*, taken from the IANA HTTP Field Name registry rather than from memory — 45 lookups, where being confident about 44 is not the same as being right about all of them. Seven remain deliberately: six are RFC 4918 quoting RFC 2616 in text this codebase quotes in turn, where rewriting them would misquote RFC 4918, so each of the three blocks now carries a remark naming the current reference; the seventh is inside commented-out code under `URLMapping_old/`, which is H-18's question and not this one's |
| ✅ | **H-9** | No server-side `TRACE` | RFC 9110 §9.1, §9.3.8 | P3 | XS | Token + client exist; the server never handled it. **Answered as a decision 2026-10-04, merged and pinned, [Hermod#132](https://github.com/Vanaheimr/Hermod/pull/132).** The row said "deliberately not implemented is a valid answer, but then document it" — so: §9.1 makes it a choice, every method but `GET` and `HEAD` being OPTIONAL, and §9.3.8 gives the reason not to. A `TRACE` response carries the request's own fields back, so the recipient "SHOULD exclude any request fields that are likely to contain sensitive data": a judgement about `Authorization`, `Cookie` and whatever an application invented, which a library would make once, for everybody, and wrong. Cross-Site Tracing was that mistake in the browsers of 2003. What changed is the code: **501, not 405**. §9.1 keeps 405 for a method "recognized and implemented, but not allowed for the target resource" and puts one "unrecognized or not implemented" on the 501 side — this refusal is the server's for every resource at once, and a 405 whose `Allow` named GET, HEAD and OPTIONS invited a client to look for a resource that allows `TRACE`. It sits after routing, so a registered `TRACE` handler still decides. 4 tests, 3 red before; and a probe here, which was the 405 before |
| ✅ | **H-10** | No automatic CORS preflight | WHATWG Fetch | P2 | M | `Access-Control-*` were settable, but the `OPTIONS` preflight was answered `405` — and it is the one request a handler cannot own, because routing refuses it before any handler is consulted. **Fixed 2026-10-03, [Hermod#81](https://github.com/Vanaheimr/Hermod/pull/81), three commits.** First the resource-level `OPTIONS` (RFC 9110 §9.3.7), which routing was refusing while the rejection already carried `Methods.Keys` — that alone does not fix a preflight. Then an opt-in `HTTPCORSPipeline` + `CORSPolicy` installed *ahead of* routing, which is the only place the application can take the decision back. Then the pipeline asking the router for the methods the route actually has, so `Access-Control-Allow-Methods` cannot promise what no handler answers. **Demonstrated closed by A8: 27/27, up from 24/27**, all three engines, and `tests/browser-known.txt` is now empty — deleting a line there is how the fix was verified, not an assertion here |
| ✅ | **H-11** | Obsolete HTTP-date formats (RFC 850, asctime) were not parsed, and the general parser named no culture either | RFC 9110 §5.6.7 | P3 | XS | Recipients **MUST** accept all three. **Fixed 2026-10-03, merged and pinned, [Hermod#97](https://github.com/Vanaheimr/Hermod/pull/97).** The parser is `HTTPDate` in `Hermod/HTTP/` rather than `HTTP1/`, because HTTP/2 and HTTP/3 carry the same fields — and because a correct three-format parser already existed in `WebSocketClientReconnectPolicy.RetryAfter`, reachable from exactly one caller. The same shape as **H-3**, where RFC 7616 Digest was unreachable for sitting in `HTTP2/`. Two things a format string cannot do. The RFC 850 format's **two-digit year follows §5.6.7's sliding window**, not the calendar's fixed pivot: `InvariantCulture`'s `TwoDigitYearMax` is 2049, so "55" is 1955 whatever year it is read in, and in 2060 that reads a timestamp five years past as one a hundred and five years past. `Now` is a parameter so the rule can be asserted rather than waited for. And the **long day name is dropped rather than matched**, because .NET validates a `dddd` against the date and the weekday it would check belongs to whichever century the pivot guessed — "Saturday, 06-Nov-55" of 2055 refused for 1955 having begun on a different day. The two formats with a four-digit year stay strict; the asymmetry has its own test. On the way out, `Last-Modified`'s serializer said `ToISO8601()`, which is not an HTTP-date at all — and nothing on the wire ever carried it, because `AHTTPPDUBuilder.cs:157` serializes every `DateTimeOffset`-valued field with the `Date` field's serializer. Measured before changing it: `Last-Modified: Thu, 01 Jan 2026 00:00:00 GMT`. It was the trap, not the bug. 14 tests |
| ✅ | **H-12** | No HSTS (`Strict-Transport-Security`) | RFC 6797 | P3 | XS | **Half wrong, and fixed 2026-10-04, merged and pinned, [Hermod#132](https://github.com/Vanaheimr/Hermod/pull/132).** `SecurityHeaderOptions` has carried the field with a two-year default for a long time — the same shape of error as H-2's "neither compresses" half. What was missing is the **value**: nothing could read the field, and nothing checked what was written into it. `StrictTransportSecurity` now lives in `Hermod/HTTP/`, version-neutral as `HTTPDate` is, with a typed response field beside it. The parser is strict where §6.1 is strict, because the alternative to refusing a malformed policy is enforcing one nobody stated: `max-age` REQUIRED, every directive only once (a repeat refuses the whole field), names case-insensitive, order irrelevant. Permissive in exactly one place and deliberately — item 5 has an unrecognised directive ignored and the rest processed, so a directive invented in 2030 does not disable today's policy. `max-age=0` is valid and means the opposite of a policy, so refusing zero would leave a host unable to withdraw; `delta-seconds` has no upper bound, so an unrepresentable value is clamped rather than refused. 13 tests — and the one that is not about new code is the one worth having: the years-old default constant parses as two years including subdomains, the two never having been compared. **Whether to send it stays the application's, and the default stays "nothing"** |
| ✅ | **H-13** | `Content-MD5` typed (obsolete), RFC 9530 digest fields missing | RFC 9530 | P3 | S | **Fixed 2026-10-29, merged and pinned, [Hermod#164](https://github.com/Vanaheimr/Hermod/pull/164), and the fourth of H-7's shape:** `HTTPDigest` had been written for HTTP/2, in `HTTP2/Core`, where HTTP/1.x could not reach it. It moved to `Hermod/HTTP/`. `Content-Digest`, `Repr-Digest` and both `Want-` fields are typed on requests and responses, and their getters join repeated field lines into one Dictionary. `VerifyContentDigest()` checks the header section and the trailer section against the octets as they arrived, and refuses once the content coding has been undone, rather than blame the sender for the decoding. Opt-in on both ends: `AutomaticContentDigests` puts a `Content-Digest` on every response that carries content, and `VerifyDigests` has the client ask for one and check it before it decompresses — a mismatch is a `ClientError`, not a retry, the framing having been sound. **Three defects found on the way.** H-2's compression filter copied a handler's digests verbatim onto the gzipped response, digests of octets no longer sent; they are computed again now, and one that cannot be (`md5`, or a field that does not parse) keeps the response uncompressed. The grammar kept whatever it could read — `md5=:junk!:, sha-256=:…:` verified against its second half — where RFC 9651 §4.2 has a field that fails to parse ignored whole and does not let a specification loosen that; the fields are read with H-6's parser now, its first user, and that is strict for HTTP/2 as well, where two tests had pinned the lenient reading and were changed. And H-6's parser failed a Byte Sequence without its `=` padding, where §4.2.7 says it SHOULD NOT. 26 tests; five of the six fixes go red when reverted, and the sixth, the server's digest computed before its compression rather than after, stays green because the compression computes a digest it finds again — the order is not load-bearing, and the comments now say so. **One limit pinned rather than fixed:** a chunked body the client does not consume on arrival keeps no trailer section, so a digest there is `NotPresent` and a false one goes unnoticed. **Driven with curl 2026-10-29**: the demo's `/digest` puts the handler's digests on the response, and six checks in the curl matrix compare them with coreutils' digest of the octets that arrived, under gzip as well; with the fixes reverted four go red. Through the proxies, **Caddy** asks the upstream for gzip on its own, decodes it, and forwards the gzip variant's digests and `ETag` on the identity body — allowed by RFC 9110 §7.7, detected by the digests as RFC 9530 intends, and recorded as Caddy's; see [`docs/TestingAgainst_Proxies.md`](docs/TestingAgainst_Proxies.md) |
| ✅ | **H-14** | No `Link` header | RFC 8288 | P3 | S | **Fixed 2026-10-29, merged and pinned, [Hermod#182](https://github.com/Vanaheimr/Hermod/pull/182).** It adds `HTTPLink` and `HTTPLinks` in `Hermod/HTTP/`, the typed response field, `HTTPResponse.Builder.Link` to send and `HTTPResponse.Link` to read, which joins repeated field lines. A sender is held to Section 3's grammar, and parsing follows Appendix B, with one deviation written down: B.3 leaves the comma between two link-values unconsumed, which read literally ends every field after its first link, against Section 3.5. `title*` needed RFC 8187, so `HTTPExtendedValue` came with it, which is half of **H-19**. 50 tests, and seven mutations, each turning 1 to 7 of them red. Here the demo's `/pages/{n}` sends three linked pages, and three checks in the curl matrix compare the field as curl received it, `HEAD` included. Without the field all three are red, and with a `next` on the last page one is |
| ✅ | **H-15** | No Problem Details | RFC 9457 | P3 | S | **Fixed 2026-10-29, merged and pinned, [Hermod#173](https://github.com/Vanaheimr/Hermod/pull/173).** It adds `HTTPProblemDetails` in `Hermod/HTTP/`, `SetProblemDetails` for handlers and `TryParseProblemDetails` for clients. The server's own errors become problem details when `Accept` prefers them and stay `application/json` otherwise. Negotiation and JSON only are both the user's decisions. Writing it found `AcceptType.TryParse` throwing on a malformed weight, which would have cost a request its error response once the errors negotiated. Fixed in the same PR. Hermod has 63 tests in `ProblemDetailsTests`, 7 of them red with the negotiation disabled. Here there are four checks in the curl matrix, three of them red against `de9b5652`; the fourth, that an error nobody asked about stays `application/json`, is green either way. As filed: relevant for the `HTTPAPI` layer |
| ✅ | **H-16** | General HTTP server has no `Upgrade` dispatch — WebSocket is a separate listener | RFC 9110 §7.8, 9112 §9.6 | P2 | M | **Was already fixed upstream on 2026-09-16** (Hermod `3bc56fdb`, "A WebSocket can live on an HTTP path"), with its own `WebSocketOnAnHTTPPathTests`. This row described the state of a pin that had not moved since 2026-08-13; the bump of 2026-09-23 brought the fix in and nobody re-read the finding. What was genuinely left — the demo's own `/ws` route — landed 2026-09-24, with 4 curl checks and Autobahn's sections 1, 2 and 7 (64/64) driven through the upgrade |
| ✅ | **H-17** | Server did not negotiate ALPN `http/1.1` | RFC 7301 | P3 | XS | Client side was configurable; the server never offered it. **Fixed 2026-10-04, merged and pinned, [Hermod#132](https://github.com/Vanaheimr/Hermod/pull/132).** Measured with curl before and after: `ALPN: server did not agree on a protocol. Uses default.` → `ALPN: server accepted http/1.1`. Every browser and every HTTP/2-capable client sends the extension, and what they do with no answer is guess — one guessing wrong sends a connection preface to a server that has never heard of one. The list comes from the server rather than from a constant in `TCPConnection`, because that class carries the Modbus and DNS-over-TLS frontends too: `ITCPServer.TLSApplicationProtocols` defaults to none, and `AHTTPServer` overrides it with `http/1.1` **alone**. 4 tests, 3 red before — one of which measured rather than assumed, a client insisting on `h2` alone being *refused* with RFC 7301 §3.2's `no_application_protocol` rather than served HTTP/1.1 anyway. The fourth is green either way on purpose: a client sending no extension is still served. Probed here too, on the TLS leg only |
| ✅ | **H-18** | `HTTP1/Server/URLMapping_old/` alongside `URLMapping/` — two routing generations in the tree | — | P3 | S | **Not what the row said.** "~4 000 lines of probable dead code" was 2 228 lines of comment and 867 of live, load-bearing code in a directory whose name said otherwise. `62edf0a3` (2026-04-20, *"Deprecated old HTTP implementation in favour of new one!"*) had moved `URLMapping/` there and commented every file out; one came back as a copy, `HTTPStandardHandlersX`, and **the modernisation then happened to the copy** — 848 live lines of extension methods on today's `HTTPAPI`, `HTTPExtAPI` and `HTTPServer`, called by four tests in Hermod and by eight files in five other repositories, Norn among them — while the deprecated twin kept the plain name. Beside it, `URLReplacement`: the only definition of an enum that the *new* `MethodNode` and `PathNode` read. The first search for callers looked for the class name and found none, which it could not have done otherwise — extension methods are never called by the name of their class; searching for the member names found the eight. **Fixed 2026-10-04, [Hermod#138](https://github.com/Vanaheimr/Hermod/pull/138) and [Hermod#143](https://github.com/Vanaheimr/Hermod/pull/143):** the two live files moved into `URLMapping/`, `HTTPStandardHandlers` under its plain name again, the five comment-only files deleted and with them the seventh RFC 2616 citation H-8 had left. #143 took the last `X` of the rework (`HTTPRequestHandlersX` → `HTTPRequestHandlers`, which no other repository names), put the four sources that were GPL or AGPL and the seven that had no header at all under Apache 2.0, and corrected a count #138 had got wrong — the correction is **H-33**. Six files in `Hermod/IP/` stay headerless on purpose: added in 2011 as *"Some RAW IP stuff..."*, they read like the Windows SDK's raw-socket samples, and whether they are GraphDefined's to license is not something a script can establish. 5 tests, pinning the eleven entry points by name, extended type and parameter count in both directions, that each is still an extension method, and that neither class has an `X` twin; they reach the types by name, so they run against the old source and were red there |
| ✅ | **H-33** | Seven of `HTTPStandardHandlers`' eleven overloads have no caller in Hermod's tests — the file and embedded-resource serving: `MapResourceAssemblyFolder`, `MapFileSystemFolder`, `RegisterResourcesFile`, `RegisterFileSystemFile`, and all three `HTTPExtAPI` variants | RFC 3986 §5.2.4, RFC 9110 §8.3 | P2 | M | Found 2026-10-04 doing **H-18**, and first miscounted as four: it is four *methods* and seven *overloads*, because none of the three on `HTTPExtAPI` is called either, though thirteen fixtures use that class — and `HTTPExtAPI` itself only calls two of them in commented-out code. My first count had included the new fixture's own list of expected names. `HTTPStandardHandlersTests` pins their signatures; nothing exercises what they do, and Norn (three projects) and HTTPSSETests call them. **P2 rather than P3 because two of them map URLs onto the file system**, whose classic defect is a security defect, and on reading neither is obviously safe. `MapFileSystemFolder` guards against traversal with `Path.GetFullPath(Path.Combine(ResourcePath, …)).StartsWith(ResourcePath)`: without a trailing separator on `ResourcePath` that also admits a *sibling* directory sharing the prefix (`…/site` lets `…/site-secrets` through), and with a relative `ResourcePath` it refuses everything. `RegisterFileSystemFile` hands the raw URL parameters to a caller-supplied builder and opens whatever path comes back, with no guard of its own and no word in its doc comment that the caller must supply one. **Both were hypotheses from reading; the requests said something else.** `..` never arrives: the request parser answers `400` to dot-segments, `%2e`, `%2f`, `%5c`, double encoding and backslashes alike. **A colon does arrive, and that was the hole**: on Windows `C:secret.txt` is drive-relative, `Path.Combine` puts it *in place of* the root, it resolves against the current directory, and the separator-less `StartsWith` then accepts the sibling — `GET /files/C:secret.txt` answered **200 with `site-secrets/secret.txt`** whenever the current directory shared the root's prefix. Worse for being unconditional: every missing file, directory or device name was a `500` whose body was the exception message, **the absolute path on the server, for any mistyped URL**. The relative root refused everything, as read. **Fixed 2026-10-04, [Hermod#152](https://github.com/Vanaheimr/Hermod/pull/152), pinned 2026-10-28 with `b38805ec`**: root resolved once and closed with a separator, `Path.Join`, a colon refused on Windows, `404` for every miss, exceptions to the log; `MapFileSystemFolderTests`, five of its thirteen red before. Closed for what made it P2, not for what its title says: the other six overloads are still uncalled, and are **H-34** now |
| ✅ | **H-34** | Five of `HTTPStandardHandlers`' eleven overloads still have no caller in Hermod's tests: `MapResourceAssemblyFolder`, `RegisterResourcesFile`, `RegisterFileSystemFile`, and two of the three on `HTTPExtAPI`, `MapResourceAssemblyFolder` and `MapResourceAssembliesFolder` | — | P3 | S | **Fixed 2026-10-29, merged and pinned, [Hermod#163](https://github.com/Vanaheimr/Hermod/pull/163).** All eleven entry points have a caller now. Each of the five was sent raw requests before a test was written. **`RegisterFileSystemFile` had four defects:** a directory was a `500` whose body was the access-denied message with the path in it, the leak H-33 closed in `MapFileSystemFolder` and left open here; `nul` on Windows was a `200` with an empty body, because `File.Exists` was asked only when a `DefaultFile` was given and `File.OpenRead` opened the device; every file went out as `application/octet-stream`, because the content type was decided once at registration by calling the builder with empty strings, which returns the directory; and a file another process held was a `500` with the `IOException` message. Now `File.Exists` decides first, anything that is not a file is a `404`, an exception goes to the log behind an empty `500`, and the type comes from the extension of the file actually served. My own doc comment from #152 had also said the builder's parameters arrive "not URL-decoded"; they arrive decoded. **The four embedded-resource overloads had nothing wrong**, and two things a caller would not guess are written down: a manifest resource name is flat and dot-separated, so `assets/app.js` and `assets.app.js` are one resource, and nothing outside the assembly is reachable through it; and the `Hostname` parameter of six overloads is not used, because an `HTTPAPI` is bound to its hostnames when it is created. A route registered for `a.example` answers `b.example`. The parameter stays, since removing it would touch every caller. 19 tests: 12 in `RegisterFileSystemFileTests`, 6 red before, one of them `[Platform("Win")]` because `FileShare.None` keeps a reader out only there; 7 in `ResourceAssemblyHandlersTests`, green before and after. The finding as it was filed: What **H-33** left once `MapFileSystemFolder` had its fixture, less the `HTTPExtAPI` `MapFileSystemFolder`, which **H-35**'s tests call since 2026-10-28. `RegisterFileSystemFile` is the one to start with: it hands the raw URL parameters to a caller-supplied builder and opens whatever path comes back, and its doc comment, corrected in #152, now says the guard is the caller's. Whether a caller can write a safe one is what a test there would show. The two left on `HTTPExtAPI` add authentication in front, so their tests are about who is let through rather than which file — the shape H-35's `401` case already has |
| ✅ | **H-35** | `MapFileSystemFolder` never serves its `DefaultFilename`: `/files` and `/files/` are `405` | RFC 9110 §15.5.6 | P3 | XS | **Fixed 2026-10-28, merged and pinned, [Hermod#160](https://github.com/Vanaheimr/Hermod/pull/160).** Both overloads now register the folder's own URL beside `URLTemplate/{ResourceName..}`, the shape `MapResourceAssemblyFolder` always had, and with one delegate for both routes — on `HTTPExtAPI` that means one authentication check, so the index is not a way round it: `401` without credentials, on the folder's URL as on a file's. A folder without its default file answers `404`. 5 tests, all five red before. The one caller outside Hermod, BlogChargingTechnologyAPI's `/content`, has no route the new one collides with, and gets `404` where it got `405`. The finding as it was filed: Measured 2026-10-04 while writing #152's fixture, and confirmed by reading at `b38805ec`. The `HTTPAPI` overload registers only `URLTemplate/{ResourceName..}`, so the folder's own URL has no route, and the `?? DefaultFilename` in `ExportFolderDelegate` is never reached by a request. `MapResourceAssemblyFolder` registers both, the template itself and the template with the parameter, which is the shape this one is missing. A `405` is also the wrong refusal for a URL with no resource, which is `404`; that is routing's answer rather than this handler's. Functional, not security |
| ✅ | **H-36** | The TLS listener answers for origins its certificate is not valid for | RFC 9110 §7.4, §15.5.20 | P2 | S | **Fixed 2026-10-29, merged and pinned, [Hermod#167](https://github.com/Vanaheimr/Hermod/pull/167), and the fifth of H-7's shape.** `HTTPAuthority` moved to `Hermod/HTTP/`, and only its namespace changed. `AHTTPServer` takes the predicate from the certificate each connection's handshake presented. It checks every request's `Host` after parsing and before routing and the body, and answers a refused one with `421` and `Connection: close`. A cleartext connection and a request without `Host` are not checked. `AHTTPServer.IsAuthorityServed` is the trusted gateway's way out, as HTTP/2's parameter of that name is. **It is on by default, and that changed seven of Hermod's own tests:** `HTTPSClientTests` and six in `Mutual_TLS_Tests` dialled a name their server's certificate did not carry, through validators that check the chain and not the name. The six in `Tests.PKI` came to light only in Hermod's CI. The first push was red on both legs, because the suite run locally had been filtered. Hermod has 17 tests in `MisdirectedRequestTests`, 9 of them red with the check disabled. Here there are four checks in the curl matrix's TLS leg, three of them red against `35b6b88e`. Writing the tests found **H-39**. As filed: found 2026-10-29 reading `HTTP2/Core`, and measured on the demo's `:8443`, whose certificate names `localhost`, `127.0.0.1` and `::1`: `GET https://evil.example/` is a `200`, with `Host: evil.example` alone and with SNI `evil.example` as well. §7.4 makes this a MUST: unless the connection is from a trusted gateway, a request for an `https` resource is to be rejected "unless it has been received over a connection that has been secured via a certificate valid for that target URI's origin". The refusal is `421` (§15.5.20). **HTTP/2 already does it**: `HTTP2Server` derives an `isAuthorityServed` predicate from the Origin Set, or failing that from the certificate, through `HTTPAuthority.ServedByCertificate` (RFC 6125 §6.4 matching, subjectAltName before CN; RFC 9525 has since obsoleted 6125, and the citation would move with the code), in `HTTP2/Core` where HTTP/1.x cannot reach it — the shape of H-3, H-11, H-7 and H-13. The check has to be against the certificate the connection actually used, which with SNI-based selection is not a constant. And it needs a way out, as HTTP/2's `IsAuthorityServed` parameter is: the trusted gateway is the one exception a server cannot detect for itself, and a TLS-terminating proxy that re-encrypts to Hermod with an internal certificate would otherwise get a `421` for every request |
| ✅ | **H-37** | RFC 9110's core mechanics — negotiation, preconditions, ranges, QUERY — are a library layer on HTTP/2 and the handler's job on HTTP/1.x | RFC 9110 §12–14, RFC 10008 | P2 | L | **Fixed 2026-11-20, merged and pinned at `832a32cc`, [Hermod#275](https://github.com/Vanaheimr/Hermod/pull/275): `AddResource`.** The rules moved out of `HTTP2/Core` into the version-neutral `HTTPResourceSemantics`, with `HTTPResource` and the three handler delegates; `HTTP2.HTTPSemantics.Wrap` keeps its signatures, and `HTTPResourceHandlers` adapts it to HTTP/1.x, opt-in as on HTTP/2. 47 tests over raw sockets, ten of eleven mutations red, the eleventh equivalent from the wire. The demo's `/files/resource.txt` moved from its own `ServeResource` to `AddResource` with the pin bump, and `h1semantics` measures the library there: 334/340/536, and 72/75 with `If-None-Match` disabled in the core. `HTTPStandardHandlers`' files and `SinglePageAppHandler` stay as they are, for a change of their own. Found 2026-10-29 reading `HTTP2/Core`. `HTTPSemantics.Wrap` (1 285 lines) turns an `HTTPResourceHandler` or `HTTPVariantHandler` into an HTTP/2 request handler that answers `GET`, `HEAD` and `OPTIONS`; negotiates on `Accept`, `Accept-Encoding` and `Accept-Language`, with `Vary`; evaluates all five preconditions to `304` and `412`; serves one range as `206` and several as `multipart/byteranges`; and runs a QUERY result through the same pipeline. `HTTPResource` says of itself that it "could sit in front of any of them without modification". **HTTP/1.x has none of it.** The matrix rows for §13 and §14 are 🔵, and the demo implements `304`, `206` and `416` in its own `ServeResource`. `HTTPStandardHandlers`' file and resource serving sends neither `ETag` nor `Last-Modified` and answers no conditional and no range request. `SinglePageAppHandler` meanwhile has its own `If-None-Match` → `304`, through `ContentNegotiation.IfNoneMatchMatches`, a third implementation of part of the rules beside `HTTPSemantics` and `HTTPValidators`. Whether 🔵 is still the right marker is the question this row asks. It is a design decision, but the stack has made it twice, in opposite directions: the logic in the library and opt-in on HTTP/2, in every handler on HTTP/1.x. The work is an adapter from `HTTPRequest` and `HTTPResponse` rather than a rewrite, with `HTTPValidators` and `HTTPContentRange` moving beside it. Verifiable with `h1semantics` against a demo route that uses it in place of `ServeResource` |
| ✅ | **H-38** | The HTTP/1.x client follows no redirect, answers no authentication challenge and resumes no download | RFC 9110 §15.4, §11, §14 | P3 | M | **First half fixed 2026-11-20, merged and pinned, [Hermod#265](https://github.com/Vanaheimr/Hermod/pull/265): challenges and redirects.** `Credentials` and `MaxRedirects` on `AHTTPClient`, off by default, with `HTTPClientAuthenticator` and `HTTPRedirect` moved to `Hermod/HTTP/`; 25 tests, eight mutations each turning one or more red. **Second half fixed 2026-11-20, merged and pinned at `62eae97e`, [Hermod#268](https://github.com/Vanaheimr/Hermod/pull/268): `DownloadAsync`**, the body written to its destination as it arrives and the rest asked for with `Range` and `If-Range`; 14 tests, twelve mutations. It found a defect of its own in `ChunkedTransferEncodingStream`, which read on to fill the caller's buffer and lost what it held when the connection ended inside a chunk. Found 2026-10-29 reading `HTTP2/Core`. The HTTP/2 client has all three. `HTTPRedirect` applies §15.4's rewriting rules: a `POST` becomes a `GET` after `301`, `302` and `303`, and `307` and `308` keep the method and the body. `HTTPClientAuthenticator` turns a `WWW-Authenticate` challenge into credentials, Digest, Bearer, Token and Basic in that order, with RFC 7616's nonce count kept per connection. `HTTPContentRange` and `HTTPValidators` let it resume with `Range` and `If-Range`. `AHTTPClient` handles neither `Location` nor a challenge anywhere, so every caller does both by hand. **Not a conformance defect**: §15.4 lets a user agent redirect automatically and does not require it, and a client that hands a `3xx` or a `401` back is conformant. It is the same stranding as H-7 and H-13 on the client's side, and with H-5's cache it is the whole of what the HTTP/2 client has and this one lacks |
| ✅ | **H-39** | A `ServerCertificateSelector` is asked twice for one connection, and the two answers need not agree | — | P3 | XS | Found 2026-10-29 writing H-36's tests: three connections made six calls. `TCPConnection`'s constructor asks the selector for the certificate the handshake presents. `AHTTPServer.HandleConnection` then wraps that connection in an `HTTPConnection`, whose base constructor is the same `TCPConnection` constructor, given the same selector, and asks again. The handshake and H-36's check use the first answer, `TCPConnection.ServerCertificate`. `HTTPConnection.ServerCertificate`, which a handler reaches as `request.TCPConnection`, holds the second. For a selector that always returns the same certificate that is a wasted call; for one that does not, during a certificate rotation say, it names a certificate the handshake never presented. `ServerCertificateChainSelector` is asked twice the same way. The fix is for `HTTPConnection` to take the first connection's certificate rather than ask for another. **Fixed 2026-10-29, merged and pinned, [Hermod#179](https://github.com/Vanaheimr/Hermod/pull/179), and larger than filed.** `HTTPConnection` was a second connection object built by the full `TCPConnection` constructor, so it also asked the `ServerCertificateChainSelector` and the `ConnectionIdBuilder` again. And it never learned the client certificate, because the handshake runs before the wrap: on a mutual-TLS connection, `request.TCPConnection.ClientCertificate` was `null`. A protected `TCPConnection(TCPConnection)` takes the accepted connection over, and five tests, each red against the old constructor, pin it |
| ✅ | **H-40** | The HTTP/1.x server cannot send `103 Early Hints`, and the client drops the one it receives | RFC 8297, RFC 9110 §15.2 | P3 | S | **Fixed 2026-10-30, merged and pinned, [Hermod#185](https://github.com/Vanaheimr/Hermod/pull/185).** Found 2026-10-29 writing H-14. Preload hints ahead of the final response are what `Link` is for besides pagination, and this stack can send them over HTTP/2 and HTTP/3 only. **The server:** `AHTTPServer.SendContinueResponse` writes one fixed `100 Continue`, the only interim response the HTTP/1.x server ever sends. A handler has no way to write a `1xx` before its final response. HTTP/2 has `IHTTP2ResponseStream.WriteInterimResponseAsync`, and HTTP/3 has `Http3Response.InterimResponses`. **The client:** measured against `2b6eecc2` with two temporary cases beside `GET_Skips_Headerless_InformationalResponses_And_Returns_Final_Response`. The server sent a `103` carrying `Link: </style.css>; rel=preload; as=style`, once in the same segment as the final response and once in its own. `AHTTPClient` skipped it and returned the `200`, as §15.2 requires. It also dropped the `103`'s fields, and nothing on `HTTPResponse` keeps them. HTTP/2's client keeps them on `HTTP2Response.InformationalResponses`. The existing test sends a `103` with no fields at all, which is why this had not shown. **Not a conformance defect** on either side. RFC 8297 lets a server send hints and does not require it, and a client that skips them is conformant. Sending has to stay opt-in, per response. RFC 8297's security considerations warn that an HTTP/1.1 client which takes a `1xx` for the final response will misread everything after it on the connection, and suggest not sending hints over HTTP/1.1 unless the client is known to handle them. The shape of H-7, H-13 and H-38: there on HTTP/2, missing on HTTP/1.x. **The fix:** `request.SendEarlyHints(links)` and `SendInformationalResponse` write a `1xx` at once, while the handler works. The server closes that way before the final response, so nothing can follow it on the connection. HTTP/1.0 gets none, as §15.2 requires. `HTTPResponse.InformationalResponses` keeps what arrives, the first 16. Measuring this row overstated one thing: a handler could have written raw octets on `Request.NetworkStream`, so "no way" was "no way short of doing the framing itself". 7 tests, and seven mutations, each turning 1 to 3 of them red. **Here:** the demo's `/early-hints` sends a `103` with a preload `Link`, works for 100 ms, and answers with a body that says whether the `103` went out. Five checks in the curl matrix: one `103` and then the `200`, the `103`'s own field, none to HTTP/1.0 and the handler told so, and the next request on the connection answered whole. Five Hermod and demo mutations turn them red, each the checks it should. Four of the five foreign clients of A7 read past the `103`. Python's `http.client` takes it for the final response, and the next request on that connection gets the `200` meant for this one: the misreading RFC 8297's security considerations warn about, open since 2016 as python/cpython#72756, and pinned in `tests/peers/client.py` as a known deviation |
| ✅ | **H-41** | The HTTP/1.x client sends `Content-Length: 0` on every request without content, `GET`, `HEAD`, `DELETE` and `OPTIONS` included | RFC 9110 §8.6 | P3 | XS | **Fixed 2026-11-20, merged and pinned, [Hermod#266](https://github.com/Vanaheimr/Hermod/pull/266).** The request builder drops the `0` for `GET`, `HEAD`, `DELETE`, `CONNECT`, `OPTIONS` and `TRACE` without content, and every other method keeps it. 8 cases; without the fix the five methods without content are red, and with the field dropped for every method `POST`, `PUT` and `PATCH` are. Found 2026-11-19 writing H-38's redirect tests, where a `GET` the client had not rewritten arrived with the field and one it had rewritten from a `POST` did not. Measured 2026-11-20 against a raw listener, `5d8b5c11`: all five of `GET`, `HEAD`, `DELETE`, `OPTIONS` and `POST` without content carry `Content-Length: 0`. For `POST` that is right, since §8.6 has a user agent send the field when the method defines a meaning for content. For the other four it is what §8.6 says a user agent SHOULD NOT do: send the field when the request has no content and the method does not anticipate any. The cause is one setter: `AHTTPPDUBuilder.Content` sets `ContentLength` to 0 when given null, and `AHTTPClient.CreateRequest` always assigns `Content`. The fix belongs on the request side only. A bodiless response states its length of 0 on purpose since `46d38b38` (BUILD_LOG, the pin bump that brought it), because a response without a length ends with its connection. A SHOULD NOT, not a MUST, so a recommendation not followed rather than a conformance failure |
| ✅ | **H-42** | The server answers a request whose target is in absolute-form with `400`, although every server must accept that form | RFC 9112 §3.2.2, §3.3 | P2 | S | **Fixed 2026-11-21, merged and pinned at `6011efc6`, [Hermod#278](https://github.com/Vanaheimr/Hermod/pull/278).** Both parse paths accept an `http` or `https` target and take its authority for `Host`; `https` on cleartext is `421` (RFC 9110 §7.4) unless `IsAuthorityServed` says otherwise. `AbsoluteFormTests` (19) joins the selection as its forty-fourth name, `MisdirectedRequestTests` gains four, eleven mutations each red, the full suite 6505 passed. `h1syntax` flipped with the pin bump and checks three things more: the target's authority over a `Host` of `evil.example`, which over TLS would otherwise be a `421`, the `421` for an origin no certificate covers, and the `400` for userinfo. 337/343/539, and 344 in the Linux-built clone. Found 2026-11-20 writing H-37's adapter, where a case sending `GET http://host/path` was refused before it reached the handler. §3.2.2: *"A server MUST accept the absolute-form in requests"*, even though most clients send that form only to a proxy. The refusal was documented as deliberate in three places: `HTTPRequest.cs` (*"Forward-proxy absolute-form and authority-form are intentionally not accepted"*), the matrix row in `README.md` (❌ *by design*, not a proxy), and `h1syntax`, which asserts the `400` and gives smuggling past a front end as the reason. The reason does not hold. The sentence binds servers, not proxies, and the same section says what an origin server does with the form: it ignores the `Host` field and uses the authority of the target, which §3.3 makes the target URI. That rule is what closes the gap between a front end routing on one and a back end reading the other. **The fix:** accept the form, take host and port from its authority, and route on them. A target naming an authority this server does not serve is the question H-36 answered with `421` over TLS. Authority-form stays `CONNECT`'s and stays `501`. `h1syntax`'s check flips with the pin bump, and two lines of Hermod's `HTTP1/README.md` change with the fix |
| ✅ | **H-43** | The static-file handlers in `HTTPStandardHandlers` send no `ETag` and no `Last-Modified`, so no request for a static file can be answered `304` or `206`; `SinglePageAppHandler` evaluates `If-None-Match` on its own and nothing else | RFC 9110 §8.8, §13, §14 | P3 | M | **Fixed 2026-11-21, merged and pinned at `cc4bd449`, [Hermod#283](https://github.com/Vanaheimr/Hermod/pull/283).** Both go through `HTTPResourceSemantics`: files up to `HTTPStandardHandlers.MaxBufferedFileSize` (16 MiB) get `304`, `412`, `206` and `416` from the layer, larger ones are streamed with their validators and the `304`/`412` of their preconditions. A file on disk is dated by its last write and tagged by that time and its length, as nginx does; embedded resources and templated pages by their content. `SinglePageAppHandler` keeps its own coding choice. `StaticFileValidatorsTests` (16) joins the selection as its forty-fifth name, thirteen mutations each red, the full suite 6627 passed. No harness here reaches it, since the demo maps no folder: the gate stayed at 337/343/539, and the Linux-built clone at 344. Found 2026-11-20 when H-37 landed. `MapFileSystemFolder`, `MapResourceAssemblyFolder`, `MapResourceAssembliesFolder`, `RegisterResourcesFile` and `RegisterFileSystemFile` answer `200` with the stream and a `Cache-Control`, and with no validator. §8.8.2.1 and §8.8.3 say an origin server SHOULD send one wherever it can determine it, which for a file it can. Without one, a client whose `max-age` has run out transfers the whole file again, and a download interrupted mid-file cannot be resumed with H-38's `DownloadAsync`, which needs `If-Range`. `SinglePageAppHandler` is half-way: a strong `ETag` per content coding and `304` on `If-None-Match`, but no `If-Match`/`412`, no `Last-Modified`/`If-Modified-Since` and no `Range`. **The fix:** route both through `HTTPResourceSemantics`, which does all of this since H-37. Two catches: the layer takes the body as a `Byte[]` and these handlers stream, so a file served through it would be read whole first; and it changes what every Vanaheimr project that maps a folder answers. Found by reading the code, not measured on the wire: the demo maps no folder |
| ✅ | **H-44** | One `Age` field line holding a list, `7200, 0`, is read as invalid, so as `0`, and a response that old is served as fresh | RFC 9111 §5.1 | P3 | XS | **Fixed 2026-11-22, merged and pinned at `d27b68b0`, [Hermod#291](https://github.com/Vanaheimr/Hermod/pull/291).** `AgeValue` takes the first non-empty member across all `Age` lines, in order; an invalid first member still makes the field invalid. Shared with HTTP/2 and HTTP/3. Two tests, one in each cache fixture, both red against the old `AgeValue`; the selection 965 with them, the full suite 6869 passed. On the branch `age-parse-suffix` passes and the other 479 results are as recorded. Found 2026-11-22 by **A12** (`age-parse-suffix`, a required test). §5.1: a cache that receives a list SHOULD use its first member, and SHOULD ignore an invalid value. `HTTPStoredResponse.AgeValue` does the second to the whole line. The same value on two lines passes, because the stored head keeps them apart |
| ✅ | **H-45** | A request with preconditions of its own goes past the client cache, so the cache never answers one from a fresh stored response | RFC 9111 §4.3.2 | P2 | M | **Fixed 2026-11-24, merged and pinned at `81ab1c86`, [Hermod#300](https://github.com/Vanaheimr/Hermod/pull/300).** `HTTPCache.IsNotModified` evaluates a caller's `If-None-Match` and `If-Modified-Since` against the `200` the same request without them gets, from the store or from a revalidation with the cache's own validators, and the cache answers a `304` where they match: `If-None-Match` first and weakly, an `ETag` that is not an entity-tag matching nothing, then `If-Modified-Since` against `Last-Modified`, `Date` or the time of receipt. With nothing stored the request goes to the origin as it is; `If-Match`, `If-Unmodified-Since`, `If-Range` and `Range` still go past. Shared with HTTP/2. Seven tests, ten mutations, each red; the selection 980 with them. At the pin, as on the branch, cache-tests gives 285 pass and 94 yes, 16 rows fewer; seven `ETag` checks answer no, six for a malformed tag and one for an obs-text octet the stack sends on as two, and `conditional-lm-fresh-no-lm` stays an optional failure, its stored `Date` being later than the `If-Modified-Since`. Found 2026-11-22 by **A12**, 24 results. §4.3.2: a cache that can serve a stored `200` SHOULD evaluate `If-None-Match` and `If-Modified-Since` against it, and answer `304` when they do not match. H-5 sent such requests past on purpose, since a client's caller seldom has validators of its own; behind a proxy, where the caller is another cache, it always does |
| ✅ | **H-46** | Every delta-seconds value is capped at 2^31, `max-age=4294967295` included, so a response with an `Age` near 2^31 is stale at once | RFC 9111 §1.2.2 | P3 | XS | **Fixed 2026-11-22, merged and pinned at `810fdfbd`, [Hermod#292](https://github.com/Vanaheimr/Hermod/pull/292).** `MaxDeltaSeconds` is 2^38, some 8 700 years, chosen so that the age and staleness arithmetic of §4.2.3 cannot overflow a `TimeSpan`, and `AgeValue` parses with the same `DeltaSeconds` as `Cache-Control`. Shared with HTTP/2 and HTTP/3. Three tests: two red with the cap at 2^31, one with an `OverflowException` at 2^40; the selection 968 with them, the full suite 6873 passed. On the branch `y2038-age-generated-across-int32-max` passes and the other 479 results are as recorded. Found 2026-11-22 by **A12** (`y2038-age-generated-across-int32-max`, a required test, as a setup failure). §1.2.2 caps a value the cache cannot represent, and its arithmetic on overflow; Hermod caps every value at `MaxDeltaSeconds`, whatever a `TimeSpan` can hold |
| ✅ | **H-47** | A `HEAD` goes past the client cache, so a `200` to it neither freshens nor updates the stored `GET` | RFC 9111 §4.3.5 | P3 | S | **Fixed 2026-11-24, merged and pinned at `c9f237f7`, [Hermod#296](https://github.com/Vanaheimr/Hermod/pull/296).** `HTTPCache.UpdateFromHEAD` updates the stored `GET` as a `304` does where the `HEAD` response's validators and `Content-Length` are the stored ones, and otherwise sets `ConsideredStale`, which keeps it stale until it is validated again. Shared with HTTP/2, whose cache does the same. Seven tests, each falsified by mutation; the selection 974 with them. At the pin, as on the branch, `head-200-freshness-update` and `head-200-update` answer yes, `head-410-update` is a setup failure, since §4.3.5 covers a `200` only, and `head-200-retain` stays no. Found 2026-11-22 by **A12**, four behaviour checks. §4.3.5: SHOULD update a stored response whose validators the `HEAD` response matches, and SHOULD consider it stale otherwise |
| ✅ | **H-48** | `MaxNumberOfRetries` counts attempts: `0` sends nothing, and the answer says "Giving up … after 0 attempts" | — | P3 | XS | **Fixed 2026-11-24, merged and pinned at `0800bcc7`, [Hermod#306](https://github.com/Vanaheimr/Hermod/pull/306).** The loop makes `1 + MaxNumberOfRetries` attempts, so `0` is exactly one, and `ATCPClient.DefaultMaxNumberOfRetries` goes from 3 to 2, so a client that leaves it alone makes the same three attempts as before. Tests that passed `1` for one attempt pass `0`. Five new tests against a server that drops every connection, four mutations, each red; the selection 985 with them. `tests/cache-proxy/` passes `0` with the pin. Found 2026-11-22 writing **A12**'s proxy, which wanted no retries and got no requests. Either the name or the count is wrong, and `0` ought not to be a way to send nothing |
| ✅ | **H-49** | The client refuses a status code outside 100–599 as an invalid status line, where it should read it as a `5xx` | RFC 9110 §15 | P3 | XS | **Fixed 2026-11-25, merged and pinned at `51bdc7d5`, [Hermod#310](https://github.com/Vanaheimr/Hermod/pull/310).** The client reads any three-digit status code, and one outside 100–599 is framed and read like any final response, keeps its code, and says `IsServerError` and the new `IsInvalid`. `000` alone is still refused, code 0 being `ClientError`, the sentinel for no response. Neither cache stores an invalid code. Seven tests, five mutations, each red; the selection 992 with them. cache-tests: `304-etag-update-response-ETag` goes from setup_fail to retry, the origin's `999` to the cache's second, unconditional request reaching the suite now instead of a `502`. Found 2026-11-22 by **A12**: the suite's origin answers `999` to a request it expected to be conditional, and the client turns the response into a `ClientError`. §15: such a code is invalid, and a client SHOULD process the response as if it had a `5xx` status |
| ✅ | **H-50** | The client retries a request it sent and got no answer to whatever its method, a `POST` included, and retries a failed retry | RFC 9110 §9.2.2 | P2 | S | **Fixed 2026-11-25, merged and pinned at `002cfd29`, [Hermod#313](https://github.com/Vanaheimr/Hermod/pull/313).** A request that went out is sent again only if its method is idempotent or it carries an `Idempotency-Key`, and only once; an attempt whose connection never opened is still tried again as often as `MaxNumberOfRetries` allows. H-48's tests count that on TLS handshakes that fail now. Nine tests, four mutations, each red; the selection 1001 with them. Filed the same day: `AHTTPClient.SendRequest` makes `1 + MaxNumberOfRetries` attempts, three by default, and starts the next one whenever an attempt fails: when the connection cannot be opened, but also when the request went out and the connection closed before a response, or the read failed. Measured at `51bdc7d5` against a server that reads each request in full and closes without answering: a `POST` with a body arrives three times, a `PUT` three times, and with `MaxNumberOfRetries: 0` once. §9.2.2: a client SHOULD NOT automatically retry a request with a non-idempotent method unless it knows the request to be idempotent or can detect that it was never applied, and SHOULD NOT automatically retry a failed automatic retry, whatever the method. `HTTPMethod.IsIdempotent` exists and the loop does not ask it. What the fix has to keep: a request that never left, because the connection could not be opened, is still safe to try again, and one on an idle persistent connection closed before any of the response is §9.2.2's own example of the riskier guess some clients make. Noticed 2026-11-24 while fixing H-48. `tests/cache-proxy/` passes `MaxNumberOfRetries: 0`, so the proxy, which MUST NOT retry a non-idempotent request, never did |
| ✅ | **H-51** | `Content-Type` was split on every `;` and its boundary read from the first `----` on: a boundary without four dashes in a row — RFC 7578's own `AaB03x`, Python's hex — made the field unreadable, a quoted one kept its quotes, a registered type lost the field's charset, `Text/Plain` was another type than `text/plain`, and every type a peer named was registered in a static table, without bound and without a lock | RFC 9110 §8.3, §5.6.6 | P2 | S | **Fixed 2026-11-27, merged and pinned at `bd549e50`, [Hermod#342](https://github.com/Vanaheimr/Hermod/pull/342).** Found while preparing a `multipart/form-data` parser (RFC 7578, 🟡 in the matrix), which needs the boundary. The parser is now §8.3's grammar: tokens and quoted strings, any case, a parameter named twice refused, the registry only read. `ContentTypeFieldTests`, 38 tests, 27 of the first 35 red against the old parser — among them 20 000 parses at once — and sixteen mutations, each red; the fixture joins the regression selection |
| ✅ | **H-52** | A field that arrives on more than one line is misread on HTTP/1.x. Outside the server's own parse the header section keeps repeated lines as a `String[]`, and `GetHeaderField<T>` parses only a `String`: two `Set-Cookie` lines read as no cookies, and so did two `Cookie` lines, and `Cache-Control: no-store` with a second `Cache-Control` line reads as no `Cache-Control`. The server's own parse answers `400` to every repeated field outside a list of seventeen | RFC 9110 §5.3, RFC 6455 §11.3.2, §11.3.4 | P2 | M | **Fixed 2026-11-27, merged and pinned at `b536fa1e`, [Hermod#351](https://github.com/Vanaheimr/Hermod/pull/351).** `HTTPHeaderField.IsListBasedField` is one set of the fields that are lists. The server joins them, and every lookup joins them where the header section did not; any other field is still refused when it comes twice, and reads as absent on two lines elsewhere. The row said that `Accept` and `Connection` read as absent too, measured on `HTTPRequest.TryParse(Text)`: the server joined those two all along. What it refused was the rest, `Sec-WebSocket-Extensions` and `Sec-WebSocket-Protocol` among them, so the demo's `/ws` answered `400` to a handshake that offered `permessage-deflate` on a second line; and on the other parses a typed list read as absent and one read by name as `System.String[]`, so the client handed on the compressed octets of a response that named its codings on two lines. `RepeatedFieldLinesTests` (41) joins the regression selection; five WebSocket tests over a raw socket, one client test, 25 mutations, each red; and `h1syntax` sends both handshakes to the demo, four of its five new checks red on `ffb926c7`. **The first half, 2026-11-27, merged and pinned at `ffb926c7`, [Hermod#347](https://github.com/Vanaheimr/Hermod/pull/347).** Found with the cookies of 6265bis. A header field has a `FieldLinesParser` now, and `Cookie` and `Set-Cookie` have one: `Cookie` lines are one cookie-string (6265bis §5.8.1), `Set-Cookie` lines one cookie each. Every other typed field still reads as absent on two lines; the list fields join by commas (§5.3), and need a parser each, or one for all of them. Hermod's client cache is not affected: it reads the raw lines through `HTTPCacheControl.FromHeaders`. A handful of fields joined their lines already, one by one (`Transfer-Encoding`, the digest fields, `Client-Cert`) |
| ✅ | **H-53** | The transfer codings other than `chunked`: the server's parse required only that `chunked` be final, removed the chunks and handed on the rest as the content, whatever the coding before `chunked` was called. `/echo` answered `gzip, chunked`, `deflate, chunked` and `bogus, chunked` alike with `200` and the gzip octets. The client refused every `Transfer-Encoding` but a single `chunked`, safely | RFC 9112 §6.1, §6.3, §7 | P3 | M | **Fixed 2026-11-27, merged and pinned at `488d0fb2`, [Hermod#354](https://github.com/Vanaheimr/Hermod/pull/354).** The matrix's ❌ for RFC 9112 §7, measured on the demo before anything was changed. `HTTPTransferCoding` undoes `gzip`, `x-gzip` and `deflate` below the framing, in reverse order of application, with the content codings' decoders and limits. The server answers `501` with `Connection: close` to any other coding before `chunked` (§6.1's SHOULD): `compress`, which is LZW and has no BCL decoder, `identity`, `br` and `zstd`, which are content codings only, and any made-up name. Octets that do not decode are a `400`, whether the handler reads them or the server does after it, and a handler that reads them gets `HTTPInvalidTransferCodingException` rather than an empty content to act on; what expands past the body limit is a `413`. The client undoes the same codings, below a content coding and a digest check, reads a response whose final coding is not `chunked` to the close (§6.3, item 4) and does not reuse that connection; `chunked` twice or not last is still refused. Neither role applies a coding other than `chunked` when sending. `TransferCodingDecodingTests` (28) is the regression selection's fifty-second name; 21 mutations, 20 red and one equivalent. `h1framing` gets four checks, three of them red on `b536fa1e`: the handler getting the content rather than the gzip, and `bogus` and `compress` under `chunked` answered `501` |
| ✅ | **H-54** | No HTTP Message Signatures: `Signature-Input`, `Signature` and `Accept-Signature` were three names in the set of fields that are lists, and the matrix's row credited `Argus` with a signature verification of its own, which is a record of the HTTPS monitor | RFC 9421 | P3 | L | **Done 2026-11-28, merged and pinned at `7a868082`, [Hermod#357](https://github.com/Vanaheimr/Hermod/pull/357).** The matrix's last ❌. A version-neutral model in `Hermod/HTTP/MessageSignatures/` and its HTTP/1.x binding: `builder.TrySign(...)` and `VerifySignature(options)`, all six registered algorithms, every derived component of Section 2.2 and every component parameter of Section 2.1, read from the header as it is on the wire. Coverage, age, keys and algorithms are the application's, in `HTTPSignatureVerificationOptions`, and the result names the step that failed. A signed response is not compressed. `MessageSignatureTests` (123) is the regression selection's fifty-third name, against the RFC's examples generated from its text; 50 mutations, each red. A peer that is not .NET followed the same day: `tests/signatures.sh`, pyauth's http-message-signatures against `/signatures/verify` and `/signatures/signed/{keyid}`, 82/82 over both listeners, 7 mutations of the demo and of the compression guard, each red |
| ✅ | **H-19** | No RFC 8187 parameter encoding / RFC 6266 `filename*` | RFC 8187, 6266 | P3 | S | **Fixed 2026-10-30, merged and pinned, [Hermod#187](https://github.com/Vanaheimr/Hermod/pull/187).** The RFC 8187 half came first, with **H-14**'s [Hermod#182](https://github.com/Vanaheimr/Hermod/pull/182): `HTTPExtendedValue` encodes UTF-8 and decodes UTF-8 and ISO-8859-1. The rest was `Content-Disposition` itself (RFC 6266), with `filename` and `filename*`. `HTTPContentDisposition` in `Hermod/HTTP/`, and the field typed with it, which breaks code that set a string. The user chose that over keeping the string beside a typed accessor. Nothing in Hermod or here set one. Parsing follows Section 4.1, where a repeated parameter is invalid. Sending follows Appendix D: `filename` alone where ASCII is enough, otherwise an ASCII fallback first and `filename*` after it. `SafeFileName` is Section 4.3 for a recipient, and refuses the `C:name` that was H-33's hole. 54 tests, and eight mutations, each turning 1 to 12 of them red. **Here:** the demo's `/download` is an attachment named `Grüße.txt`. Each half of Appendix D has a foreign client as its witness. curl `-J` reads `filename=` alone and saves under the fallback, `Gruesse.txt`, beside an exact check of the field. wget `--content-disposition` and Go's `mime.ParseMediaType` read `filename*` and get `Grüße.txt`. Without the fallback, curl saves under `download`; with the fallback alone, wget and Go get `Gruesse.txt`. Raw UTF-8 in `filename=` is something wget and Go both take as it is, so only the exact field check sees it |
| ✅ | **H-20** | IPv6 zone identifiers in URIs | RFC 6874 | P3 | XS | **Fixed 2026-10-04, merged and pinned, [Hermod#132](https://github.com/Vanaheimr/Hermod/pull/132), and it was worse than "not supported".** §2 percent-encodes the `%` in a URI, so `fe80::a%en1` is written `http://[fe80::a%25en1]` — and `IPv6Address.TryParse` split at the first `%` and read that zone as **`25en1`**. Not a refusal: a success with the wrong answer, a link-local address dialled through an interface that does not exist. `TryParseURIHost` is a separate method and not a flag, because the forms collide: bare, `fe80::1%25` is how Windows names interface index 25, and the same text in a URI is an address whose `ZoneID` is empty — malformed, `ZoneID` being `1*( unreserved / pct-encoded )`. A test pins that the plain parser still reads the Windows form as 25. `URL.HostHeader` drops the zone, which §3 calls "highly desirable" rather than required — that section says of itself that it makes no normative statements, and I had first taken it for a MUST. 11 tests |
| ✅ | **H-32** | `AllowedTLSProtocols` was accepted by `HTTPServer`, kept, passed down — and never reached the handshake, so a server configured for TLS 1.3 alone went on accepting 1.2 | — | P2 | XS | Found 2026-10-04 while doing **H-17**: both settings end up in the same `SslServerAuthenticationOptions`, and only one was being filled in. `TCPConnection` read a property of its own name that nothing anywhere assigned, so `EnabledSslProtocols` fell back to "TLS 1.2 and 1.3" whatever the server had been told. The doc comments admitted it — *"kept in AllowedTLSProtocols, but not read yet"* — which is the honest version of a setting that does nothing, and still a setting that does nothing. Reported in #132's description rather than slipped into it, and **fixed upstream by someone else within the hour**, in `7dc1d593`, with the same design down to the default interface member "as TLSApplicationProtocols is". My implementation went in the bin; its tests did not, because that commit says of itself *"built, not tested here"* and names a downstream OCPI test as its evidence — a finding closed by a test in another repository is closed on somebody else's schedule. **Tested 2026-10-04, [Hermod#133](https://github.com/Vanaheimr/Hermod/pull/133):** 3 tests, the two configured directions red without the fix, each asserting first that the version it does want still works so that "refused" is a refusal of one version and not of everything. The third passes either way and is the compatibility guarantee: null still means 1.2 **and** 1.3 |
| ✅ | **H-21** | `Accept-Ranges` is modeled as a **request** field, but RFC 9110 §14.3 defines it as a *response* field — `HTTPResponse.Builder` has no property for it | RFC 9110 §14.3 | P2 | XS | Found while building A1: the demo has to fall back to the generic `SetHeaderField("Accept-Ranges", …)`. Wrong side of the request/response split. **Fixed 2026-09-26, merged and pinned, [Hermod#43](https://github.com/Vanaheimr/Hermod/pull/43).** The response side has the field now, and the three request-side members are `[Obsolete]` rather than removed — deleting or renaming them would break every downstream Vanaheimr project, and a warning says the same thing without doing that. Found next door while reading the field beside it and fixed with it: the builder's `AcceptPatch` setter wrote `Allow`, so a handler advertising patch formats silently replaced the set of methods it claims to support with media types. `SetHeaderField` takes an `Object`, so neither the compiler nor the wire objected. 3 tests |
| ✅ | **H-22** | A chunked response silently produces an **empty body** unless `ContentStream` is a `ChunkedTransferEncodingStream` — setting `TransferEncoding = "chunked"` + `ChunkWorker` alone emits correct headers and nothing else, with no error | — | P2 | S | Found while building A1. The server dispatches the worker on the stream type, not the header field. Either wire the two together or fail loudly when they disagree; a silent empty body is the worst of the three options. **Fixed 2026-09-26, merged and pinned, [Hermod#43](https://github.com/Vanaheimr/Hermod/pull/43).** The server builds the `ChunkedTransferEncodingStream` itself when a response announces the coding without bringing one, so a handler no longer needs to know about `request.NetworkStream`, and it writes the terminal chunk whether or not the worker did. The client had the mirror image in its request path, found while fixing this one. What it deliberately does *not* do is frame everything that says "chunked": that broke 6 tests in the wider suite and they were right — a byte array under a chunked header is taken to be framed already, and `AutomaticallyChunkContent` is how a handler says otherwise. The demo's workaround, and the comment describing the defect, are gone with it. 6 tests |
| ✅ | **H-25** | **The TCP Warden reaps live connections.** `TCPConnection.IsConnectionClosed()` is `Poll(SelectRead) && Available == 0` — a race against the connection's own reader — and `ATCPServer.cs:570` closes the socket on it. Surfaced as Autobahn 12.4.18 and 12.5.15 dropping mid-case without a close handshake | RFC 6455 §7 | P1 | S | **Diagnosed 2026-09-24**, by the instrument added the day before, on its first red night: the log names an `ObjectDisposedException` on the NetworkStream inside the read loop and, twelve milliseconds later, `ATCPServer: Cleaned up stale client` on the same socket. `Poll` is true when data is readable *or* the peer closed; `Available == 0` separates them; the reader drains the socket in between. **Wider than WebSocket** — `AHTTPServer : ATCPServer`, so every long-lived HTTP/1.1 connection is exposed. Reproduction had failed 14 times before this, which is what the instrument was for. **Fixed 2026-09-24, merged and pinned, [Hermod#31](https://github.com/Vanaheimr/Hermod/pull/31).** The Warden reaps on the handler task it already holds, not on a socket it guesses about. Verified by `ConnectionLivenessTests`, which catches the predicate lying in 160–250 ms, 5 runs of 5; the end-to-end A/B could not carry it (1 failure in 4 forced runs of the old code, which is the base rate) and one attempt at it was invalid outright. See [`tests/TestingAgainst_Autobahn.md`](tests/TestingAgainst_Autobahn.md) |
| ✅ | **H-26** | Warden scheduling does not do what it says: `ATCPServer` registers its connection check as `EveryMinutes(1, …)` and ignores the `WardenCheckEvery` property it documents, and `Warden.EverySeconds(N, …)` tests `timestamp.Minute % N` rather than `Second` | — | P2 | XS | **Fixed 2026-09-25, merged and pinned, [Hermod#42](https://github.com/Vanaheimr/Hermod/pull/42).** Two findings, three defects. *`EverySeconds`*: six of eight overloads measured minutes; the two that did not are what shows it was a slip. *The interval*: the defaults resolved twice, against different numbers — the properties took 30 s while the Warden took the literals 3 min and 1 min from the constructor call — and `EveryMinutes(1, …)` is not "once a minute" but a predicate that is always true plus a one-minute `SleepTime` no constructor argument can reach, which is why reproducing H-25 needed a source edit. *And the one that hid them*: `AllWardenChecks` returned `AllWardenChecks`, so nothing could enumerate the checks to ask when they run — a `StackOverflow` is uncatchable, so reverting it takes the test host down rather than turning a test red. 10 tests, two of them about things that were never broken: `SleepTime` is what turns a sixty-second-wide slot into one run, and the predicate is *sampled*, so a slot narrower than `CheckEvery` can be missed. The reaper now runs every 30 s and first runs after 30 s rather than 3 min |
| ✅ | **H-24** | Six status-code reason phrases predated RFC 9110: 413 `Request Entity Too Large`, 414 `Request-URI Too Long`, 416 `Requested Range Not Satisfiable`, 422 `Unprocessable Entity`, plus 306/418 carrying older names for codes the RFC reserves | RFC 9110 §15 | P3 | XS | Found while doing **H-1**. **Five fixed 2026-10-03, merged and pinned, [Hermod#97](https://github.com/Vanaheimr/Hermod/pull/97); 418 kept deliberately.** **The reason this row gave for leaving it open was wrong.** It read: renaming the fields is breaking for every downstream Vanaheimr project, so it is a decision rather than a fix. A field name and a reason phrase are two different things here — downstream code compiles against `HTTPStatusCode.RequestEntityTooLarge`, while the wire carries `Name`, a string nothing links against. All five corrections land without one identifier changing: 413 `Content Too Large`, 414 `URI Too Long`, 416 `Range Not Satisfiable`, 422 `Unprocessable Content`, 306 `(Unused)`. 418 keeps `I'm a teapot`, and that is the decision rather than the oversight: RFC 9110 does not mention 418, the phrase is RFC 2324's, every stack implementing the code implements that phrase, and the registry's `(Unused)` would discard the only thing anybody uses 418 for. The line is whether the RFC has an opinion — for 306 §15.4.7 does, and it is followed. §15 says a client SHOULD ignore the reason phrase, so this was never a protocol defect; it was what Hermod said about itself, six versions of HTTP out of date. `HTTPStatusCodeTests` still pins the exact divergence set, now `{418}`, and each corrected phrase by name |
| ✅ | **H-28** | `ChunkedTransferEncodingStream` reported one malformed-framing case out of eleven as a bare `System.Exception`, which a caller cannot filter on | — | P3 | XS | Found by **A10** on its first run, 2026-09-26. **Fixed 2026-10-03, merged and pinned, [Hermod#97](https://github.com/Vanaheimr/Hermod/pull/97).** Ten of the eleven throw sites use `HTTPInvalidChunkException`, a `FormatException` and therefore catchable as "this input was malformed"; `ReadCRLF` — the synchronous sibling of `ReadCRLFAsync`, thirty lines below it — raised the bare one for the same condition, so a caller had to catch `Exception`, which also swallows a defect in the decoder. H-2's `ContentDecodingStream` exists precisely because the stack had already decided callers should have one type to catch. Two tests, side by side, so that what is pinned is the two paths agreeing: without the fix the synchronous one fails and the asynchronous one passes, which is the whole shape of it. They went into `HTTP11AuditRegressionTests`, which the eleven-file regression selection does name — 377 → 379, unlike H-23's and H-27's new files. And the verification was the deletion: `tests/h1fuzz/known-findings.txt` had exactly one entry, which the file's own header says is how a fix gets proven. The fuzzer reached that input 165,015 times per budget and now reports **no findings at all** |
| ✅ | **H-29** | `Transfer-Encoding: chunked, chunked` was accepted and the body decoded once, although RFC 9112 §6.1 forbids a sender to produce it | RFC 9112 §6.1 | P3 | XS | Found by **A6** on 2026-09-27, as three rows of the differential that turned out to be one finding: `te-dup`, `te-obf-sp` and `te-chunked-chunked` all reduce, via RFC 9110 §5.3, to the same value. `AHTTPPDU.cs:422` asked only whether the **last** coding is chunked — right for `chunked, gzip`, where §6.3 item 4 then requires the 400 we already gave it, and silently dropping the duplicate here. Not a violation: §6.1 binds senders, and item 4 does not fire because chunked *is* final. It was accepting a framing no conforming client may send, on the one field smuggling is made of, while both peers refused it (Go: 501, Node: 400). **Fixed 2026-09-27, merged and pinned, [Hermod#54](https://github.com/Vanaheimr/Hermod/pull/54).** The predicate requires chunked to be final *and* to appear exactly once; the server answers 400 as a check of its own, because being stricter than the RFC is a choice and lumping it in with the MUST above it would have hidden that. Getting the two-line spellings to reach the predicate turned up **H-30**. 17 tests, and the differential said so itself: the three rows went to `REJECT[400]` and `tests/smuggle.sh` reported them as "no longer disagreeing" |
| ✅ | **H-30** | Repeated `Transfer-Encoding` field lines made the field **vanish** outside the server's own parse path, and a response refused for a framing reason kept its connection | RFC 9110 §5.3, RFC 9112 §6.3 | P2 | S | Two defects, found while verifying H-29's client half and fixed with it in [Hermod#54](https://github.com/Vanaheimr/Hermod/pull/54). *The field vanishing*: only `HTTPRequest.TryParse`'s server overload combined repeated lines; the public `TryParse(text, out request)` and **every response** kept them as a `String[]`, which `GetHeaderField<String>` cannot cast and so returned null — a message carrying `Transfer-Encoding: chunked` twice was read as declaring no transfer coding at all. Three parse paths, three answers to the same octets, inside one library. *The connection*: `TryValidateResponseFraming` has always refused a response whose coding it cannot frame, but kept the connection — and the refusal's reason is that the body's end is unknown, so it was never consumed. Measured: a second request on that connection came back "Invalid HTTP response status line", having read `5\r\nhello`. It shows only when the body arrives in a later TCP segment than the head, which is why the first version of its test was green before the fix |
| ✅ | **H-27** | Every `HTTPClient` built its own `DNSClient` **in its constructor**, whose default searches the machine's network configuration for resolvers — tens of milliseconds per construction, even when the URL is a literal IP address that will never be resolved | — | P2 | S | Found by **A9** on 2026-09-26, and measured rather than inferred: a fresh client per request was 39.4 ms p50, of which 38.3 ms was the constructor and 1.06 ms the request, and passing one shared `DNSClient` took the whole thing to 0.449 ms. **Fixed 2026-10-03, merged and pinned, [Hermod#87](https://github.com/Vanaheimr/Hermod/pull/87).** The DNS client is a `Lazy<IDNSClient>`: one handed in is wrapped as a value, one of the client's own making is built when the property is first read — and disposal asks the `Lazy` rather than the property, because reading it would build the very client that line then throws away and move the cost from the way in to the way out. Re-measured the same day on one machine, before and after: constructing the client **57.654 ms → 0.009 ms**, a fresh client per request 59.324 ms → 2.347 ms. The control is the better evidence: a shared `DNSClient` had been a 36-fold win and is now worth nothing at all (2.347 against 2.406 ms in one run), so there is no longer anything to share — the remaining ~2 ms is the handshake and the request, which no resolver can account for. Two existing tests had to change to keep testing what they test: `DisposeStopsTimersTests` counts the timers twenty clients run while alive against those left behind, and with no DNS client made there is no cache timer to leave — `TimerCount`'s own guard against vacuity fired with *"timers running while 20 HTTP clients were alive"*. They now ask for the DNS client, which is both something to count and independent evidence, from `Timer.ActiveCount` rather than from a clock. `HermodTests/HTTP/HTTPClientLazyDNSClientTests.cs` is the regression test, observing construction through the logger factory because the default DNS client is made with a logger of its own and `ATCPClient` asks for an `IDNSClient` logger at exactly one place. Without the fix three of its five tests fail — the constructor, the disposal and a whole request to a literal address — and the two that hold either way stay green. Still eager, deliberately: `ATCPServer`, which hands its DNS client to the Warden inside its own constructor, and `ICMPClient`, `Warden`, `ANotificationSender` and `ModbusTCPClient`, which call `new DNSClient()` directly — same mechanism, other components, and a server pays once per start rather than once per request |
| ✅ | **H-31** | `DNSClient`'s two constructors declare opposite defaults for the resolver search — `false` with manual servers, `true` without — and both forwarded to one body reading `?? true`, so an **explicitly passed `null`** searched although the signature it was read from says it does not | — | P3 | XS | Found 2026-10-03 while fixing **H-27**, and fixed with it in [Hermod#87](https://github.com/Vanaheimr/Hermod/pull/87). The declared `false` held only as long as the argument was left out — C# takes the callee's default for an omitted one — so the chaining overloads were right and a caller forwarding an optional setting, which is where a `Boolean?` comes from, was not. Not only a cost: multi-server queries race and the fastest valid response wins, so a resolver joining the set unasked can answer before the one the caller named. The body now reads `?? false` and the constructor without manual servers coalesces its own `true` before forwarding, so each default is resolved where it was declared. Nothing upstream passes `null` here, so no caller changed behaviour; what changed is that the signature can be relied on. `HermodTests/DNS/Clients/DNSServerSearchDefaultTests.cs` covers all seven cases and each first asks what the search finds on the machine it runs on, calling `Assert.Ignore` when that is nothing — on a container naming no resolvers, "searched" and "did not search" look alike, and a green check there could not have gone red |
| ✅ | **H-23** | `HEAD` was not derived from `GET` — an unregistered `HEAD` was answered `405`, and the `Allow` field it returned omitted `HEAD` as well | RFC 9110 §9.1, §9.3.2 | P2 | S | Found while building **A2**. **Fixed 2026-10-03, merged and pinned, [Hermod#93](https://github.com/Vanaheimr/Hermod/pull/93).** **The citation in this row was wrong until the fix.** It read §9.3.2 and quoted *"A server SHOULD support HEAD for any resource it supports GET for"* — a sentence that is **not in RFC 9110**, in that section or any other; the same misquote sat in a comment in `Demo/Program.cs`. What the RFC says is §9.1, *"All general-purpose servers MUST support the methods GET and HEAD"*, which binds the **server** and not the resource: §9.1 names the `405` as how a resource refuses a method it does not allow, so answering `405` to `HEAD` was per-resource conformant and a server-level MUST it could not back up. §9.3.2 supplies the semantics — `HEAD` is `GET` with the content suppressed, same header fields. Routing now falls back to the `GET` handler at the two sites where the automatic `OPTIONS` answer sits, as one condition rather than a branch; a registered `HEAD` handler still wins. No body logic was needed: `AHTTPServer.HasNoResponseBody` already suppressed it, which is why a chunked `GET` answered as `HEAD` carries `Transfer-Encoding: chunked`, no body, and a reusable connection — RFC 9112 §6.3 item 1 ends any `HEAD` response at the blank line whatever the framing fields say. It costs what the `GET` costs, because the handler generates content the writer drops; §9.3.2 prefers minor header inconsistencies to exactly that, so `HTTP1/README.md` says so and points an expensive handler at `Request.HTTPMethod`. `PathNode.AdvertisedMethods` is now the single definition of what a resource offers — registered plus the two the server adds — read by the `405`, the automatic `OPTIONS` and `GetRegisteredMethods`, through which the CORS pipeline builds `Access-Control-Allow-Methods`: the `+ OPTIONS` of H-10 was right for the two answers beside it and reached nothing else. Six tests upstream, four of them red without the fix; eight probes here, and the demo's two hand-registered `HEAD` handlers are gone, which is what makes the gate's existing `HEAD` checks measure the derivation. Against the unfixed library `h1semantics` then reads 67/73 — including the plain `HEAD /` that had been green since A2 because the demo covered the gap |

---

# Suggested sequence

```
✅A0 ──▶ ✅A1 ──┬──▶ ✅A2 ──▶ ✅A3 ──▶ ✅A11 (CI: build + harnesses + curl)
                │
                ├──▶ ✅A4  (Autobahn — both directions, both gated nightly)
                │
                ├──▶ ✅A5, ✅A6, ✅A7, ✅A8  (external suites)
                │
                └──▶ ✅A12 (cache-tests, through a proxy of its own)

Track B in parallel: all fifty-four are in. H-5, on 2026-11-21, was the last of the
first forty-three. H-44 to H-49 came out of A12 the next day, H-44 and H-46 were fixed that day, H-47, H-45 and H-48 on 2026-11-24, and H-49 on 2026-11-25. H-50, the client retrying a `POST`, was filed and fixed the same day, and so was H-51, `Content-Type` read by splitting on `;`, on 2026-11-27. H-52, a field on two lines read as absent, was found the same day with the cookies, which fixed it for `Cookie` and `Set-Cookie`, and its second half followed the same day. H-53, the transfer codings other than `chunked`, was the matrix's own ❌ for RFC 9112 §7, measured and fixed the same day, and H-54, RFC 9421, its last ❌, on 2026-11-28. ✅H-1 and ✅H-2 first
(small, high leverage), then ✅H-3 and ✅H-16, the two Warden findings
✅H-25 and ✅H-26, and ✅H-4 ✅H-6 ✅H-8 ✅H-21 ✅H-22 together on
2026-09-26. ✅H-29 and ✅H-30 came out of A6, ✅H-10 out of A8 and ✅H-27
out of A9 — the four that no amount of reading the code had produced. A3 and
A4 turned out to need none of them, so nothing was ever waiting on this track.
```

**First milestone:** ✅ A0 ✅ + A1 ✅ + A2 ✅ + A3 ✅ + H-1 ✅ + H-2 ✅ — a
runnable demo host, the raw-wire gate, the curl matrix, and the two Hermod fixes
that are cheap and obviously right. Six of six, finally: H-2 turned out to be
four fixes rather than one, and the last of them closed on 2026-09-24. The
number is now **334**, and 99 of those come from a client nobody here wrote
— the first part of it that is not self-assessment.

**Second milestone:** ✅ A4 + ✅ A11 + ✅ A5 — Autobahn reproducible from a
clean checkout in both directions, CI green on two legs, proxy interop. Three of
three, and with A5 in there is no track left open: **A0–A12 are all done.** What
remains is Track B and keeping the suites honest as their peers move.

---

# Settled

- **Track B goes upstream.** Findings are fixed in Hermod via branch → PR →
  merge → submodule bump, as in the other Vanaheimr projects. See the workflow
  section above.
- **Containers run in WSL/Debian.** Docker 26.1.5 is already installed there
  (the daemon needs `sudo service docker start` — WSL runs without systemd).
  The runner scripts therefore get a `.sh` variant invoked through
  `wsl -d Debian`, not a Docker Desktop dependency. Debian also carries a
  *second* curl (8.14.1) built **with** nghttp2/nghttp3 — the useful complement
  to the Windows curl 8.21, which has no HTTP/2 at all: the Windows one cannot
  accidentally upgrade, the Debian one proves `--http1.1` and ALPN are honoured.
- **Test placement follows the HTTP/2 repo.** In-process unit and integration
  tests live with the stack in `HermodTests/` (filter
  `FullyQualifiedName~Hermod.Tests.HTTP.`); this repository holds
  only the demo-driven raw-wire harnesses, the third-party suite drivers and the
  tooling. A2 produces harnesses, not NUnit
  fixtures — a Track B fix's regression test goes upstream with the fix.
- **Remotes.** `origin` → GitHub, plus `git1`/`git2` on graphdefined.com, as in
  the other Vanaheimr repositories. Default branch `master`.

# Open questions

1. ~~**Lift or duplicate?**~~ H-2 and H-5 exist in usable form in `Hermod/HTTP2/Core/`.
   Move them to a version-neutral namespace shared by HTTP/1, /2 and /3, or
   reimplement per version? The shared route is better but touches the HTTP/2
   stack, which is currently at 146/146 h2spec and 481/517 Autobahn (+36 declined).
   **Answered: lifted, both.** H-2's coding went to `HTTP/General/` on
   2026-09-24, and H-5's cache to `HTTP/Caching/` on 2026-11-21, which fixed
   the HTTP/2 cache's deviations from RFC 9111 along with it. H-3, H-37 and
   H-38 lifted the same way.
