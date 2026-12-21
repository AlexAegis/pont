#!/bin/sh
set -e
# shellcheck disable=SC1091
. ./test/env.sh

module="$PONT_MODULES_HOME/neg_stow_cond"
out="$PONT_TARGET/neg_stow_out"

cleanup() {
	rm -rf "$module" "$out" ./neg_sub_ran
}
trap 'trap "" HUP INT TERM; cleanup' EXIT
trap 'trap "" HUP INT TERM; exit 1' HUP INT TERM
cleanup
mkdir -p "$module" "$out"

make_pkg() {
	mkdir -p "$module/$1"
	printf '%s\n' "$2" >"$module/$1/$2"
}

# shellcheck disable=SC2016
make_pkg 'XDG_CONFIG_HOME.!$PONT_NEG_FLAG.neg_stow_cond' neg_xdg_file
# shellcheck disable=SC2016
make_pkg '.!$PONT_NEG_FLAG.neg_stow_cond' neg_root_file
# shellcheck disable=SC2016
make_pkg 'XDG_CONFIG_HOME.$PONT_NEG_FLAG.neg_stow_cond' pos_xdg_file
# shellcheck disable=SC2016
make_pkg 'XDG_CONFIG_HOME.!$PONT_INIT_EMPTY.neg_stow_cond' init_empty_file
# shellcheck disable=SC2016
make_pkg 'XDG_CONFIG_HOME.!$PONT_INIT_SET.neg_stow_cond' init_set_file
# shellcheck disable=SC2016
make_pkg 'XDG_CONFIG_HOME.!$PONT_ENV_EMPTY.neg_stow_cond' env_empty_file
# shellcheck disable=SC2016
make_pkg 'XDG_CONFIG_HOME.!$PONT_ENV_SET.neg_stow_cond' env_set_file
make_pkg 'XDG_CONFIG_HOME.sh.neg_stow_cond' cmd_ok_file
make_pkg 'XDG_CONFIG_HOME.!sh.neg_stow_cond' bang_cmd_file
make_pkg 'XDG_CONFIG_HOME.!pont_no_such_cmd.neg_stow_cond' bang_missing_cmd_file
# shellcheck disable=SC2016
make_pkg 'XDG_CONFIG_HOME.!$PONT_NL_VAR.neg_stow_cond' nl_neg_file
# shellcheck disable=SC2016
make_pkg 'XDG_CONFIG_HOME.$PONT_NL_VAR.neg_stow_cond' nl_pos_file
# shellcheck disable=SC2016
make_pkg 'XDG_CONFIG_HOME.!$IFS.neg_stow_cond' ifs_neg_file
# shellcheck disable=SC2016
make_pkg 'XDG_CONFIG_HOME.!$(touch${IFS}neg_sub_ran).neg_stow_cond' bad_sub_file
# shellcheck disable=SC2016
make_pkg 'XDG_CONFIG_HOME.!$1bad.neg_stow_cond' bad_digit_file
# shellcheck disable=SC2016
make_pkg 'XDG_CONFIG_HOME.!$.neg_stow_cond' bad_empty_file
# shellcheck disable=SC2016
make_pkg 'XDG_CONFIG_HOME.!$$PONT_NEG_FLAG.neg_stow_cond' bad_double_file
# shellcheck disable=SC2016
make_pkg 'XDG_CONFIG_HOME.$1bad.neg_stow_cond' bad_pos_file

cat >"$module/e.user.sh" <<'EOF'
#!/bin/sh
export PONT_ENV_EMPTY=
export PONT_ENV_SET=1
EOF

cat >"$module/init.user.sh" <<'EOF'
#!/bin/sh
export PONT_INIT_EMPTY=
export PONT_INIT_SET=1
EOF

assert_linked() {
	[ -L "$1" ] || fail "$2: expected symlink at $1"
}

assert_absent() {
	[ ! -e "$1" ] && [ ! -L "$1" ] || fail "$2: unexpected path at $1"
}

nl_val='
'

# shellcheck disable=SC2086 # COVERAGE expands to kcov command and flags
env -u PONT_NEG_FLAG PONT_INIT_EMPTY=1 PONT_ENV_EMPTY=1 PONT_NL_VAR="$nl_val" \
	$COVERAGE ./pont.sh -q -fx neg_stow_cond 2>"$out/err_unset"

