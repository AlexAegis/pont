#!/bin/sh
#                                  /$$
#                                 | $$
#   /$$$$$$   /$$$$$$  /$$$$$$$  /$$$$$$
#  /$$__  $$ /$$__  $$| $$__  $$|_  $$_/
# | $$  \ $$| $$  \ $$| $$  \ $$  | $$
# | $$  | $$| $$  | $$| $$  | $$  | $$ /$$
# | $$$$$$$/|  $$$$$$/| $$  | $$  |  $$$$/
# | $$____/  \______/ |__/  |__/   \___/
# | $$
# | $$
# |__/
#
#                - The dotmodule manager
#
# Copyright (c) 2020-2026 Győri Sándor (AlexAegis) <alexaegis@pm.me>
#
# Permission is hereby granted, free of charge, to any person obtaining a copy
# of this software and associated documentation files (the "Software"), to deal
# in the Software without restriction, including without limitation the rights
# to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
# copies of the Software, and to permit persons to whom the Software is
# furnished to do so, subject to the following conditions:
#
# The above copyright notice and this permission notice shall be included in all
# copies or substantial portions of the Software.
#
# THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
# IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
# FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
# AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
# LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
# OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
# SOFTWARE.
#

C_RESET=$(printf '\033[0m')
C_RED=$(printf '\033[0;31m')
C_GREEN=$(printf '\033[0;32m')
C_YELLOW=$(printf '\033[0;33m')
C_BLUE=$(printf '\033[0;34m')
C_CYAN=$(printf '\033[0;36m')

# Make all the variables (except IFS) in this script available to the subshells
set -a

is_installed() {
	# explicit check of wsl and systemd pairings
	if [ "$1" = "systemctl" ] && [ "$wsl" ]; then
		return 1
	fi
	command -v "$1" 2>/dev/null 1>/dev/null
}

get_home() {
	(
		unset IFS
		# shellcheck source=/dev/null
		. "$pont_lib_location/home.sh"
		pont_get_home
	)
}

# Sets sudo_flavor to sudo-rs or sudo, if it is not set yet
read_sudo_flavor() {
	[ "$sudo_flavor" ] && return
	case $(sudo --version 2>/dev/null) in
		sudo-rs*) sudo_flavor=sudo-rs ;;
		*) sudo_flavor=sudo ;;
	esac
}

# Same as sudo -E, but also works with sudo-rs, which ignores -E
sudo_with_environment() {
	read_sudo_flavor
	if [ "$sudo_flavor" = sudo-rs ]; then
		sudo --preserve-env="$(sudo_kept_variables)" "$@"
	else
		sudo --preserve-env="PATH" -E "$@"
	fi
}

# Runs a command as the user who ran sudo, with the home of that user
sudo_as_user() {
	# shellcheck disable=SC2016
	sudo_with_environment -u "$SUDO_USER" /bin/sh -c \
		'HOME=$1 && export HOME && shift && exec "$@"' sh "$user_home" "$@"
}

# Runs a command as the user who ran sudo, or as pont without sudo
as_user() {
	if [ "$SUDO_USER" ]; then
		sudo_as_user "$@"
	else
		"$@"
	fi
}

# Runs /bin/sh with the arguments as the user who ran sudo. The shell gets the
# SUDO_USER, SUDO_UID and SUDO_GID of pont, which sudo replaces.
condition_as_user() {
	sudo_as_user env SUDO_USER="$SUDO_USER" SUDO_UID="${SUDO_UID-}" \
		SUDO_GID="${SUDO_GID-}" /bin/sh "$@"
}

# Runs the script $2 through the sudo function $1 with pont's SUDO_ variables
sudo_script() {
	if [ "$SUDO_USER" ]; then
		# shellcheck disable=SC2016
		"$1" /bin/sh -c 'SUDO_USER=$1 SUDO_UID=$2 SUDO_GID=$3 &&
export SUDO_USER SUDO_UID SUDO_GID && exec "$4"' sh "$SUDO_USER" \
			"${SUDO_UID-}" "${SUDO_GID-}" "$2"
	else
		"$1" "$2"
	fi
}

# Exported variables that sudo -E would keep, as a comma-separated list. The
# patterns below are sudo's default env_delete and env_check lists, plus USER,
# LOGNAME and SUDO_*, which sudo sets itself.
sudo_kept_variables() {
	awk 'BEGIN {
		for (name in ENVIRON) {
			value = ENVIRON[name]
			if (name !~ /^[A-Za-z_][A-Za-z0-9_]*$/ ||
				name ~ /^(USER|LOGNAME|SUDO_[A-Za-z0-9_]*)$/ ||
				name ~ /^(LD_|_RLD)/ ||
				name ~ /^(IFS|CDPATH|LOCALDOMAIN|RES_OPTIONS|HOSTALIASES)$/ ||
				name ~ /^(NLSPATH|PATH_LOCALE|TERMINFO|TERMINFO_DIRS)$/ ||
				name ~ /^(TERMPATH|TERMCAP|ENV|BASH_ENV|PS4|GLOBIGNORE)$/ ||
				name ~ /^(BASHOPTS|SHELLOPTS|JAVA_TOOL_OPTIONS|FPATH)$/ ||
				name ~ /^(PERLIO_DEBUG|PERLLIB|PERL5LIB|PERL5OPT|PERL5DB)$/ ||
				name ~ /^(NULLCMD|READNULLCMD|ZDOTDIR|TMPPREFIX|RUBYLIB)$/ ||
				name ~ /^(RUBYOPT|PYTHONHOME|PYTHONPATH|PYTHONINSPECT)$/ ||
				name ~ /^(PYTHONUSERBASE)$/ ||
				value ~ /^\(\)/ ||
				(name ~ /^(COLORTERM|LANG|LANGUAGE|LINGUAS|TERM|LC_.*)$/ &&
					value ~ /[\/%]/) ||
				(name == "TZ" && (value ~ /\.\./ || (value ~ /^:?\// &&
					value !~ /^:?\/usr\/share\/zoneinfo\//))))
				continue
			names = names separator name
			separator = ","
		}
		print names
	}'
}

# A name without a slash is in the current folder or, in bash, was found
# through PATH. Keep the case out of $(...): bash 3.2 ends $(...) at the ) of
# a case pattern.
script_folder=.
case $0 in
	*/*) script_folder=${0%/*} ;;
	*)
		if ! [ -e "$0" ] && script_path=$(command -v -- "$0"); then
			case $script_path in */*) script_folder=${script_path%/*} ;; esac
		fi
		;;
esac
script_location=$(
	CDPATH='' cd -- "${script_folder:-/}" || exit
	pwd
)
# if it has been installed
set +a
unset pont_lib_location
lib_dir=$(CDPATH='' cd -P -- "${script_folder:-/}" && pwd -P && printf .) ||
	exit 1
lib_dir=${lib_dir%?.}
lib_file=${lib_dir%/}/${0##*/}
lib_hops=40
while [ "$lib_hops" -gt 0 ] && [ -L "$lib_file" ]; do
	lib_hops=$((lib_hops - 1))
	lib_parent=${lib_file%/*}
	lib_dir=$(CDPATH='' cd -P -- "${lib_parent:-/}" && pwd -P && printf .) ||
		exit 1
	lib_dir=${lib_dir%?.}
	lib_link=$(readlink "$lib_file" && printf .) || exit 1
	lib_link=${lib_link%?.}
	case $lib_link in
		/*) lib_file=$lib_link ;;
		*) lib_file=${lib_dir%/}/$lib_link ;;
	esac
done
[ ! -L "$lib_file" ] || exit 1
lib_parent=${lib_file%/*}
lib_dir=$(CDPATH='' cd -P -- "${lib_parent:-/}" && pwd -P && printf .) || exit 1
lib_dir=${lib_dir%?.}
pont_lib_location=${lib_dir%/}/lib
unset script_folder script_path lib_file lib_parent lib_dir lib_link lib_hops
set -a
if [ -L "$script_location/pont" ]; then
	script_link_location=$(readlink "$script_location/pont")
	if ! [ "${script_link_location#\/}" = "$script_link_location" ]; then
		# absolute link
		script_location="$script_link_location"
	else
		# relative link
		script_location="$script_location/$script_link_location"
	fi
	script_location=${script_location%\/*} # cut filename
fi

# Environment
user_home=$(get_home) || exit 1
uname_result="$(uname -s)"

case "${uname_result}" in
	Linux*) os_type="linux" ;;
	Darwin*) os_type="mac" ;;
	CYGWIN* | MINGW32* | MSYS* | MINGW*) os_type="windows" ;;
	FreeBSD*) os_type="freebsd" ;;
	*) os_type="unknown:${uname_result}" ;;
esac

# Normalize XDG variables according to the spec (Set it only if absent)
XDG_CONFIG_HOME=${XDG_CONFIG_HOME:-"$user_home/.config"}
XDG_CACHE_HOME=${XDG_CACHE_HOME:-"$user_home/.cache"}
XDG_DATA_HOME=${XDG_DATA_HOME:-"$user_home/.local/share"}
XDG_STATE_HOME=${XDG_STATE_HOME:-"$user_home/.local/state"}
XDG_RUNTIME_DIR=${XDG_RUNTIME_DIR:-"$user_home/.cache/run"}
XDG_BIN_HOME=${XDG_BIN_HOME:-"$user_home/.local/bin"}

# Environmental config

## This where the packages will be stowed to. Can also be set with -t
PONT_TARGET=${PONT_TARGET:-"$user_home"}
## By default, assume this script is two levels in the dotfiles folder
DOTFILES_HOME=${DOTFILES_HOME:-"$script_location/../.."}
DOTFILES_HOME=$(cd "$DOTFILES_HOME" 2>/dev/null && pwd) || {
	echo "DOTFILES_HOME is not accessible: $DOTFILES_HOME" >&2
	exit 1
}
# TODO: Support multiple folders $IFS separated, quote them
PONT_MODULES_HOME=${PONT_MODULES_HOME:-"$DOTFILES_HOME/modules"}
PONT_PRESETS_HOME=${PONT_PRESETS_HOME:-"$DOTFILES_HOME/presets"}
PONT_TEMPLATE_HOME=${PONT_TEMPLATE_HOME:-"$DOTFILES_HOME/template"}

# Config
PONT_LOG_LEVEL=${PONT_LOG_LEVEL:-1}
PONT_CONFIG_FLAG=${PONT_CONFIG_FLAG:-0}
PONT_DRY_FLAG=${PONT_DRY_FLAG:-0}
PONT_FORCE_FLAG=${PONT_FORCE_FLAG:-0}
PONT_NO_BASE_FLAG=${PONT_NO_BASE_FLAG:-0}
PONT_ROOT_FLAG=${PONT_ROOT_FLAG:-1}
PONT_PACKAGE_MANAGER_SCRIPTS_FLAG=${PONT_PACKAGE_MANAGER_SCRIPTS_FLAG:-}
PONT_PACKAGE_MANAGERS=${PONT_PACKAGE_MANAGERS:-"pacman aura paru yay apt \
apt-get xbps-install emerge brew pkg yum dnf zypper choco winget scoop"}
PONT_SCRIPTS_ENABLED=${PONT_SCRIPTS_ENABLED:-1}
PONT_MAKE_ENABLED=${PONT_MAKE_ENABLED:-1}
PONT_PRESET_EXTENSION=${PONT_PRESET_EXTENSION:-".preset"}
PONT_HASHFILE_NAME=${PONT_HASHFILE_NAME:-".tarhash"}
PONT_HASH_HOME=${PONT_HASH_HOME:-}
PONT_DEPRECATIONFILE_NAME=${PONT_DEPRECATIONFILE_NAME:-".deprecated"}
PONT_DEPENDENCIESFILE_NAME=${PONT_DEPENDENCIESFILE_NAME:-".dependencies"}
PONT_CONDITIONFILE_NAME=${PONT_CONDITIONFILE_NAME:-".condition"}
PONT_CLASHFILE_NAME=${PONT_CLASHFILE_NAME:-".clash"}
PONT_TAGSFILE_NAME=${PONT_TAGSFILE_NAME:-".tags"}
PONT_DEFAULT_EXPANSION_ACTION=${PONT_DEFAULT_EXPANSION_ACTION:-"action_expand_none"}
PONT_CLEAN_SYMLINKS=${PONT_CLEAN_SYMLINKS:-0}
PONT_FIX_PERMISSIONS=${PONT_FIX_PERMISSIONS:-0}

HASH_COMMAND=
if is_installed sha1sum; then
	HASH_COMMAND="sha1sum"
elif is_installed shasum; then
	HASH_COMMAND="shasum"
fi

if [ -z "$HASH_COMMAND" ]; then
	echo 'No hasher available: sha1sum or shasum' >&2
	exit 1
fi

## Precalculated environmental variables for modules

# OS
linux=$(if [ "$os_type" = "linux" ]; then echo 1; fi)
export linux
mac=$(if [ "$os_type" = "mac" ]; then echo 1; fi)
export mac
windows=$(if [ "$os_type" = "windows" ]; then echo 1; fi)
export windows
bsd=$(if [ "$os_type" = "freebsd" ]; then echo 1; fi)
export bsd

wsl=$(if grep -qEi "(Microsoft|WSL)" /proc/version \
	2>/dev/null 1>/dev/null; then echo 1; fi)
export wsl
# wsl is always headless, others should be configured in pontrc
headless=$wsl
export headless
# Package manager
pacman=$(if is_installed pacman; then echo 1; fi)
export pacman
apt=$(if is_installed apt; then echo 1; fi)
export apt
xbps=$(if is_installed xbps-install; then echo 1; fi)
export xbps
emerge=$(if is_installed emerge; then echo 1; fi)
export emerge
# Init system
sysctl=$(if is_installed sysctl; then echo 1; fi)
export sysctl
systemctl=$(if is_installed systemctl; then echo 1; fi)
export systemctl
systemd=$systemctl # alias
export systemd
openrc=$(if is_installed rc-service; then echo 1; fi)
export openrc
# other features
if is_installed ldd; then
	pam=$(if ldd /bin/su | grep -q pam; then echo 1; fi)
fi
export pam
# Distribution
# ! May not be available on some systems
distribution=$(grep "^NAME" /etc/os-release 2>/dev/null | grep -oh "=.*" |
	tr -d '="')
export distribution
# It uses if and not && because when using && a new line would
# return on false evaluation. `If` captures the output of test
alarm=$(if [ "$distribution" = 'Arch Linux ARM' ]; then echo 1; fi)
export alarm
archx86=$(if [ "$distribution" = 'Arch Linux' ]; then echo 1; fi)
export archx86
arch=$(if [ "$alarm" ] || [ "$archx86" ]; then echo 1; fi)
export arch
gentoo=$(if [ "$distribution" = 'Gentoo' ]; then echo 1; fi)
export gentoo
void=$(if [ "$distribution" = 'Void Linux' ]; then echo 1; fi)
export void
debian=$(if [ "$distribution" = 'Debian GNU/Linux' ]; then echo 1; fi)
export debian
ubuntu=$(if [ "$distribution" = 'Ubuntu' ]; then echo 1; fi)
export ubuntu
fedora=$(if [ "$distribution" = 'Fedora' ]; then echo 1; fi)
export fedora

set +a

_pont_active_tmp=
cleanup_active_tmp() {
	[ "$_pont_active_tmp" ] && rm -rf -- "$_pont_active_tmp"
	_pont_active_tmp=
}
trap 'trap "" HUP INT TERM; cleanup_active_tmp' EXIT
trap 'trap "" HUP INT TERM; cleanup_active_tmp; exit 1' HUP INT TERM

source_config_file() {
	_scf_path=$1
	_scf_pwd=$PWD
	case $- in *e*) _scf_e=1 ;; *) _scf_e= ;; esac
	case $- in *u*) _scf_u=1 ;; *) _scf_u= ;; esac
	case $- in *f*) _scf_f=1 ;; *) _scf_f= ;; esac
	set --
	unset IFS
	set -a
	# shellcheck source=/dev/null
	. "$_scf_path"
	set +a
	if [ "$_scf_e" ]; then set -e; else set +e; fi
	if [ "$_scf_u" ]; then set -u; else set +u; fi
	if [ "$_scf_f" ]; then set -f; else set +f; fi
	cd "$_scf_pwd" || true
}

load_config_files() {
	for _lcf_file in "$@"; do
		_lcf_path=$_lcf_file
		case $_lcf_path in
			*/*) ;;
			*) _lcf_path="./$_lcf_path" ;;
		esac
		if [ ! -f "$_lcf_path" ] || [ ! -r "$_lcf_path" ]; then
			die "Invalid config file: $_lcf_file"
		fi
	done
	for _lcf_default in "$XDG_CONFIG_HOME/pont/pontrc" \
		"$XDG_CONFIG_HOME/pontrc" "$user_home/.pontrc"; do
		[ -e "$_lcf_default" ] && source_config_file "$_lcf_default"
	done
	for _lcf_file in "$@"; do
		_lcf_path=$_lcf_file
		case $_lcf_path in
			*/*) ;;
			*) _lcf_path="./$_lcf_path" ;;
		esac
		source_config_file "$_lcf_path"
	done
	_pont_active_tmp=
	case $PONT_HASH_HOME in
		'' | /*) ;;
		*)
			echo "PONT_HASH_HOME has to be an absolute path: $PONT_HASH_HOME" >&2
			exit 1
			;;
	esac
	all_modules=
	all_presets=
	all_installed_modules=
	all_outdated_modules=
	all_deprecated_modules=
	all_tags=
	yank_target=
	sudo_flavor=
	resolved=
	expanded_presets=
	entries_selected=
	unset final_module_list
	expand_abstract_only=
	failed_modules=0
	execution_queue=
	[ ! "$SUDO_USER" ] || read_sudo_flavor
}

## Internal functions

is_deprecated() {
	# TODO: Implement conditional deprecation
	[ -e "$PONT_MODULES_HOME/$1/$PONT_DEPRECATIONFILE_NAME" ]
}

# A module name is a direct child folder of PONT_MODULES_HOME
is_module_name() {
	case $1 in
		'' | */* | *\\* | . | ..) return 1 ;;
	esac
	[ -d "$PONT_MODULES_HOME/$1" ]
}

