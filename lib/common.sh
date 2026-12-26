#!/usr/bin/env bash
# ------------------------------------------------------------------------------
# OraDBA - Oracle Database Infrastructure and Security, 5630 Muri, Switzerland
# ------------------------------------------------------------------------------
# Module.....: common.sh
# Author.....: Stefan Oehrli (oes) stefan.oehrli@oradba.ch
# Date.......: 2026.03.02
# Version....: v1.4.0
# Purpose....: Generic utilities for bash scripts - logging, error handling,
#              argument parsing helpers. Designed to be reusable across projects.
# License....: Apache License Version 2.0
# ------------------------------------------------------------------------------

# Guard against multiple sourcing
[[ -n "${COMMON_SH_LOADED:-}" ]] && return 0
readonly COMMON_SH_LOADED=1

# Require bash 4.0+ (uses mapfile, declare -A, ${var^^})
if [[ "${BASH_VERSINFO[0]}" -lt 4 ]]; then
    echo "ERROR: bash 4.0+ required (found ${BASH_VERSION}). On macOS install via: brew install bash" >&2
    exit 1
fi

# Ensure ASCII collation for tr, sort, and other locale-sensitive operations.
# LC_COLLATE=C is sufficient — using LC_ALL=C would also clobber LC_CTYPE,
# which breaks Python/Click (OCI CLI) on systems without a UTF-8 LANG default.
export LC_COLLATE=C

# =============================================================================
# PYTHON / OCI CLI ENVIRONMENT
# =============================================================================

# Silence Python warnings emitted to stderr by OCI CLI dependencies
# (e.g. urllib3 FutureWarning under oci-cli 3.83 + Python 3.14). Otherwise
# any `oci ... 2>&1`-style capture would interleave the warning text with
# the JSON/OCID payload and corrupt downstream parsing. Respect a value the
# user has explicitly set (e.g. for debugging Python deprecations).
export PYTHONWARNINGS="${PYTHONWARNINGS:-ignore}"

# Tell Python to use UTF-8 for I/O even when the system locale is sparse.
# Prevents Click's _verify_python_env() from aborting on ASCII-only locales.
export PYTHONIOENCODING="${PYTHONIOENCODING:-utf-8}"

# Suppress the OCI config file permissions warning when umask is loose; the
# message is informational and similarly leaks into stderr captures.
export OCI_CLI_SUPPRESS_FILE_PERMISSIONS_WARNING="${OCI_CLI_SUPPRESS_FILE_PERMISSIONS_WARNING:-True}"

# =============================================================================
# CONFIGURATION
# =============================================================================

# Log levels: 0=TRACE, 1=DEBUG, 2=INFO, 3=WARN, 4=ERROR, 5=FATAL
: "${LOG_LEVEL:=3}"     # Default: WARN (quiet by default)
: "${LOG_FILE:=}"       # Optional: log to file
: "${LOG_COLORS:=auto}" # auto|always|never

# Error handling
: "${SHOW_STACKTRACE:=true}" # Show stack trace on error
: "${CLEANUP_ON_EXIT:=true}" # Call cleanup function on exit

# Script metadata (set by script, not library)
: "${SCRIPT_NAME:=$(basename "${BASH_SOURCE[-1]}")}"
: "${SCRIPT_VERSION:=}"
: "${SCRIPT_DIR:=$(cd "$(dirname "${BASH_SOURCE[-1]}")" && pwd)}"
: "${SHOW_USAGE_ON_EMPTY_ARGS:=false}"

# Shared argument array used by parse_common_opts and script-specific parsers.
# Keep initialized for nounset-safe use in callers (set -- "${ARGS[@]-}").
ARGS=()

# Accumulates paths of config files actually loaded by load_config().
# Logged in check_oci_auth() (after debug mode is enabled) to show the
# effective config cascade even when --debug is passed on the CLI.
_DATASAFE_CONF_FILES=""

