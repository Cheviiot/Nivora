#!/bin/bash
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
fixture="$(mktemp -d)"
trap 'rm -r -- "$fixture"' EXIT
repo="${fixture}/repo"
mkdir -p "${repo}/.github/tools" "${repo}/opencode/.stapler" "${fixture}/bin"
cp "${repo_root}/.github/tools/"{package_updates.sh,package_catalog.py} "${repo}/.github/tools/"
printf '[[packages]]\nid = "opencode"\n' >"${repo}/.github/support-matrix.toml"
cp "${repo_root}/opencode/.stapler/update-run" "${repo}/opencode/.stapler/"
cp "${repo_root}/opencode/Staplerfile" "${repo}/opencode/"
cat >"${repo}/.github/tools/check_source_availability.sh" <<'SH'
#!/bin/bash
[[ "$1" == opencode && "$2" == 99.0.0 && "${TEST_UNPUBLISHED:-0}" != 1 ]]
SH
cat >"${fixture}/bin/stplr-spec" <<'PY'
#!/usr/bin/env python3
import os
import re
import sys
from pathlib import Path

command, flag, filename, *args = sys.argv[1:]
assert flag == "--path"
path = Path(filename)
text = path.read_text()
if command == "get-field":
    print(re.search(rf"(?m)^{args[0]}=['\"]?([0-9.]+)", text)[1])
elif command == "set-field":
    field, value = args
    text, count = re.subn(rf"(?m)^{field}=.*$", f"{field}={value}", text)
    assert count == 1
    path.write_text(text)
elif command == "update-checksums":
    assert path.name.startswith(".Staplerfile.update.")
    if os.environ.get("TEST_CHECKSUM_FAILURE") == "1":
        raise SystemExit(42)
else:
    raise SystemExit(command)
PY
chmod 755 "${fixture}/bin/stplr-spec" "${repo}/.github/tools/check_source_availability.sh"
export PATH="${fixture}/bin:$PATH"
recipe="${repo}/opencode/Staplerfile"
sed -i -E "s/^version=.*/version='1.0.0'/" "$recipe"
cp "$recipe" "${fixture}/before"
hook="${repo}/opencode/.stapler/update-run"
"$hook" 1.0.0
if "$hook" 0.9.0 >/dev/null 2>&1; then exit 1; fi
if TEST_UNPUBLISHED=1 "$hook" 99.0.0 >/dev/null 2>&1; then exit 1; fi
if TEST_CHECKSUM_FAILURE=1 "$hook" 99.0.0 >/dev/null 2>&1; then exit 1; fi
cmp "$recipe" "${fixture}/before"
[[ -z "$(find "${repo}/opencode" -name '.Staplerfile.update.*' -print)" ]]
"$hook" 99.0.0
grep -Fxq "version='99.0.0'" "$recipe"
grep -Fxq 'release=1' "$recipe"
echo 'OK: OpenCode updates atomically using the detected version'
