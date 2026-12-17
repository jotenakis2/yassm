#!/usr/bin/env bash
# shellcheck enable=all
set -euo pipefail
# Helpers run in command substitutions: without this, a failing probe would
# come back as a valid empty reading instead of stopping the script.
shopt -s inherit_errexit

shopt -s nullglob

sensor_label() {
	local path=$1
	local label_file
	local label
	local dir
	local device

	case "${path}" in
	/sys/class/hwmon/*/temp*_input)
		label_file="${path%_input}_label"
		if [[ -r ${label_file} ]]; then
			IFS= read -r label <"${label_file}" || true
			if [[ -n ${label} && ${label} != "temp" ]]; then
				label=${label//$'\t'/ }
				label=${label//$'\r'/ }
				label=${label//$'\n'/ }
				printf '%s\n' "${label:0:128}"
				return
			fi
		fi
		dir=${path%/*}
		device=""
		if [[ -r ${dir}/name ]]; then
			IFS= read -r device <"${dir}/name" || true
		fi
		# hwmon paths are unreadable noise; keep the device name only.
		printf '%s\n' "${device:-hwmon}"
		;;
	/sys/class/thermal/thermal_zone*/temp)
		label_file="${path%/temp}/type"
		if [[ -r ${label_file} ]]; then
			IFS= read -r label <"${label_file}" || true
			if [[ -n ${label} ]]; then
				label=${label//$'\t'/ }
				label=${label//$'\r'/ }
				label=${label//$'\n'/ }
				printf '%s\n' "${label:0:128}"
				return
			fi
		fi
		zone=${path%/temp}
		printf '%s\n' "${zone##*/}"
		;;
	*)
		printf '%s\n' "${path}"
		;;
	esac
}

# Sysfs prints plain decimal integers, but normalize anyway: bash arithmetic
# treats a leading zero as octal, which would silently corrupt a value such as
# 037300 into 15872.
normalize_raw() {
	local value=$1

	if [[ ${value} == -* ]]; then
		printf '%d' "-$((10#${value#-}))"
	else
		printf '%d' "$((10#${value}))"
	fi
}

clean_label() {
	local value=$1

	value=${value//$'\t'/ }
	value=${value//$'\r'/ }
	value=${value//$'\n'/ }
	printf '%s' "${value:0:128}"
}

# hwmon devices and thermal zones frequently expose the same physical sensor
# (for example macsmc-battery). Collect the hwmon device names and readings
# first, then skip a thermal zone that carries the same label or that reads the
# same temperature: on Apple Silicon the thermal framework mirrors the macsmc
# die sensors (cpu-pXX-thermal vs P0-cluster TpXX), which `sensors` — an hwmon
# tool — already lists under their own names.
declare -A hwmon_keys=()
declare -a hwmon_raws=()
declare -a hwmon_labels=()
declare -A seen_links=()
device_links=()
# The hwmon side carries the macsmc die clusters: their thermal_zone mirrors
# are recognised by name below, not only by value.
macsmc_die=false

for path in /sys/class/hwmon/hwmon*/temp*_input; do
	[[ -r ${path} ]] || continue

	read -r raw <"${path}" || continue
	[[ ${raw} =~ ^-?[0-9]{1,7}$ ]] || continue
	raw=$(normalize_raw "${raw}")

	if (( raw != 0 && raw > -200000 && raw < 200000 )); then
		label=$(sensor_label "${path}")
		label=$(clean_label "${label}")
		# The third field is the sysfs path relative to /sys/class: the
		# settings key is that path plus the label, so two devices that share
		# a label (and would otherwise collide) stay distinct.
		printf '%d\t%s\t%s\n' "${raw}" "${label}" "${path#/sys/class/}"
		hwmon_raws+=("${raw}")
		hwmon_labels+=("${label}")

		if [[ ${label} =~ ^P[0-9]+-cluster[[:space:]]Tp ]]; then
			macsmc_die=true
		fi

		dir=${path%/*}
		if [[ -r ${dir}/name ]]; then
			IFS= read -r device <"${dir}/name" || true
			if [[ -n ${device} ]]; then
				hwmon_keys[${device}]=1
				hwmon_keys[${device//_/-}]=1
			fi
		fi
		if [[ -e ${dir}/device && -z ${seen_links[${dir}/device]:-} ]]; then
			seen_links[${dir}/device]=1
			device_links+=("${dir}/device")
		fi
	fi
done

# Resolving the device symlinks one by one used to fork readlink for every
# sensor (the bulk of this script's cost). One call handles them all.
if ((${#device_links[@]} > 0)); then
	mapfile -t device_targets < <(readlink -f -- "${device_links[@]}" 2>/dev/null || true)

	for device in "${device_targets[@]}"; do
		[[ -n ${device} ]] && hwmon_keys[${device##*/}]=1
	done
fi

for path in /sys/class/thermal/thermal_zone*/temp; do
	[[ -r ${path} ]] || continue

	read -r raw <"${path}" || continue
	[[ ${raw} =~ ^-?[0-9]{1,7}$ ]] || continue
	raw=$(normalize_raw "${raw}")

	if (( raw != 0 && raw > -200000 && raw < 200000 )); then
		label=$(sensor_label "${path}")
		label=$(clean_label "${label}")
		if [[ -n ${hwmon_keys[${label}]:-} ]]; then
			continue
		fi

		# Apple Silicon exposes the macsmc die sensors a second time as
		# cpu-pXX-thermal zones, a subset of the P?-cluster hwmon labels. The
		# two interfaces sample asynchronously, so the value check below only
		# dedupes them while they happen to read within one step, and the zone
		# came back as a new sensor whenever the machine was busy. Match the
		# family by name when the hwmon clusters are there.
		if [[ ${macsmc_die} == true && ${label} =~ ^cpu-p[0-9]+-thermal$ ]]; then
			continue
		fi

		# A zone that tracks an hwmon reading is that same sensor under a
		# second name. The two interfaces are read milliseconds apart, so
		# allow one update step (0.2 °C) rather than requiring equality.
		duplicate=false
		for index in "${!hwmon_raws[@]}"; do
			known=${hwmon_raws[${index}]}
			# Only a same-label hwmon reading can be a mirror of this zone:
			# comparing every hwmon value hid unrelated sensors that merely
			# happened to read the same temperature.
			[[ ${hwmon_labels[${index}]} == "${label}" ]] || continue
			delta=$(( raw > known ? raw - known : known - raw ))
			if (( delta <= 200 )); then
				duplicate=true
				break
			fi
		done
		if [[ ${duplicate} == true ]]; then
			continue
		fi

		printf '%d\t%s\t%s\n' "${raw}" "${label}" "${path#/sys/class/}"
	fi
done

# Fans travel with the same scan so no extra process is needed. A standing fan
# legitimately reports 0 rpm, so unlike temperatures the value is not filtered.
for path in /sys/class/hwmon/hwmon*/fan*_input; do
	[[ -r ${path} ]] || continue

	read -r rpm <"${path}" || continue
	[[ ${rpm} =~ ^[0-9]{1,9}$ ]] || continue

	label_file="${path%_input}_label"
	label=""
	if [[ -r ${label_file} ]]; then
		IFS= read -r label <"${label_file}" || true
	fi

	if [[ -z ${label} ]]; then
		dir=${path%/*}
		device=""
		if [[ -r ${dir}/name ]]; then
			IFS= read -r device <"${dir}/name" || true
		fi
		label="${device:-hwmon} ${path##*/}"
		label=${label%_input}
	fi

	label=$(clean_label "${label}")
	printf 'fan\t%d\t%s\t%s\n' "${rpm}" "${label}" "${path#/sys/class/}"
done