# =============================================================================
# COLOR SETUP
# =============================================================================

# ------------------------------------------------------------------------------
# Function: _init_colors
# Purpose.: Initialize ANSI color variables
# Args....: None
# Returns.: 0 on success
# Output..: None
# ------------------------------------------------------------------------------
_init_colors() {
    # Only use colors if: terminal + (LOG_COLORS=always OR (LOG_COLORS=auto AND tty))
    if [[ "${LOG_COLORS}" == "never" ]]; then
        COLOR_RESET="" COLOR_RED="" COLOR_GREEN="" COLOR_YELLOW=""
        COLOR_BLUE="" COLOR_CYAN="" COLOR_GRAY=""
        return
    fi

    if [[ "${LOG_COLORS}" == "always" ]] || [[ -t 2 && "${LOG_COLORS}" == "auto" ]]; then
        COLOR_RESET='\033[0m'
        COLOR_RED='\033[0;31m'
        COLOR_GREEN='\033[0;32m'
        COLOR_YELLOW='\033[0;33m'
        COLOR_BLUE='\033[0;34m'
        COLOR_CYAN='\033[0;36m'
        COLOR_GRAY='\033[0;90m'
    else
        COLOR_RESET="" COLOR_RED="" COLOR_GREEN="" COLOR_YELLOW=""
        # shellcheck disable=SC2034 # These color variables might be used in future
        COLOR_BLUE="" COLOR_CYAN="" COLOR_GRAY=""
    fi
}
_init_colors

# =============================================================================
# LOGGING FUNCTIONS
# =============================================================================

# ------------------------------------------------------------------------------
# Function: _log_level_num
# Purpose.: Map log level string to numeric severity
# Args....: $1 - Log level string
# Returns.: 0 on success
# Output..: Numeric log level to stdout
# ------------------------------------------------------------------------------
_log_level_num() {
    case "${1^^}" in
        TRACE) echo 0 ;;
        DEBUG) echo 1 ;;
        INFO) echo 2 ;;
        WARN) echo 3 ;;
        ERROR) echo 4 ;;
        FATAL) echo 5 ;;
        *) echo 2 ;; # default INFO
    esac
}

# ------------------------------------------------------------------------------
# Function: log
# Purpose.: Generic logging function with levels and colors
# Args....: $1 - Log level (TRACE|DEBUG|INFO|WARN|ERROR|FATAL)
#           $@ - Message
# Returns.: 0 on success, exits on FATAL
# Output..: Log line to stderr and optional log file
# ------------------------------------------------------------------------------
log() {
    local level="${1^^}"
    shift
    local msg="$*"

    local level_num
    level_num=$(_log_level_num "$level")
    local current_level_num
    current_level_num=$(_log_level_num "${LOG_LEVEL}")

    # Skip if below current log level
    [[ $level_num -lt $current_level_num ]] && return 0

    local timestamp
    timestamp=$(date '+%Y-%m-%d %H:%M:%S')
    local color=""
    local reset="${COLOR_RESET}"

    case "$level" in
        TRACE) color="${COLOR_GRAY}" ;;
        DEBUG) color="${COLOR_CYAN}" ;;
        INFO) color="${COLOR_GREEN}" ;;
        WARN) color="${COLOR_YELLOW}" ;;
        ERROR | FATAL) color="${COLOR_RED}" ;;
    esac

    local formatted="${color}[${timestamp}] [${level}]${reset} ${msg}"

    # Output all log messages to stderr to avoid contaminating command output
    echo -e "$formatted" >&2

    # Also log to file if configured
    if [[ -n "${LOG_FILE}" ]]; then
        echo "[${timestamp}] [${level}] ${msg}" >> "${LOG_FILE}"
    fi

    # Exit on FATAL
    [[ "$level" == "FATAL" ]] && exit 1

    return 0
}

