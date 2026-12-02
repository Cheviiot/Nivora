#!/bin/bash
if [[ "${1:-}" == 1 ]]; then
    printf '%s\n' 'Лицензия Darling — GPL-3.0-or-later. Условия в /usr/share/licenses/darling/LICENSE' >&2
fi
