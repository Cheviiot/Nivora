#!/bin/bash

set -euo pipefail

# Stapler's RPM payload does not preserve setuid. Darling needs it on the
# installed launcher to create namespaces and mounts for ordinary users.
launcher=/usr/bin/darling
if [[ ! -f "$launcher" || -L "$launcher" ]] ||
    [[ "$(stat -c '%u:%g' -- "$launcher")" != '0:0' ]]; then
    echo "Darling launcher must be a regular root-owned file: $launcher" >&2
    exit 1
fi
chmod 4755 -- "$launcher"

if [[ "${1:-}" == 1 ]]; then
    printf '%s\n' 'Лицензия Darling — GPL-3.0-or-later. Условия в /usr/share/licenses/darling/LICENSE' >&2
fi
