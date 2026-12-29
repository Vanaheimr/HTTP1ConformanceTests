# Working on HTTP1ConformanceTests

This repository tests an HTTP/1.0 and HTTP/1.1 stack written from scratch in
C#, and holds a demo server that runs it. The stack itself is not here. It is in
the submodule `libs/Hermod`. Use English for code, comments, documentation and
commit messages.

This file is the short version. [CLAUDE.md](CLAUDE.md) has the working notes
with their reasons, and every figure. Read the part about what you are changing.

## Find the right file

| Area | Where |
| --- | --- |
| The HTTP/1.x stack | `libs/Hermod/Hermod/HTTP1/`, and `libs/Hermod/Hermod/HTTP/` for what HTTP/2 and HTTP/3 share |
| The stack's own tests | `libs/Hermod/HermodTests/HTTP/` |
| The demo server and its routes | `Demo/`, described in [Demo/README.md](Demo/README.md) |
| Tests over a raw socket | `tests/h1*/`, on top of `tests/H1Core/` |
| Drivers for other clients, servers, proxies and suites | `tests/*.sh`, described in [tests/README.md](tests/README.md) |
| Differences that are known and accepted | `tests/*-known.txt`, `tests/h1fuzz/known-findings.txt` |
| Which RFC is supported how far | [README.md](README.md) |
| Findings (`H-1` and up) and the plan | [PLAN.md](PLAN.md) |
| What was done when, and what was measured | [docs/BUILD_LOG.md](docs/BUILD_LOG.md), new entries at the end |

## Build and test

You need the .NET 11 SDK, curl and bash. On Windows, Git Bash will do.

```sh
git submodule update --init
dotnet build HTTP1.slnx
tests/run-tests.sh           # the gate: starts the demo, runs every harness
tests/run-tests.sh --tls     # the same over TLS
dotnet test HTTP1.slnx --filter "FullyQualifiedName~Tests.HTTP."
```

- `tests/run-tests.sh --no-build --filter attack` runs the harnesses with
  `attack` in their name.
- The gate uses the ports 8080, 8081 and 8443, so run one at a time.
- `--wsl` adds a second curl and clients and servers in other languages. It
  makes the demo listen on every interface, so use it only when you mean to.
- Autobahn, the proxies and http-garden need Docker. No script starts the
  daemon.
- CI runs the gate and the HTTP tests on Windows and on Debian. The slow suites
  run in the nightly.

## Rules to keep

- **Fix the stack in Hermod, not here.** A defect found here becomes a branch
  and a pull request in [Vanaheimr/Hermod](https://github.com/Vanaheimr/Hermod),
  with a regression test beside the fix. After the merge, the submodule moves
  here. Do not work around a defect in the demo or in a harness.
- **The RFC decides**, not what the stack does today and not what another
  server does. Name the section in the check.
- **Know what would make a check red.** See it fail before you trust it. A
  check that did not run must not look like one that passed.
- **Accept a difference only by name and with its reason** in the file for it. A
  row there that no longer applies has to go.
- **Tests of single classes belong in Hermod.** This repository holds what needs
  the running demo or a foreign program.
- **Nothing in the stack may use** Kestrel, `HttpListener` or `System.Net.Http`,
  and it gets no new package.
- **Runner scripts are bash**, with LF line endings, and run on Windows and Linux.
- **Do not commit `libs/Hermod` by accident.** While it is on a branch of its
  own, `git add -A` records a commit nobody else has. Add files by name.

## Style

Follow the code around you: framework type names (`String`, `Int32`, `Boolean`),
aligned columns, `#region` blocks, the RFC section in the comment, and one
public type per file, named after it. Keep each file's line endings and byte
order mark.

## Prepare the change

- Run the gate over cleartext and over TLS. For a change in Hermod, run Hermod's
  whole test suite too.
- After moving a submodule, build `HTTP1.slnx` first: Hermod's own tests do not
  notice when the demo no longer compiles. Then measure the figures again at
  exactly that commit, and update them in README.md, CLAUDE.md, PLAN.md and
  tests/README.md.
- Add an entry to [docs/BUILD_LOG.md](docs/BUILD_LOG.md) with what was measured
  and what was not.
- Vulnerabilities are reported privately. See [SECURITY.md](SECURITY.md).
- State which checks you ran and which you left out.
