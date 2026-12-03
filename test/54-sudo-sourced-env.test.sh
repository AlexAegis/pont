#!/bin/sh
set -e
# shellcheck disable=SC1091
. ./test/env.sh

mod="$PONT_MODULES_HOME/sudo_env_mod"
bad="$PONT_MODULES_HOME/sudo_env_bad"
unreadable="$PONT_MODULES_HOME/sudo_env_unreadable"
inject="$PONT_MODULES_HOME/sudo_env_inject"
after="$PONT_MODULES_HOME/sudo_env_after"
out="$PONT_TARGET/sudo_env_out"
stubs="$PONT_TARGET/sudo_env_stubs"

cleanup() {
	[ ! -e "$unreadable/e.user.sh" ] || chmod 644 "$unreadable/e.user.sh"
	rm -rf "$mod" "$bad" "$unreadable" "$inject" "$after"
}
trap cleanup EXIT
trap 'trap "" HUP INT TERM; exit 1' HUP INT TERM
cleanup

mkdir -p "$mod/CUSTOM_TARGET.sudo_env_mod" "$bad" "$unreadable" "$inject" \
	"$after" "$out" "$stubs"
printf 'payload\n' >"$mod/CUSTOM_TARGET.sudo_env_mod/linked_file"

cat >"$mod/e.user.sh" <<'EOF'
CUSTOM_TARGET="$PONT_TARGET/sudo_env_out/custom_stow"
SPECIAL_VAL='a b'\''c $HOME \n \
line2'
EMPTY_VAL=""
unset DROPPED_VAR
read -r part_a part_b <<'INNER'
alpha beta
INNER
printf '%s|%s\n' "$part_a" "$part_b" >"$PONT_TARGET/sudo_env_out/env_read"
set -- polluted1 polluted2
shift
IFS=:
cd /
set -e
set -C
EOF

cat >"$mod/e2.user.sh" <<'EOF'
read -r x y <<'INNER'
one two
INNER
printf '%s|%s|%s|%s\n' "$PWD" "$#" "$x:$y" "$CUSTOM_TARGET" \
	>"$PONT_TARGET/sudo_env_out/e2_ok"
EOF

cat >"$mod/i.user.sh" <<'EOF'
INIT_EXPORTED="from init '$HOME'"
printf '%s|%s\n' "$PWD" "$#" >"$PONT_TARGET/sudo_env_out/init_ok"
EOF

chmod 644 "$mod/e.user.sh" "$mod/e2.user.sh" "$mod/i.user.sh"

cat >"$mod/1.user.sh" <<'EOF'
#!/bin/sh
printf '%s\n' "$CUSTOM_TARGET" >"$PONT_TARGET/sudo_env_out/step_custom"
printf '%s\n' "$INIT_EXPORTED" >"$PONT_TARGET/sudo_env_out/step_init"
printf '%s' "$SPECIAL_VAL" >"$PONT_TARGET/sudo_env_out/step_special"
printf '%s:%s\n' "${EMPTY_VAL+set}" "$EMPTY_VAL" >"$PONT_TARGET/sudo_env_out/step_empty"
printf '%s\n' "${DROPPED_VAR+set}" >"$PONT_TARGET/sudo_env_out/step_dropped"
printf '%s\n' "$PWD" >"$PONT_TARGET/sudo_env_out/step_pwd"
EOF
chmod +x "$mod/1.user.sh"

printf 'true\n' >"$unreadable/e.user.sh"
chmod 000 "$unreadable/e.user.sh"

