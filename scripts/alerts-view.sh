#!/usr/bin/env bash
# shellcheck enable=all
set -euo pipefail
shopt -s inherit_errexit

# Opened by the alerts click: the last hour of warnings/errors, then the units
# that are currently failed (system and user), then the zombie processes with
# the parent that is not reaping them. Kept in a pager so everything stays
# scrollable; less starts at the end, where the units and the zombies are.

# journalctl and systemctl only colorize on a tty; the report goes through a
# file for the pager. When grc is installed it does the colouring itself,
# otherwise systemd is asked for its own colours.
GRC=''
BAT='less -R +G'
script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)

if [[ ${LANG:-} == fr* ]]; then
	journal_title="journal : erreurs de la dernière heure"
	system_title="unités systemd en échec : système"
	user_title="unités systemd en échec : utilisateur"
	zombie_title="processus zombie (pid, âge, parent)"
	zombie_none="aucun"
	history_title="alertes récentes (10 dernières)"
	unit_journal="journal de l'unité en échec (20 dernières lignes)"
	history_none="aucune"
else
	journal_title="journal: last hour errors"
	system_title="failed units: system"
	user_title="failed units: user"
	zombie_title="zombie processes (pid, age, parent)"
	zombie_none="none"
	history_title="recent alerts (last 10)"
	unit_journal="journal of the failed unit (last 20 lines)"
	history_none="none"
fi


# alerts.sh owns the thresholds and the ps walk; reuse it so the report and the
# tooltip always agree, and only reformat the zombie rows here.
zombies=$(
	"${script_dir}/alerts.sh" zombie "${1:-60}" 2>/dev/null | awk -F'\t' '
		function fmt(seconds) {
			if (seconds >= 3600) return sprintf("%dh %02dm", int(seconds / 3600), int((seconds % 3600) / 60))
			if (seconds >= 60) return sprintf("%dm", int(seconds / 60))
			return sprintf("%ds", seconds)
		}
		$1 == "zombie" {
			printf "%7s  %-20s %7s  ← %s %s\n", $2, $3, fmt($4), $5, $6
		}
	' || true
)

if [[ -z ${zombies} ]]; then
	zombies=${zombie_none}
fi

if command -v grc &>/dev/null; then
	GRC="grc --colour=on"
else
	export SYSTEMD_COLORS=1
fi

if command -v bat &>/dev/null; then
	BAT="$(command -v bat 2>/dev/null) -p --paging=always --color=always"
elif ! command -v less &>/dev/null; then
	# Neither pager is present: still show the report instead of failing.
	BAT="cat"
fi


report=$(mktemp)
trap 'rm -f "${report}"' EXIT

# The report is a file, so the escapes are written literally and left for the
# pager to interpret: less -R for the fallback, bat passes them through as
# well. Same reason as SYSTEMD_COLORS above — no tty to detect here.
readonly c_title=$'\033[1;34m' # bold blue
readonly c_reset=$'\033[0m'
readonly c_dim=$'\033[90m'       # grey: timestamps, "none"
readonly c_service=$'\033[1;31m' # hard failures
readonly c_zombie=$'\033[1;35m'
readonly c_thresh=$'\033[1;33m'  # thresholds: disk, memory, battery

