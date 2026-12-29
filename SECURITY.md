# Security Policy

This repository holds a demo host, conformance harnesses and drivers for
third-party suites. The HTTP/1.x stack they test lives in
[Hermod](https://github.com/Vanaheimr/Hermod), so a vulnerability found with
them is most likely a vulnerability there.

## Reporting Security Vulnerabilities

Please **do not** report security vulnerabilities through public GitHub issues.

Instead, report them privately, for Hermod and for this repository alike:

- **GitHub Private Vulnerability Reporting:** [Report a vulnerability in Hermod](https://github.com/Vanaheimr/Hermod/security/advisories/new)
- **Email:** github@graphdefined.com

Please include a clear description of the issue and the steps to reproduce it.
The bytes on the wire are the best description there is: a failing check of one
of the harnesses under `tests/`, or a request that shows it against the demo.

## What is not a vulnerability

- The demo host is a test target. Its keys, passwords and self-signed
  certificates are public on purpose, and it is not meant to be reachable from
  a network. It listens on loopback unless it is started with `--bind-any`.
- The differences recorded in `tests/*-known.txt` and in `docs/` are known,
  those of other servers, proxies and clients included.