# Prints $1 as a pattern of find -name or tar --exclude that matches only $1
literal_pattern() {
	printf '%s\n' "$1" | sed 's/[][*?\\]/\\&/g'
}

# awk code that sets line to the current line without its comment and without
# spaces, tabs and carriage returns at either end. As in sh, a comment starts at
# a # that starts a word outside quotes and substitutions. Every reader of
# entry, tag and condition lines starts its awk program with it.
# shellcheck disable=SC2016
awk_normalize_line='
function pont_uncommented(text,    i, char, quote, previous, depth) {
	if (!index(text, "#")) return text
	previous = " "
	for (i = 1; i <= length(text); i++) {
		char = substr(text, i, 1)
		if (quote == "\047") {
			if (char == quote) quote = ""
		} else if (char == "\\") {
			i++
		} else if (quote != "") {
			if (char == quote) quote = ""
		} else if (char == "\047" || char == "\"" || char == "\140") {
			quote = char
		} else if ((char == "(" || char == "{") && (previous == "$" || depth)) {
			depth++
		} else if ((char == ")" || char == "}") && depth) {
			depth--
			char = "x"
		} else if (char == "#" && !depth && previous ~ /[ \t;&|()<>]/) {
			return substr(text, 1, i - 1)
		}
		previous = char
	}
	return text
}
{
	line = pont_uncommented($0)
	sub(/^[ \t\r]+/, "", line)
	sub(/[ \t\r]+$/, "", line)
}'
# awk program that prints each line that awk_normalize_line does not empty
awk_print_normalized_lines="$awk_normalize_line"'
line != "" { print line }'

module_exists() {
	[ ! "$all_modules" ] && get_all_modules
	printf '%s\n' "$all_modules" | grep -qxF -- "$1"
}

get_all_modules() {
	all_modules=$(find "$PONT_MODULES_HOME/" -maxdepth 1 -mindepth 1 \
		-type d | sed 's|.*/||' | sort)
}

