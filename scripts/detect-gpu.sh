#!/usr/bin/env bash
# shellcheck enable=all
set -euo pipefail
# Helpers run in command substitutions: without this, a failing probe would
# come back as a valid empty reading instead of stopping the script.
shopt -s inherit_errexit
shopt -s nullglob

# Optional fixture roots for tests; production uses the real sysfs/pci.ids.
readonly sysfs_root="${YASSM_SYSFS_ROOT:-}"
readonly pci_ids="${YASSM_PCI_IDS:-/usr/share/hwdata/pci.ids}"
readonly max_cards=4

escaped=""

# Cut a string to at most N bytes without splitting a UTF-8 character: count
# and slice in bytes under LC_ALL=C, then drop an incomplete trailing sequence.
truncate_utf8() {
	local text=$1 limit=$2
	local LC_ALL=C

	if ((${#text} <= limit)); then
		printf '%s' "${text}"
		return 0
	fi

	text=${text:0:limit}
	printf '%s' "${text}" | LC_ALL=C sed -E '
		s/[\xF0-\xF4][\x80-\xBF]{2}$//
		s/[\xE0-\xEF][\x80-\xBF]$//
		s/[\xF0-\xF4][\x80-\xBF]$//
		s/[\xC2-\xF4]$//
	'
}

json_escape() {
	escaped=$1
	escaped=${escaped//\\/\\\\}
	escaped=${escaped//\"/\\\"}
	escaped=${escaped//$'\n'/ }
	escaped=${escaped//$'\r'/ }
	escaped=${escaped//$'\t'/ }
	# JSON forbids every other C0 control character unescaped.
	escaped=${escaped//[$'\001'-$'\037']/ }
	escaped=${escaped//$'\177'/ }
	# Also neutralise C1 controls, bidi/format controls, line separators and
	# the private-use tooltip markers; LC_ALL=C keeps the UTF-8 byte patterns
	# independent of the caller's locale.
	escaped=$(printf '%s' "${escaped}" | LC_ALL=C sed -E '
		s/\xC2[\x80-\x9F]/ /g
		s/\xC2\xAD/ /g
		s/\xD8[\x80-\x85]/ /g
		s/\xD8\x9C/ /g
		s/\xDB\x9D/ /g
		s/\xDC\x8F/ /g
		s/\xE0\xA2[\x90-\x91]/ /g
		s/\xE0\xA3\xA2/ /g
		s/\xE1\xA0\x8E/ /g
		s/\xE2\x80[\x8B-\x8F]/ /g
		s/\xE2\x80[\xA8-\xAE]/ /g
		s/\xE2\x81[\xA0-\xA4]/ /g
		s/\xE2\x81[\xA6-\xAF]/ /g
		s/\xED[\xA0-\xBF][\x80-\xBF]/ /g
		s/\xEE\x80[\x80-\x8F]/ /g
		s/\xEF\xB8[\x80-\x8F]/ /g
		s/\xEF\xBB\xBF/ /g
		s/\xEF\xBF[\xB9-\xBB]/ /g
		s/\xF0\x91\x82\xBD/ /g
		s/\xF0\x91\x83\x8D/ /g
		s/\xF0\x93\x90[\xB0-\xBF]/ /g
		s/\xF0\x9B\xB2[\xA0-\xA3]/ /g
		s/\xF0\x9D\x85[\xB3-\xBA]/ /g
		s/\xF3\xA0[\x80\x81][\x80-\xBF]/ /g
	') || true
}

# Read DRIVER, PCI_SLOT_NAME and PCI_ID (vendor:device) from a uevent file.
read_uevent() {
	local file=$1 key value
	uevent_driver=""
	uevent_slot=""
	uevent_vendor=""
	uevent_device=""

	[[ -r ${file} ]] || return 0

	while IFS='=' read -r key value; do
		case ${key} in
		DRIVER) uevent_driver=${value} ;;
		PCI_SLOT_NAME) uevent_slot=${value} ;;
		PCI_ID)
			uevent_vendor=${value%%:*}
			uevent_device=${value##*:}
			;;
		*) ;;
		esac
	done <"${file}"
}

# Resolve a device name from pci.ids (device line, falling back to nothing).
pci_device_name() {
	local vendor=${1,,} device=${2,,}
	[[ -n ${vendor} && -n ${device} && -r ${pci_ids} ]] || return 0

	LC_ALL=C awk -v vendor="${vendor}" -v device="${device}" '
		BEGIN { in_vendor = 0 }
		{
			if ($0 == "" || substr($0, 1, 1) == "#") {
				next
			}

			first = substr($0, 1, 1)

			if (first != "\t" && first != " ") {
				if (in_vendor) {
					exit
				}

				if (substr($0, 1, 2) != "C " && tolower(substr($0, 1, 4)) == vendor) {
					in_vendor = 1
				}

				next
			}

			if (!in_vendor || substr($0, 1, 2) == "\t\t" || substr($0, 1, 2) == "  ") {
				next
			}

			line = substr($0, 2)
			sub(/^[ \t]+/, "", line)

			if (tolower(substr(line, 1, 4)) == device && substr(line, 5, 1) ~ /[ \t]/) {
				name = substr(line, 5)
				sub(/^[ \t]+/, "", name)
				sub(/[ \t]+$/, "", name)
				print name
				exit
			}
		}
	' "${pci_ids}"
}

# Match a card to its own hwmon through PCI_SLOT_NAME, never through the
# hwmon order or driver name (both are not stable across boots).
hwmon_for_slot() {
	local slot=$1 uevent h_slot

	[[ -n ${slot} ]] || return 0

	for uevent in "${sysfs_root}/sys/class/hwmon"/hwmon*/device/uevent; do
		[[ -r ${uevent} ]] || continue
		read_uevent "${uevent}"
		h_slot=${uevent_slot,,}
		if [[ -n ${h_slot} && ${h_slot} == "${slot}" ]]; then
			printf '%s' "${uevent%/device/uevent}"
			return 0
		fi
	done

	return 0
}

# The card's own device directory also carries hwmon when the class symlink is
# not reachable; keep it as a fallback after the PCI_SLOT_NAME match.
hwmon_for_card() {
	local device=$1 hwmon

	for hwmon in "${device}"/hwmon/hwmon*; do
		if [[ -d ${hwmon} ]]; then
			printf '%s' "${hwmon}"
			return 0
		fi
	done

	printf ''
}

card_count=0
declare -a card_kind=()
declare -a card_path=()
declare -a card_command=()
declare -a card_memory=()
declare -a card_name=()
declare -a card_slot=()
declare -a card_driver=()
declare -a card_vram_used=()
declare -a card_vram_total=()
declare -a card_vram_bytes=()
declare -a card_temp=()
declare -a card_power=()
declare -a card_card=()
declare -a card_sysfs=()

add_card() {
	local card=$1 device=$2
	local kind="" path="" command="" memory="" name=""
	local slot driver vendor device_id hwmon temp_path power_path
	local vram_used="" vram_total="" vram_bytes=0 power_status=""
	local uevent="${device}/uevent"

	read_uevent "${uevent}"
	slot=${uevent_slot}
	# The slot ends up in the nvidia-smi command string executed by QML:
	# accept only the canonical PCI address format.
	if [[ -n ${slot} && ! ${slot} =~ ^[0-9a-fA-F]{4}:[0-9a-fA-F]{2}:[0-9a-fA-F]{2}\.[0-7]$ ]]; then
		slot=""
	fi
	slot=${slot,,}
	driver=${uevent_driver}
	vendor=${uevent_vendor}
	device_id=${uevent_device}

	name=$(pci_device_name "${vendor}" "${device_id}")

	# Keep the local card id stable for the UI: gpu, gpu2, gpu3, gpu4.
	if [[ -r ${device}/gpu_busy_percent ]]; then
		kind="sysfs"
		path="${device}/gpu_busy_percent"
	elif [[ -r ${device}/agx_stats ]]; then
		kind="agx"
		path="${device}/agx_stats"
	elif [[ ${driver} == "nvidia" ]] && command -v nvidia-smi >/dev/null 2>&1; then
		kind="nvidia"
		if [[ -n ${slot} ]]; then
			command="timeout 5 nvidia-smi --query-gpu=utilization.gpu,memory.used,memory.total,temperature.gpu,power.draw --format=csv,noheader,nounits -i ${slot}"
		else
			command="timeout 5 nvidia-smi --query-gpu=utilization.gpu,memory.used,memory.total,temperature.gpu,power.draw --format=csv,noheader,nounits"
		fi
	else
		kind="none"
	fi

	if [[ -r ${device}/gpu_memory ]]; then
		memory="${device}/gpu_memory"
	fi

	if [[ -r ${device}/power/runtime_status ]]; then
		IFS= read -r power_status <"${device}/power/runtime_status" || power_status=""
	fi

	if [[ -r ${device}/mem_info_vram_used && -r ${device}/mem_info_vram_total ]]; then
		vram_used="${device}/mem_info_vram_used"
		vram_total="${device}/mem_info_vram_total"
		local raw_total

		case ${power_status} in
		suspended | suspending)
			# Reading mem_info_vram_total wakes a runtime-PM card; keep the
			# descriptor topology but report no total bytes.
			vram_bytes=0
			;;
		*)
			if IFS= read -r raw_total <"${vram_total}" && [[ ${raw_total} =~ ^[0-9]{1,18}$ ]]; then
				vram_bytes=$((10#${raw_total}))
			fi
			;;
		esac
	fi

	hwmon=$(hwmon_for_slot "${slot}")
	if [[ -z ${hwmon} ]]; then
		hwmon=$(hwmon_for_card "${device}")
	fi

	temp_path=""
	power_path=""

	if [[ -n ${hwmon} ]]; then
		for candidate in "${hwmon}"/temp*_input; do
			if [[ -r ${candidate} ]]; then
				temp_path=${candidate}
				break
			fi
		done

		if [[ -r ${hwmon}/power1_average ]]; then
			power_path="${hwmon}/power1_average"
		elif [[ -r ${hwmon}/power1_input ]]; then
			power_path="${hwmon}/power1_input"
		fi
	fi

	# A DRM node that exposes neither a GPU counter nor any per-card reading
	# (for example a display-subsystem card on Apple Silicon) is not a GPU
	# in this table.
	if [[ ${kind} == "none" && -z ${memory} && -z ${vram_total} && -z ${temp_path} && -z ${power_path} ]]; then
		return 0
	fi

	# Keep the descriptor bounded even if a malformed fixture/device appears.
	name=$(truncate_utf8 "${name}" 64)
	if [[ -z ${name} ]]; then
		name="${driver:-gpu}"
		[[ -n ${slot} ]] && name="${name} ${slot}"
	fi

	card_kind[card_count]=${kind}
	card_path[card_count]=${path}
	card_command[card_count]=${command}
	card_memory[card_count]=${memory}
	card_name[card_count]=${name}
	card_slot[card_count]=${slot}
	card_driver[card_count]=${driver}
	card_vram_used[card_count]=${vram_used}
	card_vram_total[card_count]=${vram_total}
	card_vram_bytes[card_count]=${vram_bytes}
	card_temp[card_count]=${temp_path}
	card_power[card_count]=${power_path}
	card_card[card_count]=${card}
	card_sysfs[card_count]=${device}
	card_count=$((card_count + 1))
}

# Use the card's own device symlink; cardN-eDP-1 connectors are not cards.
for card_dir in "${sysfs_root}/sys/class/drm"/card*/; do
	[[ -d ${card_dir} ]] || continue
	card=${card_dir%/}
	card=${card##*/}
	[[ ${card} =~ ^card[0-9]+$ ]] || continue
	device="${card_dir}device"
	[[ -d ${device} ]] || continue

	if ((card_count >= max_cards)); then
		break
	fi

	add_card "${card}" "${device}"
done

# No DRM card discovered: retain the previous nvidia-smi/Apple/memory
# fallbacks on the legacy single-card shape.
if ((card_count == 0)); then
	memory=""
	for file in "${sysfs_root}/sys/class/drm"/card*/device/gpu_memory; do
		if [[ -r ${file} ]]; then
			memory=${file}
			break
		fi
	done

	kind="none"
	path=""
	command=""

	for file in "${sysfs_root}/sys/class/drm"/card*/device/gpu_busy_percent; do
		if [[ -r ${file} ]]; then
			kind="sysfs"
			path=${file}
			break
		fi
	done

	if [[ ${kind} == "none" ]] && command -v nvidia-smi >/dev/null 2>&1; then
		kind="nvidia"
		command="timeout 5 nvidia-smi --query-gpu=utilization.gpu,memory.used,memory.total,temperature.gpu,power.draw --format=csv,noheader,nounits"
	elif [[ ${kind} == "none" ]]; then
		for file in "${sysfs_root}/sys/class/drm"/card*/device/agx_stats; do
			if [[ -r ${file} ]]; then
				kind="agx"
				path=${file}
				break
			fi
		done
	fi

	card_kind[0]=${kind}
	card_path[0]=${path}
	card_command[0]=${command}
	card_memory[0]=${memory}
	card_name[0]="GPU"
	card_slot[0]=""
	card_driver[0]=""
	card_vram_used[0]=""
	card_vram_total[0]=""
	card_vram_bytes[0]=0
	card_temp[0]=""
	card_power[0]=""
	card_card[0]=""
	card_sysfs[0]=""
	card_count=1
fi

# Pick the primary card: largest VRAM, then the first card with a usable
# source, then the first card. The UI keeps the primary on the bar/graph.
primary=0
best_bytes=0
for ((i = 0; i < card_count; i++)); do
	if ((card_vram_bytes[i] > best_bytes)); then
		best_bytes=${card_vram_bytes[i]}
		primary=${i}
	fi
done

if ((best_bytes == 0)); then
	for ((i = 0; i < card_count; i++)); do
		if [[ ${card_kind[i]} != "none" || -n ${card_memory[i]} ]]; then
			primary=${i}
			break
		fi
	done
fi

cards_json=""
for ((i = 0; i < card_count; i++)); do
	if ((i == 0)); then
		id="gpu"
	else
		id="gpu$((i + 1))"
	fi

	json_escape "${id}"
	id_json=${escaped}
	json_escape "${card_card[i]}"
	card_json_field=${escaped}
	json_escape "${card_driver[i]}"
	driver_json=${escaped}
	json_escape "${card_slot[i]}"
	slot_json=${escaped}
	json_escape "${card_name[i]}"
	name_json=${escaped}
	json_escape "${card_kind[i]}"
	kind_json=${escaped}
	json_escape "${card_path[i]}"
	path_json=${escaped}
	json_escape "${card_command[i]}"
	command_json=${escaped}
	json_escape "${card_memory[i]}"
	memory_json=${escaped}
	json_escape "${card_vram_used[i]}"
	vram_used_json=${escaped}
	json_escape "${card_vram_total[i]}"
	vram_total_json=${escaped}
	json_escape "${card_temp[i]}"
	temp_json=${escaped}
	json_escape "${card_power[i]}"
	power_json=${escaped}

	json_escape "${card_sysfs[i]}"
	sysfs_json=${escaped}
	printf -v entry '{"id":"%s","card":"%s","driver":"%s","slot":"%s","name":"%s","kind":"%s","path":"%s","command":"%s","memory":"%s","vramUsed":"%s","vramTotal":"%s","vramTotalBytes":"%s","temperature":"%s","power":"%s","sysfs":"%s"}' \
		"${id_json}" "${card_json_field}" "${driver_json}" "${slot_json}" "${name_json}" "${kind_json}" "${path_json}" "${command_json}" "${memory_json}" "${vram_used_json}" "${vram_total_json}" "${card_vram_bytes[i]}" "${temp_json}" "${power_json}" "${sysfs_json}"

	if [[ -n ${cards_json} ]]; then
		cards_json="${cards_json},${entry}"
	else
		cards_json=${entry}
	fi
done

json_escape "${card_kind[primary]}"
kind_json=${escaped}
json_escape "${card_path[primary]}"
path_json=${escaped}
json_escape "${card_command[primary]}"
command_json=${escaped}
json_escape "${card_memory[primary]}"
memory_json=${escaped}

if ((primary == 0)); then
	primary_id="gpu"
else
	primary_id="gpu$((primary + 1))"
fi

printf '{"kind":"%s","path":"%s","command":"%s","memory":"%s","primary":"%s","cards":[%s]}\n' \
	"${kind_json}" "${path_json}" "${command_json}" "${memory_json}" "${primary_id}" "${cards_json}"
