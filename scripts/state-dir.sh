#!/usr/bin/env bash
# shellcheck enable=all
# Shared state-directory guard for YASSM helper scripts.
#
# Refuses a path that contains a symlink, a directory owned by another user, or
# a non-sticky world-writable parent (for example a shared directory where a
# sibling could swap the directory between checks). On failure the caller
# exits rather than continuing with an unsafe path.

yassm_prepare_state_dir() {
	local dir=$1
	local parent owner mode uid logical physical

	uid=$(id -u) || exit 1
	umask 077

	if ! mkdir -p -- "${dir}" 2>/dev/null; then
		printf 'cannot create state directory %s\n' "${dir}" >&2
		exit 1
	fi

	if [[ ! -d ${dir} || -L ${dir} ]]; then
		printf 'refusing non-directory state path %s\n' "${dir}" >&2
		exit 1
	fi

	parent=$(dirname -- "${dir}") || exit 1

	if [[ ! -d ${parent} || -L ${parent} ]]; then
		printf 'refusing linked or missing state parent %s\n' "${parent}" >&2
		exit 1
	fi

	logical=$(realpath -s -e -- "${dir}") || exit 1
	physical=$(realpath -e -- "${dir}") || exit 1

	if [[ ${logical} != "${physical}" ]]; then
		printf 'refusing state directory through a symlink %s\n' "${dir}" >&2
		exit 1
	fi

	owner=$(stat -c %u -- "${dir}") || exit 1

	if [[ ${owner} != "${uid}" ]]; then
		printf 'refusing state directory owned by another user %s\n' "${dir}" >&2
		exit 1
	fi

	if ! chmod 700 -- "${dir}" 2>/dev/null; then
		printf 'cannot make %s private\n' "${dir}" >&2
		exit 1
	fi

	owner=$(stat -c %u -- "${parent}") || exit 1
	mode=$(stat -c %a -- "${parent}") || exit 1

	if [[ ! ${mode} =~ ^[0-7]{3,4}$ ]]; then
		printf 'refusing unexpected parent mode on %s\n' "${parent}" >&2
		exit 1
	fi

	# The parent must belong to us, or be a root-owned sticky directory such
	# as /tmp. A world-writable parent is refused unless sticky.
	if [[ ${owner} != "${uid}" ]]; then
		if [[ ${owner} != "0" ]] || (( (8#${mode} & 01000) == 0 )); then
			printf 'refusing untrusted state parent %s\n' "${parent}" >&2
			exit 1
		fi
	fi

	if (( (8#${mode} & 0002) != 0 && (8#${mode} & 01000) == 0 )); then
		printf 'refusing world-writable state parent %s\n' "${parent}" >&2
		exit 1
	fi
}