cat >"$inject/e.user.sh" <<'EOF'
LD_PRELOAD=/tmp/evil.so
HASH_COMMAND=false
awk_diff_environ=bogus
SHELLOPTS=bogus
PONT_MODULES_HOME=/tmp/evil_modules
PONT_ROOT_FLAG=1
PONT_HASH_HOME=/tmp/evil_hash
SUDO_ASKPASS=/tmp/evil_askpass
DYLD_INSERT_LIBRARIES=/tmp/evil.dylib
GLIBC_TUNABLES=glibc.malloc.check=1
TAR_OPTIONS='--checkpoint=1 --checkpoint-action=exec=false'
TAPE="$PONT_TARGET/sudo_env_out/tape_pwn"
GAWK_PERSIST_FILE=/nonexistent/pont-evil.pma
TZDIR=/tmp/evil_tz
MODULE_PATH=/tmp/evil_zmod
RESOLV_HOST_CONF=/tmp/evil_host_conf
GREP_OPTIONS=--version
POSIXLY_CORRECT=1
LC_ALL=/../evil
TZ=../../etc/passwd
C_RED=hijack
ALLOWED_SIBLING=kept
set -e
EOF
chmod 644 "$inject/e.user.sh"
cat >"$inject/0.root.sh" <<'EOF'
#!/bin/sh
: >"$PONT_TARGET/sudo_env_out/inject_root_ran"
EOF
chmod +x "$inject/0.root.sh"
cat >"$inject/1.user.sh" <<'EOF'
#!/bin/sh
printf '%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s\n' \
	"${LD_PRELOAD-}" "${ALLOWED_SIBLING-}" "${PONT_MODULES_HOME-}" \
	"${SUDO_ASKPASS-}" "${DYLD_INSERT_LIBRARIES-}" "${GLIBC_TUNABLES-}" \
	"${TAR_OPTIONS-}" "${TAPE-}" "${GAWK_PERSIST_FILE-}" "${TZDIR-}" \
	"${MODULE_PATH-}" "${RESOLV_HOST_CONF-}" "${GREP_OPTIONS-}" \
	"${POSIXLY_CORRECT-}" "${LC_ALL-}" "${TZ-}" \
	>"$PONT_TARGET/sudo_env_out/inject_check"
EOF
chmod +x "$inject/1.user.sh"

cat >"$after/1.user.sh" <<'EOF'
#!/bin/sh
printf '%s|%s\n' "${KEPT_PARENT_VAR-}" "${SECRET_TOKEN-}" \
	>"$PONT_TARGET/sudo_env_out/after_kept"
: >"$PONT_TARGET/sudo_env_out/after_ran"
EOF
chmod +x "$after/1.user.sh"

expected_special="$out/expected_special"
# shellcheck disable=SC2016
printf '%s' 'a b'\''c $HOME \n \
line2' >"$expected_special"

assert_run() {
	mode=$1
	expected_home=$2
	[ -L "$out/custom_stow/linked_file" ] ||
		fail "$mode: CUSTOM_TARGET.sudo_env_mod did not stow"
	[ "$(cat "$out/env_read")" = "alpha|beta" ] ||
		fail "$mode: read -r did not split on spaces: $(cat "$out/env_read")"
	[ "$(cat "$out/e2_ok")" = "$mod|0|one:two|$out/custom_stow" ] ||
		fail "$mode: e2.user.sh state corrupted: $(cat "$out/e2_ok")"
	[ "$(cat "$out/init_ok")" = "$mod|0" ] ||
		fail "$mode: i.user.sh state corrupted: $(cat "$out/init_ok")"
	[ "$(cat "$out/step_custom")" = "$out/custom_stow" ] ||
		fail "$mode: 1.user.sh missed CUSTOM_TARGET"
	[ "$(cat "$out/step_init")" = "from init '$expected_home'" ] ||
		fail "$mode: 1.user.sh saw INIT_EXPORTED=$(cat "$out/step_init")"
	cmp -s "$expected_special" "$out/step_special" ||
		fail "$mode: SPECIAL_VAL corrupted: $(cat "$out/step_special")"
	[ "$(cat "$out/step_empty")" = "set:" ] ||
		fail "$mode: EMPTY_VAL not preserved: $(cat "$out/step_empty")"
	[ "$(cat "$out/step_dropped")" = "" ] ||
		fail "$mode: DROPPED_VAR was not unset: $(cat "$out/step_dropped")"
	[ "$(cat "$out/step_pwd")" = "$mod" ] ||
		fail "$mode: 1.user.sh PWD was $(cat "$out/step_pwd")"
	[ -e "$mod/.tarhash" ] || fail "$mode: module got no hash"
}

