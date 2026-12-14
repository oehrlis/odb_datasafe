#!/usr/bin/env bash
# ------------------------------------------------------------------------------
# OraDBA - Oracle Database Infrastructure and Security, 5630 Muri, Switzerland
# ------------------------------------------------------------------------------
# Name.......: ds_target_delete.sh
# Author.....: Stefan Oehrli (oes) stefan.oehrli@oradba.ch
# Editor.....: Stefan Oehrli
# Date.......: 2026.03.02
# Version....: v0.19.1
# Purpose....: Delete Oracle Data Safe target databases and their dependencies
#              for given target names/OCIDs or all targets in a compartment.
# Requires...: bash (>=4), oci, jq, lib/ds_lib.sh
# Notes......: Config precedence → CLI > etc/ds_target_delete.conf
#              > DEFAULT_CONF > .env > code
# License....: Apache License Version 2.0
# ------------------------------------------------------------------------------
# Modified...:
# 2026.01.09 oehrli - migrate to v0.2.0 framework pattern
# ------------------------------------------------------------------------------

# --- Code defaults (lowest precedence; overridden by .env/CONF/CLI) ----------
: "${OCI_CLI_CONFIG_FILE:=${HOME}/.oci/config}"
: "${OCI_CLI_PROFILE:=DEFAULT}"

: "${COMPARTMENT:=}"                  # name or OCID
: "${TARGETS:=}"                      # CSV names/OCIDs (overrides compartment mode)
: "${TARGET_FILTER:=}"                # Regex filter on target display names
: "${TAG_FILTER:=}"                   # OCI tag filter expressions (newline-separated)
: "${STATE_FILTERS:=NEEDS_ATTENTION}" # CSV lifecycle states when scanning compartment
: "${FORCE:=false}"                   # skip confirmation prompts
: "${DELETE_DEPENDENCIES:=true}"      # delete audit trails, assessments, policies
: "${CONTINUE_ON_ERROR:=true}"        # continue processing other targets if one fails
: "${WAIT_STATE:=}"                   # State to wait for; empty = return after submit
# shellcheck disable=SC2034 # consumed by parse_common_opts in common.sh
SHOW_USAGE_ON_EMPTY_ARGS=true

# Runtime
COMP_OCID=""
RESOLVED_TARGETS=()
deleted_count=0
failed_count=0

# =============================================================================
# BOOTSTRAP & CONFIGURATION
# =============================================================================

# Strict mode
set -euo pipefail

# Script metadata
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly SCRIPT_DIR
SCRIPT_NAME="$(basename "${BASH_SOURCE[0]}")"
readonly SCRIPT_NAME
# shellcheck disable=SC2034  # SCRIPT_VERSION used by framework
SCRIPT_VERSION="$(awk '/^version:/ {print $2; exit}' "${SCRIPT_DIR}/../.extension" 2> /dev/null || true)"
SCRIPT_VERSION="${SCRIPT_VERSION:-unknown}"
readonly SCRIPT_VERSION

# Load library
readonly LIB_DIR="${SCRIPT_DIR}/../lib"

# shellcheck disable=SC1091
source "${LIB_DIR}/ds_lib.sh" || {
    echo "ERROR: Failed to load ds_lib.sh" >&2
    exit 1
}

setup_error_handling
# Initialize configuration
init_config

