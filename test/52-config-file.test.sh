#!/bin/sh
set -e
# shellcheck disable=SC1091
. ./test/env.sh

pont="$PWD/pont.sh"
cwd_dir="$PONT_TARGET/config_file_cwd"
cwd_marker="$PONT_TARGET/cwd_pontrc_ran"
xdg_marker="$PONT_TARGET/xdg_pontrc_ran"
explicit_marker="$PONT_TARGET/explicit_pontrc_ran"
explicit_rc="$PONT_TARGET/explicit.pontrc"
second_rc="$PONT_TARGET/second.pontrc"
marker_rc="$PONT_TARGET/marker.pontrc"
unreadable_rc="$PONT_TARGET/unreadable.pontrc"
module="$PONT_MODULES_HOME/config_file_mod"
other_module="$PONT_MODULES_HOME/config_file_other"

cleanup() {
	[ ! -e "$unreadable_rc" ] || chmod 644 "$unreadable_rc"
	rm -rf "$module" "$other_module"
}
trap cleanup EXIT
trap 'trap "" HUP INT TERM; exit 1' HUP INT TERM
cleanup

mkdir -p "$cwd_dir" "$XDG_CONFIG_HOME/pont" "$module" "$other_module"
printf ': >"%s"\n' "$cwd_marker" >"$cwd_dir/.pontrc"
printf ': >"%s"\n' "$xdg_marker" >"$XDG_CONFIG_HOME/pont/pontrc"
printf ': >"%s"\n' "$explicit_marker" >"$marker_rc"

for args in '--help' '-h' '-?' '--version' '-V' '-qV'; do
	(cd "$cwd_dir" && "$pont" "$args" >/dev/null)
	[ ! -e "$cwd_marker" ] || fail "$args executed ./.pontrc"
	[ ! -e "$xdg_marker" ] || fail "$args executed XDG pontrc"
done
(cd "$cwd_dir" && "$pont" -nL? x >/dev/null)
[ ! -e "$cwd_marker" ] || fail "-nL? executed ./.pontrc"
[ ! -e "$xdg_marker" ] || fail "-nL? executed XDG pontrc"

(cd "$cwd_dir" && SUDO_USER=$(id -un) "$pont" -V >/dev/null)
[ ! -e "$cwd_marker" ] || fail "sudo -V executed ./.pontrc"
[ ! -e "$xdg_marker" ] || fail "sudo -V executed XDG pontrc"

(cd "$cwd_dir" && "$pont" --config-file "$marker_rc" --help >/dev/null)
[ ! -e "$explicit_marker" ] || fail "--help sourced --config-file"
[ ! -e "$cwd_marker" ] || fail "--config-file --help executed ./.pontrc"

rm -f "$XDG_CONFIG_HOME/pont/pontrc"
for args in '-A' '-P' '-T' '-E'; do
	(cd "$cwd_dir" && "$pont" "$args" >/dev/null)
	[ ! -e "$cwd_marker" ] || fail "$args executed ./.pontrc"
done
(cd "$cwd_dir" && "$pont" -nL base >/dev/null)
[ ! -e "$cwd_marker" ] || fail "-nL executed ./.pontrc"
(cd "$cwd_dir" && "$pont" -q -d base >/dev/null)
[ ! -e "$cwd_marker" ] || fail "-d executed ./.pontrc"
(cd "$cwd_dir" && $COVERAGE "$pont" -q base >/dev/null)
[ ! -e "$cwd_marker" ] || fail "normal install executed ./.pontrc"

cat >"$explicit_rc" <<'EOF'
PONT_ROOT_FLAG=0
PONT_TEST_RC_VAL=first
EOF
cat >"$second_rc" <<'EOF'
PONT_TEST_RC_VAL=second
EOF
cat >"$module/1.user.sh" <<'EOF'
#!/bin/sh
printf '%s\n' "$PONT_TEST_RC_VAL" >"$PONT_TARGET/rc_val"
EOF
chmod +x "$module/1.user.sh"