get_all_presets() {
	_gap_extension=$PONT_PRESET_EXTENSION
	export _gap_extension
	all_presets=$(find "$PONT_PRESETS_HOME/" -mindepth 1 -type f \
		-name "*$(literal_pattern "$PONT_PRESET_EXTENSION")" | awk '{
			sub(/.*\//, "")
			print substr($0, 1, length($0) - length(ENVIRON["_gap_extension"]))
		}' | sort)
}

get_all_installed_modules() {
	if [ "$PONT_HASH_HOME" ]; then
		[ ! "$all_modules" ] && get_all_modules
		all_installed_modules=$(find "$PONT_HASH_HOME" -maxdepth 1 \
			-mindepth 1 -type f -name "*$PONT_HASHFILE_NAME" -size +0c \
			2>/dev/null | sed 's|.*/||' |
			while IFS= read -r _hashfile; do
				_module=${_hashfile%"$PONT_HASHFILE_NAME"}
				module_exists "$_module" && printf '%s\n' "$_module"
			done | sort)
	else
		# shellcheck disable=SC2016 # a sed expression
		all_installed_modules=$(find "$PONT_MODULES_HOME" -maxdepth 2 \
			-mindepth 2 -type f -name "$PONT_HASHFILE_NAME" -size +0c |
			sed -E 's_^.*/([^/]*)/[^/]*$_\1_g' | sort)
	fi
}

# Prints each argument that is an installed module with changed files
echo_outdated_modules() {
	while [ "$1" ]; do
		if [ -e "$(hashfile_of "$1")" ]; then
			fresh_hash="$(do_hash "$1")"
			old_hash="$(cat "$(hashfile_of "$1")")"
			[ "$fresh_hash" != "$old_hash" ] && printf '%s\n' "$1"
		fi
		shift
	done
}

echo_all_outdated_modules() {
	[ ! "$all_modules" ] && get_all_modules
	call_with_lines echo_outdated_modules "$all_modules"
}

get_all_outdated_modules() {
	all_outdated_modules=$(echo_all_outdated_modules)
}

get_all_deprecated_modules() {
	#shellcheck disable=SC2016
	all_deprecated_modules=$(find "$PONT_MODULES_HOME"/*/ -maxdepth 1 \
		-mindepth 1 -type f -name "$PONT_DEPRECATIONFILE_NAME" |
		sed -E 's_^.*/([^/]*)/[^/]*$_\1_g' | sort)
}

get_all_tags() {
	all_tags=$(awk_tags_files "$awk_print_normalized_lines" | sort | uniq)
}

rename_module() {
	# $1 from
	# $2 to
	log_info "Rename module $1 to $2"
	# TODO: Check if from exists, fail if not
	# TODO: Check if to exists, fail if is
	# TODO: Rename module folder,
	# TODO: Rename all packages ending inside it
	# TODO: rename all references in dependency files, presets
	# TODO: expand it to tags and presets
	# TODO: reinstall if it was installed
	echo "Not implemented!"
}

# Unused, left here for reference
# dequeue() {
# 	# remove last or remove the supplied items
# 	if [ ! "$1" ]; then
# 		execution_queue=$(echo "$execution_queue" | sed '$ d')
# 		return
# 	fi
# 	while [ "$1" ]; do
# 		execution_queue=$(echo "$execution_queue" | grep -v "$1")
# 		shift
# 	done
# }

enqueue() {
	log_trace "Enqueuing $*"
	while [ "$1" ]; do
		if [ "$execution_queue" ]; then
			execution_queue="${execution_queue}
${1}"
		else
			execution_queue="${1}"
		fi
		shift
	done
}

# Unused, left here for reference
# enqueue_front() {
# 	log_trace "Enqueuing to the front $*"
# 	while [ "$1" ]; do
# 		if [ "$execution_queue" ]; then
# 			execution_queue="${1}${IFS:-\0}${execution_queue}"
# 		else
# 			execution_queue="${1}"
# 		fi
# 		shift
# 	done
# }

# Logging, the default log level is 1 meaning only trace logs are omitted
log_trace() {
	# Visible at and under log level 0
	[ "${PONT_LOG_LEVEL:-1}" -le 0 ] &&
		printf '%s\n' "${C_CYAN}[  Trace  ]: $*${C_RESET}" >&2
	return 0
}

log_info() {
	# Visible at and under log level 1
	[ "${PONT_LOG_LEVEL:-1}" -le 1 ] &&
		printf '%s\n' "${C_BLUE}[  Info   ]: $*${C_RESET}" >&2
	return 0
}

log_warning() {
	# Visible at and under log level 2
	[ "${PONT_LOG_LEVEL:-1}" -le 2 ] &&
		printf '%s\n' "${C_YELLOW}[ Warning ]: $*${C_RESET}" >&2
	return 0
}

log_success() {
	# Visible at and under log level 2, same as warning but green
	[ "${PONT_LOG_LEVEL:-1}" -le 2 ] &&
		printf '%s\n' "${C_GREEN}[ Success ]: $*${C_RESET}" >&2
	return 0
}

log_error() {
	# Visible at and under log level 3
	[ "${PONT_LOG_LEVEL:-1}" -le 3 ] &&
		printf '%s\n' "${C_RED}[  Error  ]: $*${C_RESET}" >&2
	return 0
}

# Logs the error and stops pont
die() {
	log_error "$@"
	exit 1
}

show_help() {
	echo "$(show_version)
-h, --help                    -- Print information on usage and flags then
                                 exit
-V, --version                 -- Print script version then exit
-l <LOGLEVEL>,
--log <LOGLEVEL>,
--log-level <LOGLEVEL>,       -- set log level, possible values are:
                                 0, trace, TRACE
                                 1, info, INFO
                                 2, warning, WARNING, success, SUCCESS
                                 3, error, ERROR
                                 4, none, NONE
                                	each option in a line mean the same thing
-v, --verbose                 -- log level 0 (trace)
-q, --quiet                   -- log level 3 (error)
-I, --list-installed          -- List all installed modules then exit
    --list-sources            -- List Git submodules and installation status
-A, --list-modules            -- List all modules then exit
-D, --list-deprecated         -- List all deprecated modules then exit
-P, --list-presets            -- List all presets then exit
-T, --list-tags               -- List all tags then exit
-E, --list-environment        -- List the config environment then exit
-L, --list-install            -- List the resolved final module list then exit
-Q, --list-queue              -- List the execution queue then exit
-O, --list-outdated           -- List all outdated (installed but has hash
                                 mismatch) modules then exit
-C, --toggle-clean-symlinks   -- Removes broken symlinks in the target
                                 directory. (By default it turns on the
                                 feature, but if it was turned on by
                                 the environment it turns it off.)
-X, --toggle-fix-permissions  -- Adds user execute permissions to executed
                                 module scripts and #! shell scripts before
                                 non-pull actions, except in subfolders with
                                 their own .git, such as submodules and nested
                                 clones.
-p, --pull-dotfiles           -- Pull dotfiles and fast-forward submodules
-u, --update                  -- Run all scripts starting with u in the
                                 selected modules.
-x, --execute, --install      -- Run init scripts, stow configs, then run
                                 scripts starting with a number, or the
                                 Makefile when there are none, in all the
                                 selected modules.
-r, --remove                  -- Unstows every stow package in the selected
                                 modules. If this flag is added twice it will
                                 also run all scripts starting with r in the
                                 selected modules.
-n, --expand-none             -- Expands only the abstract entries in the
                                 selection. No dependencies are resolved.
-e, --expand-selected         -- Expands the original selection (the
                                 argument list) down to its dependencies
                                 recursively. Use this for regular
                                 installations.
-a, --expand-all              -- Expands every module regardless of the
                                 current selection.
-i, --expand-installed        -- Expands every installed module regardless
                                 of the current selection. Useful for batch
                                 running update and backup scripts.
-o, --expand-outdated         -- Expands every installed module regardless
                                 of the current selection that's saved hash
                                 is no longer matching a freshly calculated
                                 one. Useful for batch refreshing modules
                                 after modifying them.
-d, --dry                     -- Skips stowing, module scripts, Makefiles,
                                 yank copies and hash changes. pontrc, entry
                                 and .condition code, -p, -X and -C still run.
-w, --wet                     -- Enabled modifications. Stowing, Script
                                 execution. On by default.
-b, --skip-base               -- Skip the base modules when expanding selection
                                 (Only useful before the -e flag).
-f, --force                   -- Ignores hashfiles. To avoid accidentally
                                 installing large dependency trees, this
                                 automatically turns on --expand-none.
                                 Expansion can be changed after.
-c --config                   -- Instead of the selection in the argument
                                 list, select entries in a TUI with whiptail.
--config-file <FILE>          -- Source another pontrc file after
                                 the user config files.
--root                        -- Enables root privileged script execution.
                                 On by default.
-R, --skip-root               -- Disables root privileged script execution.
                                 Also skips the scripts that require a package
                                 manager and counts them as done, unless
                                 --package-manager-scripts is set.
--package-manager-scripts     -- Enables scripts that require a package
                                 manager. Without this flag or the next one,
                                 they follow --root and --skip-root.
--skip-package-manager-scripts -- Skips scripts that require a package
                                  manager in PONT_PACKAGE_MANAGERS, and counts
                                  them as done, so the fallbacks of their
                                  install group do not run.
-s, --scripts                 -- Enables script execution. On by default.
-S, --skip-scripts            -- Disables script execution. Its like dry
                                 execution but with stowing enabled.
-m, --make                    -- Enables Makefile execution. On by default.
-M, --skip-make               -- Disables Makefile execution.
-t <DIR>, --target <DIR>      -- Its value will specify PONT_TARGET for this
                                 execution.
--scaffold, --cpt             -- Instead of executing modules, the selection
                                 now will used to scaffold modules based on a
                                 template folder at PONT_TEMPLATE_HOME
-y <DIR>, --yank <DIR>        -- will yank the selection (with none expansion
                                 by default) to the target folder. Useful for
                                 copying modules along with their
                                 dependencies. (Used presets are also copied!
                                 Two preset files with one name make yank fail.)
-Y <DIR>, --yank-expanded <DIR> -- will yank the expanded selection
                                   (same as -ey) to the target folder.

Some scenarios:

- Update all installed modules

    pont -iu

    # Expand installed modules, update them

- Reinstall all modified modules after a editing a lot of them

    pont -ox

    # Expand outdated modules, execute them

- Safe force. Install dependencies of the selection on demand
  and then force install the selection

    pont -exfx zsh

    # expand, execute, force (select none), execute
"
	exit 0
}

show_version() {
	echo "pont version: 0.9.0"
}

clean_symlinks() {
	# recursively removes every broken symlink in a directory
	# ! TODO: skip protected files, on mac it tries to delete and fail many
	# ! extended file permission bits are used
	find "${1-$PWD}" -type l -exec \
		sh -c 'for x; do [ -e "$x" ] || rm "$x"; done' _ {} + 2>/dev/null
}

clean_package_symlinks() {
	# $1: package directory
	# $2: target directory
	# removes broken symlinks where the package links, skips linked directories
	[ -d "$2" ] && [ ! -L "$2" ] || return 0
	for _cps_entry in "$1"/* "$1"/.[!.]* "$1"/..?*; do
		[ -e "$_cps_entry" ] || [ -L "$_cps_entry" ] || continue
		_cps_target="$2/${_cps_entry##*/}"
		if [ -L "$_cps_target" ] && [ ! -e "$_cps_target" ]; then
			rm "$_cps_target"
		elif [ -d "$_cps_entry" ]; then
			clean_package_symlinks "$_cps_entry" "$_cps_target"
		fi
	done
}

scaffold() {
	# TODO scaffold
	# cpt template and pont --scaffold command to create from template
	# Use the remaining inputs as module folders to scaffold using cpt
	# If cpt is not available then try install it with cargo first
	# If no cargo is available then prompt the user to install it
	log_info "Scaffolding module $1 using cpt and $PONT_TEMPLATE_HOME \
as the template"
}

# Listings

action_list_execution_queue() {
	log_trace "Listing execution queue:"
	echo "$execution_queue"
}

action_list_installed_modules() {
	log_trace "All installed modules:"
	[ ! "$all_installed_modules" ] && get_all_installed_modules
	printf '%s\n' "$all_installed_modules"
}

action_list_deprecated() {
	log_trace "All deprecated modules:"
	[ ! "$all_deprecated_modules" ] && get_all_deprecated_modules
	printf '%s\n' "$all_deprecated_modules"
}

action_list_modules() {
	log_trace "All available modules:"
	[ ! "$all_modules" ] && get_all_modules
	printf '%s\n' "$all_modules"
}

action_list_presets() {
	log_trace "All available presets:"
	[ ! "$all_presets" ] && get_all_presets
	printf '%s\n' "$all_presets"
}

action_list_tags() {
	log_trace "All available tags:"
	[ ! "$all_tags" ] && get_all_tags
	printf '%s\n' "$all_tags"
}

action_list_outdated() {
	log_trace "Listing outdated modules:"
	[ ! "$all_outdated_modules" ] && get_all_outdated_modules
	printf '%s\n' "$all_outdated_modules"
}

action_list_environment() {
	log_info "All configurable variables:"
	_ale_pm=${PONT_PACKAGE_MANAGER_SCRIPTS_FLAG:-${PONT_ROOT_FLAG:-1}}
	echo "PONT_DRY_FLAG=${PONT_DRY_FLAG:-0}" \
		"PONT_FORCE_FLAG=${PONT_FORCE_FLAG:-0}" \
		"PONT_ROOT_FLAG=${PONT_ROOT_FLAG:-1}" \
		"PONT_PACKAGE_MANAGER_SCRIPTS_FLAG=$_ale_pm" \
		"PONT_PACKAGE_MANAGERS=$PONT_PACKAGE_MANAGERS" \
		"PONT_CONFIG_FLAG=${PONT_CONFIG_FLAG:-0}" \
		"PONT_PRESET_EXTENSION=$PONT_PRESET_EXTENSION" \
		"PONT_HASHFILE_NAME=$PONT_HASHFILE_NAME" \
		"PONT_HASH_HOME=$PONT_HASH_HOME" \
		"PONT_DEPENDENCIESFILE_NAME=$PONT_DEPENDENCIESFILE_NAME" \
		"PONT_CLASHFILE_NAME=$PONT_CLASHFILE_NAME" \
		"PONT_TAGSFILE_NAME=$PONT_TAGSFILE_NAME" \
		"PONT_DEFAULT_EXPANSION_ACTION=$PONT_DEFAULT_EXPANSION_ACTION" \
		"wsl=$wsl" \
		"headless=$headless" \
		"pacman=$pacman" \
		"emerge=$emerge" \
		"apt=$apt" \
		"xbps=$xbps" \
		"sysctl=$sysctl" \
		"systemctl=$systemctl" \
		"systemd=$systemd" \
		"openrc=$openrc" \
		"distribution=$distribution" \
		"archx86=$archx86" \
		"alarm=$alarm" \
		"arch=$arch" \
		"gentoo=$gentoo" \
		"void=$void" \
		"debian=$debian" \
		"ubuntu=$ubuntu" \
		"fedora=$fedora"
}

## Argument handling

expand_single_args() {
	var="${1#-}" # cut off first, and only dash
	while [ "$var" ]; do
		next="${var#?}"
		first_char="${var%"$next"}"
		# printf: echo takes -n (in bash also -e and -E) as an option
		printf '%s\n' "-$first_char"
		var="$next" # next
	done
}

# POSIX compliant argument parser.
# This function will parse and return a separated argument list. It handles
# long arguments and checks for missing or extra values.
# it handles both whitespace and '=' separated values
# it also treats quoted parameters as one
# It does NOT check for unknown variables as there is no list of allowed args
# but those are easy to handle later
parse_args() {
	set -f # only called in a subshell
	# first parameter is a single string, an IFS separated list of arguments
	# that should have a single value
	with_parameters="$1"
	shift
	while [ "$1" ]; do
		single_cut_with_equalparam="${1##-}"
		single_cut="${single_cut_with_equalparam%%=*}" # = value cut pff
		double_cut_with_equalparam="${1##--}"
		double_cut="${double_cut_with_equalparam%%=*}" # = value cut pff
		equalparam=${1##*=}
		if [ "$equalparam" = "$1" ]; then
			equalparam=''
		fi
		# starts with one dash but not two
		if ! [ "$single_cut_with_equalparam" = "$1" ] && [ "$double_cut_with_equalparam" = "$1" ]; then
			split_args=$(expand_single_args "$single_cut")
			shift
			if [ -n "$equalparam" ]; then
				set -- "$equalparam" "$@"
			fi
			# shellcheck disable=SC2086
			set -- $split_args "$@"
		# two dash
		elif ! [ "$double_cut_with_equalparam" = "$1" ]; then
			shift
			if [ -n "$equalparam" ]; then
				set -- "$equalparam" "$@"
			fi
			set -- "--$double_cut" "$@"
		fi

		has_parameter=''
		for a in $with_parameters; do
			if [ "$a" = "$1" ]; then
				has_parameter='1'
				break
			fi
		done

		if [ -n "$has_parameter" ]; then
			if [ -z "$2" ] || ! [ "${2##-}" = "$2" ]; then
				echo "$1 is missing its parameter!" >&2
				exit 1
			fi
		fi

		printf "%s\n" "$1"
		shift
	done
}

_args_with_params='-l
--log
--log-level
-t
--target
-y
--yank
-Y
--yank-expanded
--rename
--config-file
'
# TODO: --rename second argument is not handled

prescan_args() {
	while [ $# -gt 0 ]; do
		case $1 in
			-h | -\? | --help) show_help ;;
			-V | --version)
				show_version
				exit 0
				;;
			--config-file)
				if [ "$config_files" ]; then
					config_files="$config_files
$2"
				else
					config_files=$2
				fi
				shift
				;;
			-l | --log | --log-level | -t | --target | -y | --yank | -Y | --yank-expanded)
				shift
				;;
			--rename)
				[ $# -gt 1 ] && shift
				[ $# -gt 1 ] && shift
				;;
		esac
		shift
	done
}

interpret_args() {
	while [ $# -gt 0 ]; do
		case $1 in
			-h | -\? | --help) show_help ;;
			-V | --version)
				show_version
				exit 0
				;;
			-l | --log | --log-level)
				case $2 in
					'trace' | 'TRACE' | '0') PONT_LOG_LEVEL='0' ;;
					'info' | 'INFO' | '1') PONT_LOG_LEVEL='1' ;;
					'warning' | 'WARNING' | '2') PONT_LOG_LEVEL='2' ;;
					'success' | 'SUCCESS') PONT_LOG_LEVEL='2' ;;
					'error' | 'ERROR' | '3') PONT_LOG_LEVEL='3' ;;
					'none' | 'NONE' | '4') PONT_LOG_LEVEL='4' ;;
					*) die "Invalid loglevel: $2" ;;
				esac
				shift
				;;
			-v | --verbose) PONT_LOG_LEVEL=0 ;; # Log level trace
			-q | --quiet) PONT_LOG_LEVEL=3 ;;   # Log level error
			-I | --list-installed)
				action_list_installed_modules
				exit 0
				;;
			--list-sources)
				# shellcheck source=/dev/null
				. "$pont_lib_location/sources.sh"
				action_list_sources
				exit $?
				;;
			-A | --list-modules)
				action_list_modules
				exit 0
				;;
			-D | --list-deprecated)
				action_list_deprecated
				exit 0
				;;
			-P | --list-presets)
				action_list_presets
				exit 0
				;;
			-T | --list-tags)
				action_list_tags
				exit 0
				;;
			-E | --list-environment)
				action_list_environment
				exit 0
				;;
			-L | --list-install) enqueue "action_list_modules_to_install" ;;
			-Q | --list-queue)
				action_list_execution_queue
				exit 0
				;;
			-O | --list-outdated)
				action_list_outdated
				exit 0
				;;
			-C | --toggle-clean-symlinks)
				PONT_CLEAN_SYMLINKS=$((1 - PONT_CLEAN_SYMLINKS))
				;;
			-X | --toggle-fix-permissions)
				PONT_FIX_PERMISSIONS=$((1 - PONT_FIX_PERMISSIONS))
				;;
			-p | --pull-dotfiles)
				enqueue "pull_dotfiles"
				;;
			-u | --update) enqueue "action_expand_default_if_not_yet" \
				"action_update_modules" ;;
			-x | --execute | --install) enqueue \
				"action_expand_default_if_not_yet" "action_execute_modules" ;;
			-r | --remove) # behaves differently when called multiple times
				remove_count=$((${remove_count:-0} + 1))
				[ ${remove_count:-0} = 1 ] &&
					enqueue "action_expand_default_if_not_yet" \
						"action_remove_modules"
				;;
			-n | --expand-none) enqueue "action_expand_none" ;;
			-e | --expand-selected) enqueue "action_expand_selected" ;;
			-a | --expand-all) enqueue "action_expand_all" ;;
			-i | --expand-installed) enqueue "action_expand_installed" ;;
			-o | --expand-outdated) enqueue "action_expand_outdated" ;;
			-d | --dry) PONT_DRY_FLAG=1 ;;
			-w | --wet) PONT_DRY_FLAG=0 ;;
			-b | --skip-base) PONT_NO_BASE_FLAG=1 ;;
			-f | --force)
				PONT_FORCE_FLAG=1
				enqueue "action_expand_none"
				;;
			-c | --config) PONT_CONFIG_FLAG=1 ;;
			--config-file) shift ;;
			--root) PONT_ROOT_FLAG=1 ;;
			-R | --skip-root) PONT_ROOT_FLAG=0 ;;
			--package-manager-scripts)
				PONT_PACKAGE_MANAGER_SCRIPTS_FLAG=1
				;;
			--skip-package-manager-scripts)
				PONT_PACKAGE_MANAGER_SCRIPTS_FLAG=0
				;;
			-s | --scripts) PONT_SCRIPTS_ENABLED=1 ;;
			-S | --skip-scripts) PONT_SCRIPTS_ENABLED=0 ;;
			-m | --make) PONT_MAKE_ENABLED=1 ;;
			-M | --skip-make) PONT_MAKE_ENABLED=0 ;;
			-t | --target) # package installation target
				if [ -d "$2" ]; then
					PONT_TARGET="$2"
				else
					die "Invalid target: $2"
				fi
				shift
				;;
			--scaffold | --cpt) # Ask for everything
				shift
				scaffold "$@"
				exit 0
				;;
			-y | --yank)
				enqueue "action_expand_default_if_not_yet" "action_yank"
				if [ -d "$2" ]; then
					yank_target="$2"
				else
					die "Invalid target: $2"
				fi
				log_trace "yank_target $yank_target"
				shift
				;;
			-Y | --yank-expanded)
				enqueue "action_expand_selected" "action_yank"
				if [ -d "$2" ]; then
					yank_target="$2"
				else
					die "Invalid target: $2"
				fi
				shift
				;;
			--rename)
				rename_module "$2" "$3"
				exit 0
				;;
			--) ;;
			-?*) log_error "Unknown option (ignored): $1" ;;
			*) # The rest are selected modules
				# TODO: Pre validate them
				if [ "$1" ]; then
					if [ "$entries_selected" ]; then
						entries_selected="$entries_selected
