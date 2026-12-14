#!/usr/bin/env bats
# ------------------------------------------------------------------------------
# OraDBA - Oracle Database Infrastructure and Security, 5630 Muri, Switzerland
# ------------------------------------------------------------------------------
# Test Suite.: script_header_version.bats
# Author.....: Stefan Oehrli (oes) stefan.oehrli@oradba.ch
# Date.......: 2026.12.14
# Purpose....: Tests for scripts/header_version.sh (header version vs VERSION)
# License....: Apache License Version 2.0
# ------------------------------------------------------------------------------

setup() {
    REPO_ROOT="$(cd "$(dirname "${BATS_TEST_FILENAME}")/.." && pwd)"
    TOOL="${REPO_ROOT}/scripts/header_version.sh"
    ROOT="${BATS_TEST_TMPDIR}/repo"
    mkdir -p "${ROOT}/bin" "${ROOT}/lib"
    echo "2.3.4" > "${ROOT}/VERSION"
    printf '#!/usr/bin/env bash\n# Name.......: a.sh\n# Version....: v0.19.1\n# Purpose....: x\necho "# Version....: v9"\n' \
        > "${ROOT}/bin/a.sh"
    printf '#!/usr/bin/env bash\n# Version....: v2.3.4\n' > "${ROOT}/lib/b.sh"
}

@test "header_version: the repository itself is in sync" {
    run "${TOOL}"
    [ "$status" -eq 0 ]
    [[ "$output" == *"0 stale, 0 without header version"* ]]
}

@test "header_version: --check names a stale file and fails" {
    run "${TOOL}" --root "${ROOT}"
    [ "$status" -eq 1 ]
    [[ "$output" == *"stale header version: bin/a.sh (v0.19.1, VERSION is v2.3.4)"* ]]
    [[ "$output" != *"lib/b.sh"* ]]
    [[ "$output" == *"2 files checked, 1 stale"* ]]
}

@test "header_version: --fix --dry-run changes nothing" {
    run "${TOOL}" --root "${ROOT}" --fix --dry-run
    [ "$status" -eq 0 ]
    [[ "$output" == *"would set bin/a.sh: v0.19.1 -> v2.3.4"* ]]
    run grep -c 'v0.19.1' "${ROOT}/bin/a.sh"
    [ "$output" -eq 1 ]
}

@test "header_version: --fix sets only the header line, then --check passes" {
    cp "${ROOT}/bin/a.sh" "${BATS_TEST_TMPDIR}/a.before"
    run "${TOOL}" --root "${ROOT}" --fix
    [ "$status" -eq 0 ]
    [[ "$output" == *"set bin/a.sh: v0.19.1 -> v2.3.4"* ]]
    run diff "${BATS_TEST_TMPDIR}/a.before" "${ROOT}/bin/a.sh"
    [ "${lines[1]}" = "< # Version....: v0.19.1" ]
    [ "${lines[3]}" = "> # Version....: v2.3.4" ]
    [ "${#lines[@]}" -eq 4 ]
    run "${TOOL}" --root "${ROOT}"
    [ "$status" -eq 0 ]
}

@test "header_version: a script without header version fails, --fix does not invent one" {
    printf '#!/usr/bin/env bash\necho hi\n' > "${ROOT}/bin/c.sh"
    run "${TOOL}" --root "${ROOT}" --fix
    [ "$status" -eq 1 ]
    [[ "$output" == *"missing header version: bin/c.sh"* ]]
    run grep -c 'Version' "${ROOT}/bin/c.sh"
    [ "$output" -eq 0 ]
}

@test "header_version: bad input is an error, never a silent pass" {
    run "${TOOL}" --root "${ROOT}" --dry-run
    [ "$status" -eq 1 ]
    [[ "$output" == *"--dry-run only goes with --fix"* ]]
    run "${TOOL}" --root "${ROOT}" --bogus
    [ "$status" -eq 1 ]
    echo "1.2" > "${ROOT}/VERSION"
    run "${TOOL}" --root "${ROOT}"
    [ "$status" -eq 1 ]
    [[ "$output" == *"is not X.Y.Z"* ]]
    run "${TOOL}" --root "${BATS_TEST_TMPDIR}/empty"
    [ "$status" -eq 1 ]
    mkdir -p "${BATS_TEST_TMPDIR}/nofiles"
    echo "1.0.0" > "${BATS_TEST_TMPDIR}/nofiles/VERSION"
    run "${TOOL}" --root "${BATS_TEST_TMPDIR}/nofiles"
    [ "$status" -eq 1 ]
    [[ "$output" == *"nothing checked"* ]]
}
