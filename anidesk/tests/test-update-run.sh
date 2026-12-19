#!/bin/bash
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
fixture="$(mktemp -d)"
trap 'find "$fixture" -mindepth 1 -delete; rmdir "$fixture"' EXIT
repo="$fixture/repo"
install -d "$fixture/bin" "$repo/.github/tools" "$repo/anidesk/.stapler"
cp "$repo_root/.github/tools/"{package_updates,check_source_availability}.sh "$repo/.github/tools/"
cp "$repo_root/.github/tools/package_catalog.py" "$repo/.github/tools/"
printf '[[packages]]\nid = "anidesk"\n' >"$repo/.github/support-matrix.toml"
cp "$repo_root/anidesk/.stapler/update-run" "$repo/anidesk/.stapler/"
cp "$repo_root/anidesk/"{Staplerfile,LICENSE} "$repo/anidesk/"
export PATH="$fixture/bin:$PATH"
export ANIDESK_TEST_RECIPE="$repo/anidesk/Staplerfile"
export ANIDESK_TEST_BACKUP="$fixture/Staplerfile.before"
# The fixture must remain older than the candidate as the real recipe advances.
sed -i -E "s/^version=.*/version='0.0.1-beta.7'/; s/^debian_version=.*/debian_version='0.0.1.beta.7'/" "$ANIDESK_TEST_RECIPE"
cp "$ANIDESK_TEST_RECIPE" "$ANIDESK_TEST_BACKUP"

cat >"$fixture/bin/stplr-spec" <<'PY'
#!/usr/bin/env python3
import os
from pathlib import Path
import re
import sys

command, flag, filename, *args = sys.argv[1:]
assert flag == "--path"
path = Path(filename)
text = path.read_text()
fields = dict(re.findall(r"^([a-z_]+)='?([0-9][0-9A-Za-z.+_~-]*)'?$", text, re.M))
if command == "get-field":
    if args[0] == "sources":
        print(
            f"https://github.com/theDesConnet/AniDesk/releases/download/v{fields['version']}"
            f"/anidesk_{fields['debian_version']}_amd64.deb?~archive=false&~name=anidesk.deb"
        )
    else:
        print(fields[args[0]])
elif command == "set-field":
    field, value = args
    text, count = re.subn(rf"^{field}=.*$", f"{field}={value}", text, flags=re.M)
    assert count == 1
    path.write_text(text)
elif command == "update-checksums":
    original = Path(os.environ["ANIDESK_TEST_RECIPE"])
    before = Path(os.environ["ANIDESK_TEST_BACKUP"])
    assert path != original and path.parent == original.parent
    assert (path.parent / "LICENSE").is_file()
    assert original.read_bytes() == before.read_bytes()
    assert fields["version"] == "0.0.1-beta.8"
    assert fields["debian_version"] == "0.0.1.beta.8"
    assert fields["release"] == "1"
    text, count = re.subn(r"sha256:[0-9a-f]{64}", "sha256:" + "a" * 64, text, count=1)
    assert count == 1
    path.write_text(text)
    if os.environ.get("ANIDESK_TEST_CHECKSUM_FAILURE") == "1":
        raise SystemExit(42)
else:
    raise SystemExit(f"unexpected stplr-spec command: {command}")
PY
cat >"$fixture/bin/curl" <<'SH'
#!/bin/bash
set -euo pipefail
[[ "${!#}" == 'https://github.com/theDesConnet/AniDesk/releases/download/v0.0.1-beta.8/anidesk_0.0.1.beta.8_amd64.deb' ]]
if [[ "${ANIDESK_TEST_UNPUBLISHED:-0}" == 1 ]]; then
    printf 'HTTP/2 404\r\ncontent-length: 12\r\n\r\n'
else
    printf 'HTTP/2 200\r\ncontent-length: 1024\r\n\r\n'
fi
SH
chmod 0755 "$fixture/bin/"{curl,stplr-spec}
hook="$repo/anidesk/.stapler/update-run"

"$hook" 0.0.1-beta.7
cmp "$ANIDESK_TEST_RECIPE" "$ANIDESK_TEST_BACKUP"
if "$hook" 0.0.1-beta.6 2>"$fixture/downgrade"; then
    echo 'Accepted an AniDesk downgrade' >&2
    exit 1
fi
grep -Fq 'refusing AniDesk downgrade' "$fixture/downgrade"
if ANIDESK_TEST_UNPUBLISHED=1 "$hook" 0.0.1-beta.8 2>"$fixture/unpublished"; then
    echo 'Accepted an unpublished AniDesk payload' >&2
    exit 1
fi
grep -Fq 'HTTP 404' "$fixture/unpublished"
cmp "$ANIDESK_TEST_RECIPE" "$ANIDESK_TEST_BACKUP"

if ANIDESK_TEST_CHECKSUM_FAILURE=1 "$hook" 0.0.1-beta.8; then
    echo 'Accepted a failed AniDesk checksum calculation' >&2
    exit 1
fi
cmp "$ANIDESK_TEST_RECIPE" "$ANIDESK_TEST_BACKUP"
if compgen -G "$repo/anidesk/.Staplerfile.update.*" >/dev/null; then
    echo 'AniDesk left a temporary recipe after the failed update' >&2
    exit 1
fi

"$hook" 0.0.1-beta.8
grep -Fxq "version='0.0.1-beta.8'" "$ANIDESK_TEST_RECIPE"
grep -Fxq "debian_version='0.0.1.beta.8'" "$ANIDESK_TEST_RECIPE"
grep -Fxq 'release=1' "$ANIDESK_TEST_RECIPE"
grep -Eq 'sha256:a{64}' "$ANIDESK_TEST_RECIPE"

echo 'OK: AniDesk leaves the recipe intact on error and publishes version and checksums together'
