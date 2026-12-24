#!/usr/bin/env bash
# shellcheck enable=all
set -euo pipefail
shopt -s inherit_errexit

# Opened by a psim link in a tooltip. The click only chooses a fixed mode;
# this script maps it to fixed arguments and runs the user's executable
# directly, without a shell, aliases or functions.
mode=${1:-}
case ${mode} in
	cpu) args=(--0 -c --header --footer) ;;
	mem) args=(--0 -m --header --footer) ;;
	tasks) args=(--0 -p --header --footer) ;;
	threads) args=(--0 -p --header --footer -T) ;;
	kernel) args=(--0 -c -K --footer --header) ;;
	*) exit 2 ;;
esac

if [[ ${LANG:-} == fr* ]]; then
	missing_message="psim est introuvable ou n'est pas un exécutable sûr."
else
	missing_message="psim is missing or is not a safe executable."
fi

psim_bin=$(type -P psim 2>/dev/null || true)
run=false

if [[ -n ${psim_bin} && ${psim_bin} == /* && -f ${psim_bin} && -x ${psim_bin} ]]; then
	psim_owner=$(stat -c %u -- "${psim_bin}" 2>/dev/null || true)
	psim_mode=$(stat -c %a -- "${psim_bin}" 2>/dev/null || true)
	uid=$(id -u)

	if [[ ${psim_owner} =~ ^[0-9]+$ && ${psim_mode} =~ ^[0-7]+$ ]] \
		&& (( (8#${psim_mode} & 8#022) == 0 )) \
		&& [[ ${psim_owner} == 0 || ${psim_owner} == "${uid}" ]]; then
		run=true
	fi
fi

if [[ ${run} == true ]]; then
	# Minimal environment: no inherited shell functions, LD_PRELOAD or BASH_ENV,
	# and a fixed PATH for the helpers psim itself calls.
	env -i HOME="${HOME:-}" PATH="/usr/local/bin:/usr/bin:/bin" \
		LANG="${LANG:-C.UTF-8}" TERM="${TERM:-xterm-256color}" \
		COLORTERM="${COLORTERM:-}" "${psim_bin}" "${args[@]}" || true
else
	printf '%s\n' "${missing_message}" >&2
fi

if [[ ${LANG:-} == fr* ]]; then
	printf '\nAppuyez sur Entrée pour fermer. '
else
	printf '\nPress Enter to close. '
fi
read -r _ || true
