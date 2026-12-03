#!/bin/sh
set -e
# shellcheck disable=SC1091
. ./test/env.sh
rc="$PONT_TARGET/wsl.pontrc"
echo "export wsl=1" >"$rc"
result=$(./pont.sh --config-file "$rc" -q systemd)
sync
[ "$result" = "" ] ||
	fail "Result is not empty, systemd script ran on wsl"
