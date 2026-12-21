#!/usr/bin/env bash
# shellcheck enable=all
set -euo pipefail

# Compact process snapshot for the CPU/RAM/DISK process tables.
# One find, one batched cat and one awk pass reduce the owner table and
# /proc/<pid>/stat lines before QML sees them:
#   --proc-snapshot-v4--
#   pid <TAB> uid <TAB> ppid <TAB> threads <TAB> ticks <TAB> starttime <TAB> rssKb <TAB> comm
# rssKb is field 24 of /proc/<pid>/stat (resident pages) multiplied by the page
# size and divided by 1024. The script enforces the same caps as the QML parser
# (process count, total bytes, line length, name length, duplicate PIDs) and
# refuses the whole snapshot when one is exceeded, so the widget keeps its
# previous baseline.

marker='--proc-snapshot-v4--'
max_processes=8192
max_bytes=1048576
max_line=4096
max_name=64
proc_root=${YASSM_PROC_ROOT:-/proc}
page_size=$(getconf PAGESIZE 2>/dev/null || true)
if [[ ! ${page_size} =~ ^[0-9]+$ ]] || (( 10#${page_size} < 1 )); then
	page_size=4096
fi

awk -v marker="${marker}" -v max_processes="${max_processes}" -v max_bytes="${max_bytes}" -v max_line="${max_line}" -v max_name="${max_name}" -v page_size="${page_size}" '
function fail() {
	bad = 1
	exit
}
BEGIN {
	bad = 0
	owners = 0
	nrows = 0
	total = length(marker) + 1
	stats = 0
}
$0 == "--stats--" {
	stats = 1
	next
}
!stats {
	if (NF < 2) {
		fail()
	}

	pid = $1
	uid = $2

	if (pid !~ /^[0-9]+$/ || uid !~ /^[0-9]+$/) {
		fail()
	}

	owners++
	if (owners > max_processes) {
		fail()
	}

	owner[pid] = uid
	next
}
{
	line = $0
	if (length(line) == 0) {
		next
	}
	if (length(line) > max_line) {
		fail()
	}

	opening = index(line, "(")
	closing = match(line, /\)[^)]*$/)
	if (opening <= 1 || closing <= opening) {
		fail()
	}

	pid = substr(line, 1, opening - 1)
	sub(/^[ \t]+/, "", pid)
	sub(/[ \t]+$/, "", pid)

	if (pid !~ /^[0-9]+$/ || pid + 0 <= 0 || (pid in seen)) {
		fail()
	}
	seen[pid] = 1

	comm = substr(line, opening + 1, closing - opening - 1)
	if (length(comm) > max_name) {
		fail()
	}
	if (length(comm) == 0) {
		comm = "pid " pid
	}
	if (comm ~ /[\t\r]/) {
		gsub(/[\t\r]/, " ", comm)
	}

	rest = substr(line, closing + 1)
	sub(/^[ \t]+/, "", rest)
	nfields = split(rest, fields, /[ \t]+/)
	if (nfields < 22) {
		fail()
	}

	ppid = fields[2]
	utime = fields[12]
	stime = fields[13]
	threads = fields[18]
	starttime = fields[20]
	rss = fields[22]

	if (ppid !~ /^[0-9]+$/ || utime !~ /^[0-9]+$/ || stime !~ /^[0-9]+$/ || threads !~ /^[0-9]+$/ || threads + 0 < 1 || starttime !~ /^[0-9]+$/ || rss !~ /^[0-9]+$/) {
		fail()
	}

	uid = (pid in owner) ? owner[pid] : -1
	ticks = utime + stime
	rss_kb = sprintf("%.0f", (rss + 0) * page_size / 1024)
	row = pid "\t" uid "\t" ppid "\t" threads "\t" ticks "\t" starttime "\t" rss_kb "\t" comm
	total += length(row) + 1

	if (total > max_bytes) {
		fail()
	}

	if (nrows >= max_processes) {
		fail()
	}
	rows[++nrows] = row
}
END {
	if (bad) {
		exit 1
	}

	print marker
	for (i = 1; i <= nrows; i++) {
		print rows[i]
	}
}
' < <({
	find "${proc_root}" -maxdepth 1 -type d -name '[0-9]*' -printf '%f %U\n' 2>/dev/null || true
	printf '%s\n' '--stats--'
	# Read each stat separately and flatten control characters in comm: a
	# process name may contain a newline, which would otherwise split one
	# record across two lines and make the whole snapshot fail.
	for stat_file in "${proc_root}"/[0-9]*/stat; do
		{ stat_line=$(<"${stat_file}"); } 2>/dev/null || stat_line=""
		stat_line=${stat_line//$'\n'/ }
		stat_line=${stat_line//$'\r'/ }
		stat_line=${stat_line//$'\t'/ }
		printf '%s\n' "${stat_line}"
	done
})