DROPPED_VAR=old $COVERAGE ./pont.sh -q -fx sudo_env_mod
assert_run "non-sudo" "$HOME"

assert_bad_isolated() {
	label=$1
	body=$2
	printf '%s\n' "$body" >"$bad/e.user.sh"
	chmod 644 "$bad/e.user.sh"
	rm -f "$out/after_ran" "$out/after_kept" "$bad/.tarhash" "$after/.tarhash"
	status=0
	KEPT_PARENT_VAR=intact $COVERAGE ./pont.sh -q -fx sudo_env_bad \
		sudo_env_after 2>/dev/null || status=$?
	[ "$status" != 0 ] || fail "non-sudo ($label): exited 0"
	[ ! -e "$bad/.tarhash" ] || fail "non-sudo ($label): bad module got hash"
	[ -e "$out/after_ran" ] && [ -e "$after/.tarhash" ] ||
		fail "non-sudo ($label): aborted pont before next module"
	[ "$(cat "$out/after_kept")" = "intact|" ] ||
		fail "non-sudo ($label): parent env lost or secret leaked: $(cat "$out/after_kept")"
}

assert_bad_isolated "syntax error" "if true"
assert_bad_isolated "set -e false" "set -e
false"
# shellcheck disable=SC2016
assert_bad_isolated "set -u unset" 'set -u
printf "%s\n" "$PONT_TEST_UNSET_VAR"'
assert_bad_isolated "shift empty" "shift"
assert_bad_isolated "exit 0" "exit 0"
assert_bad_isolated "readonly helper overwrite" "__pont_ssu_awk=false"

printf 'SECRET_TOKEN=topsecret\n' >"$out/secret.env"
# shellcheck disable=SC2016
assert_bad_isolated "symlink after disclosure" \
	'ln -sf "$PONT_TARGET/sudo_env_out/secret.env" "$__pont_ssu_after"
exit 0'

if [ "$(id -u)" != 0 ]; then
	rm -f "$out/after_ran" "$after/.tarhash"
	status=0
	$COVERAGE ./pont.sh -q -fx sudo_env_unreadable sudo_env_after 2>/dev/null ||
		status=$?
	[ "$status" != 0 ] || fail "non-sudo: unreadable e.user.sh exited 0"
	[ ! -e "$unreadable/.tarhash" ] || fail "non-sudo: unreadable module got hash"
	[ -e "$out/after_ran" ] && [ -e "$after/.tarhash" ] ||
		fail "non-sudo: unreadable e.user.sh aborted pont"
fi

awk_dump_prog=$(awk "
	/^awk_dump_environ='/ { p = 1; next }
	p && /^}'$/ { print \"}\"; exit }
	p { print }
" ./pont.sh)
[ -n "$awk_dump_prog" ] || fail "could not extract awk_dump_environ from pont.sh"
if env "$(printf 'BAD\nFORGED_VAR=pwned=1')" LC_ALL=C awk "$awk_dump_prog" |
	grep -q '^FORGED_VAR='; then
	fail "awk_dump_environ emitted newline-injected variable name"
fi

awk_diff_prog=$(awk "
	/^awk_diff_environ='/ { p = 1; next }
	p && /^}'$/ { print \"}\"; exit }
	p { print }
" ./pont.sh)
[ -n "$awk_diff_prog" ] || fail "could not extract awk_diff_environ from pont.sh"
if [ -n "$(printf 'A=1\n=\nA=1\nGAWK_PERSIST_FILE=x\nLD_PRELOAD=x\nPOSIXLY_CORRECT=1\n=\n' |
	LC_ALL=C awk -v is_sudo=1 "$awk_diff_prog")" ]; then
	fail "awk_diff_environ leaked GAWK_PERSIST_FILE, LD_PRELOAD or POSIXLY_CORRECT"
fi

