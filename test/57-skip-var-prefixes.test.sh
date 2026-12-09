#!/bin/sh
set -e
# shellcheck disable=SC1091
. ./test/env.sh

pont_file=./pont.sh
[ -r "$pont_file" ] || fail "Cannot read pont script: $pont_file"

run_awk() {
	if command -v gawk >/dev/null 2>&1; then
		LC_ALL=C gawk --lint=fatal --posix "$@"
	else
		LC_ALL=C awk "$@"
	fi
}

run_assigned_awk() {
	run_awk -f ./test/skip-var-scan.awk -f ./test/skip-var-assigned.awk
}

run_prefix_awk() {
	if [ "$1" = "__UNSET__" ]; then
		set -- -u PONT_ASSIGNED LC_ALL=C
	else
		set -- "PONT_ASSIGNED=$1" LC_ALL=C
	fi
	if command -v gawk >/dev/null 2>&1; then
		env "$@" gawk --lint=fatal --posix -f ./test/skip-var-prefixes.awk
	else
		env "$@" awk -f ./test/skip-var-prefixes.awk
	fi
}

# shellcheck disable=SC2016
awk_extract_diff='
BEGIN { in_block = found = closed = 0 }
!in_block && /^awk_diff_environ='\''$/ {
	in_block = 1
	found++
	next
}
in_block && /^}'\''$/ {
	print "}"
	in_block = 0
	closed++
	next
}
in_block { print }
END { if (found != 1 || closed != 1 || in_block) exit 2 }
'

awk_prog=$(run_awk "$awk_extract_diff" <"$pont_file") ||
	fail "Failed to extract awk_diff_environ from $pont_file"
[ -n "$awk_prog" ] || fail "Extracted awk_diff_environ is empty"

raw_assigned=$(run_assigned_awk <"$pont_file") ||
	fail "Failed to extract assigned vars from $pont_file: $raw_assigned"
assigned=$(printf '%s\n' "$raw_assigned" | LC_ALL=C sort -u)
[ -n "$assigned" ] ||
	fail "No assigned _<prefix>_ variables found in $pont_file"

prefix_report=$(printf '%s\n' "$awk_prog" | run_prefix_awk "$assigned") ||
	fail "skip_var prefix check failed:
$prefix_report"

check_diff_filters() {
	is_sudo_val=$1
	add_input=$(
		printf 'SKIP_VAR_TEST_BASE=1\n=\nSKIP_VAR_TEST_BASE=1\n'
		printf 'SKIP_VAR_TEST_CANARY=ok\n'
		printf '_sus_canary=ok\n_pa_canary=ok\n_user_canary=ok\n'
		printf '%s\n' "$assigned" | sed 's/$/=1/'
		printf '=\n'
	)
	raw_add=$(printf '%s\n' "$add_input" |
		run_awk -v is_sudo="$is_sudo_val" "$awk_prog") ||
		fail "awk_diff_environ failed on add (is_sudo=$is_sudo_val)"
	add_out=$(printf '%s\n' "$raw_add" | LC_ALL=C sort)

	expected_add=$(
		printf '%s\n' \
			"SKIP_VAR_TEST_CANARY='ok'" \
			"_pa_canary='ok'" \
			"_sus_canary='ok'" \
			"_user_canary='ok'" \
			"export SKIP_VAR_TEST_CANARY" \
			"export _pa_canary" \
			"export _sus_canary" \
			"export _user_canary" | LC_ALL=C sort
	)
	[ "$add_out" = "$expected_add" ] ||
		fail "add filter mismatch (is_sudo=$is_sudo_val):
$add_out"

	drop_input=$(
		printf 'SKIP_VAR_TEST_BASE=1\nSKIP_VAR_TEST_DROP=old\n'
		printf '_sus_drop=old\n_pa_drop=old\n_user_drop=old\n'
		printf '%s\n' "$assigned" | sed 's/$/=1/'
		printf '=\nSKIP_VAR_TEST_BASE=1\n=\n'
	)
	raw_drop=$(printf '%s\n' "$drop_input" |
		run_awk -v is_sudo="$is_sudo_val" "$awk_prog") ||
		fail "awk_diff_environ failed on unset (is_sudo=$is_sudo_val)"
	drop_out=$(printf '%s\n' "$raw_drop" | LC_ALL=C sort)

	expected_drop=$(
		printf '%s\n' \
			"unset SKIP_VAR_TEST_DROP" \
			"unset _pa_drop" \
			"unset _sus_drop" \
			"unset _user_drop" | LC_ALL=C sort
	)
	[ "$drop_out" = "$expected_drop" ] ||
		fail "unset filter mismatch (is_sudo=$is_sudo_val):
$drop_out"
}

check_diff_filters 0
check_diff_filters 1

