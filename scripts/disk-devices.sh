#!/usr/bin/env bash
# shellcheck enable=all
set -euo pipefail

# List whole disks with their usability flag for the DISK I/O table:
#   name <TAB> 0 (real) | 1 (ignored/fake)
# udev marks hidden or unusable namespaces (for example Apple's special
# NVMe namespaces) with UDISKS_IGNORE=1 or SYSTEMD_READY=0; sysfs hidden=1
# is honoured too. Partitions are skipped; the table only lists whole disks.

readonly sysfs_root="${YASSM_SYSFS_ROOT:-}"
readonly udev_root="${YASSM_UDEV_ROOT:-/run/udev/data}"
readonly diskstats="${YASSM_DISKSTATS:-/proc/diskstats}"

while read -r major minor name _; do
	[[ -n ${name:-} ]] || continue
	if [[ ! ${name} =~ ^(nvme[0-9]+n[0-9]+|sd[a-z]+|vd[a-z]+|mmcblk[0-9]+|xvd[a-z]+|dasd[a-z]+)$ ]]; then
		continue
	fi

	status=0
	hidden_file="${sysfs_root}/sys/block/${name}/hidden"

	if [[ -r ${hidden_file} ]]; then
		IFS= read -r hidden <"${hidden_file}" || hidden=0
		if [[ ${hidden} == 1 ]]; then
			status=1
		fi
	fi

	udev_file="${udev_root}/b${major}:${minor}"

	if [[ ${status} == 0 && -r ${udev_file} ]]; then
		while IFS= read -r line; do
			case ${line} in
			E:UDISKS_IGNORE=1 | E:SYSTEMD_READY=0)
				status=1
				;;
			*) ;;
			esac
		done <"${udev_file}"
	fi

	printf '%s\t%s\n' "${name}" "${status}"
done <"${diskstats}"