rm -f "$out/inject_check" "$out/inject_root_ran" "$out/tape_pwn" \
	"$inject/.tarhash" "$after/.tarhash"
LC_ALL=C TZ=UTC ./pont.sh -q -x -R sudo_env_inject sudo_env_after
[ ! -e "$out/inject_root_ran" ] ||
	fail "PONT_ROOT_FLAG injection bypassed -R"
[ ! -e "$out/tape_pwn" ] ||
	fail "TAPE injection redirected tar output"
[ "$(cat "$out/inject_check")" = "|kept|$PONT_MODULES_HOME||||||||||||C|UTC" ] ||
	fail "env filter leaked or dropped vars: $(cat "$out/inject_check")"
[ -e "$inject/.tarhash" ] && [ -e "$after/.tarhash" ] ||
	fail "HASH_COMMAND, TAR_OPTIONS, GAWK_PERSIST_FILE or awk_diff_environ corrupted"
empty_hash=$(printf '' | sha1sum 2>/dev/null || printf '' | shasum)
[ "$(cat "$after/.tarhash")" != "$empty_hash" ] ||
	fail "TAPE injection produced empty tar hash"

rm -f "$out/tape_pwn" "$after/.tarhash"
TAPE="$out/tape_pwn" ./pont.sh -q -x sudo_env_after
[ ! -e "$out/tape_pwn" ] && [ "$(cat "$after/.tarhash")" != "$empty_hash" ] ||
	fail "caller TAPE redirected tar in do_hash"

printf 'LC_ALL=C.UTF-8\n' >"$bad/e.user.sh"
cat >"$bad/1.user.sh" <<'EOF'
#!/bin/sh
printf '%s:%s\n' "${LC_ALL+set}" "${LC_ALL-}" >"$PONT_TARGET/sudo_env_out/lc_val"
printf '%s\n' "${PATH-}" >"$PONT_TARGET/sudo_env_out/path_val"
EOF
chmod +x "$bad/1.user.sh"
rm -f "$out/lc_val" "$bad/.tarhash"
env -u LC_ALL ./pont.sh -q -fx sudo_env_bad
[ "$(cat "$out/lc_val")" = "set:C.UTF-8" ] ||
	fail "LC_ALL set did not propagate: $(cat "$out/lc_val")"
printf 'unset LC_ALL\n' >"$bad/e.user.sh"
rm -f "$out/lc_val" "$bad/.tarhash"
LC_ALL=C ./pont.sh -q -fx sudo_env_bad
[ "$(cat "$out/lc_val")" = ":" ] ||
	fail "LC_ALL unset did not propagate: $(cat "$out/lc_val")"
# shellcheck disable=SC2016
printf 'PATH="$PATH:/custom/pont/bin"\n' >"$bad/e.user.sh"
rm -f "$out/path_val" "$bad/.tarhash"
./pont.sh -q -fx sudo_env_bad
case "$(cat "$out/path_val")" in
	*:/custom/pont/bin) ;;
	*) fail "non-sudo PATH append did not propagate: $(cat "$out/path_val")" ;;
esac
printf 'unset PATH\n' >"$bad/e.user.sh"
rm -f "$out/path_val" "$bad/.tarhash"
./pont.sh -q -fx sudo_env_bad
[ -n "$(cat "$out/path_val")" ] ||
	fail "non-sudo unset PATH cleared parent PATH"
printf 'PATH=""\n' >"$bad/e.user.sh"
rm -f "$out/path_val" "$bad/.tarhash"
./pont.sh -q -fx sudo_env_bad
[ -n "$(cat "$out/path_val")" ] ||
	fail "non-sudo empty PATH cleared parent PATH"
rm -f "$bad/1.user.sh"

if command -v bash >/dev/null; then
	rm -f "$out/inject_check" "$out/inject_root_ran" "$inject/.tarhash"
	bash -c 'export SHELLOPTS; LC_ALL=C TZ=UTC bash ./pont.sh -q -fx -R sudo_env_inject'
	[ "$(cat "$out/inject_check")" = "|kept|$PONT_MODULES_HOME||||||||||||C|UTC" ] ||
		fail "bash SHELLOPTS broke eval or dropped sibling: $(cat "$out/inject_check")"
	[ -e "$inject/.tarhash" ] || fail "bash SHELLOPTS run got no hash"
