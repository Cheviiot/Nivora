#!/bin/bash
set -euo pipefail

package_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
temp_dir="$(mktemp -d)"
trap 'find "$temp_dir" -mindepth 1 -delete; rmdir "$temp_dir"' EXIT
srcdir="${temp_dir}/src"
pkgdir="${temp_dir}/pkg"
archive_dir="${temp_dir}/archive"
mkdir -p "$srcdir" "${archive_dir}/Telegram"
cp "${package_dir}/"{org.telegram.desktop.desktop,org.telegram.desktop.png,org.telegram.desktop.metainfo.xml,LICENSE} "$srcdir/"

# shellcheck disable=SC2034
declare -A scripts
# shellcheck disable=SC1091
source "${package_dir}/Staplerfile"
install-desktop() {
    install -Dm644 "$1" "${pkgdir}/usr/share/applications/${1##*/}"
}
install-license() {
    install -Dm644 "$1" "${pkgdir}/usr/share/licenses/$2"
}

printf '#!/bin/sh\nexit 0\n' >"${archive_dir}/Telegram/Telegram"
printf 'upstream updater\n' >"${archive_dir}/Telegram/Updater"
tar -cJf "${srcdir}/tsetup.tar.xz" -C "$archive_dir" Telegram
package
test -x "${pkgdir}/opt/telegram-desktop/Telegram"
cmp "${archive_dir}/Telegram/Telegram" "${pkgdir}/opt/telegram-desktop/Telegram"
[[ "$(readlink "${pkgdir}/usr/bin/telegram-desktop")" == /opt/telegram-desktop/Telegram ]]
[[ ! -e "${pkgdir}/opt/telegram-desktop/Updater" ]]
grep -Fxq '/opt/telegram-desktop/Telegram' "${pkgdir}/opt/telegram-desktop/externalupdater.d/nivora"
cmp "${srcdir}/org.telegram.desktop.desktop" "${pkgdir}/usr/share/applications/org.telegram.desktop.desktop"

for malformed in empty missing; do
    if [[ "$malformed" == empty ]]; then
        : >"${archive_dir}/Telegram/Telegram"
    else
        rm -- "${archive_dir}/Telegram/Telegram"
    fi
    tar -cJf "${srcdir}/tsetup.tar.xz" -C "$archive_dir" Telegram
    pkgdir="${temp_dir}/pkg-${malformed}"
    if package 2>"${temp_dir}/error"; then
        echo "Telegram accepted an archive with a ${malformed} binary" >&2
        exit 1
    fi
    grep -Fq 'Telegram archive does not contain the Telegram binary' "${temp_dir}/error"
    [[ ! -L "${pkgdir}/usr/bin/telegram-desktop" ]]
done

echo 'OK: Telegram installs only the client and rejects missing or empty binaries'
