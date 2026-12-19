#!/bin/bash
set -euo pipefail

payload=/opt/pineconemc
export QT_QPA_PLATFORMTHEME=xdgdesktopportal

if [[ -x "${payload}/sharun" && -x "${payload}/shared/bin/pineconemc" ]]; then
    export PINECONEMC_DISABLE_GLVULKAN=1
    exec "${payload}/sharun" "${payload}/shared/bin/pineconemc" "$@"
fi
exec "${payload}/bin/elyprismlauncher" "$@"
