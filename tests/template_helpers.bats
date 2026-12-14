#!/usr/bin/env bats

setup() {
    REPO_ROOT="$(cd "$(dirname "${BATS_TEST_FILENAME}")/.." && pwd)"
    VERSION="$(cat "${REPO_ROOT}/VERSION")"
}

@test "build script creates tarball and checksum" {
    dist="${BATS_TMPDIR}/dist"
    run bash -c "cd \"$REPO_ROOT\" && ./scripts/build.sh --dist \"$dist\""
    [ "$status" -eq 0 ]

    tarball="${dist}/odb_datasafe-${VERSION}.tar.gz"
    checksum="${tarball}.sha256"
    [ -f "$tarball" ]
    [ -f "$checksum" ]
}

@test "build script checksum names the tarball without a path and verifies next to it" {
    dist="${BATS_TEST_TMPDIR}/dist"
    run bash -c "cd \"$REPO_ROOT\" && ./scripts/build.sh --dist \"$dist\""
    [ "$status" -eq 0 ]
    local name="odb_datasafe-${VERSION}.tar.gz"
    run cat "${dist}/${name}.sha256"
    [[ "$output" =~ ^[0-9a-f]{64}\ [\ \*]${name//./\\.}$ ]]
    [[ "$output" != *"/"* ]]
    # a downloaded asset pair, checked in a different directory
    mkdir -p "${BATS_TEST_TMPDIR}/download"
    cp "${dist}/${name}" "${dist}/${name}.sha256" "${BATS_TEST_TMPDIR}/download/"
    cd "${BATS_TEST_TMPDIR}/download"
    if command -v sha256sum > /dev/null; then
        run sha256sum -c "${name}.sha256"
    else
        run shasum -a 256 -c "${name}.sha256"
    fi
    [ "$status" -eq 0 ]
}

@test "rename script supports dry run" {
    run bash -c "cd \"$REPO_ROOT\" && ./scripts/rename-extension.sh --name demo --dry-run"
    [ "$status" -eq 0 ]
    [[ "$output" == *"demo"* ]]
}
