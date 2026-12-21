#!/bin/sh
set -e
scratch=$(mktemp -d)
trap 'rm -rf -- "${scratch:?}"' EXIT
trap 'exit 1' HUP INT TERM
export GIT_INDEX_FILE="$scratch/outer-index"
# shellcheck disable=SC1091
. ./test/env.sh

export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=pont GIT_AUTHOR_EMAIL=pont@localhost
export GIT_COMMITTER_NAME=pont GIT_COMMITTER_EMAIL=pont@localhost
export DOTFILES_HOME="$scratch/dotfiles"
export PONT_MODULES_HOME="$DOTFILES_HOME/custom/"
export PONT_FIX_PERMISSIONS=1 PONT_BASE_MODULES=base
export PONT_CLEAN_SYMLINKS=1
repo=$DOTFILES_HOME
module="$repo/custom/a [1]"
git init -q -b main "$repo"
header=$(printf 'path\trepository\ttracked_branch\trevision\tmodule\tinstalled')
list() {
	$COVERAGE ./pont.sh -q --list-sources
}
refuse() {
	if list >"$scratch/out" 2>"$scratch/err"; then
		fail "Accepted $1"
	fi
	[ ! -s "$scratch/out" ] || fail "Partial output for $1"
	[ -s "$scratch/err" ] || fail "No error for $1"
}

$COVERAGE ./pont.sh --help | grep -q -- '--list-sources' || fail "Missing help for --list-sources"
[ "$(list)" = "$header" ] || fail "Unexpected empty source list"
git init -q -b main "$module"
git -C "$module" commit -qm first --allow-empty
recorded=$(git -C "$module" rev-parse HEAD)
git -C "$module" commit -qm second --allow-empty
revision=$(git -C "$module" rev-parse HEAD)
git -C "$module" checkout -q --detach
git -C "$module" remote add origin https://local-secret@example.invalid/private
mkdir -p "$repo/custom/tool/vendor" "$repo/custom/base" "$repo/custom-extra"
printf 'exit 1\n' >"$repo/custom/base/1.user.sh"
ln -s missing "$PONT_TARGET/broken"
printf 'installed\n' >"$repo/custom/tool/.tarhash"
: >"$module/.tarhash"
cat >"$repo/.gitmodules" <<'EOF'
[submodule "one"]
	path = custom/a [1]
	url = https://key:password@example.invalid/org/@team/one?token=secret@host
	branch = other
	ignore = all
[submodule "two"]
	path = custom/tool/vendor
	url = git@example.invalid:org/two
	branch = .
[submodule "three"]
	path = custom-extra/resource
	url = ../three
EOF
git -C "$repo" config submodule.one.branch stable
git -C "$repo" config submodule.three.active false
git -C "$repo" add .gitmodules
for checkout in 'custom/a [1]' custom/tool/vendor custom-extra/resource; do
	git -C "$repo" update-index --add --cacheinfo "160000,$recorded,$checkout"
