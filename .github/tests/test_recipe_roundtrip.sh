#!/bin/bash
# An automatic version update must leave recipe code and formatting intact.
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
fixture="$(mktemp -d)"
trap 'rm -f -- "$fixture/Staplerfile"; rmdir -- "$fixture"' EXIT
for recipe in "$repo_root"/*/Staplerfile; do
    package="$(basename "$(dirname "$recipe")")"
    cp "$recipe" "$fixture/Staplerfile"
    version="$(stplr-spec get-field --path "$recipe" version)"
    if ! stplr-spec set-field --path "$fixture/Staplerfile" version "$version"; then
        echo "${package}: stplr-spec cannot update the recipe" >&2
        exit 1
    fi
    # Match the updater's normalization of the version assignment only.
    sed -i -E "s/^version=([^'\"#]+)$/version='\\1'/" "$fixture/Staplerfile"
    if ! diff -u "$recipe" "$fixture/Staplerfile"; then
        echo "${package}: updating the version reformats the recipe body" >&2
        exit 1
    fi
done

echo 'OK: stplr-spec version round-trip preserves all recipe bodies'
