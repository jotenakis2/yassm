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
script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=state-dir.sh
source "${script_dir}/state-dir.sh"
state_dir=${XDG_STATE_HOME:-${HOME}/.local/state}/yassm

yassm_prepare_state_dir "${state_dir}"

recorder_dir="${state_dir}/recorder"

yassm_prepare_state_dir "${recorder_dir}"

# Lock the directory fd itself instead of a lock file that could be swapped
# for a symlink between the check and the open.
if command -v flock >/dev/null 2>&1; then
	exec 9<"${recorder_dir}" || exit 1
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

frame=$(mktemp -- "${recorder_dir}/.record-frame.XXXXXX")
trap 'rm -f -- "${frame}"' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
trap 'exit 129' HUP

if ((new_file == 1)); then
	if ! { printf '%s\n' "${header}"; printf '%s\n' "${payload}"; } | zstd -q -1 -T1 -c >"${frame}"; then
		printf 'recorder compression failed\n' >&2
		exit 1
	fi
elif ! printf '%s\n' "${payload}" | zstd -q -1 -T1 -c >"${frame}"; then
	printf 'recorder compression failed\n' >&2
	exit 1
fi

frame_size=$(stat -c %s -- "${frame}" 2>/dev/null || printf '0')
[[ ${frame_size} =~ ^[0-9]+$ ]] || frame_size=0
if ((frame_size == 0)); then
	printf 'recorder compression failed\n' >&2
	exit 1
fi
if ((frame_size > max_bytes)); then
	printf 'recorder frame exceeds size cap\n' >&2
	exit 1
fi

# Rotate the active stream at half the total budget: the renamed segment is
# an ordinary completed file the oldest-first prune can shed, while the fresh
# segment still fits beside it. Without this, one long session would be
# exempt from pruning and could grow past max_bytes.
rotate_bytes=$((max_bytes / 2))
if ((new_file == 0)) && ((original_size + frame_size > rotate_bytes)); then
	new_file=1
	if ! { printf '%s\n' "${header}"; printf '%s\n' "${payload}"; } | zstd -q -1 -T1 -c >"${frame}"; then
		printf 'recorder compression failed\n' >&2
		exit 1
	fi
	frame_size=$(stat -c %s -- "${frame}" 2>/dev/null || printf '0')
	[[ ${frame_size} =~ ^[0-9]+$ ]] || frame_size=0
	if ((frame_size == 0)); then
		printf 'recorder compression failed\n' >&2
		exit 1
	fi
	if ((frame_size > max_bytes)); then
		printf 'recorder frame exceeds size cap\n' >&2
		exit 1
	fi

	stamp=$(date +%s%N)
	base=${file%.csv.zst}
	archive="${base}-${stamp}.csv.zst"
	suffix=1
	while [[ -e ${archive} || -L ${archive} ]]; do
		archive="${base}-${stamp}-${suffix}.csv.zst"
		suffix=$((suffix + 1))
	done
	mv -T -- "${file}" "${archive}" || {
		printf 'recorder rotation failed\n' >&2
		exit 1
	}
	original_size=0
fi

# Retention by age, then by total size. Prune before appending so the total
# never exceeds max_bytes, and keep the active file being written only while
# the rotated segments and other streams make room oldest-first.
if ((retention_days > 0)); then
	timeout 5 find "${recorder_dir}" -maxdepth 1 -type f -name '*.csv.zst' -mmin +"$((retention_days * 1440))" -delete 2>/dev/null || true
fi

shopt -s nullglob
files=("${recorder_dir}"/*.csv.zst)
total=0

for tracked in "${files[@]}"; do
	[[ -f ${tracked} && ! -L ${tracked} ]] || continue
	size=$(stat -c %s -- "${tracked}" 2>/dev/null || printf '0')
	[[ ${size} =~ ^[0-9]+$ ]] || size=0
	total=$((total + size))
done

while ((total + frame_size > max_bytes)); do
	pruned=0
	while IFS=$'\t' read -r _ path; do
		((total + frame_size > max_bytes)) || break
		[[ -n ${path} && ${path} != "${file}" && -f ${path} && ! -L ${path} ]] || continue
		size=$(stat -c %s -- "${path}" 2>/dev/null || printf '0')
		[[ ${size} =~ ^[0-9]+$ ]] || size=0
		((size > 0)) || continue
		rm -f -- "${path}" || continue
		total=$((total - size))
		pruned=1
	done < <(timeout 5 find "${recorder_dir}" -maxdepth 1 -type f -name '*.csv.zst' -printf '%T@\t%p\n' 2>/dev/null | sort -n || true)

	((pruned == 1)) || break
done

if ((total + frame_size > max_bytes)); then
	printf 'recorder size cap could not be met\n' >&2
	exit 1
fi

# Each flush is one independent zstd frame; dd opens with O_APPEND|O_NOFOLLOW
# and syncs the file before returning. A failed write is truncated back to the
# previous frame boundary.
if ! timeout 5 dd of="${file}" oflag=append,nofollow conv=notrunc,fsync status=none <"${frame}"; then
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