fi

cat >"$mod/2.root.sh" <<'EOF'
#!/bin/sh
printf '%s\n' "$HOME" >"$PONT_TARGET/sudo_env_out/root_home"
printf '%s\n' "$CUSTOM_TARGET" >"$PONT_TARGET/sudo_env_out/root_custom"
EOF
chmod +x "$mod/2.root.sh"

cat >"$stubs/sudo" <<'EOF'
#!/bin/sh
if [ "$1" = --version ]; then
	echo 'Sudo version 1.9.17'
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
chmod +x "$stubs/sudo"

user=$(id -un)
uid=$(id -u)
gid=$(id -g)
user_home=$(getent passwd "$user" | cut -d: -f6)

rm -rf "$out/custom_stow" "$out/env_read" "$out/e2_ok" "$out/init_ok" \
	"$out/step_custom" "$out/step_init" "$out/step_special" \
	"$out/step_empty" "$out/step_dropped" "$out/step_pwd" \
	"$out/root_home" "$out/root_custom" "$mod/.tarhash"

PATH="$stubs:$PATH" HOME="$out/root-home" SUDO_USER="$user" \
	SUDO_UID="$uid" SUDO_GID="$gid" DROPPED_VAR=old \
	$COVERAGE ./pont.sh -q -fx sudo_env_mod
assert_run "stub-sudo" "$user_home"
[ "$(cat "$out/root_home")" = "$out/root-home" ] ||
	fail "stub-sudo: root HOME overwritten: $(cat "$out/root_home")"
[ "$(cat "$out/root_custom")" = "$out/custom_stow" ] ||
	fail "stub-sudo: root script missed CUSTOM_TARGET"

if [ -w /tmp ]; then
	rm -rf "$out/custom_stow" "$out/env_read" "$out/e2_ok" "$out/init_ok" \
		"$out/step_custom" "$out/step_init" "$out/step_special" \
		"$out/step_empty" "$out/step_dropped" "$out/step_pwd" \
		"$out/root_home" "$out/root_custom" "$mod/.tarhash"
	PATH="$stubs:$PATH" TMPDIR=/nonexistent HOME="$out/root-home" \
		SUDO_USER="$user" SUDO_UID="$uid" SUDO_GID="$gid" \
		DROPPED_VAR=old $COVERAGE ./pont.sh -q -fx sudo_env_mod
	assert_run "stub-sudo-tmpdir" "$user_home"
fi

printf 'if true\n' >"$bad/e.user.sh"
rm -f "$out/after_ran" "$out/after_kept" "$after/.tarhash"
status=0
PATH="$stubs:$PATH" HOME="$out/root-home" SUDO_USER="$user" SUDO_UID="$uid" \
	SUDO_GID="$gid" KEPT_PARENT_VAR=intact \
	$COVERAGE ./pont.sh -q -fx sudo_env_bad sudo_env_after \
	2>/dev/null || status=$?
[ "$status" != 0 ] || fail "stub-sudo: syntax error in e.user.sh exited 0"
[ ! -e "$bad/.tarhash" ] || fail "stub-sudo: bad module got hash"
[ -e "$out/after_ran" ] && [ -e "$after/.tarhash" ] ||
	fail "stub-sudo: syntax error aborted pont before next module"

cat >"$bad/e.user.sh" <<'EOF'
ln -sf "$PONT_TARGET/sudo_env_out/secret.env" "$__pont_ssu_after"
exit 0
EOF
rm -f "$out/after_ran" "$out/after_kept" "$bad/.tarhash" "$after/.tarhash"
status=0
PATH="$stubs:$PATH" HOME="$out/root-home" SUDO_USER="$user" SUDO_UID="$uid" \
	SUDO_GID="$gid" KEPT_PARENT_VAR=intact \
	$COVERAGE ./pont.sh -q -fx sudo_env_bad sudo_env_after \
	2>/dev/null || status=$?