# ------------------------------------------------------------------------------
# Function: usage
# Purpose.: Display command-line usage instructions and exit
# Args....: $1 - Exit code (optional, default: 0)
# Returns.: Exits with specified code
# Output..: Usage information to stdout
# ------------------------------------------------------------------------------
usage() {
    local exit_code="${1:-0}"

    cat << EOF

Usage:
  ${SCRIPT_NAME} (-T <CSV> | -c <OCID|NAME>) [options]

Delete Data Safe target databases and their dependencies. Either provide 
explicit targets (-T) or scan a compartment (-c). If both are provided, -T takes precedence.

Target selection:
  -T, --targets <LIST>          Comma-separated target names or OCIDs
  -c, --compartment <OCID|NAME> Compartment OCID or name (env: COMPARTMENT/COMP_OCID)
  -r, --filter <REGEX>          Filter target names by regex (substring match)
      --tag-filter <EXPR>       Filter by OCI tag (key=val, key, ns/key=val, ns/key); repeatable (AND)
                                (or) use lifecycle-state filtering:
  -s, --lifecycle <LIST>        Comma-separated states (default: ${STATE_FILTERS})

Scope:

Deletion options:
  -f, --force                   Skip confirmation prompts
      --delete-dependencies     Delete audit trails, assessments, policies (default: true)
      --no-delete-dependencies  Skip deleting dependencies
      --continue-on-error       Continue with other targets if one fails (default: true)
      --stop-on-error           Stop processing on first failure
      --wait-state STATE        Wait for delete to reach STATE (e.g. SUCCEEDED).
                                Default: return after submit (async)

OCI CLI:
      --oci-config <file>       OCI CLI config file (default: ${OCI_CLI_CONFIG_FILE})
      --oci-profile <name>      OCI CLI profile     (default: ${OCI_CLI_PROFILE})

Logging / generic:
  -n, --dry-run                 Show what would be deleted without making changes
  -l, --log-file <file>         Write logs to <file>
    -v, --verbose                 Set log level to INFO (default for this script)
  -d, --debug                   Set log level to DEBUG
  -q, --quiet                   Suppress INFO/DEBUG/TRACE stdout
  -h, --help                    Show this help and exit

Examples:
  ${SCRIPT_NAME} -T exa118r05c15_cdb09a15_HRPDB,test-target-2 --dry-run
  ${SCRIPT_NAME} -c my-compartment -s NEEDS_ATTENTION --force
  ${SCRIPT_NAME} -T ocid1.datasafetargetdatabase... --no-delete-dependencies

EOF
    exit "${exit_code}"
}