# Convenience wrappers
# ------------------------------------------------------------------------------
# Function: log_trace
# Purpose.: TRACE log wrapper
# Args....: $@ - Message
# Returns.: 0 on success
# Output..: Log line to stderr
# ------------------------------------------------------------------------------
log_trace() { log TRACE "$@"; }

# ------------------------------------------------------------------------------
# Function: log_debug
# Purpose.: DEBUG log wrapper
# Args....: $@ - Message
# Returns.: 0 on success
# Output..: Log line to stderr
# ------------------------------------------------------------------------------
log_debug() { log DEBUG "$@"; }

# ------------------------------------------------------------------------------
# Function: log_info
# Purpose.: INFO log wrapper
# Args....: $@ - Message
# Returns.: 0 on success
# Output..: Log line to stderr
# ------------------------------------------------------------------------------
log_info() { log INFO "$@"; }

# ------------------------------------------------------------------------------
# Function: log_warn
# Purpose.: WARN log wrapper
# Args....: $@ - Message
# Returns.: 0 on success
# Output..: Log line to stderr
# ------------------------------------------------------------------------------
log_warn() { log WARN "$@"; }

# ------------------------------------------------------------------------------
# Function: log_error
# Purpose.: ERROR log wrapper
# Args....: $@ - Message
# Returns.: 0 on success
# Output..: Log line to stderr
# ------------------------------------------------------------------------------
log_error() { log ERROR "$@"; }

# ------------------------------------------------------------------------------
# Function: log_fatal
# Purpose.: FATAL log wrapper
# Args....: $@ - Message
# Returns.: Exits on FATAL
# Output..: Log line to stderr
# ------------------------------------------------------------------------------
log_fatal() { log FATAL "$@"; }

# ------------------------------------------------------------------------------
# Function: die
# Purpose.: Exit with error message
# Args....: $1 - Error message
#           $2 - Exit code (optional, default: 1)
# Returns.: Exits with code
# Output..: Error log to stderr
# ------------------------------------------------------------------------------
die() {
    local msg="$1"
    local code="${2:-1}"
    log_error "$msg"
    exit "$code"
}

# =============================================================================
# ERROR HANDLING
# =============================================================================

# ------------------------------------------------------------------------------
# Function: stacktrace
# Purpose.: Print stack trace for debugging
# Args....: None
# Returns.: 0 on success
# Output..: Stack trace to stderr
# ------------------------------------------------------------------------------
stacktrace() {
    local frame=0
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] [ERROR] Stack trace:" >&2
    while caller $frame; do
        ((frame++)) || true
    done | while read -r line func file; do
        echo "[$(date '+%Y-%m-%d %H:%M:%S')] [ERROR]   at ${func}() in ${file}:${line}" >&2
    done
}

# ------------------------------------------------------------------------------
# Function: error_handler
# Purpose.: Global error trap handler
# Args....: None
# Returns.: Exits with error code
# Output..: Error details to stderr
# Notes...: Disables ERR trap to prevent recursion
# ------------------------------------------------------------------------------
error_handler() {
    local exit_code=$?
    local failed_cmd="${BASH_COMMAND}"

    # CRITICAL: Disable ERR trap immediately to prevent infinite recursion
    trap - ERR
    # guarded: without a calling file (bash -c, top level) BASH_SOURCE[1] is
    # unset, and set -u would kill the handler before it reports anything
    local line_num="${BASH_LINENO[0]:-?}"
    local script="${BASH_SOURCE[1]:-$0}"

    # Output directly to stderr to avoid triggering more errors. Name the failed
    # command: a function that returns non-zero is reported at its call site,
    # and the line number alone points at the caller, not the cause
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] [ERROR] Error in ${script} at line ${line_num} (exit code: ${exit_code}): ${failed_cmd}" >&2

    if [[ "${SHOW_STACKTRACE:-true}" == "true" ]]; then
        stacktrace
    fi

    exit "$exit_code"
}