assert_assigned() {
	aa_label=$1
	aa_want=$2
	aa_raw=$(run_assigned_awk) ||
		fail "lexer failed ($aa_label): $aa_raw"
	aa_got=$(printf '%s\n' "$aa_raw" | LC_ALL=C sort -u)
	[ "$aa_got" = "$aa_want" ] ||
		fail "lexer mismatch ($aa_label):
got:
$aa_got
want:
$aa_want"
}

assert_assigned_unbalanced() {
	au_label=$1
	au_rc=0
	au_out=$(printf '%s\n' "$2" | run_assigned_awk) || au_rc=$?
	[ "$au_rc" -eq 2 ] ||
		fail "expected rc 2 ($au_label): rc=$au_rc out=$au_out"
	case $au_out in
		'skip-var-assigned: unbalanced state '*) ;;
		*) fail "unexpected rc 2 message ($au_label): $au_out" ;;
	esac
}

assert_prefix_check() {
	ap_label=$1
	ap_want_rc=$2
	ap_assigned=$3
	ap_want_pat=${4:-}
	ap_rc=0
	ap_out=$(run_prefix_awk "$ap_assigned") || ap_rc=$?
	[ "$ap_rc" -eq "$ap_want_rc" ] ||
		fail "prefix check ($ap_label): rc=$ap_rc want=$ap_want_rc out=$ap_out"
	if [ -n "$ap_want_pat" ]; then
		case $ap_out in
			*"$ap_want_pat"*) ;;
			*)
				fail "prefix msg ($ap_label): got [$ap_out] want [$ap_want_pat]"
				;;
		esac
	fi
}

assert_assigned "assign" "_a_ar1
_a_ar2
_a_bare
_a_blk
_a_exp
_a_for
_a_loc
_a_one
_a_p1
_a_p2
_a_r1
_a_r2
_a_r3
_a_ro
_a_two
_a_typ" <<'FIXTURE'
_a_one=1
_a_two=2 cmd
for _a_for in 1; do :; done
for _a_bare; do :; done
read -r _a_r1 _a_r2
IFS= read -r _a_r3
export -p _a_exp=1
readonly _a_ro=1
local _a_loc=1
typeset _a_typ=1
: "${_a_p1=1}" "${_a_p2:=2}" $(( _a_ar1 = 1, _a_ar2 += 2, _no_eq == 1 ))
echo _no_arg=1 "_no_dq=1" '_no_sq=1' foo{_no_br1=1} a}_no_br2=1 # _no_cmt=1
{ _a_blk=1; }
FIXTURE

assert_assigned "redir-heredoc" "_r_after
_r_clob
_r_cmdsub
_r_d1
_r_d2
_r_d3
_r_in_nest
_r_in_sub
_r_pipe_sub
_r_sub_after
_r_swallowed
_r_uhd
_r_uhdp" <<'FIXTURE'
read -r _r_d1</dev/null
read -r _r_d2 2>&1
read -r _r_d3 <&0
_r_clob=1 >|file
2>&1 _r_after=1
echo hi >| _no_redir=1
cat <<'EOF'
_no_qhd=1
EOF
cat <<EOF
_no_uhd=1
$(_r_uhd=1)
${_r_uhdp:=1}
EOF
cat <<-'EOF'
	_no_thd=1
	EOF
cat <<'EOF' $(
_r_in_sub=1
)
_no_hd_sub=1
EOF
cat <<OUTER
$(cat <<'INNER'
_no_inner=1
INNER
)
$(cat <<INNER2
$(_r_in_nest=1)
INNER2
)
OUTER
cat <<'EOF' | (
_no_pipe_hd=1
EOF
read -r _r_pipe_sub
)
_r_swallowed=1
cat <<'EOF'
_no_second_hd=1
EOF
(cat <<'EOF')
_no_sub_hd=1
EOF
_r_sub_after=1
x=$( (cat <<'EOF')
_no_cmdsub_hd=1
EOF
_r_cmdsub=1
)
FIXTURE

assert_assigned "case" "_c_after
_c_arm1
_c_arm2
_c_fn
_c_in
_c_nest
_c_ok
_c_p1
_c_p2
_c_p3
_c_p4
_c_p5
_c_p6
_c_p7
_c_pipe
_c_pre1
_c_pre2
_c_pre3
_c_pre4
_c_redir
_c_sub" <<'FIXTURE'
case "$x" in
	# don't )
	a|esac) _c_p1=1 ;;
	(esac|b) _c_p2=1 ;;
	""#foo) _c_p3=1 ;;
	''#foo) _c_p4=1 ;;
	\a#foo) _c_p5=1 ;;
	${v}#foo) _c_p6=1 ;;
	$(echo a)#foo) _c_p7=1 ;;
