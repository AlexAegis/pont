#!/bin/sh
set -e
# shellcheck disable=SC1091
. ./test/env.sh
if [ ! "$CI" ] || ! sudo -n true 2>/dev/null; then
	echo "Skipped: needs CI and passwordless sudo"
	exit 0
fi
expected_uid=$(id -u)
rm -rf "$PONT_TARGET/permissions" "$PONT_MODULES_HOME/permissions/.tarhash"
mkdir -p "$PONT_TARGET/permissions"
$COVERAGE ./pont.sh -q permissions
[ -e "$PONT_TARGET/permissions/root" ] ||
	fail "0.root.sh did not write its marker"
[ "$(cat "$PONT_TARGET/permissions/root")" = 0 ] ||
	fail "0.root.sh did not run as uid 0"
[ -e "$PONT_TARGET/permissions/user" ] ||
	fail "0.user.sh did not write its marker"
[ "$(cat "$PONT_TARGET/permissions/user")" = "$expected_uid" ] ||
	fail "0.user.sh ran as uid $(cat "$PONT_TARGET/permissions/user"), not $expected_uid"
[ "$(cat "$PONT_TARGET/permissions/user")" != 0 ] ||
	fail "0.user.sh ran as uid 0"
[ -e "$PONT_MODULES_HOME/permissions/.tarhash" ] ||
	fail "permissions module got no hash"
