#!/bin/sh
set -e
# shellcheck disable=SC1091
. ./test/env.sh
rc="$PONT_TARGET/non-wsl.pontrc"
# shellcheck disable=SC2016
echo '
is_installed() {
	if [ "$1" = "systemctl" ]; then
		return 0
	fi
	command -v "$1" 2>/dev/null 1>/dev/null
}
' >"$rc"
result=$(./pont.sh --config-file "$rc" -q systemd)

sync
[ "$result" = "systemd script" ] ||
	fail "Result is empty, systemd script did not run!"
