# Contributing

Use GitHub issues for bugs and proposals, and pull requests for changes.
Report suspected vulnerabilities privately using the [security policy](SECURITY.md).

In bug reports, include the adapter and dependency versions, the output of
`swift --version`, the operating system and architecture, and a small example
that reproduces the problem. For performance reports, include the backend,
build configuration and workload.

Cover changes in behaviour with tests and update the DocC guides when public
usage changes. Run `scripts/preflight.sh` and the checks relevant to the change.
The [validation guide](docs/VALIDATION.md) covers tests, formatting tools,
documentation and code generation.

Contributions are submitted under the [Apache License 2.0](LICENSE).