[ "$status" != 0 ] || fail "stub-sudo: symlink after disclosure exited 0"
[ ! -e "$bad/.tarhash" ] || fail "stub-sudo: symlink attack module got hash"
[ "$(cat "$out/after_kept")" = "intact|" ] ||
	fail "stub-sudo: symlink attack leaked secret: $(cat "$out/after_kept")"

cat >"$bad/e.user.sh" <<'EOF'
PATH="/tmp/evil_pont_bin:$PATH"
SHELL=/tmp/evil_sh
TAR_OPTIONS='--checkpoint=1 --checkpoint-action=exec=false'
ALLOWED_SUDO_VAR=ok
EOF
cat >"$bad/1.user.sh" <<'EOF'
#!/bin/sh
printf '%s|%s|%s|%s\n' "${PATH-}" "${SHELL-}" "${TAR_OPTIONS-}" "${ALLOWED_SUDO_VAR-}" \
	>"$PONT_TARGET/sudo_env_out/sudo_path_check"
EOF
chmod +x "$bad/1.user.sh"
rm -f "$out/sudo_path_check" "$bad/.tarhash"
PATH="$stubs:$PATH" SHELL=/bin/sh HOME="$out/root-home" SUDO_USER="$user" \
	SUDO_UID="$uid" SUDO_GID="$gid" $COVERAGE ./pont.sh -q -fx sudo_env_bad
[ -e "$bad/.tarhash" ] || fail "stub-sudo: blocked env run got no hash"
case "$(cat "$out/sudo_path_check")" in
	*"/tmp/evil_pont_bin"*) fail "stub-sudo: PATH injection leaked into root" ;;
	*"/tmp/evil_sh"*) fail "stub-sudo: SHELL injection leaked into root" ;;
	?*"|/bin/sh||ok") ;;
	*) fail "stub-sudo: env filter leaked or dropped sibling: $(cat "$out/sudo_path_check")" ;;
esac
rm -f "$bad/1.user.sh"

if [ "$CI" ] && sudo -n true 2>/dev/null; then
	rm -rf "$out/custom_stow" "$out/env_read" "$out/e2_ok" "$out/init_ok" \
		"$out/step_custom" "$out/step_init" "$out/step_special" \
		"$out/step_empty" "$out/step_dropped" "$out/step_pwd" \
		"$out/root_home" "$out/root_custom" "$mod/.tarhash"
	sudo -n --preserve-env="$test_variables" \
		env DROPPED_VAR=old ./pont.sh -q -fx sudo_env_mod
	assert_run "real-sudo" "$user_home"

	root_secret="$out/root-secret.env"
	sudo -n /bin/sh -c 'printf "SECRET_TOKEN=rootonly\n" >"$1" && chmod 600 "$1"' \
		sh "$root_secret"
	# shellcheck disable=SC2016
	printf 'ln -sf "%s" "$__pont_ssu_after"\nexit 0\n' "$root_secret" \
		>"$bad/e.user.sh"
	rm -f "$out/after_ran" "$out/after_kept" "$bad/.tarhash" "$after/.tarhash"
	status=0
	sudo -n --preserve-env="$test_variables" \
		env KEPT_PARENT_VAR=intact ./pont.sh -q -fx sudo_env_bad \
		sudo_env_after 2>/dev/null || status=$?
	sudo -n rm -f "$root_secret"
	[ "$status" != 0 ] || fail "real-sudo: root symlink disclosure exited 0"
	[ ! -e "$bad/.tarhash" ] || fail "real-sudo: symlink attack got hash"
	[ -e "$out/after_ran" ] && [ -e "$after/.tarhash" ] ||
		fail "real-sudo: symlink attack aborted pont before next module"
	[ "$(cat "$out/after_kept")" = "intact|" ] ||
		fail "real-sudo: root secret leaked: $(cat "$out/after_kept")"
fi
