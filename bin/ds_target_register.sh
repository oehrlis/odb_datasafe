#!/usr/bin/env bash
# ------------------------------------------------------------------------------
# OraDBA - Oracle Database Infrastructure and Security, 5630 Muri, Switzerland
# ------------------------------------------------------------------------------
# Script.....: ds_target_register.sh
# Author.....: Stefan Oehrli (oes) stefan.oehrli@oradba.ch
# Date.......: 2026.03.02
# Version....: v1.4.0
# Purpose....: Register a database as Oracle Data Safe target
# License....: Apache License Version 2.0
# ------------------------------------------------------------------------------

# Purpose:
#   Register a single database (PDB or CDB$ROOT) as a Data Safe target without
#   requiring SSH access. Uses OCI CLI to create target with JSON payload.
#   Target types: exacc (default, ExaCC VM cluster), compute (installed DB on
#   an OCI Compute instance), onprem (installed DB on premises). All types
#   connect through an on-premises connector.
#
# Usage:
#   ds_target_register.sh --host <host> --sid <sid> --pdb <pdb> [options]
#   ds_target_register.sh --host <host> --sid <sid> --root [options]
#   ds_target_register.sh --type compute --instance-id <ocid> --host-ip <ip> \
#       --sid <sid> --pdb <pdb> --connector <conn> [options]
#   ds_target_register.sh --type onprem --host-ip <ip> \
#       --sid <sid> --root --connector <conn> [options]
#
# Options:
#   --type TYPE                 exacc (default) | compute | onprem
#   --instance-id OCID          Compute instance OCID (--type compute)
#   --host-ip IP[,IP...]        DB host IP address(es) (--type compute|onprem)
#   -H, --host HOST             Database host (exacc: DB node lookup;
#                               compute/onprem: name for display/tags only)
#   --sid SID                   Database SID (required)
#   --pdb PDB                   PDB name (required unless --root)
#   --root                      Register CDB$ROOT instead of PDB
#   -c, --compartment COMP      Target compartment (required)
#   --connector CONN            On-premises connector name or OCID (required)
#   --port PORT                 Listener port (default: 1521)
#   --service SERVICE           Service name (default: auto-derived)
#   --ds-user USER              Data Safe user (default: DS_ADMIN)
#   --ds-secret VALUE           Data Safe secret (required)
#   --secret-file FILE          Base64 secret file (optional)
#   -N, --display-name NAME     Display name (default: auto-generated)
#   --description DESC          Description
#   --cluster CLUSTER           VM Cluster name or OCID (optional)
#   --check                     Only check if target exists
#   -n, --dry-run               Show plan without registering
#   -h, --help                  Show help
#
# Exit Codes:
#   0 = Success
#   1 = Input validation error
#   2 = Registration error
# ------------------------------------------------------------------------------

# Bootstrap - locate library files (must be before version check)
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LIB_DIR="${SCRIPT_DIR}/../lib"

# Script identification
SCRIPT_NAME="ds_target_register"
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
HOST=""
SID=""
PDB=""
RUN_ROOT=false
COMPARTMENT=""
CONNECTOR=""
CONNECTOR_COMPARTMENT=""
LISTENER_PORT="1521"
SERVICE_NAME=""
DS_USER="DS_ADMIN"
DS_SECRET="${DATASAFE_SECRET:-}"
DATASAFE_SECRET_FILE="${DATASAFE_SECRET_FILE:-}"
COMMON_USER_PREFIX="${COMMON_USER_PREFIX:-C##}"
DISPLAY_NAME=""
DESCRIPTION=""
CLUSTER=""
CHECK_ONLY=false
REGISTER_TYPE="exacc" # exacc | compute | onprem
INSTANCE_ID=""        # --type compute: OCID of the compute instance
HOST_IP=""            # --type compute|onprem: comma-separated IP address(es)
WAIT_STATE=""         # State to poll for after submit; empty = return immediately after API call

# Tag configuration (same defaults as ds_target_update_tags.sh)
TAG_NAMESPACE="${TAG_NAMESPACE:-DBSec}"
ENVIRONMENT_TAG="${ENVIRONMENT_TAG:-Environment}"
CONTAINER_STAGE_TAG="${CONTAINER_STAGE_TAG:-ContainerStage}"
CONTAINER_TYPE_TAG="${CONTAINER_TYPE_TAG:-ContainerType}"
CLASSIFICATION_TAG="${CLASSIFICATION_TAG:-Classification}"
# Regex applied to compartment name; capture group 1 is the environment value.
# Set DS_ENV_COMP_REGEX in datasafe.conf for your compartment naming convention.
ENV_COMP_REGEX="${ENV_COMP_REGEX:-${DS_ENV_COMP_REGEX:-}}"
CONTAINER_STAGE_VALUE="" # Explicit override; default: auto-derive as {type}-{env}
CLASSIFICATION_VALUE=""  # Explicit override; default: undef
NO_TAGS=false            # Set true via --no-tags to skip all tag setting

# Derived tag values — populated by derive_tag_values() after validate_inputs()
_TAG_ENV=""
_TAG_TYPE=""
_TAG_STAGE=""
_TAG_CLASS=""

# shellcheck disable=SC2034 # consumed by parse_common_opts in common.sh
SHOW_USAGE_ON_EMPTY_ARGS=true

# Runtime
COMP_OCID=""
CONNECTOR_OCID=""
CLUSTER_OCID=""
PLUGGABLE_DB_OCID=""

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
    Register a database (PDB or CDB\$ROOT) as an Oracle Data Safe target.
    All target types connect through a Data Safe on-premises connector.

TARGET TYPE:
        --type TYPE                     exacc (default) | compute | onprem
          exacc                         ExaCC VM cluster database (DATABASE_CLOUD_SERVICE,
                                        CLOUD_AT_CUSTOMER). -H/--cluster are resolved via
                                        OCI DB nodes / VM clusters. Existing behaviour.
          compute                       Installed database on an OCI Compute instance
                                        (INSTALLED_DATABASE, ORACLE_CLOUD). Requires
                                        --instance-id, --host-ip and a connector.
          onprem                        Installed database on premises (INSTALLED_DATABASE,
                                        ON_PREMISES). Requires --host-ip and a connector.
        --instance-id OCID              Compute instance OCID (ocid1.instance...), compute only
        --host-ip IP[,IP...]            Database host IP address(es) or FQDN(s), compute/onprem.
                                        Comma-separated list becomes ipAddresses[].

    For compute/onprem -H/--host is a plain name for display name and tags only
    (no DB node lookup); --cluster is ignored. The compartment is not derived
    from the host: use -c, else DS_REGISTER_COMPARTMENT, then DS_ROOT_COMP.

SCOPE (choose one):
    --pdb PDB                           Register a specific PDB
    --root                              Register CDB\$ROOT (named CDBROOT)

REQUIRED OPTIONS:
    -H, --host HOST                     Database host name (exacc: required with --cluster as
                                        alternative; compute/onprem: optional display name part)
        --cluster CLUSTER               VM Cluster name or OCID (exacc only)
                                        exacc: required with --host as alternative
        --sid SID                       Database SID
    -c, --compartment COMP              Target compartment (name or OCID)
                                        Default: resource compartment from --host/--cluster,
                                        then DS_REGISTER_COMPARTMENT or DS_ROOT_COMP
        --connector CONN                On-premises connector (name or OCID)
                                        Default: ONPREM_CONNECTOR(_OCID) or random from
                                        ONPREM_CONNECTOR_LIST / DS_ONPREM_CONNECTOR_LIST
    -P, --ds-secret VALUE               Data Safe secret (plain or base64)
        --secret-file FILE              Base64 secret file (optional)

SECRET FILE SUPPORT:
    - Uses DATASAFE_SECRET_FILE if set
    - Otherwise looks for <ds-user>_pwd.b64 in ORADBA_ETC or $ODB_DATASAFE_BASE/etc

