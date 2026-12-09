#!/usr/bin/env bash
# shellcheck enable=all
set -euo pipefail

# Open the YASSM settings panel through the running shell's IPC. Installed by
# install-open-settings.sh as ~/.local/bin/yassm-settings, and safe to call
# from a terminal, a desktop entry or a keybinding.
shell_bin="${OMARCHY_PATH:-/usr/share/omarchy}/bin/omarchy-shell"

exec "${shell_bin}" io.github.jotenakis2.yassm open
