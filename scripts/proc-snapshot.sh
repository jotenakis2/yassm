#!/usr/bin/env bash
# shellcheck enable=all
set -euo pipefail

# Print a first separator, the owner table, a second separator, then one
# /proc/<pid>/stat line per live process. Putting the owner table first means
# a process named "--stats--" or "--uids--" cannot forge the separator that
# the widget uses to split the two halves.
printf '%s\n' '--uids--'
find /proc -maxdepth 1 -type d -name '[0-9]*' -printf '%f %U\n'
printf '%s\n' '--stats--'

for stat in /proc/[0-9]*/stat; do
	[[ -r ${stat} ]] || continue
	IFS= read -r line <"${stat}" || continue
	printf '%s\n' "${line}"
done
