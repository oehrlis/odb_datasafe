#!/usr/bin/env bats

setup() {
    export REPO_ROOT="$(cd "$(dirname "${BATS_TEST_FILENAME}")/.." && pwd)"
    export BIN_DIR="${REPO_ROOT}/bin"
}

@test "ds_tg_report.sh help includes input-json options" {
    run "${BIN_DIR}/ds_tg_report.sh" --help
    [ "$status" -eq 0 ]
    [[ "$output" == *"--input-json FILE"* ]]
    [[ "$output" == *"--save-json FILE"* ]]
}

@test "ds_tg_report.sh runs from input-json" {
    local sample_json="${BATS_TEST_TMPDIR}/tg_report_input.json"

    cat > "$sample_json" <<'JSON'
{"data":[
  {"id":"ocid1.datasafetarget.oc1..t1","display-name":"db1","lifecycle-state":"ACTIVE","defined-tags":{"DBSec":{"Environment":"prod","ContainerStage":"app","ContainerType":"db","Classification":"internal"}}},
  {"id":"ocid1.datasafetarget.oc1..t2","display-name":"db2","lifecycle-state":"ACTIVE","defined-tags":{}}
]}
JSON

    run "${BIN_DIR}/ds_tg_report.sh" --input-json "$sample_json" -r missing -f table
    [ "$status" -eq 0 ]
    [[ "$output" == *"db2"* ]]
}

@test "ds_tg_report.sh --console-links adds a console-url to the tag overview" {
    local sample_json="${BATS_TEST_TMPDIR}/tg_report_links.json"
    cat > "$sample_json" <<'JSON'
{"data":[
  {"id":"ocid1.datasafetargetdatabase.oc1.eu-zurich-1.aaaaexample","display-name":"db1","lifecycle-state":"ACTIVE","defined-tags":{"DBSec":{"Environment":"prod"}}}
]}
JSON
    run bash -c '"$1" --input-json "$2" -r tags -f csv --console-links 2> /dev/null' _ "${BIN_DIR}/ds_tg_report.sh" "$sample_json"
    [ "$status" -eq 0 ]
    [[ "$output" == *"Classification,Console URL"* ]]
    [[ "$output" == *"https://cloud.oracle.com/data-safe/target-databases/ocid1.datasafetargetdatabase.oc1.eu-zurich-1.aaaaexample?region=eu-zurich-1"* ]]

    run bash -c '"$1" --input-json "$2" -r tags -f csv 2> /dev/null' _ "${BIN_DIR}/ds_tg_report.sh" "$sample_json"
    [ "$status" -eq 0 ]
    [[ "$output" != *"Console URL"* ]]
}
