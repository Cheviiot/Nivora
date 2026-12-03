#!/bin/bash

set -euo pipefail

optional_refresh() {
    local label=$1
    shift
    if ! "$@"; then
        echo "Предупреждение: не удалось обновить ${label}." >&2
    fi
}

root_protected() {
    local attributes permissions
    attributes="$(stat -c '%u:%g:%a' -- "$1")" || return 1
    permissions="${attributes##*:}"
    [[ "$attributes" == 0:0:* ]] && (( (8#$permissions & 8#22) == 0 ))
}

sandbox=/opt/YandexMusic/chrome-sandbox
application_dir="${sandbox%/*}"
for directory in "${application_dir%/*}" "$application_dir"; do
    if [[ -L "$directory" || ! -d "$directory" ]] || ! root_protected "$directory"; then
        echo "Ошибка: небезопасный каталог Electron sandbox: ${directory}" >&2
        exit 1
    fi
done
if [[ -L "$sandbox" || ! -f "$sandbox" ]] || ! root_protected "$sandbox"; then
    echo "Ошибка: Electron sandbox должен быть обычным файлом root:root в защищённом каталоге: ${sandbox}" >&2
    exit 1
fi
# Keep a deterministic fallback for desktop users without user namespaces.
chmod 4755 -- "$sandbox"

if command -v update-desktop-database >/dev/null 2>&1; then
    optional_refresh "desktop-базу" update-desktop-database -q /usr/share/applications
fi
if command -v gtk-update-icon-cache >/dev/null 2>&1; then
    optional_refresh "кэш иконок" gtk-update-icon-cache -f -q /usr/share/icons/hicolor
fi
if command -v kbuildsycoca6 >/dev/null 2>&1; then
    optional_refresh "кэш KDE" kbuildsycoca6 --noincremental
elif command -v kbuildsycoca5 >/dev/null 2>&1; then
    optional_refresh "кэш KDE" kbuildsycoca5 --noincremental
fi

if [ "${1:-}" = 1 ]; then
    printf '%s\n' 'Лицензия Яндекс Музыка — проприетарная. Условия в /usr/share/licenses/yandex-music/LICENSE.nivora' >&2 || :
fi
