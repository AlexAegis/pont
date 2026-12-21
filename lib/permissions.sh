#!/bin/sh

pont_schedule_fix_permissions() {
	pfp_fixed=0
	while IFS= read -r pfp_action; do
		[ -n "$pfp_action" ] || continue
		if [ "$pfp_action" = pull_dotfiles ]; then
			pfp_fixed=0
		elif [ "$pfp_fixed" = 0 ]; then
			printf '%s\n' action_fix_permissions
			pfp_fixed=1
		fi
		printf '%s\n' "$pfp_action"
	done <<EOF
$1
EOF
}

pont_perm_has_shebang() {
	[ -r "$1" ] || return 1
	pfp_hs_magic=$(
		(LC_ALL=C dd ibs=1 count=2 <"$1" | LC_ALL=C tr -d '\000') 2>/dev/null
	) || return 1
	[ "$pfp_hs_magic" = '#!' ]
}

pont_perm_is_executed_module_script() {
	pfp_ms_base=$1
	pfp_ms_file=$2
	pfp_ms_cond_suffix=$3
	pfp_ms_rel=${pfp_ms_file#"$pfp_ms_base/"}
	[ "$pfp_ms_rel" != "$pfp_ms_file" ] || return 1
	case "$pfp_ms_rel" in
		*/*/*) return 1 ;;
		*/*) ;;
		*) return 1 ;;
	esac
	pfp_ms_name=${pfp_ms_rel#*/}
	case "$pfp_ms_name" in
		*?"$pfp_ms_cond_suffix") return 1 ;;
		*.sh) is_script_file_name "$pfp_ms_name" || return 1 ;;
		*) return 1 ;;
	esac
	# shellcheck disable=SC2154 # set by is_script_file_name
	case "$script_kind" in
		env | init)
			read_script_privilege "$pfp_ms_name"
			# shellcheck disable=SC2154 # set by read_script_privilege
			case "$script_privilege" in
				root | sudo) return 0 ;;
				*) return 1 ;;
			esac
			;;
		*) return 0 ;;
	esac
}

pont_fix_permissions() {
	pfp_root=$1
	while [ "$pfp_root" != / ]; do
		case "$pfp_root" in
			*/) pfp_root=${pfp_root%/} ;;
			*) break ;;
		esac
	done
	case "$pfp_root" in
		-*) pfp_root=./$pfp_root ;;
	esac
	[ -d "$pfp_root" ] || return 0
	if [ "$pfp_root" = / ]; then
		pfp_base=/.
	else
		pfp_base="$pfp_root/."
	fi
	pfp_cond_suffix=$(script_condition_file_suffix)
	log_info "Fixing permissions in $1... "
	find "$pfp_base" -mindepth 1 -type d \
		\( -name .git -o -exec test -e '{}/.git' \; \) -prune -o \
		-type f ! -perm -0100 \
		\( -name '*.sh' -o -name '*.zsh' -o -name '*.bash' \
		-o -name '*.fish' -o -name '*.dash' \) -print |
		while IFS= read -r pfp_file; do
			if pont_perm_is_executed_module_script "$pfp_base" "$pfp_file" \
				"$pfp_cond_suffix" || pont_perm_has_shebang "$pfp_file"; then
				chmod u+x -- "$pfp_file"
			fi
		done
}