CONNECTION:
        --port PORT                     Listener port (default: 1521)
        --service SERVICE               Service name (default: auto-derived from SERVICE_TEMPLATE /
                                        ROOT_SERVICE_TEMPLATE, as ds_target_update_service.sh)
        --ds-user USER                  Data Safe user (default: DS_ADMIN)
        --connector-compartment COMP    Compartment to search for connector (default: same as -c)

METADATA:
    -N, --display-name NAME             Display name (default exacc: <cluster|host>_<sid>_<pdb|CDBROOT>,
                                        compute/onprem: <host>_<sid>_<pdb|CDBROOT>, where <host> is
                                        the -H short name (domain stripped, "_" replaced by "-"),
                                        or the local short hostname when -H is not given)
        --description DESC              Free text description

MODES:
        --check                         Only check if target already exists
    -n, --dry-run                       Show registration plan without executing; the
                                        payload (password masked) is printed to stdout
        --wait-state STATE              Poll until target reaches STATE after submit
                                        (e.g. ACTIVE, NEEDS_ATTENTION). Default: return
                                        immediately after submit (background registration)
    -h, --help                          Show this help

TAGS:
        --no-tags                       Skip setting defined tags on the target
        --env-regex PATTERN             Regex for Environment derivation from compartment name.
                                        Capture group 1 is the environment value (e.g. "prod").
                                        Can also be set via DS_ENV_COMP_REGEX in datasafe.conf.
                                        Example: '^cmp-.*-([^-]+)-projects\$'
        --stage VALUE                   Explicit ContainerStage value (overrides auto-derive).
                                        Default: auto-derive as {type}-{env} (e.g. "pdb-prod").
        --class VALUE                   Explicit Classification value (default: undef).

TAG DERIVATION:
    - Environment  : capture group 1 of ENV_COMP_REGEX / DS_ENV_COMP_REGEX applied to
                     compartment name; "undef" when regex is unset or compartment doesn't match.
    - ContainerType: "cdbroot" when target name ends in _CDBROOT, otherwise "pdb".
    - ContainerStage: "{type}-{env}" (e.g. "pdb-prod"); "undef" when Environment is "undef".
                     Override with --stage VALUE.
    - Classification: "undef" by default; set with --class VALUE.

EXAMPLES:
    # Register a PDB — return immediately, let OCI activate in background
    ds_target_register.sh -H db01 --sid cdb01 --pdb APP1PDB \\
    -c prod-compartment --connector my-connector --ds-secret <secret>

    # Register and wait until target becomes ACTIVE
    ds_target_register.sh -H db01 --sid cdb01 --pdb APP1PDB \\
    -c prod-compartment --connector my-connector --ds-secret <secret> \\
    --wait-state ACTIVE

    # Register CDB\$ROOT
    ds_target_register.sh -H db01 --sid cdb01 --root \\
    -c prod-compartment --connector my-connector --ds-secret <secret>

    # Check if target exists
    ds_target_register.sh -H db01 --sid cdb01 --pdb APP1PDB \\
    -c prod-compartment --connector my-connector --check

    # Register with inline environment regex (tags auto-derived)
    ds_target_register.sh -H db01 --sid cdb01 --pdb APP1PDB \\
    -c prod-compartment --connector my-connector --ds-secret <secret> \\
    --env-regex '^cmp-.*-([^-]+)-projects\$'

    # Register without tags
    ds_target_register.sh -H db01 --sid cdb01 --pdb APP1PDB \\
    -c prod-compartment --connector my-connector --ds-secret <secret> \\
    --no-tags

    # Register a PDB on an OCI Compute instance (connector on the same VM)
    ds_target_register.sh --type compute -H demovm --sid CDB19 --pdb PDB1 \\
    --instance-id ocid1.instance.oc1... --host-ip 10.0.1.10 \\
    -c demo-compartment --connector demo-connector --secret-file DS_ADMIN_pwd.b64

    # Register CDB\$ROOT of an on-premises database
    ds_target_register.sh --type onprem -H dbhost01 --sid CDB01 --root \\
    --host-ip 192.168.1.20 -c onprem-compartment --connector dc-connector \\
    --secret-file C##DS_ADMIN_pwd.b64

