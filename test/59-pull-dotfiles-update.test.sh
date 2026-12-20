#!/bin/sh
set -e
# shellcheck disable=SC1091
. ./test/env.sh

scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
trap 'trap "" HUP INT TERM; exit 1' HUP INT TERM

printf '[protocol "file"]\n\tallow = always\n' >"$scratch/gitconfig"
export GIT_CONFIG_GLOBAL="$scratch/gitconfig"
export GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=pont GIT_AUTHOR_EMAIL=pont@localhost
export GIT_COMMITTER_NAME=pont GIT_COMMITTER_EMAIL=pont@localhost

make_origin() {
	git init -q --initial-branch="$2" "$1"
	printf '%s\n' "$3" >"$1/f"
	git -C "$1" add f
	git -C "$1" commit -q -m "$3"
}

commit_file() {
	printf '%s\n' "$2" >"$1/f"
	git -C "$1" add f
	git -C "$1" commit -q -m "$2"
}

make_origin "$scratch/vendor-origin" main v1
make_origin "$scratch/nested-origin" master n1
git -C "$scratch/nested-origin" submodule -q add "$scratch/vendor-origin" vendor/v
git -C "$scratch/nested-origin" commit -q -m 'add vendor'
vendor_v1=$(git -C "$scratch/vendor-origin" rev-parse HEAD)

make_origin "$scratch/shallow-origin" master sh1
git -C "$scratch/shallow-origin" checkout -q -b topic
commit_file "$scratch/shallow-origin" sh_topic_1
git -C "$scratch/shallow-origin" checkout -q master

make_origin "$scratch/dot-origin" master dot_m1
git -C "$scratch/dot-origin" checkout -q -b dev
commit_file "$scratch/dot-origin" dot_dev_1
git -C "$scratch/dot-origin" checkout -q master

git init -q --initial-branch=master "$scratch/super-origin"
git -C "$scratch/super-origin" submodule -q add -b master \
	"$scratch/nested-origin" modules/nested
git -C "$scratch/super-origin" submodule -q add -b master \
	"file://$scratch/shallow-origin" modules/shallow
git -C "$scratch/super-origin" submodule -q add \
	"$scratch/dot-origin" modules/dottrack
git -C "$scratch/super-origin" submodule set-branch --branch . modules/dottrack
git -C "$scratch/super-origin" add .gitmodules
git -C "$scratch/super-origin" commit -q -m init

git clone -q "$scratch/super-origin" "$scratch/client"
git -C "$scratch/client" submodule update -q --init modules/nested
git -C "$scratch/client/modules/nested" submodule update -q --init vendor/v
git -C "$scratch/client" submodule update -q --init --depth 1 modules/shallow
[ "$(git -C "$scratch/client/modules/shallow" rev-parse --is-shallow-repository)" = true ] ||
	fail "shallow fixture did not create a shallow clone"
git -C "$scratch/client" submodule update -q --init modules/dottrack

git -C "$scratch/client" config submodule.recurse true
git -C "$scratch/client/modules/nested" config submodule.recurse true

commit_file "$scratch/vendor-origin" v2
vendor_v2=$(git -C "$scratch/vendor-origin" rev-parse HEAD)
git -C "$scratch/nested-origin" update-index --cacheinfo "160000,$vendor_v2,vendor/v"
commit_file "$scratch/nested-origin" n2

git -C "$scratch/super-origin" config --file .gitmodules \
	submodule.modules/shallow.branch topic
git -C "$scratch/super-origin" add .gitmodules
git -C "$scratch/super-origin" commit -q -m 'switch shallow to topic'

DOTFILES_HOME="$scratch/client" $COVERAGE ./pont.sh -q -p

[ "$(git -C "$scratch/client/modules/nested" branch --show-current)" = master ] ||
	fail "detached submodule did not attach to master"
[ "$(cat "$scratch/client/modules/nested/f")" = n2 ] ||
	fail "detached submodule did not advance to n2"
[ "$(git -C "$scratch/client/modules/nested/vendor/v" rev-parse HEAD)" = "$vendor_v1" ] ||
	fail "nested vendor submodule moved despite submodule.recurse=true"

[ "$(git -C "$scratch/client/modules/shallow" branch --show-current)" = topic ] ||
	fail "shallow single-branch submodule did not attach to topic on run 1"
[ "$(cat "$scratch/client/modules/shallow/f")" = sh_topic_1 ] ||
	fail "shallow single-branch submodule did not update on run 1"

git -C "$scratch/shallow-origin" checkout -q topic
commit_file "$scratch/shallow-origin" sh_topic_2
commit_file "$scratch/nested-origin" n3
printf 'super2\n' >"$scratch/super-origin/top"
git -C "$scratch/super-origin" add top
git -C "$scratch/super-origin" commit -q -m top

DOTFILES_HOME="$scratch/client" $COVERAGE ./pont.sh -q -p

[ "$(git -C "$scratch/client/modules/shallow" branch --show-current)" = topic ] ||
	fail "shallow single-branch submodule lost branch on run 2"
[ "$(cat "$scratch/client/modules/shallow/f")" = sh_topic_2 ] ||
	fail "shallow single-branch submodule stalled on run 2"
[ "$(git -C "$scratch/client/modules/nested" branch --show-current)" = master ] ||
	fail "nested submodule lost master under submodule.recurse=true"
[ "$(cat "$scratch/client/modules/nested/f")" = n3 ] ||
	fail "nested submodule did not fast-forward on run 2"
[ "$(git -C "$scratch/client/modules/nested/vendor/v" rev-parse HEAD)" = "$vendor_v1" ] ||
	fail "nested vendor submodule moved on run 2"

git -C "$scratch/super-origin" checkout -q -b dev
printf 'devtop\n' >"$scratch/super-origin/devtop"
git -C "$scratch/super-origin" add devtop
git -C "$scratch/super-origin" commit -q -m devtop
git -C "$scratch/client" fetch -q origin
git -C "$scratch/client" worktree add -q "$scratch/wt" -b dev origin/dev
git -C "$scratch/wt" submodule update -q --init modules/dottrack
git -C "$scratch/dot-origin" checkout -q dev
commit_file "$scratch/dot-origin" dot_dev_2

DOTFILES_HOME="$scratch/wt" $COVERAGE ./pont.sh -q -p
[ "$(git -C "$scratch/wt/modules/dottrack" branch --show-current)" = dev ] ||
	fail "branch=. submodule in linked worktree did not track dev"
[ "$(cat "$scratch/wt/modules/dottrack/f")" = dot_dev_2 ] ||
	fail "branch=. submodule in linked worktree did not update to dot_dev_2"

git -C "$scratch/client" submodule deinit -q -f modules/shallow
commit_file "$scratch/shallow-origin" sh_topic_3
DOTFILES_HOME="$scratch/client" $COVERAGE ./pont.sh -q -p
[ "$(git -C "$scratch/client/modules/shallow" branch --show-current)" = topic ] ||
	fail "deinitialized shallow submodule did not re-attach to topic"
[ "$(cat "$scratch/client/modules/shallow/f")" = sh_topic_3 ] ||
	fail "deinitialized shallow submodule kept stale topic commit"

exit 0
