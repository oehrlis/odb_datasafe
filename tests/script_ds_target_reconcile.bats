#!/usr/bin/env bats
# Test suite for bin/ds_target_reconcile.sh (phase 1, read-only, mocked OCI CLI)

setup() {
    REPO_ROOT="$(cd "$(dirname "${BATS_TEST_FILENAME}")/.." && pwd)"
    export REPO_ROOT
    export BIN_DIR="${REPO_ROOT}/bin"
    export TEST_BIN_DIR="${BATS_TEST_TMPDIR}/bin"
    mkdir -p "${TEST_BIN_DIR}"
    export PATH="${TEST_BIN_DIR}:${PATH}"
    export TMPDIR="${BATS_TEST_TMPDIR}"
    export DS_TARGET_CACHE_TTL=0
    export OCI_CLI_PROFILE="" OCI_CLI_REGION="" OCI_CLI_CONFIG_FILE=""
    export COMP="ocid1.compartment.oc1..prod"
    export CALL_LOG="${BATS_TEST_TMPDIR}/oci_calls.log"
    export TARGETS_FILE="${BATS_TEST_TMPDIR}/targets.json"
    export OCI_FAIL=""

    cat > "${TARGETS_FILE}" <<'JSON'
{"data":[
 {"id":"ocid1.datasafetargetdatabase.oc1..t1","display-name":"PRODDB01","lifecycle-state":"ACTIVE","compartment-id":"ocid1.compartment.oc1..prod"},
 {"id":"ocid1.datasafetargetdatabase.oc1..t2","display-name":"proddb02","lifecycle-state":"NEEDS_ATTENTION","compartment-id":"ocid1.compartment.oc1..prod"},
 {"id":"ocid1.datasafetargetdatabase.oc1..t3","display-name":"OLDDB09","lifecycle-state":"ACTIVE","compartment-id":"ocid1.compartment.oc1..prod"},
 {"id":"ocid1.datasafetargetdatabase.oc1..t4","display-name":"TEST_X1","lifecycle-state":"ACTIVE","compartment-id":"ocid1.compartment.oc1..other"},
 {"id":"ocid1.datasafetargetdatabase.oc1..t5","display-name":"GONEDB","lifecycle-state":"DELETED","compartment-id":"ocid1.compartment.oc1..prod"}
]}
JSON

    cat > "${TEST_BIN_DIR}/oci" <<'MOCK'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "${CALL_LOG}"
case "$*" in
    *--version*) echo "3.0.0"; exit 0 ;;
    *"data-safe target-database list"*)
        if [[ -n "${OCI_FAIL}" ]]; then
            echo 'ServiceError: {"code": "NotAuthorizedOrNotFound", "message": "denied", "status": 404}' >&2
            exit 1
        fi
        cat "${TARGETS_FILE}"; exit 0 ;;
esac
printf '{"data":[]}\n'
MOCK
    chmod +x "${TEST_BIN_DIR}/oci"
    printf 'PRODDB01\nPRODDB02\nPRODDB03\nTEST_X1 ocid1.compartment.oc1..prod\n' > "${BATS_TEST_TMPDIR}/exp.txt"
}

rec() { "${BIN_DIR}/ds_target_reconcile.sh" -c "${COMP}" "$@"; }

@test "--help exits 0 and documents the options" {
    run "${BIN_DIR}/ds_target_reconcile.sh" --help
    [ "$status" -eq 0 ]
    [[ "$output" == *"--expected-file FILE"* ]]
    [[ "$output" == *"--plan-script FILE"* ]]
    [[ "$output" == *"--no-move-detection"* ]]
}

@test "no arguments shows usage, unknown option fails" {
    run "${BIN_DIR}/ds_target_reconcile.sh"
    [ "$status" -eq 0 ]
    run "${BIN_DIR}/ds_target_reconcile.sh" --nope
    [ "$status" -ne 0 ]
}

@test "missing expected set is an input error" {
    run rec
    [ "$status" -eq 1 ]
    [[ "$output" == *"expected set is required"* ]]
}

@test "reports missing, orphaned and moved; deleted targets count as unregistered" {
    run rec --expected-file "${BATS_TEST_TMPDIR}/exp.txt" -o json
    [ "$status" -eq 0 ]
    json="${output#*\{}"; json="{${json}"
    [ "$(jq -c '[.missing[].name]' <<< "$json")" = '["PRODDB03"]' ]
    [ "$(jq -c '[.orphaned[].name]' <<< "$json")" = '["OLDDB09"]' ]
    [ "$(jq -c '[.moved[].name]' <<< "$json")" = '["TEST_X1"]' ]
    [ "$(jq -c '[.not_active[].name]' <<< "$json")" = '["proddb02"]' ]
}

