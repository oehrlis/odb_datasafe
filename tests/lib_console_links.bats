#!/usr/bin/env bats

setup() {
    REPO_ROOT="$(cd "$(dirname "${BATS_TEST_FILENAME}")/.." && pwd)"
    export REPO_ROOT
    # shellcheck disable=SC1091
    source "${REPO_ROOT}/lib/common.sh"
    unset OCI_CLI_REGION DS_CONSOLE_LINKS
    T_OCID="ocid1.datasafetargetdatabase.oc1.eu-frankfurt-1.aaaaexample"
}

@test "oci_console_url: Data Safe target uses the region from the OCID" {
    run oci_console_url "$T_OCID"
    [ "$status" -eq 0 ]
    [ "$output" = "https://cloud.oracle.com/data-safe/target-databases/${T_OCID}?region=eu-frankfurt-1" ]
}

@test "oci_console_url: explicit region wins over the OCID region" {
    run oci_console_url "$T_OCID" eu-zurich-1
    [ "$output" = "https://cloud.oracle.com/data-safe/target-databases/${T_OCID}?region=eu-zurich-1" ]
}

@test "oci_console_url: empty OCID region falls back to OCI_CLI_REGION" {
    OCI_CLI_REGION=eu-zurich-1 run oci_console_url "ocid1.compartment.oc1..aaaaexample"
    [ "$status" -eq 0 ]
    [ "$output" = "https://cloud.oracle.com/identity/compartments/ocid1.compartment.oc1..aaaaexample?region=eu-zurich-1" ]
}

@test "oci_console_url: compute instance" {
    run oci_console_url "ocid1.instance.oc1.eu-zurich-1.aaaaexample"
    [ "$output" = "https://cloud.oracle.com/compute/instances/ocid1.instance.oc1.eu-zurich-1.aaaaexample?region=eu-zurich-1" ]
}

@test "oci_console_url: unknown resource type gives no link" {
    run oci_console_url "ocid1.somethingnew.oc1.eu-zurich-1.aaaaexample"
    [ "$status" -eq 1 ]
    [ -z "$output" ]
}

@test "oci_console_url: no region known gives no link" {
    run oci_console_url "ocid1.datasafetargetdatabase.oc1..aaaaexample"
    [ "$status" -eq 1 ]
    [ -z "$output" ]
}

@test "oci_console_url: non-OCID gives no link" {
    run oci_console_url "my-target" eu-zurich-1
    [ "$status" -eq 1 ]
    [ -z "$output" ]
}

@test "console_link_for: empty while switched off, link when on" {
    run console_link_for "$T_OCID"
    [ -z "$output" ]
    DS_CONSOLE_LINKS=true run console_link_for "$T_OCID"
    [[ "$output" == https://cloud.oracle.com/data-safe/target-databases/* ]]
}

@test "console_links_enabled: unknown value is an error" {
    DS_CONSOLE_LINKS=maybe run console_links_enabled
    [ "$status" -ne 0 ]
}

@test "console_links_annotate: adds console-url, empty for unknown types" {
    export DS_CONSOLE_LINKS=true
    run bash -c "source '${REPO_ROOT}/lib/common.sh'; printf '%s' '[{\"id\":\"${T_OCID}\"},{\"id\":\"ocid1.nope.oc1.eu-zurich-1.x\"}]' | console_links_annotate id | jq -c '[.[][\"console-url\"]]'"
    [ "$status" -eq 0 ]
    [[ "$output" == '["https://cloud.oracle.com/data-safe/target-databases/'*'",""]' ]]
}

@test "console_links_annotate: unchanged while switched off" {
    run bash -c "source '${REPO_ROOT}/lib/common.sh'; printf '%s' '[{\"id\":\"${T_OCID}\"}]' | console_links_annotate id | jq -c '.'"
    [ "$output" = "[{\"id\":\"${T_OCID}\"}]" ]
}
