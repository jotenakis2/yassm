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

# One tab-separated row: a label cannot smuggle a tab or a newline into the
# history, and both fields stay short even if a caller passes something huge.
key=${key//[^a-z]/}
key=${key:0:32}
[[ -n ${key} ]] || key=alert
label=${label//$'\t'/ }
label=${label//$'\r'/ }
label=${label//$'\n'/ }
# Strip all remaining C0 controls and DEL (including ESC/ANSI sequences): the
# label comes from process names and is later printed in a terminal report.
label=$(printf '%s' "${label}" | tr -d '\000-\010\013\014\016-\037\177') || true
label=${label:0:512}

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
# a planted or runaway log cannot be pulled into the shell whole.
timeout 5 dd if="${log}" iflag=nofollow status=none 2>/dev/null | tail -c 262144 | tail -n 200 >"${tmp}"
chmod 600 -- "${tmp}"
mv -fT -- "${tmp}" "${log}"
trap - EXIT