# ------------------------------------------------------------------------------
# Function: parse_args
# Purpose.: Parse command-line arguments
# Args....: $@ - All command-line arguments
# Returns.: 0 on success, exits on invalid arguments
# Notes...: Sets global variables for script configuration
# ------------------------------------------------------------------------------
parse_args() {
    local remaining=()

    while [[ $# -gt 0 ]]; do
        case $1 in
            -T | --targets)
                TARGETS="$2"
                shift 2
                ;;
            -s | --lifecycle)
                STATE_FILTERS="$2"
                shift 2
                ;;
            -c | --compartment)
                COMPARTMENT="$2"
                shift 2
                ;;
            -f | --force)
                FORCE=true
                shift
                ;;
            --delete-dependencies)
                DELETE_DEPENDENCIES=true
                shift
                ;;
            --no-delete-dependencies)
                DELETE_DEPENDENCIES=false
                shift
                ;;
            -r | --filter)
                TARGET_FILTER="$2"
                shift 2
                ;;
            --tag-filter)
                TAG_FILTER="${TAG_FILTER:+${TAG_FILTER}$'\n'}$2"
                shift 2
                ;;
            --continue-on-error)
                CONTINUE_ON_ERROR=true
                shift
                ;;
            --stop-on-error)
                CONTINUE_ON_ERROR=false
                shift
                ;;
            --wait-state)
                WAIT_STATE="${2^^}"
                shift 2
                ;;
            --oci-config)
                OCI_CLI_CONFIG_FILE="$2"
                shift 2
                ;;
            --oci-profile)
                OCI_CLI_PROFILE="$2"
                shift 2
                ;;
            -h | --help)
                usage 0
                ;;
            *)
                remaining+=("$1")
                shift
                ;;
        esac
    done

    # Handle positional arguments as additional targets
    if [[ ${#remaining[@]} -gt 0 ]]; then
        if [[ -z "$TARGETS" ]]; then
            TARGETS="${remaining[*]}"
            TARGETS="${TARGETS// /,}"
        else
            log_warn "Ignoring positional args, targets already specified: ${remaining[*]}"
        fi
    fi
}

# ------------------------------------------------------------------------------
# Function: validate_inputs
# Purpose.: Validate required inputs and dependencies
# Args....: None
# Returns.: 0 on success, exits on validation failure
# Notes...: Checks for required commands, resolves compartment, builds target list
# ------------------------------------------------------------------------------
validate_inputs() {
    log_debug "Validating inputs..."

    require_oci_cli

    # Resolve compartment using standard pattern: explicit -c > DS_ROOT_COMP > error
    COMP_OCID=$(resolve_compartment_for_operation "$COMPARTMENT") \
        || die "Specify -T/--targets, -c/--compartment, or set DS_ROOT_COMP"
    log_info "Using compartment: $COMP_OCID"

    # Validate filter regex
    if ! ds_validate_target_filter_regex "$TARGET_FILTER"; then
        die "Invalid --filter regex: $TARGET_FILTER"
    fi

    # Build target list
    if [[ -n "$TARGETS" ]]; then
        # Resolve target names/OCIDs to OCIDs
        local -a target_inputs
        IFS=',' read -ra target_inputs <<< "$TARGETS"
        log_debug "Explicit targets specified: ${#target_inputs[@]}"

        # Get search compartment (for name resolution)
        local search_comp_ocid
        if [[ -n "$COMP_OCID" ]]; then
            search_comp_ocid="$COMP_OCID"
        else
            search_comp_ocid=$(resolve_compartment_for_operation "") || die "Failed to get search compartment"
        fi

        # Resolve each target
        for target in "${target_inputs[@]}"; do
            [[ -z "$target" ]] && continue
            local resolved
            if resolved=$(ds_resolve_target_ocid "$target" "$search_comp_ocid"); then
                # Guard against accidental mixed output in debug mode: keep only OCID line
                resolved=$(printf '%s\n' "$resolved" | awk '/^ocid1\./ {print $0}' | tail -n 1)
                if [[ -z "$resolved" ]] || ! is_ocid "$resolved"; then
                    die "Failed to resolve target to valid OCID: $target"
                fi

                RESOLVED_TARGETS+=("$resolved")
                log_debug "Resolved target: $target -> $resolved"
            else
                die "Failed to resolve target: $target"
            fi
        done
    elif [[ -n "$COMP_OCID" ]]; then
        # Get targets from compartment by lifecycle state
        log_debug "Scanning compartment for targets with state: $STATE_FILTERS"
        local targets_json
        targets_json=$(ds_list_targets "$COMP_OCID" "$STATE_FILTERS") || die "Failed to list targets in compartment"
        if [[ -n "$TARGET_FILTER" ]]; then
            targets_json=$(ds_filter_targets_json "$targets_json" "$TARGET_FILTER")
        fi
        if [[ -n "$TAG_FILTER" ]]; then
            targets_json=$(ds_filter_targets_by_tags "$targets_json" "$TAG_FILTER")
        fi

        mapfile -t RESOLVED_TARGETS < <(echo "$targets_json" | jq -r '.data[]?.id // empty')
    fi

    if [[ ${#RESOLVED_TARGETS[@]} -eq 0 ]]; then
        die "No targets found to delete."
    fi

    log_info "Targets selected for deletion: ${#RESOLVED_TARGETS[@]}"

    # Confirmation unless force or dry-run
    if [[ "${FORCE}" != "true" && "${DRY_RUN}" != "true" ]]; then
        log_warn "This will DELETE ${#RESOLVED_TARGETS[@]} Data Safe target database(s)"
        [[ "${DELETE_DEPENDENCIES}" == "true" ]] && log_warn "Dependencies (audit trails, assessments, policies) will also be deleted"
        echo -n "Continue? [y/N]: "
        read -r confirm
        if [[ ! "${confirm}" =~ ^[Yy]$ ]]; then
            log_info "Deletion cancelled by user."
            exit 0
        fi
    fi
}

# --- Steps --------------------------------------------------------------------

# ------------------------------------------------------------------------------
# Function: step_delete_dependencies
# Purpose.: Delete target dependencies when enabled
# Args....: None
# Returns.: 0 on success
# Output..: Log messages
# ------------------------------------------------------------------------------
step_delete_dependencies() {
    [[ "${DELETE_DEPENDENCIES}" != "true" ]] && return 0

    log_info "Step 1/2: Deleting target dependencies..."

    for target_ocid in "${RESOLVED_TARGETS[@]}"; do
        local target_name
        target_name="$(ds_resolve_target_name "${target_ocid}" 2> /dev/null || echo "${target_ocid}")"

        log_info "Processing dependencies for: ${target_name}"

        if [[ "${DRY_RUN}" == "true" ]]; then
            log_info "  [DRY-RUN] Would delete audit trails for ${target_name}"
            log_info "  [DRY-RUN] Would delete assessments for ${target_name}"
            log_info "  [DRY-RUN] Would delete security policies for ${target_name}"
            continue
        fi

        # Delete audit trails
        delete_audit_trails "${target_ocid}" "${target_name}"

        # Delete assessments
        delete_assessments "${target_ocid}" "${target_name}"

        # Delete security policies
        delete_security_policies "${target_ocid}" "${target_name}"
    done
}

# ------------------------------------------------------------------------------
# Function: run_oci_delete
# Purpose.: Run an OCI delete command, keep its error for the log
# Args....: $@ - Full command (oci ...)
# Returns.: Exit code of the command
# Output..: On failure the OCI error (status, code, message) as error log;
#           callers log which object failed
# Notes...: stdin from /dev/null - the callers loop over `while read`
# ------------------------------------------------------------------------------
run_oci_delete() {
    local err_file rc=0 err="" summary
    err_file=$(mktemp "${TMPDIR:-/tmp}/ds_delete_err.XXXXXX")
    "$@" > /dev/null 2> "$err_file" < /dev/null || rc=$?
    if [[ -s "$err_file" ]]; then
        err=$(< "$err_file")
    fi
    rm -f "$err_file"
    if [[ $rc -ne 0 ]]; then
        summary=$(_oci_service_error_summary "$err" || echo "exit ${rc}, no error output")
        log_error "    OCI error: ${summary}"
    fi
    return "$rc"
}

# ------------------------------------------------------------------------------
# Function: step_delete_targets
# Purpose.: Delete target databases
# Args....: None
# Returns.: 0 on success
# Output..: Log messages
# ------------------------------------------------------------------------------
step_delete_targets() {
    log_info "Step 2/2: Deleting target databases..."

    # Cached target lists go stale with the first delete; dropping them up front
    # also covers the stop-on-error exit
    if [[ "${DRY_RUN}" != "true" ]]; then
        ds_invalidate_target_cache
    fi

    for target_ocid in "${RESOLVED_TARGETS[@]}"; do
        local target_name
        target_name="$(ds_resolve_target_name "${target_ocid}" 2> /dev/null || echo "${target_ocid}")"

        if [[ "${DRY_RUN}" == "true" ]]; then
            log_info "  [DRY-RUN] Would delete target: ${target_name}"
            deleted_count=$((deleted_count + 1)) || true
            continue
        fi

        log_info "Deleting target: ${target_name}"

        local delete_cmd=(oci data-safe target-database delete
            --target-database-id "${target_ocid}"
            --config-file "${OCI_CLI_CONFIG_FILE}"
            --profile "${OCI_CLI_PROFILE}"
            --force)
        [[ -n "${WAIT_STATE}" ]] && delete_cmd+=(--wait-for-state "${WAIT_STATE}")
        if run_oci_delete "${delete_cmd[@]}"; then
            log_info "  ✓ Successfully deleted: ${target_name}"
            deleted_count=$((deleted_count + 1)) || true
        else
            log_error "  ✗ Failed to delete: ${target_name}"
            failed_count=$((failed_count + 1)) || true
            [[ "${CONTINUE_ON_ERROR}" != "true" ]] && die 1 "Stopping on error"
        fi
    done

    return 0
}

# --- Dependency deletion helpers ----------------------------------------------

# ------------------------------------------------------------------------------
# Function: delete_audit_trails
# Purpose.: Delete audit trails for a target
# Args....: $1 - Target OCID
#           $2 - Target name
# Returns.: 0 on success
# Output..: Log messages
# ------------------------------------------------------------------------------
delete_audit_trails() {
    local target_ocid="$1"
    local target_name="$2"

    # List and delete audit trails for this target
    local trails_json
    if ! trails_json="$(oci data-safe audit-trail list \
        --target-database-id "${target_ocid}" \
        --config-file "${OCI_CLI_CONFIG_FILE}" \
        --profile "${OCI_CLI_PROFILE}" \
        --all 2> /dev/null)"; then
        log_debug "  Could not list audit trails for ${target_name} (may not exist or access issue)"
        return 0 # Continue processing - listing failure is not critical
    fi

    local trail_ocids
    trail_ocids="$(echo "${trails_json}" | jq -r '.data[]?.id // empty')"

    if [[ -z "${trail_ocids}" ]]; then
        log_debug "  No audit trails found for ${target_name}"
        return 0
    fi

    local count=0
    local failed=0
    while IFS= read -r trail_ocid; do
        [[ -z "${trail_ocid}" ]] && continue
        if run_oci_delete oci data-safe audit-trail delete \
            --audit-trail-id "${trail_ocid}" \
            --config-file "${OCI_CLI_CONFIG_FILE}" \
            --profile "${OCI_CLI_PROFILE}" \
            --force; then
            count=$((count + 1))
        else
            failed=$((failed + 1))
            log_error "    Failed to delete audit trail: ${trail_ocid}"
        fi
    done <<< "${trail_ocids}"

    if [[ $failed -gt 0 ]]; then
        log_debug "  Deleted ${count} of $((count + failed)) audit trails for ${target_name} (${failed} failed)"
    else
        log_debug "  Deleted ${count} audit trails for ${target_name}"
    fi
    return 0 # Always return success - individual failures are logged but not critical
}

# ------------------------------------------------------------------------------
# Function: delete_assessments
# Purpose.: Delete security assessments for a target
# Args....: $1 - Target OCID
#           $2 - Target name
# Returns.: 0 on success
# Output..: Log messages
# ------------------------------------------------------------------------------
delete_assessments() {
    local target_ocid="$1"
    local target_name="$2"

    # List and delete security assessments for this target
    local assessments_json
    if ! assessments_json="$(oci data-safe security-assessment list \
        --target-database-id "${target_ocid}" \
        --config-file "${OCI_CLI_CONFIG_FILE}" \
        --profile "${OCI_CLI_PROFILE}" \
        --all 2> /dev/null)"; then
        log_debug "  Could not list security assessments for ${target_name} (may not exist or access issue)"
        return 0 # Continue processing - listing failure is not critical
    fi

    local assessment_ocids
    assessment_ocids="$(echo "${assessments_json}" | jq -r '.data[]?.id // empty')"

    if [[ -z "${assessment_ocids}" ]]; then
        log_debug "  No assessments found for ${target_name}"
        return 0
    fi

    local count=0
    local failed=0
    while IFS= read -r assessment_ocid; do
        [[ -z "${assessment_ocid}" ]] && continue
        if run_oci_delete oci data-safe security-assessment delete \
            --security-assessment-id "${assessment_ocid}" \
            --config-file "${OCI_CLI_CONFIG_FILE}" \
            --profile "${OCI_CLI_PROFILE}" \
            --force; then
            count=$((count + 1))
        else
            failed=$((failed + 1))
            log_error "    Failed to delete assessment: ${assessment_ocid}"
        fi
    done <<< "${assessment_ocids}"

    if [[ $failed -gt 0 ]]; then
        log_debug "  Deleted ${count} of $((count + failed)) assessments for ${target_name} (${failed} failed)"
    else
        log_debug "  Deleted ${count} assessments for ${target_name}"
    fi
    return 0 # Always return success - individual failures are logged but not critical
}

# ------------------------------------------------------------------------------
# Function: delete_security_policies
# Purpose.: Delete security policies for a target
# Args....: $1 - Target OCID
#           $2 - Target name
# Returns.: 0 on success
# Output..: Log messages
# ------------------------------------------------------------------------------
delete_security_policies() {
    local target_ocid="$1"
    local target_name="$2"

    # List and delete security policies for this target
    local policies_json
    if ! policies_json="$(oci data-safe security-policy list \
        --target-database-id "${target_ocid}" \
        --config-file "${OCI_CLI_CONFIG_FILE}" \
        --profile "${OCI_CLI_PROFILE}" \
        --all 2> /dev/null)"; then
        log_debug "  Could not list security policies for ${target_name} (may not exist or access issue)"
        return 0 # Continue processing - listing failure is not critical
    fi

    local policy_ocids
    policy_ocids="$(echo "${policies_json}" | jq -r '.data[]?.id // empty')"

    if [[ -z "${policy_ocids}" ]]; then
        log_debug "  No security policies found for ${target_name}"
        return 0
    fi

    local count=0
    local failed=0
    while IFS= read -r policy_ocid; do
        [[ -z "${policy_ocid}" ]] && continue
        if run_oci_delete oci data-safe security-policy delete \
            --security-policy-id "${policy_ocid}" \
            --config-file "${OCI_CLI_CONFIG_FILE}" \
            --profile "${OCI_CLI_PROFILE}" \
            --force; then
            count=$((count + 1))
        else
            failed=$((failed + 1))
            log_error "    Failed to delete security policy: ${policy_ocid}"
        fi
    done <<< "${policy_ocids}"

    if [[ $failed -gt 0 ]]; then
        log_debug "  Deleted ${count} of $((count + failed)) security policies for ${target_name} (${failed} failed)"
    else
        log_debug "  Deleted ${count} security policies for ${target_name}"
    fi
    return 0 # Always return success - individual failures are logged but not critical
}

# ------------------------------------------------------------------------------
# Function: run_deletion
# Purpose.: Orchestrate the deletion steps
# Args....: None
# Returns.: Exits with status code
# Output..: Summary log messages
# ------------------------------------------------------------------------------
run_deletion() {
    step_delete_dependencies
    step_delete_targets

    # Summary
    log_info "Deletion summary:"
    log_info "  Targets processed: ${#RESOLVED_TARGETS[@]}"
    log_info "  Successfully deleted: ${deleted_count}"
    log_info "  Failed deletions: ${failed_count}"

    if [[ "${DRY_RUN}" == "true" ]]; then
        log_info "  [DRY-RUN] No actual changes were made"
    fi

    local exit_code=0
    [[ ${failed_count} -gt 0 ]] && exit_code=1

    log_info "Target deletion completed"
    exit "${exit_code}"
}

# =========================================================================================================================================================
# MAIN
# =============================================================================

# ------------------------------------------------------------------------------
# Function: main
# Purpose.: Main entry point
# Args....: $@ - All command-line arguments
# Returns.: 0 on success, exits on error
# Output..: Log messages
# ------------------------------------------------------------------------------
main() {
    # Initialize framework and parse arguments
    init_config
    local has_explicit_log_flag="false"
    local arg
    for arg in "$@"; do
        case "$arg" in
            -v | --verbose | -d | --debug | -q | --quiet)
                has_explicit_log_flag="true"
                break
                ;;
        esac
    done

    parse_common_opts "$@"
    if [[ "$has_explicit_log_flag" == "false" ]]; then
        # shellcheck disable=SC2034
        LOG_LEVEL=INFO
    fi
    parse_args "${ARGS[@]}"

    log_info "Starting ${SCRIPT_NAME} v${SCRIPT_VERSION}"

    # Setup error handling
    setup_error_handling

    # Validate inputs
    validate_inputs

    # Execute main work
    run_deletion

    log_info "Deletion completed successfully"
}

# Run the script
# Handle --help before any processing
for arg in "$@"; do
    if [[ "$arg" == "--help" || "$arg" == "-h" ]]; then
        usage 0
    fi
done

# Show usage if no arguments provided
if [[ $# -eq 0 ]]; then
    usage 0
fi

main "$@"

exit 0
