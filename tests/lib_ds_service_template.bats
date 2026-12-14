#!/usr/bin/env bats
# ------------------------------------------------------------------------------
# OraDBA - Oracle Database Infrastructure and Security, 5630 Muri, Switzerland
# ------------------------------------------------------------------------------
# Test Suite.: lib_ds_service_template.bats
# Purpose....: Service name derivation shared by ds_target_register.sh and
#              ds_target_update_service.sh (SERVICE_TEMPLATE, ROOT_SERVICE_TEMPLATE)
# License....: Apache License Version 2.0
# ------------------------------------------------------------------------------

setup() {
    REPO_ROOT="$(cd "$(dirname "${BATS_TEST_FILENAME}")/.." && pwd)"
    export REPO_ROOT
    export LIB_DIR="${REPO_ROOT}/lib"
    # shellcheck disable=SC1091
    source "${LIB_DIR}/ds_lib.sh"
    unset SERVICE_TEMPLATE ROOT_SERVICE_TEMPLATE DB_DOMAIN
}

@test "ds_derive_service_name: default template for a PDB" {
    run ds_derive_service_name false "" CDB01 PDB1
    [ "$status" -eq 0 ]
    [ "$output" = "pdb1_exa.oradba.ch" ]
}

@test "ds_derive_service_name: SERVICE_TEMPLATE and DB_DOMAIN set" {
    SERVICE_TEMPLATE='{PDB}.{domain}' DB_DOMAIN=example.org run ds_derive_service_name false "" CDB01 pdb1
    [ "$status" -eq 0 ]
    [ "$output" = "PDB1.example.org" ]
}

@test "ds_derive_service_name: cluster and sid placeholders" {
    SERVICE_TEMPLATE='{cluster}-{sid}-{pdb}' run ds_derive_service_name false Exa1 Cdb01 Pdb1
    [ "$status" -eq 0 ]
    [ "$output" = "exa1-cdb01-pdb1" ]
}

@test "ds_derive_service_name: root without ROOT_SERVICE_TEMPLATE returns 1" {
    run ds_derive_service_name true "" CDB01 ""
    [ "$status" -eq 1 ]
    [ -z "$output" ]
}

@test "ds_derive_service_name: root with ROOT_SERVICE_TEMPLATE" {
    ROOT_SERVICE_TEMPLATE='{cdb}.{domain}' run ds_derive_service_name true "" CDB01 ""
    [ "$status" -eq 0 ]
    [ "$output" = "cdb01.oradba.ch" ]
}

@test "ds_target_update_service apply_service_template matches the shared helper" {
    # Source only the function from the script (script main must not run)
    local fn
    fn=$(sed -n '/^parse_target_display_name() {/,/^}/p;/^apply_service_template() {/,/^}/p' \
        "${REPO_ROOT}/bin/ds_target_update_service.sh")
    eval "$fn"
    run apply_service_template "exa1_CDB01_PDB1" '{pdb}_exa.{domain}' oradba.ch
    [ "$status" -eq 0 ]
    expected=$(ds_expand_service_template '{pdb}_exa.{domain}' oradba.ch exa1 CDB01 PDB1)
    [ "$output" = "$expected" ]
}

@test "ds_target_register.sh uses the shared derivation, --service stays an override" {
    run grep -n 'ds_derive_service_name' "${REPO_ROOT}/bin/ds_target_register.sh"
    [ "$status" -eq 0 ]
    # shellcheck disable=SC2016  # literal $SERVICE_NAME is the grep pattern, not an expansion
    run grep -n 'if \[\[ -z "\$SERVICE_NAME" \]\]' "${REPO_ROOT}/bin/ds_target_register.sh"
    [ "$status" -eq 0 ]
}
