# OraDBA Data Safe Extension

Oracle Data Safe management extension for OraDBA - comprehensive tools for managing
OCI Data Safe targets, connectors, and operations.

Current version: see [`../VERSION`](../VERSION) | [Release Notes](release_notes/)
Latest release: [v1.4.0](https://github.com/oehrlis/odb_datasafe/releases/latest) | [CHANGELOG](../CHANGELOG.md)

> Not an Oracle product, no Oracle support. Independent open-source project (Apache-2.0).

## Overview

The `odb_datasafe` extension provides a complete framework for working with Oracle Data Safe:

- **Target Management** - Register, update, refresh, and manage Data Safe database targets
- **Service Installer** - Install Data Safe On-Premises Connectors as systemd services
- **OCI Integration** - Helper functions for OCI CLI operations
- **Library Framework** - Reusable shell libraries for Data Safe operations
- **Tag-based Filtering** - Scope any bulk operation by OCI freeform or defined tags
- **Audit Reconcile** - Close the gap between desired and actual audit state in
  controlled waves, and report the trail state per environment
- **Comprehensive Testing** - BATS test suite with 541 tests

## Documentation

- **[Project README](../README.md)** - Top-level overview and common workflows
- **[Quick Reference](quickref.md)** - Fast reference for all commands
- **[Quick Reference (Root Admin)](quickref_root_admin.md)** - Cheatsheet for Unix/root admins
- **[Standalone Usage](standalone_usage.md)** - Run `odb_datasafe` directly from its folder
- **[Service Installer Guide](install_datasafe_service.md)** - Install connectors as systemd services
- **[Audit Reconcile](audit_reconcile.md)** - Wave-based audit rollout and trail reporting
- **[Target Reconcile](target_reconcile.md)** - Missing, orphaned and moved targets against an expected set
- **[Troubleshooting Guide](troubleshooting.md)** - Health overview and actions
- **[Database Prereqs](database_prereqs.md)** - On-prem DB preparation
- **[IAM Policies Guide](oci-iam-policies.md)** - Required OCI permissions
- **[Release Notes](release_notes/)** - Version history and changes
- **[v0.20.4 Release Note](release_notes/v0.20.4.md)** - auto-discover base, auto-regen user mismatch, fix log dir
- **[v0.19.1 Release Note](release_notes/v0.19.1.md)** - `ds_target_update_service.sh` template engine, port update, `--from-oci`
- **[v0.19.1 Release Note](release_notes/v0.19.1.md)** - `--tag-filter` across all target scripts
- **[CHANGELOG](../CHANGELOG.md)** - Complete version history

## Quick Start

### Installation

Extract the extension to your OraDBA local directory:

```bash
cd ${ORADBA_LOCAL_BASE}
tar -xzf odb_datasafe-<version>.tar.gz

# Source OraDBA environment
source oraenv.sh
```

The extension is automatically discovered and loaded.

### Configuration

1. **Create environment file** from template:

   ```bash
   cd ${ORADBA_LOCAL_BASE}/odb_datasafe
   cp etc/datasafe.conf.example etc/datasafe.conf
   vim etc/datasafe.conf
   ```

2. **Set required environment variables**:

   ```bash
   # Data Safe root compartment (OCID or compartment name)
   export DS_ROOT_COMP="ocid1.compartment.oc1..xxx"
   
   # OCI CLI profile (default: DEFAULT)
   export OCI_CLI_PROFILE="DEFAULT"
   ```

3. **Source the environment**:

   ```bash
   source .env
   ```

### First Steps

```bash
# List Data Safe targets
bin/ds_target_list.sh

# Get help for any command
bin/ds_target_refresh.sh --help

# Test with dry-run
bin/ds_target_refresh.sh -T mydb01 --dry-run
```

## Key Features

- ✅ **Standalone usage guide** — `doc/standalone_usage.md` provides tarball install and minimal run steps.
- ✅ **Help wrapper and config visibility** — `datasafe_help.sh` plus config/OCI config summaries in help output.
- ✅ **Connector check modes (`v0.11.2`)** — `ds_connector_update.sh`
   supports `--check-only` for single connectors and `--check-all` for batch checks of
   `product=datasafe` entries in OraDBA config.
- ✅ **Consistent script headers** — function/script header format standardized across `bin/` and `lib/`.
- ✅ **Reporting fix in target-group report** — `ds_tg_report.sh` handles `display-name` field access correctly.

## Available Scripts

<!-- markdownlint-disable MD013 MD060 -->
| Script                               | Purpose                                                                          |
|--------------------------------------|----------------------------------------------------------------------------------|
| `datasafe_env.sh`                    | Source Data Safe shell environment (PATH, aliases, variables)                    |
| `datasafe_help.sh`                   | Show help overview and config/OCI config summaries                               |
| `ds_connector_create.sh`             | End-to-end OCI connector creation, bundle download, and setup (--ha-node mode)  |
| `ds_connector_register_oradba.sh`    | Register connector in OraDBA configuration for --datasafe-home usage             |
| `ds_connector_update.sh`             | Update connector bundle with download, password management, and setup.py         |
| `ds_database_prereqs.sh`             | Create or update Data Safe profile, user, and grants on an on-premises DB host   |
| `ds_find_untagged_targets.sh`        | Find targets without tags                                                        |
| `ds_fleet_assessment_stats.sh`        | Fleet aggregates from LATEST user/security assessments (counts only, read-only)  |
| `ds_target_activate.sh`              | Activate Data Safe targets                                                       |
| `ds_target_audit_trail.sh`           | Start or list audit trail status                                                 |
| `ds_target_connect_details.sh`       | Show connection details                                                          |
| `ds_target_connector_summary.sh`     | Show targets grouped by connector with lifecycle breakdowns                      |
| `ds_target_delete.sh`                | Remove Data Safe target                                                          |
| `ds_target_details.sh`               | Show detailed target information                                                 |
| `ds_target_export.sh`                | Export target information                                                        |
| `ds_target_list.sh`                  | List Data Safe targets with filtering                                            |
| `ds_target_list_connector.sh`        | List Data Safe on-premises connectors                                            |
| `ds_target_move.sh`                  | Move target to different compartment                                             |
| `ds_target_refresh.sh`               | Refresh target database credentials                                              |
| `ds_target_register.sh`              | Register new Data Safe target                                                    |
| `ds_target_reregister.sh`            | Re-register target after PDB relocation (new host, SID, or PDB name)            |
| `ds_target_update_connector.sh`      | Update target connector                                                          |
| `ds_target_update_credentials.sh`    | Update target credentials                                                        |
| `ds_target_update_service.sh`        | Update connector service configuration                                           |
| `ds_target_update_tags.sh`           | Update target tags                                                               |
| `ds_tg_report.sh`                    | Generate target group report                                                     |
| `ds_version.sh`                      | Show extension version information                                               |
| `install_datasafe_service.sh`        | Install connector as systemd service                                             |
| `odb_datasafe_help.sh`               | List all available scripts and their purposes                                    |
| `template.sh`                        | Script template for creating new tools                                           |
| `uninstall_all_datasafe_services.sh` | Remove all connector services                                                    |
<!-- markdownlint-enable -->

## Project Structure

```text
odb_datasafe/
├── bin/           # 30 executable scripts
├── lib/           # Library framework (ds_lib.sh, common.sh, oci_helpers.sh)
├── doc/           # Documentation (this directory)
├── tests/         # BATS test suite (541 tests)
├── etc/           # Configuration examples
├── sql/           # SQL queries
├── VERSION        # Current version
├── CHANGELOG.md   # Version history
└── README.md      # Project overview
```

## Common Flags

All scripts support:

```bash
-h, --help         Show usage information
-d, --debug        Show TRACE/DEBUG/INFO/WARN/ERROR logs
-q, --quiet        Show WARN/ERROR logs (default behavior)
-n, --dry-run      Show what would be done (no changes)
-v, --verbose      Show INFO/WARN/ERROR logs
```

Many scripts also support:

```bash
-A, --all          Select all targets from DS_ROOT_COMP
-c, --compartment  Compartment name or OCID
-T, --target       Target database name or OCID
-L, --lifecycle    Filter by lifecycle state
-f, --format       Output format (table, json, csv)
-r, --filter       Filter target display names with regex
```

### All Targets from DS_ROOT_COMP

The following scripts support `-A/--all` to explicitly scope operations to all
targets under `DS_ROOT_COMP`:

- `bin/ds_target_list.sh`
- `bin/ds_target_refresh.sh`
- `bin/ds_target_activate.sh`
- `bin/ds_target_update_credentials.sh`
- `bin/ds_target_update_connector.sh`
- `bin/ds_target_update_service.sh`
- `bin/ds_target_update_tags.sh`

Behavior:

- `--all` requires `DS_ROOT_COMP` to be configured.
- `--all` cannot be combined with `-c/--compartment` or `-T/--target(s)`.

### Target Name Regex Filter

The following scripts support `-r/--filter` to process only targets where the
target display name matches a regex:

- `bin/ds_target_list.sh`
- `bin/ds_target_refresh.sh`
- `bin/ds_target_activate.sh`
- `bin/ds_target_update_credentials.sh`
- `bin/ds_target_update_connector.sh`
- `bin/ds_target_update_service.sh`
- `bin/ds_target_update_tags.sh`

Behavior:

- Regex substring match is applied to the target display name.
- When combined with `-T/--target(s)`, only matching targets from that set are used.
- Mutating scripts exit with code `1` when no targets match.
- `bin/ds_target_list.sh` returns an informational empty result when no targets match.

## Examples

### List Operations

```bash
# List all targets
bin/ds_target_list.sh

# List targets by state
bin/ds_target_list.sh -L NEEDS_ATTENTION

# Show count summary
bin/ds_target_list.sh --count

# Output as JSON
bin/ds_target_list.sh -f json

# List targets with names containing db02
bin/ds_target_list.sh -r "db02"

# List NEEDS_ATTENTION targets where name contains db02
bin/ds_target_list.sh -L NEEDS_ATTENTION -r "db02"

# Overview grouped by cluster and SID (from target-name pattern)
bin/ds_target_list.sh --overview

# Troubleshooting health overview for selected scope
bin/ds_target_list.sh --health

# Health overview with drill-down details
bin/ds_target_list.sh --health --issue-view details

# Overview for filtered scope
bin/ds_target_list.sh --overview -r "cluster1"

# Overview with status counts hidden
bin/ds_target_list.sh --overview --no-status

# One-page consolidated high-level report
bin/ds_target_list.sh --report

# Equivalent explicit mode selector for consolidated report
bin/ds_target_list.sh --mode report

# Backward-compatible short mode aliases
bin/ds_target_list.sh -C    # count
bin/ds_target_list.sh -H    # health
bin/ds_target_list.sh -P    # problems
bin/ds_target_list.sh -R    # report

# Save selected target JSON payload for reuse
bin/ds_target_list.sh --all --save-json ./target_selection.json

# Run reporting from saved JSON payload (no OCI fetch)
bin/ds_target_list.sh --input-json ./target_selection.json --report

# Report includes scope banner, coverage metrics, SID impact, top SIDs, and deltas
# from previous report snapshots in ${ODB_DATASAFE_BASE}/log/
# Issue summary rows use health-overview-style aligned single-line output,
# including SID % blast-radius values

# Reuse saved payload with additional local filtering
bin/ds_target_list.sh --input-json ./target_selection.json -r "db02" --mode health

# Reuse saved payload for target-group report and untagged scan
bin/ds_tg_report.sh --input-json ./target_selection.json -r env
bin/ds_find_untagged_targets.sh --input-json ./target_selection.json

# Reuse saved payload for connector summary and detail/export workflows
bin/ds_target_connector_summary.sh --input-json ./target_selection.json
bin/ds_target_details.sh --input-json ./target_selection.json -f json
bin/ds_target_export.sh --input-json ./target_selection.json -F json -o targets.json

# More list/overview/troubleshooting examples
# See: doc/quickref.md
```

### Target Management

```bash
# Refresh a specific target
bin/ds_target_refresh.sh -T mydb01

# Refresh multiple targets
bin/ds_target_refresh.sh -T db1,db2,db3

# Refresh targets where display name matches regex
bin/ds_target_refresh.sh -r "db02"

# Refresh all targets from DS_ROOT_COMP explicitly
bin/ds_target_refresh.sh --all

# Activate targets matching regex in compartment
bin/ds_target_activate.sh -c my-compartment -r "db02" --apply

# Activate all targets from DS_ROOT_COMP explicitly
bin/ds_target_activate.sh --all --apply

# Update credentials
bin/ds_target_update_credentials.sh -T mydb01

# Update credentials for all db02 targets
bin/ds_target_update_credentials.sh -r "db02" --apply

# Apply with interactive OCI confirmation (disable default force mode)
bin/ds_target_update_credentials.sh -r "db02" --apply --no-force

# Set connector for all db02 targets
bin/ds_target_update_connector.sh set --target-connector conn-prod-01 -r "db02" --apply

# Update service for all db02 targets
bin/ds_target_update_service.sh -c my-compartment -r "db02" --apply

# Update tags for all db02 targets
bin/ds_target_update_tags.sh -r "db02" --apply

# Update tags for all targets from DS_ROOT_COMP explicitly
bin/ds_target_update_tags.sh --all --apply

# Move target to different compartment
bin/ds_target_move.sh -T mydb01 -c new_compartment
```

### Service Management

Two-phase workflow: DBA prepares (no root), then root installs.

```bash
# Phase 1: Prepare service config (as oracle user)
bin/install_datasafe_service.sh --list
bin/install_datasafe_service.sh --prepare -n <connector-name>

# Phase 2: Install, enable, and start service (as root)
sudo bin/install_datasafe_service.sh --install -n <connector-name>

# Check status (no root)
bin/install_datasafe_service.sh --check -n <connector-name>

# Uninstall all connector services
sudo bin/uninstall_all_datasafe_services.sh --uninstall
```

## For More Information

### Quick References

- 🔍 **[Tool Overview](../bin/odb_datasafe_help.sh)** - Run `./bin/odb_datasafe_help.sh` to list all available scripts
- ⚡ **[Quick Reference Guide](quickref.md)** - Command cheat sheet with examples
- 📚 **[Complete Documentation](../README.md)** - Main README with overview

### Detailed Documentation

Notes:

- `ds_target_update_credentials.sh` runs in dry-run mode by default.
- With `--apply`, OCI updates use `--force` by default for non-interactive execution.
- Use `--no-force` if you explicitly want OCI confirmation prompts.

- 🔧 **[Service Installer Guide](install_datasafe_service.md)** - Connector installation, management, and operations
- 🔐 **[IAM Policies Guide](oci-iam-policies.md)** - Required OCI permissions
- 📋 **[Release Notes](release_notes/)** - Version history and migration guides
- 📝 **[CHANGELOG](../CHANGELOG.md)** - Detailed change log

### Additional Resources

All documentation is available in the **[doc/](.)** folder of this extension:

- Command references and examples
- Installation and configuration guides
- IAM policy templates
- Release notes for each version

---

**💡 Tip:** For a complete list of available tools and their purposes, run:

```bash
./bin/odb_datasafe_help.sh
```
