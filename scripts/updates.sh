#!/usr/bin/env bash
# shellcheck enable=all
set -euo pipefail
shopt -s inherit_errexit

# Other tools on the machine may run checkupdates with its shared database at
# the same time; a private temporary database avoids a "Cannot fetch updates"
# failure that would otherwise leave the pending count unknown for an hour.
checkupdates_dir=$(mktemp -d "${TMPDIR:-/tmp}/yassm-checkupdates-XXXXXX")
cleanup_checkupdates() {
	rm -rf -- "${checkupdates_dir}"
}
trap cleanup_checkupdates EXIT INT TERM

# Counts the pending upgrades, one "<key>\t<count>" per line, with -1 when the
# check cannot be made (tool missing, registry unreachable, timeout).
#
#   pacman   packages a refresh against the mirrors lists as upgradable.
#            `checkupdates` syncs into a throwaway database, so the real
#            `/var/lib/pacman/sync` is left alone -- a local `pacman -Qu` only
#            knows what the last real sync brought, which can be days old.
#            Without pacman-contrib, fall back to it.
#   flatpak  applications with an update, user and system installations added
#            together. `flatpak remote-ls --updates` answers from the cached
#            summary, no network.
#   mise     tools `mise outdated` reports. It talks to the registries, so the
#            call is bounded: a cold cache cannot hold the tick for minutes,
#            and a timeout answers -1 rather than a wrong zero.

count_lines() {
	local text=${1-}

	awk 'NF > 0' <<<"${text}" | wc -l | tr -d ' '
}

if command -v checkupdates >/dev/null 2>&1; then
	# 0: listings on stdout, 2: nothing to upgrade, anything else (mirror
	# unreachable, blocked lock): the answer is unknown, not zero.
	pacman_status=0
	pacman_listing=$(CHECKUPDATES_DB="${checkupdates_dir}/" timeout --kill-after=2 60 checkupdates --nocolor 2>/dev/null) || pacman_status=$?

	if ((pacman_status == 0)); then
		pacman_count=$(count_lines "${pacman_listing}")
		printf 'pacman\t%s\n' "${pacman_count}"
		# "name old -> new": the first field names the package. The listing
		# is already in hand, so this costs no extra call.
		awk 'NF >= 1 && seen < 200 { print "pacman_name\t" $1; seen++ }' <<<"${pacman_listing}"
	elif ((pacman_status == 2)); then
		printf 'pacman\t0\n'
	else
		printf 'pacman\t-1\n'
	fi
elif command -v pacman >/dev/null 2>&1; then
	# Local database only: it answers what the last real sync brought.
	pacman_status=0
	pacman_listing=$(timeout --kill-after=2 60 pacman -Qu 2>/dev/null) || pacman_status=$?
	if ((pacman_status == 0)) || { ((pacman_status == 1)) && [[ -z ${pacman_listing} ]]; }; then
		pacman_count=$(count_lines "${pacman_listing}")
		printf 'pacman\t%s\n' "${pacman_count}"
		awk 'NF >= 1 && seen < 200 { print "pacman_name\t" $1; seen++ }' <<<"${pacman_listing}"
	else
		printf 'pacman\t-1\n'
	fi
else
	printf 'pacman\t-1\n'
fi

if command -v flatpak >/dev/null 2>&1; then
	flatpak_updates=0
	flatpak_failed=0
	flatpak_names_input=""

	for scope in --user --system; do
		scope_status=0
		listing=$(timeout --kill-after=2 30 flatpak remote-ls --updates "${scope}" --columns=application 2>/dev/null) || scope_status=$?
		if ((scope_status != 0)); then
			flatpak_failed=1
			continue
		fi
		count=$(count_lines "${listing}")
		flatpak_updates=$((flatpak_updates + count))
		flatpak_names_input+="${listing}"$'\n'
	done

	if ((flatpak_failed == 1)); then
		printf 'flatpak\t-1\n'
	else
		printf 'flatpak\t%s\n' "${flatpak_updates}"
		awk 'NF >= 1 && seen < 200 { print "flatpak_name\t" $1; seen++ }' <<<"${flatpak_names_input}"
	fi
else
	printf 'flatpak\t-1\n'
fi

if command -v mise >/dev/null 2>&1; then
	# The first call after a boot refreshes the registries: bound it generously
	# enough that a cold cache still answers, without letting it run away.
	mise_status=0
	mise_json=$(timeout --kill-after=2 30 mise outdated --json 2>/dev/null) || mise_status=$?

	if ((mise_status != 0)) || [[ -z ${mise_json} ]]; then
		printf 'mise\t-1\n'
	else
		# One top-level key per outdated tool; the nested fields are indented
		# further, so the two-space prefix only matches those keys.
		mise_updates=$(awk '/^  "/ { count++ } END { print count + 0 }' <<<"${mise_json}")
		printf 'mise\t%s\n' "${mise_updates}"
		awk -F'"' '/^  "/ && seen < 200 { print "mise_name\t" $2; seen++ }' <<<"${mise_json}"
	fi
else
	printf 'mise\t-1\n'
fi
