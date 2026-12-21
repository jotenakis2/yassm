#!/usr/bin/env bash
# shellcheck enable=all
set -euo pipefail
shopt -s inherit_errexit

# Appends one alert event to the history the alerts report reads.
#
#   alerts-log.sh <key> <label>
#
# The log is a short ring: the last 200 events, one per line,
# `<epoch>\t<key>\t<label>`.
#
# Links are refused at every level: a linked state directory would send the
# chmod and the history into its target, a linked or non-regular log would
# redirect or stall the writer. `dd` is used for the opens because it is the
# only core tool that exposes O_NOFOLLOW; `timeout` bounds an open that would
# otherwise wait forever on a FIFO.

key=${1:?usage: alerts-log.sh <key> <label>}
label=${2:-}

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

# One tab-separated row: a label cannot smuggle a tab or a newline into the
# history, and both fields stay short even if a caller passes something huge.
key=${key//[^a-z]/}
key=${key:0:32}
[[ -n ${key} ]] || key=alert
label=${label//$'\t'/ }
label=${label//$'\r'/ }
label=${label//$'\n'/ }
# Neutralise all remaining controls (ESC/ANSI sequences, C1), bidi/format
# controls, line separators and the private-use tooltip markers: the label
# comes from process names and is later printed in a terminal report.
label=$(printf '%s' "${label}" | LC_ALL=C sed -E '
	s/[\x00-\x1F\x7F]/ /g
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
label=$(truncate_utf8 "${label}" 512)

umask 077
script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=state-dir.sh
source "${script_dir}/state-dir.sh"
state_dir=${XDG_STATE_HOME:-${HOME}/.local/state}/yassm

yassm_prepare_state_dir "${state_dir}"

log=${state_dir}/alerts.log

# Serialise append+rotation on the directory fd itself: no lock file path to
# race with a symlink. Two bar instances can log at the same time on a
# multi-monitor setup, and an append between another writer's read and rename
# would be lost.
if command -v flock >/dev/null 2>&1; then
	exec 9<"${state_dir}" || exit 1
	flock -x -w 5 9 || exit 1
fi

if [[ -L ${log} ]] || { [[ -e ${log} ]] && [[ ! -f ${log} ]]; }; then
	printf 'refusing non-regular %s\n' "${log}" >&2
	exit 1
fi

now=$(date +%s)

# O_APPEND and O_NOFOLLOW: the line is added atomically, and a symlink at the
# log path is an error rather than a target. notrunc keeps dd from emptying the
# file before appending.
printf '%s\t%s\t%s\n' "${now}" "${key}" "${label}" \
	| timeout 5 dd of="${log}" oflag=append,nofollow conv=notrunc status=none

# Rotate through an exclusively created file next to the log: there is no fixed
# temporary name to pre-plant, and the rename replaces the log itself instead
# of following it.
tmp=$(mktemp -- "${state_dir}/.alerts.log.XXXXXX")
trap 'rm -f -- "${tmp}"' EXIT

# Cap the read before parsing: the tail only ever sees the last 256 KiB, so
# a planted or runaway log cannot be pulled into the shell whole. dd skips
# straight to the tail through its O_NOFOLLOW open instead of reading the whole
# file from the start.
log_size=0
if ! log_size=$(stat -c %s -- "${log}" 2>/dev/null); then
	log_size=0
fi
if [[ ! ${log_size} =~ ^[0-9]+$ ]]; then
	log_size=0
fi
skip_bytes=0
if ((log_size > 262144)); then
	skip_bytes=$((log_size - 262144))
fi
if ((skip_bytes > 0)); then
	# The bounded read starts in the middle of a line or UTF-8 character: drop
	# that partial first line so the log starts on a record boundary.
	timeout 5 dd if="${log}" iflag=nofollow,skip_bytes,count_bytes skip="${skip_bytes}" count=262144 status=none 2>/dev/null | tail -c 262144 | tail -n +2 | tail -n 200 >"${tmp}"
else
	timeout 5 dd if="${log}" iflag=nofollow,skip_bytes,count_bytes skip="${skip_bytes}" count=262144 status=none 2>/dev/null | tail -c 262144 | tail -n 200 >"${tmp}"
fi
chmod 600 -- "${tmp}"
mv -fT -- "${tmp}" "${log}"
trap - EXIT
