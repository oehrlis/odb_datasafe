# Contributing to odb_datasafe

Thanks for your interest. `odb_datasafe` is an independent open-source project (Apache-2.0), **not an Oracle
product**. Contributions are welcome via issues and pull requests.

## Before you start

- Search the [issues](https://github.com/oehrlis/odb_datasafe/issues) first. For larger changes open an issue to
  discuss the idea before you write code.
- Never put real credentials, tenancy OCIDs, hostnames or customer data into issues, commits or tests.
  Vulnerabilities: see [SECURITY.md](SECURITY.md).

## Development setup

Needed: Bash 4+, `oci` (OCI CLI), `jq`, [`bats`](https://github.com/bats-core/bats-core),
[`shellcheck`](https://www.shellcheck.net/), [`shfmt`](https://github.com/mvdan/sh), `markdownlint`.

```bash
git clone https://github.com/oehrlis/odb_datasafe.git && cd odb_datasafe
make tools   # show installed development tools
make check   # lint + format-check + tests
```

`make help` lists all targets. CI runs the same checks on every pull request.

## Pull requests

1. Branch from `main`: `type/short-description`, for example `fix/target-list-filter`.
2. Keep the change small and focused. One topic per pull request.
3. Add or adapt a BATS test in `tests/` for every behavior change.
4. Run `make check` locally; it must pass. CI uses the shellcheck from Ubuntu - `make lint-ci` reproduces it.
5. Update [`CHANGELOG.md`](CHANGELOG.md) under the unreleased section.
6. Commit messages follow Conventional Commits: `type(scope): description`
   (`feat`, `fix`, `docs`, `refactor`, `chore`, `test`, `ci`).

## Script conventions

- `set -euo pipefail`, shellcheck-clean, formatted with `make format`.
- Scripts that change something take `--dry-run`, `--help` and, for destructive actions, a confirmation or
  `--apply`. New scripts start from `bin/template.sh`.
- Errors go to stderr. No hardcoded secrets; passwords come from files or the environment.
- Portable between macOS (BSD tools) and Linux: no `grep -P`, no `sed -i ''`.
- Markdown follows `.markdownlint.json` (line length 120, language on every code block).

## License

By contributing you agree that your contribution is licensed under the [Apache License 2.0](LICENSE).
