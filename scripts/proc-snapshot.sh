#!/usr/bin/env bash
# shellcheck enable=all
set -euo pipefail

# Print a first separator, the owner table, a second separator, then one
# /proc/<pid>/stat line per live process. Putting the owner table first means
# a process named "--stats--" or "--uids--" cannot forge the separator that
# the widget uses to split the two halves.
printf '%s\n' '--uids--'
# A process can exit while find walks /proc: find then prints "No such file
# or directory" and returns 1. Under `set -e` that aborted the script before
# `--stats--`, leaving the widget with an owner table and no process list.
# The owners of the entries still present are enough, so absorb the error.
find /proc -maxdepth 1 -type d -name '[0-9]*' -printf '%f %U\n' 2>/dev/null || true
printf '%s\n' '--stats--'

for stat in /proc/[0-9]*/stat; do
	[[ -r ${stat} ]] || continue
	IFS= read -r line <"${stat}" || continue
	printf '%s\n' "${line}"
done
