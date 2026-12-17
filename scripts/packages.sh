#!/usr/bin/env bash
# shellcheck enable=all
set -euo pipefail
shopt -s inherit_errexit

# Counts the packages this machine carries. One "<key>\t<count>" per line, and
# -1 for a tool that is not installed, so the tooltip can show a dash instead
# of a fake zero.
#
#   pacman_explicit   packages the user asked for (`pacman -Qe`)
#   pacman_total      everything in the local database, dependencies included
#   pacman_foreign    packages no repository provides (`pacman -Qm`): AUR
#                     builds and local packages
#   flatpak_user      flatpak packages installed per user, runtimes included
#   flatpak_system    flatpak packages installed system-wide, runtimes included
#   mise_user         tools a user config declares
#   mise_system       tools only /etc/mise declares
#   omarchy_plugins_enabled  third-party Omarchy plugins the shell loads
#   omarchy_plugins_total    third-party Omarchy plugins installed
#
# Flatpak counts every installation, runtimes included: a runtime is a
# package the machine carries, and the bar total is about what is installed,
# not about what the user picked. `mise ls --global` ignores the project in the
# current directory: the counts are about the machine, not about where the
# shell happens to stand.

count_lines() {
	local text=${1-}

	awk 'NF > 0' <<<"${text}" | wc -l | tr -d ' '
}

if command -v pacman >/dev/null 2>&1; then
	explicit_status=0
	total_status=0
	foreign_status=0
	explicit_listing=$(timeout --kill-after=2 10 pacman -Qe 2>/dev/null) || explicit_status=$?
	total_listing=$(timeout --kill-after=2 10 pacman -Q 2>/dev/null) || total_status=$?
	foreign_listing=$(timeout --kill-after=2 10 pacman -Qm 2>/dev/null) || foreign_status=$?

	if ((explicit_status == 0)); then
		explicit_count=$(count_lines "${explicit_listing}")
		printf 'pacman_explicit\t%s\n' "${explicit_count}"
	else
		printf 'pacman_explicit\t-1\n'
	fi
	if ((total_status == 0)); then
		total_count=$(count_lines "${total_listing}")
		printf 'pacman_total\t%s\n' "${total_count}"
	else
		printf 'pacman_total\t-1\n'
	fi
	if ((foreign_status == 0)) || { ((foreign_status == 1)) && [[ -z ${foreign_listing} ]]; }; then
		foreign_count=$(count_lines "${foreign_listing}")
		printf 'pacman_foreign\t%s\n' "${foreign_count}"
	else
		printf 'pacman_foreign\t-1\n'
	fi
else
	printf 'pacman_explicit\t-1\n'
	printf 'pacman_total\t-1\n'
	printf 'pacman_foreign\t-1\n'
fi

if command -v flatpak >/dev/null 2>&1; then
	flatpak_user_status=0
	flatpak_system_status=0
	flatpak_user_listing=$(timeout --kill-after=2 10 flatpak list --user --columns=application 2>/dev/null) || flatpak_user_status=$?
	flatpak_system_listing=$(timeout --kill-after=2 10 flatpak list --system --columns=application 2>/dev/null) || flatpak_system_status=$?

	if ((flatpak_user_status == 0)); then
		flatpak_user_count=$(count_lines "${flatpak_user_listing}")
		printf 'flatpak_user\t%s\n' "${flatpak_user_count}"
	else
		printf 'flatpak_user\t-1\n'
	fi
	if ((flatpak_system_status == 0)); then
		flatpak_system_count=$(count_lines "${flatpak_system_listing}")
		printf 'flatpak_system\t%s\n' "${flatpak_system_count}"
	else
		printf 'flatpak_system\t-1\n'
	fi
else
	printf 'flatpak_user\t-1\n'
	printf 'flatpak_system\t-1\n'
fi

if command -v mise >/dev/null 2>&1; then
	mise_status=0
	mise_listing=$(timeout --kill-after=2 10 mise ls --global 2>/dev/null) || mise_status=$?
	if ((mise_status != 0)); then
		printf 'mise_user\t-1\n'
		printf 'mise_system\t-1\n'
	else
		mise_counts=$(awk '
		# "<tool> <version> [<source> [<requested>]]": a tool counts once, and
		# it counts as system when any of its entries is declared by a file
		# under /etc.
		NF >= 2 {
			tool = $1
			scope = "user"

			for (i = 3; i <= NF; i++) {
				if ($i ~ /^\/etc\//) {
					scope = "system"
				}
			}

			if (!(tool in seen) || scope == "system") {
				seen[tool] = scope
			}
		}

		END {
			user = 0
			sys = 0

			for (tool in seen) {
				if (seen[tool] == "system") {
					sys++
				} else {
					user++
				}
			}

			print user + 0, sys + 0
		}
		' <<<"${mise_listing}")
		read -r mise_user mise_system <<<"${mise_counts:-0 0}"
		printf 'mise_user\t%s\n' "${mise_user:-0}"
		printf 'mise_system\t%s\n' "${mise_system:-0}"
	fi
else
	printf 'mise_user\t-1\n'
	printf 'mise_system\t-1\n'
fi

if command -v omarchy >/dev/null 2>&1; then
	plugin_status=0
	plugin_listing=$(timeout --kill-after=2 10 omarchy plugin list 2>/dev/null) || plugin_status=$?
	if ((plugin_status != 0)); then
		printf 'omarchy_plugins_enabled\t-1\n'
		printf 'omarchy_plugins_total\t-1\n'
	else
		plugin_counts=$(awk '
		# First-party plugins ship with Omarchy; only the local ones the
		# user added count. Columns: ID STATE SOURCE KINDS NAME, the name
		# may contain spaces.
		NR > 1 && $3 == "third-party" {
			total++

			if ($2 == "enabled") {
				enabled++
			}
		}

		END {
			print enabled + 0, total + 0
		}
		' <<<"${plugin_listing}")
		read -r plugins_enabled plugins_total <<<"${plugin_counts:-0 0}"
		printf 'omarchy_plugins_enabled\t%s\n' "${plugins_enabled:-0}"
		printf 'omarchy_plugins_total\t%s\n' "${plugins_total:-0}"
	fi
else
	printf 'omarchy_plugins_enabled\t-1\n'
	printf 'omarchy_plugins_total\t-1\n'
fi