@test "names compare case-insensitively" {
    run rec --expected-list "proddb01,PRODDB02,PRODDB03,TEST_X1,OLDDB09" -o csv
    [ "$status" -eq 0 ]
    [[ "$output" != *"orphaned"* ]]
    [[ "$output" == *"\"missing\",\"PRODDB03\""* ]]
}

@test "--no-move-detection suppresses moved" {
    run rec --expected-file "${BATS_TEST_TMPDIR}/exp.txt" --no-move-detection -o csv
    [ "$status" -eq 0 ]
    [[ "$output" != *"moved"* ]]
}

@test "ignore file with wildcards removes orphans and missing names" {
    printf '# test targets\nTEST_*\nOLDDB0?\n' > "${BATS_TEST_TMPDIR}/ign.txt"
    run rec --expected-file "${BATS_TEST_TMPDIR}/exp.txt" --ignore-file "${BATS_TEST_TMPDIR}/ign.txt" -o csv
    [ "$status" -eq 0 ]
    [[ "$output" != *"OLDDB09"* ]]
    [[ "$output" != *"TEST_X1"* ]]
    [[ "$output" == *"PRODDB03"* ]]
}

@test "--filter limits expected and registered names" {
    run rec --expected-file "${BATS_TEST_TMPDIR}/exp.txt" --filter '^PRODDB0[13]$' -o csv
    [ "$status" -eq 0 ]
    [[ "$output" == *"PRODDB03"* ]]
    [[ "$output" != *"OLDDB09"* ]]
}

@test "expected set from stdin" {
    run bash -c "printf 'PRODDB01\n' | '${BIN_DIR}/ds_target_reconcile.sh' -c '${COMP}' --expected-file - -o csv"
    [ "$status" -eq 0 ]
    [[ "$output" == *"\"orphaned\",\"proddb02\""* ]]
}

@test "empty expected set is refused" {
    printf '# nothing\n\n' > "${BATS_TEST_TMPDIR}/empty.txt"
    run rec --expected-file "${BATS_TEST_TMPDIR}/empty.txt"
    [ "$status" -eq 1 ]
    [[ "$output" == *"empty"* ]]
}

@test "bad compartment column is refused" {
    printf 'DB1 notanocid\n' > "${BATS_TEST_TMPDIR}/bad.txt"
    run rec --expected-file "${BATS_TEST_TMPDIR}/bad.txt"
    [ "$status" -eq 1 ]
}

@test "OCI authorization error: exit 2, no report" {
    export OCI_FAIL=1
    run rec --expected-file "${BATS_TEST_TMPDIR}/exp.txt"
    [ "$status" -eq 2 ]
    [[ "$output" == *"NotAuthorizedOrNotFound"* ]]
    [[ "$output" == *"no report"* ]]
    [[ "$output" != *"Missing (expected"* ]]
}

@test "table report names scope and the visibility caveat" {
    run rec --expected-file "${BATS_TEST_TMPDIR}/exp.txt"
    [ "$status" -eq 0 ]
    [[ "$output" == *"including subtree"* ]]
    [[ "$output" == *"can read"* ]]
    [[ "$output" == *"Missing (expected, not registered): 1"* ]]
}

@test "zero visible targets is flagged, not reported as clean" {
    echo '{"data":[]}' > "${TARGETS_FILE}"
    run rec --expected-file "${BATS_TEST_TMPDIR}/exp.txt"
    [ "$status" -eq 0 ]
    [[ "$output" == *"WARNING: no registered target is visible"* ]]
}

@test "--plan-script writes dry-run delete commands and never calls delete" {
    run rec --expected-file "${BATS_TEST_TMPDIR}/exp.txt" --plan-delete --plan-script "${BATS_TEST_TMPDIR}/plan.sh"
    [ "$status" -eq 0 ]
    [[ "$output" == *"ds_target_delete.sh --dry-run -T ocid1.datasafetargetdatabase.oc1..t3"* ]]
    grep -q 'ds_target_delete.sh --dry-run -T ocid1.datasafetargetdatabase.oc1..t3' "${BATS_TEST_TMPDIR}/plan.sh"
    run grep -E "delete|register|move" "${CALL_LOG}"
    [ "$status" -eq 1 ]
}

@test "only read calls reach the OCI CLI" {
    run rec --expected-file "${BATS_TEST_TMPDIR}/exp.txt"
    [ "$status" -eq 0 ]
    run grep -E "create|delete|update|register|change-|move|activate" "${CALL_LOG}"
    [ "$status" -eq 1 ]
    grep -q "target-database list" "${CALL_LOG}"
}

@test "--input-json works offline" {
    run "${BIN_DIR}/ds_target_reconcile.sh" --input-json "${TARGETS_FILE}" --expected-list PRODDB01 -o csv
    [ "$status" -eq 0 ]
    [[ "$output" == *"orphaned"* ]]
}
