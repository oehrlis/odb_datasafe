# OraDBA Data Safe Extension (odb_datasafe)

**Version:** see [`VERSION`](VERSION) and [`doc/release_notes/`](doc/release_notes/)  
**Latest Release:** [`v1.4.0`](https://github.com/oehrlis/odb_datasafe/releases/latest) - see the
[CHANGELOG](CHANGELOG.md)  
**License:** [Apache-2.0](LICENSE)  
**Purpose:** Simplified OCI Data Safe target and connector management

> **Not an Oracle product.** `odb_datasafe` is an independent open-source project. It is not developed, endorsed
> or supported by Oracle. Oracle provides no support for it - use the GitHub issues of this repository.
> Oracle, OCI and Data Safe are trademarks of Oracle and/or its affiliates.

## 5-Minute Start

Read-only first run against a Data Safe tenancy. Needs `oci` (OCI CLI), `jq` and Bash 4+.

1. **OCI CLI profile.** Run `oci setup config` (or reuse `~/.oci/config`) and check it with
   `oci iam region list --profile DEFAULT`. Another profile: `export OCI_CLI_PROFILE=<name>`.
2. **IAM policy.** The user needs at least read access to Data Safe. The auditor policy in
   [`doc/oci-iam-policies.md`](doc/oci-iam-policies.md) is enough for all read-only scripts; write scripts need
   the operation, service or admin policy of the same document.
3. **Get the scripts.** Clone the repository or unpack the release tarball, then load the environment:

   ```bash
   git clone https://github.com/oehrlis/odb_datasafe.git && cd odb_datasafe
   source bin/datasafe_env.sh
   ```

4. **First call.** Compartment OCID or name of the targets, read-only:

   ```bash
   ./bin/ds_target_list.sh -c <compartment-ocid-or-name>
   ```

   Set `DS_ROOT_COMP` once to drop the `-c`. More on OraDBA integration and configuration:
   [`doc/standalone_usage.md`](doc/standalone_usage.md), [`etc/datasafe.conf.example`](etc/datasafe.conf.example).

## Read-only vs. changing scripts

Scripts that change something offer a preview: either dry-run by default (change only with `--apply`) or an
explicit `--dry-run` (`-n`). Run `--dry-run` first.

<!-- markdownlint-disable MD013 MD060 -->

| Script | Effect | Safety |
|---|---|---|
| `ds_target_list.sh`, `ds_target_details.sh`, `ds_target_export.sh`, `ds_target_connect_details.sh` | read | - |
| `ds_target_list_connector.sh`, `ds_target_connector_summary.sh` | read | - |
| `ds_audit_trail_state.sh`, `ds_trail_report.sh`, `ds_tg_report.sh` | read | - |
| `ds_target_reconcile.sh` | read | report only, no register or delete |
| `ds_fleet_assessment_stats.sh`, `ds_find_untagged_targets.sh` | read | - |
| `ds_version.sh`, `odb_datasafe_help.sh`, `datasafe_help.sh`, `datasafe_env.sh` | local only | - |
| `ds_audit_reconcile.sh` | write (tags, audit trails) | dry-run by default, `--apply`, `--limit N` per run |
| `ds_tag_namespace.sh` | write (defined-tag namespace) | dry-run by default, `--apply` |
| `ds_target_update_tags.sh`, `ds_target_update_service.sh`, `ds_target_update_credentials.sh` | write (target) | dry-run by default, `--apply` |
| `ds_target_reregister.sh`, `ds_target_activate.sh`, `ds_target_update_connector.sh` | write (target) | dry-run by default, `--apply` |
| `ds_target_register.sh`, `ds_target_refresh.sh` | write (target) | `--dry-run` |
| `ds_target_audit_trail.sh` | write (starts audit trails) | `--dry-run` |
| `ds_target_move.sh` | write (target, dependencies) | `--dry-run` |
| `ds_target_delete.sh` | **delete** (target and dependencies) | `--dry-run`, confirmation prompt unless `--force` |
| `ds_connector_create.sh`, `ds_connector_update.sh` | write (connector, local home) | `--dry-run` |
| `ds_connector_register_oradba.sh`, `ds_database_prereqs.sh` | write (local config / database prereqs) | `--dry-run` |
| `install_datasafe_service.sh`, `uninstall_all_datasafe_services.sh` | write (local systemd, root) | `--dry-run` |

<!-- markdownlint-restore -->

## Overview

The `odb_datasafe` extension provides comprehensive tools for managing Oracle OCI Data Safe:

- **Target Management** - Register, refresh, and manage Data Safe database targets
- **Service Installer** - Install Data Safe On-Premises Connectors as systemd services  
- **Connector Management** - List, configure, and manage connectors
- **OCI Integration** - Built on OCI CLI with helper functions
- **Comprehensive Testing** - 541 BATS tests with full coverage

## Quick Start

### For Administrators

**Install Data Safe Connector:**

```bash
# 1. List available connectors (as oracle user)
./bin/install_datasafe_service.sh --list

# 2. Prepare service config (as oracle user)
./bin/install_datasafe_service.sh --prepare -n my-connector

# 3. Install to system (as root)
sudo ./bin/install_datasafe_service.sh --install -n my-connector

# 4. Verify status
sudo systemctl status oracle_datasafe_my-connector.service
```

**Update Data Safe Connector:**

```bash
# Option 1: Using OraDBA environment (simplest)
./bin/ds_connector_update.sh --datasafe-home dscon4

# Option 2: Update connector by name (auto-detects home directory)
./bin/ds_connector_update.sh --connector my-connector -c MyCompartment

# Dry-run to see what would be done
./bin/ds_connector_update.sh --datasafe-home dscon4 --dry-run

# Update with specific home directory
./bin/ds_connector_update.sh --connector my-connector --connector-home /u01/app/oracle/product/datasafe

# Register connector in OraDBA configuration (for --datasafe-home usage)
./bin/ds_connector_register_oradba.sh --datasafe-home dscon4 --connector my-connector
```

**Uninstall Services:**

```bash
# List installed services
./bin/uninstall_all_datasafe_services.sh --list

# Uninstall all (as root)
sudo ./bin/uninstall_all_datasafe_services.sh --uninstall
```

### For Database Administrators

**Common Tasks:**

```bash
# List all Data Safe targets
./bin/ds_target_list.sh

# List connectors
./bin/ds_target_list_connector.sh

# Show targets grouped by connector
./bin/ds_target_connector_summary.sh

# Refresh target database
./bin/ds_target_refresh.sh -T my-target

# Export target details
./bin/ds_target_export.sh -T my-target

# Register an ExaCC PDB (default --type exacc)
./bin/ds_target_register.sh -H db01 --sid cdb01 --pdb APP1PDB \
  -c prod-compartment --connector my-connector --secret-file DS_ADMIN_pwd.b64

# Register a PDB on an OCI Compute instance through an on-premises connector
./bin/ds_target_register.sh --type compute -H demovm --sid CDB19 --pdb PDB1 \
  --instance-id ocid1.instance.oc1... --host-ip 10.0.1.10 \
  -c demo-compartment --connector demo-connector --secret-file DS_ADMIN_pwd.b64 -n
```

`ds_target_register.sh --type` selects the target type: `exacc` (default,
ExaCC VM cluster), `compute` (installed database on OCI Compute) or `onprem`
(installed database on premises). All three connect through an on-premises
connector. See [Register New Targets](doc/quickref.md#register-new-targets).

**Flexible Compartment Selection:**

```bash
# Uses DS_ROOT_COMP automatically (no -c needed)
export DS_ROOT_COMP="ocid1.compartment.oc1....."
./bin/ds_target_audit_trail.sh -T my-target --dry-run

# Override compartment explicitly
./bin/ds_target_list.sh -c other-compartment

# Scan entire compartment
./bin/ds_target_refresh.sh -c my-compartment
```

## Documentation

📚 **For detailed documentation, see the [doc/](doc/) folder and
[Quick Reference Guide](doc/quickref.md)**

**Quick Access:**

- 🔍 **[Tool Overview](bin/odb_datasafe_help.sh)** — Run
  `./bin/odb_datasafe_help.sh` to list all available scripts and their purposes
- 📖 **[Complete Documentation](doc/index.md)** — Full reference guide
- ⚡ **[Quick Reference](doc/quickref.md)** — Command cheat sheet with examples
- 🔧 **[Installation & Setup](doc/install_datasafe_service.md)** — Detailed setup instructions
- 🔁 **[Audit Reconcile](doc/audit_reconcile.md)** — Wave-based audit rollout and trail reporting
- 🧮 **[Target Reconcile](doc/target_reconcile.md)** — Missing, orphaned and moved targets against an expected set
- 🔐 **[OCI IAM Policies](doc/oci-iam-policies.md)** — Required IAM permissions
- 📝 **[Release Notes](doc/release_notes/)** — Version history
- 📋 **[CHANGELOG](CHANGELOG.md)** — Detailed change log

## Key Features

- ✅ **Connector update automation** — `ds_connector_update.sh` automates
  connector updates with bundle download, password management, and setup.py integration.
- ✅ **Connector compartment resolution fix (`v0.11.1`)** — `ds_connector_update.sh`
  now supports `--datasafe-home` with explicit `--compartment` and prefers
  `DS_ROOT_COMP` before `DS_CONNECTOR_COMP`.
- ✅ **Connector visibility** — `ds_target_connector_summary.sh` groups targets
  by connector with lifecycle breakdowns.
  Provides summary and detailed modes with table, JSON, and CSV output.
- ✅ **Authenticated CLI usage** — `require_oci_cli` validates OCI CLI
  authentication with cached checks and helpful errors.
- ✅ **Standardized compartment handling** — Consistent `-c` and `DS_ROOT_COMP` pattern across scripts.
- ✅ **Safe dry-runs and debugging** — Uniform `--dry-run`, `--debug`, and logging behaviors.
- ✅ **Audit reconcile** — `ds_audit_reconcile.sh` closes the gap between the
  desired and the actual audit state: tagging, trail discovery, and trail start
  in one idempotent, dry-run-by-default run with a per-run change budget.
- ✅ **Trail state reporting** — `ds_trail_report.sh` reports trail state,
  auto-purge, and collected volume per target, grouped by environment, in
  table, CSV, or JSON.
- ✅ **Comprehensive testing** — 541 BATS tests for reliability.

## Requirements

- **OCI CLI** - Oracle Cloud Infrastructure Command Line Interface (`oci`)
- **jq** - JSON processor
- **Bash 4.0+** - Shell interpreter

**Optional (for development):**

- **BATS** - For running tests
- **shellcheck** - For code linting
- **markdownlint** - For documentation linting

## Project Structure

```text
odb_datasafe/
├── bin/              # 34 executable scripts
├── lib/              # Shared libraries (common.sh, ds_lib.sh, oci_helpers.sh)
├── doc/              # Documentation
├── tests/            # BATS test suite (541 tests)
├── etc/              # Configuration templates
├── sql/              # SQL utility scripts
└── Makefile         # Build and test automation
```

## Usage Examples

### Basic Target Operations

```bash
# List all targets in root compartment
export DS_ROOT_COMP="ocid1.compartment.oc1....."
ds_target_list.sh

# Get target details
ds_target_details.sh -T my-database

# Fleet aggregates from LATEST assessments (counts only, read-only)
ds_fleet_assessment_stats.sh --idle-days 90 --dba-threshold 5

# Update target credentials (dry-run)
ds_target_update_credentials.sh -T my-database -U C##DATASAFE_ADMIN

# Apply credential update (uses OCI --force by default)
ds_target_update_credentials.sh -T my-database -U C##DATASAFE_ADMIN -P '<secret>' --apply

# Opt out of force mode (interactive OCI confirmation)
ds_target_update_credentials.sh -T my-database -U C##DATASAFE_ADMIN -P '<secret>' --apply --no-force

# Start audit trails
ds_target_audit_trail.sh -T my-database

# Audit trail state of every target, grouped by environment
ds_trail_report.sh -c prod-compartment --summary-only

# Reconcile tags and audit trails - dry-run by default
ds_audit_reconcile.sh --compartment-id ocid1.compartment.oc1..prod

# Run one rollout wave of at most 50 changes
ds_audit_reconcile.sh --compartment-id ocid1.compartment.oc1..prod --apply --limit 50
```

### Example Output

All names, OCIDs and numbers below are invented.

`ds_trail_report.sh` - trail state per target and a summary per environment:

```text
Data Safe Audit Trail Report
Generated: 2026-12-26T08:00:00Z
Targets: 5

TARGET                                       ENV    TYPE     TRAIL STATE      AUTO-PURGE     VOLUME
-------------------------------------------- ------ -------- ---------------- ---------- ----------
dbc1_DB19A_CDBROOT                           prod   cdbroot  NOT_STARTED      no                 0B
dbc1_DB19A_PDB1                              prod   pdb      COLLECTING       yes             1.0GB
dbc3_DB23C_PDB1                              prod   pdb      NOT_STARTED      no                 0B
dbq1_QS01_PDB1                               qs     pdb      NEEDS_ATTENTION  yes           500.0MB
dbc2_DB21B_PDB9                              undef  pdb      NO_TRAIL         -                  0B

Summary by environment
ENV       TARGETS COLLECTING  NOT_STARTED  NEEDS_ATTENTION  NO_TRAIL  OTHER  UNKNOWN     VOLUME
-------- -------- ---------- ------------ ---------------- --------- ------ -------- ----------
prod            3          1            2                0         0      0        0      1.0GB
qs              1          0            0                1         0      0        0    500.0MB
undef           1          0            0                0         1      0        0         0B
TOTAL           5          1            2                1         1      0        0      1.4GB
```

`ds_audit_reconcile.sh` - dry-run report (nothing is changed without `--apply`):

```text
Data Safe Audit Reconcile Report
Generated: 2026-12-26T08:00:00Z
Mode: DRY-RUN (no changes made)
Limit: unlimited
Start time: now
Auto-purge: true
Targets in scope: 5

Already correct
  Tagged and collecting: 1

Step 2 - Tagging
  Missing DBSec.ContainerStage: 1
    dbc2_DB21B_PDB9  [undef/pdb]  NO_TRAIL
  Tagged in this run: 0
  Failed: 0
  Deferred by --limit: 0

Step 3 - Trail discovery
  Targets without a trail object: 1
    dbc2_DB21B_PDB9  [undef/pdb]  NO_TRAIL
  Discovery requested: 0
  Failed: 0
  Deferred by --limit: 0

Step 4 - Trail start
  Trails NOT_STARTED: 2
    dbc1_DB19A_CDBROOT  [prod/cdbroot]  NOT_STARTED
    dbc3_DB23C_PDB1  [prod/pdb]  NOT_STARTED
  Started in this run: 0
  Failed: 0
  Deferred by --limit: 0

Step 5 - Needs manual attention
  Trails NEEDS_ATTENTION: 1
    dbq1_QS01_PDB1  [qs/pdb]  NEEDS_ATTENTION
  No trail and no audit profile: 0
  Other non-collecting states: 0

Summary
  Changes made: 0
  Changes failed: 0
  Deferred to the next run: 0
  Needs manual attention: 1

Dry-run: nothing was changed. Re-run with --apply to execute.
```

### OCI Console Links

`--console-links` (or `DS_CONSOLE_LINKS=true`) adds the OCI Console link of each target to the output of
`ds_trail_report.sh`, `ds_audit_trail_state.sh`, `ds_audit_reconcile.sh`, `ds_target_audit_trail.sh --list`,
`ds_target_details.sh`, `ds_target_list.sh --mode details` and `ds_tg_report.sh -r tags`. In CSV the link is
the last column `console-url`, in JSON a field `console-url`. The region comes from the OCID, then from
`--oci-region`. A resource type the library does not know gets no link instead of a guessed one.

```text
dbc2_DB21B_PDB9  [undef/pdb]  NO_TRAIL
  https://cloud.oracle.com/data-safe/target-databases/ocid1.datasafetargetdatabase.oc1.eu-zurich-1.exampleaaa3?region=eu-zurich-1
```

### Advanced Operations

```bash
# Dry-run before making changes
ds_target_move.sh -T my-database -d destination-compartment --dry-run

# Update connector for multiple targets
ds_target_update_connector.sh -c source-compartment --new-connector my-connector

# Export data
ds_target_export.sh -T my-database --format csv
```

## Testing

```bash
# Run all tests
make test

# Run specific test file
bats tests/script_ds_target_list.bats

# Run tests with verbose output
make test-verbose
```

## Support & Contributing

**Author:** Stefan Oehrli (oes)  
**Email:** stefan.oehrli(at)oradba.ch

Issues and feature requests: [GitHub issues](https://github.com/oehrlis/odb_datasafe/issues).
Contributions: see [CONTRIBUTING.md](CONTRIBUTING.md). Vulnerabilities: see [SECURITY.md](SECURITY.md).
This is a community project, not an Oracle product - Oracle does not support it.

---

**Getting Started:** See [Installation & Setup](doc/install_datasafe_service.md) for detailed instructions.
