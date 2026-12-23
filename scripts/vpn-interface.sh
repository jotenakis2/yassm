#!/usr/bin/env bash
# shellcheck enable=all
set -euo pipefail

# Prints "<interface>\t<kind>" for the active tunnel, if any. Names are not
# trusted: TUN and WireGuard devices are ARPHRD_NONE (65534), unlike Ethernet
# (1) or loopback (772); prefer the interface that currently routes an
# outside address. The kind comes from the link driver, the active
# NetworkManager VPN service or the usual daemon, in that order.
route_dev=""
if command -v ip >/dev/null 2>&1; then
	route_dev=$(ip -4 route get 1.1.1.1 2>/dev/null | awk '{ for (i = 1; i < NF; i++) if ($i == "dev") { print $(i + 1); exit } }' || true)
fi
fallback=""
chosen=""
for dir in /sys/class/net/*; do
	[[ -d ${dir} ]] || continue
	name=${dir##*/}
	kind=$(cat "${dir}/type" 2>/dev/null || true)
	[[ ${kind} == "65534" ]] || continue
	flags=$(cat "${dir}/flags" 2>/dev/null || true)
	[[ -n ${flags} ]] || continue
	(( (flags & 1) != 0 )) || continue
	if [[ ${name} == "${route_dev}" ]]; then
		chosen=${name}
		break
	fi
	if [[ -z ${fallback} ]]; then
		fallback=${name}
	fi
done
name=${chosen:-${fallback}}
[[ -n ${name} ]] || exit 0

vpn_kind=""
if command -v ip >/dev/null 2>&1; then
	link_info=$(ip -d -o link show dev "${name}" 2>/dev/null || true)
	if [[ ${link_info} == *"wireguard"* ]]; then
		vpn_kind="WG"
	fi
fi
if [[ -z ${vpn_kind} ]] && command -v nmcli >/dev/null 2>&1; then
	while IFS= read -r line; do
		[[ -n ${line} ]] || continue
		cname=${line%:*}
		ctype=${line##*:}
		[[ ${ctype} == "vpn" ]] || continue
		service=$(nmcli -t -f VPN.service-type connection show "${cname}" 2>/dev/null | head -n 1 || true)
		service=${service#*:}
		case ${service} in
			*protun* | *wireguard*) vpn_kind="WG" ;;
			*openvpn*) vpn_kind="OVPN" ;;
			*strongswan* | *ipsec*) vpn_kind="IPSEC" ;;
			*openconnect*) vpn_kind="OPENCONNECT" ;;
			*vpnc*) vpn_kind="VPNC" ;;
			*) vpn_kind=${service##*.} ;;
		esac
		break
	done < <(nmcli -t -f NAME,TYPE connection show --active 2>/dev/null | awk -F: '$NF == "vpn" || $2 == "vpn"' || true)
fi
if [[ -z ${vpn_kind} ]]; then
	if [[ -e /sys/class/net/${name}/tun_flags ]]; then
		if pgrep -x openvpn >/dev/null 2>&1; then
			vpn_kind="OVPN"
		elif pgrep -x tailscaled >/dev/null 2>&1; then
			vpn_kind="TAILSCALE"
		else
			vpn_kind="TUN"
		fi
	else
		vpn_kind="VPN"
	fi
fi
printf '%s\t%s\n' "${name}" "${vpn_kind}"
