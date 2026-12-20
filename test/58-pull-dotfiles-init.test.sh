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

make_origin "$scratch/sub-master" master m1
make_origin "$scratch/sub-main" main n1
make_origin "$scratch/sub-space" master s1
make_origin "$scratch/sub-glob" master g1
make_origin "$scratch/sub-quote" master q1
make_origin "$scratch/sub-spec-excluded" master se1
make_origin "$scratch/sub-none-cfg" master nc1
make_origin "$scratch/sub-none-gm" master ng1
make_origin "$scratch/sub-inactive" master ia1
make_origin "$scratch/sub-deinit" master d1

git init -q --initial-branch=master "$scratch/super-origin"
git -C "$scratch/super-origin" submodule -q add -b master \
	"$scratch/sub-master" modules/sub_master
git -C "$scratch/super-origin" submodule -q add \
	"$scratch/sub-main" modules/sub_main
git -C "$scratch/super-origin" submodule -q add -b master \
	"$scratch/sub-space" 'modules/sub b'
git -C "$scratch/super-origin" submodule -q add -b master \
	"$scratch/sub-glob" 'modules/sub[1]'
git -C "$scratch/super-origin" submodule -q add -b master \
	"$scratch/sub-quote" 'modules/q"uote'
git -C "$scratch/super-origin" submodule -q add -b master \
	"$scratch/sub-spec-excluded" modules/sub_spec_excluded
git -C "$scratch/super-origin" submodule -q add -b master \
	"$scratch/sub-none-cfg" modules/sub_none_cfg
git -C "$scratch/super-origin" submodule -q add -b master \
	"$scratch/sub-none-gm" modules/sub_none_gm
git -C "$scratch/super-origin" submodule -q add -b master \
	"$scratch/sub-inactive" modules/sub_inactive
git -C "$scratch/super-origin" submodule -q add -b master \
	"$scratch/sub-deinit" modules/sub_deinit
git -C "$scratch/super-origin" config --file .gitmodules \
	submodule.modules/sub_none_gm.update none
cat >>"$scratch/super-origin/.gitmodules" <<'EOF'
[submodule "modules/orphan"]
	path = modules/orphan
	url = https://example.invalid/orphan.git
	branch = master
EOF
git -C "$scratch/super-origin" add .gitmodules
git -C "$scratch/super-origin" commit -q -m init

git clone -q "$scratch/super-origin" "$scratch/client"
git -C "$scratch/client" config --add submodule.active .
git -C "$scratch/client" config --add submodule.active ':!modules/sub_spec_excluded'
git -C "$scratch/client" config submodule.modules/sub_none_cfg.update none
git -C "$scratch/client" config submodule.modules/sub_inactive.active no
git -C "$scratch/client" config submodule.modules/sub_inactive.url \
	"$scratch/missing-remote"

commit_file "$scratch/sub-master" m2
commit_file "$scratch/sub-main" n2
commit_file "$scratch/sub-space" s2
commit_file "$scratch/sub-glob" g2
commit_file "$scratch/sub-quote" q2
commit_file "$scratch/sub-deinit" d2

git -C "$scratch/sub-main" checkout -q -b renamed
commit_file "$scratch/sub-main" n3
git -C "$scratch/sub-main" symbolic-ref HEAD refs/heads/renamed

DOTFILES_HOME="$scratch/client" $COVERAGE ./pont.sh -q -p

[ "$(git -C "$scratch/client/modules/sub_master" branch --show-current)" = master ] ||
	fail "sub_master did not attach to master"
[ "$(cat "$scratch/client/modules/sub_master/f")" = m2 ] ||
	fail "sub_master did not update to latest master"

[ "$(git -C "$scratch/client/modules/sub_main" branch --show-current)" = renamed ] ||
	fail "sub_main did not track renamed remote HEAD"
[ "$(cat "$scratch/client/modules/sub_main/f")" = n3 ] ||
	fail "sub_main did not update to renamed remote HEAD"

[ "$(git -C "$scratch/client/modules/sub b" branch --show-current)" = master ] ||
	fail "submodule with space did not attach to master"
[ "$(cat "$scratch/client/modules/sub b/f")" = s2 ] ||
	fail "submodule with space did not update"

[ "$(git -C "$scratch/client/modules/sub[1]" branch --show-current)" = master ] ||
	fail "submodule with glob chars did not attach to master"
[ "$(cat "$scratch/client/modules/sub[1]/f")" = g2 ] ||
	fail "submodule with glob chars did not update"

[ "$(git -C "$scratch/client/modules/q\"uote" branch --show-current)" = master ] ||
	fail "submodule with quote char did not attach to master"
[ "$(cat "$scratch/client/modules/q\"uote/f")" = q2 ] ||
	fail "submodule with quote char did not update"

[ ! -e "$scratch/client/modules/sub_spec_excluded/.git" ] ||
	fail "submodule excluded by submodule.active pathspec was initialized"
! git -C "$scratch/client" config --get submodule.modules/sub_spec_excluded.active >/dev/null 2>&1 ||
	fail "submodule.active excluded submodule had active key written"

[ ! -e "$scratch/client/modules/sub_none_cfg/.git" ] ||
	fail "update=none in git config was not skipped"
[ ! -e "$scratch/client/modules/sub_none_gm/.git" ] ||
	fail "update=none in .gitmodules was not skipped"
[ ! -e "$scratch/client/modules/sub_inactive/.git" ] ||
	fail "active=no submodule was not skipped"

git -C "$scratch/client" config submodule.modules/sub_inactive.active false
DOTFILES_HOME="$scratch/client" $COVERAGE ./pont.sh -q -p
[ ! -e "$scratch/client/modules/sub_inactive/.git" ] ||
	fail "active=false submodule was not skipped"

commit_file "$scratch/client/modules/sub_deinit" d_local
git -C "$scratch/client" submodule deinit -q -f modules/sub_deinit
commit_file "$scratch/sub-deinit" d3
DOTFILES_HOME="$scratch/client" $COVERAGE ./pont.sh -q -p 2>/dev/null &&
	fail "re-init with diverged local branch succeeded"
[ "$(git -C "$scratch/client/modules/sub_deinit" rev-parse refs/heads/master)" != \
	"$(git -C "$scratch/sub-deinit" rev-parse HEAD)" ] ||
	fail "diverged local branch in preserved module dir was overwritten"

git clone -q "$scratch/super-origin" "$scratch/noop-init"
mkdir -p "$scratch/noop-bin"
real_git=$(command -v git)
cat >"$scratch/noop-bin/git" <<EOF
#!/bin/sh
case "\$*" in
	*"submodule update --init"*) exit 0 ;;
esac
case "\$*" in
	*"-C $scratch/noop-init/modules/"*)
		printf '%s\n' "\$*" >>"$scratch/noop-ran-in-sub"
		exit 1
		;;
esac
exec "$real_git" "\$@"
EOF
chmod +x "$scratch/noop-bin/git"
PATH="$scratch/noop-bin:$PATH" DOTFILES_HOME="$scratch/noop-init" \
	$COVERAGE ./pont.sh -q -p 2>/dev/null &&
	fail "init succeeding without creating submodule .git exited 0"
[ ! -e "$scratch/noop-ran-in-sub" ] ||
	fail "git ran inside submodule directory after missing .git"

exit 0
