#!/bin/sh
set -e
# shellcheck disable=SC1091
. ./test/env.sh

module="$PONT_MODULES_HOME/unmatched_entries"
outer="$PONT_PRESETS_HOME/unmatched_outer.preset"
trap 'rm -rf "$module" "$outer"' EXIT
trap 'trap "" HUP INT TERM; exit 1' HUP INT TERM
mkdir -p "$module"
printf '%s\n' unmatched_tag >"$module/.tags"
printf '%s\n' ':no_such_tag' ':unmatched_tag' >"$outer"

$COVERAGE ./pont.sh -nL +no_such_preset :no_such_tag >/dev/null 2>&1

for entry in +no_such_preset :no_such_tag; do
	errors=$(./pont.sh -nL "$entry" 2>&1 >/dev/null) ||
		fail "$entry failed the run: $errors"
	printf '%s\n' "$errors" | grep -qF \
		"[ Warning ]: Entry matches nothing: $entry" ||
		fail "No warning for $entry: $errors"
done

result=$(./pont.sh -nL +unmatched_outer 2>/dev/null)
errors=$(./pont.sh -nL +unmatched_outer 2>&1 >/dev/null)
[ "$result" = unmatched_entries ] ||
	fail "+unmatched_outer expanded to: $result"
[ "$(printf '%s\n' "$errors" | grep -c 'matches nothing')" = 1 ] ||
	fail "Expected one warning, for :no_such_tag: $errors"
printf '%s\n' "$errors" | grep -qF 'matches nothing: :no_such_tag' ||
	fail "No warning for :no_such_tag in a preset: $errors"

errors=$(./pont.sh -nL ':no_such_tag ? false' 2>&1 >/dev/null)
case $errors in
	*'matches nothing'*) fail "Warning for a skipped entry: $errors" ;;
esac