esac
case "$x" in
	a) echo { esac ;;
	b) echo if esac ;;
	c) test ! esac ;;
	d) FOO= esac ;;
	e) echo hi >| esac ;;
	f) (echo hi) > esac ;;
	g) _c_ok=1 ;;
esac
echo hi >| case; echo if case; FOO= case; for _c_after in 1; do :; done
f() case "$x" in a) _c_fn=1 ;; esac
case "$x" in a) if true; then :; fi esac
case in in in) _c_in=1 ;; esac
_c_pre1=1; case _no_cword=1 in a) : ;; esac
for _c_pre2 in a; do case "$_c_pre2" in a) : ;; esac; done
read -r _c_pre3; case "$_c_pre3" in a) : ;; esac
x=$(_c_pre4=1; case "$_c_pre4" in a) : ;; esac)
case "$x" in a) _c_arm1=1; case "$y" in b) _c_arm2=1 ;; esac ;; esac
case "$x" in
	a) case "$y" in c) : ;; esac;;
	b) _c_nest=1 ;;
esac
case "$x" in
	a) case "$y" in c) : ;; esac|cat ;;
	b) _c_pipe=1 ;;
esac
case "$x" in
	a) case "$y" in c) :; esac>/dev/null ;;
	b) _c_redir=1 ;;
esac
x=$(case "$x" in a) _c_sub=1 ;; esac)
FIXTURE

assert_assigned "case-eof-cont" "_c_eof" <<'FIXTURE'
case "$x" in a) _c_eof=1 ;; esac\
FIXTURE

assert_assigned "backticks" "_b_ml
_b_nest
_b_real" <<'FIXTURE'
x="`echo \"don't\"`"
x="`echo \"a; _no_bt1=1\"`"
x="`printf '%s' \"a \\\" ; _no_bt2=1 ; \\\" b\"`"
x="`printf '%s' \"a\\\"b\"`"
x="`echo \"$(echo \"a; _no_bt3=1\")\"`"
x="`printf '%s' ${a:-\"don't\"}`"
x="`printf '%s' \"a\\\\\" ; _b_real=1`"
x=`echo \`_b_nest=1\``
x="`printf '%s' a\
b; _b_ml=1`"
FIXTURE

assert_assigned "eol-param" "" <<'FIXTURE'
echo "${
_no_eol}"
FIXTURE

# shellcheck disable=SC2016
run_unbalanced_tests() {
	assert_assigned_unbalanced "unclosed-sq" "echo 'unclosed"
	assert_assigned_unbalanced "unclosed-dq" 'echo "unclosed'
	assert_assigned_unbalanced "unclosed-case" 'case "$x" in a) echo hi'
	assert_assigned_unbalanced "subshell-case" 'x=$(case "$x" in a) echo hi)'
	assert_assigned_unbalanced "case-no-in" 'case "$x"'
	assert_assigned_unbalanced "heredoc-cont" "cat <<EOF \\"
	assert_assigned_unbalanced "unclosed-bt" 'x=`echo hi'
	assert_assigned_unbalanced "case-in-bt" 'x=`case "$x" in a) echo hi`'
	assert_assigned_unbalanced "cmdsub-heredoc" "x=\$( (cat <<'EOF') )"
	assert_assigned_unbalanced "unclosed-hd-sub" 'cat <<EOF
$(unclosed
EOF'
}

run_unbalanced_tests

assert_prefix_check "multi-eol-valid" 0 "_ab_1
_cd_1
_ef_1
_gh_1" <<'FIXTURE'
function skip_var(n) {
	return n ~ /^_(ab|cd)_/ || n ~ /^_(ef|gh)_/
}
FIXTURE

assert_prefix_check "multi-eol-stale" 1 "_ab_1
_cd_1
_ef_1" "STALE prefix in skip_var: gh" <<'FIXTURE'
function skip_var(n) {
	return n ~ /^_(ab|cd)_/ || n ~ /^_(ef|gh)_/
}
FIXTURE

assert_prefix_check "multi-duplicate" 1 "_ab_1
_cd_1" "DUPLICATE prefix in skip_var: cd" <<'FIXTURE'
function skip_var(n) {
	return n ~ /^_(ab|cd)_/ || n ~ /^_(cd)_/
}
FIXTURE

assert_prefix_check "missing-pattern" 1 "_ab_1" \
	"Expected prefix pattern in skip_var" <<'FIXTURE'
function skip_var(n) {
	return 0
}
FIXTURE

assert_prefix_check "empty-assigned" 1 "" \
	"STALE prefix in skip_var: ab" <<'FIXTURE'
function skip_var(n) {
	return n ~ /^_(ab)_/
}
FIXTURE

assert_prefix_check "unset-assigned" 1 "__UNSET__" \
	"STALE prefix in skip_var: ab" <<'FIXTURE'
function skip_var(n) {
	return n ~ /^_(ab)_/
}
FIXTURE
