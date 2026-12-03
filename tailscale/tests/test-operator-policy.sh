#!/bin/bash
# The operator must not be assigned from the install hook.
#
# OperatorUser is a per-profile preference. A freshly installed node has no
# profile, `tailscale login` creates one, and creating it clears the operator
# again — verified offline against tailscaled's own log:
#
#   EditPrefs: MaskedPrefs{OperatorUser="..."}     the setting lands
#   localapi: [PUT] /localapi/v0/profiles/         the profile is created
#                                                  and the setting is gone
#
# So anything the hook sets is erased by the user's first login, and the user
# is left with "Access denied" from a package that claimed to have arranged
# access. The package points at the right order instead.
set -euo pipefail

package_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
postinstall="${package_dir}/postinstall.sh"
user_guide="${package_dir}/README.md"

# Look at what the hook actually runs: drop comments and the heredoc that
# only prints the hint, so the literal inside it is not mistaken for a call.
executable_lines() {
    awk '
        /<<.?HINT.?$/ { inside = 1; next }
        inside && /^HINT$/ { inside = 0; next }
        inside { next }
        /^[[:space:]]*#/ { next }
        { print }
    ' "$1"
}

if executable_lines "$postinstall" |
    grep -Eq 'tailscale[[:space:]]+set[[:space:]].*--operator'; then
    echo 'postinstall назначает оператора: это стирается первым же tailscale login' >&2
    exit 1
fi

# The hook must still tell the user the order that does work.
grep -Fq 'sudo tailscale up' "$postinstall"
# The hint is a literal the user retypes; $USER must not expand here.
# shellcheck disable=SC2016
grep -Fq 'sudo tailscale set --operator=$USER' "$postinstall"

# And the documentation must not promise the automatic assignment again.
if grep -q 'автоматически назначается' "$user_guide"; then
    echo 'Руководство обещает автоматическое назначение оператора' >&2
    exit 1
fi
grep -Fq 'sudo tailscale up' "$user_guide"

# Upgrades must not re-enable a unit the user switched off.
grep -Fq 'try-restart' "$postinstall"

# Run the real hooks with an isolated systemd check and a fake systemctl.
# FD 4 keeps the recorded commands visible when the hook redirects output.
run_hook() {
    local manager_dir="$1" status="$2" hook="$3"
    shift 3
    # shellcheck disable=SC2016 # Expanded by the test hook after substitution.
    TEST_SYSTEMD_DIR="$manager_dir" TEST_SYSTEMCTL_STATUS="$status" \
        bash -c '
            systemctl() {
                printf "systemctl %s\n" "$*" >&4
                return "$TEST_SYSTEMCTL_STATUS"
            }
            source /dev/fd/3
        ' tailscale-hook "$@" \
        3< <(sed 's@/run/systemd/system@${TEST_SYSTEMD_DIR}@g' "$hook") 4>&1
}

for status in 0 1; do
    output="$(run_hook "$package_dir" "$status" "$postinstall" 1 2>&1)"
    grep -Fxq 'systemctl enable --now tailscaled.service' <<<"$output"
    grep -Fxq 'Tailscale установлен.' <<<"$output"
    if [[ "$status" == 1 ]]; then
        grep -Fq 'не удалось включить tailscaled.service' <<<"$output"
    fi
done
# A file at the detection path stands in for an offline installation.
output="$(run_hook "$postinstall" 0 "$postinstall" 1 2>&1)"
grep -Fxq 'Tailscale установлен.' <<<"$output"
if grep -Fq 'systemctl enable --now tailscaled.service' <<<"$output"; then
    echo 'Хук попытался запустить службу без systemd' >&2
    exit 1
fi

preremove="${package_dir}/preremove.sh"
output="$(run_hook "$package_dir" 0 "$preremove" 0)"
expected=$'systemctl --no-reload disable tailscaled.service\nsystemctl stop tailscaled.service'
[[ "$output" == "$expected" ]]
for count in 1 2 upgrade; do
    output="$(run_hook "$package_dir" 0 "$preremove" "$count")"
    [[ -z "$output" ]]
done
output="$(run_hook "$package_dir" 0 "$preremove")"
[[ -z "$output" ]]

echo 'OK: Tailscale сохраняет порядок входа и управляет службой по состоянию RPM'
