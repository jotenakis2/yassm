#!/usr/bin/env bash
# shellcheck enable=all
set -euo pipefail
shopt -s nullglob

readonly sysfs_root="${YASSM_SYSFS_ROOT:-}"

# The macsmc hwmon exposes several power rails, and the Linux powercap RAPL
# domain exposes CPU energy counters. YASSM wants their paths: a FileView can
# then read each value every tick with no process at all, instead of running a
# script for a value the kernel serves.
#
#   total     Total System Power   the whole machine's draw
#   ac        AC Input Power       what comes in through the charger
#   rapl      RAPL energy_uj       CPU package energy (with max_energy_range_uj)
#
# Labels are compared case-insensitively and loosely: SMC revisions and other
# hwmon drivers word the same rail differently ("System Power", "Total Power",
# "AC Power"), and only the wording varies, never the meaning.
#
# "<key>\t<sysfs path>", one per line. Nothing printed means the machine has no
# such rail (any non-Apple laptop), which is a normal answer.

for file in "${sysfs_root}/sys/class/hwmon"/hwmon*/power*_input; do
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

# RAPL package domain (intel-rapl:0, with its max_energy_range_uj beside it).
# Try the class symlink layout first, then the nested powercap layout.
for file in \
	"${sysfs_root}/sys/class/powercap"/intel-rapl*/energy_uj \
	"${sysfs_root}/sys/class/powercap"/intel-rapl/*/energy_uj \
	"${sysfs_root}/sys/class/powercap"/amd-rapl*/energy_uj \
	"${sysfs_root}/sys/class/powercap"/amd-rapl/*/energy_uj; do
	[[ -e ${file} ]] || continue
	max_file="${file%/energy_uj}/max_energy_range_uj"
	[[ -e ${max_file} ]] || continue
	printf 'rapl\t%s\t%s\n' "${file}" "${max_file}"
	break
done
