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
	git init -q --initial-branch=master "$1"
	printf '%s\n' "$2" >"$1/f"
	git -C "$1" add f
	git -C "$1" commit -q -m "$2"
}

commit_file() {
	printf '%s\n' "$2" >"$1/f"
	git -C "$1" add f
	git -C "$1" commit -q -m "$2"
}

mkdir -p "$scratch/not-git"
DOTFILES_HOME="$scratch/not-git" $COVERAGE ./pont.sh -q -p 2>/dev/null &&
	fail "non-git DOTFILES_HOME exited 0"

make_origin "$scratch/sub-origin" s1
make_origin "$scratch/ok-origin" o1
git init -q --initial-branch=master "$scratch/super-origin"
git -C "$scratch/super-origin" submodule -q add -b master \
	"$scratch/sub-origin" modules/sub
git -C "$scratch/super-origin" submodule -q add -b master \
	"$scratch/ok-origin" modules/ok
git -C "$scratch/super-origin" commit -q -m init

clone_fresh() {
	rm -rf -- "$scratch/c"
	git clone -q "$scratch/super-origin" "$scratch/c"
	git -C "$scratch/c" submodule update -q --init
	for name in sub ok; do
		git -C "$scratch/c/modules/$name" \
			update-ref refs/remotes/origin/master HEAD
		git -C "$scratch/c/modules/$name" checkout -q -B master HEAD
	done
}

commit_file "$scratch/sub-origin" s2
commit_file "$scratch/ok-origin" o2

clone_fresh
git -C "$scratch/c" remote set-url origin "$scratch/missing-super"
mkdir -p "$scratch/c/modules/probe"
printf '#!/bin/sh\n: >"%s/ran"\n' "$scratch" >"$scratch/c/modules/probe/1.user.sh"
chmod +x "$scratch/c/modules/probe/1.user.sh"
DOTFILES_HOME="$scratch/c" PONT_MODULES_HOME="$scratch/c/modules" \
	$COVERAGE ./pont.sh -q -p -fx probe 2>/dev/null &&
	fail "failing superproject pull exited 0"
[ ! -e "$scratch/ran" ] ||
	fail "later queued action ran after failed superproject pull"
[ "$(cat "$scratch/c/modules/ok/f")" = o1 ] ||
	fail "submodules updated after failed superproject pull"

clone_fresh
git -C "$scratch/c/modules/sub" checkout -q --detach HEAD
commit_file "$scratch/c/modules/sub" detached_local
DOTFILES_HOME="$scratch/c" $COVERAGE ./pont.sh -q -p 2>/dev/null &&
	fail "detached unpushed commit exited 0"
[ "$(cat "$scratch/c/modules/sub/f")" = detached_local ] ||
	fail "detached unpushed commit was overwritten"
[ "$(cat "$scratch/c/modules/ok/f")" = o2 ] ||
	fail "healthy sibling submodule did not update after refusal"

clone_fresh
commit_file "$scratch/c/modules/sub" local_master
git -C "$scratch/c/modules/sub" checkout -q --detach origin/master
DOTFILES_HOME="$scratch/c" $COVERAGE ./pont.sh -q -p 2>/dev/null &&
	fail "detached HEAD with unpushed local master exited 0"
[ "$(git -C "$scratch/c/modules/sub" show master:f)" = local_master ] ||
	fail "unpushed local master was overwritten"

clone_fresh
commit_file "$scratch/c/modules/sub" diverged_master
DOTFILES_HOME="$scratch/c" $COVERAGE ./pont.sh -q -p 2>/dev/null &&
	fail "diverged tracked branch exited 0"
[ "$(cat "$scratch/c/modules/sub/f")" = diverged_master ] ||
	fail "diverged tracked branch was overwritten"

clone_fresh
printf 'dirty\n' >"$scratch/c/modules/sub/f"
err=$(LC_ALL=C DOTFILES_HOME="$scratch/c" $COVERAGE ./pont.sh -q -p 2>&1) &&
	fail "conflicting dirty tracked file exited 0"
printf '%s\n' "$err" | grep -qF 'would be overwritten' ||
	fail "dirty conflict error missing overwrite message: $err"
printf '%s\n' "$err" | grep -qx '	f' ||
	fail "dirty conflict error did not list exact blocking file: $err"
[ "$(cat "$scratch/c/modules/sub/f")" = dirty ] ||
	fail "conflicting dirty file was overwritten"

clone_fresh
git -C "$scratch/c/modules/sub" checkout -q -b feature
err=$(DOTFILES_HOME="$scratch/c" $COVERAGE ./pont.sh -q -p 2>&1) &&
	fail "submodule on non-tracked branch exited 0"
case "$err" in
	*modules/sub*feature*master*) ;;
	*) fail "non-tracked branch error missing details: $err" ;;
esac
[ "$(git -C "$scratch/c/modules/sub" show origin/master:f)" = s2 ] ||
	fail "submodule on non-tracked branch did not fetch remote"
[ "$(git -C "$scratch/c/modules/sub" branch --show-current)" = feature ] ||
	fail "submodule on non-tracked branch changed branch"
[ "$(cat "$scratch/c/modules/ok/f")" = o2 ] ||
	fail "sibling submodule did not update when another was on feature branch"

for marker in rebase-merge rebase-apply sequencer BISECT_LOG \
	MERGE_HEAD CHERRY_PICK_HEAD REVERT_HEAD; do
	clone_fresh
	git -C "$scratch/c/modules/sub" checkout -q --detach HEAD
	git_dir=$(git -C "$scratch/c/modules/sub" rev-parse --path-format=absolute --git-dir)
	case "$marker" in
		rebase-merge | rebase-apply | sequencer) mkdir -p "$git_dir/$marker" ;;
		*) : >"$git_dir/$marker" ;;
	esac
	DOTFILES_HOME="$scratch/c" $COVERAGE ./pont.sh -q -p 2>/dev/null &&
		fail "in-progress $marker exited 0"
	[ -z "$(git -C "$scratch/c/modules/sub" branch --show-current)" ] ||
		fail "in-progress $marker switched branch"