# Neutralise C0 controls (including ESC/ANSI from process names or journal
# fields), C1, bidi/format controls, line separators and the private-use
# tooltip markers while keeping tabs and newlines. SGR colour sequences
# (ESC[...m) are the one escape kept: grc and systemd emit them for the
# journal, and SGR cannot move the cursor or hijack the terminal. Every other
# CSI sequence is dropped and any other ESC becomes a space.
sanitize_stream() {
	LC_ALL=C sed -E '
		s/[\x01\x02]/ /g
		s/\x1B\[([0-9;:]*)m/\x01\1\x02/g
		s/\x1B\[[\x30-\x3F]*[\x20-\x2F]*[\x40-\x7E]//g
		s/[\x00\x03-\x08\x0B-\x1F\x7F]/ /g
		s/\xC2[\x80-\x9F]/ /g
		s/\xC2\xAD/ /g
		s/\xD8[\x80-\x85]/ /g
		s/\xD8\x9C/ /g
		s/\xDB\x9D/ /g
		s/\xDC\x8F/ /g
		s/\xE0\xA2[\x90-\x91]/ /g
		s/\xE0\xA3\xA2/ /g
		s/\xE1\xA0\x8E/ /g
		s/\xE2\x80[\x8B-\x8F]/ /g
		s/\xE2\x80[\xA8-\xAE]/ /g
		s/\xE2\x81[\xA0-\xA4]/ /g
		s/\xE2\x81[\xA6-\xAF]/ /g
		s/\xED[\xA0-\xBF][\x80-\xBF]/ /g
		s/\xEE\x80[\x80-\x8F]/ /g
		s/\xEF\xB8[\x80-\x8F]/ /g
		s/\xEF\xBB\xBF/ /g
		s/\xEF\xBF[\xB9-\xBB]/ /g
		s/\xF0\x91\x82\xBD/ /g
		s/\xF0\x91\x83\x8D/ /g
		s/\xF0\x93\x90[\xB0-\xBF]/ /g
		s/\xF0\x9B\xB2[\xA0-\xA3]/ /g
		s/\xF0\x9D\x85[\xB3-\xBA]/ /g
		s/\xF3\xA0[\x80\x81][\x80-\xBF]/ /g
		s/\x01([0-9;:]*)\x02/\x1B[\1m/g
	'
}

sanitize_text() {
	printf '%s' "$1" | sanitize_stream
}

# Cut a string to at most N bytes without splitting a UTF-8 character: count
# and slice in bytes under LC_ALL=C, then drop an incomplete trailing sequence.
truncate_utf8() {
	local text=$1 limit=$2
	local LC_ALL=C

	if ((${#text} <= limit)); then
		printf '%s' "${text}"
		return 0
	fi

	text=${text:0:limit}
	printf '%s' "${text}" | LC_ALL=C sed -E '
		s/[\xF0-\xF4][\x80-\xBF]{2}$//
		s/[\xE0-\xEF][\x80-\xBF]$//
		s/[\xF0-\xF4][\x80-\xBF]$//
		s/[\xC2-\xF4]$//
	'
}

zombies=$(sanitize_text "${zombies}")

# The rule runs to the edge of the terminal, not to a fixed 80: the report is
# shown in the same window it was built in. tput sees the terminal before the
# report is redirected; COLUMNS is the fallback for a pager started elsewhere.
columns=$(tput cols 2>/dev/null || true)

if [[ ! ${columns} =~ ^[0-9]{1,4}$ ]]; then
	columns=${COLUMNS:-80}
fi

if [[ ! ${columns} =~ ^[0-9]{1,4}$ ]]; then
	columns=80
fi

columns=$((10#${columns}))

if ((columns < 40 || columns > 4096)); then
	columns=80
fi

# Section title: "══ name ══" then a dimmed double line that extends from it to
# the width of the window.
section() {
	local title="══ $1 ══"
	local pad=$((columns - ${#title}))
	local rule=""
	local i

	if ((pad > 0)); then
		for ((i = 0; i < pad; i++)); do
			rule+="═"
		done
	fi

	printf '\n%s%s%s%s\n\n' "${c_title}" "${title}" "${rule}" "${c_reset}"
}

{
	section "${journal_title}"
	{ ${GRC} journalctl -b -p 3 --since=-1h --no-pager 2>&1 || true; } | sanitize_stream
	section "${system_title}"
	{ ${GRC} systemctl --failed --no-pager 2>&1 || true; } | sanitize_stream

	# The failed units are worth their own log: the state says "failed", the
	# journal says why.
	while read -r unit; do
		[[ -n ${unit} ]] || continue
		clean_unit=$(sanitize_text "${unit}")
		printf '\n-- %s : %s --\n\n' "${unit_journal}" "${clean_unit}"
		{ ${GRC} journalctl -b -u "${unit}" -n 20 --no-pager 2>&1 || true; } | sanitize_stream
	done < <(systemctl --failed --no-legend --plain --no-pager 2>/dev/null | awk '{print $1}' || true)

	section "${user_title}"
	{ ${GRC} systemctl --failed --user --no-pager 2>&1 || true; } | sanitize_stream

	while read -r unit; do
		[[ -n ${unit} ]] || continue
		clean_unit=$(sanitize_text "${unit}")
		printf '\n-- %s : %s --\n\n' "${unit_journal}" "${clean_unit}"
		{ ${GRC} journalctl -b --user -u "${unit}" -n 20 --no-pager 2>&1 || true; } | sanitize_stream
	done < <(systemctl --failed --user --no-legend --plain --no-pager 2>/dev/null | awk '{print $1}' || true)
	section "${zombie_title}"
	printf '%s\n' "${zombies}"
	section "${history_title}"

	history_file=${XDG_STATE_HOME:-${HOME}/.local/state}/yassm/alerts.log

	# A link is not the log: never display another file through it.
	if [[ -f ${history_file} && ! -L ${history_file} && -s ${history_file} ]]; then
		# The report only needs the last few rows: cap the read first, and
		# ignore a row whose timestamp is not a short epoch.
		timeout 5 dd if="${history_file}" iflag=nofollow bs=65536 count=4 status=none 2>/dev/null | tail -c 262144 | tail -n 10 | while IFS=$'\t' read -r epoch key message; do
			[[ ${epoch} =~ ^[0-9]{1,12}$ ]] || continue
			key=$(sanitize_text "${key}")
			message=$(sanitize_text "${message}")
			message=$(truncate_utf8 "${message}" 512)
			stamp=$(date -d "@${epoch}" '+%d/%m %H:%M' 2>/dev/null) || stamp="?"
			# Colour by what the key means, not by position: a failed unit
			# and a leaked zombie are failures, the rest are thresholds.
			# Unknown keys stay plain.
			case ${key} in
				service) key_colour=${c_service} ;;
				zombie) key_colour=${c_zombie} ;;
				disk | memory | battery) key_colour=${c_thresh} ;;
				*) key_colour='' ;;
			esac
			# Pad before colouring: printf counts the escape bytes in the
			# field width, which would otherwise shift the column.
			printf -v key_padded '%-8s' "${key}"
			printf '%s  %s%s%s %s\n' "${c_dim}${stamp}${c_reset}" \
				"${key_colour}" "${key_padded}" "${c_reset}" "${message}"
		done
	else
		printf '%s%s%s\n' "${c_dim}" "${history_none}" "${c_reset}"
	fi
} >"${report}" 2>&1

${BAT} "${report}"
