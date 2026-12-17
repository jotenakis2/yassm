#!/usr/bin/env bash
# shellcheck enable=all
set -euo pipefail
shopt -s inherit_errexit

# Append one compressed CSV frame to the recorder stream.
#
#   record-write.sh <samples|processes> <session> <header> <max_bytes> <retention_days>
#
# stdin carries the CSV lines (capped at 1 MiB). zstd runs in single-threaded
# fastest mode (-1 -T1): recording must stay cheap for the machine. Frame
# checksums stay enabled, and a failed append is rolled back so a partial
# frame cannot corrupt the stream.
#
# The recorder directory is private and refuses links; every append uses
# O_APPEND|O_NOFOLLOW and fsync; zstd emits independent concatenated frames so
# `zstd -dc` reads the whole stream.

kind=${1:?usage: record-write.sh <kind> <session> <header> <max_bytes> <retention_days>}
session=${2:?usage}
header=${3:?usage}
max_bytes=${4:-268435456}
retention_days=${5:-7}

case ${kind} in
samples | processes) : ;;
*)
	printf 'invalid recorder stream\n' >&2
	exit 3
	;;
esac

[[ ${session} =~ ^[0-9]{1,20}$ ]] || {
	printf 'invalid recorder session\n' >&2
	exit 3
}
[[ ${max_bytes} =~ ^[0-9]{1,12}$ ]] || {
	printf 'invalid recorder size cap\n' >&2
	exit 3
}
[[ ${retention_days} =~ ^[0-9]{1,3}$ ]] || {
	printf 'invalid recorder retention\n' >&2
	exit 3
}
[[ -n ${header} && ${header} != *$'\n'* && ${header} != *$'\t'* ]] || {
	printf 'invalid recorder header\n' >&2
	exit 3
}

command -v zstd >/dev/null 2>&1 || {
	printf 'zstd is required for recording\n' >&2
	exit 1
}

max_payload=$((1024 * 1024))
payload=$(head -c $((max_payload + 1)) || true)

if [[ -z ${payload} ]]; then
	printf 'empty recorder payload\n' >&2
	exit 1
fi

if ((${#payload} > max_payload)); then
	printf 'recorder payload too large (limit %d bytes)\n' "${max_payload}" >&2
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

recorder_dir="${state_dir}/recorder"

if [[ -L ${recorder_dir} ]]; then
	printf 'refusing linked recorder directory %s\n' "${recorder_dir}" >&2
	exit 1
fi

mkdir -p -- "${recorder_dir}"

if [[ -L ${recorder_dir} || ! -d ${recorder_dir} ]]; then
	printf 'refusing non-directory recorder path %s\n' "${recorder_dir}" >&2
	exit 1
fi

if ! chmod 700 -- "${recorder_dir}" 2>/dev/null; then
	printf 'cannot make %s private\n' "${recorder_dir}" >&2
	exit 1
fi

lock="${recorder_dir}/.lock"

if [[ -L ${lock} ]] || { [[ -e ${lock} ]] && [[ ! -f ${lock} ]]; }; then
	printf 'refusing non-regular recorder lock %s\n' "${lock}" >&2
	exit 1
fi

if command -v flock >/dev/null 2>&1; then
	exec 9>>"${lock}" || exit 1
	flock -x -w 5 9 || exit 1
fi

file="${recorder_dir}/${kind}-${session}.csv.zst"

if [[ -L ${file} ]] || { [[ -e ${file} ]] && [[ ! -f ${file} ]]; }; then
	printf 'refusing non-regular recorder file %s\n' "${file}" >&2
	exit 1
fi

new_file=0

if [[ ! -s ${file} ]]; then
	new_file=1
fi

original_size=0
if [[ -e ${file} ]]; then
	original_size=$(stat -c %s -- "${file}" 2>/dev/null || printf '0')
	[[ ${original_size} =~ ^[0-9]+$ ]] || original_size=0
fi

# Each flush is one independent zstd frame; dd opens with O_APPEND|O_NOFOLLOW
# and syncs the file before returning. If compression, the timeout or the
# write fails midway, truncate back to the previous frame boundary.
if ! {
	if ((new_file == 1)); then
		printf '%s\n' "${header}"
	fi
	printf '%s\n' "${payload}"
} | zstd -q -1 -T1 -c | timeout 5 dd of="${file}" oflag=append,nofollow conv=notrunc,fsync status=none; then
	if [[ -L ${file} ]] || { [[ -e ${file} ]] && [[ ! -f ${file} ]]; }; then
		printf 'refusing non-regular recorder file %s\n' "${file}" >&2
		exit 1
	fi
	if [[ -e ${file} ]]; then
		truncate -s "${original_size}" -- "${file}" 2>/dev/null || true
	fi
	printf 'recorder append failed; rolled back\n' >&2
	exit 1
fi

# Retention by age, then by total size (oldest files first, never the file
# that was just written).
if ((retention_days > 0)); then
	timeout 5 find "${recorder_dir}" -maxdepth 1 -type f -name '*.csv.zst' -mmin +"$((retention_days * 1440))" -delete 2>/dev/null || true
fi

shopt -s nullglob
files=("${recorder_dir}"/*.csv.zst)
total=0

for tracked in "${files[@]}"; do
	size=$(stat -c %s -- "${tracked}" 2>/dev/null || printf '0')
	total=$((total + size))
done

if ((total > max_bytes)); then
	while IFS=$'\t' read -r _ path; do
		((total > max_bytes)) || break
		[[ -n ${path} && ${path} != "${file}" && -f ${path} && ! -L ${path} ]] || continue
		size=$(stat -c %s -- "${path}" 2>/dev/null || printf '0')
		((size > 0)) || continue
		rm -f -- "${path}" || continue
		total=$((total - size))
	done < <(timeout 5 find "${recorder_dir}" -maxdepth 1 -type f -name '*.csv.zst' -printf '%T@\t%p\n' 2>/dev/null | sort -n || true)
fi
