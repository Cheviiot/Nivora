#!/bin/bash

set -euo pipefail

# RPM %preun receives the number of installed instances that will remain.
# Stop the daemon only when the transaction removes the last instance.
[[ "${1:-}" == 0 ]] || exit 0

if command -v systemctl >/dev/null 2>&1 && [[ -d /run/systemd/system ]]; then
    systemctl --no-reload disable tailscaled.service >/dev/null 2>&1 || true
    systemctl stop tailscaled.service >/dev/null 2>&1 || true
fi