done

clone_fresh
git -C "$scratch/c" config --file .gitmodules --unset submodule.modules/sub.branch
git -C "$scratch/c/modules/sub" checkout -q -b feature
git -C "$scratch/c/modules/sub" remote add fork "$scratch/sub-origin"
git -C "$scratch/c/modules/sub" config branch.feature.remote fork
DOTFILES_HOME="$scratch/c" $COVERAGE ./pont.sh -q -p 2>/dev/null &&
	fail "feature branch with custom remote bypassed tracked branch refusal"
[ "$(git -C "$scratch/c/modules/sub" branch --show-current)" = feature ] ||
	fail "feature branch with custom remote switched branch"

clone_fresh
git -C "$scratch/c" config -f .gitmodules submodule.duplicate.path modules/sub
DOTFILES_HOME="$scratch/c" $COVERAGE ./pont.sh -q -p 2>/dev/null &&
	fail "duplicate submodule path exited 0"
[ "$(cat "$scratch/c/modules/sub/f")" = s1 ] ||
	fail "updated ambiguous submodule"

clone_fresh
git -C "$scratch/c" config -f .gitmodules submodule.modules/sub.branch 'master
'
DOTFILES_HOME="$scratch/c" $COVERAGE ./pont.sh -q -p 2>/dev/null &&
	fail "branch ending in newline exited 0"
[ "$(cat "$scratch/c/modules/sub/f")" = s1 ] ||
	fail "updated submodule on truncated branch"

refuse_source() {
	if DOTFILES_HOME="$scratch/c" $COVERAGE ./pont.sh -q --list-sources \
		>"$scratch/table" 2>/dev/null; then
		fail "Listed $1"
	fi
	[ ! -s "$scratch/table" ] || fail "Partial table for $1"
	if DOTFILES_HOME="$scratch/c" $COVERAGE ./pont.sh -q -p >/dev/null 2>&1; then
		fail "Pulled $1"
	fi
	[ "$(git -C "$scratch/c/modules/sub" rev-parse HEAD)" = "$initial" ] ||
		fail "Changed checkout for $1"
}

initial=$(git -C "$scratch/super-origin" rev-parse HEAD:modules/sub)
clone_fresh
git -C "$scratch/c" config -f .gitmodules --unset submodule.modules/sub.url
refuse_source "missing URL"
git -C "$scratch/c" config -f .gitmodules submodule.modules/sub.url 'one
two'
refuse_source "multiline URL"
clone_fresh
git -C "$scratch/c" config submodule.modules/sub.active false
git -C "$scratch/c" config -f .gitmodules submodule.modules/sub.branch 'master
'
refuse_source "inactive submodule with invalid branch"
clone_fresh
git -C "$scratch/c" config -f .gitmodules --unset submodule.modules/sub.branch
printf '[submodule "modules/sub"]\n\tbranch\n' >>"$scratch/c/.gitmodules"
refuse_source "valueless branch"
clone_fresh
printf '[submodule "modules/sub"]\n\tbranch\n' >>"$scratch/c/.git/config"
refuse_source "valueless local branch"

git clone -q "$scratch/sub-origin" "$scratch/other"
git -C "$scratch/other" checkout -q --detach "$initial"
clone_fresh
mv "$scratch/c/modules/sub" "$scratch/c/original"
ln -s "$scratch/other" "$scratch/c/modules/sub"
refuse_source "symlinked checkout"
clone_fresh
mv "$scratch/c/modules" "$scratch/c/original"
mkdir "$scratch/outside"
mv "$scratch/other" "$scratch/outside/sub"
ln -s "$scratch/outside" "$scratch/c/modules"
refuse_source "symlinked parent directory"

clone_fresh
mv "$scratch/c/.git" "$scratch/c/.metadata"
ln -s .metadata "$scratch/c/.git"
DOTFILES_HOME="$scratch/c" $COVERAGE ./pont.sh -q -p
[ "$(cat "$scratch/c/modules/sub/f")" = s2 ] || fail "Failed to update with linked Git metadata"

clone_fresh
rm -f "$scratch/c/.gitmodules"
DOTFILES_HOME="$scratch/c" $COVERAGE ./pont.sh -q -p 2>/dev/null &&
	fail "unmapped 160000 gitlink without .gitmodules exited 0"

clone_fresh
git -C "$scratch/c" config --unset submodule.modules/sub.active
git -C "$scratch/c" config --unset submodule.modules/ok.active
git -C "$scratch/c" config --add submodule.active ':(invalid)foo'
err=$(DOTFILES_HOME="$scratch/c" $COVERAGE ./pont.sh -q -p 2>&1) &&
	fail "invalid submodule.active pathspec exited 0"
case "$err" in
	*"Invalid submodule.active pathspec"*) ;;
	*) fail "invalid submodule.active error missing message: $err" ;;
esac

clone_fresh
mkdir -p "$scratch/fail-ls-bin"
real_git=$(command -v git)
cat >"$scratch/fail-ls-bin/git" <<EOF
#!/bin/sh
case "\$*" in
	*"ls-files -z --stage"*) exit 128 ;;
esac
exec "$real_git" "\$@"
EOF
chmod +x "$scratch/fail-ls-bin/git"
PATH="$scratch/fail-ls-bin:$PATH" DOTFILES_HOME="$scratch/c" \
	$COVERAGE ./pont.sh -q -p 2>/dev/null &&
	fail "failing git ls-files exited 0"

exit 0
