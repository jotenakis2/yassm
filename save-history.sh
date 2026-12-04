#!/usr/bin/env bash
# shellcheck enable=all
set -euo pipefail

# Stores the graph histories so a shell restart does not empty the five-minute
# window.
#
#   save-history.sh '<json>'
#
# Written atomically: a reader never sees a half-written file.

payload=${1:?usage: save-history.sh <json>}

state_dir=${XDG_STATE_HOME:-${HOME}/.local/state}/yassm
mkdir -p "${state_dir}"

tmp=$(mktemp "${state_dir}/history.XXXXXX")
trap 'rm -f "${tmp}"' EXIT

printf '%s' "${payload}" >"${tmp}"
mv -f "${tmp}" "${state_dir}/history.json"
