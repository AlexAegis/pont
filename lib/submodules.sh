#!/bin/sh

set +a
unset IFS
ps_git_variables=$(as_user git rev-parse --local-env-vars) || die "Cannot read Git environment"
while IFS= read -r ps_git_variable; do
	unset "$ps_git_variable"
done <<EOF
$ps_git_variables
EOF

pont_git() {
	as_user git -c submodule.recurse=false "$@"
}

pont_checkout_root() {
	[ -e "$1/.git" ] || return 1
	ps_root=$(CDPATH='' cd -P "$1" && pwd -P) || return 1
	ps_top=$(pont_git -C "$1" rev-parse --show-toplevel) || return 1
	[ "$ps_root" = "$ps_top" ] || return 1
	printf '%s\n' "$ps_root"
}

pont_checkout_path() {
	ps_dir=${1%/}
	ps_rest=$2
	while [ -n "$ps_rest" ]; do
		ps_part=${ps_rest%%/*}
		case $ps_part in
			'' | . | ..) return 1 ;;
		esac
		ps_dir=$ps_dir/$ps_part
		[ ! -L "$ps_dir" ] || return 1
		if [ -e "$ps_dir" ]; then
			[ -d "$ps_dir" ] && [ -r "$ps_dir" ] && [ -x "$ps_dir" ] || return 1
		fi
		[ "$ps_rest" != "$ps_part" ] || break
		ps_rest=${ps_rest#*/}
	done
	printf '%s\n' "$ps_dir"
}

pont_git_records() {
	(
		ps_filter=$1
		shift
		ps_tmp=$(mktemp -d) || exit 1
		trap 'trap "" HUP INT TERM; rm -f -- "$ps_tmp/raw" "$ps_tmp/lines"; rmdir "$ps_tmp"' EXIT
		trap 'trap "" HUP INT TERM; exit 1' HUP INT TERM
		pont_git "$@" >"$ps_tmp/raw" || exit 1
		LC_ALL=C tr '\012\000' '\001\012' <"$ps_tmp/raw" >"$ps_tmp/lines" || exit 1
		LC_ALL=C awk "$ps_filter" "$ps_tmp/lines"
	)
}

pont_gitlinks() {
	ps_repo=$1
	shift
	# shellcheck disable=SC2016 # awk fields
	pont_git_records '
		/^[0-7]+ [0-9a-f]+ [123]\t\.gitmodules$/ { exit 1 }
		/^160000 / {
			if (!/^160000 [0-9a-f]+ 0\t/) exit 1
			sub(/^[^\t]*\t/, "")
			if (!length($0) || /[[:cntrl:]]/) exit 1
			print
		}
	' -C "$ps_repo" ls-files -z --stage "$@"
}

pont_submodule_declaration() {
	[ ! -L "$1/.gitmodules" ] || return 1
	[ -f "$1/.gitmodules" ] && [ -r "$1/.gitmodules" ] || return 1
	# shellcheck disable=SC2016 # awk fields
	PONT_SUBMODULE_PATH="$2" pont_git_records '
		BEGIN { FS = "\001" }
		{
			if (NF != 2 || !length($2) || $1 $2 ~ /[[:cntrl:]]/ || seen[$1]++) exit 1
			name = $1
			sub(/^submodule\./, "", name)
			sub(/\.[^.]+$/, "", name)
			if (!length(name) || name ~ /(^|[\/\\])\.\.([\/\\]|$)/) exit 1
			if ($1 ~ /\.url$/) urls[name] = $2
			else if ($1 ~ /\.branch$/) branches[name] = $2
			else {
				if (paths[$2]++) exit 1
				if ("/" $2 == "/" ENVIRON["PONT_SUBMODULE_PATH"]) match_name = name
			}
		}
		END {
			if (!(match_name in urls)) exit 1
			printf "%s\t%s\t%s\n", match_name, urls[match_name], branches[match_name]
		}
	' -C "$1" config -z --file .gitmodules --get-regexp '^submodule\..*\.(path|url|branch)$'
}

pont_git_value() {
	ps_repo=$1
	shift
	ps_value=$(pont_git -C "$ps_repo" config "$@" && printf .) || {
		[ "$?" -eq 1 ] && return 0
		return 1
	}
	ps_value=${ps_value%?.}
	case $2 in
		submodule.*.branch) [ -n "$ps_value" ] || return 1 ;;
	esac
	case $ps_value in
		*[[:cntrl:]]*) return 1 ;;
	esac
	printf '%s\n' "$ps_value"
}

pont_check_branch() {
	case $2 in
		'' | .) return 0 ;;
		-* | HEAD) return 1 ;;
	esac
	pont_git -C "$1" check-ref-format "refs/heads/$2"
}

pont_with_submodule() {
	ps_checkout=$(pont_checkout_path "$1" "$2") || return 1
	if [ -e "$ps_checkout/.git" ] || [ -L "$ps_checkout/.git" ]; then
		pont_checkout_root "$ps_checkout" >/dev/null || return 1
	fi
	ps_declaration=$(pont_submodule_declaration "$1" "$2") || return 1
	IFS="$(printf '\t')" read -r ps_name ps_url ps_tracking <<EOF || return 1
$ps_declaration
EOF
	pont_check_branch "$1" "$ps_tracking" || return 1
	ps_override=$(pont_git_value "$1" --get "submodule.$ps_name.branch") || return 1
	if [ -n "$ps_override" ]; then
		pont_check_branch "$1" "$ps_override" || return 1
		ps_tracking=$ps_override
	fi
	if [ "$ps_tracking" = . ]; then
		ps_tracking=$(pont_git -C "$1" symbolic-ref --quiet HEAD) || {
			log_error "Submodule $ps_name tracks '.', but superproject HEAD is detached"
			return 1
		}
		case $ps_tracking in
			refs/heads/?*) ps_tracking=${ps_tracking#refs/heads/} ;;
			*) return 1 ;;
		esac
		pont_check_branch "$1" "$ps_tracking" || return 1
	fi
	"$3" "$2" "$ps_checkout" "$ps_tracking" "$ps_name" "$ps_url"
}
