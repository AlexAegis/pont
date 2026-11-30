#!/bin/sh
set -e
# shellcheck disable=SC1091
. ./test/env.sh
# With PONT_HASH_HOME set, the install hash goes to that folder instead of
# the module folder, so a user can apply modules from a read-only tree.

export PONT_HASH_HOME="$PONT_TARGET/hashes"
make_dummy_module dummy test1
$COVERAGE ./pont.sh -q dummy
module_hash_written=$(if [ -e "$PONT_MODULES_HOME/dummy/.tarhash" ]; then
	echo 1
fi)
installed=$(./pont.sh -I)
make_dummy_module dummy test2
outdated=$(./pont.sh -O)
$COVERAGE ./pont.sh -q -r dummy
clear_dummy_module dummy

sync
[ ! "$module_hash_written" ] ||
	fail "Hash was written into the module folder"
[ "$installed" = "dummy" ] ||
	fail "Installed list not correct: $installed"
[ "$outdated" = "dummy" ] ||
	fail "Outdated list not correct: $outdated"
[ ! -e "$PONT_HASH_HOME/dummy.tarhash" ] ||
	fail "Removal left the hash in PONT_HASH_HOME"

# A second install reads the hash and runs no script
$COVERAGE ./pont.sh -q package_manager_scripts
rm "$PONT_TARGET/package_manager_scripts/plain"
$COVERAGE ./pont.sh -q package_manager_scripts
sync
[ ! -e "$PONT_TARGET/package_manager_scripts/plain" ] ||
	fail "Installed module ran again"

# Files that are not hashes of existing modules are neither listed nor removed
echo hash >"$PONT_HASH_HOME/ghost.tarhash"
echo note >"$PONT_HASH_HOME/notes"
echo kept >"$PONT_TARGET/victim.tarhash"
installed=$(./pont.sh -I)
$COVERAGE ./pont.sh -q -r ../victim 2>/dev/null &&
	fail "pont exited with 0 for -r of ../victim, which is not a module"
sync
[ "$installed" = "package_manager_scripts" ] ||
	fail "Installed list not correct: $installed"
[ -e "$PONT_TARGET/victim.tarhash" ] ||
	fail "Removal deleted a file outside PONT_HASH_HOME"

# A name that leaves the modules folder is not a module. ../target is the
# folder $PONT_TARGET. Its hash would be $PONT_TARGET/target.tarhash
$COVERAGE ./pont.sh -q -fx ../target 2>/dev/null &&
	fail "pont exited with 0 for -fx of ../target, which is not a module"
sync
[ ! -e "$PONT_TARGET/target.tarhash" ] ||
	fail "Install wrote a hash outside PONT_HASH_HOME"

# . and .. are not modules, also without PONT_HASH_HOME
echo kept >"$PONT_MODULES_HOME/.tarhash"
echo kept >"$PONT_MODULES_HOME/../.tarhash"
PONT_HASH_HOME='' $COVERAGE ./pont.sh -q -r . 2>/dev/null &&
	fail "pont exited with 0 for -r of ., which is not a module"
PONT_HASH_HOME='' $COVERAGE ./pont.sh -q -r .. 2>/dev/null &&
	fail "pont exited with 0 for -r of .., which is not a module"
sync
[ -e "$PONT_MODULES_HOME/.tarhash" ] ||
	fail "Removal of . deleted the hash of the modules folder"
[ -e "$PONT_MODULES_HOME/../.tarhash" ] ||
	fail "Removal of .. deleted a hash above the modules folder"

# A module folder whose name starts with a dot is still a module
make_dummy_module .dotmod test1
$COVERAGE ./pont.sh -q .dotmod
dotmod_hash=$(if [ -s "$PONT_HASH_HOME/.dotmod.tarhash" ]; then echo 1; fi)
clear_dummy_module .dotmod
[ "$dotmod_hash" ] ||
	fail "A dot-prefixed module was not installed"

if PONT_HASH_HOME="relative/hashes" ./pont.sh -q package_manager_scripts; then
	fail "A relative PONT_HASH_HOME was accepted"
fi
if PONT_HASH_HOME="relative/hashes" ./pont.sh -I; then
	fail "A relative PONT_HASH_HOME was accepted by -I"
fi
