#!/bin/sh

pont_pull_git() {
	as_user git -c submodule.recurse=false "$@"
}

pont_pull_list_gitlinks() {
	(
		pp_lg_repo=$1
		shift
		pp_lg_tmp=$(mktemp) || exit 1
		trap 'rm -f -- "$pp_lg_tmp"' EXIT
		trap 'trap "" HUP INT TERM; rm -f -- "$pp_lg_tmp"; exit 1' HUP INT TERM
		pont_pull_git -C "$pp_lg_repo" ls-files -z --stage "$@" \
			>"$pp_lg_tmp" || exit 1
		tr '\0' '\n' <"$pp_lg_tmp" | awk '
			/^160000 / {
				tab = index($0, "\t")
				if (tab > 0) print substr($0, tab + 1)
			}
		'
	)
}

pont_pull_submodule_name() {
	pp_sn_entries=$(pont_pull_git -C "$1" config --file .gitmodules \
		--get-regexp '^submodule\..*\.path$' 2>/dev/null) || return 1
	printf '%s\n' "$pp_sn_entries" | PONT_PULL_TARGET="$2" awk '
		BEGIN {
			target = ENVIRON["PONT_PULL_TARGET"]
			prefix = "submodule."
			suffix = ".path " target
			plen = length(prefix)
			slen = length(suffix)
			found = 0
		}
		{
			if (substr($0, 1, plen) == prefix &&
				length($0) > plen + slen &&
				substr($0, length($0) - slen + 1) == suffix) {
				print substr($0, plen + 1, length($0) - plen - slen)
				found = 1
				exit 0
			}
		}
		END { if (!found) exit 1 }
	'
}

pont_pull_matches_active_spec() {
	pp_mas_repo=$1
	pp_mas_path=$2
	pp_mas_specs=$(pont_pull_git -C "$pp_mas_repo" config --get-all \
		submodule.active 2>/dev/null) || return 1
	(
		set -f
		set --
		while IFS= read -r pp_mas_spec; do
			[ -n "$pp_mas_spec" ] || continue
			set -- "$@" "$pp_mas_spec"
		done <<EOF
$pp_mas_specs
EOF
		[ "$#" -gt 0 ] || exit 1
		pp_mas_matched=$(pont_pull_list_gitlinks "$pp_mas_repo" -- "$@") ||
			exit 2
		printf '%s\n' "$pp_mas_matched" | grep -qxF -- "$pp_mas_path"
	)
}

pont_pull_is_skipped() {
	pp_sk_active=$(pont_pull_git -C "$1" config --type=bool --get \
		"submodule.$2.active" 2>/dev/null) || pp_sk_active=
	if [ "$pp_sk_active" = false ]; then
		return 0
	elif [ -z "$pp_sk_active" ]; then
		pp_sk_specs=$(pont_pull_git -C "$1" config --get-all \
			submodule.active 2>/dev/null) || pp_sk_specs=
		if [ -n "$pp_sk_specs" ]; then
			pp_sk_rc=0
			pont_pull_matches_active_spec "$1" "$3" || pp_sk_rc=$?
			if [ "$pp_sk_rc" -eq 2 ]; then
				log_error "Invalid submodule.active pathspec in $1"
				return 2
			elif [ "$pp_sk_rc" -ne 0 ]; then
				return 0
			fi
		fi
	fi
	pp_sk_update=$(pont_pull_git -C "$1" config --get \
		"submodule.$2.update" 2>/dev/null) || pp_sk_update=
	if [ -z "$pp_sk_update" ]; then
		pp_sk_update=$(pont_pull_git -C "$1" config --file .gitmodules \
			--get "submodule.$2.update" 2>/dev/null) || pp_sk_update=
	fi
	[ "$pp_sk_update" = none ] && return 0
	return 1
}

pont_pull_config_branch() {
	pp_cb_branch=$(pont_pull_git -C "$1" config --get \
		"submodule.$2.branch" 2>/dev/null) || pp_cb_branch=
	if [ -z "$pp_cb_branch" ]; then
		pp_cb_branch=$(pont_pull_git -C "$1" config --file .gitmodules \
			--get "submodule.$2.branch" 2>/dev/null) || pp_cb_branch=
	fi
	if [ "$pp_cb_branch" = . ]; then
		if ! pp_cb_branch=$(pont_pull_git -C "$1" symbolic-ref --quiet --short HEAD 2>/dev/null); then
			log_error "Submodule $2 tracks '.', but superproject HEAD is detached"
			return 1
		fi
	fi
	printf '%s\n' "$pp_cb_branch"
}

pont_pull_remote_name() {
	pp_rn_remote=
	if [ -n "$2" ]; then
		pp_rn_remote=$(pont_pull_git -C "$1" config --get \
			"branch.$2.remote" 2>/dev/null) || pp_rn_remote=
		[ "$pp_rn_remote" = . ] && pp_rn_remote=
	fi
	printf '%s\n' "${pp_rn_remote:-origin}"
}

