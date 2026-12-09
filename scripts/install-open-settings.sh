#!/usr/bin/env bash
# shellcheck enable=all
set -euo pipefail

# Install the YASSM settings launchers: the CLI symlink, the desktop entry and
# its icon. The keybinding is deliberately left to the user's Hyprland config;
# the example is printed at the end.
script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
plugin_dir=$(dirname -- "${script_dir}")
data_home=${XDG_DATA_HOME:-${HOME}/.local/share}
bin_home=${XDG_BIN_HOME:-${HOME}/.local/bin}
apps_dir="${data_home}/applications"
icons_dir="${data_home}/icons/hicolor/scalable/apps"

mkdir -p -- "${apps_dir}" "${icons_dir}" "${bin_home}"
install -m 644 -- "${script_dir}/yassm-settings.desktop" "${apps_dir}/yassm-settings.desktop"
install -m 644 -- "${plugin_dir}/docs/media/logo.svg" "${icons_dir}/yassm.svg"
ln -sfn -- "${script_dir}/open-settings.sh" "${bin_home}/yassm-settings"
chmod +x -- "${script_dir}/open-settings.sh"

if command -v update-desktop-database >/dev/null 2>&1; then
	update-desktop-database -- "${apps_dir}" >/dev/null 2>&1 || true
fi

if command -v gtk-update-icon-cache >/dev/null 2>&1; then
	gtk-update-icon-cache -q -t "${data_home}/icons/hicolor" >/dev/null 2>&1 || true
fi

printf 'Installed:\n'
printf '  CLI:     %s\n' "${bin_home}/yassm-settings"
printf '  Desktop: %s\n' "${apps_dir}/yassm-settings.desktop"
printf '  Icon:    %s\n' "${icons_dir}/yassm.svg"
printf '\nKeybinding example (add to ~/.config/hypr/bindings.lua):\n'
printf '  o.bind("SUPER + SHIFT + S", "YASSM settings", "%s")\n' "${bin_home}/yassm-settings"
