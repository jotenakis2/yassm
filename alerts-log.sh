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
# Every open avoids following a symlink: `dd` is the only core tool that
# exposes O_NOFOLLOW here. A stale link at alerts.log — or a pre-planted
# temporary path — therefore makes the write fail instead of redirecting it
# into another file.

key=${1:?usage: alerts-log.sh <key> <label>}
label=${2:-}

umask 077
state_dir=${XDG_STATE_HOME:-${HOME}/.local/state}/yassm
mkdir -p -- "${state_dir}"

if ! chmod 700 -- "${state_dir}" 2>/dev/null; then
	printf 'cannot make %s private\n' "${state_dir}" >&2
	exit 1
fi

log=${state_dir}/alerts.log
now=$(date +%s)

# O_APPEND and O_NOFOLLOW: the line is added atomically, and a symlink at the
# log path is an error rather than a target.
printf '%s\t%s\t%s\n' "${now}" "${key}" "${label}" \
	| dd of="${log}" oflag=append,nofollow conv=notrunc status=none

# Rotate through an exclusively created file next to the log: there is no fixed
# temporary name to pre-plant, and the rename replaces the log itself instead
# of following it.
tmp=$(mktemp "${state_dir}/.alerts.log.XXXXXX")
trap 'rm -f -- "${tmp}"' EXIT

dd if="${log}" iflag=nofollow status=none | tail -n 200 >"${tmp}"
chmod 600 -- "${tmp}"
mv -f -- "${tmp}" "${log}"
trap - EXIT
