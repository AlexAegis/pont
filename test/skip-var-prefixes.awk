BEGIN {
	in_skip = 0
	skip_found = 0
	pat_count = 0
	assigned_count = 0
	err = 0
	if ("PONT_ASSIGNED" in ENVIRON) {
		n_ass = split(ENVIRON["PONT_ASSIGNED"], arr, "\n")
		for (idx = 1; idx <= n_ass; idx++) {
			if (arr[idx] != "") {
				assigned[arr[idx]] = 1
				assigned_count++
			}
		}
	}
}
!in_skip && /^function skip_var\(/ {
	in_skip = 1
	skip_found++
	next
}
in_skip && /^\}/ {
	in_skip = 0
	next
}
in_skip {
	sline = $0
	sub(/^[ \t]*#.*/, "", sline)
	sub(/[ \t]+#.*$/, "", sline)
	while (match(sline, /n ~ \/\^_\([^)]+\)_\//)) {
		pat_count++
		expr = substr(sline, RSTART, RLENGTH)
		if (RSTART + RLENGTH <= length(sline)) {
			sline = substr(sline, RSTART + RLENGTH)
		} else {
			sline = ""
		}
		sub(/^n ~ \/\^_\(/, "", expr)
		sub(/\)_\/$/, "", expr)
		np = split(expr, parts, "[|]")
		if (np == 0) {
			printf "EMPTY prefix pattern in skip_var\n"
			err = 1
		}
		for (idx = 1; idx <= np; idx++) {
			p = parts[idx]
			if (p !~ /^[a-z]+$/) {
				printf "INVALID prefix entry in skip_var: %s\n", p
				err = 1
				continue
			}
			if (p in seen) {
				printf "DUPLICATE prefix in skip_var: %s\n", p
				err = 1
				continue
			}
			seen[p] = 1
			matched = 0
			if (assigned_count > 0) {
				for (v in assigned) {
					if (index(v, "_" p "_") == 1) {
						matched = 1
						break
					}
				}
			}
			if (!matched) {
				printf "STALE prefix in skip_var: %s\n", p
				err = 1
			}
		}
	}
}
END {
	if (skip_found != 1) {
		printf "Expected 1 skip_var, found %d\n", skip_found
		exit 1
	}
	if (pat_count < 1) {
		printf "Expected prefix pattern in skip_var, found 0\n"
		exit 1
	}
	exit err
}