$1"
					else
						entries_selected="$1"
					fi
					log_trace "Initially selected:
$entries_selected"
				else
					break
				fi
				;;
		esac
		shift
	done
}

# Runs the awk program $1 on every readable tags file of the dotmodules
awk_tags_files() {
	_atf_program=$1
	# awk stops at the first file that it cannot open: pass only readable files
	set --
	for _atf_file in "$PONT_MODULES_HOME"/*/"$PONT_TAGSFILE_NAME"; do
		if [ -f "$_atf_file" ] && [ -r "$_atf_file" ]; then
			set -- "$@" "$_atf_file"
		elif [ -e "$_atf_file" ] || [ -L "$_atf_file" ]; then
			log_warning "Tags file not readable: $_atf_file"
		fi
	done
	[ $# -gt 0 ] || return 0
	awk "$_atf_program" "$@"
}

has_tag() {
	# Returns every dotmodule whose tags file has a line with the tag. The tag
	# is compared as a string.
	[ "$1" ] || return 0
	_ht_tag=$1
	export _ht_tag
	# shellcheck disable=SC2016
	awk_tags_files "$awk_normalize_line"'
		line == ENVIRON["_ht_tag"] && !seen[FILENAME]++ { print FILENAME }
	' | sed -E 's_^.*/([^/]*)/[^/]*$_\1_g'
}

in_preset() {
	case $1 in
		'' | */* | . | ..) return 0 ;;
	esac
	find "$PONT_PRESETS_HOME" -mindepth 1 \
		-name "$(literal_pattern "$1$PONT_PRESET_EXTENSION")" \
		-type f -exec awk "$awk_print_normalized_lines" {} +
}

get_clashes() {
	is_module_name "$1" || return 0
	if [ -f "$PONT_MODULES_HOME/$1/$PONT_CLASHFILE_NAME" ]; then
		awk "$awk_print_normalized_lines" \
			"$PONT_MODULES_HOME/$1/$PONT_CLASHFILE_NAME"
	fi
}

get_dependencies() {
	is_module_name "$1" || return 0
	if [ -f "$PONT_MODULES_HOME/$1/$PONT_DEPENDENCIESFILE_NAME" ]; then
		awk "$awk_print_normalized_lines" \
			"$PONT_MODULES_HOME/$1/$PONT_DEPENDENCIESFILE_NAME"
	fi
}

# Prints the entry of an entry line, without its condition
get_entry() {
	printf '%s\n' "$1" | awk "$awk_normalize_line"'
		{ sub(/[ \t\r]*[?].*/, "", line); print line }'
}

# Prints the condition of an entry line: the text after its first ?
get_condition() {
	printf '%s\n' "$1" | awk "$awk_normalize_line"'
		sub(/^[^?]*[?][ \t\r]*/, "", line) { print line }'
}

# Runs the condition $1 in a subshell, so that an exit or a syntax error in it
# cannot stop pont. Under sudo, a shell of the user who ran sudo runs it, with
# the exported variables. Returns 0 if true, 1 if false, 2 on a syntax error.
eval_condition() {
	_ec_code=$1
	shift
	[ "$_ec_code" ] || return 0
	if [ "$SUDO_USER" ]; then
		condition_as_user -c "$_ec_code" sh "$@" && return 0
	else
		(eval "$_ec_code") && return 0
	fi
	# The shell already printed the error
	/bin/sh -n -c "$_ec_code" 2>/dev/null || return 2
	return 1
}

pull_dotfiles() {
	(
		unset IFS
		# shellcheck source=/dev/null
		. "$pont_lib_location/pull.sh"
		pont_pull_dotfiles "$DOTFILES_HOME"
	) || die "Failed to pull dotfiles"
}

# Prints the condition segment of a script name
get_script_condition() {
	# at least 4 section long, so there is a condition
	[ "$(printf '%s\n' "$1" | cut -d '.' -f 4)" ] &&
		printf '%s\n' "$1" | cut -d '.' -f 3
}

# Prints the value of the variable that a condition segment, such as $pacman,
# names. Fails for a segment that is not $ and a variable name.
segment_variable_value() {
	_svv_name=${1#\$}
	case $_svv_name in
		'' | [0-9]* | *[!A-Za-z0-9_]*) return 1 ;;
	esac
	eval "printf '%s' \"\${$_svv_name-}\""
}

script_requires_package_manager() {
	_srpm_condition=$(get_script_condition "$1")
	[ "$_srpm_condition" ] || return 1
	case " $(echo "$PONT_PACKAGE_MANAGERS" | tr '\n' ' ') " in
		*" $_srpm_condition "*) return 0 ;;
	esac
	return 1
}

package_manager_scripts_enabled() {
	[ "${PONT_PACKAGE_MANAGER_SCRIPTS_FLAG:-${PONT_ROOT_FLAG:-1}}" != 0 ]
}

script_condition_file_suffix() {
	printf '.%s' "${PONT_CONDITIONFILE_NAME#.}"
}

# Byte order, the same in every locale
sort_script_names() {
	LC_ALL=C sort "$@"
}

without_script_condition_files() {
	_wscf_suffix=$(script_condition_file_suffix)
	while IFS= read -r _wscf_name; do
		case "$_wscf_name" in
			*?"$_wscf_suffix") ;;
			*) printf '%s\n' "$_wscf_name" ;;
		esac
	done
}

