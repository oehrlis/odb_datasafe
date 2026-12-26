#!/usr/bin/env bash
# ------------------------------------------------------------------------------
# OraDBA - Oracle Database Infrastructure and Security, 5630 Muri, Switzerland
# ------------------------------------------------------------------------------
# Script.....: ds_target_reconcile.sh
# Author.....: Stefan Oehrli (oes) stefan.oehrli@oradba.ch
# Date.......: 2026.12.26
# Version....: v1.4.0
# Purpose....: Compare the Data Safe targets with an expected set of databases
#              (phase 1): report missing, orphaned and moved targets. Read-only.
# License....: Apache License Version 2.0
# ------------------------------------------------------------------------------

set -euo pipefail

SCRIPT_NAME="$(basename "${BASH_SOURCE[0]}")"
readonly SCRIPT_NAME

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly SCRIPT_DIR
readonly LIB_DIR="${SCRIPT_DIR}/../lib"
SCRIPT_VERSION="$(awk '/^version:/ {print $2; exit}' "${SCRIPT_DIR}/../.extension" 2> /dev/null || true)"
SCRIPT_VERSION="${SCRIPT_VERSION:-unknown}"
readonly SCRIPT_VERSION

# Defaults
: "${COMPARTMENT:=}"
: "${SELECT_ALL:=false}"
: "${EXPECTED_FILE:=}"
: "${EXPECTED_LIST:=}"
: "${NAME_FILTER:=}"
: "${IGNORE_FILE:=}"
: "${MOVE_DETECTION:=true}"
: "${PLAN_DELETE:=false}"
: "${PLAN_SCRIPT:=}"
: "${OUTPUT_FORMAT:=table}"
: "${INPUT_JSON:=}"
: "${SAVE_JSON:=}"
# shellcheck disable=SC2034 # consumed by parse_common_opts in common.sh
SHOW_USAGE_ON_EMPTY_ARGS=true

# Runtime globals
EXPECTED_JSON="[]"
IGNORE_REGEX=""
SCOPE_LABEL=""
RESULT_JSON=""

# shellcheck disable=SC1091
source "${LIB_DIR}/ds_lib.sh" || {
    echo "ERROR: Failed to load ds_lib.sh" >&2
    exit 1
}

setup_error_handling
init_config

# =============================================================================
# FUNCTIONS
# =============================================================================

