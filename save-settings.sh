#!/usr/bin/env bash
# shellcheck enable=all
set -euo pipefail
shopt -s inherit_errexit

# Snapshot of this widget's settings, so a bar layout accident (the widget
# removed from shell.json) can be undone with restore-settings.sh.
#
# The entry arrives on stdin as JSON: arguments are visible to every local
# user through /proc, and the settings carry the click commands. The file is
# private — directory 0700, staging file created exclusively with mktemp and
# mode 0600 — and replaced with a rename so a crash cannot truncate it.

[[ ${#} -eq 0 ]] || {
	printf 'save-settings.sh reads its JSON on stdin\n' >&2
	exit 2
}

umask 077
state_dir=${XDG_STATE_HOME:-${HOME}/.local/state}/yassm

mkdir -p -- "${state_dir}"
chmod 700 -- "${state_dir}" 2>/dev/null || true

tmp=$(mktemp "${state_dir}/settings.json.XXXXXX")
trap 'rm -f -- "${tmp}"' EXIT

cat >"${tmp}"
chmod 600 -- "${tmp}"
mv -f -- "${tmp}" "${state_dir}/settings.json"
trap - EXIT