# ------------------------------------------------------------------------------
# Function: cleanup
# Purpose.: Cleanup handler (override in your script)
# Args....: None
# Returns.: 0 on success
# Output..: None
# Notes...: Scripts should define their own cleanup() if needed
# ------------------------------------------------------------------------------
cleanup() {
    # Default cleanup - override in scripts if needed
    :
}

# ------------------------------------------------------------------------------
# Function: setup_error_handling
# Purpose.: Initialize error handling (call in scripts)
# Args....: None
# Returns.: 0 on success
# Output..: None
# ------------------------------------------------------------------------------
setup_error_handling() {
    set -euo pipefail
    set -E # ERR trap inherited by functions

    trap error_handler ERR

    if [[ "${CLEANUP_ON_EXIT}" == "true" ]]; then
        trap cleanup EXIT
    fi
}

# =============================================================================
# VALIDATION & REQUIREMENTS
# =============================================================================

# ------------------------------------------------------------------------------
# Function: require_cmd
# Purpose.: Check if required commands are available
# Args....: $@ - Command names
# Returns.: 0 on success, exits on error
# Output..: Error log on failure
# ------------------------------------------------------------------------------
require_cmd() {
    local missing=()
    for cmd in "$@"; do
        if ! command -v "$cmd" > /dev/null 2>&1; then
            missing+=("$cmd")
        fi
    done

    if [[ ${#missing[@]} -gt 0 ]]; then
        die "Missing required commands: ${missing[*]}"
    fi
}

# ------------------------------------------------------------------------------
# Function: require_var
# Purpose.: Check if required variables are set
# Args....: $@ - Variable names
# Returns.: 0 on success, exits on error
# Output..: Error log on failure
# ------------------------------------------------------------------------------
require_var() {
    local missing=()
    for var in "$@"; do
        if [[ -z "${!var:-}" ]]; then
            missing+=("$var")
        fi
    done

    if [[ ${#missing[@]} -gt 0 ]]; then
        die "Missing required variables: ${missing[*]}"
    fi
}

# =============================================================================
# ARGUMENT PARSING HELPERS
# =============================================================================

# ------------------------------------------------------------------------------
# Function: need_val
# Purpose.: Helper to ensure flag has a value
# Args....: $1 - Flag name (for error message)
#           $2 - Value (to check)
# Returns.: 0 on success, exits on error
# Output..: Error log on failure
# ------------------------------------------------------------------------------
need_val() {
    local flag="$1"
    local val="${2:-}"
    if [[ -z "$val" || "$val" == -* ]]; then
        die "Option ${flag} requires a value"
    fi
}

# ------------------------------------------------------------------------------
# Function: parse_common_opts
# Purpose.: Parse common options that most scripts share
# Args....: $@ - Arguments to parse
# Returns.: 0 on success
# Output..: Sets ARGS array and common globals
# Notes...: Call this FIRST, then parse script-specific args
# ------------------------------------------------------------------------------
parse_common_opts() {
    # Enforce quiet-by-default behavior for every script invocation.
    # Explicit CLI flags (-v/-d/-q) can override this baseline.
    LOG_LEVEL=WARN

    if [[ $# -eq 0 && "${SHOW_USAGE_ON_EMPTY_ARGS}" == "true" ]]; then
        if declare -f usage > /dev/null 2>&1; then
            usage
        else
            die "Help not available"
        fi
    fi

    ARGS=()

    while [[ $# -gt 0 ]]; do
        case "$1" in
            -h | --help)
                if declare -f usage > /dev/null 2>&1; then
                    usage
                else
                    die "Help not available"
                fi
                ;;
            -V | --version)
                echo "${SCRIPT_NAME} ${SCRIPT_VERSION:-unknown}"
                exit 0
                ;;
            -v | --verbose)
                LOG_LEVEL=INFO
                shift
                ;;
            -d | --debug)
                LOG_LEVEL=TRACE
                shift
                ;;
            -q | --quiet)
                LOG_LEVEL=WARN
                shift
                ;;
            -n | --dry-run)
                export DRY_RUN=true
                shift
                ;;
            --log-file)
                need_val "$1" "${2:-}"
                LOG_FILE="$2"
                shift 2
                ;;
            --console-links)
                export DS_CONSOLE_LINKS=true
                shift
                ;;
            --no-color)
                LOG_COLORS=never
                _init_colors
                shift
                ;;
            --)
                shift
                ARGS+=("$@")
                break
                ;;
            *)
                # Not a common option, save for script-specific parsing
                ARGS+=("$1")
                shift
                ;;
        esac
    done
}

