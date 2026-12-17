#!/usr/bin/env bash
# Local quality checks for the YASSM plugin.
# shellcheck enable=all
set -euo pipefail

cd -- "$(dirname -- "$0")"

fail() {
	printf 'check: %s\n' "$*" >&2
	exit 1
}

omarchy plugin validate .

bash -n check.sh scripts/settings-export.sh scripts/settings-import.sh scripts/load-history.sh scripts/wan-lookup.sh scripts/alerts.sh scripts/alerts-log.sh scripts/alerts-view.sh scripts/cpu-freq.sh scripts/deps.sh scripts/detect-gpu.sh scripts/disk-io.sh scripts/disk-devices.sh scripts/record-write.sh scripts/save-history.sh scripts/system-age.sh scripts/command-open.sh scripts/command-view.sh scripts/launch-app.sh scripts/list-apps.sh scripts/net-session.sh scripts/power-rails.sh scripts/brightness-paths.sh scripts/power-state.sh scripts/packages.sh scripts/proc-snapshot.sh scripts/updates.sh scripts/sensors-open.sh scripts/sensors-view.sh scripts/temperature.sh scripts/wifi-freq.sh

# `shellcheck` must be the real ShellCheck: until 2026-11-19 the name was
# served by shuck's compatibility engine, which omits the optional style rules
# (SC2248, SC2249, SC2250, SC2292, SC2312) and drops parse errors silently.
shellcheck_bin=
if command -v shellcheck >/dev/null 2>&1; then
	# Reading the version through grep -q would race with pipefail.
	shellcheck_version=$(shellcheck --version 2>/dev/null || true)

	if [[ ${shellcheck_version} == *"shell script analysis tool"* ]]; then
		shellcheck_bin=shellcheck
	else
		fail "shellcheck is not the real ShellCheck (shuck compat); refusing to run"
	fi
else
	fail "shellcheck missing; refusing to run"
fi

if [[ -n ${shellcheck_bin} ]]; then
	# Every script must pass all ShellCheck checks, including style ones.
	"${shellcheck_bin}" --enable=all check.sh scripts/settings-export.sh scripts/settings-import.sh scripts/load-history.sh scripts/wan-lookup.sh scripts/alerts.sh scripts/alerts-log.sh scripts/alerts-view.sh scripts/cpu-freq.sh scripts/deps.sh scripts/detect-gpu.sh scripts/disk-io.sh scripts/disk-devices.sh scripts/record-write.sh scripts/save-history.sh scripts/system-age.sh scripts/command-open.sh scripts/command-view.sh scripts/launch-app.sh scripts/list-apps.sh scripts/net-session.sh scripts/power-rails.sh scripts/brightness-paths.sh scripts/power-state.sh scripts/packages.sh scripts/proc-snapshot.sh scripts/updates.sh scripts/sensors-open.sh scripts/sensors-view.sh scripts/temperature.sh scripts/wifi-freq.sh scripts/open-settings.sh scripts/install-open-settings.sh
fi

# The graph geometry and the trend are plain functions: node runs the same
# file the tooltip imports, so the tests cover the shipped code.
if command -v node >/dev/null 2>&1; then
	node tests/graph.test.mjs >/dev/null || fail "graph tests failed"
	node tests/history.test.mjs >/dev/null || fail "history restore tests failed"
	node tests/stats.test.mjs >/dev/null || fail "stats tests failed"
	node tests/process-mode.test.mjs >/dev/null || fail "process mode tests failed"
	node tests/hardening.test.mjs >/dev/null || fail "hardening tests failed"
	node tests/gpu-detect.test.mjs >/dev/null || fail "gpu detect tests failed"
	node tests/gpu-multi.test.mjs >/dev/null || fail "gpu multi tests failed"
	node tests/mounts.test.mjs >/dev/null || fail "mount tests failed"
	node tests/disk-devices.test.mjs >/dev/null || fail "disk device tests failed"
	node tests/disk-filter.test.mjs >/dev/null || fail "disk filter tests failed"
	node tests/power-rapl.test.mjs >/dev/null || fail "power RAPL tests failed"
	node tests/recorder.test.mjs >/dev/null || fail "recorder tests failed"
	node tests/net-procs.test.mjs >/dev/null || fail "net process tests failed"
	node tests/gpu-procs.test.mjs >/dev/null || fail "gpu process tests failed"
	node tests/block-width.test.mjs >/dev/null || fail "block width tests failed"
	node tests/sensors.test.mjs >/dev/null || fail "sensor rule tests failed"
	node tests/desktop-geometry.test.mjs >/dev/null || fail "desktop geometry tests failed"
	node tests/settings-panel.test.mjs >/dev/null || fail "settings panel visibility test failed"
	node tests/i18n.test.mjs >/dev/null || fail "i18n table test failed"
	node tests/pid-action.test.mjs >/dev/null || fail "PID action tests failed"
	node tests/regressions.test.mjs >/dev/null || fail "regression guards failed"
else
	fail "node missing; graph tests cannot run"
fi

proc_snapshot=$(bash scripts/proc-snapshot.sh) || fail "proc-snapshot.sh failed"
printf '%s\n' "${proc_snapshot}" | awk -F'\t' '
	NR == 1 {
		if ($0 != "--proc-snapshot-v2--") exit 1
		next
	}
	NF != 6 || $1 !~ /^[0-9]+$/ || $2 !~ /^(-1|[0-9]+)$/ || $3 !~ /^[0-9]+$/ || $4 !~ /^[0-9]+$/ || $5 !~ /^[0-9]+$/ { exit 1 }
	END { exit 0 }
' || fail "proc-snapshot.sh must print compact v2 rows"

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

if command -v jq >/dev/null 2>&1; then
	printf '%s' "${gpu_json}" | jq -e '
		type == "object"
		and (.kind | type == "string")
		and (.path | type == "string")
		and (.command | type == "string")
	' >/dev/null || fail "detect-gpu.sh did not return the expected JSON object"
fi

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

rm -rf -- "${history_tmp}"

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

# ---------------------------------------------------------------- qmllint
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
trap 'rm -rf "$qml_root"' EXIT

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
"${QML_LINT}" -I "${qml_root}" -I /usr/lib/qt6/qml \
	BarWidget.qml SettingsPanel.qml SettingsSectionHeader.qml ThemeRoleTable.qml ThemeColorDropdown.qml ThresholdRow.qml TooltipView.qml TooltipContent.qml StatsChart.qml YassmToolTip.qml DesktopWindow.qml CompactToggle.qml PillButton.qml >"${lint_log}" 2>&1 || true

if grep -q '^Error:' "${lint_log}"; then
	cat "${lint_log}" >&2
	fail "qmllint reported an error"
fi

# Qt 6.12 also reports Quickshell's PanelWindow as an uncreatable type (no
# qmltypes shipped); the widget warnings stay otherwise unchanged.
expected='Member "(text|family|body|bodySmall|caption|background|border|controlHeight|controlPaddingX|controlPaddingY|labelGap|hairline|title)" not found on type "QObject"|Could not find property "(window|adjustment|edges|gravity)"|unknown grouped property scope rect|Type rect is used but it is not resolved|no matching signal found for handler "onAnchoring"|id declarations are only allowed in objects|Type PanelWindow is not creatable'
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