# Outputs: script_kind of a first segment: install when it starts with a digit,
# else the kind of a kind word with optional digits (env, init, update or
# remove). Fails for another segment.
read_script_kind() {
	script_kind=
	case "$1" in
		[0-9]*)
			script_kind='install'
			return 0
			;;
	esac
	_rsk_word=$1
	while :; do
		case "$_rsk_word" in
			*[0-9]) _rsk_word=${_rsk_word%?} ;;
			*) break ;;
		esac
	done
	case "$_rsk_word" in
		e | env) script_kind='env' ;;
		i | init) script_kind='init' ;;
		u | update) script_kind='update' ;;
		r | remove) script_kind='remove' ;;
	esac
	[ "$script_kind" ]
}

# Outputs: script_privilege, the second segment without its -suffix
read_script_privilege() {
	script_privilege=${1#*.}
	script_privilege=${script_privilege%%.*}
	script_privilege=${script_privilege%%-*}
}

has_script_privilege() {
	read_script_privilege "$1"
	case "$script_privilege" in
		user | root | sudo) return 0 ;;
	esac
	return 1
}

has_script_extension() {
	case "$1" in
		*.*.sh | *.*.ps1) return 0 ;;
	esac
	return 1
}

# Fails unless the name is <kind>.<privilege>[.<condition>].<extension>:
# - privilege: user, root or sudo, with an optional -<suffix>
# - extension: sh or ps1
# Outputs: script_kind
is_script_file_name() {
	script_kind=
	has_script_extension "$1" && has_script_privilege "$1" &&
		read_script_kind "${1%%.*}"
}

# Prints the names of the scripts of a kind in a module, unsorted
# 1: module name
# 2: kind
scripts_of_kind_in_module() {
	find "$PONT_MODULES_HOME/$1/" -mindepth 1 -maxdepth 1 -type f 2>/dev/null |
		sed 's|.*/||' | without_script_condition_files |
		while IFS= read -r _sokim_name; do
			if is_script_file_name "$_sokim_name" &&
				[ "$script_kind" = "$2" ]; then
				printf '%s\n' "$_sokim_name"
			fi
		done
}

# Warns about a file whose first segment names a kind of script and whose
# name has two periods, but that has only one of a script privilege and a
# script extension, such as 0.root.pacman.bak
warn_not_script_files() {
	find "$PONT_MODULES_HOME/$1/" -mindepth 1 -maxdepth 1 -type f 2>/dev/null |
		sed 's|.*/||' | without_script_condition_files |
		while IFS= read -r _wnsf_name; do
			case "$_wnsf_name" in
				*.*.*) ;;
				*) continue ;;
			esac
			_wnsf_matches=0
			has_script_privilege "$_wnsf_name" &&
				_wnsf_matches=$((_wnsf_matches + 1))
			has_script_extension "$_wnsf_name" &&
				_wnsf_matches=$((_wnsf_matches + 1))
			if [ "$_wnsf_matches" = 1 ] &&
				read_script_kind "${_wnsf_name%%.*}"; then
				log_warning "Not a script name, not run: \
$PONT_MODULES_HOME/$1/$_wnsf_name"
			fi
		done
}

check_script_condition_file() {
	# 1: module name
	# 2: script name
	# 3: set for a root script, whose condition runs in pont also under sudo
	# Outputs: script_condition_file_status (0: run, 1: skip, other: fail)
	script_condition_file_status=0
	_cscf_file="$PONT_MODULES_HOME/$1/$2$(script_condition_file_suffix)"
	[ -e "$_cscf_file" ] || return 0
	log_trace "Condition file: ${_cscf_file##*/}"
	if [ "$SUDO_USER" ] && [ ! "$3" ]; then
		# shellcheck disable=SC2016
		condition_as_user -c '. "$0"' "$_cscf_file"
	else
		# shellcheck disable=SC1090
		(
			unset IFS
			set --
			. "$_cscf_file"
		)
	fi
	script_condition_file_status=$?
	[ "$script_condition_file_status" = 0 ]
}

warn_unused_script_condition_files() {
	_wuscf_suffix=$(script_condition_file_suffix)
	find "$PONT_MODULES_HOME/$1/" -mindepth 1 -maxdepth 1 -type f \
		-name "?*$_wuscf_suffix" 2>/dev/null |
		while IFS= read -r _wuscf_file; do
			_wuscf_script="${_wuscf_file%"$_wuscf_suffix"}"
			if ! [ -e "$_wuscf_script" ] ||
				! is_script_file_name "${_wuscf_script##*/}"; then
				log_warning "No script for condition file $_wuscf_file"
			fi
		done
}

hashfile_of() {
	if [ "$PONT_HASH_HOME" ]; then
		printf '%s\n' "$PONT_HASH_HOME/$1$PONT_HASHFILE_NAME"
	else
		printf '%s\n' "$PONT_MODULES_HOME/$1/$PONT_HASHFILE_NAME"
	fi
}

# shellcheck disable=SC2016
awk_dump_environ='
function encode(s,    i, c, out) {
	out = ""
	for (i = 1; i <= length(s); i++) {
		c = substr(s, i, 1)
		if (c == "\\") out = out "\\\\"
		else if (c == "\n") out = out "\\n"
		else if (c == "\r") out = out "\\r"
		else out = out c
	}
	return out
}
BEGIN {
	for (name in ENVIRON) {
		if (name == "LC_ALL" || name == "__pont_lc_set" ||
			name == "__pont_lc_val") continue
		if (name !~ /^[A-Za-z_][A-Za-z0-9_]*$/) continue
		printf "%s=%s\n", name, encode(ENVIRON[name])
	}
	if (ENVIRON["__pont_lc_set"] != "") {
		printf "LC_ALL=%s\n", encode(ENVIRON["__pont_lc_val"])
	}
}'

