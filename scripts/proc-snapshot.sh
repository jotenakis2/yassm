#!/usr/bin/env bash
# shellcheck enable=all
set -euo pipefail

# Compact process snapshot for the CPU/RAM/DISK process tables.
# One find + one awk pass reduces the owner table and /proc/<pid>/stat lines
# before QML sees them:
#   --proc-snapshot-v2--
#   pid <TAB> uid <TAB> ppid <TAB> threads <TAB> ticks <TAB> comm
# The whole snapshot is refused (nothing printed, exit 1) when a cap is
# exceeded or a stat line is malformed, so the widget keeps its previous
# baseline instead of averaging against a truncated or forged read.

awk -v max_processes=8192 -v max_bytes=1048576 -v max_line=4096 -v max_name=64 '
function fail() {
	bad = 1
	exit
}
function trim(text) {
	sub(/^[ \t]+/, "", text)
	sub(/[ \t]+$/, "", text)
	return text
}
BEGIN {
	bad = 0
	owners = 0
	total = 0
	nrows = 0
}
{
	pid = $1
	uid = $2

	if (pid !~ /^[0-9]+$/ || uid !~ /^[0-9]+$/) {
		next
	}

	owners++
	if (owners > max_processes) {
		fail()
	}

	path = "/proc/" pid "/stat"
	rc = (getline line < path)
	close(path)

	# A process can exit between find and the read: skip it, like the old
	# per-file loop did. An empty or malformed line from a live process is
	# a failed sweep instead.
	if (rc <= 0) {
		next
	}

	if (length(line) == 0 || length(line) > max_line) {
		fail()
	}

	opening = index(line, "(")
	if (opening <= 1) {
		fail()
	}

	closing = match(line, /\)[^)]*$/)

	if (closing <= opening + 1) {
		fail()
	}

	line_pid = trim(substr(line, 1, opening - 1))
	if (line_pid != pid) {
		fail()
	}

	comm = substr(line, opening + 1, closing - opening - 1)
	if (length(comm) == 0 || length(comm) > max_name) {
		fail()
	}
	gsub(/\t|\r/, " ", comm)

	rest = trim(substr(line, closing + 1))
	nfields = split(rest, fields, /[ \t]+/)
	if (nfields < 18) {
		fail()
	}

	state = fields[1]
	ppid = fields[2]
	utime = fields[12]
	stime = fields[13]
	threads = fields[18]

	if (state !~ /^[A-Za-z]$/ || ppid !~ /^[0-9]+$/ || utime !~ /^[0-9]+$/ || stime !~ /^[0-9]+$/ || threads !~ /^[0-9]+$/) {
		fail()
	}

	ticks = utime + stime
	row = pid "\t" uid "\t" ppid "\t" threads "\t" ticks "\t" comm
	total += length(row) + 1

	if (total > max_bytes) {
		fail()
	}

	rows[++nrows] = row
}
END {
	if (bad) {
		exit 1
	}

	print "--proc-snapshot-v2--"
	for (i = 1; i <= nrows; i++) {
		print rows[i]
	}
}
' < <(find /proc -maxdepth 1 -type d -name '[0-9]*' -printf '%f %U\n' 2>/dev/null || true)
