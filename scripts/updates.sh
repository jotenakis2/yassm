#!/usr/bin/env bash
# shellcheck enable=all
set -euo pipefail
shopt -s inherit_errexit

# Counts the pending upgrades, one "<key>\t<count>" per line, with -1 when the
# check cannot be made (tool missing, registry unreachable, timeout).
#
#   pacman   packages the synced databases list as upgradable. `pacman -Qu`
#            reads the local databases only: a pending update appears once
#            `pacman -Sy` refreshed them, which is what the update procedure
#            does anyway.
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

if command -v pacman >/dev/null 2>&1; then
	# -Qu exits 1 when nothing is upgradable, which is a valid answer.
	pacman_updates=$(pacman -Qu 2>/dev/null || true)
	pacman_count=$(count_lines "${pacman_updates}")
	printf 'pacman\t%s\n' "${pacman_count}"
else
	printf 'pacman\t-1\n'
fi

if command -v flatpak >/dev/null 2>&1; then
	flatpak_updates=0

	for scope in --user --system; do
		listing=$(flatpak remote-ls --updates "${scope}" --columns=application 2>/dev/null || true)
		count=$(count_lines "${listing}")
		flatpak_updates=$((flatpak_updates + count))
	done

	printf 'flatpak\t%s\n' "${flatpak_updates}"
else
	printf 'flatpak\t-1\n'
fi

if command -v mise >/dev/null 2>&1; then
	mise_json=$(timeout 15 mise outdated --json 2>/dev/null || true)

	if [[ -z ${mise_json} ]]; then
		printf 'mise\t-1\n'
	else
		# One top-level key per outdated tool; the nested fields are indented
		# further, so the two-space prefix only matches those keys.
		mise_updates=$(awk '/^  "/ { count++ } END { print count + 0 }' <<<"${mise_json}")
		printf 'mise\t%s\n' "${mise_updates}"
	fi
else
	printf 'mise\t-1\n'
fi
