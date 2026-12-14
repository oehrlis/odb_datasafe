#!/usr/bin/env bash
# ------------------------------------------------------------------------------
# OraDBA - Oracle Database Infrastructure and Security, 5630 Muri, Switzerland
# ------------------------------------------------------------------------------
# Name.......: header_version.sh
# Author.....: Stefan Oehrli (oes) stefan.oehrli@oradba.ch
# Editor.....: Stefan Oehrli
# Date.......: 2026.12.14
# Version....: v1.4.0
# Purpose....: Check or set the "# Version....:" header line of the scripts in
#              bin/ and lib/ against the VERSION file (scripts/ holds build
#              helpers without OraDBA header)
# Notes......: The header version is the release the file ships with. The
#              runtime version comes from .extension, so the header is
#              documentation only - this script keeps it from going stale
#              (31 scripts stayed on v0.19.1 through release 1.3.2).
#              make check-header-version (part of make lint) runs --check,
#              make sync-header-version and the version-bump targets run --fix.
# License....: Apache License Version 2.0
# ------------------------------------------------------------------------------

set -euo pipefail

SCRIPT_NAME="${0##*/}"
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MODE="check"
DRY_RUN=false

usage() {
    cat << EOF
Usage: ${SCRIPT_NAME} [--check | --fix [--dry-run]] [--root DIR] [--help]

Compare the "# Version....:" header line of every *.sh in bin/ and lib/
with VERSION (as v<VERSION>).

    --check       List files whose header version differs; exit 1 if any
                  (default)
    --fix         Set the header version of those files to v<VERSION>
    --dry-run     With --fix: only list what would change
    --root DIR    Repository root (default: ${ROOT_DIR})
    -h, --help    Show this help

A file without a header version line is listed and fails --check; --fix does
not add one (the header layout is the author's).
EOF
    exit 0
}

die() {
    echo "ERROR: $*" >&2
    exit 1
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --check)
            MODE="check"
            shift
            ;;
        --fix)
            MODE="fix"
            shift
            ;;
        --dry-run)
            DRY_RUN=true
            shift
            ;;
        --root)
            [[ $# -ge 2 && -n "${2:-}" ]] || die "--root needs a directory"
            ROOT_DIR="$2"
            shift 2
            ;;
        -h | --help) usage ;;
        *) die "Unknown option: $1 (${SCRIPT_NAME} --help)" ;;
    esac
done

[[ "${DRY_RUN}" == true && "${MODE}" != "fix" ]] && die "--dry-run only goes with --fix"
[[ -f "${ROOT_DIR}/VERSION" ]] || die "VERSION not found in ${ROOT_DIR}"
version="$(tr -d '[:space:]' < "${ROOT_DIR}/VERSION")"
[[ "${version}" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "VERSION '${version}' is not X.Y.Z"
want="v${version}"

files=()
while IFS= read -r -d '' file; do
    files+=("${file}")
done < <(find "${ROOT_DIR}/bin" "${ROOT_DIR}/lib" -name '*.sh' -type f -print0 2> /dev/null | sort -z)
((${#files[@]} > 0)) || die "No *.sh below ${ROOT_DIR}/bin or lib - nothing checked"

stale=0
missing=0
fixed=0
for file in "${files[@]}"; do
    rel="${file#"${ROOT_DIR}"/}"
    line="$(grep -m1 -E '^# Version\.+:' "${file}" || true)"
    if [[ -z "${line}" ]]; then
        echo "missing header version: ${rel}" >&2
        missing=$((missing + 1))
        continue
    fi
    have="${line#*:}"
    have="${have//[[:space:]]/}"
    [[ "${have}" == "${want}" ]] && continue
    stale=$((stale + 1))
    if [[ "${MODE}" == "check" ]]; then
        echo "stale header version: ${rel} (${have}, VERSION is ${want})" >&2
    elif [[ "${DRY_RUN}" == true ]]; then
        echo "would set ${rel}: ${have} -> ${want}"
    else
        WANT="${want}" perl -pi -e 's/^(# Version\.+:\s*)\S+\s*$/$1$ENV{WANT}\n/ if !$done && /^# Version\.+:/ && ($done = 1)' "${file}"
        echo "set ${rel}: ${have} -> ${want}"
        fixed=$((fixed + 1))
    fi
done

echo "${#files[@]} files checked, ${stale} stale, ${missing} without header version, ${fixed} set to ${want}"
if [[ "${MODE}" == "check" ]] && ((stale + missing > 0)); then
    echo "Run: make sync-header-version" >&2
    exit 1
fi
if ((missing > 0)); then
    exit 1
fi
exit 0