assert_linked "$XDG_CONFIG_HOME/neg_xdg_file" "unset neg xdg"
assert_linked "$PONT_TARGET/neg_root_file" "unset neg root"
assert_absent "$XDG_CONFIG_HOME/pos_xdg_file" "unset pos xdg"
assert_linked "$XDG_CONFIG_HOME/init_empty_file" "init empty neg"
assert_absent "$XDG_CONFIG_HOME/init_set_file" "init set neg"
assert_linked "$XDG_CONFIG_HOME/env_empty_file" "env empty neg"
assert_absent "$XDG_CONFIG_HOME/env_set_file" "env set neg"
assert_linked "$XDG_CONFIG_HOME/cmd_ok_file" "command sh"
assert_absent "$XDG_CONFIG_HOME/bang_cmd_file" "command !sh"
assert_absent "$XDG_CONFIG_HOME/bang_missing_cmd_file" "command !missing"
assert_absent "$XDG_CONFIG_HOME/nl_neg_file" "newline neg"
assert_linked "$XDG_CONFIG_HOME/nl_pos_file" "newline pos"
assert_absent "$XDG_CONFIG_HOME/ifs_neg_file" "IFS neg"
assert_absent "$XDG_CONFIG_HOME/bad_sub_file" "invalid substitution"
assert_absent "$XDG_CONFIG_HOME/bad_digit_file" "invalid digit neg"
assert_absent "$XDG_CONFIG_HOME/bad_empty_file" "invalid empty neg"
assert_absent "$XDG_CONFIG_HOME/bad_double_file" "invalid double dollar neg"
assert_absent "$XDG_CONFIG_HOME/bad_pos_file" "invalid digit pos"
[ ! -e ./neg_sub_ran ] || fail "Negated condition segment executed a command"

# shellcheck disable=SC2016
for bad_pkg in \
	'XDG_CONFIG_HOME.!$(touch${IFS}neg_sub_ran).neg_stow_cond' \
	'XDG_CONFIG_HOME.!$1bad.neg_stow_cond' \
	'XDG_CONFIG_HOME.!$.neg_stow_cond' \
	'XDG_CONFIG_HOME.!$$PONT_NEG_FLAG.neg_stow_cond' \
	'XDG_CONFIG_HOME.$1bad.neg_stow_cond'; do
	grep -qF "Not a variable name in the condition of package $bad_pkg. Skipping." \
		"$out/err_unset" ||
		fail "Missing invalid-variable error for $bad_pkg:
$(cat "$out/err_unset")"
done
for cmd_pkg in \
	'XDG_CONFIG_HOME.!sh.neg_stow_cond' \
	'XDG_CONFIG_HOME.!pont_no_such_cmd.neg_stow_cond'; do
	! grep -qF "$cmd_pkg" "$out/err_unset" ||
		fail "$cmd_pkg command condition logged a variable-name error:
$(cat "$out/err_unset")"
done

# shellcheck disable=SC2086 # COVERAGE expands to kcov command and flags
env -u PONT_NEG_FLAG PONT_ENV_EMPTY=1 PONT_NL_VAR="$nl_val" \
	$COVERAGE ./pont.sh -q -r neg_stow_cond 2>/dev/null

assert_absent "$XDG_CONFIG_HOME/neg_xdg_file" "unstow unset neg xdg"
assert_absent "$PONT_TARGET/neg_root_file" "unstow unset neg root"
assert_absent "$XDG_CONFIG_HOME/init_empty_file" "unstow init empty neg"
assert_absent "$XDG_CONFIG_HOME/env_empty_file" "unstow env empty neg"
assert_absent "$XDG_CONFIG_HOME/cmd_ok_file" "unstow command sh"
assert_absent "$XDG_CONFIG_HOME/nl_pos_file" "unstow newline pos"

# shellcheck disable=SC2086 # COVERAGE expands to kcov command and flags
PONT_NEG_FLAG="" PONT_NL_VAR="$nl_val" \
	$COVERAGE ./pont.sh -q -fx neg_stow_cond 2>/dev/null

assert_linked "$XDG_CONFIG_HOME/neg_xdg_file" "empty neg xdg"
assert_linked "$PONT_TARGET/neg_root_file" "empty neg root"
assert_absent "$XDG_CONFIG_HOME/pos_xdg_file" "empty pos xdg"

# shellcheck disable=SC2086 # COVERAGE expands to kcov command and flags
PONT_NEG_FLAG=1 PONT_NL_VAR="$nl_val" \
	$COVERAGE ./pont.sh -q -r neg_stow_cond 2>/dev/null

