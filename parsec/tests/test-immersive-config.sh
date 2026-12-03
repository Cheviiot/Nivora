#!/bin/bash
set -euo pipefail

package_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
temp_dir="$(mktemp -d)"
trap 'find "$temp_dir" -mindepth 1 -delete; rmdir "$temp_dir"' EXIT

cat >"${temp_dir}/parsecd" <<'STUB'
#!/bin/bash
printf 'launched\n' >"$PARSEC_TEST_ARGS"
for arg in "$@"; do
    printf '%s\n' "$arg" >>"$PARSEC_TEST_ARGS"
done
STUB
chmod 0755 "${temp_dir}/parsecd"

run_wrapper() {
    local profile="$1"
    shift
    BASH_ENV='' PARSEC_TEST_ARGS="${temp_dir}/args" \
        PARSEC_BINARY="${temp_dir}/parsecd" \
        PARSEC_CONFIG_HOME="$profile" \
        PATH="${PARSEC_TEST_PATH:-$PATH}" \
        "${package_dir}/parsecd-wrapper" "$@"
}

assert_launch() {
    printf '%s\n' launched "$@" >"${temp_dir}/expected-args"
    cmp "${temp_dir}/expected-args" "${temp_dir}/args"
}

no_python="${temp_dir}/no-python-bin"
mkdir "$no_python"
for command in cat dirname mkdir mktemp mv rm rmdir; do
    ln -s "$(command -v "$command")" "${no_python}/${command}"
done

fresh="${temp_dir}/new profile"
PARSEC_TEST_PATH="$no_python" run_wrapper "$fresh"
assert_launch
python3 - "${fresh}/config.json" <<'PY'
import json
import stat
import sys
from pathlib import Path

path = Path(sys.argv[1])
notice, settings = json.loads(path.read_bytes())
assert "https://parsec.app/config" in notice
assert settings == {"client_immersive": {"value": 2}}
assert stat.S_IMODE(path.parent.stat().st_mode) == 0o700
assert stat.S_IMODE(path.stat().st_mode) == 0o600
PY

# Existing profiles use Parsec's normal precedence and are left byte-for-byte.
existing="${temp_dir}/existing"
mkdir "$existing"
printf 'client_immersive=0\n' >"${temp_dir}/legacy-config"
cp "${temp_dir}/legacy-config" "${existing}/config.txt"
for json in '{"client_immersive":{"value":0}}' '{"client_vsync":{"value":0}}' '{invalid json'; do
    printf '%s' "$json" >"${temp_dir}/existing-config"
    cp "${temp_dir}/existing-config" "${existing}/config.json"
    run_wrapper "$existing" 'peer_id=123' 'argument with spaces'
    assert_launch 'peer_id=123' 'argument with spaces'
    cmp "${temp_dir}/legacy-config" "${existing}/config.txt"
    cmp "${temp_dir}/existing-config" "${existing}/config.json"
done

empty="${temp_dir}/existing-empty"
mkdir "$empty"
run_wrapper "$empty"
assert_launch
[[ -z "$(find "$empty" -mindepth 1 -print -quit)" ]]

# Launch controls bypass first-run initialization and preserve the user args.
opted_out="${temp_dir}/opted-out"
PARSEC_NIVORA_IMMERSIVE=0 run_wrapper "$opted_out"
assert_launch
[[ ! -e "$opted_out" ]]
explicit="${temp_dir}/explicit"
run_wrapper "$explicit" 'peer_id=123:client_immersive=0' 'argument with spaces'
assert_launch 'peer_id=123:client_immersive=0' 'argument with spaces'
[[ ! -e "$explicit" ]]

# Simulate Parsec creating its profile between staging and publication.
# Its newer bytes win even when it creates only the legacy text file.
export PARSEC_REAL_MV
PARSEC_REAL_MV="$(command -v mv)"
rm -- "${no_python}/mv"
cat >"${no_python}/mv" <<'STUB'
#!/bin/bash
set -e
target="${!#}"
mkdir -- "$target"
printf '%s\n' 'client_immersive=0' >"${target}/config.txt"
exec "$PARSEC_REAL_MV" "$@"
STUB
chmod 0755 "${no_python}/mv"
racing="${temp_dir}/racing"
PARSEC_TEST_PATH="$no_python" run_wrapper "$racing"
assert_launch
cmp "${temp_dir}/legacy-config" "${racing}/config.txt"
[[ ! -e "${racing}/config.json" ]]
[[ -z "$(find "$temp_dir" -name '.parsec-nivora.*' -print -quit)" ]]

echo 'OK: Parsec initializes a new profile and preserves existing or concurrent settings'
