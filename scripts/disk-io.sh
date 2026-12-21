#!/usr/bin/env bash
# shellcheck enable=all
set -euo pipefail

# Per-process storage I/O counters, one line per readable process:
#   pid <TAB> comm <TAB> read_bytes <TAB> write_bytes <TAB> effective_uid <TAB> starttime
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
	{ name=$(<"${pid}/comm"); } 2>/dev/null || name=""
	# Keep the TSV contract: a tab or newline in comm must not create
	# extra columns or split the record.
	name=${name//$'\t'/ }
	name=${name//$'\r'/ }
	name=${name//$'\n'/ }
	if [[ -z ${name} ]]; then
		name="pid ${pid##*/}"
	fi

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

	starttime=""
	stat_line=""
	{ stat_line=$(<"${pid}/stat"); } 2>/dev/null || stat_line=""
	if [[ -n ${stat_line} ]]; then
		rest=${stat_line##*) }
		# shellcheck disable=SC2206 # whitespace-split of /proc stat fields is intentional
		read -r -a stat_fields <<<"${rest}"
		if [[ ${stat_fields[19]:-} =~ ^[0-9]+$ ]]; then
			starttime=${stat_fields[19]}
		fi
	fi

	printf '%s\t%s\t%s\t%s\t%s\t%s\n' "${pid##*/}" "${name}" "${r}" "${w}" "${uid}" "${starttime}"
done
