#!/usr/bin/env bash
# shellcheck enable=all
set -euo pipefail
shopt -s nullglob

# The display and keyboard backlights are plain sysfs files. YASSM wants their
# paths so a FileView can read the live value with no process at all.
#
#   screen     /sys/class/backlight/<device>/brightness
#   keyboard   /sys/class/leds/<...kbd...backlight>/brightness
#
# "<key>\t<brightness path>\t<max path>", one per line. A machine without a
# given light prints nothing for it, which is a normal answer.

emit() {
	local key="${1}"
	local dir="${2}"
	local brightness="${dir}/brightness"
	local top="${dir}/max_brightness"
	local maximum

	[[ -r ${brightness} && -r ${top} ]] || return 1
	IFS= read -r maximum <"${top}" || return 1
	[[ ${maximum} =~ ^[0-9]+$ ]] || return 1
	(( maximum > 0 )) || return 1

	printf '%s\t%s\t%s\n' "${key}" "${brightness}" "${top}"
}

# The first usable backlight device is the internal panel; /sys/class/backlight
# holds an extra firmware duplicate on some laptops, but both describe the same
# light. The predicate failure just means "try the next device".
for dir in /sys/class/backlight/*/; do
	# shellcheck disable=SC2310 # emit is a pure predicate here; failure means next device
	if emit screen "${dir%/}"; then
		break
	fi
done

# The keyboard LED is named kbd_backlight or <vendor>::kbd_backlight.
for dir in /sys/class/leds/*kbd*backlight*/; do
	# shellcheck disable=SC2310 # emit is a pure predicate here; failure means next device
	if emit keyboard "${dir%/}"; then
		break
	fi
done