# =============================================================================
# CONFIGURATION LOADING
# =============================================================================

# ------------------------------------------------------------------------------
# Function: load_config
# Purpose.: Load configuration from file if exists
# Args....: $1 - Config file path
# Returns.: 0 on success
# Output..: None
# Notes...: Silently skips if file doesn't exist
# ------------------------------------------------------------------------------
load_config() {
    local config_file="$1"

    if [[ -f "$config_file" ]]; then
        # SEC-005: Reject group/world-writable config files (portable BSD+GNU)
        # Resolve symlinks first so find checks the target's permissions, not the
        # symlink itself (macOS symlinks always appear 0777 and cannot be chmod'd)
        local _real_config_file
        _real_config_file=$(realpath "$config_file" 2> /dev/null \
            || readlink -f "$config_file" 2> /dev/null \
            || echo "$config_file")
        if [[ -n "$(find "$_real_config_file" -maxdepth 0 \( -perm -g+w -o -perm -o+w \) 2> /dev/null)" ]]; then
            # ERROR, not WARN: the run goes on without these settings, and
            # LOG_LEVEL=ERROR must not turn that into a silent skip
            log_error "Ignoring group/world-writable config file: $config_file - settings in it (e.g. DS_ROOT_COMP) are NOT applied. Fix: chmod go-w $_real_config_file"
            return 0
        fi
        # SEC-005: Reject config files not owned by root or the invoking user
        local _cfg_owner
        _cfg_owner=$(stat -c "%U" "$config_file" 2> /dev/null || stat -f "%Su" "$config_file" 2> /dev/null || echo "")
        local _invoking_user
        _invoking_user=$(id -un 2> /dev/null || echo "")
        if [[ -n "$_cfg_owner" && -n "$_invoking_user" && "$_cfg_owner" != "root" && "$_cfg_owner" != "$_invoking_user" ]]; then
            log_error "Ignoring config owned by untrusted user '$_cfg_owner' (not root or $_invoking_user): $config_file - settings in it are NOT applied. Fix: chown $_invoking_user $config_file"
            return 0
        fi
        log_debug "Loading config from: $config_file"
        _DATASAFE_CONF_FILES="${_DATASAFE_CONF_FILES:+${_DATASAFE_CONF_FILES} }${config_file}"
        # shellcheck disable=SC1090
        source "$config_file"
        log_info "Config loaded: $config_file"
    fi
    return 0
}

