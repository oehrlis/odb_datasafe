
# Changelog

All notable changes to the OraDBA Data Safe Extension will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added

- `ds_target_reconcile.sh` (#32, phase 1): compares the registered targets with an expected set
  (`--expected-file`, `--expected-list`) and reports missing, orphaned and moved targets, plus expected
  targets that are not ACTIVE. Read-only. `--filter`, `--ignore-file` (wildcards), `--no-move-detection`,
  `--plan-delete` and `--plan-script` (delete commands, always `--dry-run`, no register plan). It names its
  scope and the fact that compartments without read permission are invisible; an OCI error gives exit 2 and no
  report, zero visible targets a warning. Session decisions (reversible): "moved" needs an optional second
  column (compartment OCID) in the expected set; exit 0 also when findings exist. Doc: `doc/target_reconcile.md`,
  tests: `tests/script_ds_target_reconcile.bats`. Phase 2 (OCI-native discovery) stays open
- OCI Console links: `oci_console_url` (OCID + region -> link), `console_links_enabled` and
  `console_links_annotate` in `lib/common.sh`; `--console-links` / `DS_CONSOLE_LINKS=true` in
  `ds_trail_report.sh`, `ds_audit_trail_state.sh`, `ds_audit_reconcile.sh`, `ds_target_audit_trail.sh --list`,
  `ds_target_details.sh`, `ds_target_list.sh --mode details` and `ds_tg_report.sh`. Off by default; CSV gets
  `console-url` as last column, JSON a `console-url` field - existing columns do not move. Resource types in
  the table: Data Safe target database, compartment, compute instance; any other type gives no link.
  Session decision (reversible): the Data Safe on-premises connector and audit profile paths are not in the
  table because the Console route was not verified. Tests: `tests/lib_console_links.bats` and one block per script
- `README.md`: example output of `ds_trail_report.sh` and the `ds_audit_reconcile.sh` dry-run (invented values)
  and a section on the Console links

- Public-readiness: `SECURITY.md`, `CONTRIBUTING.md`, a "not an Oracle product, no Oracle support" notice, a
  5-minute start and a read/write table of all scripts in `README.md`

- `scripts/header_version.sh`, `make check-header-version` (part of `make lint`) and `make sync-header-version`:
  the `# Version....:` header of every script in `bin/` and `lib/` must name the `VERSION`. The
  `version-bump-*` targets set it and commit it with `VERSION` and `.extension` (they refuse to run with
  uncommitted changes in `bin/` or `lib/`). Tests: `tests/script_header_version.bats`

### Changed

- `LICENSE`: complete Apache-2.0 text (the file held only the short notice, GitHub could not detect the license).
  `README.md` and `doc/index.md` name v1.4.0 as latest release (both still said v0.20.4)
- Script headers: the 39 `bin/` and `lib/` scripts name v1.4.0 (31 of them still said v0.19.1). Decision
  (session, reversible): keep and sync the header version rather than drop it - the OraDBA header convention
  names it, and the runtime version keeps coming from `.extension`

### Removed

- `tasks/` and `doc/review/` (framework review v0.20.4 -> v1.0.0, 21 files) leave the tree and are gitignored;
  work notes live in the private worknotes repo. Last commit with content: `908b39f`
  (`git show 908b39f:doc/review/REVIEW.md`)

### Fixed

- `make format-check` could not fail: `|| (echo ... && exit 1)` left only the subshell, so the target exited 0
  with shfmt findings. It now exits 1 (braces instead of a subshell). 11 scripts in `bin/` and `lib/` are
  shfmt-clean again (`-i 4 -bn -ci -sr`, shfmt 3.15.0; CI installs 3.12.0 via apt and does not run
  `format-check`) (#27)
- `ds_target_register.sh` derived the service name without `--service` as the bare PDB name (SID for a CDB
  root), while `ds_target_update_service.sh` uses `SERVICE_TEMPLATE` / `ROOT_SERVICE_TEMPLATE` / `DB_DOMAIN`.
  Both now use `ds_derive_service_name` / `ds_expand_service_template` in `lib/ds_lib.sh` (default
  `{pdb}_exa.{domain}`); a root target without `ROOT_SERVICE_TEMPLATE` keeps the SID. `--service` is
  unchanged. Tests: `tests/lib_ds_service_template.bats`, `tests/script_ds_target_register.bats` (the compute
  dry-run test now expects the template-derived name). BATS test count in README and `doc/index.md`: 541 (#25)
- Audit trail states: Oracle removed the `status` values `IDLE`, `RECOVERING` and `RETRYING` (September 2026).
  They no longer count as collecting (`ds_trail_is_collecting`, `ds_audit_reconcile.sh` compliant bucket,
  `ds_target_audit_trail.sh --list`, `ds_trail_report.sh` summary). The known states live in one place
  (`DS_TRAIL_KNOWN_STATES` in `lib/ds_lib.sh`, mirrored by `trail_state_known` in the jq prelude, a test keeps
  both in sync). Any other state - a removed one in an old snapshot, one Oracle adds, `UNKNOWN` - is never
  folded into another bucket: `ds_trail_report.sh`, `ds_audit_reconcile.sh` and `ds_audit_trail_state.sh` name
  it with its count in a WARN, `ds_trail_report.sh` counts it in a new `unknown` column (table, JSON summary,
  last CSV column so positional readers keep working), `ds_target_audit_trail.sh --list` marks it
  `unknown state` and the start path skips such a trail with a WARN instead of starting it.
  `ds_audit_trail_state.sh` uses the shared jq prelude instead of its own copy of the state logic.
- README and `doc/index.md`: BATS test count 529 (was 496 / 414)
- Release asset `.sha256`: `scripts/build.sh` writes the checksum from inside `dist/`, so the file names the
  tarball without a path and `shasum -a 256 -c` works next to a downloaded asset (it held the absolute CI
  runner path up to 1.4.0). Test: `tests/template_helpers.bats`
- `SCRIPT_VERSION` in 29 `bin/` scripts: the `|| echo '<version>'` fallback after `grep | awk | tr` was never
  reached (`tr` ends the pipe with status 0) and named stale versions (0.19.1, 1.1.0, 1.2.0, 1.3.2);
  `ds_database_prereqs.sh` had `0.19.0` hard-coded. All read `version:` from `.extension` with awk and say
  `unknown` when it is missing (#28). Test: `tests/script_version_source.bats`

## [1.4.0] - 2026-11-24

### Added

- `bin/ds_fleet_assessment_stats.sh` - read-only fleet aggregates from LATEST user and security assessments:
  target lifecycle counts, accounts, DBA role holders (total, median, targets above threshold), expired, idle
  and never-logged-in accounts, account-status breakdown, top HIGH findings by affected targets and snapshot
  range. Counts only - no user names, target names or OCIDs on stdout; raw JSON in a temp workdir removed at exit
  (`--keep-workdir`). Options `--idle-days`, `--dba-threshold`, `--top`. The OCI call shape is untested against a
  live tenancy; failed list-users calls and missing fields are reported as WARN. Tests:
  `tests/script_ds_fleet_assessment_stats.bats`

### Fixed

- README: test and script counts corrected (496 BATS tests, 33 executable scripts in `bin/`; was 414 / 32)
- `doc/oci-iam-policies.md`: the MFA examples were labelled "Restrict by time window" and "Restrict delete
  operations to specific times" - labels now match the policy (require MFA)

### Changed

- Docs and examples neutralised: `ds_tag_namespace.sh` usage uses `--oci-profile MYPROFILE`; customer name
  references removed from `tasks/` notes

### Removed

- `tasks/plan-lrn6087-lab-fixes.md` - all eight LRN6087 lab defects fixed and released as 1.3.2, issues #18-#24
  closed; the planned oci-labs/lab update is dropped (no lab change after the demo). Last content:
  `git show 6222605:tasks/plan-lrn6087-lab-fixes.md`

## [1.3.2] - 2026-10-26

### Added

- `make lint-ci`: runs `lint-shell` with the shellcheck of the CI runner (apt, `ubuntu:24.04` container) - the
  local brew release is newer and missed SC2154 that failed the v1.3.0 build. `make tag` runs it first;
  `SKIP_LINT_CI=1` skips it with a warning

### Fixed

- `create_ds_admin_prerequisites.sql`: `CONTAINER=ALL` on `CREATE PROFILE` only in `CDB$ROOT` - since v0.22.0 every
  PDB run of `ds_database_prereqs.sh` stopped with ORA-65140 (invalid common profile name), so `--all` and `--pdb`
  created no local `DS_ADMIN` (found on a fresh 26ai lab, 2026-10-23)
- `ds_database_prereqs.sh`: **a failed user or grant step fails its scope** (#19) - `create_ds_admin_user.sql`
  switched to `WHENEVER SQLERROR CONTINUE` and `datasafe_privileges.sql` only prints its errors, so a run with
  ORA-28003 and ORA-44001 ended with `Done` and rc 0, without a user. Every ORA-/SP2- line now fails the step
  with scope and ORA code; no grants without a user; `--all` continues with the other scopes and ends with
  rc 1 and a list of failed scopes. Scopes left to manual steps (Database Vault) are named at the end
- `ds_database_prereqs.sh`: the temp SQL files - the user script gets the secret as argument - were never
  removed (registered inside a command substitution), on macOS the second run failed (`mktemp` template with
  a suffix), `--debug` echoed the line with the secret, and `--dry-run` ended with rc 1
- `create_ds_admin_user.sql`: the secret is checked against the password verify function of the profile
  before any DROP/CREATE/ALTER (#20) - the error names the rule ("password must contain 1 or more special
  characters") instead of a bare ORA-28003, and `--force` no longer drops the user before a doomed CREATE
- Connector bundle generation (`ds_connector_create.sh`, `ds_connector_update.sh`): the password goes in a
  0600 `--from-json` file (#21) - the OCI CLI does not expand `--password file://<path>` and sent the path
  itself (400 "Invalid input"); a password that misses the complexity rule is rejected with the rule
- A failed OCI call logs status, code and message of the service error (#22) - a 400 LimitExceeded showed
  only `OCI command failed (exit 1)` and an empty ERROR line. `ds_target_delete.sh` keeps the error of its
  delete calls instead of discarding it
- `ds_target_register.sh -n` no longer needs the secret (#23) - the dry run masks it in the payload anyway
- Name resolution (`-T <name>`) skips DELETED and DELETING targets (#18) - after a delete and a new
  registration under the same name, the deleted target won; a name that only matches deleted targets says so
- The cached target lists are dropped after a target is registered or deleted, and a name missing from a
  cached list gets one fresh fetch (#24) - `ds_target_audit_trail.sh -T <new target>` failed with
  `Target not found` for up to `DS_TARGET_CACHE_TTL` seconds after the registration

### Removed

- Tag `v1.3.0` (release build failed, no asset was ever published) - 1.3.1 is the release with `--type`

## [1.3.1] - 2026-10-20

### Fixed

- Release build: shellcheck 0.9 (CI) reported SC2154 for `$stderr` in
  `tests/script_ds_target_register.bats` (set by `run --separate-stderr`) - the v1.3.0 release workflow failed
  and published nothing; 1.3.1 is the first release with `ds_target_register.sh --type`

## [1.3.0] - 2026-10-20

### Added

- `bin/ds_target_register.sh`: **`--type exacc|compute|onprem` registers
  installed databases on OCI Compute and on premises** through an on-premises
  connector. `exacc` stays the default; existing calls build the same
  DATABASE_CLOUD_SERVICE / CLOUD_AT_CUSTOMER payload as before.
  - `compute`: `--instance-id` (ocid1.instance...) and `--host-ip` required;
    INSTALLED_DATABASE / ORACLE_CLOUD with `instanceId`, `ipAddresses`,
    `listenerPort`, `serviceName`.
  - `onprem`: `--host-ip` required; INSTALLED_DATABASE / ON_PREMISES.
  - `--host-ip` takes a comma-separated list (one `ipAddresses` entry each).
  - For both, `-H` is a plain name for the display name and tags: no DB node,
    VM cluster or pluggable database lookup, and the compartment comes from
    `-c`, `DS_REGISTER_COMPARTMENT` or `DS_ROOT_COMP`. The default display
    name is `<host>_<sid>_<pdb|CDBROOT>` with the `-H` short name (or the
    local short hostname, with a warning); a `_` in the host becomes `-` so
    the name parsers still split it into three parts.
  - Missing or invalid flags per type fail before any OCI call; flags a type
    does not use (`--cluster`, `--instance-id`, `--host-ip`) are named in a
    warning, not dropped silently. `--port` must be numeric.
- `tests/script_ds_target_register.bats`: 16 cases against a fake `oci` -
  payload per type in dry-run, required-flag errors, invalid type/port,
  ignored-flag warnings, display-name derivation, exacc default unchanged.

### Changed

- `bin/ds_target_register.sh` `--dry-run`: the payload (password masked) is
  printed as JSON on stdout instead of TRACE log lines, so it can be piped to
  `jq`. Log output stays on stderr.

## [1.2.1] - 2026-10-15

### Fixed

- `bin/ds_audit_trail_state.sh`: **every run aborted right after start, with no
  reason given.** `parse_args` ended on a `[[ ... ]] && log_warn` list; without
  a positional argument the false test became the function's return code and
  tripped the ERR trap. The handler only reported the call site in `main()`,
  which pointed the search at `validate_inputs`. Now an `if`.
- `bin/ds_audit_trail_state.sh`: an empty result reported `TOTAL` as `null`
  instead of `0`.
- `lib/common.sh` `error_handler`: names the failed command next to the line
  number, so a non-zero function return no longer looks like an error at the
  caller. It no longer dies on `BASH_SOURCE[1]: unbound variable` when the
  trap fires outside a sourced file.
- `lib/common.sh` `load_config`: an ignored group/world-writable or
  foreign-owned config file is now reported at ERROR level, not WARN, so
  `LOG_LEVEL=ERROR` can no longer hide it. The message says its settings are
  not applied and gives the `chmod` / `chown` command that fixes it.
- `--all` in 13 `bin/ds_*.sh` scripts: an invalid `--all` gave two errors - the
  specific reason from `ds_resolve_all_targets_scope`, then a generic
  "Invalid --all usage" from the caller. The resolver is now the only message
  source and names the fix (for a missing `DS_ROOT_COMP` it also points at an
  ignored config file); callers end in `|| exit 1`.
- `tests/script_ds_audit_trail_state.bats`: first tests for the script -
  snapshot run, `-c` run against a fake `oci`, stray positional argument,
  empty result, ignored config hint (also with `LOG_LEVEL=ERROR`), `--all`
  without `DS_ROOT_COMP` and with `-c`, and the `error_handler` message.

### Changed

- `tasks/lessons.md`: three lessons from 2026-08-23 marked as promoted to the
  `oracle-datasafe` and `bash-performance` rules.

## [1.2.0] - 2026-10-06

### Added

- `bin/ds_tag_namespace.sh`: **create or align a defined-tag namespace from a
  JSON definition, whatever its current state.** Handles a missing, present or
  retired namespace and, per key, missing, retired, other description, other
  cost-tracking flag or other validator. Plan is the default - every difference
  is printed and nothing changes until `--apply`. Nothing is ever deleted;
  keys the tenancy has but the definition does not list are named and left
  alone. Removing values from an ENUM validator is skipped and named unless
  `--allow-shrink` is given (resources may still carry the removed values, OCI
  does not re-validate them); `--apply` then exits 3 so a skipped change cannot
  pass as "in sync". Validators are compared as sets - a different order is not
  a change.
- `tests/ds_tag_namespace.bats`: ten cases against a fake `oci` - in sync,
  namespace missing, namespace retired, key missing, key retired, ENUM shrink
  with and without `--allow-shrink`, ENUM grow, ENUM to free text, unlisted
  key, duplicate key in the definition.
- `doc/quickref.md`, `doc/audit_reconcile.md`: the new script, and that keys of
  a SIEM delivery path such as `SiemWorker` are not set by the tagging scripts.

## [1.1.2] - 2026-08-24

### Fixed

- `lib/ds_lib.sh`: **`ds_list_targets()` multi-value `--lifecycle` filter
  silently returned only the targets matching the last state in the list.**
  `oci data-safe target-database list --lifecycle-state` is a single-value
  parameter; repeating it makes only the last value effective. Measured on a
  600-target compartment: `-L "ACTIVE,NEEDS_ATTENTION"` returned 43 instead of
  596, and reversing the order returned 553 instead of 596. For a single state
  the server-side filter is kept (cheaper). For two or more states the
  `--lifecycle-state` flag is omitted and the result is reduced client-side
  via `jq`.

### Added

- `bin/ds_audit_trail_state.sh`: new script for trail-centric state reporting
  directly from the OCI `audit-trail list` API. One bulk call per compartment,
  no target join. Useful for monitoring collection progress after a reconcile
  run. Supports `--state` filter, `-r/--filter` regex on display-name,
  `--summary-only`, `--no-summary`, and `--format table|csv|json`.

## [1.1.1] - 2026-08-24

### Fixed

- `lib/ds_lib.sh`, `bin/ds_trail_report.sh`: **`ds_trail_report.sh` aborted with
  `jq: Argument list too long`** on any compartment holding a few hundred
  targets. Verified against a 1352-target tenancy, where the report failed
  before printing a single row. Large JSON payloads were handed to `jq` as
  command-line arguments, which exceeds `ARG_MAX`. Five call sites fixed:
  - `ds_collect_trail_items()`: the merge accumulator re-serialized the entire
    result set through `--argjson` once per compartment - both over `ARG_MAX`
    and quadratic in the number of compartments. Results are now appended to a
    temp file and merged in a single `jq -s` pass.
  - `ds_build_trail_rows()`: `--argjson trails` / `--argjson profiles` replaced
    by `--slurpfile` from temp files.
  - `ds_trail_report.sh`: `--save-trails-json` / `--save-profiles-json` wrap
    their payload via stdin instead of `--argjson`.
  - `ds_trail_report.sh`: JSON output passes the rows on stdin; only the
    per-environment summary, which stays small, remains on argv.

- `.github/workflows/release.yml`: the release step now sets `draft: false` and
  `prerelease: false` explicitly and fails on unmatched files. Seven orphaned
  draft releases had accumulated in the repository (`v1.0.10`, `v0.18.3`,
  `v0.18.2`, `v0.17.5`, `v0.12.2`, `v0.11.1`, `v0.6.0`), one of them without
  any assets. A new "Verify build artifacts exist" step aborts the run before
  a release is created when the tarball or its checksum is missing, instead of
  publishing an empty release. Triggers and `make_latest` behaviour are
  unchanged, so tag pushes still release automatically and the newest release
  is still marked as latest.

## [1.1.0] - 2026-08-24

Audit reconcile and trail reporting for the Data Safe to SIEM pipeline.

### Added

- `bin/ds_audit_reconcile.sh`: new reconcile run that compares the desired and
  the actual audit state in a compartment subtree and closes the gap. Tags
  targets that lack `DBSec.ContainerStage`, triggers audit trail discovery for
  targets without a trail object, and starts trails in state `NOT_STARTED`.
  Trails in `NEEDS_ATTENTION` are reported only, never touched. The run is
  idempotent and is a dry-run unless `--apply` is given. `--limit N` caps the
  number of writes per run - a tag update, a trail discovery and a trail start
  each count as one - so a rollout can proceed in waves with a volume check in
  between. The work is delegated to `ds_target_update_tags.sh`,
  `ds_target_audit_trail.sh` and the audit profile API; no logic is duplicated.
- `bin/ds_trail_report.sh`: new report of the audit trail state per target,
  grouped by environment, in `table`, `csv` or `json`. Reports target name,
  environment, container type, trail state, auto-purge, and the collected
  audit volume from the audit profile, plus a per-environment summary. Three
  bulk API calls regardless of the number of targets. `--state` narrows the
  report to the states that still need work, `--summary-only` produces the
  gate for the next rollout wave.
- `bin/ds_find_untagged_targets.sh`: new `-k`/`--tag-key` option to check for a
  specific key inside the namespace (for example `ContainerStage`) instead of
  the namespace as a whole. A target holding `DBSec.Environment` but no
  `DBSec.ContainerStage` was previously reported as tagged.
- `lib/ds_lib.sh`: audit trail and audit profile helpers - `ds_list_audit_trails`,
  `ds_list_audit_profiles`, `ds_collect_trail_items`, `ds_trail_items`,
  `ds_trail_effective_state`, `ds_trail_is_collecting`, `ds_trail_is_startable`,
  `ds_discover_audit_trails`, `ds_build_trail_rows`, `ds_trail_summary_json`,
  `ds_format_bytes`, and the shared `DS_TRAIL_JQ_PRELUDE` jq function library.
- `doc/audit_reconcile.md`: rollout guide for the wave-based reconcile.
- `tests/lib_ds_audit_trail.bats`, `tests/script_ds_audit_reconcile.bats`,
  `tests/script_ds_trail_report.bats`: 61 new tests covering state derivation,
  the change budget, the skip flags, and the fixed start-time and auto-purge
  policy.

### Fixed

- `bin/ds_target_audit_trail.sh`: an audit trail carries two independent state
  fields - `lifecycle-state` (`ACTIVE`, `NEEDS_ATTENTION`, `FAILED`) and
  `status` (`NOT_STARTED`, `COLLECTING`, `IDLE`, `STOPPED`, ...). The script
  read only `lifecycle-state`, so `--list` could never show `NOT_STARTED`, and
  the skip check in `start_audit_trails()` compared `lifecycle-state` against
  `COLLECTING`/`STARTING`/`RESUMING`, which never matches. Every run therefore
  issued a start call for trails that were already collecting. Both the list
  and the start path now evaluate the combined state.
- `bin/ds_find_untagged_targets.sh`: the `csv` output piped the `@csv` result
  back into `jq -r '.'`, which fails on any non-empty row. The command aborted
  with a jq parse error whenever an untagged target was found. A missing
  `compartment-id` now renders as `N/A` instead of an empty field.

## [1.0.10] - 2026-07-10

### Fixed

- `lib/common.sh`: corrected `shfmt` formatting — `2>/dev/null` redirections in
  `load_config()` changed to `2> /dev/null` to pass `make format-check` in CI.
- `lib/common.sh`: resolved symlinks before the `find -perm` check in
  `load_config()` so that config files reached via a symlink are validated
  against the target's permissions rather than the symlink's own mode (macOS
  symlinks always appear 0777 and cannot be `chmod`'d, causing the
  group/world-writable guard to reject valid 600 configs).
- `bin/ds_target_reregister.sh`: refactored `do_reregister_create_delete()` to
  delegate to `ds_target_register.sh` (new target creation) and `ds_target_delete.sh`
  (old target deletion with dependency cleanup — audit trails, assessments, policies).
  Connector OCID is extracted from the source target's `connection-option` and passed
  to `ds_target_register.sh` via `--connector`. Credentials are now required when
  the cluster changes; `validate_inputs()` fails early with a clear message if
  `DS_SECRET` is empty in the cluster-migration path.

## [1.0.7] - 2026-07-03

### Fixed

- `bin/ds_target_reregister.sh`: fixed `validate_inputs()` calling `require_oci_cli`
  before required-parameter checks (`--target`, update constraints). In CI environments
  without OCI CLI installed, BATS tests for missing-parameter errors saw
  "Missing required commands: oci" instead of the expected param-specific message.

## [1.0.6] - 2026-07-01

### Fixed

- `bin/ds_target_reregister.sh`: fixed `compute_new_db_details()` using camelCase
  patch keys (`vmClusterId`, `serviceName`, `listenerPort`) while OCI returns
  kebab-case (`vm-cluster-id`, `service-name`, `listener-port`). The `jq '. + $patch'`
  merge added duplicate keys with conflicting values instead of overwriting, causing
  OCI CLI to reject the `--database-details` JSON with exit 1.

## [1.0.5] - 2026-07-01

### Fixed

- `lib/common.sh`: replaced `LC_ALL=C` with `LC_COLLATE=C` to preserve ASCII sort
  order without clobbering `LC_CTYPE`; `LC_ALL=C` caused Python/Click to abort with
  a `RuntimeError` on systems where `LANG` is unset or POSIX (e.g. NFS-mounted
  minimal environments).
- `lib/common.sh`: added `PYTHONIOENCODING=utf-8` export so OCI CLI Python
  process uses UTF-8 I/O even on sparse-locale systems.
- `lib/oci_helpers.sh`: added specific error branch for the Click
  `"configured to use ASCII"` RuntimeError with a clear `export LANG=en_US.UTF-8`
  hint.

## [1.0.4] - 2026-06-30

### Added

- `bin/install_datasafe_service.sh` `generate_sudoers_file()`: added `enable` and
  `disable` to `ORADBA_DATASAFE_CTL` alias; added second alias
  `ORADBA_DATASAFE_ADMIN` granting NOPASSWD for `install_datasafe_service.sh` and
  `uninstall_all_datasafe_services.sh`; bin path resolved at generation time via
  `BASH_SOURCE[0]`.
- `doc/quickref_root_admin.md`: new one-page cheatsheet for Unix/root admins covering
  install, uninstall, status, and service control commands; replaces the old
  `quickstart_root_admin.md`.

### Changed

- `doc/install_datasafe_service.md`: complete rewrite as comprehensive DBA reference -
  two-phase model overview table, directory structure, Phase 1 Prepare and Phase 2 Install
  sections with exact step lists, dedicated Sudo Configuration section (consolidated
  `/etc/sudoers.d/oradba-datasafe` model and DBA self-service workflow), Service
  Management, Uninstall, oradba_dsctl.sh integration, Options Reference table,
  Environment Variables table, and Troubleshooting (5 scenarios); absorbs content
  from the deleted runbook.
- `doc/index.md`: documentation section updated to reference `quickref_root_admin.md`
  and revised `install_datasafe_service.md`; Service Management quick example updated
  to show two-phase workflow.

### Removed

- `doc/quickstart_root_admin.md`: replaced by `quickref_root_admin.md`.
- `doc/runbook-datasafe-services.md`: operational and troubleshooting content absorbed
  into the rewritten `install_datasafe_service.md`.

## [1.0.3] - 2026-06-29

### Changed

- `bin/install_datasafe_service.sh`: `generate_sudoers_file()` refactored to
  produce a single shared `/etc/sudoers.d/oradba-datasafe` file covering all
  connectors via a `Cmnd_Alias ORADBA_DATASAFE_CTL` wildcard
  (`oracle_datasafe_*.service`); runas tightened from `(ALL)` to `(root)`;
  `status`, `is-active`, `is-enabled`, and `journalctl` rules removed (those
  work unprivileged); dual-path alternate entries removed in favour of a single
  path resolved at install time via `command -v systemctl`
- `bin/install_datasafe_service.sh`: `install_service()` now removes legacy
  per-connector sudoers files (`/etc/sudoers.d/${OS_USER}-datasafe-*`) before
  writing the consolidated file; file is written via `mktemp` + `visudo -cf`
  validation + `install -m 0440 -o root -g root`; idempotent - skips install
  if `/etc/sudoers.d/oradba-datasafe` already exists
- `bin/install_datasafe_service.sh`: `uninstall_service()` retains the shared
  sudoers file on per-connector removal (wildcard rule still covers remaining
  connectors); only removes legacy per-connector file if still present
- `bin/install_datasafe_service.sh`: `prepare_service()` no longer writes a
  local sudoers staging file; dry-run output shows consolidated content and
  target system path

## [1.0.2] - 2026-06-29

### Fixed

- `bin/install_datasafe_service.sh`: `DEFAULT_USER` was hardcoded to `oracle`;
  now derived from `$(id -un)` so `--prepare` run as any non-oracle user (e.g.
  `oravw`) correctly sets that user as the service OS user without requiring
  an explicit `--user` flag
- `bin/install_datasafe_service.sh`: `stop_service()` now verifies via
  `oradba_dsctl.sh status` that the connector process actually stopped after
  calling `oradba_dsctl.sh stop`; if the process is still RUNNING it falls
  through to `pkill` rather than silently returning 0
- `bin/install_datasafe_service.sh`: `generate_sudoers_file()` emitted
  duplicate `systemctl` NOPASSWD entries when `command -v systemctl` resolved
  to the same path as the hardcoded alternate; alternate-path entries are now
  only emitted when the binary exists at a different path
- `.extension`: version was not bumped alongside `VERSION` in v1.0.1, causing
  `ds_target_activate.sh` (and sibling scripts) to report wrong version

## [1.0.1] - 2026-06-29

### Added

- `bin/install_datasafe_service.sh`: `--all` flag to batch-process every
  discovered connector in a single invocation; works with `--prepare`,
  `--install`, `--uninstall`, and `--check`; implies non-interactive; mutually
  exclusive with `-n`/`--connector`; prints batch summary on completion
- `bin/install_datasafe_service.sh`: `resolve_install_context()` function for
  `--install`/`--uninstall`/`--check` phases - skips JAVA_HOME/CMAN validation
  and reads `OS_USER`/`OS_GROUP` from the prepared service file; fixes
  `JAVA_HOME not found` error when running `sudo --install` with root's stripped
  environment; warns when CLI `--user` differs from `User=` in the prepared file
- `bin/install_datasafe_service.sh`: `stop_service()` function - prefers
  `oradba_dsctl.sh stop`, falls back to `systemctl stop` + pkill of residual
  CMAN processes

### Changed

- `bin/install_datasafe_service.sh`: `install_service()` no longer auto-regenerates
  the service file when `User=` mismatches; raises a hard error if the prepared
  service file is missing, enforcing the explicit two-phase workflow
- `bin/install_datasafe_service.sh`: `uninstall_service()` now calls
  `stop_service()` instead of bare `systemctl stop`
- `bin/uninstall_all_datasafe_services.sh`: refactored from 548-line standalone
  to ~230-line thin wrapper; discovery still via `systemctl list-unit-files`;
  delegates per-connector uninstall to `install_datasafe_service.sh --uninstall -n`
- `tests/install_datasafe_service.bats`: REG-003 updated to verify that
  `--install` warns when `--user` differs from prepared service file `User=`
  (auto-regeneration behaviour removed)
- `bin/install_datasafe_service.sh`, `bin/uninstall_all_datasafe_services.sh`:
  applied `shfmt -i 4` formatting to pass CI format-check

## [1.0.0] - 2026-06-28

### Added

- `lib/ds_lib.sh`: new library module containing all 34 `ds_*` domain functions
  migrated from `lib/oci_helpers.sh` (ARCH-013); guards against double-sourcing
  via `DS_LIB_SH_LOADED`; sources `common.sh`, `oci_helpers.sh`, `ssh_helpers.sh`
- `tests/lib_oci_helpers.bats` and `tests/bash42_compatibility.bats`: updated to
  source `lib/ds_lib.sh` where `ds_*` functions are required

### Changed

- `lib/oci_helpers.sh`: `ds_*` domain functions removed (726 lines, down from
  2310); now contains OCI primitives only (ARCH-013)
- `lib/oci_helpers.sh`: duplicate `is_ocid` function removed (ARCH-003); stale
  `_ds_cache_mtime` function deleted, callers updated to `_ds_file_mtime` (ARCH-004)
- `lib/common.sh`: `export LC_ALL=C` added at module level for deterministic
  locale handling (BASH-018); `((frame++))` replaced with `((frame++)) || true`
  to avoid `set -e` exit when frame is 0 (BASH-005)
- `bin/ds_connector_update.sh`: `grep -oP` (PCRE) replaced with `grep -oE`
  for BSD/macOS portability (DEP-003)
- `bin/ds_target_list.sh`: `sort | uniq -c | sort -rn` replaced with `jq`
  grouping for correct state-count aggregation (PERF-007)
- `.github/workflows/release.yml`: redundant `make test` step removed from
  release workflow; `make ci` in the preceding CI run is sufficient (REL-008)
- `scripts/build.sh`: timestamp removed from `.extension.checksum` to allow
  reproducible builds (REL-009)
- `bin/install_datasafe_service.sh`: `SCRIPT_VERSION` updated to `v1.0.0`
- `bin/uninstall_all_datasafe_services.sh`: `SCRIPT_VERSION` updated to `v1.0.0`
- All documentation: test count unified at 346; script count corrected to 30;
  stale version strings (`v0.6.1`, `v0.7.1`, `v0.9.0`, `v4.0.0`) removed;
  broken link `v0.19.0.md` → `v0.19.1.md` fixed; `.env.example` →
  `datasafe.conf.example` corrected; `--remove` → `--uninstall` corrected

### Fixed

- `tests/edge_case_tests.bats`: 3 permanently skipped test blocks removed
  (TEST-016); test count corrected from 349 to 346
- `.github/workflows/ci.yml` and `release.yml`: `shfmt` added to `apt-get install`
  so `make format-check` no longer fails with "shfmt not found" on GitHub-hosted runners
- `bin/install_datasafe_service.sh`, `lib/ds_lib.sh`, `lib/oci_helpers.sh`: applied
  `shfmt` formatting (redirect spacing, trailing blank lines, arithmetic spacing)
- `bin/ds_connector_update.sh`: `${ORADBA_BASE}` in `usage()` heredoc guarded with
  `${ORADBA_BASE:-/opt/oracle/local/oradba}` to avoid `set -u` failure when
  `ORADBA_BASE` is unset (e.g. CI runners, fresh installs)
- `bin/ds_target_move.sh`: moved `-D`/`--dest-compartment` presence check before
  `require_oci_cli` in `validate_inputs()` so the missing-parameter error is shown
  even when `oci` CLI is not available

## [0.24.0] - 2026-06-28

### Added

- `tests/lib_oci_helpers.bats`: REG-007 (`oci_exec` stderr isolation — FutureWarning
  stripped from stdout), REG-008 (`ds_is_updatable_lifecycle_state` DELETED/ACTIVE/
  NEEDS_ATTENTION coverage)
- `tests/script_ds_target_update_service.bats`: REG-009 (PUT semantics — `target-database
  get` before `target-database update` in `--apply` mode)
- `tests/script_ds_target_activate.bats`: REG-010 (multi-target partial failure — script
  continues after one target fails, exits 10)
- `tests/lib_common.bats`: REG-011/REG-012 (`normalize_secret_value` path and literal
  input coverage)
- `tests/lib_ssh_helpers.bats`: new test suite with 17 tests covering all four functions
  in `lib/ssh_helpers.sh`
- `bin/ds_target_refresh.sh` and `bin/ds_target_activate.sh`: `--mode async` now runs
  up to `MAX_PARALLEL` (default 4) background jobs concurrently; `--max-parallel N`
  option added (PERF-012)
- `bin/ds_database_prereqs.sh`: Oracle identifier whitelist validation for `--ds-user`
  and `--pdb` before embedding in SQL; `ORACLE_HOME` existence and `sqlplus` executable
  check (ORA-015, DEP-006)
- `lib/oci_helpers.sh`: in-memory associative-array cache for `oci_resolve_compartment_ocid`
  (PERF-003); optional pre-resolved name parameter in `ds_resolve_target_name` (PERF-002);
  optional pre-fetched JSON parameter in `ds_is_cdb_root_target` (PERF-004)

### Changed

- `bin/ds_target_register.sh`: `jq` filters now use `--arg` for all shell variable
  interpolations (BASH-008); compartment name validated before OCI `--query` embedding
  (BASH-007); `setup_error_handling` moved before `init_config` (BASH-001)
- `bin/ds_target_connector_summary.sh`: `ENRICH_MISSING` defaults to `false`; new
  `--enrich` flag opts in to per-target OCI GET enrichment (PERF-001)
- `bin/ds_target_move.sh`: `((count++))` replaced with `count=$((count + 1))` to avoid
  `set -e` exit when count is 0 (BASH-004); `require_oci_cli` added (DEP-005);
  `setup_error_handling` added (BASH-001)
- All 21 scripts with `setup_error_handling`: call moved to before `init_config` so
  error traps are active during config loading (BASH-001); `ds_version.sh` and
  `template.sh` also receive `setup_error_handling` for the first time
- `lib/oci_helpers.sh`: `eval` replaced with `printf -v` in `resolve_compartment_to_vars`
  and `resolve_target_to_vars` (ARCH-011); `generate_bundle_key` loop bounded to 50
  iterations (BASH-013); `_oci_redact_cmd` now masks `--credentials`, `--secret`,
  `--auth-token` in addition to `--password` (SEC-010)
- `lib/oci_helpers.sh` `ds_refresh_target`: stderr captured via temp file instead of
  `2>&1` merge to prevent Python FutureWarnings corrupting JSON output (ARCH-005/
  BASH-014)

### Fixed

- `tests/lib_oci_helpers.bats`: 6 zero-signal `[ "$status" -eq 0 ] || [ "$status" -eq 1 ]`
  assertions replaced with meaningful status checks (TEST-012); tests 4 and 6 rewritten
  to use `bash -c` subshell so `declare -A` cache is properly scoped
- `tests/uninstall_all_datasafe_services.bats`: 3 zero-signal assertions fixed (TEST-012)

## [0.23.0] - 2026-06-28

### Added

- `tests/install_datasafe_service.bats`: REG-001..REG-006 installer regression tests;
  all six pass after M3 hardening (REG-001 ORACLE_BASE auto-discovery, REG-002 missing
  connector, REG-003 User= mismatch, REG-004 missing sudoers, REG-005 missing ExecStart,
  REG-006 log directory creation)

### Changed

- `bin/install_datasafe_service.sh`: added ERR and EXIT traps; unhandled errors now
  print failing line/command before exiting (BASH-016)
- `bin/install_datasafe_service.sh` `print_message()`: all log levels now route to
  stderr; only undecorated structured output goes to stdout (BASH-006)
- `bin/install_datasafe_service.sh` `generate_sudoers_file()`: `systemctl` and
  `journalctl` paths resolved via `command -v` at generation time; both `/bin/` and
  `/usr/bin/` variants included for distro portability (ARCH-007)
- `bin/install_datasafe_service.sh`: dry-run plan output now reports missing connector
  log directory ("Creating connector log directory") before the early return (REG-006)

### Fixed

- `bin/install_datasafe_service.sh` `install_service()`: auto-regen `chown` is now
  skipped in `--dry-run` mode, preventing spurious failures when the target OS user
  does not exist in the test environment (ARCH-008, unblocks REG-003)
- `bin/install_datasafe_service.sh` `prepare_service()`: missing or non-executable
  `oradba_dsctl.sh` now aborts `--prepare` with a clear error when a registry alias
  is resolved; previously this produced a service file with a broken `ExecStart` (DEP-007)

## [0.22.0] - 2026-06-28

### Added

- `doc/database_prereqs.md`: new "Privilege Surface by Grant Mode" section documenting
  each `--grant-mode` value, features enabled, and system privileges granted (D-3)

### Changed

- `lib/common.sh` `load_config()`: validates config ownership and permissions before
  sourcing; world/group-writable files and files owned by untrusted users are rejected
  with a warning (SEC-005)
- `bin/install_datasafe_service.sh`: sudoers `journalctl` rule uses `--unit=` instead
  of trailing wildcard; added both `/bin/` and `/usr/bin/` paths (SEC-007)
- `bin/install_datasafe_service.sh`: removed `|| true` from `chown` calls — ownership
  failures now surface as errors (SEC-006)
- `bin/uninstall_all_datasafe_services.sh`: `pkill -f` / `pgrep -f` patterns anchored
  with `^` to prevent matching unrelated processes (SEC-008)
- `sql/create_ds_admin_prerequisites.sql`: `PASSWORD_LOCK_TIME` set to `1` (day);
  `INACTIVE_ACCOUNT_TIME` set to `35` (days); `CONTAINER=ALL` added to `CREATE PROFILE`
  (ORA-003, ORA-004)
- `doc/oci-iam-policies.md`: added security recommendations and `# WARNING` comments on
  tenancy-wide `manage` statements; compartment-scoped form documented (ORA-013, ORA-014)

### Fixed

- `bin/ds_connector_create.sh`, `bin/ds_connector_update.sh`: added Python 3.8+ version
  guard and non-empty file check before executing vendor `setup.py` (DEP-004, DEP-012)

### Security

- `bin/ds_target_register.sh`: `-P/--ds-secret` emits a deprecation warning; users
  directed to `--secret-file` to avoid argv/history exposure (SEC-002)
- `lib/oci_helpers.sh` `ds_generate_connector_bundle()`: bundle password passed via
  `file://` temp file (mktemp + umask 077 + RETURN trap) instead of on CLI argv (SEC-003)
- `bin/ds_target_register.sh` `register_target()`: registration JSON payload uses
  mktemp + umask 077 + RETURN trap; on failure a jq-redacted copy is preserved and
  the real credential file is deleted (SEC-004)
- `sql/create_ds_admin_user.sql`: `GRANT CONNECT, RESOURCE` replaced with
  `GRANT CREATE SESSION`; RESOURCE role (which grants UNLIMITED TABLESPACE) removed
  from Data Safe admin accounts (ORA-005)
- `sql/extension_comprehensive.sql`: removed `HOST echo` round-trip to predictable
  world-readable `/tmp/oradba_logdir_*.sql`; replaced with static `DEFINE LOGDIR = '.'`
  (ORA-009)

## [0.21.0] - 2026-06-28

### Added

- `doc/milestone-v1.0.0.md`: v1.0.0 readiness checklist with explicit pass/fail criteria (REL-010)
- `lib/common.sh`: bash 4.0+ version guard at source time; exits with clear error on bash < 4 (DEP-001/D-2)

### Changed

- `Makefile`: `make test` now propagates BATS exit code — failing tests exit non-zero (REL-001/TEST-001)
- `Makefile`: `check` and `ci` targets include `format-check` (shfmt) as a hard gate (REL-003)
- `Makefile`: `release` target requires passing `check` (lint + format-check + test) before bumping version (REL-007)
- `.github/workflows/ci.yml`: removed `continue-on-error: true` from test step; added `format-check` step (REL-002/REL-003)
- `bin/ds_connector_register_oradba.sh`: added `set -euo pipefail` and `setup_error_handling` (BASH-002)
- `bin/ds_connector_update.sh`: added `set -euo pipefail` and `setup_error_handling` (BASH-002)
- `bin/install_datasafe_service.sh`, `bin/uninstall_all_datasafe_services.sh`: applied shfmt formatting
- `README.md`, `doc/index.md`: updated "Latest Release" to v0.20.4

### Fixed

- `sql/create_ds_admin_user.sql`: removed hardcoded default password `DS_Admin.2025`; script now fails fast
  with an explicit error when no password is provided (ORA-001/C-1)

### Security

- Removed publicly known default password `DS_Admin.2025` from SQL template; deployments using the default
  must rotate the `DS_ADMIN` account (ORA-001)

## [0.20.4] - 2026-06-25

### Fixed

- `bin/install_datasafe_service.sh`: `ORACLE_BASE` not auto-detected when running
  as root or in environments where the default path does not contain the connector.
  `find_connector_base()` now probes candidate paths
  (`/appl/oracle/product`, `/u01/app/oracle/product`, `/u01/oracle/product`,
  `/opt/oracle/product`) and uses the first match.
- `bin/install_datasafe_service.sh`: `--install` aborted with an error when `User=`
  in the prepared service file did not match `--user`. The script now auto-regenerates
  the service files via `prepare_service()` and `chown`s the result, so the correct
  user is embedded without requiring a manual re-prepare step.
- `bin/install_datasafe_service.sh`: generated service files using `oradba_dsctl.sh`
  now include `Environment="ORADBA_LOG=${CONNECTOR_HOME}/log"` so the log directory
  is always within the connector's home tree. The log directory is created during
  `--install` if it does not exist.
- `bin/oradba_dsctl.sh` (`oradba` repo): if the log directory (default
  `/var/log/oracle`) does not exist and cannot be created, the script fell back to
  failing under `set -euo pipefail`. The script now falls back to `/tmp` for the
  log file when the configured directory is missing and `mkdir -p` fails.

## [0.20.3] - 2026-06-25

### Fixed

- `bin/install_datasafe_service.sh`: `--install` silently copied a service file
  whose `User=` field did not match `--user`. This caused systemd error
  `217/USER` ("Failed to determine user credentials") at service start when
  `--prepare` was run with a different (or default) user than `--install`.
  `install_service()` now reads `User=` from the prepared file, compares it to
  `OS_USER`, and aborts with a clear error and re-prepare instructions if they
  differ.
- `bin/install_datasafe_service.sh`: when `--install` is run with `--user X`
  but the sudoers file was prepared under a different user name, the file was
  silently skipped. A warning is now printed when the expected sudoers file is
  absent and `--skip-sudo` was not set.
- `bin/install_datasafe_service.sh`: `ExecStart` binary existence is checked
  before installation; a warning is printed when the binary is not found or not
  executable (e.g. wrong `ORADBA_BASE` path used during `--prepare`).

## [0.20.2] - 2026-06-25

### Fixed

- `bin/uninstall_all_datasafe_services.sh`: `systemctl stop` called `cmctl shutdown`
  which exits 0 without stopping the CMAN process. The new `stop_service` helper
  prefers `oradba_dsctl.sh stop <alias>` (via `oradba_homes.conf` lookup) and falls
  back to `systemctl stop` followed by `pkill -f <cman_bin>` to force-kill any
  remaining processes. Enables clean service removal before reinstalling with the
  updated service files.
- `bin/install_datasafe_service.sh`: `ExecStop` via direct `cmctl shutdown`
  exited with code 0 but left the CMAN process running. The generated service
  files now use `oradba_dsctl.sh start|stop|restart <alias>` when a registry
  alias can be resolved from `${ORADBA_BASE}/etc/oradba_homes.conf`. The
  `plugin_stop` logic inside `oradba_dsctl.sh` performs the required
  force-kill after `cmctl shutdown`. Service `Type` is switched from
  `forking` to `oneshot` with `RemainAfterExit=yes` when dsctl is used.
  Falls back to direct `cmctl` calls if the alias cannot be resolved.

### Changed

- `bin/install_datasafe_service.sh`: `ORADBA_BASE` default changed to
  `${ORADBA_PREFIX:-/opt/oradba}` to align with `oradba_core.conf` convention
  instead of a customer-specific hardcoded path.
- `bin/uninstall_all_datasafe_services.sh`: `ORADBA_BASE` follows the same
  convention; `CONNECTOR_BASE` promoted to a global variable (was local
  inside `list_services`).
- `.extension`: version synced to `0.20.2`; scripts read their `--version`
  output from this file, so the manual VERSION bump left `--version` reporting
  `0.20.1` and broke the BATS test suite.

## [0.20.1] - 2026-05-26

### Fixed

- `lib/oci_helpers.sh`: `oci_exec` and `oci_exec_ro` no longer merge stderr
  into stdout (`2>&1`). Python warnings emitted by the OCI CLI dependencies
  (e.g. `urllib3` `FutureWarning` under oci-cli 3.83 + Python 3.14) were
  bleeding into JSON/OCID payloads parsed by callers. Concretely
  `ds_target_list.sh -C -v` failed because the compartment name resolver
  returned the warning text concatenated with the OCID, which then broke a
  downstream `--query data[?name=='...']` lookup. The wrappers now capture
  both streams independently via a shared `_oci_run_capture` helper; stderr
  is surfaced only on failure or at TRACE level.
- All 17 `bin/ds_*.sh` scripts inherit the fix through the shared library.

### Changed

- `lib/common.sh`: export `PYTHONWARNINGS=ignore` and
  `OCI_CLI_SUPPRESS_FILE_PERMISSIONS_WARNING=True` once at library load time
  (respecting pre-set values), so OCI CLI invocations across the repo are
  shielded from import-time deprecation noise even if a future call site
  reintroduces a `2>&1` capture.
- `etc/datasafe.conf.example`: drop a stray blank line for cleaner section
  separation; cosmetic only, no semantic change.
- `bin/ds_target_reregister.sh`: apply `shfmt` formatting (`2>/dev/null`
  spacing, brace-block expansion) caught by the pre-commit hook; behaviour
  unchanged.

### Known

- `check_oci_auth` (lib/oci_helpers.sh:135) and `refresh_target`
  (lib/oci_helpers.sh:1660) still use `2>&1` because they pattern-match on
  error text rather than parse data. The new `PYTHONWARNINGS=ignore` default
  keeps them safe; a follow-up refactor onto `_oci_run_capture` is
  recommended for consistency.

## [0.20.0] - 2026-05-05

### Added

- `ds_target_reregister.sh`: new script to re-register a Data Safe target after a
  PDB relocation (new ExaCC cluster, host, SID, or PDB name). Updates `displayName`,
  `description`, and full `databaseDetails` (vmClusterId, pluggableDatabaseId,
  serviceName, listenerPort) using OCI PUT semantics (current state loaded and
  patched). Optionally updates credentials in the same run when `--ds-secret` is
  provided. Supports `--from-oci` to derive service name and port from the OCI PDB
  connection string. Dry-run by default; use `--apply` to execute.

### Fixed

- `ds_target_activate.sh`: missing error guard in activation loop caused the ERR
  trap to abort the entire run on the first failing target. Wrap the
  `activate_single_target` call in `if ! ...; then : fi`, consistent with the
  pattern already used in `ds_target_refresh.sh`.

## [0.19.4] - 2026-05-03

### Added

- Claude Code project configuration: `CLAUDE.md`, `.claude/settings.json` with
  markdownlint auto-fix hook, and `.claude/rules/` (shell-scripts, markdown-lint,
  oci-naming) as portable real files (no `ai-toolkit` checkout required).

### Changed

- `Makefile`: align with OraDBA standard preamble — `SHELL := /bin/bash`,
  `.SHELLFLAGS := -eu -o pipefail -c`, `MAKEFLAGS += --no-builtin-rules`,
  `PATH="$(PATH)"` prefix on all tool-detection calls, `V`/`Q` verbosity
  control. Add `release` target (version-bump-patch → commit → tag), `tag`
  target with dirty-tree and existing-tag guards, and `check-version` target
  (wired into `lint`). Use `perl -pi -e` instead of `sed -i` for cross-platform
  compatibility.
- `Makefile`: raise `TEST_TIMEOUT` from `800` to `1800` seconds.
- `.github/workflows/ci.yml`: add OraDBA header, insert `check-version` step
  before `lint-shell`.
- `.github/workflows/release.yml`: add OraDBA header and validate-version-format
  step; remove stray `make install`.
- `.github/copilot-instructions.md`: convert from 420-line generated symlink to
  a focused 58-line real file with project-specific Copilot guidance.

### Fixed

- `bin/ds_target_delete.sh`: add missing `readonly SCRIPT_VERSION` for
  consistency with all other scripts in `bin/`.
- `.claude/settings.json`: quote `$CLAUDE_TOOL_OUTPUT_PATH` in hook command.

## [0.19.3] - 2026-05-02

### Changed

- `bin/ds_target_details.sh`: replace in-loop `tr` subshells with
  `jq ascii_upcase` and replace `$(echo | cut)` chains for connection-string
  parsing with bash parameter expansion (`${%%:*}`, `${#*:}`, `${%%/*}`,
  `${#*/}`). Eliminates up to 8 process spawns per target iteration.
- `bin/odb_datasafe_help.sh`: replace in-loop `$(echo | grep | sed)` chains in
  `extract_purpose()` with `while`/`[[ =~ ]]`/`BASH_REMATCH`; replace
  `$(basename "$script")` with `${script##*/}` in the outer script loop.
  Eliminates ~13 process spawns per script (~377 total for 29 scripts).

## [0.19.2] - 2026-03-06

### Fixed

- `bin/ds_target_delete.sh`: `SCRIPT_VERSION` referenced `${SCRIPT_DIR}` before
  `SCRIPT_DIR` was defined, causing a spurious `SCRIPT_DIR: unbound variable`
  error on every invocation under `set -euo pipefail`. Moved `SCRIPT_DIR` and
  `readonly SCRIPT_DIR` above the `SCRIPT_VERSION` assignment.

## [0.19.1] - 2026-03-05

### Added

- `lib/oci_helpers.sh`: new `ds_filter_targets_by_tags()` function. Accepts a
  `{"data": [...]}` blob and a newline-separated list of tag expressions;
  returns only targets satisfying every expression (AND semantics). Wired into
  `ds_collect_targets_source()` (param 7) and `ds_collect_targets()` (param 5).
- `--tag-filter EXPR` flag added to all fourteen target operation scripts
  (`ds_target_list.sh`, `ds_target_activate.sh`, `ds_target_audit_trail.sh`,
  `ds_target_refresh.sh`, `ds_target_update_tags.sh`,
  `ds_target_update_connector.sh`, `ds_target_update_credentials.sh`,
  `ds_target_update_service.sh`, `ds_target_details.sh`, `ds_target_delete.sh`,
  `ds_target_move.sh`, `ds_tg_report.sh`, `ds_target_connector_summary.sh`,
  `ds_target_export.sh`). Multiple flags are AND-combined.
  Supports `key=value` (freeform), `key` (freeform presence),
  `namespace/key=value` (defined), `namespace/key` (defined presence).
- `lib/oci_helpers.sh`: new `oci_lookup_pdb_connection()` function. Queries
  `oci db pluggable-database list`, finds a PDB by name (excluding TERMINATED),
  and parses the `pdb-default` connection string into `service|port`.

### Enhanced

- `bin/ds_target_update_service.sh`: template-based service naming via
  configurable brace-style placeholders (`{pdb}`, `{PDB}`, `{cdb}`, `{CDB}`,
  `{cluster}`, `{CLUSTER}`, `{sid}`, `{SID}`, `{domain}`) derived from the
  target display name. Default template `{pdb}_exa.{domain}` preserves
  backward-compatible output.
- `bin/ds_target_update_service.sh`: listener port update via `--port PORT`
  or `--update-port` (uses `LISTENER_PORT` from config). Off by default; opt-in.
- `bin/ds_target_update_service.sh`: root target (CDB$ROOT) handling — a
  separate `--root-service-template` is required; root targets are skipped
  with a warning when no template is configured.
- `bin/ds_target_update_service.sh`: `--from-oci` mode — automatically derives
  service name and listener port from the OCI PDB object's `pdb-default`
  connection string via `oci_lookup_pdb_connection()`.
- `bin/ds_target_update_service.sh`: `--no-service-update` flag to update
  port only; `--pdb-compartment COMP` for cross-compartment PDB lookup.
- `etc/datasafe.conf.example`: documented `SERVICE_TEMPLATE` and
  `ROOT_SERVICE_TEMPLATE` configuration variables.

### Fixed

- `bin/ds_target_update_service.sh`: OCI interactive prompt bypass — added
  `--force` to `target-database update` to prevent y/N hang.
- `bin/ds_target_update_service.sh`: `--wait-for-state` default changed from
  `SUBMITTED` (invalid) to `ACCEPTED` (first valid OCI work request state).
- `bin/ds_target_update_service.sh`: OCI `target-database update` uses PUT
  semantics — now fetches current `database-details` and merges changes into
  it before submitting, preserving required fields (`databaseType`,
  `infrastructureType`, `vmClusterId`, etc.).

## [0.18.3] - 2026-03-04

### Fixed

- `bin/ds_target_list.sh`: targets in DELETED or DELETING state were reported
  as `TARGET_UNEXPECTED_STATE` / `MEDIUM`. They are now reported as
  `TARGET_DELETING` / `LOW` with "No action required" — these targets are
  removed by OCI automatically and require no operator intervention.
- `bin/ds_target_list.sh`: DELETED and DELETING targets were counted in the
  per-SID root/PDB tallies used for `SID_DUPLICATE_ROOT` and `SID_MISSING_ROOT`
  checks. A SID with one active root and one deleted root was incorrectly
  flagged `SID_DUPLICATE_ROOT` / `HIGH`. DELETED and DELETING targets are now
  excluded from these counts.
- `bin/ds_target_register.sh`: registering a target whose display name matched
  an existing DELETED target was blocked with "Target already exists".
  `check_target_exists()` now ignores DELETED targets, allowing re-registration
  with the same name once the previous entry has been deleted.

### Added

- `bin/ds_database_prereqs.sh`: Database Vault detection per scope. Before
  running any DDL, the script queries `DBA_DV_STATUS` for the current container
  (ROOT or PDB). If DV is configured and enabled, a `WARN` is emitted with
  manual steps (DV_ACCMGR to create the user, DV_OWNER/SYS to grant privileges)
  and the scope is skipped. Other scopes in the same run are unaffected.

## [0.18.2] - 2026-03-03

### Fixed

- `bin/ds_connector_create.sh`: `--register-oradba` passed `--connector-home`
  to `ds_connector_register_oradba.sh` which does not accept that option,
  causing `[ERROR] Unknown option: --connector-home`. Argument removed.
- `bin/ds_connector_create.sh`: `--register-oradba` failed when the target
  environment was not yet present in `oradba_homes.conf`. `optional_register_oradba()`
  now checks for the entry and calls `oradba_homes.sh add --name ENV --path PATH
  --type datasafe --desc DISPLAY_NAME` to create it automatically before
  invoking `ds_connector_register_oradba.sh`.
- `bin/ds_target_connector_summary.sh`: on-premises connector targets were
  misclassified as "Cloud / Private Endpoint" because the OCI
  `target-database list` API omits `connection-option` for some targets. Added
  targeted post-grouping enrichment: after initial grouping, non-DELETED targets
  in the no-connector group are enriched via individual `target-database get`
  calls, the results are merged back, and targets are re-grouped. DELETED targets
  correctly remain in "Cloud / Private Endpoint".
- `bin/ds_target_connector_summary.sh`: spurious `[WARN] Ignoring unexpected
  arguments:` with empty content — whitespace-only strings from `parse_common_opts`
  are now rejected by stripping whitespace before the non-empty check.
- `bin/ds_target_update_connector.sh`: `distribute --targets LIST` silently
  ignored the target list and distributed the entire compartment instead.
  `do_distribute_mode()` now uses `ds_collect_targets` when `$TARGETS` is set,
  matching the behaviour of `do_set_mode()`.

### Added

- `bin/ds_target_connector_summary.sh`: `--no-enrich` flag skips the
  post-grouping per-target enrichment pass. Targets missing connector info in
  the list response appear as "Cloud / Private Endpoint". Useful for
  troubleshooting (identify affected targets fast) or when speed matters more
  than complete accuracy.
- `bin/ds_target_connector_summary.sh`: connector groups are now sorted
  alphabetically by connector name in all output formats (table, JSON, CSV).

### Changed

- `bin/ds_target_connector_summary.sh`: connector grouping uses OCID prefix
  filter (`startswith("ocid1.datasafeonpremconnector.")`) instead of membership
  in a pre-fetched connector list; also checks both `on-prem-connector-id` and
  `on-premise-connector-id` field name variants in `connection-option`.
- `bin/ds_target_connector_summary.sh`: no-connector group label changed from
  `"No Connector (Cloud)"` to `"Cloud / Private Endpoint"`.
- `bin/ds_target_connector_summary.sh`: removed `--enrich-connectors` and
  `--max-enrich-lookups` options (replaced by the targeted post-grouping
  enrichment approach).

## [0.18.1] - 2026-03-03

### Fixed

- `bin/ds_connector_create.sh`: bundle download (`generate-on-prem-connector-configuration`)
  failed immediately after OCI connector creation with HTTP 404
  "NotAuthorizedOrNotFound". Root cause: the connector is in `CREATING` state
  for a short period after the API call returns; the bundle download endpoint
  is not available until the connector transitions to `INACTIVE`. Fixed: added
  `wait_for_connector_not_creating()` which polls until the connector leaves
  `CREATING` (up to 2 minutes, 10 s intervals) before attempting the bundle
  download. Only runs in normal mode; HA mode skips it (connector already past
  `CREATING`).
- `bin/ds_connector_create.sh`: `setup.py install` failed with
  "the following arguments are required: --connector-port". Added
  `--connector-port PORT` flag (default: `1521`) and pass it to `setup.py install`
  via the `CONNECTOR_PORT_INPUT` environment variable in the non-interactive
  Python wrapper.

### Added

- `bin/ds_connector_create.sh`: `--connector-port PORT` option (default: `1521`)
  configures the port the connector service will listen on. Visible in the plan
  log and passed as `--connector-port` to `setup.py install`.

## [0.18.0] - 2026-03-03

### Added

- `bin/ds_connector_create.sh`: new script for end-to-end creation of an OCI
  Data Safe On-Premises Connector:
  1. Creates the connector object in OCI Data Safe
  2. Generates a bundle key (or reuses an existing one) and downloads the
     installation bundle
  3. Creates the local connector home directory
  4. Extracts the installation bundle
  5. Runs `setup.py install` with the bundle key to activate the connector
  6. Optionally polls until the connector reaches `ACTIVE` (configurable via
     `--wait-state`), then optionally registers the connector in
     `oradba_homes.conf` and/or installs it as a systemd service.
- `bin/ds_connector_create.sh`: added `--ha-node` flag for HA second-node
  installs. In HA mode the OCI connector create is skipped; the script looks up
  the existing connector by display name, reads the shared bundle key from
  `etc/<name>_pwd.b64`, and runs all local installation steps unchanged.
  `--force-new-bundle-key` is rejected in HA mode (would mismatch the deployed
  connector). Error messages guide the user when the connector or key file is
  missing.
- `lib/oci_helpers.sh`: extracted `is_valid_bundle_key()` and
  `generate_bundle_key()` from `ds_connector_update.sh` into the shared
  library so both update and create scripts use the same implementation.
  Added new `ds_create_connector()` wrapper for
  `oci data-safe on-prem-connector create`.

### Changed

- `bin/ds_connector_update.sh`: removed duplicate `is_valid_bundle_key()` and
  `generate_bundle_key()` functions — now sourced from `lib/oci_helpers.sh`.

### Fixed

- `bin/ds_target_delete.sh`: fixed explicit target OCID resolution to avoid
  stderr/log noise being captured into the resolved value. The script now
  validates the resolved value as an OCID before enqueueing deletion, preventing
  malformed OCI delete calls when target lookup emits mixed output.
- `scripts/build.sh`: fixed stale release-note accumulation on upgrade — the
  staged release note is now written as `doc/RELEASE_NOTES.md` (fixed name)
  instead of `doc/v${VERSION}.md`. With the old scheme each version added a new
  versioned file; after an upgrade both the old and new file were present, causing
  the `.extension.checksum` verification to fail on the unexpected file.

## [0.17.6] - 2026-03-02

### Fixed

- `bin/ds_target_update_tags.sh`: fixed two bugs that caused every OCI tag
  update to fail:
  - `build_tag_update_json()` wrapped the tag payload in an extra
    `{"defined-tags": {...}}` envelope. The `--defined-tags` CLI flag already
    implies that wrapper; the nested key was rejected by OCI CLI. Fixed: output
    only the namespace map `{"DBSec": {...}}` directly.
  - Missing `--force` on the `data-safe target-database update` call caused
    OCI CLI to prompt for interactive confirmation. Without a tty stdin the
    prompt received "invalid input" and the command exited 1 on every target.
    Fixed: `--force` now always included.
- `bin/ds_target_update_tags.sh`, `bin/ds_target_register.sh`: `DS_ENV_COMP_REGEX`
  set in `datasafe.conf` was silently ignored — Environment always resolved to
  `undef`. Root cause: the `${ENV_COMP_REGEX:=...}` default in the script
  preamble runs before `init_config` loads `datasafe.conf`, locking
  `ENV_COMP_REGEX` to an empty string. Fixed: `validate_inputs()` /
  `derive_tag_values()` now syncs `ENV_COMP_REGEX` from `DS_ENV_COMP_REGEX`
  after config load. CLI `--env-regex` still takes precedence.

### Added

- `bin/ds_target_update_tags.sh`: configurable, generic tag derivation:
  - **`ContainerType`** — auto-derived from target name suffix: `_CDBROOT` →
    `cdbroot`, otherwise `pdb`. No configuration required.
  - **`Environment`** — derived via a configurable regex applied to the
    compartment name. Capture group 1 is the environment value. Set
    `DS_ENV_COMP_REGEX` in `datasafe.conf` for your naming convention, or
    pass `--env-regex PATTERN` on the command line.
    Example: `'^cmp-.*-([^-]+)-projects$'` captures `prod` from
    `cmp-lzp-dbso-prod-projects`.
  - **`ContainerStage`** — auto-derived as `{type}-{env}` (e.g. `pdb-prod`,
    `cdbroot-test`); falls back to `undef` when `Environment` is `undef`.
    Override with `--stage VALUE`.
  - **`Classification`** — defaults to `undef`; set explicitly with
    `--class VALUE`.
- `etc/datasafe.conf.example`: added commented `DS_ENV_COMP_REGEX` example
  entry with usage notes and the customer pattern as illustration.
- `bin/ds_target_register.sh`: defined tags are now set on the target at
  registration time, using the same derivation logic as
  `ds_target_update_tags.sh`:
  - `ContainerType` auto-derived from the target display name suffix.
  - `Environment` derived from the compartment name via `DS_ENV_COMP_REGEX` /
    `--env-regex PATTERN`.
  - `ContainerStage` auto-derived as `{type}-{env}`; override with `--stage VALUE`.
  - `Classification` defaults to `undef`; set with `--class VALUE`.
  - New `--no-tags` flag skips all tag setting.

## [0.17.5] - 2026-03-02

### Added

- `bin/ds_target_register.sh`: added `--wait-state STATE` option. The default
  is now to return immediately after the registration API call succeeds
  (activation continues in the background). Pass `--wait-state ACTIVE` to
  restore the previous blocking behaviour (polls until the target reaches that
  lifecycle state or `FAILED`, with a 10-minute timeout). Any valid Data Safe
  target lifecycle state is accepted (`ACTIVE`, `NEEDS_ATTENTION`, etc.).
  `WAIT_STATE` is normalised to uppercase at parse time.

- All mutating scripts now expose a unified `--wait-state STATE` option
  (default: empty → return immediately after OCI API submission):
  - `bin/ds_target_refresh.sh`: replaced `--wait` / `--no-wait` with
    `--wait-state STATE`; passes `--wait-for-state "${WAIT_STATE}"` to
    `oci data-safe target-database refresh` only when non-empty.
  - `bin/ds_target_update_connector.sh`: replaced boolean `WAIT_FOR_COMPLETION`
    with `WAIT_STATE`; conditionally appends `--wait-for-state` to the OCI call.
  - `bin/ds_target_activate.sh`, `bin/ds_target_update_credentials.sh`,
    `bin/ds_target_update_service.sh`, `bin/ds_target_update_tags.sh`:
    renamed script option from `--wait-for-state` to `--wait-state` and
    variable from `WAIT_FOR_STATE` to `WAIT_STATE`; OCI CLI passthrough
    (`--wait-for-state "$WAIT_STATE"`) unchanged.
  - `bin/ds_target_delete.sh`: removed hardcoded `--wait-for-state SUCCEEDED`;
    added `--wait-state STATE` option. Default is now async (no blocking);
    pass `--wait-state SUCCEEDED` to restore the previous blocking behaviour.
  - `bin/ds_target_move.sh`: added `--wait-state STATE` option; `step_move_targets()`
    conditionally appends `--wait-for-state "${WAIT_STATE}"` to the
    `oci_exec data-safe target-database change-compartment` call.
  - `lib/oci_helpers.sh`: `ds_refresh_target()` updated to branch on `WAIT_STATE`
    (non-empty → blocking with state label in log; empty → async).

- `lib/oci_helpers.sh`: `check_oci_auth()` now logs the loaded `datasafe.conf`
  file paths (from `_DATASAFE_CONF_FILES`) and the resolved `DS_ROOT_COMP` value
  at DEBUG level, making configuration-discovery issues visible in debug output.
- `lib/common.sh`: added `_DATASAFE_CONF_FILES` global; `load_config()` appends
  each successfully loaded config file path to it so `check_oci_auth()` can emit
  a single summary log line.

- `lib/oci_helpers.sh`: new `oci_resolve_vmcluster_by_name()` — resolves a VM
  cluster display name to OCID **and** `compartment-id` in a single structured-
  search call (tries `VmCluster` then `CloudVmCluster`). Eliminates the previous
  two-step approach (search for OCID → `db vm-cluster get` for compartment).
- `bin/ds_target_register.sh`: `validate_inputs()` cluster-name branch now calls
  `oci_resolve_vmcluster_by_name()` directly, extracting both cluster OCID and
  compartment-id in one OCI round-trip. Falls back to `resolve_vm_cluster_ocid()`
  (Strategy 2: DB-list scan) only when structured search yields no result.
  `resolve_vm_cluster_ocid()` Strategy 1 simplified to use the new function,
  replacing the separate 1a/1b VmCluster/CloudVmCluster blocks.

- `scripts/build.sh`: added `doc/` to the release tarball; the latest release
  note (`doc/release_notes/v${VERSION}.md`) is staged as `doc/v${VERSION}.md`
  at the `doc/` root for the duration of the build and then removed. The
  `doc/release_notes/` subdirectory (including `archive/`) is excluded from
  both the tarball (`--exclude=doc/release_notes` in `tar`) and the
  `.extension.checksum` file (pruned by `find … -path '*/release_notes' -prune`).

- `bin/ds_target_audit_trail.sh`: added `--list`/`-l` subcommand for a
  read-only per-target audit trail status view — one row per target showing
  display name, trail lifecycle state (`COLLECTING`, `STOPPED`, `(no trail)`,
  etc.) and an advisory note (`ok`, `needs restart`, `missing`, …).
  Supports `-f/--format table|json|csv`, `--input-json FILE` (targets from
  `ds_target_list.sh --save-json`, avoiding a second OCI target fetch), and
  `--save-json FILE`. Compartment-id is extracted from the cached target payload
  so no extra `target-database get` call is needed when scanning by compartment
  or using `--input-json`; falls back to `target-database get` only for explicit
  OCID targets lacking compartment-id in the payload.
- `bin/ds_target_audit_trail.sh`: added `--input-json`/`--save-json` support
  to the existing start mode as well, so targets pre-selected by
  `ds_target_list.sh --save-json` can be fed directly to start without
  re-fetching from OCI.
- `tests/script_ds_target_audit_trail.bats`: four new `--list` tests covering
  help flags, `(no trail)` state, `COLLECTING` state, and CSV output header.

- `bin/ds_target_audit_trail.sh`: added `-A/--all` (select all targets from
  `DS_ROOT_COMP`) and `-r/--filter REGEX` (display-name regex filter) scope
  flags, using `ds_resolve_all_targets_scope`, `ds_validate_target_filter_regex`,
  and `ds_collect_targets_source` from `lib/oci_helpers.sh`.
- `bin/ds_target_details.sh`: added `-A/--all` and `-r/--filter REGEX` scope
  flags; target discovery in `do_work()` now uses `ds_collect_targets_source`
  for a single, unified collection path.
- `bin/ds_target_move.sh`: added `-A/--all` and `-r/--filter REGEX` scope
  flags; filter applied via `ds_filter_targets_json` in the compartment-scan
  branch of `preflight_checks()`.
- `bin/ds_target_delete.sh`: added `-r/--filter REGEX` scope flag; filter
  applied via `ds_filter_targets_json` in the compartment-scan branch of
  `validate_inputs()`.
- All four `ds_target_*` scripts now fall back to `DS_ROOT_COMP` when no
  `-T`/`-c`/`--all` is given (consistent with `ds_target_refresh.sh`), so
  `--filter REGEX` alone is a valid invocation when `DS_ROOT_COMP` is configured.
- `bin/ds_target_audit_trail.sh`: skip audit trails already in `COLLECTING`,
  `STARTING`, or `RESUMING` state instead of erroring; reported as skipped in
  the per-target and overall summary.
- `bin/ds_target_move.sh`: positional arguments (bare target names/OCIDs) are
  now appended to `TARGETS` instead of being silently stored in the now-removed
  `POSITIONAL` array.
- `tests/script_ds_target_audit_trail.bats`: new test file covering `--help`,
  mutual-exclusion of `--all`/`-c`/`-T`, and `--filter` regex validation.
- `tests/script_ds_target_delete.bats`: new test file covering `--help`,
  `--filter` regex validation, and `--stop-on-error` shift regression.
- `tests/script_ds_target_move.bats`: new test file covering `--help`,
  required `-D` flag, mutual-exclusion of `--all`/`-c`/`-T`, and `--filter`
  regex validation.
- `tests/script_ds_target_details.bats`: extended with `--all`/`--filter`
  mutual-exclusion tests and a filter-on-input-json test.

### Fixed

- `lib/oci_helpers.sh`: **security fix** — `ds_generate_connector_bundle()` passed
  `--password "$password"` inline to `oci_exec()`, which logged the full command at
  TRACE level and at ERROR level (always shown on failures), exposing the plaintext
  bundle encryption password. Added `_oci_redact_cmd()`: a one-pass sanitizer that
  replaces the value following `--password` in the command array with `****` before
  formatting for log output. Applied to all six log sites across `oci_exec()`,
  `oci_exec_ro()`, and `ds_refresh_target()`. The actual execution array is unchanged;
  only the string used in log messages is sanitised.

- `lib/oci_helpers.sh`: `check_oci_auth()` now logs the active OCI config file,
  profile, and region at DEBUG level before the authentication check, making
  it easy to spot wrong-profile issues in debug output.
- `bin/ds_target_register.sh`: fixed subshell variable propagation bug in
  `validate_inputs()` — the cluster-name branch now calls
  `oci_resolve_vmcluster_by_name()` directly so that `CLUSTER_OCID` and
  `derived_compartment` are assigned in the parent shell. The previous code
  called `resolve_vm_cluster_ocid()` inside `$(...)`, making any global set
  inside that subshell invisible to the parent; `derived_compartment` was
  always empty, causing the unnecessary host-derivation path to run and
  potentially overwrite the correct cluster compartment.
- `bin/ds_target_register.sh`: connector lookup no longer silently falls back
  to the target database compartment when `DS_ROOT_COMP`/`DS_CONNECTOR_COMP`
  are not set. The fallback now emits two `[WARN]` lines directing the user to
  configure the missing variable. The `die` message on connector-not-found now
  includes the searched compartment OCID for easier diagnosis.
- `lib/oci_helpers.sh`: `oci_exec()` and `oci_exec_ro()` now log the OCI command
  using `$(printf '%q ' "${cmd[@]}")` instead of `${cmd[*]}`. The old form joined
  array elements with spaces and stripped quoting from multi-word arguments (e.g.
  `--query-text "query VmCluster …"`), making copy-pasted trace output invalid.
  The new form shell-escapes each element so the logged command can be run as-is.
- `bin/ds_target_register.sh`: PDB registration on ExaCC no longer fails when
  `pluggableDatabaseId` cannot be resolved. For ExaCC targets (where
  `CLUSTER_OCID` is set), a failed PDB OCID lookup is now a warning rather than
  a fatal error — the Data Safe API accepts the registration using
  `vmClusterId` + `serviceName` alone, matching the legacy behaviour confirmed
  in `register_datasafe_pdb_v1.0.0.sh`. Non-ExaCC registrations still require
  and enforce a resolved pluggable DB OCID.
- `bin/ds_target_audit_trail.sh`: fixed `start_audit_trails()` — the correct
  flow is: list trails via `audit-trail list --compartment-id <ocid> --target-id
  <ocid> --all` (response is `AuditTrailCollection`: `{"data":{"items":[...]}}`,
  jq query `(.data.items // .data)[]?.id`), then start each by its OCID via
  `audit-trail start --audit-trail-id`. Removed invalid CLI parameters
  (`--is-auto-queries-enabled`, `--update-last-archive-timestamp`,
  `--audit-trail-type`, `--collection-frequency`) from the start call; valid
  parameters are `--audit-collection-start-time` and `--is-auto-purge-enabled`.
- `bin/ds_target_audit_trail.sh`: fixed `--audit-collection-start-time` default
  value `"now"` (not a valid RFC3339 timestamp); converted at runtime to
  `date -u +"%Y-%m-%dT%H:%M:%SZ"` when the default is used.
- `bin/ds_target_audit_trail.sh`: fixed inverted argument order in two `die`
  calls (`die 1 "msg"` → `die "msg" 1`) that caused "numeric argument required"
  shell errors on failure.
- `bin/ds_target_audit_trail.sh`: removed `2>&1` redirect on `oci_exec` calls
  so that `log_error` / `log_trace` messages on OCI failures are visible
  (previously suppressed to `/dev/null`).
- `bin/ds_target_delete.sh`: fixed missing `shift` after `--stop-on-error`
  flag, which caused the next argument to be silently consumed.
- `bin/ds_target_details.sh`: removed dead `list_targets_in_compartment()`
  function, which was no longer called after the refactor to
  `ds_collect_targets_source`.
- `bin/ds_target_details.sh`: fixed `--filter` not applied when using
  `--input-json`; the 4th arg to `ds_collect_targets_source` was `""` instead
  of `"$TARGET_FILTER"` in the input-json branch of `do_work()`.
- `tests/script_ds_target_audit_trail.bats`: fixed "accepts valid --filter
  regex with -T" test — replaced the target name `some-target` with a target
  OCID (`ocid1.datasafetargetdatabase.oc1..t1`) to avoid the name-resolution
  OCI call that requires `DS_ROOT_COMP` in the test environment; updated mock
  to return `some-target` as `display-name` (so filter `some` still matches).

- `lib/oci_helpers.sh`: demoted raw OCI CLI command lines and error output from
  `log_debug` to `log_trace` in `oci_exec`, `oci_exec_ro`, `ds_refresh_target`,
  and `ds_update_target_tags`. Running with `--debug` now shows only semantic
  decisions; `--trace` reveals raw OCI command details.
- `bin/ds_target_register.sh`: demoted "Validating inputs…" entry log and
  JSON payload dump lines from `log_debug` to `log_trace` for the same reason.
- `lib/oci_helpers.sh`: extracted three general-purpose OCI helpers for DbNode
  and VM-cluster lookups out of the script and into the shared library:
  - `oci_resolve_dbnode_by_host(host)` — single structured-search call returning
    raw DbNode JSON for further field extraction.
  - `oci_resolve_compartment_by_dbnode_name(host)` — resolve compartment OCID
    from DbNode display name (hostname).
  - `oci_resolve_vm_cluster_compartment(ocid)` — resolve compartment OCID from
    VM-cluster OCID with type dispatch (`vmcluster` / `cloudvmcluster`) and
    fallback to generic search.
- `bin/ds_target_register.sh`: `resolve_compartment_from_host()` and
  `resolve_vm_cluster_compartment_ocid()` are now thin delegation wrappers
  for the corresponding library functions above.
- `bin/ds_target_list.sh`: removed three private functions that duplicated
  existing library equivalents:
  - `apply_target_filter()` → replaced with `ds_filter_targets_json()` from
    `lib/oci_helpers.sh` (2 call sites; filter is now passed as a parameter
    instead of read from a global).
  - `load_json_selection()` → replaced with `ds_load_targets_json_file()` from
    `lib/oci_helpers.sh`.
  - `save_json_selection()` → replaced with `ds_save_targets_json_file()` from
    `lib/oci_helpers.sh`.
- `lib/oci_helpers.sh`: extracted five additional general-purpose helpers into
  the shared library:
  - `ds_is_updatable_lifecycle_state(state)` — returns 0 when a target's
    lifecycle state (`ACTIVE`, `NEEDS_ATTENTION`) permits credential updates.
  - `ds_is_cdb_root_target(name, ocid)` — detects CDB$ROOT scope via name
    pattern (`_CDBROOT`) and freeform tags (`DBSec.Container`,
    `DBSec.ContainerType`).
  - `ds_build_connector_map(compartment_ocid, use_subtree)` — populates the
    caller's `CONNECTOR_MAP` associative array (OCID → name) using
    `oci_exec_ro`; optional subtree flag.
  - `ds_write_cred_json_file(path, user, pass)` — writes a `{userName, password}`
    JSON credential file via `jq -n`.
  - `ds_resolve_user_for_scope(scope, base_user, prefix)` — strips or prepends
    `COMMON_USER_PREFIX` based on scope label (`PDB` / `ROOT`).
- `bin/ds_target_update_credentials.sh`: `is_updatable_lifecycle_state()` and
  the `jq -n` call in `create_temp_cred_json()` now delegate to the library.
- `bin/ds_target_activate.sh`: `is_cdb_root()`, `resolve_ds_user()`, and the
  `jq -n` calls in `create_temp_cred_json()` now delegate to the library.
- `bin/ds_target_details.sh`: `build_connector_map()` now delegates to
  `ds_build_connector_map()` in the library.
- `bin/ds_target_export.sh`: `build_connector_map()` now delegates to
  `ds_build_connector_map()` in the library.

### Fixed (registration and cluster resolution)

- `bin/ds_target_register.sh`: Data Safe registration payload for
  cloud-at-customer now resolves and includes required resource identifiers
  (`vmClusterId` for root scope and `pluggableDatabaseId` for PDB scope),
  fixing OCI `InvalidParameter` errors such as
  "The vm cluster id or pluggable database id cannot be null.".
- `bin/ds_target_register.sh`: improved automatic compartment derivation from
  host/cluster by trying configured search scopes (`DS_REGISTER_COMPARTMENT`
  and `DS_ROOT_COMP`) instead of relying on a single root-compartment path.
- `bin/ds_target_register.sh`: resolution order now follows legacy behavior by
  resolving VM cluster first (from `--cluster` or `--host`) and deriving
  compartment from the resolved VM cluster before falling back to configured
  defaults.
- `bin/ds_target_register.sh`: host-based compartment and cluster-OCID
  derivation now issues a single `query DbNode resources where displayName =
  '...'` OCI call and extracts both the `compartment-id` and `vmClusterId`
  from the result, eliminating a redundant second DbNode search.
- `bin/ds_target_register.sh`: registration no longer uses `--wait-for-state`
  (which mixed OCI CLI progress output into the captured JSON result, causing
  jq parse failures). Target creation is submitted asynchronously and the
  script polls `ds_list_targets` every 15 s until the target reaches `ACTIVE`
  or `FAILED` state (max 10 min).
- `bin/ds_target_register.sh`: `credentials.password` is now redacted as
  `"****"` in all DEBUG- and TRACE-level JSON payload dumps, preventing
  plaintext passwords from appearing in logs.
- `bin/ds_target_register.sh`: VM cluster discovery now supports both OCI DB
  resource families (`cloud-vm-cluster` and `vm-cluster`) for `--cluster`
  name/OCID resolution and compartment lookup, addressing environments where
  Exadata resources are exposed as `vmcluster` rather than `cloudvmcluster`.
- `bin/ds_target_register.sh`: cluster and compartment OCI lookups now call
  `oci_exec_ro search resource structured-search` directly instead of routing
  through `oci_structured_search_query`, ensuring debug/trace messages from
  `oci_exec_ro` are visible and avoiding a missing-function error when only the
  script is deployed without an updated `lib/oci_helpers.sh`.
- `lib/oci_helpers.sh` / `bin/ds_target_register.sh`: introduced a simplified,
  legacy-style structured-search resolver path (`oci_resolve_ocid_by_name`,
  `oci_get_compartment_of_ocid`) and switched registration cluster/compartment
  lookup to this model, avoiding fragile `db node list` / cluster list flows
  that require additional parameters in some OCI CLI versions.

## [0.17.3] - 2026-02-26

### Changed

### Fixed

- `bin/ds_target_refresh.sh` / `lib/oci_helpers.sh`: refresh calls that hit OCI
  "operation already in progress" conflicts are now classified before generic
  OCI failure logging, so expected skip cases no longer emit misleading
  `ERROR` messages and are reported as warning-level skips only.
- `bin/ds_target_list.sh`: fixed `--mode problems|health --issue-view details`
  table alignment when issue labels are long by using a wider fixed `Issue`
  column and truncating overflow labels with ellipsis.
- `bin/ds_target_register.sh`: fixed registration create wait handling by using
  valid OCI Data Safe operation states (`SUCCEEDED`/`FAILED`) instead of
  invalid target lifecycle state `ACTIVE`, and corrected fatal error exit
  invocation so failures return code `2` without secondary shell errors.

## [0.17.2] - 2026-02-23

### Changed

- Updated default logging behavior to start in verbose (`INFO`) mode when no
  explicit logging flag is provided for operational scripts:
  - `bin/ds_target_refresh.sh`
  - `bin/ds_target_update_service.sh`
  - `bin/ds_target_register.sh`
  - `bin/ds_target_update_connector.sh`
  - `bin/ds_target_update_tags.sh`
  - `bin/ds_target_delete.sh`
  - `bin/ds_target_activate.sh`
  - `bin/ds_connector_update.sh`
  - `bin/ds_target_audit_trail.sh`
- Preserved explicit logging flag precedence (`--quiet`, `--verbose`, `--debug`)
  so user-selected verbosity continues to override script defaults.

## [0.17.1] - 2026-02-23

### Changed

- Added backward-compatible short mode aliases in `bin/ds_target_list.sh`:
  `-C` (count), `-H` (health), `-P` (problems), and `-R` (report), while
  preserving existing long options and `--mode` usage.
- Aligned the `Delta vs previous run` report section in `bin/ds_target_list.sh`
  using fixed-width labels for cleaner and more consistent terminal output.

## [0.17.0] - 2026-02-23

### Changed

- `bin/ds_target_list.sh` mode model was simplified and normalized:
  `--mode details|count|overview|health|problems|report` with direct aliases
  `--details`, `--count`, `--overview`, `--health`, `--problems`, `--report`.
- `bin/ds_target_list.sh` troubleshooting options were unified to:
  `--issue-view`, `--issue`, `--action`, and `--no-action`.
- `bin/ds_target_list.sh` overview toggles were streamlined to:
  `--status`, `--no-status`, `--no-members`,
  `--truncate-members`, and `--no-truncate-members`.
- `bin/ds_target_list.sh` issue-summary table output was consolidated so
  `--mode health`, `--mode problems`, and `--mode report` share the same
  report-style columns (`Issue`, `Severity`, `Count`, `SIDs`, `SID %`,
  `Suggested Action`).
- `--mode problems` now intentionally scopes to actionable runtime issues
  (`TARGET_NEEDS_ATTENTION*`, `TARGET_INACTIVE`, `TARGET_UNEXPECTED_STATE`)
  and still supports drill-down via `--issue-view details`.
- Report-generation processing in `bin/ds_target_list.sh` now performs fewer
  repeated `jq` scans by consolidating issue analytics and report metadata
  extraction paths.
- Removed dead helper functions in `bin/ds_target_list.sh` that were no longer
  part of the active execution path.
- Logging defaults were tightened to be quiet by default across scripts:
  default output now suppresses `INFO`/`DEBUG`/`TRACE` logs and only shows
  `WARN`/`ERROR`/`FATAL`.
- Updated common logging flag semantics in `lib/common.sh`:
  - `--quiet` keeps `WARN`/`ERROR`/`FATAL` only,
  - `--verbose` enables `INFO` (without `DEBUG`/`TRACE`),
  - `--debug` enables full trace output (`TRACE` + `DEBUG` + higher levels).
- `parse_common_opts` now explicitly resets per-invocation baseline log level
  to quiet (`WARN`) before applying CLI log flags, preventing environment or
  config carry-over from re-enabling noisy logs unexpectedly.
- Added reusable target-source helpers in `lib/oci_helpers.sh` for
  normalized JSON load/save and source collection (`ds_collect_targets_source`)
  supporting OCI and local payload workflows.
- Added Phase 1 `--input-json` / `--save-json` support to read-only scripts:
  `bin/ds_tg_report.sh`, `bin/ds_find_untagged_targets.sh`, and
  `bin/ds_target_connector_summary.sh`.
- Added Phase 2 `--input-json` / `--save-json` support to
  `bin/ds_target_export.sh` and `bin/ds_target_details.sh`, including
  local payload processing paths for offline detail/export workflows.
- Started Phase 3 safeguard rollout for mutating scripts by adding
  `--input-json` / `--save-json` support to `bin/ds_target_refresh.sh` and
  `bin/ds_target_update_tags.sh` with fail-closed apply behavior:
  offline apply is blocked by default and requires
  `--allow-stale-selection`, with optional freshness enforcement via
  `--max-snapshot-age`.
- Extended Phase 3 safeguard rollout to
  `bin/ds_target_update_credentials.sh` and
  `bin/ds_target_update_service.sh` with the same fail-closed replay model
  (`--allow-stale-selection` + `--max-snapshot-age`) for offline apply paths.

### Documentation

- Updated `doc/index.md` and `doc/quickref.md` examples and flag descriptions
  to reflect the current `ds_target_list.sh` mode aliases/options
  (`health` mode naming, overview flags, report aliases, and logging behavior).
- Updated `doc/release_notes/v0.17.0.md` to reflect the current consolidated
  `ds_target_list.sh` CLI and issue-summary output model.
- Updated script help and tests for `--input-json` / `--save-json` coverage in
  Phase 1 read-only target analysis commands.
- Added script help, quick reference examples, and targeted tests for Phase 2
  export/details input-json and save-json workflows.
- Added safeguard-focused help/docs/tests for Phase 3 mutating-script replay
  (`refresh`, `update_tags`) including blocked-by-default apply from
  `--input-json` snapshots.
- Added safeguard-focused help/docs/tests for Phase 3 mutating-script replay
  in `update_credentials` and `update_service`, including blocked-by-default
  apply from `--input-json` snapshots.

### Fixed

- `bin/ds_target_refresh.sh` now treats OCI refresh `Conflict` responses with
  "operation already in progress" as non-fatal skips so bulk refresh runs
  continue and report skipped targets instead of aborting.

---

## Older Versions (< 0.17.0)

Versions prior to 0.17.0 have been archived.
See [doc/release_notes/archive/CHANGELOG_archive.md](doc/release_notes/archive/CHANGELOG_archive.md).
