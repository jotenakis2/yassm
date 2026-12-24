#!/usr/bin/env bash
# shellcheck enable=all
set -euo pipefail

# Launches a psim view for one fixed mode in the command terminal, then gives
# it the keyboard (the window maps behind the caller).
mode=${1:-}
case ${mode} in
	cpu | mem | tasks | threads | kernel) ;;
	*) exit 2 ;;
esac

script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
app_id=org.omarchy.yassm-command

omarchy-launch-or-focus-tui "--app-id=${app_id}" bash "${script_dir}/psim-view.sh" "${mode}"

focus_window() {
	hyprctl dispatch "hl.dsp.focus({ window = \"class:${app_id}\" })" >/dev/null 2>&1 || true
}

sleep 1
focus_window
sleep 1
focus_window
