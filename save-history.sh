#!/usr/bin/env bash
# shellcheck enable=all
set -euo pipefail
shopt -s inherit_errexit

# Stores the graph histories so a shell restart does not empty the five-minute
# window.
#
#   save-history.sh < history.json
#
# The snapshot arrives on stdin: it is ~32 KB of JSON every fifteen seconds,
# which has no business travelling through a detached command line.
#
# Written atomically through an exclusively created file: a reader never sees a
# half-written history, and the rename replaces a link instead of following it.
# A linked state directory is refused rather than chmodded and written through.

# A tree updated under a live shell keeps the old caller working: it still
# passes the snapshot as an argument. stdin is the interface for new callers.
payload=${1:-}
max_payload=$((1024 * 1024))

if [[ -z ${payload} ]]; then
	# One byte past the cap: an oversized snapshot is rejected without being
	# read whole into the shell.
	payload=$(head -c $((max_payload + 1)))
fi

if [[ -z ${payload} ]]; then
	printf 'empty history payload\n' >&2
	exit 1
fi

if ((${#payload} > max_payload)); then
	printf 'history payload too large (limit %d bytes)\n' "${max_payload}" >&2
	exit 1
fi

umask 077
state_dir=${XDG_STATE_HOME:-${HOME}/.local/state}/yassm

if [[ -L ${state_dir} ]]; then
	printf 'refusing linked state directory %s\n' "${state_dir}" >&2
	exit 1
fi

mkdir -p -- "${state_dir}"

if [[ -L ${state_dir} || ! -d ${state_dir} ]]; then
	printf 'refusing non-directory state path %s\n' "${state_dir}" >&2
	exit 1
fi

if ! chmod 700 -- "${state_dir}" 2>/dev/null; then
	printf 'cannot make %s private\n' "${state_dir}" >&2
	exit 1
fi

tmp=$(mktemp "${state_dir}/history.XXXXXX")
trap 'rm -f -- "${tmp}"' EXIT

printf '%s' "${payload}" >"${tmp}"
chmod 600 -- "${tmp}"
mv -f -- "${tmp}" "${state_dir}/history.json"
trap - EXIT
