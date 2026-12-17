#!/usr/bin/env bash
# shellcheck enable=all
set -euo pipefail
shopt -s inherit_errexit

# Prints four lines: the locale-aware short dates (e.g. "9 sept. 2026") and
# the matching Unix timestamps for the installation and for the last package
# upgrade. QML needs the timestamps to show ages in days without parsing a
# translated month name.
#
# The installation date is the oldest plausible source, not merely the first
# line of pacman.log: a truncated or rotated log starts at the oldest surviving
# transaction, which is later than the real install. Candidates are the log,
# the root filesystem birth time and the INSTALLDATE of the base package.
#
# Test hooks, only read when set:
#   YASSM_PACMAN_LOG  alternate pacman.log
#   YASSM_BASE_DESC   alternate /var/lib/pacman/local
#   YASSM_FS_BIRTH    alternate `stat -c %W /` (use 0 for "unavailable")
log_path=${YASSM_PACMAN_LOG:-/var/log/pacman.log}
base_dirs=${YASSM_BASE_DESC:-/var/lib/pacman/local}
now=$(date +%s)
floor=$((946684800)) # 2000-01-01
ceiling=$((now + 86400))

format_date() {
	local value=$1
	local formatted

	if formatted=$(date -d "${value}" +"%-d %b %Y" 2>/dev/null); then
		printf '%s\n' "${formatted}"
	else
		printf '\n'
	fi
}

# Prints the value when it is a plausible epoch, nothing otherwise. Called in
# command substitution, never in a condition, so `set -e` stays meaningful.
keep_stamp() {
	local value=$1

	[[ ${value} =~ ^[0-9]{1,12}$ ]] || return 0
	((value > floor && value < ceiling)) || return 0
	printf '%s\n' "${value}"
}

# Last package upgrade: the most recent "[ALPM] starting full system upgrade"
# or "[ALPM] upgraded ..." line. Reading the log costs a few milliseconds and
# avoids guessing from a directory timestamp, which removals also touch.
print_update_date() {
	local last
	local value
	local stamp

	last=$(tail -c 2097152 -- "${log_path}" 2>/dev/null | tail -n 5000 | grep -E '^\[[0-9]{4}-[0-9]{2}-[0-9]{2}T[^]]+\] \[ALPM\] (starting full system upgrade|upgraded )' | tail -n 1 || true)

	if [[ ${last} =~ ^\[([0-9]{4}-[0-9]{2}-[0-9]{2})T ]]; then
		value=${BASH_REMATCH[1]}
		stamp=$(date -d "${value}" +%s 2>/dev/null || true)
		format_date "${value}"
		printf '%s\n' "${stamp}"
	else
		printf '\n\n'
	fi
}

# The first pacman transaction is the installation itself (Omarchy is
# Arch-based), but only while the log still starts there.
log_stamp=""
first=$(head -c 65536 -- "${log_path}" 2>/dev/null | head -n 1 || true)

if [[ ${first} =~ ^\[([0-9]{4}-[0-9]{2}-[0-9]{2})T ]]; then
	log_stamp=$(date -d "${BASH_REMATCH[1]}" +%s 2>/dev/null || true)
fi

log_stamp=$(keep_stamp "${log_stamp}")

# Birth time of the root filesystem (btrfs, ext4, xfs): survives a purged log.
if [[ -n ${YASSM_FS_BIRTH+x} ]]; then
	fs_stamp=${YASSM_FS_BIRTH}
else
	fs_stamp=$(stat -c %W / 2>/dev/null || true)
fi

fs_stamp=$(keep_stamp "${fs_stamp}")

# INSTALLDATE of base: the last resort when %W is unavailable (overlayfs, old
# ext4) and the log was purged.
base_stamp=""
for desc in "${base_dirs}"/base-*/desc; do
	[[ -r ${desc} ]] || continue

	value=$(awk '/^%INSTALLDATE%$/ { getline; print; exit }' "${desc}")
	value=$(keep_stamp "${value}")
	[[ -n ${value} ]] || continue

	if [[ -z ${base_stamp} ]] || ((value < base_stamp)); then
		base_stamp=${value}
	fi
done

# A log far older than the filesystem is a foreign or restored log: drop it.
if [[ -n ${log_stamp} && -n ${fs_stamp} ]] && ((fs_stamp - log_stamp > 2592000)); then
	log_stamp=""
fi

# The true install is the earliest of what survived.
stamp=""
for candidate in "${log_stamp}" "${fs_stamp}" "${base_stamp}"; do
	[[ -n ${candidate} ]] || continue

	if [[ -z ${stamp} ]] || ((candidate < stamp)); then
		stamp=${candidate}
	fi
done

if [[ -n ${stamp} ]]; then
	format_date "@${stamp}"
	printf '%s\n' "${stamp}"
else
	printf '\n\n'
fi

print_update_date
