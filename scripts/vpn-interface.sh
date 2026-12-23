#!/usr/bin/env bash
# shellcheck enable=all
set -euo pipefail

# Prints the active tunnel interface, if any. Names are not trusted: TUN and
# WireGuard devices are ARPHRD_NONE (65534), unlike Ethernet (1) or loopback
# (772); prefer the interface that currently routes an outside address.
route_dev=""
if command -v ip >/dev/null 2>&1; then
	route_dev=$(ip -4 route get 1.1.1.1 2>/dev/null | awk '{ for (i = 1; i < NF; i++) if ($i == "dev") { print $(i + 1); exit } }' || true)
fi
fallback=""
for dir in /sys/class/net/*; do
	[[ -d ${dir} ]] || continue
	name=${dir##*/}
	kind=$(cat "${dir}/type" 2>/dev/null || true)
	[[ ${kind} == "65534" ]] || continue
	flags=$(cat "${dir}/flags" 2>/dev/null || true)
	[[ -n ${flags} ]] || continue
	(( (flags & 1) != 0 )) || continue
	if [[ ${name} == "${route_dev}" ]]; then
		printf '%s\n' "${name}"
		exit 0
	fi
	if [[ -z ${fallback} ]]; then
		fallback=${name}
	fi
done
if [[ -n ${fallback} ]]; then
	printf '%s\n' "${fallback}"
fi
