#!/bin/sh

# shellcheck source=/dev/null
. "${pont_lib_location:-${script_location:?}/lib}/submodules.sh"

pont_source_repository() {
	ps_address=${1%%[?#]*}
	[ -n "$ps_address" ] || return 1
	printf '%s\n' "$ps_address" | LC_ALL=C sed -E 's,(:|^)//[^/]*@,\1//,g'
}

pont_source_revision() {
	if [ ! -e "$1/.git" ]; then
		printf 'uninitialized\n'
		return
	fi
	pont_git -C "$1" rev-parse --verify --quiet 'HEAD^{commit}'
}

pont_source_modules_home() {
	if [ -d "$1" ]; then
		CDPATH='' cd -P -- "$1" && pwd -P
		return $?
	fi
	case $1 in
		/*) ps_dir=/ ;;
		*) ps_dir=$(pwd -P) || return 1 ;;
	esac
	ps_rest=$1/
	ps_links_left=40
	while [ -n "$ps_rest" ]; do
		ps_part=${ps_rest%%/*}
		ps_rest=${ps_rest#*/}
		case $ps_part in
			'' | .) continue ;;
			..) ps_dir=${ps_dir%/*} ;;
			*)
				ps_next=${ps_dir%/}/$ps_part
				if [ ! -L "$ps_next" ]; then
					ps_dir=$ps_next
					continue
				fi
				[ "$ps_links_left" -gt 0 ] || return 1
				ps_links_left=$((ps_links_left - 1))
				ps_link=$(readlink "$ps_next" && printf .) || return 1
				ps_link=${ps_link%?.}
				case $ps_link in
					/*) ps_dir=/ ;;
				esac
				ps_rest=$ps_link/$ps_rest
				;;
		esac
	done
	printf '%s\n' "${ps_dir:-/}"
}

pont_source_row() {
	ps_checkout=$2
	ps_tracking=$3
	ps_repository=$(pont_source_repository "$5") || return 1
	ps_revision=$(pont_source_revision "$ps_checkout") || return 1
	ps_module=n/a
	ps_installed=n/a
	case $ps_checkout in
		"${ps_modules%/}/"*)
			ps_module=${ps_checkout#"${ps_modules%/}/"}
			ps_module=${ps_module%%/*}
			if printf '%s\n' "$all_installed_modules" | grep -qxF -- "$ps_module"; then
				ps_installed=yes
			else
				ps_installed=no
			fi
			;;
	esac
	printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$1" "$ps_repository" \
		"${ps_tracking:-(default)}" "$ps_revision" "$ps_module" "$ps_installed"
}

pont_source_table() {
	export GIT_NO_LAZY_FETCH=1 GIT_ALLOW_PROTOCOL=
	ps_dotfiles=$(pont_checkout_root "$DOTFILES_HOME") || die "Invalid dotfiles repository: $DOTFILES_HOME"
	ps_links=$(pont_gitlinks "$ps_dotfiles") || die "Cannot read submodule paths"
	printf 'path\trepository\ttracked_branch\trevision\tmodule\tinstalled\n'
	[ -n "$ps_links" ] || return 0
	all_installed_modules=
	ps_modules=$(pont_source_modules_home "$PONT_MODULES_HOME") || die "Cannot resolve modules directory"
	if [ -d "$PONT_MODULES_HOME" ]; then
		get_all_installed_modules
	fi
	while IFS= read -r ps_path; do
		pont_with_submodule "$ps_dotfiles" "$ps_path" pont_source_row </dev/null ||
			die "Cannot read submodule: $ps_path"
	done <<EOF
$ps_links
EOF
}

action_list_sources() {
	ps_table=$(pont_source_table) || return 1
	printf '%s\n' "$ps_table"
}