# shellcheck disable=SC2016
awk_diff_environ='
function decode(s,    i, c, out) {
	out = ""
	for (i = 1; i <= length(s); i++) {
		c = substr(s, i, 1)
		if (c == "\\" && i < length(s)) {
			i++
			c = substr(s, i, 1)
			if (c == "n") out = out "\n"
			else if (c == "r") out = out "\r"
			else out = out c
		} else {
			out = out c
		}
	}
	return out
}
function sh_quote(s,    i, c, out) {
	out = "\047"
	for (i = 1; i <= length(s); i++) {
		c = substr(s, i, 1)
		if (c == "\047") out = out "\047\\\047\047"
		else out = out c
	}
	return out "\047"
}
function skip_var(n, v) {
	return n !~ /^[A-Za-z_][A-Za-z0-9_]*$/ ||
		n ~ /^(LD_|_RLD|DYLD_|SUDO_|BASH_|ZSH_|GAWK_|PERL|PYTHON|RUBY|MALLOC_|TERMINFO|awk_|__pont_)/ ||
		n ~ /^(ENV|GLIBC_TUNABLES|TAR_OPTIONS|TAPE|GREP_OPTIONS|POSIXLY_CORRECT|EXECIGNORE|RSH)$/ ||
		n ~ /^(JAVA_TOOL_OPTIONS|NODE_OPTIONS|PROMPT_COMMAND)$/ ||
		n ~ /^(GCONV_PATH|GETCONF_DIR|LOCPATH|NLSPATH|NIS_PATH|HOSTALIASES|RESOLV_HOST_CONF|CDPATH|GLOBIGNORE|AWKPATH|AWKLIBPATH|TMPDIR|TZDIR)$/ ||
		n ~ /^(FPATH|MODULE_PATH|ZDOTDIR|NULLCMD|READNULLCMD|TMPPREFIX|TMPSUFFIX|TERMCAP|TERMPATH|PATH_LOCALE|LOCALDOMAIN|RES_OPTIONS)$/ ||
		n ~ /^(SHELLOPTS|BASHOPTS|BASHPID|KSH_VERSION|ARGC|TTYIDLE|zsh_eval_context|status)$/ ||
		n ~ /^(path|fpath|cdpath|mailpath|manpath|module_path|fignore|psvar|argv|pipestatus)$/ ||
		n ~ /^(GROUPS|FUNCNAME|HISTCMD|MACHTYPE|OSTYPE|HOSTTYPE|ERRNO|TMOUT|SRANDOM)$/ ||
		n ~ /^(PWD|OLDPWD|_|SHLVL|IFS|PPID|UID|EUID|GID|EGID|LINENO|RANDOM|SECONDS|OPTIND|OPTARG|OPTERR)$/ ||
		n ~ /^(PIPESTATUS|EPOCHSECONDS|EPOCHREALTIME|PS1|PS2|PS4|USER|LOGNAME|HOME)$/ ||
		n ~ /^_(pont|esm|ssu|cps|ec|svv|cwl|lcf|scf|dy|im|pt|cs|atf|ht|srpm|wscf|rsk|sokim|wnsf|cscf|wuscf|dee|ee|em|wrs|ac|ale|gap)_/ ||
		n ~ /^(_globbing_paused|_args_with_params|HASH_COMMAND|_hashfile|_module|fresh_hash|script_condition)$/ ||
		n ~ /^(C_RESET|C_RED|C_GREEN|C_YELLOW|C_BLUE|C_CYAN|DOTFILES_HOME|PONT_TARGET|PONT_MODULES_HOME|PONT_PRESETS_HOME|PONT_TEMPLATE_HOME)$/ ||
		n ~ /^(PONT_HASH_HOME|PONT_HASHFILE_NAME|PONT_ROOT_FLAG|PONT_PACKAGE_MANAGER_SCRIPTS_FLAG|PONT_PACKAGE_MANAGERS|PONT_DRY_FLAG)$/ ||
		n ~ /^(PONT_FORCE_FLAG|PONT_SCRIPTS_ENABLED|PONT_MAKE_ENABLED|PONT_CLEAN_SYMLINKS|PONT_FIX_PERMISSIONS|PONT_CONFIG_FLAG)$/ ||
		n ~ /^(PONT_NO_BASE_FLAG|PONT_BASE_MODULES|PONT_PRESET_EXTENSION|PONT_DEPRECATIONFILE_NAME|PONT_DEPENDENCIESFILE_NAME)$/ ||
		n ~ /^(PONT_CONDITIONFILE_NAME|PONT_CLASHFILE_NAME|PONT_TAGSFILE_NAME|PONT_LOG_LEVEL|PONT_DEFAULT_EXPANSION_ACTION)$/ ||
		n ~ /^(old_hash|new_hash|condition|condition_status|module_applies|remove_count|script_kind|group|action|base_module|old_ifs)$/ ||
		n ~ /^(env_scripts_in_module|init_scripts_in_module|scripts_in_module|groups_in_module|group_scripts|group_scripts_to_run|group_scripts_without_fallback|group_fallback_scripts|update_scripts_in_module|remove_scripts_in_module)$/ ||
		n ~ /^(all_modules|all_presets|all_installed_modules|all_outdated_modules|all_deprecated_modules|all_tags|yank_target|sudo_flavor|resolved|expanded_presets|entries_selected|final_module_list|expand_abstract_only|failed_modules|execution_queue|group_result|total_result|user_home|config_files|script_location|pont_lib_location|script|result|root_script|script_privilege|script_condition_file_status|stow_mode|stow_condition|yank_preset_files|preset|preset_name|preset_file|preset_file_name)$/ ||
		(n ~ /^(PATH|SHELL|MAKEFLAGS|GNUMAKEFLAGS|MFLAGS)$/ && is_sudo) ||
		(n == "PATH" && v == "") ||
		v ~ /^\(\)/ ||
		(n ~ /^(COLORTERM|LANG|LANGUAGE|LINGUAS|TERM|LC_.*)$/ && v ~ /[\/%]/) ||
		(n == "TZ" && (v ~ /\.\./ || (v ~ /^:?\// && v !~ /^:?\/usr\/share\/zoneinfo\//)))
}
BEGIN {
	section = 0
	old_count = 0
	new_count = 0
	bad_line = 0
}
$0 == "=" {
	section++
	next
}
section == 0 {
	idx = index($0, "=")
	if (idx > 1 && substr($0, 1, idx - 1) ~ /^[A-Za-z_][A-Za-z0-9_]*$/) {
		old[substr($0, 1, idx - 1)] = idx < length($0) ? substr($0, idx + 1) : ""
		old_count++
	} else {
		bad_line = 1
	}
	next
}
section == 1 {
	idx = index($0, "=")
	if (idx > 1 && substr($0, 1, idx - 1) ~ /^[A-Za-z_][A-Za-z0-9_]*$/) {
		new[substr($0, 1, idx - 1)] = idx < length($0) ? substr($0, idx + 1) : ""
		new_count++
	} else {
		bad_line = 1
	}
	next
}
{
	bad_line = 1
}
END {
	if (bad_line || section != 2 || old_count == 0 || new_count == 0) {
		exit 2
	}
	for (name in new) {
		val = decode(new[name])
		if (skip_var(name, val)) continue
		if (!(name in old) || old[name] != new[name]) {
			printf "%s=%s\nexport %s\n", name, sh_quote(val), name
		}
	}
	for (name in old) {
		if (skip_var(name, "")) continue
		if (!(name in new)) {
			printf "unset %s\n", name
		}
	}
}'

source_user_script() {
	_ssu_script=$1
	if [ "$SUDO_USER" ] && [ "$(id -u)" = 0 ]; then
		_ssu_root=$(TMPDIR=/tmp mktemp -d /tmp/pont-env.XXXXXX) || return 1
		_ssu_root=$(cd "$_ssu_root" && pwd) || {
			rm -rf -- "$_ssu_root"
			return 1
		}
		_pont_active_tmp=$_ssu_root
		chmod 711 "$_ssu_root" || {
			cleanup_active_tmp
			return 1
		}
		_ssu_dir="$_ssu_root/work"
		if ! mkdir -m 700 -- "$_ssu_dir" || ! chown "$SUDO_USER" "$_ssu_dir"; then
			cleanup_active_tmp
			return 1
		fi
	elif [ "$SUDO_USER" ] && [ -w /tmp ]; then
		_ssu_dir=$(TMPDIR=/tmp mktemp -d /tmp/pont-env.XXXXXX) || return 1
		_ssu_dir=$(cd "$_ssu_dir" && pwd) || {
			rm -rf -- "$_ssu_dir"
			return 1
		}
		_pont_active_tmp=$_ssu_dir
	else
		_ssu_dir=$(mktemp -d "${TMPDIR:-/tmp}/pont-env.XXXXXX") || return 1
		_ssu_dir=$(cd "$_ssu_dir" && pwd) || {
			rm -rf -- "$_ssu_dir"
			return 1
		}
		_pont_active_tmp=$_ssu_dir
	fi
	_ssu_before="$_ssu_dir/before"
	_ssu_after="$_ssu_dir/after"
	# shellcheck disable=SC2016
	_ssu_child='
		__pont_ssu_s=$1
		__pont_ssu_before=$2
		__pont_ssu_after=$3
		__pont_ssu_awk_prog=$4
		__pont_ssu_awk=$(command -v awk)
		__pont_ssu_mv=$(command -v mv)
		__pont_ssu_rm=$(command -v rm)
		if [ -z "$__pont_ssu_awk" ] || [ -z "$__pont_ssu_mv" ] ||
			[ -z "$__pont_ssu_rm" ]; then
			printf "Missing helper for sourced script: awk, mv or rm\n" >&2
			exit 1
		fi
		readonly __pont_ssu_s __pont_ssu_before __pont_ssu_after \
			__pont_ssu_awk_prog __pont_ssu_awk __pont_ssu_mv __pont_ssu_rm
		if [ ! -r "$__pont_ssu_s" ]; then
			printf "Script not readable: %s\n" "$__pont_ssu_s" >&2
			exit 1
		fi
		if ! /bin/sh -n "$__pont_ssu_s"; then
			exit 1
		fi
		(
			unset GAWK_PERSIST_FILE GAWK_READ_TIMEOUT GAWK_STACKSIZE \
				AWKPATH AWKLIBPATH POSIXLY_CORRECT
			__pont_lc_set="${LC_ALL+1}" __pont_lc_val="${LC_ALL-}" LC_ALL=C \
				"$__pont_ssu_awk" "$__pont_ssu_awk_prog" \
				>"$__pont_ssu_before.tmp"
		) &&
			"$__pont_ssu_mv" "$__pont_ssu_before.tmp" "$__pont_ssu_before" || {
			"$__pont_ssu_rm" -f "$__pont_ssu_before.tmp"
			exit 1
		}
		__pont_ssu_run() {
			set --
			unset IFS
			set -a
			. "$__pont_ssu_s"
		}
		__pont_ssu_run
		set -- "$?"
		set +e +u +f +a +C
		unset IFS GAWK_PERSIST_FILE GAWK_READ_TIMEOUT GAWK_STACKSIZE \
			AWKPATH AWKLIBPATH POSIXLY_CORRECT LD_PRELOAD LD_LIBRARY_PATH
		"$__pont_ssu_rm" -f -- "$__pont_ssu_after.tmp"
		__pont_lc_set="${LC_ALL+1}" __pont_lc_val="${LC_ALL-}" LC_ALL=C \
			"$__pont_ssu_awk" "$__pont_ssu_awk_prog" \
			>"$__pont_ssu_after.tmp" &&
			"$__pont_ssu_mv" "$__pont_ssu_after.tmp" "$__pont_ssu_after" || {
			"$__pont_ssu_rm" -f "$__pont_ssu_after.tmp"
			exit 1
		}
		exit "$1"
	'
	_ssu_status=0
	if [ "$SUDO_USER" ]; then
		condition_as_user -c "$_ssu_child" sh "$_ssu_script" \
			"$_ssu_before" "$_ssu_after" "$awk_dump_environ" ||
			_ssu_status=$?
	else
		/bin/sh -c "$_ssu_child" sh "$_ssu_script" \
			"$_ssu_before" "$_ssu_after" "$awk_dump_environ" ||
			_ssu_status=$?
	fi
	# shellcheck disable=SC2016
	_ssu_reader='
		[ -f "$1" ] && [ ! -L "$1" ] && [ -s "$1" ] &&
		[ -f "$2" ] && [ ! -L "$2" ] && [ -s "$2" ] &&
		cat -- "$1" && printf "=\n" && cat -- "$2" && printf "=\n"
	'
	_ssu_is_sudo=0
	[ "$SUDO_USER" ] && _ssu_is_sudo=1
	_ssu_diff_status=0
	_ssu_diff=$(
		as_user /bin/sh -c "$_ssu_reader" sh "$_ssu_before" "$_ssu_after" |
			LC_ALL=C awk -v is_sudo="$_ssu_is_sudo" "$awk_diff_environ"
	) || _ssu_diff_status=$?
	cleanup_active_tmp
	if [ "$_ssu_diff_status" != 0 ]; then
		if [ "$_ssu_status" = 0 ]; then
			log_error "Sourced script did not complete environment capture: \
$_ssu_script"
			return 1
		fi
		return "$_ssu_status"
	fi
	if [ "$_ssu_diff" ]; then
		eval "$_ssu_diff" || return 1
	fi
	return "$_ssu_status"
}

execute_scripts_for_module() {
	# 1: module name
	# 2: scripts to run
	# 3: sourcing setting, if set, user privileged scripts will be sourced
	# Outputs: group_result (sum of exit codes)
	_esm_saved_dir="$PWD"
	group_result=1
	cd "$PONT_MODULES_HOME/$1" || {
		log_error "Cannot cd to module $1"
		return 1
	}
	_esm_mod_dir=$PWD
	group_result=0
	pause_globbing
	for script in $2; do
		resume_globbing
		result=0
		if [ "${PONT_DRY_FLAG:-0}" = 0 ] &&
			[ "${PONT_SCRIPTS_ENABLED:-1}" = 1 ]; then
			log_trace "Running $script..."

			script_privilege='user'
			case "$script" in
				*.*.*) read_script_privilege "$script" ;;
			esac
			case "$script_privilege" in
				root | sudo) root_script=1 ;;
				*) root_script= ;;
			esac

			if ! package_manager_scripts_enabled &&
				script_requires_package_manager "$script"; then
				log_info "Skipping $script because scripts that require" \
					"a package manager are disabled"
			elif [ "$root_script" ] && [ "${PONT_ROOT_FLAG:-1}" != 1 ]; then
				log_info "Skipping $script because root execution" \
					"is disabled"
			elif ! check_script_condition_file "$1" "$script" "$root_script"; then
				if [ "$script_condition_file_status" = 1 ]; then
					log_info "Skipping $script, condition not met"
				else
					log_error "Condition of $script failed: status \
$script_condition_file_status"
					false
				fi
			elif [ "$root_script" ]; then
				sudo_script sudo_with_environment "$_esm_mod_dir/$script"
			elif [ "$3" ]; then
				source_user_script "$_esm_mod_dir/$script"
				_esm_sourced_result=$?
				cd "$_esm_mod_dir" || {
					log_error "Cannot cd to module $1"
					[ "$_esm_sourced_result" != 0 ] || _esm_sourced_result=1
				}
				(exit "$_esm_sourced_result")
			elif [ "$SUDO_USER" ]; then
				sudo_script sudo_as_user "$_esm_mod_dir/$script"
			else
				(
					"$_esm_mod_dir/$script"
				)
			fi
			result=$?
			group_result=$((group_result + result))
		else
			log_trace "Skipping $script..."
		fi
	done
	resume_globbing
	cd "$_esm_saved_dir" || true
}

do_expand_entries() {
	while [ "$1" ]; do
		# Extracting condition, if there is
		condition="$(get_condition "$1")"
		# TODO: .condition files and $HEADLESS variable !!!
		log_trace "Trying to expand $(get_entry "$1")..."

		[ "$condition" ] && log_trace "...with condition $condition..."

		_dee_condition_status=0
		eval_condition "$condition" "$@" || _dee_condition_status=$?
		if [ "$_dee_condition_status" = 2 ]; then
			_dee_entry=$(get_entry "$1")
			module_failed "Syntax error in the condition of entry $_dee_entry. \
Skipping. $condition"
			shift
			continue
		elif [ "$_dee_condition_status" != 0 ]; then
			log_info "Condition ($condition) for $1 was not met, skipping"
			shift
			continue
		fi

		# Without its condition, so that each module, preset and tag
		# resolves once, whatever condition its entries have
		_dee_entry=$(get_entry "$1")
		log_trace "Already resolved entries are: $resolved"
		if ! printf '%s\n' "$resolved" | grep -qxF -- "$_dee_entry"; then
			if [ -z "$resolved" ]; then
				resolved="$_dee_entry"
			else
				resolved="$resolved
$_dee_entry"
			fi
			case "$_dee_entry" in
				+*) get_entry "$1" && expand_members "$_dee_entry" in_preset ;;
				:*) expand_members "$_dee_entry" has_tag ;;
				*) # modules
					if [ "${expand_abstract_only:-0}" = 0 ]; then
						call_with_lines do_expand_entries \
							"$(get_dependencies "$(get_entry "$1")")"
					fi
					get_entry "$1"
					;;
			esac
			log_trace "...done resolving $1"
		else
			log_trace "...already resolved $1"
		fi
		shift
	done
}

expand_members() {
	_em_members=$("$2" "${1#?}")
	[ "$_em_members" ] || log_warning "Entry matches nothing: $1"
	call_with_lines do_expand_entries "$_em_members"
}

# Sets final_module_list and expanded_presets. do_expand_entries runs in a
# subshell, so it prints both, presets with their + prefix.
expand_entries() {
	_ee_lines=$(_ee_failed=$failed_modules && do_expand_entries "$@" &&
		[ "$failed_modules" = "$_ee_failed" ]) || module_failed
	final_module_list=$(printf '%s\n' "$_ee_lines" | grep -v '^+')
	expanded_presets=$(printf '%s\n' "$_ee_lines" | grep '^+')
}

expand_abstract_entries() {
	expand_abstract_only=1
	expand_entries "$@"
	expand_abstract_only=
}

# Turns globbing off, such as for the word list of a for loop. Call
# resume_globbing first in the loop body and after the loop, before any other
# pause_globbing.
pause_globbing() {
	case $- in *f*) _globbing_paused= ;; *) _globbing_paused=1 ;; esac
	set -f
}

# Turns globbing on again, unless it was off before pause_globbing
resume_globbing() {
	if [ "$_globbing_paused" ]; then
		set +f
	fi
}

# Calls $1 with each line of $2 as one argument, without globbing the lines
call_with_lines() {
	_cwl_command=$1
	pause_globbing
	_cwl_ifs=$IFS
	IFS='
'
	# shellcheck disable=SC2086 # intentional newline split, globbing off
	set -- $2
	IFS=$_cwl_ifs
	resume_globbing
	"$_cwl_command" "$@"
}

