#!/usr/bin/env bash
# shellcheck enable=all
set -euo pipefail

# Appends one alert event to the history the alerts report reads.
#
#   alerts-log.sh <key> <label>
#
# The log is a short ring: the last 200 events, one per line,
# `<epoch>\t<key>\t<label>`.

key=${1:?usage: alerts-log.sh <key> <label>}
label=${2:-}

state_dir=${XDG_STATE_HOME:-${HOME}/.local/state}/yassm
mkdir -p "${state_dir}"
log=${state_dir}/alerts.log

now=$(date +%s)
printf '%s\t%s\t%s\n' "${now}" "${key}" "${label}" >>"${log}"

tail -n 200 "${log}" >"${log}.tmp"
mv -f "${log}.tmp" "${log}"
