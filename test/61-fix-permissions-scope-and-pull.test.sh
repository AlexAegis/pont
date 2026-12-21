#!/bin/sh
set -e
# shellcheck disable=SC1091
. ./test/env.sh

scratch=$(mktemp -d)
unreadable=
cleanup() {
	[ -z "$unreadable" ] || [ ! -e "$unreadable" ] || chmod 644 "$unreadable"
	rm -rf -- "$scratch"
}
trap cleanup EXIT
trap 'trap "" HUP INT TERM; exit 1' HUP INT TERM

export GIT_CONFIG_GLOBAL=/dev/null
export GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=pont GIT_AUTHOR_EMAIL=pont@localhost
export GIT_COMMITTER_NAME=pont GIT_COMMITTER_EMAIL=pont@localhost

assert_exec() {
	[ -x "$1" ] || fail "Expected executable: $1"
}

assert_not_exec() {
	[ ! -x "$1" ] || fail "Expected non-executable: $1"
}

mods="$scratch/mods[1] dir"
mod="$mods/sample mod"
mkdir -p "$mod/resources" "$mod/XDG_BIN_HOME.sample" "$mod/XDG_CONFIG_HOME.sample"

printf 'echo install\n' >"$mod/1.user.sh"
printf 'echo root\n' >"$mod/0.root.pacman.sh"
printf 'echo update\n' >"$mod/u.user.sh"
printf 'echo remove\n' >"$mod/r.root.sh"
printf 'echo env-root\n' >"$mod/e.root.sh"
printf 'echo init-sudo\n' >"$mod/i.sudo.sh"
printf 'echo ps1\n' >"$mod/0.user.ps1"
printf 'FOO=1\n' >"$mod/e.user.sh"
printf 'BAR=1\n' >"$mod/i.user.sh"
printf '# shellcheck shell=sh\nfoo() { :; }\n' >"$mod/helper.sh"
printf '# shellcheck shell=sh\nlib_fn() { :; }\n' >"$mod/resources/library.sh"
printf 'echo nested\n' >"$mod/resources/1.user.sh"
printf 'set -gx FOO 1\n' >"$mod/XDG_CONFIG_HOME.sample/config.fish"
printf '# prompt config\n' >"$mod/XDG_CONFIG_HOME.sample/prompt.zsh"
: >"$mod/resources/empty.sh"
printf '\000#!/bin/sh\n' >"$mod/resources/nul-prefix.sh"
printf 'return 0\n' >"$mod/1.user.sh.cond.sh"
printf 'echo stray\n' >"$mods/1.user.sh"
unreadable="$mod/resources/unreadable.sh"
printf '#!/bin/sh\necho secret\n' >"$unreadable"

printf '#!/bin/sh\necho res\n' >"$mod/resources/run.sh"
printf '#!/usr/bin/env zsh\necho z\n' >"$mod/XDG_BIN_HOME.sample/tool.zsh"
printf '#!/usr/bin/env bash\necho b\n' >"$mod/XDG_BIN_HOME.sample/tool.bash"
printf '#!/usr/bin/env fish\necho f\n' >"$mod/XDG_BIN_HOME.sample/tool.fish"
printf '#!/bin/dash\necho d\n' >"$mod/XDG_BIN_HOME.sample/tool.dash"
printf '#!/bin/sh' >"$mod/resources/no-newline.sh"
printf '#!/bin/sh\necho target\n' >"$scratch/outside.sh"
ln -s "$scratch/outside.sh" "$mod/resources/link.sh"

find "$mod" -type f -exec chmod 644 {} +
chmod 644 "$scratch/outside.sh" "$mods/1.user.sh"
chmod 000 "$unreadable"

mkdir -p "$mods/.git/hooks"
printf '#!/bin/sh\necho hook\n' >"$mods/.git/hooks/extra.sh"
chmod 644 "$mods/.git/hooks/extra.sh"

