#!/usr/bin/env bash
# shellcheck enable=all
set -euo pipefail

# Opens the command in a floating terminal (see the Hyprland rule for
# org.omarchy.yassm-command), then gives it the keyboard: without the focus the
# Enter prompt would never receive the key.
#
#   command-open.sh <command...>              report: waits for Enter
#   command-open.sh --no-wait <command...>    interactive: no prompt, the
#                                             window closes with the command

script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
app_id=org.omarchy.yassm-command
wait_for_enter=true

if [[ ${1:-} == "--no-wait" ]]; then
	wait_for_enter=false
	shift
fi

[[ ${#} -gt 0 ]] || exit 2

if [[ ${wait_for_enter} == true ]]; then
	omarchy-launch-or-focus-tui "--app-id=${app_id}" bash "${script_dir}/command-view.sh" "$@"
else
	# omarchy-launch-or-focus-tui rebuilds its command line unquoted, which
	# mangles a command containing spaces or `;`: launch the terminal directly.
	omarchy-launch-tui "--app-id=${app_id}" bash -lc "$*"
fi

focus_window() {
	hyprctl dispatch "hl.dsp.focus({ window = \"class:${app_id}\" })" >/dev/null 2>&1 || true
}

sleep 1
focus_window
sleep 1
focus_window