done
git -C "$repo" commit -qm sources
[ ! -e "$scratch/outer-index" ] || fail "Wrote to the inherited Git index"
git -C "$repo" update-index --add --cacheinfo "100644,$recorded,ordinary
file"
expected() {
	printf '%s\n' "$header"
	printf 'custom-extra/resource\t../three\t(default)\tuninitialized\tn/a\tn/a\n'
	printf 'custom/a [1]\thttps://example.invalid/org/@team/one\tstable\t%s\ta [1]\t%s\n' "$revision" "$1"
	printf 'custom/tool/vendor\tgit@example.invalid:org/two\tmain\tuninitialized\ttool\t%s\n' "$2"
}
before=$(git -C "$repo" ls-files --stage)
result=$($COVERAGE ./pont.sh -q -p -x --list-sources)
[ "$result" = "$(expected no yes)" ] || fail "Unexpected sources: $result"
[ "$before" = "$(git -C "$repo" ls-files --stage)" ] || fail "Index changed"
[ ! -e "$repo/custom/tool/vendor/.git" ] || fail "Initialized a checkout"
[ ! -x "$repo/custom/base/1.user.sh" ] || fail "Changed permissions"
[ -L "$PONT_TARGET/broken" ] || fail "Cleaned symlinks"
[ ! -e "$repo/custom/base/.tarhash" ] || fail "Installed a module"
git config --file "$scratch/outer-config" submodule.one.branch wrong
result=$(GIT_CONFIG="$scratch/outer-config" list)
[ "$result" = "$(expected no yes)" ] || fail "Read the inherited Git config"
result=$(GIT_CONFIG_PARAMETERS="'submodule.one.branch=wrong'" list)
[ "$result" = "$(expected no yes)" ] || fail "Read inherited Git parameters"
ln -s "$repo" "$scratch/dotlink"
rmdir "$repo/custom-extra"
result=$(DOTFILES_HOME="$scratch/dotlink" PONT_MODULES_HOME="$scratch/dotlink/custom-extra" list)
row=$(printf 'custom-extra/resource\t../three\t(default)\tuninitialized\tresource\tno')
printf '%s\n' "$result" | grep -qxF "$row" || fail "Lost owner under a symlinked root"
ln -s "$repo" "$PONT_TARGET/dotlink"
ln -s "$repo/custom-extra" "$scratch/missing-absolute"
ln -s dotfiles/custom-extra "$scratch/missing-relative"
ln -s missing-relative "$scratch/chain"
missing=$result
for modules in "$repo/custom-extra" "$scratch/dotlink/custom-extra" "$scratch/dotlink//./custom-extra//" \
	test/target/dotlink/custom-extra "$scratch/dotlink/custom/../custom-extra" \
	"$scratch/missing-absolute" "$scratch/missing-relative" "$scratch/chain"; do
	result=$(PONT_MODULES_HOME="$modules" list)
	[ "$result" = "$missing" ] || fail "Lost owner under $modules"
done
ln -s cycle "$scratch/cycle"
PONT_MODULES_HOME="$scratch/cycle" refuse "modules directory symlink loop"
ln -s "$repo/custom" "$scratch/link"
installed=$(PONT_MODULES_HOME="$scratch/link" $COVERAGE ./pont.sh -q -I)
case $installed in
	tool) tool_installed=yes ;;
	'') tool_installed=no ;;
	*) fail "Unexpected installed modules: $installed" ;;
esac
result=$(PONT_MODULES_HOME="$scratch/link" list)
[ "$result" = "$(expected no "$tool_installed")" ] || fail "List disagrees with -I for a symlink"
mkdir "$scratch/hashes"
printf 'installed\n' >"$scratch/hashes/a [1].mark"
result=$(GIT_DIR="$module/.git" PONT_HASH_HOME="$scratch/hashes" \
	PONT_HASHFILE_NAME=.mark PONT_MODULES_HOME="$scratch/link" list)
[ "$result" = "$(expected yes no)" ] || fail "Unexpected hash home: $result"

cp "$repo/.gitmodules" "$scratch/declarations"
for prefix in 'https::https://' ' https://' 'https://'; do
	url=$(printf '%sname:dummy\377@example.invalid/org/@team/one#fragment' "$prefix")
	git -C "$repo" config -f .gitmodules submodule.one.url "$url"
	result=$(list)
	case $result in
		*dummy* | *fragment*) fail "Exposed URL credentials or fragment" ;;
		*"$prefix"example.invalid/org/@team/one*) ;;
		*) fail "Lost repository path" ;;
	esac
done
cp "$scratch/declarations" "$repo/.gitmodules"
mv "$repo/.gitmodules" "$repo/other"
ln -s other "$repo/.gitmodules"
refuse "symlinked .gitmodules"
mv "$repo/other" "$repo/.gitmodules"
blob=$(git -C "$repo" rev-parse HEAD:.gitmodules)
git -C "$repo" update-index --force-remove -- .gitmodules
printf '100644 %s 2\t.gitmodules\n100644 %s 3\t.gitmodules\n' \
	"$blob" "$blob" | git -C "$repo" update-index --index-info
