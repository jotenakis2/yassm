#!/usr/bin/env bash
# shellcheck enable=all
set -euo pipefail
shopt -s inherit_errexit

# Network session totals, kept across shell restarts but not across a reboot:
# the file records the boot id it belongs to, and `read` prints nothing when it
# does not match the running boot.
#
# A linked state directory, or a linked/non-regular state file, is refused:
# reading a FIFO would block the caller, and a link would read or write another
# file.

state_dir=${XDG_STATE_HOME:-${HOME}/.local/state}/yassm
state_file=${state_dir}/net-session
boot_id=""
IFS= read -r boot_id </proc/sys/kernel/random/boot_id || true

if [[ -L ${state_dir} ]]; then
	printf 'refusing linked state directory %s\n' "${state_dir}" >&2
	exit 1
fi

case ${1:-read} in
read)
	[[ -f ${state_file} && ! -L ${state_file} ]] || exit 0

	# One short line: refuse an oversized file, cap the read, and bound each
	# field length, so neither the parse nor the echo can be made arbitrarily
	# long by a planted file.
	size=$(stat -c %s -- "${state_file}") || exit 0
	[[ ${size} =~ ^[0-9]+$ ]] || exit 0
	((size <= 1024)) || exit 0

	record=$(timeout 5 dd if="${state_file}" iflag=nofollow bs=1024 count=1 status=none) || exit 0
	saved_boot=""
	saved_rx=0
	saved_tx=0
	read -r saved_boot saved_rx saved_tx <<<"${record}" || true

	[[ ${saved_boot} == "${boot_id}" ]] || exit 0
	[[ ${saved_rx} =~ ^[0-9]{1,18}$ && ${saved_tx} =~ ^[0-9]{1,18}$ ]] || exit 0

	printf '%s %s\n' "${saved_rx}" "${saved_tx}"
	;;
write)
	[[ -n ${boot_id} ]] || exit 1

	rx=${2:-0}
	tx=${3:-0}

	if [[ ! ${rx} =~ ^[0-9]{1,18}$ || ! ${tx} =~ ^[0-9]{1,18}$ ]]; then
		printf 'usage: %s [read|write <rx_kb> <tx_kb>]\n' "$0" >&2
		exit 2
	fi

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

	tmp=$(mktemp -- "${state_dir}/.net-session.XXXXXX")
	trap 'rm -f -- "${tmp}"' EXIT

	printf '%s %s %s\n' "${boot_id}" "${rx}" "${tx}" >"${tmp}"
	chmod 600 -- "${tmp}"
	mv -f -- "${tmp}" "${state_file}"
	trap - EXIT
	;;
*)
	printf 'usage: %s [read|write <rx_kb> <tx_kb>]\n' "$0" >&2
	exit 2
	;;
esac
