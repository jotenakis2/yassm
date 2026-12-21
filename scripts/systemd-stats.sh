#!/usr/bin/env bash
# Prints one line per systemd scope: scope, active services, running services,
# active timers and running timers.
# shellcheck enable=all
set -euo pipefail
shopt -s inherit_errexit

count_scope() {
	local scope=$1
	shift

	{
		systemctl "$@" list-units --type=service,timer --all --plain --no-legend --no-pager 2>/dev/null || true
	} | awk -v scope="${scope}" '
		{
			unit = $1
			active = $3
			state = $4
			if (unit ~ /\.service$/) {
				if (active == "active") sa++
				if (state == "running") sr++
			} else if (unit ~ /\.timer$/) {
				if (active == "active") ta++
				if (state == "running") tr++
			}
		}
		END {
			printf "%s\t%d\t%d\t%d\t%d\n", scope, sa + 0, sr + 0, ta + 0, tr + 0
		}
	'
}

count_scope system
count_scope user --user