init_modules() {
	log_info "Initializing modules $*"
	while [ "$1" ]; do
		init_scripts_in_module=$(scripts_of_kind_in_module "$1" init |
			sort_script_names)
		execute_scripts_for_module "$1" "$init_scripts_in_module" "1"
		shift
	done
}

source_modules_envs() {
	log_info "Sourcing modules envs $*"
	while [ "$1" ]; do
		env_scripts_in_module=$(scripts_of_kind_in_module "$1" env |
			sort_script_names)
		log_trace "Environmental scripts in $1 are $env_scripts_in_module"
		execute_scripts_for_module "$1" "$env_scripts_in_module" "1"
		shift
	done
}

# Sources the user env scripts of a module and skips its root and sudo ones
# 1: module name
source_user_envs_of_module() {
	log_info "Sourcing the user envs of $1"
	env_scripts_in_module=$(scripts_of_kind_in_module "$1" env |
		sort_script_names | without_root_scripts "$1")
	log_trace "User environmental scripts in $1 are $env_scripts_in_module"
	execute_scripts_for_module "$1" "$env_scripts_in_module" "1"
}

# Prints the script names of stdin whose privilege is neither root nor sudo
# 1: module name, for the log
without_root_scripts() {
	while IFS= read -r _wrs_name; do
		read_script_privilege "$_wrs_name"
		case "$script_privilege" in
			root | sudo)
				log_info "Skipping $_wrs_name, the condition of $1 failed"
				;;
			*) printf '%s\n' "$_wrs_name" ;;
		esac
	done
}

update_modules() {
	log_info "Updating modules $*"
	while [ "$1" ]; do
		if ! is_module_name "$1"; then
			module_failed "Module $1 not found. Skipping"
			shift
			continue
		fi
		if ! check_module_condition "$1"; then
			log_module_condition_skip "$1"
			shift
			continue
		fi

		# Source env
		source_modules_envs "$1"
		[ "$group_result" = 0 ] || module_failed

		update_scripts_in_module=$(scripts_of_kind_in_module "$1" update |
			sort_script_names)
		execute_scripts_for_module "$1" "$update_scripts_in_module"
		[ "$group_result" = 0 ] || module_failed
		shift
	done
}

remove_modules() {
	log_trace "Removing modules $*"
	while [ "$1" ]; do
		if ! is_module_name "$1"; then
			module_failed "Module $1 not found. Skipping"
			shift
			continue
		fi
		module_applies=1
		if ! check_module_condition "$1"; then
			# An installed module keeps its links and its hash, so -r removes
			# them without its remove scripts. A syntax error leaves the
			# module as it is.
			if [ "$condition_status" = 2 ] ||
				[ ! -e "$(hashfile_of "$1")" ]; then
				log_module_condition_skip "$1"
				shift
				continue
			fi
			log_info "Condition on $1 failed. No remove scripts. $condition"
			module_applies=
		fi

		# The user env scripts can set the targets of the unstow. The root and
		# sudo ones need the condition, like the remove scripts.
		if [ "$module_applies" ]; then
			source_modules_envs "$1"
		else
			source_user_envs_of_module "$1"
		fi
		[ "$group_result" = 0 ] || module_failed

		# Only run the remove scripts with -rr, a single r just unstows
		if [ "$remove_count" -ge 2 ] && [ "$module_applies" ]; then
			log_info "Hard remove $1"
			remove_scripts_in_module=$(scripts_of_kind_in_module "$1" \
				remove | sort_script_names)
			execute_scripts_for_module "$1" "$remove_scripts_in_module"
			[ "$group_result" = 0 ] || module_failed
		else
			log_info "Soft remove $1"
		fi

		# Stowing is hard disabled on windows
		if [ -z "$windows" ]; then
			unstow_modules "$1"
		fi

		# remove hashfile to mark as uninstalled
		[ "${PONT_DRY_FLAG:-0}" = 1 ] || [ ! -e "$(hashfile_of "$1")" ] ||
			rm "$(hashfile_of "$1")"

		shift
	done
}

do_stow() {
	# $1: the packages parent directory
	# $2: target directory
	# $3: package name
	# $4: stowmode  "stow" | "unstow"

	log_trace "Stowing package $3 to $2 from $1"

	if ! is_installed stow; then
		die "stow is not installed!"
	fi
	if [ ! -d "$1" ]; then
		die "package not found!
	$1
	$2
	$3"
	fi
	if [ "$2" ] && [ ! -d "$2" ]; then
		log_warning "target directory does not exist, creating!
	$1
	$2
	$3"
		[ "${PONT_DRY_FLAG:-0}" = 1 ] || as_user mkdir -p "$2"
	fi
	if [ ! "$3" ]; then
		die "no package name!
	$1
	$2
	$3"
	fi

	if [ "${PONT_DRY_FLAG:-0}" != 1 ]; then
		if [ ! "$2" ]; then
			case ${3%%.*} in
				[0-9]* | *[!A-Za-z0-9_]*)
					log_error "Not a variable name in the target of package $3"
					;;
				*)
					log_error "Target variable ${3%%.*} of $3 is empty or not \
exported"
					;;
			esac
			[ "$stow_mode" = "stow" ] && stow_failed "$3"
			return
		fi
		# Package target symlinks are always cleaned
		clean_package_symlinks "$1/$3" "$2"
		# A failed simulation keeps every link of the package
		if [ "$stow_mode" = "stow" ] && ! check_stow "$1" "$2" "$3"; then
			stow_failed "$3"
			return
		fi
		# Not stow -R, which keeps the unchanged links, so that file watchers
		# see every link change: https://github.com/aspiers/stow/issues/69
		as_user stow -D -d "$1" -t "$2" "$3"
		if [ "$stow_mode" = "stow" ]; then
			as_user stow -S -d "$1" -t "$2" "$3" || stow_failed "$3"
		fi
		log_trace "Stowed $1"
	fi
}

check_stow() {
	# $1: the packages parent directory
	# $2: target directory
	# $3: package name
	# Simulates the restow. Prints the output of stow only when it fails.
	if ! _cs_output=$(as_user stow -n -R -d "$1" -t "$2" "$3" 2>&1); then
		printf '%s\n' "$_cs_output" >&2
		return 1
	fi
}

stow_failed() {
	# $1: package name
	# Fails the module like a failed install script, so pont deletes its hash
	log_error "stow failed for package $1"
	total_result=$((${total_result:-0} + 1))
}

module_failed() {
	[ "$#" = 0 ] || log_error "$@"
	failed_modules=$((failed_modules + 1))
}

stow_package() {
	# receives a stowmode "stow" | "unstow"
	# then a list of directories of packages inside modules
	stow_mode="$1"
	log_trace "Stowing packages $*"
	shift
	while [ "$1" ]; do

		if [ "$(basename "$1" | cut -d '.' -f 3)" ]; then
			stow_condition="$(basename "$1" | cut -d '.' -f 2)"
			(
				pont_stow_condition_matches() { return 2; } || exit 2
				# shellcheck source=/dev/null
				. "$pont_lib_location/stow-condition.sh" || exit 2
				pont_stow_condition_matches "$stow_condition" "$(basename "$1")"
				case $? in 0) exit 0 ;; 1) exit 3 ;; *) exit 2 ;; esac
			)
			case $? in
				0) ;;
				3)
					shift
					continue
					;;
				*) die "Failed to load stow condition helper" ;;
			esac
		fi

		log_trace "Do stowing $1"
		do_stow "$(printf '%s\n' "${1%/*}" | sed 's|^$|/|')" \
			"$(package_target "$(basename "$1")")" \
			"$(basename "$1")" \
			"$stow_mode"
		shift
	done

}

package_target() {
	# $1: package name
	# The variable before the first dot names the target. A relative value is
	# under PONT_TARGET. Without a variable, as in .module, the target is
	# PONT_TARGET. An empty or unset variable, or a segment that is not a
	# variable name, gives an empty target.
	_pt_variable="${1%%.*}"
	case $_pt_variable in
		'')
			printf '%s\n' "$PONT_TARGET"
			return
			;;
		[0-9]* | *[!A-Za-z0-9_]*) return ;;
	esac
	# A child shell reads the variable, so only an exported one counts
	_pt_value=$(/bin/sh -c "printf '%s' \"\$$_pt_variable\"")
	case $_pt_value in
		'' | /*) printf '%s\n' "$_pt_value" ;;
		*) printf '%s\n' "$PONT_TARGET/$_pt_value" ;;
	esac
}

# Prints the package directories of module $1, one on each line
module_packages() {
	find "$PONT_MODULES_HOME/$1" -mindepth 1 -maxdepth 1 -type d \
		-iname "*.$(literal_pattern "$1")"
}

stow_each_package() {
	stow_package "stow" "$@"
}

unstow_each_package() {
	stow_package "unstow" "$@"
}

stow_modules() {
	log_trace "Stow modules $*"
	while [ "$1" ]; do
		call_with_lines stow_each_package "$(module_packages "$1")"
		shift
	done
}

unstow_modules() {
	log_trace "Unstow modules $*"
	while [ "$1" ]; do
		call_with_lines unstow_each_package "$(module_packages "$1")"
		shift
	done
}

make_module() {
	if [ "${PONT_MAKE_ENABLED:-1}" = 1 ] &&
		[ -e "$PONT_MODULES_HOME/$1/Makefile" ]; then
		if [ "${PONT_DRY_FLAG:-0}" = 1 ]; then
			log_trace "Make would run in $1"
			return 0
		fi
		if ! is_installed "make"; then
			log_error "Make not available"
			return 1
		fi
		cd "$PONT_MODULES_HOME/$1" || return 1
		as_user make
	fi
}

powershell_script_filter() {
	if [ "$windows" ]; then
		grep "^.*ps1$"
	else
		grep -v "^.*ps1$"
	fi
}

# The number of the first segment orders the groups. Names with the same
# number, such as 01 and 1, follow in byte order, which keeps groups together.
get_install_scripts_in_module() {
	scripts_of_kind_in_module "$1" install |
		sort_script_names -t . -k 1,1n | powershell_script_filter
}

install_module() {
	warn_unused_script_condition_files "$1"
	warn_not_script_files "$1"
	scripts_in_module=$(get_install_scripts_in_module "$1")
	log_trace "Scripts in module for $1 are:
$scripts_in_module"
	groups_in_module=$(printf '%s\n' "$scripts_in_module" |
		sed 's/\..*//g' | uniq)
	pause_globbing
	for group in $groups_in_module; do
		resume_globbing
		# shellcheck disable=SC2016
		group_scripts=$(printf '%s\n' "$scripts_in_module" |
			_im_group=$group awk 'index($0, ENVIRON["_im_group"] ".") == 1')
		group_scripts_to_run=
		pause_globbing
		for script in $group_scripts; do
			resume_globbing
			if ! package_manager_scripts_enabled &&
				script_requires_package_manager "$script"; then
				# Counted as done when skipped, even without its package
				# manager, so the fallbacks of the group do not run
				group_scripts_to_run="$group_scripts_to_run
$script"
			# at least 4 section long, so there is a condition
			elif [ "$(printf '%s\n' "$script" | cut -d '.' -f 4)" ]; then
				script_condition="$(printf '%s\n' "$script" | cut -d '.' -f 3)"
				if [ "$script_condition" = "fallback" ]; then
					log_trace "fallback script"
					group_scripts_to_run="$group_scripts_to_run
$script"
				elif [ "${script_condition#\$}" = "$script_condition" ]; then
					log_trace "condition $script_condition is a command"
					is_installed "$script_condition" &&
						group_scripts_to_run="$group_scripts_to_run
$script"
				elif ! _im_value=$(segment_variable_value "$script_condition"); then
					log_error "Not a variable name in the condition of \
$script. Skipping."
				elif [ "$_im_value" ]; then
					log_trace "condition $script_condition is a set variable"
					group_scripts_to_run="$group_scripts_to_run
$script"
				fi
			else
				# else it has no condition
				group_scripts_to_run="$group_scripts_to_run
$script"
			fi
		done
		resume_globbing
		group_scripts_without_fallback=$(printf '%s\n' "$group_scripts_to_run" |
			grep -v 'fallback')

		group_fallback_scripts=$(printf '%s\n' "$group_scripts_to_run" |
			grep 'fallback')

		log_trace "scripts to execute after conditions
$group_scripts_without_fallback"

		group_result=0
		if [ "$group_scripts_without_fallback" ]; then
			execute_scripts_for_module "$1" "$group_scripts_without_fallback"
		elif [ "$group_fallback_scripts" ]; then
			log_info "No other script of group $group for $1 applies, \
running fallbacks:
$group_fallback_scripts"

			execute_scripts_for_module "$1" "$group_fallback_scripts"
		fi

		total_result=$((total_result + group_result))
	done
	resume_globbing
}

