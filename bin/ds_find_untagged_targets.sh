#!/usr/bin/env bash
# ------------------------------------------------------------------------------
# OraDBA - Oracle Database Infrastructure and Security, 5630 Muri, Switzerland
# ------------------------------------------------------------------------------
# Script.....: ds_find_untagged_targets.sh
# Author.....: Stefan Oehrli (oes) stefan.oehrli@oradba.ch
# Date.......: 2026.03.02
# Version....: v0.19.1
# Purpose....: Find Data Safe target databases without tags in specified namespace
# License....: Apache License Version 2.0
# ------------------------------------------------------------------------------

# Purpose:
#   Find targets without tags in a specific namespace (default: DBSec).
#   Outputs in same format as ds_target_list.sh for consistency.
#
# Usage:
#   ds_find_untagged_targets.sh [options]
#
# Options:
#   -c, --compartment COMP      Compartment name or OCID (default: DS_ROOT_COMP)
#   -n, --namespace NS          Tag namespace to check (default: DBSec)
#   -s, --lifecycle STATE           Lifecycle state filter (default: ACTIVE)
#   -o, --output FORMAT         Output format: table, csv, json (default: table)
#   --oci-config FILE           OCI config file
#   --oci-profile PROFILE       OCI profile to use
#   -h, --help                  Show help
#
# Exit Codes:
#   0 = Success
#   1 = Input validation error
#   2 = OCI command error
# ------------------------------------------------------------------------------

# Bootstrap - locate library files (must be before version check)
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LIB_DIR="${SCRIPT_DIR}/../lib"

# Script identification
SCRIPT_NAME="ds_find_untagged_targets"
SCRIPT_VERSION="$(awk '/^version:/ {print $2; exit}' "${SCRIPT_DIR}/../.extension" 2> /dev/null || true)"
SCRIPT_VERSION="${SCRIPT_VERSION:-unknown}"

# Load framework libraries
if [[ ! -f "${LIB_DIR}/ds_lib.sh" ]]; then
    echo "[ERROR] Cannot find ds_lib.sh in ${LIB_DIR}" >&2
    exit 1
fi
source "${LIB_DIR}/ds_lib.sh"

# ------------------------------------------------------------------------------
# Default Values
# ------------------------------------------------------------------------------
COMPARTMENT=""
TAG_NAMESPACE="DBSec"
TAG_KEY=""
STATE_FILTERS="ACTIVE"
OUTPUT_FORMAT="table"
INPUT_JSON=""
SAVE_JSON=""
TARGETS_JSON_CACHE=""

# Runtime variables
COMP_NAME=""
COMP_OCID=""

# ------------------------------------------------------------------------------
# Functions
# ------------------------------------------------------------------------------

# ------------------------------------------------------------------------------
# Function: usage
# Purpose.: Display usage information and exit
# Args....: $1 - Exit code (optional, default: 0)
# Returns.: Exits with specified code
# Output..: Usage information to stdout
# ------------------------------------------------------------------------------
usage() {
    local exit_code=${1:-0}
    cat << EOF
Usage: ${SCRIPT_NAME} [options]

DESCRIPTION:
  Find Data Safe target databases without tags in specified namespace.
  Outputs targets that lack tags in the given namespace using the same 
  format as ds_target_list.sh.

OPTIONS:
    -c, --compartment COMP      Compartment name or OCID (default: DS_ROOT_COMP)
    -n, --namespace NS          Tag namespace to check (default: DBSec)
    -k, --tag-key KEY           Require a specific key inside the namespace
                                (e.g. ContainerStage). Without it the check is
                                namespace-level: a target counts as untagged
                                only when the namespace holds no tag at all.
    -s, --lifecycle STATE       Lifecycle state filter (default: ACTIVE)
    -o, --output FORMAT         Output format: table, csv, json (default: table)
        --input-json FILE       Read targets from local JSON (array or {data:[...]})
        --save-json FILE        Save selected target JSON payload
        --oci-config FILE       OCI config file
        --oci-profile PROFILE   OCI profile to use
    -h, --help                  Show this help

EXAMPLES:
  # Find untagged targets in default namespace
  ${SCRIPT_NAME}
  
  # Find untagged in specific namespace
  ${SCRIPT_NAME} -n "Security"
  
  # CSV output for specific compartment
  ${SCRIPT_NAME} -c "prod-compartment" -o csv

    # Run from saved target JSON (no OCI fetch)
    ${SCRIPT_NAME} --input-json ./target_selection.json -n "DBSec"

  # Find targets missing the DBSec.ContainerStage key specifically
  ${SCRIPT_NAME} -n DBSec -k ContainerStage -o csv

EXIT CODES:
  0 = Success
  1 = Input validation error 
  2 = OCI command error

EOF
    exit "$exit_code"
}