# ------------------------------------------------------------------------------
# Function: init_config
# Purpose.: Initialize configuration cascade (defaults → .env → configs → CLI)
# Args....: $1 - Optional script-specific config file
# Returns.: 0 on success
# Output..: None
# Notes...: Call after setting defaults, before parse_common_opts
#           .env file location: $ODB_DATASAFE_BASE/.env (extension base directory)
# ------------------------------------------------------------------------------
init_config() {
    local script_conf="${1:-}"

    # Determine extension base directory
    local base_dir="${ODB_DATASAFE_BASE:-}"
    if [[ -z "$base_dir" ]]; then
        # Auto-detect: script is in bin/, so base is parent directory
        base_dir="$(cd "${SCRIPT_DIR}/.." && pwd)"
    fi
    export ODB_DATASAFE_BASE="$base_dir"

    # Load .env from extension base directory if exists
    local env_file="${ODB_DATASAFE_BASE}/.env"
    if [[ -f "$env_file" ]]; then
        log_debug "Loading environment from: $env_file"
        load_config "$env_file"
    else
        log_debug "No .env file found at: $env_file (optional)"
    fi

    # Load generic config - check ORADBA_ETC first, then local etc/
    if [[ -n "${ORADBA_ETC:-}" && -f "${ORADBA_ETC}/datasafe.conf" ]]; then
        log_debug "Loading config from ORADBA_ETC: ${ORADBA_ETC}/datasafe.conf"
        load_config "${ORADBA_ETC}/datasafe.conf"
    fi

    local generic_conf="${SCRIPT_DIR}/../etc/datasafe.conf"
    load_config "$generic_conf"

    # Load script-specific config if provided - check ORADBA_ETC first
    if [[ -n "$script_conf" ]]; then
        if [[ -n "${ORADBA_ETC:-}" && -f "${ORADBA_ETC}/${script_conf}" ]]; then
            log_debug "Loading script config from ORADBA_ETC: ${ORADBA_ETC}/${script_conf}"
            load_config "${ORADBA_ETC}/${script_conf}"
        fi

        local specific_conf="${SCRIPT_DIR}/../etc/${script_conf}"
        load_config "$specific_conf"
    fi

    return 0
}

# =============================================================================
# UTILITIES
# =============================================================================

# ------------------------------------------------------------------------------
# Function: confirm
# Purpose.: Ask user for confirmation
# Args....: $1 - Prompt message (optional)
# Returns.: 0 if yes, 1 if no
# Output..: Prompt to stdout
# ------------------------------------------------------------------------------
confirm() {
    local prompt="${1:-Are you sure?}"
    local response

    read -r -p "${prompt} [y/N] " response
    case "$response" in
        [yY][eE][sS] | [yY])
            return 0
            ;;
        *)
            return 1
            ;;
    esac
}

# ------------------------------------------------------------------------------
# Function: is_ocid
# Purpose.: Check if string is an OCID
# Args....: $1 - String to check
# Returns.: 0 if OCID, 1 if not
# Output..: None
# ------------------------------------------------------------------------------
is_ocid() {
    [[ "$1" =~ ^ocid1\. ]]
}

# ------------------------------------------------------------------------------
# Function: oci_console_url
# Purpose.: Build the OCI Console link for a resource from its OCID
# Args....: $1 - Resource OCID
#           $2 - Region identifier (optional; default: region segment of the
#                OCID, then OCI_CLI_REGION)
# Returns.: 0 link printed, 1 no link (not an OCID, unknown resource type or
#           no region known)
# Output..: URL on stdout, nothing when there is no link
# Notes...: Table-driven by resource type (second OCID segment). An unknown
#           type yields no link - a wrong link is worse than none.
# ------------------------------------------------------------------------------
oci_console_url() {
    local ocid="${1:-}" region="${2:-}"
    is_ocid "$ocid" || return 1

    local -a parts=()
    IFS='.' read -r -a parts <<< "$ocid"
    local rtype="${parts[1]:-}"
    [[ -z "$region" ]] && region="${parts[3]:-}"
    [[ -z "$region" && -n "${OCI_CLI_REGION:-}" ]] && region="$OCI_CLI_REGION"
    [[ -n "$region" && "$region" =~ ^[a-z0-9-]+$ ]] || return 1

    local path
    case "$rtype" in
        datasafetargetdatabase) path="data-safe/target-databases" ;;
        compartment) path="identity/compartments" ;;
        instance) path="compute/instances" ;;
        *) return 1 ;;
    esac
    printf 'https://cloud.oracle.com/%s/%s?region=%s\n' "$path" "$ocid" "$region"
}

