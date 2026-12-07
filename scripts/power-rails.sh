#!/usr/bin/env bash
# shellcheck enable=all
set -euo pipefail
shopt -s nullglob

# The macsmc hwmon exposes several power rails. YASSM only uses two of them, and
# it wants their paths: a FileView can then read each rail every tick with no
# process at all, instead of running a script for a value the kernel serves.
#
#   total   Total System Power   the whole machine's draw
#   ac      AC Input Power       what comes in through the charger
#
# Labels are compared case-insensitively and loosely: SMC revisions and other
# hwmon drivers word the same rail differently ("System Power", "Total Power",
# "AC Power"), and only the wording varies, never the meaning.
#
# "<key>\t<sysfs path>", one per line. Nothing printed means the machine has no
# such rail (any non-Apple laptop), which is a normal answer.

for file in /sys/class/hwmon/hwmon*/power*_input; do
	label_file="${file%_input}_label"
	[[ -r ${label_file} ]] || continue
	IFS= read -r label <"${label_file}" || continue

	label=${label,,}

	case ${label} in
	*system*power* | *total*power*) printf 'total\t%s\n' "${file}" ;;
	*ac*input*power* | *ac*power* | *charger*power*) printf 'ac\t%s\n' "${file}" ;;
	*) : ;;
	esac
done
