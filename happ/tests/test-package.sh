#!/bin/bash
set -euo pipefail

package_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
fixture="$(mktemp -d)"
trap 'find "$fixture" -mindepth 1 -delete; rmdir "$fixture"' EXIT
srcdir="$fixture/source files"
pkgdir="$fixture/package"
payload="$fixture/payload"
export srcdir pkgdir

install-license() { install -Dm644 "$1" "$pkgdir/usr/share/licenses/$2"; }
install-desktop() { install -Dm644 "$1" "$pkgdir/usr/share/applications/${1##*/}"; }
install-systemd() { install -Dm644 "$1" "$pkgdir/usr/lib/systemd/system/${1##*/}"; }
export -f install-license install-desktop install-systemd

run_package() {
    # Stapler evaluates the body of package() at shell top level.
    sed -n '/^package() {$/,/^}$/p' "$package_dir/Staplerfile" | sed '1d;$d' | bash
}

install -d "$srcdir" "$pkgdir" "$payload/opt/happ/bin" "$payload/etc/systemd/system" \
    "$payload/usr/share/"{applications,icons/hicolor/256x256/apps,mime/packages}
touch "$payload/opt/happ/bin/Happ" "$payload/etc/systemd/system/happd.service" \
    "$payload/usr/share/icons/hicolor/256x256/apps/happ.png" \
    "$payload/usr/share/mime/packages/happ-mime.xml"
printf '[Desktop Entry]\nExec=/opt/happ/bin/Happ %%u\n' >"$payload/usr/share/applications/Happ.desktop"
cp "$package_dir/"{happ-launcher,tray-idle.svg,tray-connected.svg,LICENSE,Happ.metainfo.xml} "$srcdir"
cat >"$srcdir/patch-tray-icons.py" <<'PY'
from pathlib import Path
import sys

assert len(sys.argv) == 4
assert all(Path(path).is_file() for path in sys.argv[1:])
PY
cat >"$srcdir/render-desktop-icon.py" <<'PY'
from pathlib import Path
import shutil
import sys

destination = Path(sys.argv[2])
destination.parent.mkdir(parents=True, exist_ok=True)
shutil.copyfile(sys.argv[1], destination)
PY

# A previous extraction may have left a payload and unpacked files in srcdir.
install -d "$srcdir/happ-extracted/opt/happ"
touch "$srcdir/data.tar.xz" "$srcdir/happ-extracted/opt/happ/stale"
tar -czf "$fixture/data.tar.gz" -C "$payload" .
ar rc "$srcdir/happ.deb" "$fixture/data.tar.gz"
run_package
test -x "$pkgdir/usr/bin/happ"
test ! -e "$pkgdir/opt/happ/stale"
test -f "$pkgdir/usr/lib/systemd/system/happd.service"
grep -Fxq 'Exec=/usr/bin/happ %u' "$pkgdir/usr/share/applications/Happ.desktop"

tar -cf "$fixture/data.tar" -C "$payload" .
ar q "$srcdir/happ.deb" "$fixture/data.tar"
if run_package 2>"$fixture/multiple-payloads"; then
    echo 'Accepted a DEB with two data.tar members' >&2
    exit 1
fi
grep -Fq 'Expected exactly one data.tar member' "$fixture/multiple-payloads"
# A downstream packaging error must remove staging as well.
printf '[Desktop Entry]\nExec=/opt/happ/bin/unexpected %%u\n' >"$payload/usr/share/applications/Happ.desktop"
tar -czf "$fixture/data.tar.gz" -C "$payload" .
rm "$srcdir/happ.deb"
ar rc "$srcdir/happ.deb" "$fixture/data.tar.gz"
if run_package 2>"$fixture/invalid-desktop"; then
    echo 'Accepted a stale Happ launcher path' >&2
    exit 1
fi
grep -Fq 'Happ.desktop must start /usr/bin/happ' "$fixture/invalid-desktop"
if compgen -G "$srcdir/happ-unpack.*" >/dev/null; then
    echo 'Happ left an unpack directory in the source cache' >&2
    exit 1
fi

echo 'OK: Happ isolates staging, validates the DEB payload and preserves launcher arguments'
