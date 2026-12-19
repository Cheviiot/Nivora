#!/bin/bash
set -euo pipefail

package_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
fixture="$(mktemp -d)"
trap 'rm -r -- "$fixture"' EXIT
srcdir="${fixture}/src"
pkgdir="${fixture}/pkg"
upstream="${fixture}/upstream"
mkdir -p "$srcdir" "$pkgdir" "${upstream}/usr/bin" \
    "${upstream}/usr/share/opencode" "${upstream}/usr/share/applications" \
    "${upstream}/usr/share/doc/opencode" "${upstream}/usr/share/icons/hicolor/128x128/apps"
for binary in "${upstream}/usr/bin/opencode" "${upstream}/usr/share/opencode/opencode-cli"; do
    printf '#!/bin/sh\nexit 0\n' >"$binary"
    chmod 755 "$binary"
done
printf '2.6.4\n' >"${upstream}/usr/share/opencode/opencode-cli.version"
printf 'MIT fixture\n' >"${upstream}/usr/share/doc/opencode/LICENSE"
touch "${upstream}/usr/share/icons/hicolor/128x128/apps/opencode.png"
cat >"${upstream}/usr/share/applications/ai.opencode.desktop.desktop" <<'DESKTOP'
[Desktop Entry]
Type=Application
Name=OpenCode
Exec=/usr/bin/opencode %u
MimeType=x-scheme-handler/opencode;
DESKTOP
cp "${package_dir}/LICENSE" "${package_dir}/ai.opencode.desktop.png" \
    "${package_dir}/ai.opencode.desktop.metainfo.xml" "$srcdir/"
tar -cJf "${fixture}/data.tar.xz" -C "$upstream" .
ar rc "${srcdir}/opencode.deb" "${fixture}/data.tar.xz"

# shellcheck disable=SC2034
declare -A scripts
# shellcheck disable=SC1091
source "${package_dir}/Staplerfile"
install-license() {
    install -Dm644 "$1" "${pkgdir}/usr/share/licenses/$2"
}
package
[[ -x "${pkgdir}/opt/OpenCode/ai.opencode" ]]
[[ -x "${pkgdir}/opt/OpenCode/resources/opencode-cli" ]]
[[ "$(readlink "${pkgdir}/usr/bin/opencode-desktop")" == ../../opt/OpenCode/ai.opencode ]]
[[ "$(readlink -f "${pkgdir}/usr/bin/opencode-desktop")" == "${pkgdir}/opt/OpenCode/ai.opencode" ]]
grep -Fxq 'Exec=/usr/bin/opencode-desktop %U' \
    "${pkgdir}/usr/share/applications/ai.opencode.desktop.desktop"
[[ ! -e "${pkgdir}/opt/OpenCode/chrome-sandbox" ]]
python3 - "${package_dir}/../.github/support-matrix.toml" "$pkgdir" <<'PY'
from pathlib import Path
import sys
import tomllib

with open(sys.argv[1], "rb") as stream:
    packages = tomllib.load(stream)["packages"]
entry = next(package for package in packages if package["id"] == "opencode")
for path in entry["lifecycle"]["required_paths"]:
    if not (Path(sys.argv[2]) / path.lstrip("/")).exists():
        raise SystemExit(f"OpenCode lifecycle path missing from package: {path}")
PY

rm -- "${upstream}/usr/bin/opencode"
tar -cJf "${fixture}/data.tar.xz" -C "$upstream" .
rm -- "${srcdir}/opencode.deb"
ar rc "${srcdir}/opencode.deb" "${fixture}/data.tar.xz"
pkgdir="${fixture}/missing"
mkdir "$pkgdir"
if package >"${fixture}/error" 2>&1; then
    echo 'OpenCode accepted a missing desktop executable' >&2
    exit 1
fi
grep -Fq 'no regular executable' "${fixture}/error"
echo 'OK: OpenCode stages native desktop and CLI executables'
