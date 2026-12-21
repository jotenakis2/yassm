#!/usr/bin/env bash
# Prints one line per systemd scope: scope, active services, running services,
# active timers and running timers.
# shellcheck enable=all
set -euo pipefail
shopt -s inherit_errexit

count_scope() {
	local scope=$1
	shift

	if ! command -v systemctl >/dev/null 2>&1; then
		return 0
	fi

	local listing=""
	local status=0
	listing=$(systemctl "$@" list-units --type=service,timer --all --plain --no-legend --no-pager 2>/dev/null) || status=$?

	if ((status != 0)); then
		# An unreachable or failing systemctl is unknown, not zero services.
		printf '%s\t-1\t-1\t-1\t-1\n' "${scope}"
		return 0
	fi

	awk -v scope="${scope}" '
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
	' <<<"${listing}"
}

count_scope system
count_scope user --user