do_hash() {
	tar --exclude="$(literal_pattern \
		"$PONT_MODULES_HOME/$1/$PONT_HASHFILE_NAME")" \
		-cf - "$PONT_MODULES_HOME/$1" 2>/dev/null | "$HASH_COMMAND"
}

do_hash_module() {
	[ "$PONT_HASH_HOME" ] && mkdir -p "$PONT_HASH_HOME"
	do_hash "$1" >"$(hashfile_of "$1")"
}

hash_module() {
	if [ "${PONT_DRY_FLAG:-0}" = 0 ]; then
		log_success "Successfully installed $1"

		if [ "$SUDO_USER" ]; then
			# shellcheck disable=SC2016
			sudo_as_user sh -c 'mkdir -p "$(dirname "$4")" &&
					tar --exclude="$3" -cf - "$1" 2>/dev/null | $2 > "$4"' \
				_ "$PONT_MODULES_HOME/$1" "$HASH_COMMAND" \
				"$(literal_pattern \
					"$PONT_MODULES_HOME/$1/$PONT_HASHFILE_NAME")" \
				"$(hashfile_of "$1")"
		else
			do_hash_module "$1"
		fi
	fi
}

check_module_condition() {
	# Sets condition and condition_status, the return of eval_condition
	condition=
	condition_status=0
	if [ -e "$PONT_MODULES_HOME/$1/$PONT_CONDITIONFILE_NAME" ]; then
		condition="$(awk "$awk_print_normalized_lines" \
			"$PONT_MODULES_HOME/$1/$PONT_CONDITIONFILE_NAME")"
		eval_condition "$condition" "$1" || condition_status=$?
	fi
	[ "$condition_status" = 0 ]
}

# Logs why module $1 is skipped, after check_module_condition failed
log_module_condition_skip() {
	if [ "$condition_status" = 2 ]; then
		module_failed "Syntax error in the condition of $1. Skipping. $condition"
	else
		log_info "Condition on $1 failed. Skipping. $condition"
	fi
}

execute_modules() {
	while [ "$1" ]; do
		total_result=0
		old_hash=
		new_hash=
		log_trace "Checking if module exists: $PONT_MODULES_HOME/$1"
		if ! is_module_name "$1"; then
			module_failed "Module $1 not found. Skipping"
			shift
			continue
		fi

		if ! check_module_condition "$1"; then
			log_module_condition_skip "$1"
			shift
			continue
		fi

		log_info "Installing $1"

		# Only calculate the hashes if we going to use it
		if [ "${PONT_FORCE_FLAG:-0}" = 0 ]; then
			old_hash=$(cat "$(hashfile_of "$1")" 2>/dev/null)
			new_hash=$(do_hash "$1")

			if [ "$old_hash" = "$new_hash" ]; then
				log_trace "${C_GREEN}hash match $old_hash $new_hash"
			else
				log_trace "${C_RED}hash mismatch $old_hash $new_hash"
			fi
		fi

		# Source env, regardless, so the environment of the dependencies
		# are available
		source_modules_envs "$1"
		total_result=$group_result

		if [ "${PONT_FORCE_FLAG:-0}" = 1 ] ||
			[ "$old_hash" != "$new_hash" ]; then

			if [ "${PONT_FORCE_FLAG:-0}" != 1 ] && is_deprecated "$1"; then
				log_warning "$1 is deprecated"
				[ "$total_result" = 0 ] || module_failed
				shift
				continue
			fi

			if [ "${PONT_DRY_FLAG:-0}" = 1 ]; then
				log_trace "Dotmodule $1 would be installed"
			else
				log_trace "Applying dotmodule $1"
			fi

			init_modules "$1"
			total_result=$((total_result + group_result))

			# Stowing is hard disabled on windows
			if [ -z "$windows" ]; then
				stow_modules "$1"
			fi

			# Make isn't a separate step because there only
			# should be one single install step so that the hashes
			# and the result can be determined in a single step
			# It's mutually exclusive with normal scripts, will only run
			# When no numbered scripts exist
			if [ -z "$(get_install_scripts_in_module "$1")" ]; then
				make_module "$1" || total_result=$((total_result + 1))
			fi

			install_module "$1"

			if [ "$total_result" = 0 ]; then
				# Calculate fresh hash on success
				hash_module "$1"
			else
				module_failed "Installation failed $1"
				[ "${PONT_DRY_FLAG:-0}" = 1 ] || [ ! -e "$(hashfile_of "$1")" ] ||
					rm "$(hashfile_of "$1")"
			fi

		else
			log_info "$1 is already installed and no changes are detected"
			[ "$total_result" = 0 ] || module_failed
		fi
		shift
	done
}

## Actions

action_fix_permissions() {
	(
		unset IFS
		# shellcheck source=/dev/null
		. "$pont_lib_location/permissions.sh"
		pont_fix_permissions "$PONT_MODULES_HOME"
	)
}

action_clean_symlinks() {
	# Remove incorrect symlinks in PONT_TARGET
	clean_symlinks "$PONT_TARGET"
}

action_expand_selected() {
	log_info "Set final module list to every selected and expanded module"
	final_module_list=

	if [ "$PONT_NO_BASE_FLAG" != 1 ]; then
		pause_globbing
		old_ifs=$IFS
		IFS=' '
		for base_module in $PONT_BASE_MODULES; do
			IFS=$old_ifs
			resume_globbing
			entries_selected="${base_module}
${entries_selected}"
		done
		IFS=$old_ifs
		resume_globbing
	fi
	call_with_lines expand_entries "$entries_selected"
	log_info "Final module list is:
$final_module_list"
}

action_expand_all() {
	log_info "Set final module list to every module, expanding them."
	final_module_list=
	[ ! "$all_modules" ] && get_all_modules
	call_with_lines expand_entries "$all_modules"
	log_info "Final module list is:
$final_module_list"
}

action_expand_installed() {
	log_info "Set final module list to every installed and expanded module."
	final_module_list=
	[ ! "$all_installed_modules" ] && get_all_installed_modules
	call_with_lines expand_entries "$all_installed_modules"
	log_info "Final module list is:
$final_module_list"
}

action_expand_outdated() {
	log_info "Set final module list to every installed, outdated module," \
		"expanding them."
	final_module_list=
	[ ! "$all_outdated_modules" ] && get_all_outdated_modules
	call_with_lines expand_entries "$all_outdated_modules"
	log_info "Final module list is:
$final_module_list"
}

action_expand_default_if_not_yet() {
	# If no expansion happened at this point, execute the default one
	[ "${final_module_list+set}" ] || "$PONT_DEFAULT_EXPANSION_ACTION"
}

action_expand_none() {
	log_info "Set final module list only to the selected modules," \
		"no dependency expansion."
	final_module_list=
	call_with_lines expand_abstract_entries "$entries_selected"
	log_info "Final module list is:
$final_module_list"
}

action_list_modules_to_install() {
	log_info "List modules to install:"
	printf '%s\n' "$final_module_list"
}

action_remove_modules() {
	call_with_lines remove_modules "$final_module_list"
}

action_execute_modules() {
	call_with_lines execute_modules "$final_module_list"
}

action_update_modules() {
	call_with_lines update_modules "$final_module_list"
}

do_yank() {
	yank_preset_files=
	pause_globbing
	for preset in $expanded_presets; do
		resume_globbing
		preset_name=$(printf '%s\n' "$preset" | cut -d '+' -f 2-)
		case $preset_name in
			'' | */* | . | ..) die "Invalid preset $preset, nothing yanked" ;;
		esac
		preset_file_name="$preset_name$PONT_PRESET_EXTENSION"
		preset_file=$(find "$PONT_PRESETS_HOME" -type f \
			-name "$(literal_pattern "$preset_file_name")")
		case $preset_file in
			'')
				log_warning "Preset $preset_file_name not found, not yanked"
				continue
				;;
			*'
'*)
				die "More than one $preset_file_name, nothing yanked:
$preset_file"
				;;
		esac
		yank_preset_files="$yank_preset_files$preset_file
"
	done
	resume_globbing
	for _dy_module in "$@"; do
		is_module_name "$_dy_module" ||
			die "Invalid or missing module $_dy_module, nothing yanked"
	done
	if [ "${PONT_DRY_FLAG:-0}" = 1 ]; then
		log_trace "Would create yank target $yank_target"
	else
		as_user mkdir -p "$yank_target" ||
			die "Failed to create yank target $yank_target"
	fi
	while [ "$1" ]; do
		if [ "${PONT_DRY_FLAG:-0}" = 1 ]; then
			log_info "Would yank $PONT_MODULES_HOME/$1 to $yank_target/$1"
		else
			log_info "Yanking $PONT_MODULES_HOME/$1 to $yank_target/$1"
			as_user cp -r "$PONT_MODULES_HOME/$1" "$yank_target/$1" ||
				die "Failed to yank $1 to $yank_target/$1"
		fi
		shift
	done
	printf '%s' "$yank_preset_files" | while IFS= read -r preset_file; do
		if [ "${PONT_DRY_FLAG:-0}" = 1 ]; then
			log_info "Would yank $preset_file to $yank_target/${preset_file##*/}"
		else
			as_user cp "$preset_file" "$yank_target/${preset_file##*/}" || exit 1
		fi
	done || die "Failed to yank preset to $yank_target"
}

action_yank() {
	call_with_lines do_yank "$final_module_list"
}

# Shows the arguments in a whiptail checklist and prints each selected one on a
# line of its own
ask_checklist() {
	for _ac_entry; do
		shift
		set -- "$@" "$_ac_entry" "$_ac_entry" OFF
	done
	whiptail --separate-output --clear --notags \
		--title 'Select modules to install' \
		--checklist 'Space changes selection, enter approves' \
		0 0 0 "$@" 3>&1 1>&2 2>&3 3>&-
}

ask_entries() {
	is_installed whiptail || die "No whiptail installed"

	[ ! "$all_modules" ] && get_all_modules
	[ ! "$all_tags" ] && get_all_tags
	[ ! "$all_presets" ] && get_all_presets

	log_trace "Manual module input"

	entries_selected=$(call_with_lines ask_checklist "$(
		printf '%s\n' "$all_presets" | sed -e '/^$/d' -e 's/^/+/'
		printf '%s\n' "$all_tags" | sed -e '/^$/d' -e 's/^/:/'
		printf '%s\n' "$all_modules"
	)") || die "whiptail failed${entries_selected:+: $entries_selected}"
}

execute_queue() {
	log_trace "executing queue: $*"
	for action in "$@"; do
		log_info "Executing: $action"
		$action
	done
}

## Execution

IFS='
'
# parse_args can only exit its own subshell, so its failure has to be caught
# here, otherwise execution would fall through to the default install action
_pont_parsed_args=$(parse_args "$_args_with_params" "$@") || exit 1
config_files=
call_with_lines prescan_args "$_pont_parsed_args"
call_with_lines load_config_files "$config_files"
IFS='
'
call_with_lines interpret_args "$_pont_parsed_args"

# if nothing is selected, ask for modules
if [ "${PONT_CONFIG_FLAG:-0}" = 1 ] || [ $# -eq 0 ]; then
	ask_entries # config checked again to avoid double call on ask_entries
fi

# if nothing is in the execution queue, assume expand and execute
[ ! "$execution_queue" ] &&
	enqueue "action_expand_selected" "action_execute_modules"

if [ "$PONT_FIX_PERMISSIONS" = 1 ]; then
	execution_queue=$(
		unset IFS
		# shellcheck source=/dev/null
		. "$pont_lib_location/permissions.sh"
		pont_schedule_fix_permissions "$execution_queue"
	) || die "Failed to schedule permission fix"
fi

log_trace "Execution queue:
$execution_queue"

# shellcheck disable=SC2086
execute_queue $execution_queue

[ "$PONT_CLEAN_SYMLINKS" = 1 ] && action_clean_symlinks

set +a
[ "$failed_modules" = 0 ] || exit 1