pont_pull_remote_branch() {
	pp_rb_ls=$(pont_pull_git -C "$1" ls-remote --symref -- "$2" HEAD \
		2>/dev/null) || pp_rb_ls=
	if [ -n "$pp_rb_ls" ]; then
		pp_rb_ref=$(printf '%s\n' "$pp_rb_ls" | awk '
			$1 == "ref:" && $3 == "HEAD" &&
				substr($2, 1, 11) == "refs/heads/" {
				print substr($2, 12)
				exit 0
			}
		')
		if [ -n "$pp_rb_ref" ]; then
			printf '%s\n' "$pp_rb_ref"
			return 0
		fi
	fi
	pp_rb_ref=$(pont_pull_git -C "$1" symbolic-ref --quiet \
		"refs/remotes/$2/HEAD" 2>/dev/null) || return 1
	case "$pp_rb_ref" in
		"refs/remotes/$2/"*) printf '%s\n' "${pp_rb_ref#"refs/remotes/$2/"}" ;;
		*) return 1 ;;
	esac
}

pont_pull_fetch_target() {
	pp_ft_sub=$1
	pp_ft_path=$2
	pp_ft_branch=$3
	pp_ft_remote=$(pont_pull_remote_name "$pp_ft_sub" "$pp_ft_branch")
	if [ -z "$pp_ft_branch" ]; then
		pp_ft_branch=$(pont_pull_remote_branch "$pp_ft_sub" "$pp_ft_remote") || {
			log_error \
				"Submodule $pp_ft_path has no resolvable branch on $pp_ft_remote"
			return 1
		}
	fi
	if ! pont_pull_git -C "$pp_ft_sub" fetch -- "$pp_ft_remote" \
		"+refs/heads/$pp_ft_branch:refs/remotes/$pp_ft_remote/$pp_ft_branch"; then
		log_error \
			"Failed to fetch $pp_ft_remote/$pp_ft_branch for $pp_ft_path"
		return 1
	fi
	pp_ft_ref="refs/remotes/$pp_ft_remote/$pp_ft_branch"
	if ! pont_pull_git -C "$pp_ft_sub" rev-parse --verify --quiet \
		"${pp_ft_ref}^{commit}" >/dev/null 2>&1; then
		log_error \
			"Remote branch $pp_ft_remote/$pp_ft_branch not found for $pp_ft_path"
		return 1
	fi
}

pont_pull_in_progress() {
	pp_ip_dir=$(pont_pull_git -C "$1" rev-parse --path-format=absolute \
		--git-dir 2>/dev/null) || return 2
	for pp_ip_mark in rebase-merge rebase-apply BISECT_LOG sequencer \
		MERGE_HEAD CHERRY_PICK_HEAD REVERT_HEAD; do
		if [ -e "$pp_ip_dir/$pp_ip_mark" ]; then
			printf '%s\n' "$pp_ip_mark"
			return 0
		fi
	done
	return 1
}

pont_pull_attach_branch() {
	pp_ab_sub=$1
	pp_ab_path=$2
	pp_ab_remote=$3
	pp_ab_branch=$4
	pp_ab_check_head=${5:-1}
	pp_ab_ref="refs/remotes/$pp_ab_remote/$pp_ab_branch"
	if [ "$pp_ab_check_head" -eq 1 ]; then
		if ! pont_pull_git -C "$pp_ab_sub" rev-parse --verify --quiet \
			'HEAD^{commit}' >/dev/null 2>&1; then
			log_error "Submodule $pp_ab_path has no readable HEAD"
			return 1
		fi
		if ! pont_pull_git -C "$pp_ab_sub" merge-base --is-ancestor \
			HEAD "$pp_ab_ref" 2>/dev/null; then
			log_error \
				"Submodule $pp_ab_path detached HEAD diverges from $pp_ab_remote/$pp_ab_branch"
			return 1
		fi
	fi
	if pont_pull_git -C "$pp_ab_sub" show-ref --verify --quiet \
		"refs/heads/$pp_ab_branch"; then
		if ! pont_pull_git -C "$pp_ab_sub" merge-base --is-ancestor \
			"refs/heads/$pp_ab_branch" "$pp_ab_ref" 2>/dev/null; then
			log_error \
				"Submodule $pp_ab_path branch $pp_ab_branch has unpushed commits"
			return 1
		fi
	fi
	if ! pont_pull_git -C "$pp_ab_sub" checkout --no-track \
		-B "$pp_ab_branch" "$pp_ab_ref"; then
		log_error "Failed to attach submodule $pp_ab_path to $pp_ab_branch"
		return 1
	fi
	if ! pont_pull_git -C "$pp_ab_sub" config \
		"branch.$pp_ab_branch.remote" "$pp_ab_remote" ||
		! pont_pull_git -C "$pp_ab_sub" config \
			"branch.$pp_ab_branch.merge" "refs/heads/$pp_ab_branch"; then
		log_error "Failed to configure tracking for $pp_ab_path on $pp_ab_branch"
		return 1
	fi
}

