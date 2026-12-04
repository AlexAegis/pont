#!/bin/sh
set -e
# shellcheck disable=SC1091
. ./test/env.sh

module="$PONT_MODULES_HOME/default_expansion"
trap 'rm -rf "$module"' EXIT
trap 'trap "" HUP INT TERM; exit 1' HUP INT TERM
mkdir -p "$module/.default_expansion"
: >"$module/.default_expansion/default_expansion_file"

$COVERAGE ./pont.sh -fxS +no_such_preset >/dev/null 2>&1
errors=$(./pont.sh -fxS +no_such_preset 2>&1 >/dev/null)
[ "$(printf '%s\n' "$errors" | grep -c 'matches nothing')" = 1 ] ||
	fail "-fx expanded +no_such_preset more than once: $errors"

./pont.sh -ixS default_expansion >/dev/null 2>&1
[ ! -e "$PONT_TARGET/default_expansion_file" ] ||
	fail "-ix installed a module that -i did not select"

./pont.sh -xS default_expansion >/dev/null 2>&1
[ -e "$PONT_TARGET/default_expansion_file" ] ||
	fail "-x without an expansion did not install the selected module"