# ------------------------------------------------------------------------------
# Function: parse_args
# Purpose.: Parse command-line arguments
# Args....: $@ - All command-line arguments
# Returns.: 0 on success
# Output..: None (sets global variables)
# ------------------------------------------------------------------------------
parse_args() {
    local remaining=()

    while [[ $# -gt 0 ]]; do
        case $1 in
            -c | --compartment)
                COMPARTMENT="$2"
                shift 2
                ;;
            -n | --namespace)
                TAG_NAMESPACE="$2"
                shift 2
                ;;
            -k | --tag-key)
                TAG_KEY="$2"
                shift 2
                ;;
            -s | --lifecycle)
                STATE_FILTERS="$2"
                shift 2
                ;;
            -o | --output)
                OUTPUT_FORMAT="$2"
                shift 2
                ;;
            --input-json)
                INPUT_JSON="$2"
                shift 2
                ;;
            --save-json)
                SAVE_JSON="$2"
                shift 2
                ;;
            --oci-config)
                export OCI_CLI_CONFIG_FILE="$2"
                shift 2
                ;;
            --oci-profile)
                export OCI_CLI_PROFILE="$2"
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
}

# ------------------------------------------------------------------------------
# Function: validate_inputs
# Purpose.: Validate command-line inputs and resolve compartment OCID
# Args....: None
# Returns.: 0 on success, exits on error
# Output..: Info messages about resolved resources
# Notes...: Sets COMP_NAME, COMP_OCID
# ------------------------------------------------------------------------------
validate_inputs() {
    log_debug "Validating inputs..."

    if [[ -n "$INPUT_JSON" ]]; then
        [[ -r "$INPUT_JSON" ]] || die "Input JSON file not found: $INPUT_JSON"
        if [[ -n "$COMPARTMENT" ]]; then
            log_warn "Ignoring --compartment when --input-json is provided"
        fi
    else
        require_oci_cli

        # Resolve compartment using new pattern: explicit -c > DS_ROOT_COMP > error
        if [[ -z "$COMPARTMENT" ]]; then
            COMPARTMENT=$(resolve_compartment_for_operation "$COMPARTMENT") || die "Failed to get root compartment. Set DS_ROOT_COMP in .env or datasafe.conf (see --help for details) or use -c/--compartment"
            log_info "No compartment specified, using DS_ROOT_COMP: $COMPARTMENT"
        fi

        # Resolve compartment using helper function (accepts name or OCID)
        resolve_compartment_to_vars "$COMPARTMENT" "COMP" \
            || die "Failed to resolve compartment: $COMPARTMENT"
        log_info "Using compartment: ${COMP_NAME} (${COMP_OCID})"
    fi

    # Validate tag namespace
    if [[ -z "$TAG_NAMESPACE" ]]; then
        TAG_NAMESPACE="DBSec"
        log_info "Using default tag namespace: $TAG_NAMESPACE"
    fi

    # Validate output format
    case "$OUTPUT_FORMAT" in
        table | csv | json) ;;
        *) die "Invalid output format: $OUTPUT_FORMAT. Must be: table, csv, json" ;;
    esac

    log_info "Searching for untagged targets in namespace: $TAG_NAMESPACE"
}

# ------------------------------------------------------------------------------
# Function: collect_targets_for_analysis
# Purpose.: Collect selected targets from OCI or input JSON source
# Args....: None
# Returns.: 0 on success, exits on error
# Output..: JSON object with .data array
# ------------------------------------------------------------------------------
collect_targets_for_analysis() {
    if [[ -n "$TARGETS_JSON_CACHE" ]]; then
        printf '%s' "$TARGETS_JSON_CACHE"
        return 0
    fi

    local targets_json
    if [[ -n "$INPUT_JSON" ]]; then
        targets_json=$(ds_collect_targets_source "" "" "$STATE_FILTERS" "" "$INPUT_JSON" "$SAVE_JSON") || die "Failed to load targets from input JSON"
    else
        targets_json=$(ds_collect_targets_source "$COMP_OCID" "" "$STATE_FILTERS" "" "" "$SAVE_JSON") || die "Failed to list targets"
    fi

    TARGETS_JSON_CACHE="$targets_json"
    printf '%s' "$TARGETS_JSON_CACHE"
}