pont_pull_init_submodule() {
	pp_is_repo=$1
	pp_is_path=$2
	pp_is_sub="$pp_is_repo/$pp_is_path"
	pp_is_branch=$3
	if ! pont_pull_git -C "$pp_is_repo" submodule update --init --remote \
		-- ":(literal)$pp_is_path"; then
		if [ -z "$pp_is_branch" ] || [ ! -e "$pp_is_sub/.git" ]; then
			log_error "Failed to initialize submodule $pp_is_path"
			return 1
		fi
	fi
	if [ ! -e "$pp_is_sub/.git" ]; then
		log_error "Submodule $pp_is_path has no git directory after init"
		return 1
	fi
	pont_pull_fetch_target "$pp_is_sub" "$pp_is_path" "$pp_is_branch" ||
		return 1
	pont_pull_attach_branch "$pp_is_sub" "$pp_is_path" \
		"$pp_ft_remote" "$pp_ft_branch" 0
}

pont_pull_update_submodule() {
	pp_us_sub=$1
	pp_us_path=$2
	pp_us_branch=$3
	pp_us_rc=0
	pp_us_mark=$(pont_pull_in_progress "$pp_us_sub") || pp_us_rc=$?
	if [ "$pp_us_rc" -eq 0 ]; then
		log_error \
			"Submodule $pp_us_path has an operation in progress ($pp_us_mark)"
		return 1
	elif [ "$pp_us_rc" -ne 1 ]; then
		log_error "Submodule $pp_us_path has an unreadable git directory"
		return 1
	fi
	pp_us_cur_rc=0
	pp_us_cur=$(pont_pull_git -C "$pp_us_sub" symbolic-ref --quiet \
		--short HEAD 2>/dev/null) || pp_us_cur_rc=$?
	if [ "$pp_us_cur_rc" -ne 0 ] && [ "$pp_us_cur_rc" -ne 1 ]; then
		log_error "Failed to read HEAD of submodule $pp_us_path"
		return 1
	fi
	pont_pull_fetch_target "$pp_us_sub" "$pp_us_path" "$pp_us_branch" ||
		return 1
	if [ "$pp_us_cur_rc" -eq 1 ]; then
		pont_pull_attach_branch "$pp_us_sub" "$pp_us_path" \
			"$pp_ft_remote" "$pp_ft_branch" 1
		return $?
	fi
	if [ "$pp_us_cur" != "$pp_ft_branch" ]; then
		log_error \
			"Submodule $pp_us_path is on branch $pp_us_cur, expected $pp_ft_branch"
		return 1
	fi
	if ! pont_pull_git -C "$pp_us_sub" merge --ff-only -- "$pp_ft_ref"; then
		log_error \
			"Failed to fast-forward submodule $pp_us_path on $pp_ft_branch"
		return 1
	fi
}

pont_pull_one_submodule() {
	pp_os_repo=$1
	pp_os_path=$2
	pp_os_name=$(pont_pull_submodule_name "$pp_os_repo" "$pp_os_path") || {
		log_error "Submodule $pp_os_path is missing from .gitmodules"
		return 1
	}
	pp_os_skip_rc=0
	pont_pull_is_skipped "$pp_os_repo" "$pp_os_name" "$pp_os_path" ||
		pp_os_skip_rc=$?
	if [ "$pp_os_skip_rc" -eq 0 ]; then
		log_trace "Skipping inactive or update=none submodule $pp_os_path"
		return 0
	elif [ "$pp_os_skip_rc" -eq 2 ]; then
		return 1
	fi
	pp_os_branch=$(pont_pull_config_branch "$pp_os_repo" "$pp_os_name") ||
		return 1
	if [ -e "$pp_os_repo/$pp_os_path/.git" ]; then
		pont_pull_update_submodule "$pp_os_repo/$pp_os_path" \
			"$pp_os_path" "$pp_os_branch"
	else
		pont_pull_init_submodule "$pp_os_repo" "$pp_os_path" "$pp_os_branch"
	fi
}

pont_pull_dotfiles() {
	pp_repo=$1
	log_trace "Performing git pull on DOTFILES_HOME ($pp_repo)"
	if [ ! -e "$pp_repo/.git" ]; then
		log_error "DOTFILES_HOME ($pp_repo) is not a git repository"
		return 1
	fi
	if ! pont_pull_git -C "$pp_repo" pull --ff-only; then
		log_error "Failed to pull $pp_repo"
		return 1
	fi
	pp_links=$(pont_pull_list_gitlinks "$pp_repo") || {
		log_error "Failed to list submodules in $pp_repo"
		return 1
	}
	[ -n "$pp_links" ] || return 0
	pp_failed=0
	while IFS= read -r pp_path <&3; do
		[ -n "$pp_path" ] || continue
		pont_pull_one_submodule "$pp_repo" "$pp_path" 3<&- || pp_failed=1
	done 3<<EOF
$pp_links
EOF
	return "$pp_failed"
}
