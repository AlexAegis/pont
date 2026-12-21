#!/bin/sh

pont_stow_condition_matches() {
	case $1 in
		'!$'*)
			if ! psc_value=$(segment_variable_value "${1#!}" && printf .); then
				log_error "Not a variable name in the condition of package $2. Skipping."
				return 1
			fi
			[ "$psc_value" = . ]
			;;
		'$'*)
			if ! psc_value=$(segment_variable_value "$1" && printf .); then
				log_error "Not a variable name in the condition of package $2. Skipping."
				return 1
			fi
			[ "$psc_value" != . ]
			;;
		*)
			log_trace "Stow condition $1 is a command"
			is_installed "$1" || return 1
			;;
	esac
}