refuse "unmerged .gitmodules"
git -C "$repo" add .gitmodules
git -C "$repo" config -f .gitmodules --rename-section submodule.one submodule.../one
refuse "parent component in name"
cp "$scratch/declarations" "$repo/.gitmodules"
git -C "$repo" config -f .gitmodules --add submodule.two.url ../other
refuse "multiple URLs"
cp "$scratch/declarations" "$repo/.gitmodules"
git -C "$repo" config -f .gitmodules --add submodule.two.branch other
refuse "multiple branches"
cp "$scratch/declarations" "$repo/.gitmodules"
printf '\tbranch\n' >>"$repo/.gitmodules"
refuse "valueless branch"
cp "$scratch/declarations" "$repo/.gitmodules"
git -C "$repo" config -f .gitmodules submodule.three.branch -broken
refuse "branch starting with a dash"
cp "$scratch/declarations" "$repo/.gitmodules"
mv "$module" "$scratch/other-checkout"
ln -s "$scratch/other-checkout" "$module"
refuse "symlinked checkout"
unlink "$module"
: >"$module"
refuse "regular file as checkout"
unlink "$module"
mv "$scratch/other-checkout" "$module"
chmod 600 "$module"
if [ ! -x "$module" ]; then
	refuse "inaccessible checkout"
fi
chmod 700 "$module"
list >/dev/null
printf '[broken\n' >>"$repo/.gitmodules"
refuse "malformed .gitmodules"
cp "$scratch/declarations" "$repo/.gitmodules"
printf '[submodule "empty"]\n\tpath\n' >>"$repo/.gitmodules"
refuse "valueless path"
cp "$scratch/declarations" "$repo/.gitmodules"
git -C "$repo" config -f .gitmodules submodule.two.path 'custom/tool/vendor
suffix'
refuse "newline in declared path"
cp "$scratch/declarations" "$repo/.gitmodules"
git -C "$repo" config -f .gitmodules submodule.duplicate.path custom/tool/vendor
refuse "duplicate path"
git -C "$repo" config -f .gitmodules --remove-section submodule.duplicate
git -C "$repo" config -f .gitmodules --add submodule.two.path elsewhere
refuse "multiple paths"
git -C "$repo" config -f .gitmodules --replace-all submodule.two.path custom/tool/vendor
git -C "$repo" config -f .gitmodules --unset submodule.two.url
refuse "missing URL"
git -C "$repo" config -f .gitmodules submodule.two.url ../two
git -C "$repo" config submodule.one.branch 'stable
'
refuse "newline in branch"
git -C "$repo" config --unset submodule.one.branch
git -C "$repo" tag v1
git -C "$repo" symbolic-ref HEAD refs/tags/v1
refuse "non-branch HEAD with branch = ."
git -C "$repo" update-ref --no-deref HEAD "$(git -C "$repo" rev-parse HEAD)"
refuse "detached parent with branch = ."
git -C "$repo" config -f .gitmodules submodule.two.branch main
mkdir "$repo/custom/tool/vendor/.git"
refuse "empty .git"
rmdir "$repo/custom/tool/vendor/.git"
ln -s missing "$repo/custom/tool/vendor/.git"
refuse "dangling .git"
unlink "$repo/custom/tool/vendor/.git"
list >/dev/null
git -C "$module" remote set-url origin "$scratch/missing"
git -C "$module" config remote.origin.promisor true
printf '%s\n' "$revision" | tr '0-9a-f' 1 >"$module/.git/HEAD"
GIT_TRACE="$scratch/trace" refuse "missing promisor commit"
grep -q 'rev-parse .*HEAD' "$scratch/trace" || fail "Missing HEAD check in trace"
if grep -E ' (fetch|ls-remote|upload-pack) ' "$scratch/trace"; then
	fail "Contacted a remote"
fi
printf '%s\n' "$revision" >"$module/.git/HEAD"
list >/dev/null
git -C "$repo" update-index --add --cacheinfo "160000,$recorded,custom/a [1]
suffix"
refuse "newline in gitlink"
git -C "$repo" update-index --force-remove -- "custom/a [1]
suffix"
list >/dev/null
git -C "$repo" update-index --force-remove -- custom/tool/vendor
printf '160000 %s 2\tcustom/tool/vendor\n160000 %s 3\tcustom/tool/vendor\n' \
	"$recorded" "$revision" | git -C "$repo" update-index --index-info
refuse "unmerged gitlink"

export DOTFILES_HOME="$scratch/no-repo"
mkdir "$DOTFILES_HOME"
refuse "non-repository"
