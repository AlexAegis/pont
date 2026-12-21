#!/bin/sh
set -e
# shellcheck disable=SC1091
. ./test/env.sh

module="$PONT_MODULES_HOME/dscl_home_mod"
out="$PONT_TARGET/dscl_home"
no_getent="$out/bin-no-getent"
no_lookup="$out/bin-no-lookup"
both_fail_getent="$out/bin-both-fail-getent"
both_ok_getent="$out/bin-both-ok-getent"
bad_getent="$out/bin-bad-getent"

cleanup() {
	rm -rf "$module" "$out"
}
trap 'trap "" HUP INT TERM; cleanup' EXIT
trap 'trap "" HUP INT TERM; exit 1' HUP INT TERM
cleanup
mkdir -p "$module" "$no_getent" "$no_lookup" "$both_fail_getent" \
	"$both_ok_getent" "$bad_getent"

link_tools() {
	dest=$1
	for tool in sh bash dash awk gawk sed cut grep tr sha1sum shasum tar \
		mktemp mkdir rm cp chmod basename dirname readlink stow id env find \
		sort uniq cat wc dd uname ldd kcov; do
		if tool_path=$(command -v "$tool" 2>/dev/null); then
			case $tool_path in
				/*) ln -sf "$tool_path" "$dest/$tool" ;;
			esac
		fi
	done
	for test_bin in /usr/bin/test /bin/test; do
		if [ -x "$test_bin" ]; then
			ln -sf "$test_bin" "$dest/test"
			break
		fi
	done
}

for dir in "$no_getent" "$no_lookup" "$both_fail_getent" \
	"$both_ok_getent" "$bad_getent"; do
	link_tools "$dir"
done

cat >"$no_getent/dscl" <<EOF
#!/bin/sh
printf '%s\n' "\$*" >>"$out/dscl-calls"
if [ "\$1" != "." ] || [ "\$2" != "-read" ] || [ "\$4" != "NFSHomeDirectory" ]; then
	exit 2
fi
case \$3 in
	/Users/alice)
		printf 'NFSHomeDirectory: /Users/alice\n'
		;;
	/Users/single_spaced)
		printf 'NFSHomeDirectory: /Volumes/User HD/single\n'
		;;
	/Users/spaced)
		printf 'NFSHomeDirectory:\n /Volumes/User HD/spaced\n'
		;;
	/Users/spaced_trailing)
		printf 'NFSHomeDirectory: \n /Volumes/User HD/spaced trailing\n'
		;;
	/Users/colon)
		printf 'NFSHomeDirectory: /Volumes/Data:1/colon\n'
		;;
	/Users/relative)
		printf 'NFSHomeDirectory: relative/home\n'
		;;
	/Users/unindented)
		printf 'NFSHomeDirectory:\nOtherKey: /Users/wrong\n'
		;;
	/Users/no_such_key_zero)
		printf 'No such key: NFSHomeDirectory\n'
		exit 0
		;;
	/Users/wrong_header)
		printf '/Users/wrong\n'
		exit 0
		;;
	/Users/multi_value)
		printf 'NFSHomeDirectory:\n /Users/first\n /Users/second\n'
		;;
	/Users/extra_line)
		printf 'NFSHomeDirectory: /Users/first\nOtherKey: /Users/second\n'
		;;
	*)
		printf 'No such key: NFSHomeDirectory\n' >&2
		exit 1
		;;
esac
EOF
chmod +x "$no_getent/dscl"
cp "$no_getent/dscl" "$both_fail_getent/dscl"
cp "$no_getent/dscl" "$both_ok_getent/dscl"

cat >"$both_fail_getent/getent" <<'EOF'
#!/bin/sh
exit 2
EOF
chmod +x "$both_fail_getent/getent"

cat >"$both_ok_getent/getent" <<'EOF'
#!/bin/sh
printf 'alice:x:1000:1000::/home/getent-alice:/bin/sh\n'
EOF
chmod +x "$both_ok_getent/getent"

cat >"$bad_getent/getent" <<EOF
#!/bin/sh
printf '%s\n' "\$*" >>"$out/getent-calls"
case \$2 in
	empty_field)
		printf 'empty_field:x:1000:1000:::/bin/sh\n'
		;;
	rel_field)
		printf 'rel_field:x:1000:1000::rel/home:/bin/sh\n'
		;;
	multi_line)
		printf 'multi_line:x:1000:1000::/home/first:/bin/sh\n'
		printf 'multi_line:x:1000:1000::/home/second:/bin/sh\n'
		;;
	*)
		exit 2
		;;
esac
EOF
chmod +x "$bad_getent/getent"

cat >"$no_getent/sudo" <<'EOF'
#!/bin/sh
if [ "$1" = --version ]; then
	printf 'Sudo version 1.9.17\n'
	exit 0
fi
while [ "$#" -gt 0 ]; do
	case $1 in
		-u) shift 2 ;;
		-*) shift ;;
		*) break ;;
	esac
done
SUDO_USER=root SUDO_UID=0 SUDO_GID=0 exec "$@"
EOF
chmod +x "$no_getent/sudo"
cp "$no_getent/sudo" "$both_fail_getent/sudo"
cp "$no_getent/sudo" "$both_ok_getent/sudo"

cat >"$module/1.user.sh" <<'EOF'
#!/bin/sh
printf '%s\n%s\n%s\n%s\n' "$HOME" "$PONT_TARGET" "$XDG_CONFIG_HOME" \
	"${pont_lib_location:-unset}" >"$TEST_HOME_OUT/vars"
EOF
chmod +x "$module/1.user.sh"

run_case() {
	rm -f "$out/vars"
	# shellcheck disable=SC2086 # COVERAGE expands to kcov command and flags
	env -u PONT_TARGET -u XDG_CONFIG_HOME -u XDG_CACHE_HOME -u XDG_DATA_HOME \
		-u XDG_STATE_HOME -u XDG_RUNTIME_DIR -u XDG_BIN_HOME -u SUDO_USER \
		TEST_HOME_OUT="$out" PONT_HASH_HOME="$out/hashes" "$@" \
		$COVERAGE ./pont.sh -q -fx dscl_home_mod
}

assert_resolved_home() {
	label=$1
	want_home=$2
	want_step_home=$3
	got=$(cat "$out/vars")
	want="$want_step_home
$want_home
$want_home/.config
unset"
	[ "$got" = "$want" ] || fail "$label mismatch:
got:
$got
want:
$want"
}

assert_sudo_home_fails() {
	label=$1
	bad_val=$2
	flag=$3
	shift 3
	rm -f "$out/err"
	status=0
	# shellcheck disable=SC2086 # COVERAGE expands to kcov command and flags
	env -u SUDO_USER HOME="$out/root-home" SUDO_USER="$bad_val" USER=root \
		"$@" $COVERAGE ./pont.sh "$flag" >/dev/null 2>"$out/err" || status=$?
	[ "$status" -eq 1 ] ||
		fail "$label expected exit 1, got $status: $(cat "$out/err")"
	grep -qF "Failed to resolve home directory for SUDO_USER: " "$out/err" ||
		fail "$label missing SUDO_USER error: $(cat "$out/err")"
}

PATH="$no_getent" command -v getent >/dev/null 2>&1 &&
	fail "Test PATH unexpectedly contains getent"

run_case PATH="$no_getent" HOME="$out/root-home" SUDO_USER=alice USER=root \
	pont_lib_location=/tmp/inherited
assert_resolved_home "dscl single-line SUDO_USER" "/Users/alice" "/Users/alice"

run_case PATH="$no_getent" HOME="$out/root-home" SUDO_USER=single_spaced \
	USER=root
assert_resolved_home "dscl single-line spaced SUDO_USER" \
	"/Volumes/User HD/single" "/Volumes/User HD/single"

run_case PATH="$no_getent" HOME="$out/root-home" SUDO_USER=spaced USER=root
assert_resolved_home "dscl multiline spaced SUDO_USER" \
	"/Volumes/User HD/spaced" "/Volumes/User HD/spaced"

run_case PATH="$no_getent" HOME="$out/root-home" SUDO_USER=spaced_trailing \
	USER=root
assert_resolved_home "dscl multiline trailing-space SUDO_USER" \
	"/Volumes/User HD/spaced trailing" "/Volumes/User HD/spaced trailing"

run_case PATH="$no_getent" HOME="$out/root-home" SUDO_USER=colon USER=root
assert_resolved_home "dscl colon path SUDO_USER" \
	"/Volumes/Data:1/colon" "/Volumes/Data:1/colon"

run_case PATH="$both_fail_getent" HOME="$out/root-home" SUDO_USER=alice \
	USER=root
assert_resolved_home "failing getent falls through to dscl" \
	"/Users/alice" "/Users/alice"

run_case PATH="$both_ok_getent" HOME="$out/root-home" SUDO_USER=alice USER=root
assert_resolved_home "working getent takes precedence over dscl" \
	"/home/getent-alice" "/home/getent-alice"

run_case PATH="$no_getent" HOME="$out/fallback-home" USER=alice
assert_resolved_home "dscl non-sudo USER" "/Users/alice" "$out/fallback-home"

run_case PATH="$no_getent" HOME="$out/fallback-home" USER=missing
assert_resolved_home "dscl non-sudo missing user fallback" \
	"$out/fallback-home" "$out/fallback-home"

run_case PATH="$no_lookup" HOME="$out/mingw-home" USER=alice
assert_resolved_home "no-lookup fallback" "$out/mingw-home" "$out/mingw-home"

rm -f "$out/vars"
# shellcheck disable=SC2086 # COVERAGE expands to kcov command and flags
env -u PONT_TARGET -u XDG_CONFIG_HOME -u XDG_CACHE_HOME -u XDG_DATA_HOME \
	-u XDG_STATE_HOME -u XDG_RUNTIME_DIR -u XDG_BIN_HOME -u SUDO_USER -u USER \
	TEST_HOME_OUT="$out" PONT_HASH_HOME="$out/hashes" HOME="$out/unset-user" \
	$COVERAGE ./pont.sh -q -fx dscl_home_mod
assert_resolved_home "getent unset USER fallback" \
	"$out/unset-user" "$out/unset-user"

for bad_user in missing relative unindented no_such_key_zero wrong_header \
	multi_value extra_line; do
	assert_sudo_home_fails "dscl $bad_user" "$bad_user" -E PATH="$no_getent"
done

for early_flag in --help --version; do
	assert_sudo_home_fails "dscl $early_flag" missing "$early_flag" \
		PATH="$no_getent"
done

nl_user=$(printf 'alice\nbob')
rm -f "$out/dscl-calls"
for bad_name in '../evil' 'a/b' '.' '..' '-flag' "$nl_user"; do
	assert_sudo_home_fails "dscl invalid name" "$bad_name" -E PATH="$no_getent"
done
[ ! -e "$out/dscl-calls" ] ||
	fail "dscl was invoked for invalid SUDO_USER: $(cat "$out/dscl-calls")"

assert_sudo_home_fails "no-lookup SUDO_USER" alice -E PATH="$no_lookup"

for bad_user in empty_field rel_field multi_line missing; do
	assert_sudo_home_fails "getent $bad_user" "$bad_user" -E PATH="$bad_getent"
done

rm -f "$out/getent-calls"
for bad_name in '-flag' 'a:b' "$nl_user"; do
	assert_sudo_home_fails "getent invalid name" "$bad_name" -E PATH="$bad_getent"
done
[ ! -e "$out/getent-calls" ] ||
	fail "getent was invoked for invalid SUDO_USER: $(cat "$out/getent-calls")"

mkdir -p "$out/with-lib/lib" "$out/sibling-bin" "$out/chain/dots/modules/pont" \
	"$out/chain/bin" "$out/rel/real/sub" "$out/rel/pont/lib"
ln -sf "$PWD/pont.sh" "$out/with-lib/pont.sh"
ln -sf "$out/nonexistent/pont.sh" "$out/sibling-bin/pont"
ln -sf "$PWD/pont.sh" "$out/sibling-bin/pont.sh"
ln -sf "$PWD/pont.sh" "$out/sibling-bin/my-pont"
ln -sf "$PWD/pont.sh" "$out/chain/dots/modules/pont/pont.sh"
ln -sf "../dots/modules/pont/pont.sh" "$out/chain/bin/pont"
ln -sf "$PWD" "$out/rel/real/pont"
ln -sf "../pont/pont.sh" "$out/rel/real/sub/pont.sh"
ln -sf "real/sub" "$out/rel/linkdir"

for script_path in "$out/with-lib/pont.sh" "$out/sibling-bin/pont.sh" \
	"$out/sibling-bin/my-pont" "$out/chain/bin/pont" "$out/rel/linkdir/pont.sh"; do
	rm -f "$out/vars"
	env -u PONT_TARGET -u XDG_CONFIG_HOME -u XDG_CACHE_HOME -u XDG_DATA_HOME \
		-u XDG_STATE_HOME -u XDG_RUNTIME_DIR -u XDG_BIN_HOME \
		TEST_HOME_OUT="$out" PONT_HASH_HOME="$out/hashes" PATH="$no_getent" \
		HOME="$out/root-home" SUDO_USER=alice USER=root \
		"$script_path" -q -X -fx dscl_home_mod
	assert_resolved_home "symlink invocation $script_path" \
		"/Users/alice" "/Users/alice"
done

for shell_bin in dash bash; do
	command -v "$shell_bin" >/dev/null 2>&1 || continue
	PATH="$no_getent" HOME="$out/root-home" SUDO_USER=alice USER=root \
		"$shell_bin" "$out/rel/linkdir/pont.sh" -E >/dev/null ||
		fail "relative symlink under symlinked dir failed in $shell_bin"
done

mkdir -p "$out/phys/real/sub" "$out/phys/lib" "$out/phys/cdpath/way" \
	"$out/cdtest/dots/modules/pont" "$out/cdtest/dots/modules/cd_mod" \
	"$out/cdtest/alt/dots/modules/pont" "$out/cdtest/alt/dots/modules/wrong_mod"
printf 'pont_get_home() { : >"%s/phys/decoy-ran"; printf "/decoy\\n"; }\n' \
	"$out" >"$out/phys/lib/home.sh"
ln -sf "$PWD/pont.sh" "$out/phys/real/start"
ln -sf "real/sub" "$out/phys/way"
ln -sf "$PWD/pont.sh" "$out/cdtest/dots/modules/pont/pont.sh"
ln -sf "$PWD/pont.sh" "$out/cdtest/alt/dots/modules/pont/pont.sh"
for shell_bin in dash bash; do
	command -v "$shell_bin" >/dev/null 2>&1 || continue
	(
		cd "$out/phys"
		CDPATH="$out/phys/cdpath" "$shell_bin" "way/../start" --version >/dev/null
	) || fail "physical initial path resolution failed in $shell_bin"
	[ ! -e "$out/phys/decoy-ran" ] ||
		fail "decoy lib/home.sh ran under way/../start in $shell_bin"
	mods=$(
		cd "$out/cdtest"
		env -u DOTFILES_HOME -u PONT_MODULES_HOME -u PONT_PRESETS_HOME \
			-u PONT_TEMPLATE_HOME CDPATH="$out/cdtest/alt" \
			"$shell_bin" "dots/modules/pont/pont.sh" -A
	) || fail "CDPATH relative -A failed in $shell_bin"
	[ "$mods" = "cd_mod
pont" ] || fail "CDPATH relative -A listed wrong modules in $shell_bin: $mods"
done

nl_dir="$out/nltest/ordinary
"
mkdir -p "$nl_dir" "$out/nltest/ordinary/lib" "$out/nltest/target/lib"
printf 'pont_get_home() { : >"%s/nltest/decoy-ran"; printf "/decoy\\n"; }\n' \
	"$out" >"$out/nltest/ordinary/lib/home.sh"
cp "$out/nltest/ordinary/lib/home.sh" "$out/nltest/target/lib/home.sh"
ln -sf "$PWD/pont.sh" "$nl_dir/pont.sh"
ln -sf "pont.sh" "$nl_dir/start"
cp "$PWD/pont.sh" "$nl_dir/real-pont.sh"
ln -sf "$PWD/lib" "$nl_dir/lib"
ln -sf "ordinary
" "$out/nltest/alias"
ln -sf "$PWD/pont.sh" "$out/nltest/target/pont.sh
"
ln -sf "target/pont.sh
" "$out/nltest/link-nl"
for nl_entry in "$out/nltest/alias/start" "$out/nltest/link-nl" \
	"$nl_dir/real-pont.sh"; do
	"$nl_entry" --version >/dev/null ||
		fail "trailing-newline symlink resolution failed for $nl_entry"
	[ ! -e "$out/nltest/decoy-ran" ] ||
		fail "decoy lib/home.sh ran for trailing-newline symlink $nl_entry"
done

mkdir -p "$out/bad-rl/bin" "$out/bad-rl/lib" "$out/hop-rl/bin" "$out/hop-rl/lib"
printf '#!/bin/sh\nexit 1\n' >"$out/bad-rl/bin/readlink"
cat >"$out/hop-rl/bin/readlink" <<'EOF'
#!/bin/sh
printf '%s\n' "$1"
EOF
chmod +x "$out/bad-rl/bin/readlink" "$out/hop-rl/bin/readlink"
printf 'pont_get_home() { : >"%s/bad-rl/decoy-ran"; printf "/decoy\\n"; }\n' \
	"$out" >"$out/bad-rl/lib/home.sh"
printf 'pont_get_home() { : >"%s/hop-rl/decoy-ran"; printf "/decoy\\n"; }\n' \
	"$out" >"$out/hop-rl/lib/home.sh"
ln -sf "$PWD/pont.sh" "$out/bad-rl/pont.sh"
ln -sf "$PWD/pont.sh" "$out/hop-rl/pont.sh"
for rl_dir in "$out/bad-rl" "$out/hop-rl"; do
	status=0
	PATH="$rl_dir/bin:$PATH" "$rl_dir/pont.sh" --version \
		>/dev/null 2>&1 || status=$?
	[ "$status" -eq 1 ] || fail "$rl_dir expected exit 1, got $status"
	[ ! -e "$rl_dir/decoy-ran" ] || fail "decoy lib/home.sh ran in $rl_dir"
done

printf '[protocol "file"]\n\tallow = always\n' >"$out/gitconfig"
export GIT_CONFIG_GLOBAL="$out/gitconfig" GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=pont GIT_AUTHOR_EMAIL=pont@localhost
export GIT_COMMITTER_NAME=pont GIT_COMMITTER_EMAIL=pont@localhost
git init -q --initial-branch=master "$out/sub-origin"
printf 's1\n' >"$out/sub-origin/f"
git -C "$out/sub-origin" add f
git -C "$out/sub-origin" commit -q -m s1
git init -q --initial-branch=master "$out/super-origin"
git -C "$out/super-origin" submodule -q add -b master \
	"$out/sub-origin" modules/sub
git -C "$out/super-origin" commit -q -m init
git clone -q "$out/super-origin" "$out/dots"
printf 's2\n' >"$out/sub-origin/f"
git -C "$out/sub-origin" add f
git -C "$out/sub-origin" commit -q -m s2
DOTFILES_HOME="$out/dots" PONT_MODULES_HOME="$out/dots/modules" \
	"$out/with-lib/pont.sh" -q -p >/dev/null 2>&1 ||
	fail "symlinked pont.sh -p failed to load nested lib/submodules.sh"
[ "$(cat "$out/dots/modules/sub/f")" = s2 ] ||
	fail "symlinked pont.sh -p did not update submodule"
src_out=$(DOTFILES_HOME="$out/dots" PONT_MODULES_HOME="$out/dots/modules" \
	"$out/with-lib/pont.sh" -q --list-sources) ||
	fail "symlinked pont.sh --list-sources failed"
rev=$(git -C "$out/sub-origin" rev-parse HEAD)
printf '%s\n' "$src_out" |
	grep -qF "$(printf 'modules/sub\t%s\tmaster\t%s\tsub\tno' "$out/sub-origin" "$rev")" ||
	fail "symlinked pont.sh --list-sources unexpected output: $src_out"
