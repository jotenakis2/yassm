#!/usr/bin/env bash
# shellcheck enable=all
set -euo pipefail

# Launches a desktop entry: terminal entries go through Omarchy's TUI launcher
# (which names its window after the command), everything else through
# gtk-launch inside a UWSM scope.

id=${1:-}
[[ -n ${id} ]] || exit 2
# A desktop id is a filename stem, never a path.
[[ ${id} =~ ^[A-Za-z0-9_+][A-Za-z0-9._+-]*$ ]] || exit 2

file=""
IFS=: read -r -a data_dirs <<<"${XDG_DATA_DIRS:-/usr/local/share:/usr/share}"

for dir in "${XDG_DATA_HOME:-${HOME}/.local/share}/applications" "${data_dirs[@]/%//applications}"; do
	if [[ -r ${dir}/${id}.desktop ]]; then
		file=${dir}/${id}.desktop
		break
	fi
done

[[ -n ${file} ]] || exit 1

# Only the [Desktop Entry] group defines the launch; Exec= inside a
# [Desktop Action ...] group is not what gtk-launch runs.
exec_line=$(awk '
	/^\[/ { main = ($0 == "[Desktop Entry]"); next }
	main && /^Exec=/ { sub(/^Exec=/, ""); print; exit }
' "${file}" | cut -c -4096 || true)
terminal=$(awk '
	/^\[/ { main = ($0 == "[Desktop Entry]"); next }
	main && /^Terminal=/ { sub(/^Terminal=/, ""); print; exit }
' "${file}" | cut -c -16 || true)

if [[ ${terminal} == "true" && -n ${exec_line} ]]; then
	# Parse quoting and %% / field codes per the Desktop Entry rules; output
	# NUL-separated argv so spaces inside quoted arguments stay intact.
	# shellcheck disable=SC2312 # parse failure is handled by the empty-array check below
	mapfile -d '' -t words < <(python3 -I - "${exec_line}" <<'PY'
import shlex
import sys

try:
    tokens = shlex.split(sys.argv[1], posix=True)
except ValueError:
    sys.exit(1)

out = []
for token in tokens:
    result = []
    i = 0
    while i < len(token):
        if token[i] == "%" and i + 1 < len(token):
            nxt = token[i + 1]
            if nxt == "%":
                result.append("%")
                i += 2
                continue
            if nxt.isalpha():
                i += 2
                continue
        result.append(token[i])
        i += 1
    if result:
        out.append("".join(result))

sys.stdout.write("\0".join(out) + ("\0" if out else ""))
PY
	)
	((${#words[@]} > 0)) || exit 1
	exec omarchy-launch-tui "${words[@]}"
fi

exec uwsm-app -- gtk-launch "${id}.desktop"
