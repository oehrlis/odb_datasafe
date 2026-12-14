#!/usr/bin/env bats
# ------------------------------------------------------------------------------
# OraDBA - Oracle Database Infrastructure and Security, 5630 Muri, Switzerland
# ------------------------------------------------------------------------------
# Test Suite.: script_version_source.bats
# Author.....: Stefan Oehrli (oes) stefan.oehrli@oradba.ch
# Date.......: 2026.12.14
# Purpose....: SCRIPT_VERSION comes from .extension, no stale fallback (#28)
# License....: Apache License Version 2.0
# ------------------------------------------------------------------------------

setup() {
    REPO_ROOT="$(cd "$(dirname "${BATS_TEST_FILENAME}")/.." && pwd)"
    VERSION="$(tr -d '[:space:]' < "${REPO_ROOT}/VERSION")"
}

@test "no script carries a literal version fallback or a hard-coded version" {
    # install_datasafe_service.sh is a standalone installer with its own version
    run grep -nE "SCRIPT_VERSION=.*\|\| echo '|SCRIPT_VERSION=\"v?[0-9]+\.[0-9]+" "${REPO_ROOT}"/bin/*.sh
    [ "$status" -eq 1 ] || [[ "$output" == *"install_datasafe_service.sh"* && "${#lines[@]}" -eq 1 ]]
}

@test "--version prints the .extension version" {
    run "${REPO_ROOT}/bin/ds_database_prereqs.sh" --version
    [[ "$output" == *"${VERSION}"* ]]
}

@test "without .extension the version is unknown, not a stale literal" {
    local copy="${BATS_TEST_TMPDIR}/ext"
    mkdir -p "${copy}"
    cp -R "${REPO_ROOT}/bin" "${REPO_ROOT}/lib" "${copy}/"
    run "${copy}/bin/ds_database_prereqs.sh" --version
    [[ "$output" == *"unknown"* ]]
    [[ "$output" != *"0.19"* ]]
}