# ------------------------------------------------------------------------------
# Function: console_links_enabled
# Purpose.: Check whether console links are switched on (--console-links or
#           DS_CONSOLE_LINKS)
# Args....: None
# Returns.: 0 on, 1 off; unknown values are an error (exit)
# Output..: None
# ------------------------------------------------------------------------------
console_links_enabled() {
    case "${DS_CONSOLE_LINKS:-false}" in
        1 | [Tt][Rr][Uu][Ee] | [Yy][Ee][Ss]) return 0 ;;
        0 | [Ff][Aa][Ll][Ss][Ee] | [Nn][Oo] | "") return 1 ;;
        *) die "Invalid DS_CONSOLE_LINKS: ${DS_CONSOLE_LINKS} (use true or false)" ;;
    esac
}

# ------------------------------------------------------------------------------
# Function: console_link_for
# Purpose.: Console link for an OCID when links are enabled
# Args....: $1 - Resource OCID
# Returns.: 0 always (empty output = no link)
# Output..: URL or empty string
# ------------------------------------------------------------------------------
console_link_for() {
    console_links_enabled || return 0
    oci_console_url "$1" || true
}

# ------------------------------------------------------------------------------
# Function: console_links_annotate
# Purpose.: Add a "console-url" field to every object of a JSON array
# Args....: $1 - Name of the field holding the OCID
#           stdin - JSON array of objects
# Returns.: 0 on success
# Output..: JSON array on stdout; unchanged when links are off. An object
#           without a link gets "" (unknown type or no OCID).
# Notes...: The OCID-to-URL map goes to jq via process substitution, not
#           --argjson: a large fleet exceeds the per-argument limit.
# ------------------------------------------------------------------------------
console_links_annotate() {
    local field="$1" json
    json=$(cat)
    if ! console_links_enabled; then
        printf '%s\n' "$json"
        return 0
    fi
    local id url map=""
    while IFS= read -r id; do
        url=$(oci_console_url "$id" || true)
        [[ -n "$url" ]] && map+="${id}"$'\t'"${url}"$'\n'
    done < <(jq -r --arg f "$field" '[.[][$f] // empty] | unique | .[]' <<< "$json")
    jq --arg f "$field" \
        --slurpfile m <(printf '%s' "$map" | jq -R -s -c 'split("\n") | map(select(length > 0) | split("\t") | {(.[0]): .[1]}) | add // {}') \
        '[.[] | . + {"console-url": ($m[0][.[$f] // ""] // "")}]' <<< "$json"
}

# ------------------------------------------------------------------------------
# Function: decode_base64_file
# Purpose.: Decode base64 file content to stdout
# Args....: $1 - Base64 file path
# Returns.: 0 on success, 1 on decode failure
# Output..: Decoded content to stdout
# ------------------------------------------------------------------------------
decode_base64_file() {
    local file="$1"
    local decoded=""

    if decoded=$(base64 --decode < "$file" 2> /dev/null); then
        printf '%s' "$decoded"
        return 0
    fi

    if decoded=$(base64 -d < "$file" 2> /dev/null); then
        printf '%s' "$decoded"
        return 0
    fi

    if decoded=$(base64 -D < "$file" 2> /dev/null); then
        printf '%s' "$decoded"
        return 0
    fi

    return 1
}

# ------------------------------------------------------------------------------
# Function: decode_base64_string
# Purpose.: Decode base64 string content to stdout
# Args....: $1 - Base64 string
# Returns.: 0 on success, 1 on decode failure
# Output..: Decoded content to stdout
# ------------------------------------------------------------------------------
decode_base64_string() {
    local input="$1"
    local decoded=""

    if decoded=$(printf '%s' "$input" | base64 --decode 2> /dev/null); then
        printf '%s' "$decoded"
        return 0
    fi

    if decoded=$(printf '%s' "$input" | base64 -d 2> /dev/null); then
        printf '%s' "$decoded"
        return 0
    fi

    if decoded=$(printf '%s' "$input" | base64 -D 2> /dev/null); then
        printf '%s' "$decoded"
        return 0
    fi

    return 1
}