assert_linked "$XDG_CONFIG_HOME/neg_xdg_file" "unstow skipped when set (xdg)"
assert_linked "$PONT_TARGET/neg_root_file" "unstow skipped when set (root)"

# shellcheck disable=SC2086 # COVERAGE expands to kcov command and flags
PONT_NEG_FLAG="" PONT_NL_VAR="$nl_val" \
	$COVERAGE ./pont.sh -q -r neg_stow_cond 2>/dev/null

assert_absent "$XDG_CONFIG_HOME/neg_xdg_file" "unstow empty neg xdg"
assert_absent "$PONT_TARGET/neg_root_file" "unstow empty neg root"

for set_val in 1 0; do
	# shellcheck disable=SC2086 # COVERAGE expands to kcov command and flags
	PONT_NEG_FLAG="$set_val" PONT_NL_VAR="$nl_val" \
		$COVERAGE ./pont.sh -q -fx neg_stow_cond 2>/dev/null
	assert_absent "$XDG_CONFIG_HOME/neg_xdg_file" "set=$set_val neg xdg"
	assert_absent "$PONT_TARGET/neg_root_file" "set=$set_val neg root"
	assert_linked "$XDG_CONFIG_HOME/pos_xdg_file" "set=$set_val pos xdg"

	# shellcheck disable=SC2086 # COVERAGE expands to kcov command and flags
	PONT_NEG_FLAG="$set_val" PONT_NL_VAR="$nl_val" \
		$COVERAGE ./pont.sh -q -r neg_stow_cond 2>/dev/null
	assert_absent "$XDG_CONFIG_HOME/pos_xdg_file" "unstow set=$set_val pos xdg"
done

mkdir -p "$out/symbin"
ln -sf "$PWD/pont.sh" "$out/symbin/pont.sh"
PONT_NEG_FLAG="" PONT_NL_VAR="$nl_val" \
	"$out/symbin/pont.sh" -q -fx neg_stow_cond 2>/dev/null
assert_linked "$XDG_CONFIG_HOME/neg_xdg_file" "symlink pont.sh neg xdg"
PONT_NEG_FLAG="" PONT_NL_VAR="$nl_val" \
	"$out/symbin/pont.sh" -q -r neg_stow_cond 2>/dev/null
assert_absent "$XDG_CONFIG_HOME/neg_xdg_file" "symlink pont.sh unstow neg xdg"

mkdir -p "$out/fakebin"
cat >"$out/fakebin/pont_stow_condition_matches" <<EOF
#!/bin/sh
: >"$out/fake-helper-ran"
exit 1
EOF
chmod +x "$out/fakebin/pont_stow_condition_matches"

for kind in missing broken empty; do
	mkdir -p "$out/lib-$kind/lib"
	cp "$PWD/pont.sh" "$out/lib-$kind/pont.sh"
	cp "$PWD/lib/"*.sh "$out/lib-$kind/lib/"
	case $kind in
		missing) rm -f "$out/lib-$kind/lib/stow-condition.sh" ;;
		broken) printf 'if (\n' >"$out/lib-$kind/lib/stow-condition.sh" ;;
		empty) : >"$out/lib-$kind/lib/stow-condition.sh" ;;
	esac
	for shell_bin in dash bash; do
		command -v "$shell_bin" >/dev/null 2>&1 || continue
		rm -f "$module/.tarhash" "$out/err-$kind-$shell_bin" "$out/fake-helper-ran"
		status=0
		PATH="$out/fakebin:$PATH" PONT_NEG_FLAG="" PONT_NL_VAR="$nl_val" \
			"$shell_bin" "$out/lib-$kind/pont.sh" -q -fx neg_stow_cond \
			2>"$out/err-$kind-$shell_bin" || status=$?
		[ "$status" -ne 0 ] ||
			fail "lib-$kind ($shell_bin) -fx unexpectedly exited 0"
		[ ! -e "$out/fake-helper-ran" ] ||
			fail "lib-$kind ($shell_bin) -fx ran external PATH helper"
		grep -qF "Failed to load stow condition helper" \
			"$out/err-$kind-$shell_bin" ||
			fail "lib-$kind ($shell_bin) missing load error:
$(cat "$out/err-$kind-$shell_bin")"
		[ ! -e "$module/.tarhash" ] ||
			fail "lib-$kind ($shell_bin) wrote .tarhash after helper failure"
		assert_absent "$XDG_CONFIG_HOME/neg_xdg_file" "lib-$kind ($shell_bin)"
	done
done