# ------------------------------------------------------------------------------
# Function: find_untagged_targets
# Purpose.: Find targets without tags in specified namespace
# Args....: None
# Returns.: 0 on success, exits on error
# Output..: Target list in specified format
# ------------------------------------------------------------------------------
find_untagged_targets() {
    if [[ -n "$INPUT_JSON" ]]; then
        log_info "Loading targets from input JSON..."
    else
        log_info "Retrieving targets from compartment..."
    fi

    local targets_json
    targets_json=$(collect_targets_for_analysis)

    local total_count
    total_count=$(echo "$targets_json" | jq '.data | length')
    log_info "Found $total_count total targets"

    # Find untagged targets - namespace-level check, or key-level with --tag-key
    local untagged_targets
    if [[ -n "$TAG_KEY" ]]; then
        untagged_targets=$(echo "$targets_json" | jq --arg ns "$TAG_NAMESPACE" --arg key "$TAG_KEY" '
            .data[] | select(
                (.["defined-tags"][$ns] | type) != "object" or
                ((.["defined-tags"][$ns][$key] // "") | tostring | length) == 0
            )')
    else
        untagged_targets=$(echo "$targets_json" | jq --arg ns "$TAG_NAMESPACE" '
            .data[] | select(
                (.["defined-tags"][$ns] | type) != "object" or
                (.["defined-tags"][$ns] | length) == 0
            )')
    fi

    local untagged_count
    untagged_count=$(echo "$untagged_targets" | jq -s 'length')

    if [[ "$untagged_count" -eq 0 ]]; then
        log_info "No untagged targets found"
        return 0
    fi

    if [[ -n "$TAG_KEY" ]]; then
        log_info "Found $untagged_count targets without ${TAG_NAMESPACE}.${TAG_KEY}"
    else
        log_info "Found $untagged_count untagged targets"
    fi

    # Output in requested format
    case "$OUTPUT_FORMAT" in
        json)
            echo "$untagged_targets" | jq -s '.'
            ;;
        csv)
            echo "ID,Name,Display Name,Lifecycle State,Compartment,Database Type,Infrastructure Type"
            echo "$untagged_targets" | jq -r '[
                .id,
                .["database-details"]["database-name"] // "N/A",
                .["display-name"],
                .["lifecycle-state"],
                .["compartment-id"] // "N/A",
                .["database-details"]["database-type"] // "N/A",
                .["database-details"]["infrastructure-type"] // "N/A"
            ] | @csv'
            ;;
        table | *)
            printf "%-60s %-25s %-15s %-15s\n" "Target ID" "Display Name" "State" "Database Type"
            printf "%-60s %-25s %-15s %-15s\n" "$(printf "%0.s-" {1..60})" "$(printf "%0.s-" {1..25})" "$(printf "%0.s-" {1..15})" "$(printf "%0.s-" {1..15})"
            echo "$untagged_targets" | jq -r '[
                .id,
                .["display-name"],
                .["lifecycle-state"], 
                .["database-details"]["database-type"] // "N/A"
            ] | @tsv' | while IFS=$'\t' read -r id name state dbtype; do
                printf "%-60s %-25s %-15s %-15s\n" "$id" "$name" "$state" "$dbtype"
            done
            ;;
    esac
}

# ------------------------------------------------------------------------------
# Function: main
# Purpose.: Main entry point for the script
# Args....: $@ - All command-line arguments
# Returns.: 0 on success, 1-2 on error
# Output..: Execution status and results
# ------------------------------------------------------------------------------
main() {
    # Initialize framework and parse arguments
    setup_error_handling
    init_config
    parse_common_opts "$@"
    parse_args "$@"

    log_info "Starting ${SCRIPT_NAME} v${SCRIPT_VERSION}"

    # Validate inputs
    validate_inputs

    # Find and display untagged targets
    find_untagged_targets

    log_info "Search completed"
}

# Run the script
main "$@"