# ------------------------------------------------------------------------------
# Function: usage
# Purpose.: Display script usage information
# Args....: None
# Returns.: 0 (exits script)
# Output..: Usage text to stdout
# ------------------------------------------------------------------------------
usage() {
    cat << EOF
Usage: ${SCRIPT_NAME} [OPTIONS]

Description:
    Compare the registered Data Safe targets with an expected set of database
    names that you supply. Read-only: nothing is registered, moved or deleted.

    Findings:
      missing   expected name, no registered target
      orphaned  registered target, name not in the expected set
      moved     expected name registered, but not in the expected compartment
                (only for expected lines that carry a compartment OCID)

    Names are compared case-insensitively against the target display name.
    Targets in lifecycle state DELETED or DELETING count as not registered.

    What the report can and cannot say:
      The result covers the targets this OCI identity can read in the scope.
      OCI hides compartments the identity has no right to read - it does not
      list them as an error. A name reported as missing may therefore be
      registered in a compartment you cannot see. The report states the scope
      and says so; an OCI error (for example NotAuthorizedOrNotFound) stops the
      run with exit 2 and no report. Zero visible targets is flagged as
      suspicious, never printed as a clean result.

    Data Guard: put only the primary into the expected set.

Options:
  Common:
    -h, --help                  Show this help message
    -V, --version               Show version
    -v, --verbose               Enable verbose output
    -d, --debug                 Enable debug output
    -q, --quiet                 Quiet mode
        --log-file FILE         Log to file
        --no-color              Disable colored output

  OCI:
        --oci-profile PROFILE   OCI CLI profile (default: ${OCI_CLI_PROFILE:-DEFAULT})
        --oci-region REGION     OCI region
        --oci-config FILE       OCI config file

  Scope:
    -c, --compartment COMP      Compartment OCID or name, subtree included
        --compartment-id OCID   Alias for --compartment
    -A, --all                   DS_ROOT_COMP

  Expected set (exactly one):
        --expected-file FILE    One name per line, '#' starts a comment, '-' reads
                                stdin. Optional second column: compartment OCID
                                the target is expected in (enables 'moved').
        --expected-list LIST    Comma-separated names, e.g. "DB01,DB02"

  Selection:
    -r, --filter REGEX          Only names matching the regex (expected and registered)
        --ignore-file FILE      Names to leave out of the result, one pattern per
                                line, wildcards * and ?, '#' comments
        --no-move-detection     Do not report moved targets

  Output:
    -o, --output FORMAT         table, csv or json (default: ${OUTPUT_FORMAT})
        --plan-delete           Add the delete plan for orphaned targets to the report
        --plan-script FILE      Write the delete plan as a script (every command
                                carries --dry-run; review before you edit it)
        --input-json FILE       Read registered targets from a local JSON snapshot
        --save-json FILE        Save the registered-target payload

Examples:
  ${SCRIPT_NAME} -c ocid1.compartment.oc1..prod --expected-file databases.txt
  ${SCRIPT_NAME} -A --expected-list "PRODDB01,PRODDB02" -o csv
  cat databases.txt | ${SCRIPT_NAME} -A --expected-file - --ignore-file ignore.txt
  ${SCRIPT_NAME} -A --expected-file databases.txt --plan-delete --plan-script orphans.sh

Exit Codes:
  0 = Report completed (findings are not an error)
  1 = Input validation error
  2 = OCI error - no report, the result would be incomplete

EOF
    exit 0
}

