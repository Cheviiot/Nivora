#!/bin/bash
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo_root="$(cd "${script_dir}/../.." && pwd)"
cd "$repo_root"

# Keep all test fixtures and disposable bytecode inside the ignored cache.
export TMPDIR="${TMPDIR:-${repo_root}/.cache/tmp}"
mkdir -p "$TMPDIR"

# py_compile and unittest otherwise drop __pycache__ next to every checked
# source, so a plain check run dirties the working tree it is validating.
# The bytecode is disposable; it belongs in a temporary directory.
pycache_dir="$(mktemp -d)"
trap 'rm -r -- "${pycache_dir}" 2>/dev/null || true' EXIT
export PYTHONPYCACHEPREFIX="${pycache_dir}"

command -v stplr-spec >/dev/null 2>&1 || {
    echo 'stplr-spec is required for repository validation' >&2
    exit 2
}

mapfile -d '' shell_files < <(
    find . \( -path './.git' -o -path './.cache' -o -path './external' -o -path './.venv' \) -prune -o -type f -print0 |
        while IFS= read -r -d '' file; do
            if head -n 1 -- "$file" 2>/dev/null |
                grep -IqE '^#!.*(bash|/sh)([[:space:]]|$)'; then
                printf '%s\0' "$file"
            fi
        done
)

mapfile -d '' python_files < <(
    find . \( -path './.git' -o -path './.cache' -o -path './external' -o -path './.venv' \) -prune -o -type f -name '*.py' -print0
)

for file in "${shell_files[@]}" */Staplerfile; do
    bash -n "$file"
done

if [[ "${#shell_files[@]}" -gt 0 ]]; then
    shellcheck -x "${shell_files[@]}"
fi

if [[ "${#python_files[@]}" -gt 0 ]]; then
    python3 -m py_compile "${python_files[@]}"
fi

python3 -m unittest discover -s .github/tests -p 'test_*.py' -v
while IFS= read -r -d '' test_script; do
    bash "$test_script"
done < <(find .github/tests -maxdepth 1 -type f \
    -name 'test_*.sh' -print0 | sort -z)
while IFS= read -r -d '' test_script; do
    bash "$test_script"
done < <(find . -mindepth 3 -maxdepth 3 -type f \
    -path './*/tests/test-*.sh' -not -path './.github/*' -not -path './.cache/*' -not -path './external/*' -not -path './.venv/*' -print0 | sort -z)
python3 .github/tools/validate_repo.py
# The AppStream sidecars are generated from the recipes; a hand edit to
# either side has to be reconciled, not silently shipped.
python3 .github/tools/sync_appstream.py --check
python3 .github/tools/sync_readme_versions.py --check
python3 .github/tools/validate_appstream.py --all

for staplerfile in */Staplerfile; do
    stplr-spec get-field --path "$staplerfile" name >/dev/null
done

echo 'OK: все проверки Nivora завершены'