PONT_NEG_FLAG="" PONT_NL_VAR="$nl_val" \
	./pont.sh -q -fx neg_stow_cond 2>/dev/null
assert_linked "$XDG_CONFIG_HOME/neg_xdg_file" "pre-remove setup"
[ -e "$module/.tarhash" ] || fail "pre-remove setup missing .tarhash"
for kind in missing empty; do
	rm -f "$out/err-$kind-remove" "$out/fake-helper-ran"
	status=0
	PATH="$out/fakebin:$PATH" PONT_NEG_FLAG="" PONT_NL_VAR="$nl_val" \
		"$out/lib-$kind/pont.sh" -q -r neg_stow_cond \
		2>"$out/err-$kind-remove" || status=$?
	[ "$status" -ne 0 ] || fail "lib-$kind -r unexpectedly exited 0"
	[ ! -e "$out/fake-helper-ran" ] ||
		fail "lib-$kind -r ran external PATH helper"
	grep -qF "Failed to load stow condition helper" "$out/err-$kind-remove" ||
		fail "lib-$kind -r missing load error: $(cat "$out/err-$kind-remove")"
	assert_linked "$XDG_CONFIG_HOME/neg_xdg_file" "lib-$kind -r kept link"
	[ -e "$module/.tarhash" ] || fail "lib-$kind -r deleted .tarhash"
done
PONT_NEG_FLAG="" PONT_NL_VAR="$nl_val" \
	./pont.sh -q -r neg_stow_cond 2>/dev/null
assert_absent "$XDG_CONFIG_HOME/neg_xdg_file" "cleanup after lib-missing -r"

if command -v bash >/dev/null 2>&1; then
	cat >"$out/readonly-fn.pontrc" <<EOF
pont_stow_condition_matches() {
	: >"$out/readonly-fn-ran"
	return 0
}
readonly -f pont_stow_condition_matches
EOF
	rm -f "$module/.tarhash" "$out/err-ro-fx" "$out/readonly-fn-ran"
	status=0
	PONT_NEG_FLAG="" PONT_NL_VAR="$nl_val" \
		bash "$out/lib-empty/pont.sh" --config-file "$out/readonly-fn.pontrc" \
		-q -fx neg_stow_cond 2>"$out/err-ro-fx" || status=$?
	[ "$status" -ne 0 ] || fail "readonly-fn -fx unexpectedly exited 0"
	[ ! -e "$out/readonly-fn-ran" ] ||
		fail "readonly-fn -fx invoked pre-existing readonly function"
	grep -qF "Failed to load stow condition helper" "$out/err-ro-fx" ||
		fail "readonly-fn -fx missing load error: $(cat "$out/err-ro-fx")"
	[ ! -e "$module/.tarhash" ] || fail "readonly-fn -fx wrote .tarhash"
	assert_absent "$XDG_CONFIG_HOME/neg_xdg_file" "readonly-fn -fx"

	PONT_NEG_FLAG="" PONT_NL_VAR="$nl_val" \
		./pont.sh -q -fx neg_stow_cond 2>/dev/null
	assert_linked "$XDG_CONFIG_HOME/neg_xdg_file" "readonly-fn -r setup"
	[ -e "$module/.tarhash" ] || fail "readonly-fn -r setup missing .tarhash"
	rm -f "$out/err-ro-r" "$out/readonly-fn-ran"
	status=0
	PONT_NEG_FLAG="" PONT_NL_VAR="$nl_val" \
		bash "$out/lib-empty/pont.sh" --config-file "$out/readonly-fn.pontrc" \
		-q -r neg_stow_cond 2>"$out/err-ro-r" || status=$?
	[ "$status" -ne 0 ] || fail "readonly-fn -r unexpectedly exited 0"
	[ ! -e "$out/readonly-fn-ran" ] ||
		fail "readonly-fn -r invoked pre-existing readonly function"
	grep -qF "Failed to load stow condition helper" "$out/err-ro-r" ||
		fail "readonly-fn -r missing load error: $(cat "$out/err-ro-r")"
	assert_linked "$XDG_CONFIG_HOME/neg_xdg_file" "readonly-fn -r kept link"
	[ -e "$module/.tarhash" ] || fail "readonly-fn -r deleted .tarhash"
	PONT_NEG_FLAG="" PONT_NL_VAR="$nl_val" \
		./pont.sh -q -r neg_stow_cond 2>/dev/null
	assert_absent "$XDG_CONFIG_HOME/neg_xdg_file" "cleanup after readonly-fn -r"
fi