# ------------------------------------------------------------------------------
# Function: parse_args
# Purpose.: Parse command-line arguments
# Args....: $@ - All command-line arguments
# Returns.: 0 on success, exits on error
# Output..: Sets global variables
# ------------------------------------------------------------------------------
parse_args() {
    parse_common_opts "$@"

    local -a remaining=()
    set -- "${ARGS[@]-}"

    while [[ $# -gt 0 ]]; do
        case "$1" in
            -c | --compartment | --compartment-id)
                need_val "$1" "${2:-}"
                COMPARTMENT="$2"
                shift 2
                ;;
            -A | --all)
                SELECT_ALL=true
                shift
                ;;
            --expected-file)
                [[ $# -ge 2 && -n "${2:-}" ]] || die "Option $1 requires a value"
                EXPECTED_FILE="$2"
                shift 2
                ;;
            --expected-list)
                need_val "$1" "${2:-}"
                EXPECTED_LIST="$2"
                shift 2
                ;;
            -r | --filter)
                need_val "$1" "${2:-}"
                NAME_FILTER="$2"
                shift 2
                ;;
            --ignore-file)
                need_val "$1" "${2:-}"
                IGNORE_FILE="$2"
                shift 2
                ;;
            --no-move-detection)
                MOVE_DETECTION=false
                shift
                ;;
            -o | --output)
                need_val "$1" "${2:-}"
                OUTPUT_FORMAT="$2"
                shift 2
                ;;
            --plan-delete)
                PLAN_DELETE=true
                shift
                ;;
            --plan-script)
                need_val "$1" "${2:-}"
                PLAN_SCRIPT="$2"
                shift 2
                ;;
            --input-json)
                need_val "$1" "${2:-}"
                INPUT_JSON="$2"
                shift 2
                ;;
            --save-json)
                need_val "$1" "${2:-}"
                SAVE_JSON="$2"
                shift 2
                ;;
            --oci-profile)
                need_val "$1" "${2:-}"
                export OCI_CLI_PROFILE="$2"
                shift 2
                ;;
            --oci-region)
                need_val "$1" "${2:-}"
                export OCI_CLI_REGION="$2"
                shift 2
                ;;
            --oci-config)
                need_val "$1" "${2:-}"
                export OCI_CLI_CONFIG_FILE="$2"
                shift 2
                ;;
            -*)
                die "Unknown option: $1 (use --help for usage)"
                ;;
            *)
                remaining+=("$1")
                shift
                ;;
        esac
    done

    [[ ${#remaining[@]} -gt 0 ]] && die "Unexpected positional argument: ${remaining[0]} (use --expected-file or --expected-list)"
    return 0
}

# ------------------------------------------------------------------------------
# Function: glob_to_regex
# Purpose.: Turn a name pattern with * and ? into an anchored regex
# Args....: $1 - pattern
# Returns.: 0
# Output..: Regex on stdout (anchored, regex metacharacters escaped)
# ------------------------------------------------------------------------------
glob_to_regex() {
    local pat="$1" out="" ch i
    for ((i = 0; i < ${#pat}; i++)); do
        ch="${pat:i:1}"
        case "$ch" in
            '*') out+='.*' ;;
            '?') out+='.' ;;
            '.' | '+' | '(' | ')' | '[' | ']' | '{' | '}' | '^' | '$' | '|' | '\') out+="\\${ch}" ;;
            *) out+="$ch" ;;
        esac
    done
    printf '^%s$' "$out"
}

# ------------------------------------------------------------------------------
# Function: load_expected
# Purpose.: Read the expected set into EXPECTED_JSON
# Args....: None
# Returns.: 0 on success, exits on error
# Output..: Sets EXPECTED_JSON: [{name, compartment}] (name upper-cased)
# ------------------------------------------------------------------------------
load_expected() {
    local raw="" line name comp rest
    if [[ -n "$EXPECTED_FILE" ]]; then
        if [[ "$EXPECTED_FILE" == "-" ]]; then
            raw="$(cat)"
        else
            [[ -r "$EXPECTED_FILE" ]] || die "Expected file not found or not readable: $EXPECTED_FILE"
            raw="$(cat "$EXPECTED_FILE")"
        fi
    else
        raw="${EXPECTED_LIST//,/$'\n'}"
    fi

    local -a rows=()
    while IFS= read -r line || [[ -n "$line" ]]; do
        line="${line%%#*}"
        # shellcheck disable=SC2086 # intentional word splitting on whitespace
        set -- $line
        [[ $# -eq 0 ]] && continue
        name="$1"
        comp="${2:-}"
        rest="${3:-}"
        [[ -z "$rest" ]] || die "Expected set: too many columns in line: $line (name [compartment-ocid])"
        if [[ -n "$comp" ]] && ! is_ocid "$comp"; then
            die "Expected set: second column must be a compartment OCID, got: $comp (line: $line)"
        fi
        rows+=("$(jq -cn --arg n "$name" --arg c "$comp" '{name: ($n | ascii_upcase), compartment: $c}')")
    done <<< "$raw"

    [[ ${#rows[@]} -gt 0 ]] || die "Expected set is empty - an empty set would report every target as orphaned"
    EXPECTED_JSON="$(printf '%s\n' "${rows[@]}" | jq -s 'unique_by(.name)')"
}

# ------------------------------------------------------------------------------
# Function: load_ignore
# Purpose.: Read the ignore file into IGNORE_REGEX (alternation, case-insensitive)
# Args....: None
# Returns.: 0
# Output..: Sets IGNORE_REGEX (empty = nothing ignored)
# ------------------------------------------------------------------------------
load_ignore() {
    [[ -n "$IGNORE_FILE" ]] || return 0
    [[ -r "$IGNORE_FILE" ]] || die "Ignore file not found or not readable: $IGNORE_FILE"

    local line pat
    local -a parts=()
    while IFS= read -r line || [[ -n "$line" ]]; do
        line="${line%%#*}"
        pat="$(printf '%s' "$line" | tr -d '[:space:]')"
        [[ -z "$pat" ]] && continue
        parts+=("$(glob_to_regex "$pat")")
    done < "$IGNORE_FILE"

    if [[ ${#parts[@]} -gt 0 ]]; then
        local IFS='|'
        IGNORE_REGEX="${parts[*]}"
    fi
}

# ------------------------------------------------------------------------------
# Function: validate_inputs
# Purpose.: Validate arguments and resolve the scope
# Args....: None
# Returns.: 0 on success, exits on error
# Output..: Sets COMPARTMENT, SCOPE_LABEL
# ------------------------------------------------------------------------------
validate_inputs() {
    case "$OUTPUT_FORMAT" in
        table | csv | json) ;;
        *) die "Invalid output format: $OUTPUT_FORMAT. Must be: table, csv, json" ;;
    esac

    if [[ -n "$EXPECTED_FILE" && -n "$EXPECTED_LIST" ]]; then
        die "--expected-file and --expected-list are mutually exclusive"
    fi
    if [[ -z "$EXPECTED_FILE" && -z "$EXPECTED_LIST" ]]; then
        die "An expected set is required: --expected-file FILE or --expected-list LIST (use --help)"
    fi
    if [[ "$EXPECTED_FILE" == "-" && "$IGNORE_FILE" == "-" ]]; then
        die "Only one of --expected-file and --ignore-file can read stdin"
    fi

    ds_validate_target_filter_regex "$NAME_FILTER" || die "Invalid --filter regex: $NAME_FILTER"

    if [[ -n "$INPUT_JSON" ]]; then
        [[ -r "$INPUT_JSON" ]] || die "JSON snapshot not found or not readable: $INPUT_JSON"
        [[ -z "$COMPARTMENT" && "$SELECT_ALL" != "true" ]] || log_warn "Ignoring scope options with --input-json"
        SCOPE_LABEL="snapshot ${INPUT_JSON} (scope and completeness of the snapshot unknown)"
        return 0
    fi

    require_oci_cli
    COMPARTMENT=$(ds_resolve_all_targets_scope "$SELECT_ALL" "$COMPARTMENT" "") || exit 1
    if [[ -z "$COMPARTMENT" ]]; then
        COMPARTMENT=$(resolve_compartment_for_operation "") \
            || die "Specify --compartment, -A/--all, set DS_ROOT_COMP, or use --input-json"
        log_info "No compartment specified, using DS_ROOT_COMP: $COMPARTMENT"
    fi
    SCOPE_LABEL="compartment ${COMPARTMENT} including subtree"
}

# ------------------------------------------------------------------------------
# Function: compare_sets
# Purpose.: Compute missing / orphaned / moved / not-active into RESULT_JSON
# Args....: $1 - targets JSON ({data:[...]})
# Returns.: 0 on success, 1 on jq error
# Output..: Sets RESULT_JSON
# ------------------------------------------------------------------------------
compare_sets() {
    local targets_json="$1"

    RESULT_JSON="$(jq -c \
        --argjson expected "$EXPECTED_JSON" \
        --arg filter "$NAME_FILTER" \
        --arg ignore "$IGNORE_REGEX" \
        --arg moves "$MOVE_DETECTION" '
        def selected($n):
            ($filter == "" or ($n | test($filter; "i")))
            and ($ignore == "" or (($n | test($ignore; "i")) | not));
        # registered = everything not on its way out
        [ .data[]
          | select((."lifecycle-state" // "") as $s | ($s != "DELETED" and $s != "DELETING"))
          | { id, name: (."display-name" // ""), state: (."lifecycle-state" // ""),
              compartment: (."compartment-id" // "") }
          | .key = (.name | ascii_upcase) ] as $reg
        | ($expected | map(select(selected(.name)))) as $exp
        | ($exp | map(.name)) as $exp_names
        | ($reg | map(.key)) as $reg_names
        | {
            expected_count: ($exp | length),
            registered_count: ($reg | length),
            missing: [ $exp[] | select(.name as $n | ($reg_names | index($n)) == null) | {name} ],
            orphaned: [ $reg[] | select(selected(.name)) | select(.key as $k | ($exp_names | index($k)) == null)
                        | {name, id, state, compartment} ],
            moved: (if $moves != "true" then [] else
                      [ $exp[] | select(.compartment != "") | . as $e
                        | ($reg | map(select(.key == $e.name))) as $hits
                        | select(($hits | length) > 0 and ($hits | all(.compartment != $e.compartment)))
                        | {name: $e.name, expected_compartment: $e.compartment,
                           registered_compartment: ($hits | map(.compartment) | join(","))} ]
                    end),
            not_active: [ $reg[] | select(.key as $k | ($exp_names | index($k)) != null)
                          | select(.state != "ACTIVE") | {name, state, id} ],
            duplicates: [ $reg | group_by(.key)[] | select(length > 1) | {name: .[0].name, count: length,
                          compartments: (map(.compartment) | join(","))} ]
          }' <<< "$targets_json")" || return 1
}

# ------------------------------------------------------------------------------
# Function: render_table
# Purpose.: Print the human-readable report
# Args....: None
# Returns.: 0
# Output..: Report on stdout
# ------------------------------------------------------------------------------
render_table() {
    local n_exp n_reg n_miss n_orph n_moved
    n_exp=$(jq '.expected_count' <<< "$RESULT_JSON")
    n_reg=$(jq '.registered_count' <<< "$RESULT_JSON")
    n_miss=$(jq '.missing | length' <<< "$RESULT_JSON")
    n_orph=$(jq '.orphaned | length' <<< "$RESULT_JSON")
    n_moved=$(jq '.moved | length' <<< "$RESULT_JSON")

    echo "Data Safe target reconcile (read-only, phase 1)"
    echo "Scope.....: ${SCOPE_LABEL}"
    echo "Expected..: ${n_exp} names"
    echo "Registered: ${n_reg} targets visible to this identity"
    echo "Missing...: ${n_miss}"
    echo "Orphaned..: ${n_orph}"
    if [[ "$MOVE_DETECTION" == "true" ]]; then
        echo "Moved.....: ${n_moved}"
    else
        echo "Moved.....: not checked (--no-move-detection)"
    fi
    echo
    echo "NOTE: Only targets this identity can read are compared. A compartment without read"
    echo "      permission is not listed as an error by OCI - a 'missing' name may be registered"
    echo "      there. Check the policy before you act on this list."
    if [[ "$n_reg" -eq 0 ]]; then
        echo
        echo "WARNING: no registered target is visible in this scope. Either nothing is registered"
        echo "         or this identity has no read permission. Do not treat this as a complete result."
    fi

    echo
    echo "Missing (expected, not registered): ${n_miss}"
    jq -r '.missing[] | "  " + .name' <<< "$RESULT_JSON"
    echo
    echo "Orphaned (registered, not expected): ${n_orph}"
    jq -r '.orphaned[] | "  " + .name + "  [" + .state + "]  " + .id' <<< "$RESULT_JSON"
    if [[ "$MOVE_DETECTION" == "true" ]]; then
        echo
        echo "Moved (registered outside the expected compartment): ${n_moved}"
        jq -r '.moved[] | "  " + .name + "  expected " + .expected_compartment + "  found " + .registered_compartment' \
            <<< "$RESULT_JSON"
    fi

    if [[ "$(jq '.not_active | length' <<< "$RESULT_JSON")" -gt 0 ]]; then
        echo
        echo "Expected and registered, but not ACTIVE:"
        jq -r '.not_active[] | "  " + .name + "  [" + .state + "]"' <<< "$RESULT_JSON"
    fi
    if [[ "$(jq '.duplicates | length' <<< "$RESULT_JSON")" -gt 0 ]]; then
        echo
        echo "Registered more than once under the same name:"
        jq -r '.duplicates[] | "  " + .name + "  x" + (.count | tostring) + "  " + .compartments' <<< "$RESULT_JSON"
    fi

    if [[ "$PLAN_DELETE" == "true" ]]; then
        echo
        echo "Delete plan for orphaned targets (not executed; nothing is deleted by this script):"
        render_plan | sed 's/^/  /'
    fi
}

# ------------------------------------------------------------------------------
# Function: render_plan
# Purpose.: One ds_target_delete.sh command per orphaned target (always --dry-run)
# Args....: None
# Returns.: 0
# Output..: Commands on stdout
# ------------------------------------------------------------------------------
render_plan() {
    local id name comp
    while IFS=$'\t' read -r id name comp; do
        [[ -z "$id" ]] && continue
        printf '# %s\n' "$name"
        printf 'ds_target_delete.sh --dry-run -T %s -c %s\n' "$id" "$comp"
    done < <(jq -r '.orphaned[] | [.id, (.name | gsub("[\t\r\n]"; " ")), .compartment] | @tsv' <<< "$RESULT_JSON")
}

# ------------------------------------------------------------------------------
# Function: write_plan_script
# Purpose.: Write the delete plan to PLAN_SCRIPT
# Args....: None
# Returns.: 0 on success, exits on error
# Output..: Log message
# ------------------------------------------------------------------------------
write_plan_script() {
    [[ -n "$PLAN_SCRIPT" ]] || return 0
    {
        echo '#!/usr/bin/env bash'
        echo "# Delete plan for orphaned Data Safe targets - generated by ${SCRIPT_NAME} v${SCRIPT_VERSION}"
        echo "# Scope: ${SCOPE_LABEL}"
        echo '# Every command carries --dry-run. Review each target, then remove --dry-run by hand.'
        echo 'set -euo pipefail'
        render_plan
    } > "$PLAN_SCRIPT" || die "Cannot write plan script: $PLAN_SCRIPT"
    log_info "Plan script written to: $PLAN_SCRIPT ($(jq '.orphaned | length' <<< "$RESULT_JSON") orphaned targets)"
}

# ------------------------------------------------------------------------------
# Function: render_output
# Purpose.: Print the result in the requested format
# Args....: None
# Returns.: 0
# Output..: Report on stdout
# ------------------------------------------------------------------------------
render_output() {
    case "$OUTPUT_FORMAT" in
        json)
            jq --arg scope "$SCOPE_LABEL" '. + {scope: $scope,
                note: "only targets readable by this identity are compared"}' <<< "$RESULT_JSON"
            ;;
        csv)
            echo "finding,name,state,id,compartment,detail"
            jq -r '
                (.missing[] | ["missing", .name, "", "", "", ""]),
                (.orphaned[] | ["orphaned", .name, .state, .id, .compartment, ""]),
                (.moved[] | ["moved", .name, "", "", .registered_compartment, .expected_compartment])
                | @csv' <<< "$RESULT_JSON"
            ;;
        *)
            render_table
            ;;
    esac
}

# ------------------------------------------------------------------------------
# Function: main
# Purpose.: Main entry point
# Args....: $@ - All command-line arguments
# Returns.: 0 on success
# Output..: Report on stdout
# ------------------------------------------------------------------------------
main() {
    parse_args "$@"
    log_info "Starting ${SCRIPT_NAME} v${SCRIPT_VERSION}"
    validate_inputs
    load_expected
    load_ignore

    local targets_json
    if [[ -n "$INPUT_JSON" ]]; then
        targets_json=$(ds_collect_targets_source "" "" "" "" "$INPUT_JSON" "$SAVE_JSON") \
            || die "Failed to load targets from $INPUT_JSON" 2
    else
        # No lifecycle filter: a FAILED or NEEDS_ATTENTION target is still registered
        targets_json=$(ds_collect_targets_source "$COMPARTMENT" "" "" "" "" "$SAVE_JSON") \
            || die "Failed to list targets for ${SCOPE_LABEL} - no report, the result would be incomplete" 2
    fi

    compare_sets "$targets_json" || die "Failed to compare the target sets" 2
    write_plan_script
    render_output
    log_info "${SCRIPT_NAME} completed (read-only)"
}

main "$@"
