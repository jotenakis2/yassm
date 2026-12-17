#!/usr/bin/env bash
# shellcheck enable=all
set -euo pipefail

# Per-process storage I/O counters, one line per readable process:
#   pid <TAB> comm <TAB> read_bytes <TAB> write_bytes <TAB> effective_uid
# Only processes whose I/O counters are readable are listed; the effective UID
# lets the widget render the same PID / Process / value / User table as the
# CPU and RAM tooltips. The widget turns the cumulative counters into rates
# between two samples.
for pid in /proc/[0-9]*; do
	[[ -r ${pid}/io ]] || continue

	r=0
	w=0

	while IFS=' ' read -r key value; do
		case ${key} in
		read_bytes:) r=${value} ;;
		write_bytes:) w=${value} ;;
		*) ;;
		esac
	done 2>/dev/null <"${pid}/io" || continue

	name=""
	IFS= read -r name <"${pid}/comm" || continue
	# Keep the TSV contract: a tab or newline in comm must not create
	# extra columns or split the record.
	name=${name//$'\t'/ }
	name=${name//$'\r'/ }
	name=${name//$'\n'/ }

	uid=""
	while read -r key real effective _; do
		case ${key} in
		Uid:)
			if [[ -n ${real} && -n ${effective} ]]; then
				uid=${effective}
			fi
			break
			;;
		*) ;;
		esac
	done 2>/dev/null <"${pid}/status" || continue

	[[ -n ${uid} ]] || continue

	printf '%s\t%s\t%s\t%s\t%s\n' "${pid##*/}" "${name}" "${r}" "${w}" "${uid}"
done