# ------------------------------------------------------------------------------
# Function: is_base64_string
# Purpose.: Check whether input looks like valid base64 text
# Args....: $1 - Input string
# Returns.: 0 if base64-like and decodable, 1 otherwise
# Output..: None
# ------------------------------------------------------------------------------
is_base64_string() {
    local input="$1"
    local normalized decoded

    [[ -n "$input" ]] || return 1

    normalized=$(printf '%s' "$input" | tr -d '[:space:]')
    [[ -n "$normalized" ]] || return 1
    [[ "$normalized" =~ ^[A-Za-z0-9+/=]+$ ]] || return 1
    [[ $((${#normalized} % 4)) -eq 0 ]] || return 1

    decoded=$(decode_base64_string "$normalized") || return 1
    [[ -n "$decoded" ]] || return 1

    return 0
}

# ------------------------------------------------------------------------------
# Function: trim_trailing_crlf
# Purpose.: Trim accidental trailing CR/LF characters from a value
# Args....: $1 - Input value
# Returns.: 0 on success
# Output..: Normalized value to stdout
# Notes...: Preserves internal whitespace and non-trailing newlines
# ------------------------------------------------------------------------------
trim_trailing_crlf() {
    local value="$1"

    while [[ "$value" == *$'\n' || "$value" == *$'\r' ]]; do
        value="${value%$'\n'}"
        value="${value%$'\r'}"
    done

    printf '%s' "$value"
}

# ------------------------------------------------------------------------------
# Function: normalize_secret_value
# Purpose.: Normalize secret input from cli/env/file payload
# Args....: $1 - Secret value (plain or base64)
# Returns.: 0 on success, 1 on decode failure
# Output..: Normalized secret value to stdout
# Notes...: Decodes base64-like input and trims trailing CR/LF characters
# ------------------------------------------------------------------------------
normalize_secret_value() {
    local input="$1"
    local value="$input"

    if [[ -n "$value" ]] && is_base64_string "$value"; then
        value=$(decode_base64_string "$value") || return 1
    fi

    value=$(trim_trailing_crlf "$value")
    printf '%s' "$value"
}

# ------------------------------------------------------------------------------
# Function: find_password_file
# Purpose.: Locate password file by explicit path or username pattern
# Args....: $1 - Username
#           $2 - Explicit file path (optional)
# Returns.: 0 on success, 1 if not found
# Output..: Resolved file path to stdout
# Notes...: Searches ORADBA_ETC first, then $ODB_DATASAFE_BASE/etc
# ------------------------------------------------------------------------------
find_password_file() {
    local username="$1"
    local explicit_file="${2:-}"
    local filename="${username}_pwd.b64"

    if [[ -n "$explicit_file" ]]; then
        [[ -f "$explicit_file" ]] && {
            echo "$explicit_file"
            return 0
        }
        return 1
    fi

    if [[ -n "${ORADBA_ETC:-}" && -f "${ORADBA_ETC}/${filename}" ]]; then
        echo "${ORADBA_ETC}/${filename}"
        return 0
    fi

    if [[ -n "${ODB_DATASAFE_BASE:-}" && -f "${ODB_DATASAFE_BASE}/etc/${filename}" ]]; then
        echo "${ODB_DATASAFE_BASE}/etc/${filename}"
        return 0
    fi

    return 1
}

# =============================================================================
# INITIALIZATION
# =============================================================================

# Auto-initialize error handling if not explicitly disabled
# NOTE: Scripts using --help or early exits should set AUTO_ERROR_HANDLING=false
# before sourcing this library, or call setup_error_handling() manually after
# initialization is complete.
if [[ "${AUTO_ERROR_HANDLING:-false}" == "true" ]]; then
    setup_error_handling
fi

# common.sh loaded (v4.0.0)
