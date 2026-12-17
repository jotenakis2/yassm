#!/usr/bin/env bash
# shellcheck enable=all
set -euo pipefail
shopt -s inherit_errexit

# Battery timestamps: when the cable state and the charging state last changed.
# Stored in the user state dir so the tooltip keeps the right durations across
# shell restarts.
#
#   plugged <0|1>
#   plugged_since <epoch_ms>
#   charging_since <epoch_ms>   (0 when not charging)
#
# A linked state directory, or a linked/non-regular state file, is refused:
# reading a FIFO would block the caller, and a link would read or write another
# file. Writes go through an exclusively created file and a rename.

state_dir=${XDG_STATE_HOME:-${HOME}/.local/state}/yassm
state_file=${state_dir}/power
boot_id=""
IFS= read -r boot_id </proc/sys/kernel/random/boot_id || true

if [[ -L ${state_dir} ]]; then
	printf 'refusing linked state directory %s\n' "${state_dir}" >&2
	exit 1
fi

case ${1:-read} in
read)
	[[ -f ${state_file} && ! -L ${state_file} ]] || exit 0

	# Tiny record: refuse an oversized file, and cap the read anyway so a file
	# that grows between the check and the read cannot reach the shell whole.
	size=$(stat -c %s -- "${state_file}") || exit 0
	[[ ${size} =~ ^[0-9]+$ ]] || exit 0
	((size <= 4096)) || exit 0

	timeout 5 dd if="${state_file}" iflag=nofollow bs=4096 count=1 status=none
	;;
write)
	plugged=${2:-0}
	plugged_since=${3:-0}
	charging_since=${4:-0}

	case ${plugged} in
	0 | 1) ;;
	*)
		printf 'usage: %s [read|write <0|1> <plugged_ms> <charging_ms>]\n' "$0" >&2
		exit 2
		;;
	esac

	for value in "${plugged_since}" "${charging_since}"; do
		if [[ ! ${value} =~ ^[0-9]{1,18}$ ]]; then
			printf 'usage: %s [read|write <0|1> <plugged_ms> <charging_ms>]\n' "$0" >&2
			exit 2
		fi
	done

	umask 077
	mkdir -p -- "${state_dir}"

	if [[ -L ${state_dir} || ! -d ${state_dir} ]]; then
		printf 'refusing non-directory state path %s\n' "${state_dir}" >&2
		exit 1
	fi

	if ! chmod 700 -- "${state_dir}" 2>/dev/null; then
		printf 'cannot make %s private\n' "${state_dir}" >&2
		exit 1
	fi

	tmp=$(mktemp -- "${state_dir}/.power.XXXXXX")
	trap 'rm -f -- "${tmp}"' EXIT

	printf 'boot %s\nplugged %s\nplugged_since %s\ncharging_since %s\n' \
		"${boot_id}" "${plugged}" "${plugged_since}" "${charging_since}" >"${tmp}"
	chmod 600 -- "${tmp}"
	mv -f -- "${tmp}" "${state_file}"
	trap - EXIT
	;;
*)
	printf 'usage: %s [read|write <0|1> <plugged_ms> <charging_ms>]\n' "$0" >&2
	exit 2
	;;
esac
