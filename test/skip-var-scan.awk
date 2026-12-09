function record(v) {
	if (v ~ /^_[a-z]+_[A-Za-z0-9_]*$/) {
		assigned[v] = 1
		assigned_count++
	}
}
function scan_arith(expr,    rest, re, tok) {
	re = "(^|[^A-Za-z0-9_])_[a-z]+_[A-Za-z0-9_]*[ \t]*" \
		"([+*\\/%&|^-]|<<|>>)?=([^=]|$)"
	rest = expr
	while (match(rest, re)) {
		tok = substr(rest, RSTART, RLENGTH)
		sub(/^[^A-Za-z0-9_]/, "", tok)
		sub(/[ \t]*([+*\/%&|^-]|<<|>>)?=.*/, "", tok)
		record(tok)
		rest = substr(rest, RSTART + 1)
	}
}
function skip_opts(words, n, i) {
	while (i <= n) {
		if (words[i] == "\001") i += 2
		else if (words[i] ~ /^-/ && words[i] != "--") i++
		else break
	}
	if (i <= n && words[i] == "--") i++
	return i
}
function scan_segment(seg,    words, n, i, w, kw_re) {
	kw_re = "^(if|then|elif|else|do|while|until|!|time|command|\\{|\\})$"
	gsub(/(^|[ \t])[0-9]+\001/, " \001 ", seg)
	gsub(/\001/, " \001 ", seg)
	n = split(seg, words, /[ \t]+/)
	i = 1
	while (i <= n && words[i] == "") i++
	while (i <= n) {
		w = words[i]
		if (w == "\001") i += 2
		else if (w ~ kw_re) i++
		else if (match(w, /^[A-Za-z_][A-Za-z0-9_]*=/)) {
			record(substr(w, 1, RLENGTH - 1))
			i++
		} else break
	}
	if (i > n) return
	w = words[i]
	if (w == "for") {
		i++
		while (i <= n && words[i] == "\001") i += 2
		if (i <= n) record(words[i])
	} else if (w == "read") {
		i = skip_opts(words, n, i + 1)
		while (i <= n) {
			if (words[i] == "\001") i += 2
			else if (words[i] ~ /^[A-Za-z_][A-Za-z0-9_]*$/) {
				record(words[i])
				i++
			} else break
		}
	} else if (w ~ /^(export|readonly|local|typeset)$/) {
		i = skip_opts(words, n, i + 1)
		while (i <= n) {
			if (words[i] == "\001") i += 2
			else {
				if (match(words[i], /^[A-Za-z_][A-Za-z0-9_]*=/)) {
					record(substr(words[i], 1, RLENGTH - 1))
				}
				i++
			}
		}
	}
}
function scan_code(text,    segs, n, i) {
	gsub(/<<-|<<|>>|<>|<&|>&|>\|/, "\001", text)
	gsub(/[<>]/, "\001", text)
	gsub(/[;&|]+/, "\n", text)
	n = split(text, segs, "\n")
	for (i = 1; i <= n; i++) scan_segment(segs[i])
}