ln -s "$mods" "$scratch/mods-link"

stderr_out=$(DOTFILES_HOME="$scratch" PONT_MODULES_HOME="$scratch/mods-link" \
	PONT_CONDITIONFILE_NAME=.cond.sh \
	$COVERAGE ./pont.sh -q -X -L 2>&1)
[ -z "$stderr_out" ] || fail "Unexpected output from -X -L: $stderr_out"

DOTFILES_HOME="$scratch" PONT_MODULES_HOME="$scratch/does-not-exist" \
	$COVERAGE ./pont.sh -q -X -L

for f in \
	"$mod/1.user.sh" \
	"$mod/0.root.pacman.sh" \
	"$mod/u.user.sh" \
	"$mod/r.root.sh" \
	"$mod/e.root.sh" \
	"$mod/i.sudo.sh" \
	"$mod/resources/run.sh" \
	"$mod/XDG_BIN_HOME.sample/tool.zsh" \
	"$mod/XDG_BIN_HOME.sample/tool.bash" \
	"$mod/XDG_BIN_HOME.sample/tool.fish" \
	"$mod/XDG_BIN_HOME.sample/tool.dash" \
	"$mod/resources/no-newline.sh"; do
	assert_exec "$f"
done

for f in \
	"$mod/0.user.ps1" \
	"$mod/e.user.sh" \
	"$mod/i.user.sh" \
	"$mod/helper.sh" \
	"$mod/resources/library.sh" \
	"$mod/resources/1.user.sh" \
	"$mod/XDG_CONFIG_HOME.sample/config.fish" \
	"$mod/XDG_CONFIG_HOME.sample/prompt.zsh" \
	"$mod/resources/empty.sh" \
	"$mod/resources/nul-prefix.sh" \
	"$mod/1.user.sh.cond.sh" \
	"$mods/1.user.sh" \
	"$scratch/outside.sh" \
	"$mods/.git/hooks/extra.sh"; do
	assert_not_exec "$f"
done

if [ "$(id -u)" != 0 ]; then
	assert_not_exec "$unreadable"
fi
chmod 644 "$unreadable"
unreadable=

git init -q --initial-branch=master "$scratch/origin"
mkdir -p "$scratch/origin/modules/app/resources"
printf '# shellcheck shell=sh\nAPP_V=1\n' >"$scratch/origin/modules/app/resources/lib.sh"
printf 'printf "%%s\\n" v1 >"%s/ran-app"\n' "$scratch" >"$scratch/origin/modules/app/1.user.sh"
chmod 644 \
	"$scratch/origin/modules/app/resources/lib.sh" \
	"$scratch/origin/modules/app/1.user.sh"
git -C "$scratch/origin" add modules
git -C "$scratch/origin" commit -q -m init

git clone -q "$scratch/origin" "$scratch/client"

printf '# shellcheck shell=sh\nAPP_V=2\n' >"$scratch/origin/modules/app/resources/lib.sh"
printf 'printf "%%s\\n" v2 >"%s/ran-app"\n' "$scratch" >"$scratch/origin/modules/app/1.user.sh"
git -C "$scratch/origin" add modules
git -C "$scratch/origin" commit -q -m update-v2

PONT_FIX_PERMISSIONS=1 DOTFILES_HOME="$scratch/client" \
	PONT_MODULES_HOME="$scratch/client/modules" \
	$COVERAGE ./pont.sh -q -p

assert_not_exec "$scratch/client/modules/app/1.user.sh"
assert_not_exec "$scratch/client/modules/app/resources/lib.sh"
[ "$(git -C "$scratch/client" status --porcelain)" = "" ] ||
	fail "pull-only left dotfiles dirty: $(git -C "$scratch/client" status --porcelain)"

