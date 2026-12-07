#!/usr/bin/env bash
# shellcheck enable=all
set -euo pipefail
shopt -s inherit_errexit

# Opt-in public-address lookup: https://ipinfo.io/json
#
# The timeout bounds duration; the byte cap bounds size. `head -c` closes the
# pipe after the limit, so a hostile or broken provider cannot feed the shell an
# unbounded payload even with a chunked response that ignores Content-Length.
# The JSON parse and the address shape check then reject a truncated body.

limit=4096

timeout 5 curl -fsS --max-time 5 --max-filesize "${limit}" https://ipinfo.io/json \
	| head -c "${limit}"