EXIT CODES:
    0 = Success
    1 = Input validation error
    2 = Registration error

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
            -H | --host)
                HOST="$2"
                shift 2
                ;;
            --type)
                need_val "$1" "${2:-}"
                REGISTER_TYPE="${2,,}"
                shift 2
                ;;
            --instance-id)
                need_val "$1" "${2:-}"
                INSTANCE_ID="$2"
                shift 2
                ;;
            --host-ip)
                need_val "$1" "${2:-}"
                HOST_IP="$2"
                shift 2
                ;;
            --sid)
                SID="$2"
                shift 2
                ;;
            --pdb)
                PDB="$2"
                shift 2
                ;;
            --root)
                RUN_ROOT=true
                shift
                ;;
            -c | --compartment)
                COMPARTMENT="$2"
                shift 2
                ;;
            --connector)
                CONNECTOR="$2"
                shift 2
                ;;
            --connector-compartment)
                CONNECTOR_COMPARTMENT="$2"
                shift 2
                ;;
            --port)
                LISTENER_PORT="$2"
                shift 2
                ;;
            --service)
                SERVICE_NAME="$2"
                shift 2
                ;;
            --ds-user)
                DS_USER="$2"
                shift 2
                ;;
            -P | --ds-secret)
                DS_SECRET="$2"
                log_warn "DEPRECATED: --ds-secret/-P passes the secret on the command line (visible in ps/shell history). Use --secret-file <path> instead."
                shift 2
                ;;
            --secret-file)
                DATASAFE_SECRET_FILE="$2"
                shift 2
                ;;
            -N | --display-name)
                DISPLAY_NAME="$2"
                shift 2
                ;;
            --description)
                DESCRIPTION="$2"
                shift 2
                ;;
            --cluster)
                CLUSTER="$2"
                shift 2
                ;;
            --check)
                CHECK_ONLY=true
                shift
                ;;
            --wait-state)
                need_val "$1" "${2:-}"
                WAIT_STATE="${2^^}"
                shift 2
                ;;
            -n | --dry-run)
                DRY_RUN=true
                shift
                ;;
            --no-tags)
                NO_TAGS=true
                shift
                ;;
            --env-regex)
                need_val "$1" "${2:-}"
                ENV_COMP_REGEX="$2"
                shift 2
                ;;
            --stage)
                need_val "$1" "${2:-}"
                CONTAINER_STAGE_VALUE="$2"
                shift 2
                ;;
            --class)
                need_val "$1" "${2:-}"
                CLASSIFICATION_VALUE="$2"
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
# Function: trim_whitespace
# Purpose.: Trim leading/trailing whitespace from a string
# Args....: $1 - input string
# Returns.: 0
# Output..: trimmed string
# ------------------------------------------------------------------------------
trim_whitespace() {
    local value="$1"
    value="${value#"${value%%[![:space:]]*}"}"
    value="${value%"${value##*[![:space:]]}"}"
    printf '%s' "$value"
}

# ------------------------------------------------------------------------------
# Function: collect_search_compartment_ocids
# Purpose.: Build candidate compartment OCID list for OCI resource discovery
# Args....: None (uses COMP_OCID/COMPARTMENT/DS_REGISTER_COMPARTMENT/DS_ROOT_COMP)
# Returns.: 0
# Output..: newline-separated compartment OCIDs
# ------------------------------------------------------------------------------
collect_search_compartment_ocids() {
    local scopes=""
    local candidate
    local resolved

    for candidate in "${COMP_OCID:-}" "${COMPARTMENT:-}" "${DS_REGISTER_COMPARTMENT:-}" "${DS_ROOT_COMP:-}"; do
        [[ -z "$candidate" ]] && continue
        if is_ocid "$candidate"; then
            resolved="$candidate"
        else
            resolved=$(oci_resolve_compartment_ocid "$candidate" 2> /dev/null || true)
        fi
        [[ -z "$resolved" ]] && continue
        if ! grep -Fqx "$resolved" <<< "$scopes"; then
            scopes+="${resolved}"$'\n'
        fi
    done

    if [[ -z "$scopes" ]]; then
        resolved=$(get_root_compartment_ocid 2> /dev/null || true)
        if [[ -n "$resolved" ]]; then
            scopes+="${resolved}"$'\n'
        fi
    fi

    printf '%s' "$scopes"
}

# ------------------------------------------------------------------------------
# Function: resolve_default_connector
# Purpose.: Resolve default connector when --connector is not provided
# Args....: None
# Returns.: 0 on success, 1 on failure
# Output..: connector name/OCID on stdout
# Notes...: Precedence: ONPREM_CONNECTOR_OCID -> ONPREM_CONNECTOR ->
#           ONPREM_CONNECTOR_LIST/DS_ONPREM_CONNECTOR_LIST (random pick)
# ------------------------------------------------------------------------------
resolve_default_connector() {
    if [[ -n "${ONPREM_CONNECTOR_OCID:-}" ]]; then
        printf '%s' "${ONPREM_CONNECTOR_OCID}"
        return 0
    fi

    if [[ -n "${ONPREM_CONNECTOR:-}" ]]; then
        printf '%s' "${ONPREM_CONNECTOR}"
        return 0
    fi

    local connector_list="${ONPREM_CONNECTOR_LIST:-${DS_ONPREM_CONNECTOR_LIST:-}}"
    if [[ -z "$connector_list" ]]; then
        return 1
    fi

    local -a raw_connectors=()
    local -a connectors=()
    local raw_connector

    IFS=',' read -r -a raw_connectors <<< "$connector_list"
    for raw_connector in "${raw_connectors[@]}"; do
        local connector_value
        connector_value="$(trim_whitespace "$raw_connector")"
        [[ -n "$connector_value" ]] && connectors+=("$connector_value")
    done

    if [[ ${#connectors[@]} -eq 0 ]]; then
        return 1
    fi

    local selected_index=$((RANDOM % ${#connectors[@]}))
    log_debug "Selecting connector randomly from configured list (${#connectors[@]} entries)"
    printf '%s' "${connectors[$selected_index]}"
}

# ------------------------------------------------------------------------------
# Function: resolve_compartment_from_host
# Purpose.: Resolve compartment OCID from DB host name
# Args....: $1 - host name
# Returns.: 0 on success, 1 on failure
# Output..: compartment OCID to stdout
# Notes...: Delegates to oci_resolve_compartment_by_dbnode_name() in oci_helpers.sh
# ------------------------------------------------------------------------------
resolve_compartment_from_host() { oci_resolve_compartment_by_dbnode_name "$@"; }

# ------------------------------------------------------------------------------
# Function: resolve_vm_cluster_ocid
# Purpose.: Resolve VM cluster OCID from explicit cluster or host fallback
# Args....: None (uses CLUSTER/HOST/COMP_OCID globals)
# Returns.: 0 on success, 1 on failure
# Output..: VM cluster OCID to stdout
# ------------------------------------------------------------------------------
resolve_vm_cluster_ocid() {
    local cluster_ref="${CLUSTER:-}"

    if [[ -n "$cluster_ref" ]]; then
        # Direct OCID - skip all searches
        if [[ "$cluster_ref" =~ ^ocid1\.(cloudvmcluster|vmcluster)\. ]]; then
            log_debug "Cluster OCID provided directly: ${cluster_ref}"
            printf '%s' "$cluster_ref"
            return 0
        fi

        local resolved_cluster=""

        # ------------------------------------------------------------------
        # Strategy 1: structured search — VmCluster then CloudVmCluster.
        # ------------------------------------------------------------------
        log_debug "Strategy 1: structured search for cluster '${cluster_ref}'"
        local cluster_json=""
        cluster_json=$(oci_resolve_vmcluster_by_name "$cluster_ref" || true)
        if [[ -n "$cluster_json" ]]; then
            resolved_cluster=$(jq -r '.id // empty' <<< "$cluster_json")
            [[ "$resolved_cluster" == "null" ]] && resolved_cluster=""
        fi
        if [[ -n "$resolved_cluster" ]]; then
            log_debug "Found cluster '${cluster_ref}' via structured search: ${resolved_cluster}"
            printf '%s' "$resolved_cluster"
            return 0
        fi

        log_debug "Structured search found no results for cluster '${cluster_ref}'"

        # ------------------------------------------------------------------
        # Strategy 2: DB list fallback — expand each scope compartment to its
        # full sub-compartment tree (one iam-list call per scope), then search
        # VmCluster and CloudVmCluster in every compartment found.
        # This handles environments where OCI Search is unavailable or the
        # cluster is in a sub-compartment not covered by the scope directly.
        # ------------------------------------------------------------------
        local scope_ocids
        scope_ocids=$(collect_search_compartment_ocids)

        if [[ -z "$scope_ocids" ]]; then
            log_debug "No compartments available for DB list fallback; skipping strategy 2"
        else
            # Build a deduplicated flat list: each scope comp + all its sub-compartments
            local all_search_comps=""
            local scope_comp
            while IFS= read -r scope_comp; do
                [[ -z "$scope_comp" ]] && continue
                if ! grep -Fqx "$scope_comp" <<< "$all_search_comps"; then
                    all_search_comps+="${scope_comp}"$'\n'
                fi

                log_debug "Expanding sub-compartments of ${scope_comp} for DB list search..."
                local sub_comps_json
                sub_comps_json=$(oci_exec_ro iam compartment list \
                    --compartment-id "$scope_comp" \
                    --compartment-id-in-subtree true \
                    --all 2> /dev/null || true)
                if [[ -n "$sub_comps_json" ]]; then
                    local sub_ocid
                    while IFS= read -r sub_ocid; do
                        [[ -z "$sub_ocid" ]] && continue
                        if ! grep -Fqx "$sub_ocid" <<< "$all_search_comps"; then
                            all_search_comps+="${sub_ocid}"$'\n'
                        fi
                    done < <(echo "$sub_comps_json" \
                        | jq -r '.data[] | select(."lifecycle-state" == "ACTIVE") | .id // empty')
                fi
            done <<< "$scope_ocids"

            local search_comp
            while IFS= read -r search_comp; do
                [[ -z "$search_comp" ]] && continue

                log_debug "DB list: checking VmCluster in compartment ${search_comp}"
                local vm_clusters_json
                vm_clusters_json=$(oci_exec_ro db vm-cluster list \
                    --compartment-id "$search_comp" \
                    --all 2> /dev/null || true)
                if [[ -n "$vm_clusters_json" ]]; then
                    resolved_cluster=$(echo "$vm_clusters_json" | jq -r \
                        --arg cluster "$cluster_ref" '
                        .data[]
                        | select((."display-name" // "") == $cluster)
                        | .id
                    ' | head -n1)
                    if [[ -n "$resolved_cluster" && "$resolved_cluster" != "null" ]]; then
                        log_debug "Found '${cluster_ref}' as VmCluster in ${search_comp}: ${resolved_cluster}"
                        printf '%s' "$resolved_cluster"
                        return 0
                    fi
                fi

                log_debug "DB list: checking CloudVmCluster in compartment ${search_comp}"
                local cloud_vm_clusters_json
                cloud_vm_clusters_json=$(oci_exec_ro db cloud-vm-cluster list \
                    --compartment-id "$search_comp" \
                    --all 2> /dev/null || true)
                if [[ -n "$cloud_vm_clusters_json" ]]; then
                    resolved_cluster=$(echo "$cloud_vm_clusters_json" | jq -r \
                        --arg cluster "$cluster_ref" '
                        .data[]
                        | select((."display-name" // "") == $cluster)
                        | .id
                    ' | head -n1)
                    if [[ -n "$resolved_cluster" && "$resolved_cluster" != "null" ]]; then
                        log_debug "Found '${cluster_ref}' as CloudVmCluster in ${search_comp}: ${resolved_cluster}"
                        printf '%s' "$resolved_cluster"
                        return 0
                    fi
                fi
            done <<< "$all_search_comps"
        fi

        log_debug "All strategies exhausted; cluster '${cluster_ref}' not resolved"
    fi

    return 1
}

# ------------------------------------------------------------------------------
# Function: resolve_vm_cluster_compartment_ocid
# Purpose.: Resolve compartment OCID from VM cluster OCID
# Args....: $1 - VM cluster OCID
# Returns.: 0 on success, 1 on failure
# Output..: compartment OCID
# Notes...: Delegates to oci_resolve_vm_cluster_compartment() in oci_helpers.sh
# ------------------------------------------------------------------------------
resolve_vm_cluster_compartment_ocid() { oci_resolve_vm_cluster_compartment "$@"; }

# ------------------------------------------------------------------------------
# Function: resolve_pluggable_db_ocid
# Purpose.: Resolve pluggable database OCID for PDB scope
# Args....: None (uses PDB/SID/COMP_OCID/CLUSTER_OCID globals)
# Returns.: 0 on success, 1 on failure
# Output..: Pluggable database OCID to stdout
# ------------------------------------------------------------------------------
resolve_pluggable_db_ocid() {
    [[ -z "${PDB:-}" ]] && return 1

    local databases_json
    databases_json=$(oci_exec_ro db database list \
        --compartment-id "$COMP_OCID" \
        --all 2> /dev/null || true)
    [[ -n "$databases_json" ]] || return 1

    local database_id
    database_id=$(echo "$databases_json" | jq -r \
        --arg sid "${SID:-}" \
        --arg cluster "${CLUSTER_OCID:-}" '
        .data[]
        | select(
            ((."db-name" // "" | ascii_downcase) == ($sid | ascii_downcase))
            or ((."db-unique-name" // "" | ascii_downcase) == ($sid | ascii_downcase))
        )
        | select(
            ($cluster == "")
            or ((."vm-cluster-id" // "") == $cluster)
            or ((."cloud-vm-cluster-id" // "") == $cluster)
        )
        | .id
    ' | head -n1)
    [[ -n "$database_id" && "$database_id" != "null" ]] || return 1

    local pdbs_json
    pdbs_json=$(oci_exec_ro db pluggable-database list \
        --database-id "$database_id" \
        --all 2> /dev/null || true)
    [[ -n "$pdbs_json" ]] || return 1

    echo "$pdbs_json" | jq -r --arg pdb "$PDB" '
        .data[]
        | select(
            ((."pdb-name" // "" | ascii_downcase) == ($pdb | ascii_downcase))
            or ((."pdb-name" // "" | ascii_downcase) == (($pdb | ascii_downcase) + "_"))
            or ((."display-name" // "" | ascii_downcase) == ($pdb | ascii_downcase))
        )
        | .id
    ' | head -n1
}

# Function: resolve_ds_user
# Purpose.: Resolve Data Safe username for scope
# Args....: $1 - Scope label (PDB or ROOT)
# Returns.: 0 on success
# Output..: Username to stdout
# ------------------------------------------------------------------------------
resolve_ds_user() {
    local scope="$1"
    local base_user="$DS_USER"

    if [[ -n "$COMMON_USER_PREFIX" && "$base_user" == ${COMMON_USER_PREFIX}* ]]; then
        base_user="${base_user#${COMMON_USER_PREFIX}}"
    fi

    if [[ "$scope" == "ROOT" ]]; then
        if [[ -n "$COMMON_USER_PREFIX" ]]; then
            printf '%s' "${COMMON_USER_PREFIX}${base_user}"
            return 0
        fi
    fi

    printf '%s' "$base_user"
}

# ------------------------------------------------------------------------------
# Function: is_installed_type
# Purpose.: Check whether the target type registers an INSTALLED_DATABASE
# Args....: None (uses REGISTER_TYPE)
# Returns.: 0 for compute/onprem, 1 for exacc
# Output..: None
# ------------------------------------------------------------------------------
is_installed_type() {
    [[ "$REGISTER_TYPE" == "compute" || "$REGISTER_TYPE" == "onprem" ]]
}

# ------------------------------------------------------------------------------
# Function: validate_type_inputs
# Purpose.: Validate --type and the flags each type requires or ignores
# Args....: None (uses REGISTER_TYPE, INSTANCE_ID, HOST_IP, HOST, CLUSTER)
# Returns.: 0 on success, exits on error
# Output..: Warnings for flags a type ignores
# Notes...: Runs before any OCI call so missing flags fail fast.
# ------------------------------------------------------------------------------
validate_type_inputs() {
    case "$REGISTER_TYPE" in
        exacc | compute | onprem) ;;
        *) die "Invalid --type '${REGISTER_TYPE}'. Use one of: exacc, compute, onprem" ;;
    esac

    if [[ "$REGISTER_TYPE" == "exacc" ]]; then
        [[ -z "$HOST" && -z "$CLUSTER" ]] && die "Missing resource identifier. Specify --host or --cluster"
        [[ -n "$INSTANCE_ID" ]] && log_warn "Ignoring --instance-id: only used with --type compute"
        [[ -n "$HOST_IP" ]] && log_warn "Ignoring --host-ip: only used with --type compute|onprem"
        return 0
    fi

    # compute / onprem
    [[ -z "${HOST_IP//,/}" ]] && die "Missing required option for --type ${REGISTER_TYPE}: --host-ip IP"
    if [[ "$HOST_IP" =~ [[:space:]] ]]; then
        die "Invalid --host-ip '${HOST_IP}': use a comma-separated list without spaces"
    fi

    if [[ "$REGISTER_TYPE" == "compute" ]]; then
        [[ -z "$INSTANCE_ID" ]] && die "Missing required option for --type compute: --instance-id OCID"
        [[ "$INSTANCE_ID" =~ ^ocid1\.instance\. ]] \
            || die "Invalid --instance-id '${INSTANCE_ID}': expected a compute instance OCID (ocid1.instance...)"
    elif [[ -n "$INSTANCE_ID" ]]; then
        log_warn "Ignoring --instance-id: only used with --type compute"
    fi

    if [[ -n "$CLUSTER" ]]; then
        log_warn "Ignoring --cluster '${CLUSTER}': only used with --type exacc"
        CLUSTER=""
    fi
}

# ------------------------------------------------------------------------------
# Function: derive_host_label
# Purpose.: Derive the host part of the default display name for compute/onprem
# Args....: None (uses HOST)
# Returns.: 0
# Output..: short host name to stdout, notes to log
# Notes...: -H short name (domain stripped), else local short hostname. "_" is
#           replaced by "-" so <host>_<sid>_<pdb> still splits into three parts.
# ------------------------------------------------------------------------------
derive_host_label() {
    local label="${HOST:-}"
    if [[ -z "$label" ]]; then
        label="$(hostname 2> /dev/null || true)"
        log_warn "No -H/--host given; using local hostname '${label%%.*}' for the display name"
    fi
    label="${label%%.*}"
    if [[ "$label" == *_* ]]; then
        log_warn "Host name '${label}' contains '_'; using '${label//_/-}' so the display name keeps the <host>_<sid>_<pdb> format"
        label="${label//_/-}"
    fi
    [[ -n "$label" ]] || die "Cannot derive host name for the display name. Use -H/--host or -N/--display-name"
    printf '%s' "$label"
}

# ------------------------------------------------------------------------------
# Function: validate_inputs
# Purpose.: Validate command-line inputs and resolve OCIDs
# Args....: None
# Returns.: 0 on success, exits on error
# Output..: Info messages about resolved resources
# Notes...: Sets COMP_OCID, COMP_NAME, CONNECTOR_OCID, SERVICE_NAME, DISPLAY_NAME,
#           CLUSTER_OCID, PLUGGABLE_DB_OCID
# ------------------------------------------------------------------------------
validate_inputs() {
    log_trace "Validating inputs..."

    # Type-specific required flags first: fail before any OCI call
    validate_type_inputs
    [[ -z "$SID" ]] && die "Missing required option: --sid"
    [[ "$LISTENER_PORT" =~ ^[0-9]+$ ]] || die "Invalid --port '${LISTENER_PORT}': expected a number"

    require_oci_cli

    # Validate compartment name (allow only safe characters for OCI --query JMESPath)
    if [[ -n "${COMPARTMENT:-}" ]] && ! [[ "$COMPARTMENT" =~ ^[a-zA-Z0-9_:@./\ -]+$ ]]; then
        die "Invalid compartment name (contains unsafe characters for OCI query): $COMPARTMENT"
    fi

    # Scope validation (done early, before OCI calls and DS_USER/secret resolution)
    if [[ -z "$PDB" && "$RUN_ROOT" != "true" ]]; then
        die "Specify scope: --pdb <name> OR --root"
    fi

    if [[ -n "$PDB" && "$RUN_ROOT" == "true" ]]; then
        die "Choose exactly one scope: --pdb OR --root (not both)"
    fi

    if [[ "$RUN_ROOT" == "true" ]]; then
        DS_USER="$(resolve_ds_user "ROOT")"
    else
        DS_USER="$(resolve_ds_user "PDB")"
    fi

    if [[ "$CHECK_ONLY" != "true" && -n "$DS_SECRET" ]]; then
        local is_b64="false"
        if is_base64_string "$DS_SECRET"; then
            is_b64="true"
        fi
        DS_SECRET=$(normalize_secret_value "$DS_SECRET") || die "Failed to decode base64 secret"
        [[ -n "$DS_SECRET" ]] || die "Decoded secret is empty"
        if [[ "$is_b64" == "true" ]]; then
            log_info "Decoded Data Safe secret from base64 input"
        fi
    fi

    # Resolve secret from file if needed (explicit file or <user>_pwd.b64)
    if [[ "$CHECK_ONLY" != "true" && -z "$DS_SECRET" ]]; then
        local secret_file=""
        if secret_file=$(find_password_file "$DS_USER" "${DATASAFE_SECRET_FILE:-}"); then
            require_cmd base64
            DS_SECRET=$(decode_base64_file "$secret_file") || die "Failed to decode base64 secret file: $secret_file"
            DS_SECRET=$(trim_trailing_crlf "$DS_SECRET")
            [[ -n "$DS_SECRET" ]] || die "Secret file is empty: $secret_file"
            log_info "Loaded Data Safe secret from file: $secret_file"
        fi
    fi

    # Secret required unless check-only or dry-run (the dry-run payload masks it anyway)
    if [[ "$CHECK_ONLY" != "true" && -z "$DS_SECRET" ]]; then
        if [[ "${DRY_RUN:-false}" == "true" ]]; then
            log_info "DRY-RUN: no Data Safe secret given - not needed for the plan, required for the real run"
        else
            die "Missing required option: --ds-secret or --secret-file (not needed with --check or --dry-run)"
        fi
    fi

    # compute/onprem: no DB node / VM cluster to derive the compartment from
    if [[ -z "$COMPARTMENT" ]] && is_installed_type; then
        COMPARTMENT="${DS_REGISTER_COMPARTMENT:-${DS_ROOT_COMP:-}}"
        [[ -n "$COMPARTMENT" ]] \
            || die "Missing compartment for --type ${REGISTER_TYPE}. Use -c or set DS_REGISTER_COMPARTMENT / DS_ROOT_COMP"
        log_info "No -c given; using configured default compartment: $COMPARTMENT"
    fi

    # Compartment derivation: try cluster/host before falling back to env vars.
    # Resolve COMP_OCID early so the cluster-name fallback loop has the correct search scope.
    if [[ -z "$COMPARTMENT" ]]; then
        local derived_compartment=""

        # Try cluster: a direct OCID lookup or typed structured search gives both CLUSTER_OCID
        # and compartment in one pass, avoiding a second resolve_vm_cluster_ocid() call later.
        if [[ -n "$CLUSTER" ]]; then
            if is_ocid "$CLUSTER"; then
                # OCID provided directly - skip search, derive compartment immediately
                CLUSTER_OCID="$CLUSTER"
                log_debug "Cluster OCID provided directly: ${CLUSTER_OCID}"
                derived_compartment=$(resolve_vm_cluster_compartment_ocid "$CLUSTER_OCID" 2> /dev/null || true)
                if [[ -n "$derived_compartment" && "$derived_compartment" != "null" ]]; then
                    log_info "Using compartment derived from cluster OCID: $derived_compartment"
                else
                    derived_compartment=""
                fi
            else
                # Name provided — call oci_resolve_vmcluster_by_name() directly so
                # that CLUSTER_OCID and derived_compartment are assigned in the parent
                # shell. (Setting globals inside $(...) subshells has no effect on the
                # parent.) Falls back to resolve_vm_cluster_ocid() (Strategy 2: DB-list)
                # only when the structured search yields no result.
                log_debug "Resolving cluster by name: ${CLUSTER}"
                local cluster_json=""
                cluster_json=$(oci_resolve_vmcluster_by_name "$CLUSTER" || true)
                if [[ -n "$cluster_json" ]]; then
                    CLUSTER_OCID=$(jq -r '.id // empty' <<< "$cluster_json")
                    [[ "$CLUSTER_OCID" == "null" ]] && CLUSTER_OCID=""
                    derived_compartment=$(jq -r '."compartment-id" // empty' <<< "$cluster_json")
                    [[ "$derived_compartment" == "null" ]] && derived_compartment=""
                    [[ -n "$CLUSTER_OCID" ]] && log_debug "Early resolved cluster OCID: ${CLUSTER_OCID}"
                    [[ -n "$derived_compartment" ]] && log_info "Using compartment derived from cluster '$CLUSTER': $derived_compartment"
                fi
                # Strategy 1 failed (e.g. IAM limits) — try DB-list fallback (Strategy 2)
                if [[ -z "$CLUSTER_OCID" ]]; then
                    CLUSTER_OCID=$(resolve_vm_cluster_ocid || true)
                    [[ -n "$CLUSTER_OCID" ]] && log_debug "Resolved cluster OCID via DB-list fallback: ${CLUSTER_OCID}"
                fi
            fi
        fi

        # Try host if cluster derivation did not yield a compartment.
        # One DbNode search extracts both compartment-id and vm-cluster OCID together.
        if [[ -z "$derived_compartment" && -n "$HOST" ]]; then
            log_debug "Deriving compartment and cluster OCID from host: ${HOST}"
            local dbnode_json
            dbnode_json=$(oci_resolve_dbnode_by_host "$HOST" 2> /dev/null || true)
            if [[ -n "$dbnode_json" ]]; then
                derived_compartment=$(jq -r \
                    '(.data.items // [])[0] | ."compartment-id" // .compartmentId // empty' \
                    <<< "$dbnode_json" 2> /dev/null || true)
                [[ "$derived_compartment" == "null" ]] && derived_compartment=""
                if [[ -n "$derived_compartment" ]]; then
                    log_info "Using compartment derived from host '$HOST': $derived_compartment"
                fi
                # Also extract cluster OCID from the same DbNode response
                if [[ -z "${CLUSTER_OCID:-}" ]]; then
                    local dbnode_cluster
                    dbnode_cluster=$(jq -r '
                        (.data.items // [])[0]
                        | (.additionalDetails // ."additional-details" // {})
                        | (.vmClusterId // ."vm-cluster-id"
                           // .cloudVmClusterId // ."cloud-vm-cluster-id" // empty)
                    ' <<< "$dbnode_json" 2> /dev/null || true)
                    [[ "$dbnode_cluster" == "null" ]] && dbnode_cluster=""
                    if [[ -n "$dbnode_cluster" ]]; then
                        CLUSTER_OCID="$dbnode_cluster"
                        log_debug "Derived cluster OCID from host '${HOST}': ${CLUSTER_OCID}"
                    fi
                fi
            fi
        fi

        if [[ -n "$derived_compartment" ]]; then
            COMPARTMENT="$derived_compartment"
        else
            # Compartment could not be derived from the provided cluster/host.
            # Without knowing the cluster's compartment, we cannot register correctly.
            local resource_ref="${CLUSTER:-${HOST:-}}"
            if [[ "${DRY_RUN:-false}" == "true" ]]; then
                # In dry-run, fall back to configured default for plan generation only
                COMPARTMENT="${DS_REGISTER_COMPARTMENT:-${DS_ROOT_COMP:-}}"
                if [[ -n "$COMPARTMENT" ]]; then
                    log_warn "Unable to derive compartment from resource '${resource_ref}' (cluster/host not resolvable via OCI search)."
                    log_warn "Using configured default for dry-run plan only: $COMPARTMENT"
                    log_warn "Actual registration requires --cluster <OCID> or explicit --compartment."
                else
                    die "Unable to derive compartment from resource '${resource_ref}'. Use --cluster <OCID> or --compartment."
                fi
            else
                die "Unable to derive compartment from resource '${resource_ref}'. Provide --cluster <OCID> or specify --compartment explicitly."
            fi
        fi
    fi

    # Resolve compartment OCID early so the cluster-name fallback loop searches the right scope
    resolve_compartment_to_vars "$COMPARTMENT" "COMP" \
        || die "Failed to resolve compartment: $COMPARTMENT"
    log_info "Target compartment: ${COMP_NAME} (${COMP_OCID})"

    if [[ -z "$CONNECTOR" ]]; then
        CONNECTOR="$(resolve_default_connector)" || die "Missing connector. Use --connector or configure ONPREM_CONNECTOR(_OCID) / ONPREM_CONNECTOR_LIST"
        log_info "Using default connector: $CONNECTOR"
    fi

    # Resolve cluster OCID once, with COMP_OCID now available for the fallback loop
    if is_installed_type; then
        log_info "Type ${REGISTER_TYPE}: skipping VM cluster and pluggable DB lookup (not used for INSTALLED_DATABASE)"
    elif [[ -z "$CLUSTER_OCID" ]]; then
        if CLUSTER_OCID=$(resolve_vm_cluster_ocid); then
            log_info "Resolved VM cluster OCID: ${CLUSTER_OCID}"
        else
            if [[ "$RUN_ROOT" == "true" ]]; then
                if [[ "${DRY_RUN:-false}" == "true" ]]; then
                    log_warn "Dry-run: unable to resolve VM cluster OCID. Payload will omit vmClusterId and create would fail until cluster is resolved."
                    log_warn "Provide --cluster <ocid1.vmcluster...|ocid1.cloudvmcluster...> or ensure lookup permissions/scope."
                else
                    die "Failed to resolve VM cluster OCID. Provide a valid --cluster (name or OCID) or ensure host lookup is possible."
                fi
            else
                log_warn "Could not resolve VM cluster OCID for PDB scope; will rely on pluggable DB lookup"
            fi
        fi
    else
        log_info "Resolved VM cluster OCID: ${CLUSTER_OCID}"
    fi

    if [[ "$RUN_ROOT" != "true" ]] && ! is_installed_type; then
        if PLUGGABLE_DB_OCID=$(resolve_pluggable_db_ocid); then
            log_info "Resolved pluggable DB OCID: ${PLUGGABLE_DB_OCID}"
        else
            if [[ "${DRY_RUN:-false}" == "true" ]]; then
                log_warn "Dry-run: unable to resolve pluggable database OCID for SID '${SID}' and PDB '${PDB}'."
            elif [[ -n "${CLUSTER_OCID:-}" ]]; then
                # ExaCC: registration identifies the PDB via vmClusterId + serviceName;
                # pluggableDatabaseId is not required and can be omitted safely.
                log_warn "Could not resolve pluggable DB OCID for '${PDB}' — not required for ExaCC (vmClusterId + serviceName used instead)"
            else
                die "Failed to resolve pluggable database OCID for SID '${SID}' and PDB '${PDB}'"
            fi
        fi
    fi

    # Resolve connector OCID (accept name or OCID)
    if [[ "$CONNECTOR" =~ ^ocid1\.datasafeonpremconnector\. ]]; then
        CONNECTOR_OCID="$CONNECTOR"
        log_debug "Connector OCID provided directly"
    else
        # Determine which compartment to search for connector
        local connector_search_comp
        if [[ -n "${CONNECTOR_COMPARTMENT:-}" ]]; then
            # Use explicit connector compartment
            if is_ocid "$CONNECTOR_COMPARTMENT"; then
                connector_search_comp="$CONNECTOR_COMPARTMENT"
            else
                connector_search_comp=$(oci_resolve_compartment_ocid "$CONNECTOR_COMPARTMENT") \
                    || die "Failed to resolve connector compartment: $CONNECTOR_COMPARTMENT"
            fi
            log_debug "Using explicit connector compartment: $CONNECTOR_COMPARTMENT"
        else
            # DS_CONNECTOR_COMP -> DS_ROOT_COMP; connectors are shared resources and
            # live in a central compartment, not in the target database compartment.
            if ! connector_search_comp=$(get_connector_compartment_ocid 2> /dev/null); then
                log_warn "DS_CONNECTOR_COMP and DS_ROOT_COMP are not set — searching connector in target compartment (likely wrong)"
                log_warn "Set DS_ROOT_COMP or DS_CONNECTOR_COMP in datasafe.conf to fix connector lookup"
                connector_search_comp="$COMP_OCID"
            fi
            log_debug "Searching connector in compartment: ${connector_search_comp}"
        fi

        # Try to find connector by name using read-only operation
        log_debug "Resolving connector name: ${CONNECTOR}"
        local connectors_json
        connectors_json=$(oci_exec_ro data-safe on-prem-connector list \
            --compartment-id "$connector_search_comp" \
            --compartment-id-in-subtree true \
            --all) || die "Failed to list connectors"

        CONNECTOR_OCID=$(echo "$connectors_json" | jq -r --arg conn "$CONNECTOR" '.data[] | select(."display-name" == $conn) | .id' | head -n1)

        if [[ -z "$CONNECTOR_OCID" ]]; then
            die "Connector not found: ${CONNECTOR} in compartment ${connector_search_comp}"
        fi
        log_debug "Resolved connector: ${CONNECTOR} -> ${CONNECTOR_OCID}"
    fi
    log_info "On-premises connector: ${CONNECTOR} (${CONNECTOR_OCID})"

    # Derive service name if not provided
    if [[ -z "$SERVICE_NAME" ]]; then
        # Same SERVICE_TEMPLATE / ROOT_SERVICE_TEMPLATE logic as ds_target_update_service.sh
        local tmpl_cluster=""
        if [[ -n "$CLUSTER" ]] && ! is_ocid "$CLUSTER"; then
            tmpl_cluster="$CLUSTER"
        fi
        if ! SERVICE_NAME=$(ds_derive_service_name "$RUN_ROOT" "$tmpl_cluster" "$SID" "$PDB"); then
            # Root target without ROOT_SERVICE_TEMPLATE: keep the SID
            SERVICE_NAME="${SID}"
        fi
        log_info "Auto-derived service name: $SERVICE_NAME"
    fi

    # Generate display name if not provided
    if [[ -z "$DISPLAY_NAME" ]]; then
        local scope_name
        if [[ "$RUN_ROOT" == "true" ]]; then
            scope_name="CDBROOT"
        else
            scope_name="$PDB"
        fi

        if is_installed_type; then
            DISPLAY_NAME="$(derive_host_label)_${SID}_${scope_name}"
        elif [[ -n "$CLUSTER" ]]; then
            DISPLAY_NAME="${CLUSTER}_${SID}_${scope_name}"
        else
            DISPLAY_NAME="${HOST}_${SID}_${scope_name}"
        fi
        log_info "Auto-generated display name: $DISPLAY_NAME"
    fi

    log_info "Registration plan validated"
}

# ------------------------------------------------------------------------------
# Function: check_target_exists
# Purpose.: Check if a target with the display name already exists
# Args....: None
# Returns.: 0 if target exists, 1 if not found
# Output..: Info messages about target existence
# ------------------------------------------------------------------------------
check_target_exists() {
    log_info "Checking if target already exists..."

    local targets_json
    targets_json=$(ds_list_targets "$COMP_OCID") || die "Failed to list targets"

    local existing_target
    existing_target=$(echo "$targets_json" | jq -r --arg name "$DISPLAY_NAME" '.data[] | select(."display-name" == $name and ."lifecycle-state" != "DELETED") | .id' | head -n1)

    if [[ -n "$existing_target" ]]; then
        log_info "Target already exists: $DISPLAY_NAME ($existing_target)"
        return 0
    else
        log_info "Target does not exist: $DISPLAY_NAME"
        return 1
    fi
}

# ------------------------------------------------------------------------------
# Function: get_env_from_compartment_name
# Purpose.: Derive environment value from compartment name using ENV_COMP_REGEX
# Args....: $1 - Compartment name
# Returns.: 0 on success
# Output..: Environment string (capture group 1 of regex, or "undef")
# Notes...: Set DS_ENV_COMP_REGEX in datasafe.conf to match your compartment
#           naming convention. Capture group 1 is the environment value.
#           Example: '^cmp-.*-([^-]+)-projects$' captures "prod" from
#           "cmp-org-unit-prod-projects".
# ------------------------------------------------------------------------------
get_env_from_compartment_name() {
    local comp_name="$1"

    if [[ -z "$ENV_COMP_REGEX" ]]; then
        echo "undef"
        return 0
    fi

    if [[ "$comp_name" =~ $ENV_COMP_REGEX ]]; then
        echo "${BASH_REMATCH[1]:-undef}"
    else
        echo "undef"
    fi
}

# ------------------------------------------------------------------------------
# Function: get_container_type_from_name
# Purpose.: Derive container type from Data Safe target name suffix
# Args....: $1 - Target display name
# Returns.: 0 on success
# Output..: "cdbroot" when name ends in _CDBROOT, otherwise "pdb"
# ------------------------------------------------------------------------------
get_container_type_from_name() {
    local target_name="$1"
    if [[ "$target_name" =~ _CDBROOT$ ]]; then
        echo "cdbroot"
    else
        echo "pdb"
    fi
}

# ------------------------------------------------------------------------------
# Function: derive_tag_values
# Purpose.: Derive _TAG_ENV, _TAG_TYPE, _TAG_STAGE, _TAG_CLASS from display name
#           and compartment name. Must be called after validate_inputs() because
#           DISPLAY_NAME and COMP_NAME are resolved there.
# Args....: None (reads DISPLAY_NAME, COMP_NAME, ENV_COMP_REGEX globals)
# Returns.: 0 on success
# Output..: Sets _TAG_ENV, _TAG_TYPE, _TAG_STAGE, _TAG_CLASS globals
# ------------------------------------------------------------------------------
derive_tag_values() {
    # Sync ENV_COMP_REGEX from config: the defaults block runs before init_config
    # loads datasafe.conf, so DS_ENV_COMP_REGEX is only available here.
    # CLI --env-regex takes precedence (ENV_COMP_REGEX already non-empty).
    if [[ -z "$ENV_COMP_REGEX" ]]; then
        ENV_COMP_REGEX="${DS_ENV_COMP_REGEX:-}"
        [[ -n "$ENV_COMP_REGEX" ]] && log_debug "Using DS_ENV_COMP_REGEX from config: $ENV_COMP_REGEX"
    fi

    _TAG_ENV=$(get_env_from_compartment_name "${COMP_NAME:-}")
    _TAG_TYPE=$(get_container_type_from_name "${DISPLAY_NAME:-}")

    if [[ -n "$CONTAINER_STAGE_VALUE" ]]; then
        _TAG_STAGE="$CONTAINER_STAGE_VALUE"
    elif [[ "$_TAG_ENV" != "undef" ]]; then
        _TAG_STAGE="${_TAG_TYPE}-${_TAG_ENV}"
    else
        _TAG_STAGE="undef"
    fi

    _TAG_CLASS="${CLASSIFICATION_VALUE:-undef}"

    log_debug "Tag derivation: env=${_TAG_ENV} type=${_TAG_TYPE} stage=${_TAG_STAGE} class=${_TAG_CLASS}"
}

# ------------------------------------------------------------------------------
# Function: show_registration_plan
# Purpose.: Display the registration plan summary
# Args....: None
# Returns.: 0 on success
# Output..: Registration plan details to log
# ------------------------------------------------------------------------------
show_registration_plan() {
    local scope
    if [[ "$RUN_ROOT" == "true" ]]; then
        scope="CDB\$ROOT (CDBROOT)"
    else
        scope="PDB: $PDB"
    fi

    log_info "Registration Plan:"
    log_info "  Type:          $REGISTER_TYPE"
    log_info "  Scope:         $scope"
    log_info "  Host:          ${HOST:-(not set)}"
    if [[ -n "$HOST_IP" ]]; then
        log_info "  IP Addresses:  $HOST_IP"
    fi
    if [[ -n "$INSTANCE_ID" && "$REGISTER_TYPE" == "compute" ]]; then
        log_info "  Instance ID:   $INSTANCE_ID"
    fi
    log_info "  SID:           $SID"
    log_info "  Service:       $SERVICE_NAME"
    log_info "  Port:          $LISTENER_PORT"
    log_info "  Display Name:  $DISPLAY_NAME"
    log_info "  Compartment:   $COMP_OCID"
    log_info "  Connector:     $CONNECTOR_OCID"
    log_info "  DS User:       $DS_USER"
    log_info "  DS Secret:     [hidden]"

    if [[ -n "$CLUSTER" ]]; then
        log_info "  Cluster:       $CLUSTER"
    fi
    if [[ -n "$CLUSTER_OCID" ]]; then
        log_info "  VM Cluster ID: ${CLUSTER_OCID}"
    fi
    if [[ -n "$PLUGGABLE_DB_OCID" ]]; then
        log_info "  PDB OCID:      ${PLUGGABLE_DB_OCID}"
    fi

    if [[ -n "$DESCRIPTION" ]]; then
        log_info "  Description:   $DESCRIPTION"
    fi

    if [[ "$NO_TAGS" == "true" ]]; then
        log_info "  Tags:          (disabled via --no-tags)"
    else
        log_info "  Tags (${TAG_NAMESPACE}):"
        log_info "    Environment:    ${_TAG_ENV}"
        log_info "    ContainerType:  ${_TAG_TYPE}"
        log_info "    ContainerStage: ${_TAG_STAGE}"
        log_info "    Classification: ${_TAG_CLASS}"
    fi
}

# ------------------------------------------------------------------------------
# Function: register_target
# Purpose.: Register the target database in Data Safe
# Args....: None
# Returns.: 0 on success, exits on error
# Output..: Success/error messages
# Notes...: Creates JSON payload and executes OCI CLI command
# ------------------------------------------------------------------------------
register_target() {
    log_info "Creating Data Safe target registration..."

    # Create JSON payload
    local json_file
    local prev_umask
    prev_umask=$(umask)
    umask 077
    json_file=$(mktemp -t "ds_target_XXXXXX.json")
    umask "$prev_umask"
    # shellcheck disable=SC2064
    trap 'rm -f "${json_file:-}"' RETURN
    local pdb_name

    if [[ "$RUN_ROOT" == "true" ]]; then
        pdb_name="CDBROOT"
    else
        pdb_name="$PDB"
    fi

    local desc
    local desc_host="${HOST:-${HOST_IP}}"
    if [[ "$RUN_ROOT" == "true" ]]; then
        desc="${DESCRIPTION:-CDB\$ROOT on Database ${SID} at ${desc_host}}"
    else
        desc="${DESCRIPTION:-PDB ${pdb_name} on Database ${SID} at ${desc_host}}"
    fi

    # Build database details JSON
    local db_details
    if is_installed_type; then
        # InstalledDatabaseDetails (OCI SDK oci.data_safe.models):
        # databaseType, infrastructureType, instanceId, ipAddresses, listenerPort, serviceName
        local infra="ON_PREMISES"
        local instance_id=""
        if [[ "$REGISTER_TYPE" == "compute" ]]; then
            infra="ORACLE_CLOUD"
            instance_id="$INSTANCE_ID"
        fi
        db_details=$(jq -n \
            --arg infra "$infra" \
            --arg instanceId "$instance_id" \
            --arg ips "$HOST_IP" \
            --argjson port "$LISTENER_PORT" \
            --arg svc "$SERVICE_NAME" '
            {
                databaseType: "INSTALLED_DATABASE",
                infrastructureType: $infra
            }
            | if ($instanceId != "") then . + {instanceId: $instanceId} else . end
            | . + {
                ipAddresses: ($ips | split(",") | map(select(length > 0))),
                listenerPort: $port,
                serviceName: $svc
            }
        ')
    else
        db_details=$(jq -n \
            --arg dbType "DATABASE_CLOUD_SERVICE" \
            --arg infra "CLOUD_AT_CUSTOMER" \
            --argjson port "$LISTENER_PORT" \
            --arg svc "$SERVICE_NAME" \
            --arg vmClusterId "$CLUSTER_OCID" \
            --arg pluggableDatabaseId "$PLUGGABLE_DB_OCID" \
            --arg runRoot "$RUN_ROOT" '
        {
            databaseType: $dbType,
            infrastructureType: $infra,
            listenerPort: $port,
            serviceName: $svc
        }
        | if ($vmClusterId != "") then . + {vmClusterId: $vmClusterId} else . end
        | if ($runRoot != "true" and $pluggableDatabaseId != "") then . + {pluggableDatabaseId: $pluggableDatabaseId} else . end
    ')
    fi

    # Build defined tags JSON (unless --no-tags)
    local tags_json="{}"
    if [[ "$NO_TAGS" != "true" ]]; then
        tags_json=$(jq -n \
            --arg ns "$TAG_NAMESPACE" \
            --arg env "$_TAG_ENV" \
            --arg typ "$_TAG_TYPE" \
            --arg stg "$_TAG_STAGE" \
            --arg cls "$_TAG_CLASS" \
            --arg envk "$ENVIRONMENT_TAG" \
            --arg typk "$CONTAINER_TYPE_TAG" \
            --arg stgk "$CONTAINER_STAGE_TAG" \
            --arg clsk "$CLASSIFICATION_TAG" \
            '{($ns): {($envk): $env, ($typk): $typ, ($stgk): $stg, ($clsk): $cls}}')
    fi

    # Create full payload - the secret goes to jq on stdin, never on argv (ps)
    printf '%s' "$DS_SECRET" | jq -Rs \
        --arg comp "$COMP_OCID" \
        --arg name "$DISPLAY_NAME" \
        --arg desc "$desc" \
        --arg user "$DS_USER" \
        --arg conn "$CONNECTOR_OCID" \
        --argjson dbd "$db_details" \
        --argjson tags "$tags_json" \
        '{
            compartmentId: $comp,
            displayName: $name,
            description: $desc,
            credentials: {
                userName: $user,
                password: .
            },
            connectionOption: {
                connectionType: "ONPREM_CONNECTOR",
                onPremConnectorId: $conn
            },
            databaseDetails: $dbd
        }
        | if ($tags | length) > 0 then . + {definedTags: $tags} else . end' > "$json_file"

    log_debug "JSON payload created: $json_file"
    if [[ "${DEBUG:-false}" == "true" || "${TRACE:-false}" == "true" ]]; then
        jq '.credentials.password = "****"' "$json_file" | while IFS= read -r line; do
            log_trace "PAYLOAD: $line"
        done
    fi

    if [[ "${DRY_RUN:-false}" == "true" ]]; then
        log_info "DRY-RUN: Would execute:"
        log_info "  oci data-safe target-database create --from-json file://$json_file"
        log_info "DRY-RUN: Payload (password masked) on stdout"
        jq '.credentials.password = "****"' "$json_file"
        rm -f "$json_file"
        return 0
    fi

    # Execute registration (no --wait-for-state: oci_exec captures 2>&1 which mixes
    # OCI CLI progress output with JSON, corrupting the result for jq).
    # Instead we poll ds_list_targets until the target reaches ACTIVE/FAILED state.
    oci_exec data-safe target-database create \
        --from-json "file://$json_file" > /dev/null || {
            # The OCI status, code and message are logged by oci_exec
            log_error "Registration failed"
            local redacted_file="${json_file%.json}_redacted.json"
            jq '.credentials.password = "****"' "$json_file" > "$redacted_file" 2> /dev/null || true
            rm -f "$json_file"
            log_warn "Redacted registration payload saved to: $redacted_file"
            die "Target registration failed" 2
        }
    rm -f "$json_file"
    # The existence check cached the list before the target existed
    ds_invalidate_target_cache

    if [[ -z "$WAIT_STATE" ]]; then
        log_info "Target registration submitted. Activation continues in background."
        log_info "Check status: ds_target_list.sh -T $DISPLAY_NAME"
        return 0
    fi

    log_info "Target registration submitted. Waiting for ${WAIT_STATE} state..."
    local target_id=""
    local elapsed=0
    local poll_interval=15
    local max_wait=600 # 10 minutes
    while [[ $elapsed -lt $max_wait ]]; do
        sleep "$poll_interval"
        elapsed=$((elapsed + poll_interval))

        local poll_json
        poll_json=$(ds_list_targets "$COMP_OCID" 2> /dev/null || true)

        target_id=$(echo "$poll_json" | jq -r \
            --arg name "$DISPLAY_NAME" \
            --arg state "$WAIT_STATE" \
            '.data[] | select(."display-name" == $name and ."lifecycle-state" == $state) | .id' \
            2> /dev/null | head -1 || true)
        if [[ -n "$target_id" ]]; then
            log_info "Target reached ${WAIT_STATE}: $DISPLAY_NAME"
            log_info "Target OCID: $target_id"
            return 0
        fi

        local failed_id
        failed_id=$(echo "$poll_json" | jq -r \
            --arg name "$DISPLAY_NAME" \
            '.data[] | select(."display-name" == $name and ."lifecycle-state" == "FAILED") | .id' \
            2> /dev/null | head -1 || true)
        if [[ -n "$failed_id" ]]; then
            die "Target registration failed (FAILED state): $DISPLAY_NAME ($failed_id)"
        fi

        log_info "Waiting for target ${WAIT_STATE}... (${elapsed}/${max_wait}s)"
    done

    log_warn "Registration submitted but ${WAIT_STATE} state not reached in ${max_wait}s"
    log_warn "Check status: ds_target_list.sh -T $DISPLAY_NAME"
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
    parse_args "$@"

    log_info "Starting ${SCRIPT_NAME} v${SCRIPT_VERSION}"

    # Validate inputs
    validate_inputs

    # Derive tag values (requires DISPLAY_NAME and COMP_NAME from validate_inputs)
    derive_tag_values

    # Show registration plan
    show_registration_plan

    # Handle check-only mode
    if [[ "$CHECK_ONLY" == "true" ]]; then
        if check_target_exists; then
            exit 0
        else
            exit 1
        fi
    fi

    # Check if target already exists
    if check_target_exists; then
        log_warn "Target already exists. Use a different display name or remove existing target first."
        exit 0
    fi

    # Register target
    register_target

    if [[ "${DRY_RUN:-false}" == "true" ]]; then
        log_info "Dry-run finished - nothing registered"
    else
        log_info "Registration completed successfully"
    fi
}

# Run the script
main "$@"