out=$($COVERAGE ./pont.sh --config-file "$explicit_rc" -E)
case " $out " in
	*' PONT_ROOT_FLAG=0 '*) ;;
	*) fail "--config-file did not set PONT_ROOT_FLAG=0: $out" ;;
esac

out=$(./pont.sh "--config-file=$explicit_rc" -E)
case " $out " in
	*' PONT_ROOT_FLAG=0 '*) ;;
	*) fail "--config-file= did not set PONT_ROOT_FLAG=0: $out" ;;
esac

out=$(cd "$PONT_TARGET" && "$pont" --config-file explicit.pontrc -E)
case " $out " in
	*' PONT_ROOT_FLAG=0 '*) ;;
	*) fail "bare relative --config-file failed: $out" ;;
esac

for order in 'before' 'after'; do
	if [ "$order" = before ]; then
		out=$(./pont.sh --root --config-file "$explicit_rc" -E)
	else
		out=$(./pont.sh --config-file "$explicit_rc" --root -E)
	fi
	case " $out " in
		*' PONT_ROOT_FLAG=1 '*) ;;
		*) fail "--root ($order) did not override --config-file: $out" ;;
	esac
done

$COVERAGE ./pont.sh -q --config-file "$explicit_rc" \
	--config-file "$second_rc" -fx config_file_mod
[ "$(cat "$PONT_TARGET/rc_val")" = second ] ||
	fail "Second --config-file did not override first: $(cat "$PONT_TARGET/rc_val")"

rm -f "$explicit_marker"
status=0
./pont.sh --config-file "$marker_rc" --config-file "$PONT_TARGET/no_such.rc" \
	-A >/dev/null 2>&1 || status=$?
[ "$status" != 0 ] || fail "Missing second --config-file passed"
[ ! -e "$explicit_marker" ] ||
	fail "First --config-file sourced despite missing second --config-file"

cat >"$explicit_rc" <<'EOF'
cd /
set -e
PONT_TEST_RC_VAL=first
EOF
out=$(cd "$PONT_TARGET" && "$pont" -q --config-file explicit.pontrc \
	--config-file second.pontrc -fx config_file_mod && cat "$PONT_TARGET/rc_val")
[ "$out" = second ] ||
	fail "First --config-file cd / broke second relative --config-file: $out"

if [ "$(id -u)" != 0 ]; then
	printf 'PONT_ROOT_FLAG=0\n' >"$unreadable_rc"
	chmod 000 "$unreadable_rc"
	status=0
	err=$(./pont.sh --config-file "$unreadable_rc" -A 2>&1) || status=$?
	[ "$status" != 0 ] || fail "Unreadable --config-file passed"
	case $err in
		*"Invalid config file: $unreadable_rc"*) ;;
		*) fail "Unreadable --config-file error: $err" ;;
	esac
fi

cat >"$other_module/1.user.sh" <<'EOF'
#!/bin/sh
: >"$PONT_TARGET/other_ran"
EOF
chmod +x "$other_module/1.user.sh"

printf 'final_module_list=config_file_other\n' >"$explicit_rc"
rm -f "$PONT_TARGET/rc_val" "$PONT_TARGET/other_ran" \
	"$module/.tarhash" "$other_module/.tarhash"
./pont.sh -q --config-file "$explicit_rc" -x config_file_mod
[ -e "$PONT_TARGET/rc_val" ] ||
	fail "--config-file final_module_list=other skipped default expansion"
[ ! -e "$PONT_TARGET/other_ran" ] ||
	fail "--config-file final_module_list=other executed injected module"

printf 'final_module_list=\n' >"$explicit_rc"
rm -f "$PONT_TARGET/rc_val" "$module/.tarhash"
./pont.sh -q --config-file "$explicit_rc" -x config_file_mod
[ -e "$PONT_TARGET/rc_val" ] ||
	fail "--config-file final_module_list= skipped default expansion"

rm -f "$PONT_TARGET/rc_val" "$module/.tarhash"
final_module_list='' ./pont.sh -q -x config_file_mod
[ -e "$PONT_TARGET/rc_val" ] ||
	fail "env final_module_list= skipped default expansion"
