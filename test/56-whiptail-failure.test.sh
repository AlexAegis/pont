#!/bin/sh
set -e
# shellcheck disable=SC1091
. ./test/env.sh

module_name='whiptail_failure_mod'
module="$PONT_MODULES_HOME/$module_name"
marker="$PONT_TARGET/whiptail_failure_ran"
bin="$PONT_TARGET/whiptail_failure_bin"
err_file="$PONT_TARGET/whiptail_failure_err"
trap 'trap "" HUP INT TERM; rm -rf "$module" "$marker" "$bin" "$err_file"' EXIT
trap 'trap "" HUP INT TERM; exit 1' HUP INT TERM
mkdir -p "$module" "$bin"
cat >"$module/1.user.sh" <<EOF
#!/bin/sh
: >"$marker"
EOF
chmod +x "$module/1.user.sh"
cat >"$bin/whiptail" <<'EOF'
#!/bin/sh
[ -n "${STUB_WHIPTAIL_MSG:-}" ] && printf '%s\n' "$STUB_WHIPTAIL_MSG" >&2
exit "${STUB_WHIPTAIL_RC:-1}"
EOF
chmod +x "$bin/whiptail"
pont="$(pwd)/pont.sh"

assert_fails() {
	_shell=$1
	_rc=$2
	_msg=$3
	shift 3
	rm -f "$marker" "$err_file"
	set +e
	_out=$(PATH="$bin:$PATH" STUB_WHIPTAIL_RC="$_rc" \
		STUB_WHIPTAIL_MSG="$_msg" "$_shell" "$pont" "$@" 2>"$err_file")
	_status=$?
	set -e
	_err=$(cat "$err_file")
	[ "$_status" -ne 0 ] ||
		fail "$_shell ($*) exited 0 when whiptail returned $_rc"
	[ -z "$_out" ] ||
		fail "$_shell ($*) wrote to stdout on whiptail failure: $_out"
	[ ! -e "$marker" ] ||
		fail "$_shell ($*) executed $module_name on whiptail failure"
	case $_err in
		*'not found'* | *'matches nothing'*)
			fail "$_shell ($*) treated whiptail output as entries: $_err"
			;;
	esac
	if [ -n "$_msg" ]; then
		printf '%s\n' "$_err" |
			grep -qF "[  Error  ]: whiptail failed: $_msg" ||
			fail "$_shell ($*) missing message '$_msg': $_err"
	else
		printf '%s\n' "$_err" | grep -qF '[  Error  ]: whiptail failed' ||
			fail "$_shell ($*) missing whiptail error log: $_err"
		case $_err in
			*'whiptail failed:'*)
				fail "$_shell ($*) appended trailing colon on empty output: $_err"
				;;
		esac
	fi
}

PATH="$bin:$PATH" STUB_WHIPTAIL_RC=1 \
	STUB_WHIPTAIL_MSG='TERM environment variable needs set.' \
	$COVERAGE ./pont.sh -c -eL >/dev/null 2>&1 &&
	fail "coverage run exited 0 on whiptail failure"

for shell in sh dash bash ksh; do
	command -v "$shell" >/dev/null || continue
	assert_fails "$shell" 1 'TERM environment variable needs set.' -c -eL
	assert_fails "$shell" 255 'Failed to open terminal.'
	assert_fails "$shell" 1 "$module_name" -c
	assert_fails "$shell" 1 '' -c -eL
	assert_fails "$shell" 255 '' -c -eL
	assert_fails "$shell" 1 '' -c "$module_name"
	rm -f "$marker" "$err_file"
	set +e
	_base_out=$(PATH="$bin:$PATH" PONT_BASE_MODULES="$module_name" \
		STUB_WHIPTAIL_RC=1 STUB_WHIPTAIL_MSG='' \
		"$shell" "$pont" -c 2>"$err_file")
	_base_rc=$?
	set -e
	_base_err=$(cat "$err_file")
	[ "$_base_rc" -ne 0 ] ||
		fail "$shell cancelled selector with PONT_BASE_MODULES exited 0"
	[ -z "$_base_out" ] ||
		fail "$shell wrote stdout on cancelled selector: $_base_out"
	[ ! -e "$marker" ] ||
		fail "$shell ran base module $module_name after cancelled selector"
	printf '%s\n' "$_base_err" | grep -qF '[  Error  ]: whiptail failed' ||
		fail "$shell missing error log on cancelled selector: $_base_err"
	case $_base_err in
		*'whiptail failed:'*)
			fail "$shell trailing colon on cancelled selector: $_base_err"
			;;
	esac
	if command -v whiptail >/dev/null; then
		rm -f "$err_file"
		set +e
		_real_out=$(env -u TERM "$shell" "$pont" -c 2>"$err_file")
		_real_rc=$?
		set -e
		_real_err=$(cat "$err_file")
		[ "$_real_rc" -ne 0 ] ||
			fail "$shell real whiptail with unset TERM exited 0"
		[ -z "$_real_out" ] ||
			fail "$shell real whiptail wrote stdout: $_real_out"
		case $_real_err in
			*'not found'*)
				fail "$shell real whiptail treated error as module: $_real_err"
				;;
		esac
		printf '%s\n' "$_real_err" |
			grep -qF '[  Error  ]: whiptail failed: ' ||
			fail "$shell real whiptail missing diagnostic: $_real_err"
	fi
done
