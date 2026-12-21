#!/bin/sh

pont_parse_dscl_home() {
	printf '%s\n' "$1" | LC_ALL=C awk '
		BEGIN { bad = 0; found = 0; home = "" }
		NR == 1 {
			if ($0 !~ /^NFSHomeDirectory:/) {
				bad = 1
				next
			}
			sub(/^NFSHomeDirectory:[ \t]*/, "")
			if (length($0) > 0) {
				home = $0
				found = 1
			}
			next
		}
		NR == 2 && !bad && !found {
			if ($0 !~ /^[ \t]+/) {
				bad = 1
				next
			}
			sub(/^[ \t]+/, "")
			if (length($0) > 0) {
				home = $0
				found = 1
			} else {
				bad = 1
			}
			next
		}
		{ bad = 1 }
		END {
			if (bad || !found) exit 1
			print home
		}
	'
}

pont_dscl_home() {
	case $1 in
		'' | . | .. | -* | */* | *'
'*) return 1 ;;
	esac
	ph_raw=$(dscl . -read "/Users/$1" NFSHomeDirectory 2>/dev/null) || return 1
	ph_home=$(pont_parse_dscl_home "$ph_raw") || return 1
	case $ph_home in
		/*) printf '%s\n' "$ph_home" ;;
		*) return 1 ;;
	esac
}

pont_getent_home() {
	case $1 in
		'' | -* | *:* | *'
'*) return 1 ;;
	esac
	ph_entry=$(getent passwd "$1" 2>/dev/null) || return 1
	ph_home=$(printf '%s\n' "$ph_entry" | LC_ALL=C awk -F: '
		BEGIN { bad = 0; home = "" }
		NR == 1 { home = $6; next }
		{ bad = 1 }
		END {
			if (bad || NR != 1) exit 1
			print home
		}
	') || return 1
	case $ph_home in
		/*) printf '%s\n' "$ph_home" ;;
		*) return 1 ;;
	esac
}

pont_get_home() {
	ph_user=${SUDO_USER:-${USER:-}}
	if is_installed getent && pont_getent_home "$ph_user"; then
		return 0
	fi
	if is_installed dscl && pont_dscl_home "$ph_user"; then
		return 0
	fi
	if [ -n "${SUDO_USER:-}" ]; then
		printf '%s\n' "Failed to resolve home directory for SUDO_USER: $SUDO_USER" >&2
		return 1
	fi
	printf '%s\n' "$HOME"
}
