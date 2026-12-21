#!/usr/bin/env bash
# Local quality checks for the YASSM plugin.
# shellcheck enable=all
set -euo pipefail

cd -- "$(dirname -- "$0")"

fail() {
	printf 'check: %s\n' "$*" >&2
	exit 1
}

history_tmp=""
settings_tmp=""
age_tmp=""
qml_root=""

cleanup_tmp() {
	local dir

	for dir in "${history_tmp}" "${settings_tmp}" "${age_tmp}" "${qml_root}"; do
		if [[ -n ${dir} ]]; then
			rm -rf -- "${dir}"
		fi
	done
}

trap cleanup_tmp EXIT

if command -v omarchy >/dev/null 2>&1; then
	omarchy plugin validate .
fi

for script in check.sh scripts/*.sh; do
	bash -n "${script}" || fail "bash syntax error in ${script}"
done

# `shellcheck` must be the real ShellCheck 0.11+: until 2026-11-19 the name
# was served by shuck's compatibility engine, which omits the optional style
# rules (SC2248, SC2249, SC2250, SC2292, SC2312) and drops parse errors
# silently. A spoofed wrapper can print the real header and still add an
# engine line or a compatibility-mode notice, so both markers are rejected.
# BEGIN shellcheck version guard
# Sets shellcheck_problem when shellcheck is not the real ShellCheck 0.11 or
# newer, leaves it empty when it is. Always returns 0 so callers are not in a
# condition.
shellcheck_version_problem() {
	local version first semver bad

	shellcheck_problem=""
	version=$(shellcheck --version 2>/dev/null || true)
	first=${version%%$'\n'*}
	if [[ ${first} != "ShellCheck - shell script analysis tool" ]]; then
		shellcheck_problem="is not the real ShellCheck"
		return 0
	fi
	bad=$(grep -cE 'compatibility mode|^[[:space:]]*engine:' <<<"${version}" || true)
	if ((bad > 0)); then
		shellcheck_problem="is a compatibility/degraded wrapper"
		return 0
	fi
	semver=$(printf '%s\n' "${version}" | awk '/^version:/ { print $2; exit }')
	if [[ ! ${semver} =~ ^([0-9]+)\.([0-9]+) ]]; then
		shellcheck_problem="version is unreadable"
		return 0
	fi
	if ((10#${BASH_REMATCH[1]} == 0 && 10#${BASH_REMATCH[2]} < 11)); then
		shellcheck_problem="0.11 or newer is required (found ${semver})"
		return 0
	fi
	return 0
}
# END shellcheck version guard

shellcheck_bin=
if command -v shellcheck >/dev/null 2>&1; then
	shellcheck_problem=""
	shellcheck_version_problem
	if [[ -n ${shellcheck_problem} ]]; then
		fail "shellcheck ${shellcheck_problem}; refusing to run"
	fi
	shellcheck_bin=shellcheck
else
	fail "shellcheck missing; refusing to run"
fi

if [[ -n ${shellcheck_bin} ]]; then
	# Every script must pass all ShellCheck checks, including style ones.
	"${shellcheck_bin}" --enable=all -x -P SCRIPTDIR check.sh scripts/*.sh
fi

# The graph geometry and the trend are plain functions: node runs the same
# file the tooltip imports, so the tests cover the shipped code.
if command -v node >/dev/null 2>&1; then
	for test in tests/*.test.mjs; do
		if ! node "${test}" >/dev/null; then
			printf 'check: %s failed\n' "${test}" >&2
			exit 1
		fi
	done
else
	fail "node missing; graph tests cannot run"
fi

if command -v python3 >/dev/null 2>&1; then
	for script in scripts/*.py; do
		python3 -c 'import ast, pathlib, sys; ast.parse(pathlib.Path(sys.argv[1]).read_text())' "${script}" \
			|| fail "python syntax error in ${script}"
	done
fi

proc_snapshot=$(bash scripts/proc-snapshot.sh) || fail "proc-snapshot.sh failed"
printf '%s\n' "${proc_snapshot}" | awk -F'\t' '
	NR == 1 {
		if ($0 != "--proc-snapshot-v4--") exit 1
		next
	}
	NF != 8 || $1 !~ /^[0-9]+$/ || $2 !~ /^(-1|[0-9]+)$/ || $3 !~ /^[0-9]+$/ || $4 !~ /^[0-9]+$/ || $5 !~ /^[0-9]+$/ || $6 !~ /^[0-9]+$/ || $7 !~ /^[0-9]+$/ { exit 1 }
	END { exit 0 }
' || fail "proc-snapshot.sh must print compact v4 rows"

# ---------------------------------------------------------------- metadata
command -v python3 >/dev/null 2>&1 || fail "python3 missing; manifest checks cannot run"
manifest_version=$(python3 -c 'import json; print(json.load(open("manifest.json"))["version"])')
manifest_id=$(python3 -c 'import json; print(json.load(open("manifest.json"))["id"])')
readme_version=$(sed -n 's/^Version //p' README.md | head -n 1)
readme_fr_version=$(sed -n 's/^Version //p' README-fr.md | head -n 1)


[[ ${manifest_version} == "${readme_version}" ]] \
	|| fail "manifest version (${manifest_version}) != README.md version (${readme_version})"
[[ ${manifest_version} == "${readme_fr_version}" ]] \
	|| fail "manifest version (${manifest_version}) != README-fr.md version (${readme_fr_version})"
repo_name=$(basename "${PWD}")
[[ ${manifest_id} == "${repo_name}" || ${manifest_id} == *".${repo_name}" ]] \
	|| fail "manifest id (${manifest_id}) != directory name or .${repo_name} suffix"

# ------------------------------------------------------- script contracts
gpu_json=$(./scripts/detect-gpu.sh)
bash scripts/brightness-paths.sh >/dev/null || fail "brightness-paths.sh failed"

printf '%s' "${gpu_json}" | python3 -c '
import json
import sys

data = json.load(sys.stdin)

assert isinstance(data, dict)
assert isinstance(data.get("kind"), str)
assert isinstance(data.get("path"), str)
assert isinstance(data.get("command"), str)
' || fail "detect-gpu.sh did not return the expected JSON object"

# value<TAB>label<TAB>path and fan<TAB>rpm<TAB>label<TAB>path: the panel keys
# its per-sensor toggles on the path plus the label.
./scripts/temperature.sh | awk -F'\t' '
	$1 == "fan" {
		if (NF != 4 || $2 !~ /^[0-9]+$/ || $3 == "" || $4 == "") exit 1
		next
	}
	NF != 3 || $2 == "" || $3 == "" { exit 1 }
' || fail "temperature.sh must print value<TAB>label<TAB>path or fan<TAB>rpm<TAB>label<TAB>path"

# Apple Silicon: the thermal framework mirrors the macsmc die sensors as
# cpu-pXX-thermal zones. Listing both makes the sensor list flicker, and the
# settings then hide the hwmon rows: fail when a mirror slips in beside them.
if ./scripts/temperature.sh | awk -F'\t' '
	$2 ~ /^P[0-9]+-cluster Tp/ { die = 1 }
	$2 ~ /^cpu-p[0-9]+-thermal$/ { mirror = 1 }
	END { exit (die && mirror) ? 0 : 1 }
'; then
	fail "temperature.sh lists mirrored cpu-pXX-thermal zones next to the macsmc die sensors"
fi

# The history snapshot arrives on stdin; the argument form stays accepted so a
# shell still running the previous caller keeps saving while the tree updates.
history_tmp=$(mktemp -d -- "${TMPDIR:-/tmp}/yassm-history.XXXXXX")

printf '%s' '{"savedAt":1,"probe":true}' | XDG_STATE_HOME="${history_tmp}" bash scripts/save-history.sh \
	|| fail "save-history.sh refused a stdin payload"
grep -q '"probe":true' "${history_tmp}/yassm/history.json" \
	|| fail "save-history.sh did not store the stdin payload"

XDG_STATE_HOME="${history_tmp}" bash scripts/save-history.sh '{"savedAt":2,"probe":false}' \
	|| fail "save-history.sh refused the argument payload"
grep -q '"probe":false' "${history_tmp}/yassm/history.json" \
	|| fail "save-history.sh did not store the argument payload"

# A symlinked state directory must be refused before any write.
mkdir -p "${history_tmp}/real-state"
ln -s "${history_tmp}/real-state" "${history_tmp}/linked-state"
if printf '%s' '{"savedAt":3,"probe":true}' | XDG_STATE_HOME="${history_tmp}/linked-state" bash scripts/save-history.sh >/dev/null 2>&1; then
	fail "save-history.sh accepted a linked state directory"
fi

rm -rf -- "${history_tmp}"
history_tmp=""

# Settings transfer: export is atomic and private, import refuses a link or an
# oversized file.
settings_tmp=$(mktemp -d -- "${TMPDIR:-/tmp}/yassm-settings.XXXXXX")

printf '%s' '{"plugin":"probe","format":1,"settings":{"refreshInterval":2}}' >"${settings_tmp}/in.json"
printf '%s' '{"probe":true}' | bash scripts/settings-export.sh "${settings_tmp}/out.json" \
	|| fail "settings-export.sh refused a valid payload"

[[ -f ${settings_tmp}/out.json ]] || fail "settings-export.sh did not write the file"
settings_mode=$(stat -c %a "${settings_tmp}/out.json") || fail "settings-export.sh produced no mode"
[[ ${settings_mode} == 600 ]] || fail "settings-export.sh did not make the file private"
grep -q '"probe":true' "${settings_tmp}/out.json" || fail "settings-export.sh lost the payload"

if printf '%s' '{"probe":false}' | bash scripts/settings-export.sh "${settings_tmp}/out.json" >/dev/null 2>&1; then
	fail "settings-export.sh overwrote an existing file without --force"
fi

grep -q '"probe":true' "${settings_tmp}/out.json" || fail "settings-export.sh changed the file on refusal"

printf '%s' '{"probe":true,"forced":true}' | bash scripts/settings-export.sh --force "${settings_tmp}/out.json" \
	|| fail "settings-export.sh refused --force"
grep -q '"forced":true' "${settings_tmp}/out.json" || fail "settings-export.sh --force did not replace the file"

settings_out=$(bash scripts/settings-import.sh "${settings_tmp}/out.json") \
	|| fail "settings-import.sh could not read the file"
[[ ${settings_out} == *'"probe":true'* ]] || fail "settings-import.sh did not print the file"

ln -s "${settings_tmp}/out.json" "${settings_tmp}/link.json"
if bash scripts/settings-import.sh "${settings_tmp}/link.json" >/dev/null 2>&1; then
	fail "settings-import.sh followed a link"
fi

truncate -s 300000 "${settings_tmp}/big.json"
if bash scripts/settings-import.sh "${settings_tmp}/big.json" >/dev/null 2>&1; then
	fail "settings-import.sh accepted an oversized file"
fi

rm -rf -- "${settings_tmp}"
settings_tmp=""

# Installation date: a truncated log must not become the install fingerprint,
# while an intact log keeps its first transaction.
age_tmp=$(mktemp -d -- "${TMPDIR:-/tmp}/yassm-age.XXXXXX")

printf '%s\n' '[2026-12-01T10:00:00+0000] [ALPM] upgraded foo' >"${age_tmp}/truncated.log"
birth=$(date -d '2026-11-02 06:50:40' +%s)

age_stamp=$(YASSM_PACMAN_LOG="${age_tmp}/truncated.log" YASSM_FS_BIRTH="${birth}" YASSM_BASE_DESC="${age_tmp}/missing" \
	bash scripts/system-age.sh | sed -n 2p)

[[ ${age_stamp} == "${birth}" ]] || fail "system-age.sh kept a truncated log as the install date"

printf '%s\n' '[2026-11-02T05:48:27+0000] [PACMAN] install' >"${age_tmp}/intact.log"
intact_stamp=$(date -d '2026-11-02' +%s)

age_stamp=$(YASSM_PACMAN_LOG="${age_tmp}/intact.log" YASSM_FS_BIRTH="${birth}" YASSM_BASE_DESC="${age_tmp}/missing" \
	bash scripts/system-age.sh | sed -n 2p)

[[ ${age_stamp} == "${intact_stamp}" ]] || fail "system-age.sh did not keep the intact log date"

rm -rf -- "${age_tmp}"
age_tmp=""

# ---------------------------------------------------------------- qmllint
if [[ ${YASSM_SKIP_QML_LINT:-0} == 1 ]]; then
	printf 'qmllint: skipped (YASSM_SKIP_QML_LINT=1)\n'
	exit 0
fi

QML_LINT=/usr/lib/qt6/bin/qmllint

if [[ ! -x ${QML_LINT} ]]; then
	QML_LINT=$(command -v qmllint || true)
fi

[[ -n ${QML_LINT} ]] || fail "qmllint not found"

lint_version=$("${QML_LINT}" --version 2>&1 | head -n 1 || true)

if [[ ! ${lint_version} =~ ^qmllint\ 6\. ]]; then
	fail "Qt 6 qmllint is required (found: ${lint_version})"
fi

# qmllint resolves `import qs.Commons` as <root>/qs/Commons; Omarchy installs
# them as <root>/Commons. Mirror the expected layout in a temporary root so the
# Omarchy API is actually type-checked.
qml_root=$(mktemp -d -- "${TMPDIR:-/tmp}/yassm-qml.XXXXXX")

mkdir -p "${qml_root}/qs"
ln -s /usr/share/omarchy/shell/Commons "${qml_root}/qs/Commons"
ln -s /usr/share/omarchy/shell/Ui "${qml_root}/qs/Ui"

# The lib singletons only use Qt and Omarchy APIs, which are resolvable with
# the temporary root above: they must stay completely warning-free.
lib_log=${qml_root}/lib.log
"${QML_LINT}" -I "${qml_root}" -I /usr/lib/qt6/qml \
	lib/I18n.qml lib/SystemMetrics.qml lib/ThemePalette.qml lib/Format.qml >"${lib_log}" 2>&1

# Qt 6.12 checks that a `pragma Singleton` file is declared in the qmldir of
# its directory, but only sees it when the module is imported as a module, not
# when qmllint is given the files one by one. The three declarations are in
# lib/qmldir, so this warning is the known exception here.
lib_warnings=$(grep '^Warning:' "${lib_log}" \
	| grep -v 'not declared as singleton in qmldir but using pragma Singleton' || true)

if [[ -n ${lib_warnings} ]]; then
	cat "${lib_log}" >&2
	fail "qmllint reported warnings in lib/"
fi

# BarWidget and SettingsPanel depend on Quickshell types that have no
# qmltypes: their nested members (Style, Color) and the PopupWindow
# anchor group cannot be type-checked. Every warning is expected to fall in
# those categories; anything else is a real issue and fails the check.
lint_log=${qml_root}/bar-widget.log
lint_status=0
"${QML_LINT}" -I "${qml_root}" -I /usr/lib/qt6/qml \
	BarWidget.qml SettingsPanel.qml SettingsDesktopSection.qml SettingsSectionHeader.qml ThemeRoleTable.qml ThemeColorDropdown.qml ThresholdRow.qml ThresholdSwitches.qml ClickTargetRow.qml EditableValue.qml PidConfirmDialog.qml TooltipView.qml TooltipContent.qml StatsChart.qml YassmToolTip.qml DesktopWindow.qml CompactToggle.qml PillButton.qml lib/Roles.qml >"${lint_log}" 2>&1 || lint_status=$?

if (( lint_status > 1 )); then
	cat "${lint_log}" >&2
	fail "qmllint crashed or failed with status ${lint_status}"
fi

if grep -q '^Error:' "${lint_log}"; then
	cat "${lint_log}" >&2
	fail "qmllint reported an error"
fi

# Qt 6.12 also reports Quickshell's PanelWindow as an uncreatable type (no
# qmltypes shipped); the widget warnings stay otherwise unchanged.
expected='Member "(text|family|body|bodySmall|caption|background|border|controlHeight|controlPaddingX|controlPaddingY|labelGap|hairline|title|subtitle)" not found on type "QObject"|Could not find property "(window|adjustment|edges|gravity)"|unknown grouped property scope rect|Type rect is used but it is not resolved|no matching signal found for handler "onAnchoring"|id declarations are only allowed in objects|Type PanelWindow is not creatable|Type Roles not declared as singleton in qmldir but using pragma Singleton'
unexpected=$(grep '^Warning:' "${lint_log}" | grep -vE "${expected}" || true)

if [[ -n ${unexpected} ]]; then
	printf '%s\n' "${unexpected}" >&2
	fail "qmllint reported unexpected warnings"
fi

# Qt 6.12, shipped by Omarchy 4.6, adds its own QtQuick.Color type which
# shadows the Omarchy singleton of the same name. Every theme access must be
# qualified through `import qs.Commons as Commons`.
unqualified=$(grep -rnE '(^|[^.A-Za-z_])Color\.' --include="*.qml" . \
	| grep -v 'Commons\.Color\.' \
	| grep -vE '^[^:]+:[0-9]+:[[:space:]]*//' || true)

if [[ -n ${unqualified} ]]; then
	printf '%s\n' "${unqualified}" >&2
	fail "unqualified Color reference (shadowed by Qt 6.12's QtQuick.Color)"
fi

warning_count=$(grep -c '^Warning:' "${lint_log}" || true)
printf 'qmllint: %s expected advisory warning(s) in the widgets (Quickshell qmltypes unavailable)\n' \
	"${warning_count}"