printf '# shellcheck shell=sh\nAPP_V=3\n' >"$scratch/origin/modules/app/resources/lib.sh"
printf 'printf "%%s\\n" v3 >"%s/ran-app"\n' "$scratch" >"$scratch/origin/modules/app/1.user.sh"
git -C "$scratch/origin" add modules
git -C "$scratch/origin" commit -q -m update-v3

PONT_FIX_PERMISSIONS=1 DOTFILES_HOME="$scratch/client" \
	PONT_MODULES_HOME="$scratch/client/modules" \
	$COVERAGE ./pont.sh -q -p -x app

assert_exec "$scratch/client/modules/app/1.user.sh"
assert_not_exec "$scratch/client/modules/app/resources/lib.sh"
[ "$(cat "$scratch/ran-app")" = v3 ] ||
	fail "app did not run v3 after -p -x"

git -C "$scratch/client" checkout -- modules/app/1.user.sh
git -C "$scratch/origin" update-index --chmod=+x modules/app/1.user.sh
git -C "$scratch/origin" commit -q -m chmod-app
git -C "$scratch/client" pull -q --ff-only

PONT_FIX_PERMISSIONS=1 DOTFILES_HOME="$scratch/client" \
	PONT_MODULES_HOME="$scratch/client/modules" \
	$COVERAGE ./pont.sh -q -x app

printf '# shellcheck shell=sh\nAPP_V=4\n' >"$scratch/origin/modules/app/resources/lib.sh"
git -C "$scratch/origin" add modules/app/resources/lib.sh
git -C "$scratch/origin" commit -q -m update-lib-v4

rm -f -- "$scratch/ran-app"
PONT_FIX_PERMISSIONS=1 DOTFILES_HOME="$scratch/client" \
	PONT_MODULES_HOME="$scratch/client/modules" \
	$COVERAGE ./pont.sh -q -p
PONT_FIX_PERMISSIONS=1 DOTFILES_HOME="$scratch/client" \
	PONT_MODULES_HOME="$scratch/client/modules/" \
	$COVERAGE ./pont.sh -q -ox

[ "$(cat "$scratch/ran-app")" = v3 ] ||
	fail "outdated app did not re-run during -ox"
assert_not_exec "$scratch/client/modules/app/resources/lib.sh"
grep -q 'APP_V=4' "$scratch/client/modules/app/resources/lib.sh" ||
	fail "lib.sh did not advance to v4"
[ "$(git -C "$scratch/client" status --porcelain --untracked-files=no)" = "" ] ||
	fail "upgrade cycle dirtied tracked files: $(git -C "$scratch/client" status --porcelain --untracked-files=no)"

mkdir -p "$scratch/origin/modules/post"
printf '#!/bin/sh\nprintf "%%s\\n" post1 >>"%s/ran-post"\n' "$scratch" >"$scratch/origin/modules/post/1.user.sh"
chmod 644 "$scratch/origin/modules/post/1.user.sh"
git -C "$scratch/origin" add modules/post/1.user.sh
git -C "$scratch/origin" commit -q -m add-post1
git -C "$scratch/client" pull -q --ff-only

printf '#!/bin/sh\nprintf "%%s\\n" post2 >"%s/ran-post2"\n' "$scratch" >"$scratch/origin/modules/post/2.user.sh"
chmod 644 "$scratch/origin/modules/post/2.user.sh"
git -C "$scratch/origin" add modules/post/2.user.sh
git -C "$scratch/origin" commit -q -m add-post2

PONT_FIX_PERMISSIONS=1 DOTFILES_HOME="$scratch/client" \
	PONT_MODULES_HOME="$scratch/client/modules" \
	$COVERAGE ./pont.sh -q -e -x -p -f -e -x post

[ "$(wc -l <"$scratch/ran-post" | tr -d ' ')" = 2 ] ||
	fail "post 1.user.sh did not run both before and after -p: $(cat "$scratch/ran-post")"
[ "$(cat "$scratch/ran-post2")" = post2 ] ||
	fail "post 2.user.sh did not get fixed and run after -p"
