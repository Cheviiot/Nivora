#!/bin/bash
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
temp_dir="$(mktemp -d)"
cleanup() {
    find "$temp_dir" -mindepth 1 -delete
    rmdir "$temp_dir"
}
trap cleanup EXIT

install-license() {
    install -Dm644 "$1" "${pkgdir}/usr/share/licenses/$2"
}

check_recipe() (
    local package="$1" deb_name="$2" desktop_id="$3" test_dir app desktop
    test_dir="${temp_dir}/${package}"
    srcdir="${test_dir}/src"
    pkgdir="${test_dir}/pkg"
    app="${test_dir}/upstream/usr/lib/${deb_name}"
    desktop="${test_dir}/upstream/usr/share/applications/${desktop_id}.desktop"
    mkdir -p "$srcdir" "$pkgdir" "${app}/resources" "$(dirname "$desktop")" \
        "${test_dir}/upstream/usr/share/doc/${deb_name}"
    touch "${app}/${deb_name}" "${app}/chrome-sandbox" "${app}/LICENSES.chromium.html" \
        "${test_dir}/upstream/usr/share/doc/${deb_name}/copyright" "${srcdir}/LICENSE"
    cp "${repo_root}/${package}/${desktop_id}.metainfo.xml" "$srcdir"

    # Simulate a vendor desktop file that already declares the overridden keys.
    cat >"${test_dir}/common-entry" <<'DESKTOP'
Type=Application
Name[fr]=Nom du fournisseur
Exec=/usr/bin/vendor %U
Actions=OpenItem;

[Desktop Action OpenItem]
Name=Open item
Name[ru]=Открыть объект
Exec=/usr/bin/vendor --open
DESKTOP
    if [[ "$package" == balena-etcher ]]; then
        local pixmaps="${test_dir}/upstream/usr/share/pixmaps"
        mkdir -p "$pixmaps"
        rm -- "${app}/${deb_name}"
        touch "${app}/etcher"
        chmod 755 "${app}/etcher"
        ln -s /missing/ci/path "${app}/balena-etcher"
        touch "${pixmaps}/balena-etcher.png" "${app}/resources/etcher-util"
        printf '[Desktop Entry]\nStartupWMClass=VendorClass\nName=balenaEtcher\n' >"$desktop"
        printf '[Desktop Entry]\nStartupWMClass=balenaEtcher\nName=balenaEtcher\n' >"${test_dir}/expected"
    else
        local icons="${test_dir}/upstream/usr/share/icons/hicolor/256x256/apps"
        mkdir -p "$icons"
        touch "${icons}/claude-desktop.png" "${app}/resources/"{chrome-native-host,cowork-linux-helper,virtiofsd,virtiofsd.LICENSE-APACHE,virtiofsd.LICENSE-BSD-3-Clause}
        cp "${repo_root}/claude/claude-tray-orange.png" "$srcdir"
        printf '[Desktop Entry]\nName=Vendor Name\nName[ru]=Имя поставщика\nCategories=Utility;\n' >"$desktop"
        printf '[Desktop Entry]\nName=Claude\nName[ru]=Claude\nCategories=Development;\n' >"${test_dir}/expected"
    fi
    cat "${test_dir}/common-entry" >>"$desktop"
    cat "${test_dir}/common-entry" >>"${test_dir}/expected"

    # shellcheck disable=SC2034
    declare -A scripts
    # shellcheck disable=SC1090
    source "${repo_root}/${package}/Staplerfile"
    tar -czf "${test_dir}/data.tar.gz" -C "${test_dir}/upstream" .
    ar rc "${srcdir}/${deb_name}.deb" "${test_dir}/data.tar.gz"
    cp "${test_dir}/data.tar.gz" "${test_dir}/data.tar.xz"
    ar rc "${srcdir}/${deb_name}.deb" "${test_dir}/data.tar.xz"
    if package >"${test_dir}/error" 2>&1; then
        echo "Accepted duplicate DEB payload members for ${package}" >&2
        return 1
    fi
    grep -Fq 'Expected exactly one data.tar member' "${test_dir}/error"
    [[ ! -e "${pkgdir}/usr" ]]

    ar d "${srcdir}/${deb_name}.deb" data.tar.xz
    package

    cmp "${test_dir}/expected" "${pkgdir}/usr/share/applications/${desktop_id}.desktop"
    [[ -u "${pkgdir}/usr/lib/${deb_name}/chrome-sandbox" ]]
    [[ -x "${pkgdir}/usr/lib/${deb_name}/${deb_name}" ]]
    [[ -z "$(find "$srcdir" -maxdepth 1 -type d -name '*-unpack.*' -print)" ]]
)

check_recipe balena-etcher balena-etcher balena-etcher
check_recipe claude claude-desktop com.anthropic.Claude
echo 'OK: vendor desktop overrides preserve actions and other translations; DEB staging is isolated'
