function flush_frame(d) {
	if (buf[d] != "") {
		scan_code(buf[d])
		buf[d] = ""
	}
}
function emit_parent_dot(d) {
	if (mode[d] == 3) buf[d] = buf[d] "0"
	else if (mode[d] != 0) return
	else if (c_pat[d]) {
		c_pat_seen[d] = 1
		pat_word[d] = pat_word[d] "."
	} else {
		buf[d] = buf[d] "."
		cur_word[d] = cur_word[d] "."
	}
}
function init_frame(d, m, ctok, subf, pdq) {
	mode[d] = m
	close_tok[d] = ctok
	is_sub[d] = subf
	p_dq[d] = pdq
	buf[d] = cur_word[d] = pat_word[d] = ""
	c_depth[d] = c_wait_in[d] = c_pat[d] = c_pat_seen[d] = aparen[d] = 0
	hd_cnt[d] = hd_idx[d] = hd_owner[d] = 0
	cmd_start[d] = 1
}
function push_frame(m, ctok, subf, pdq) {
	depth++
	init_frame(depth, m, ctok, subf, pdq)
}
function finish_word(d,    w) {
	if (c_pat[d]) {
		if (!c_pat_seen[d] && pat_word[d] == "esac" && c_depth[d] > 0) {
			c_depth[d]--
			c_pat[d] = 0
			cmd_start[d] = 1
		} else if (pat_word[d] != "") c_pat_seen[d] = 1
		pat_word[d] = ""
		return
	}
	w = cur_word[d]
	cur_word[d] = ""
	if (w == "") return
	if (c_wait_in[d] == 1) {
		c_wait_in[d] = 2
		cmd_start[d] = 0
	} else if (c_wait_in[d] == 2 && w == "in") {
		flush_frame(d)
		c_wait_in[d] = 0
		c_depth[d]++
		c_pat[d] = 1
		c_pat_seen[d] = 0
		pat_word[d] = ""
	} else if (w == "case" && cmd_start[d]) {
		c_wait_in[d] = 1
		cmd_start[d] = 0
	} else if (w == "esac" && cmd_start[d] && c_depth[d] > 0) {
		c_depth[d]--
		cmd_start[d] = 1
	} else if (cmd_start[d] &&
		w ~ /^(if|then|elif|else|fi|do|done|while|until|!|\{|\})$/) {
		cmd_start[d] = 1
	} else cmd_start[d] = 0
}
function hd_scope(d) {
	while (d > base_d && !is_sub[d]) d--
	return d
}
function queue_heredoc(raw,    stripped, tok, quoted, dl, s) {
	if (!match(raw, /^<<-?[ \t]*[^ \t;&|()<>]+/)) return
	tok = substr(raw, RSTART, RLENGTH)
	if (tok ~ /^<<<$/) return
	stripped = (tok ~ /^<<-/)
	sub(/^<<-?[ \t]*/, "", tok)
	quoted = (tok ~ /[\047"\\]/)
	dl = tok
	gsub(/[\047"\\]/, "", dl)
	if (dl != "") {
		s = hd_scope(depth)
		hd_cnt[s]++
		hd_q_delim[s, hd_cnt[s]] = dl
		hd_q_strip[s, hd_cnt[s]] = stripped
		hd_q_quoted[s, hd_cnt[s]] = quoted
	}
}
function pop_code_frame(    was_sub) {
	finish_word(depth)
	flush_frame(depth)
	if (c_depth[depth] != 0 || c_wait_in[depth] != 0 ||
		(is_sub[depth] && hd_cnt[depth] > 0)) {
		unbal = 1
	}
	was_sub = is_sub[depth]
	depth--
	if (was_sub) emit_parent_dot(depth)
	else cmd_start[depth] = 1
}
function try_dollar(line, i, len, cur_dq,    nxt, pn) {
	if (i >= len) return 0
	nxt = substr(line, i + 1, 1)
	if (nxt == "(") {
		if (i + 2 <= len && substr(line, i + 2, 1) == "(") {
			push_frame(3, "))", 1, 0)
			return 2
		}
		push_frame(0, ")", 1, 0)
		return 1
	}
	if (nxt == "{") {
		if (i + 2 <= len &&
			match(substr(line, i + 2), /^_[a-z]+_[A-Za-z0-9_]*:?=/)) {
			pn = substr(line, i + 2, RLENGTH - 1)
			sub(/:$/, "", pn)
			record(pn)
		}
		push_frame(2, "}", 1, cur_dq)
		return 1
	}
	return 0
}
function lex_bt(body,    blines, bn, bi, s_base, s_depth, s_sq) {
	s_base = base_d
	s_depth = depth
	s_sq = in_sq
	base_d = depth + 1
	depth = base_d
	in_sq = 0
	init_frame(base_d, 0, "", 0, 0)
	bn = split(body, blines, "\n")
	for (bi = 1; bi <= bn; bi++) process_line(blines[bi])
	if (!in_sq && depth == base_d) {
		finish_word(base_d)
		flush_frame(base_d)
	}
	if (in_sq || depth != base_d || hd_cnt[base_d] > 0 ||
		c_depth[base_d] != 0 || c_wait_in[base_d] != 0) {
		unbal = 1
	}
	base_d = s_base
	depth = s_depth
	in_sq = s_sq
}
function lex_line(line,    len, i, c, adv, prev, cont, m, nxt, bt_body) {
	len = length(line)
	cont = 0
	for (i = 1; i <= len; i++) {
		c = substr(line, i, 1)
		if (in_sq) {
			if (c == "\047") in_sq = 0
			continue
		}
		m = mode[depth]
		if (m == 5) {
			if (c == "\\") {
				if (i == len) {
					cont = 1
					break
				}
				nxt = substr(line, i + 1, 1)
				if (nxt == "$" || nxt == "`" || nxt == "\\" ||
					(p_dq[depth] && nxt == "\"")) {
					buf[depth] = buf[depth] nxt
				} else buf[depth] = buf[depth] "\\" nxt
				i++
			} else if (c == "`") {
				bt_body = buf[depth]
				depth--
				emit_parent_dot(depth)
				lex_bt(bt_body)
			} else buf[depth] = buf[depth] c
			continue
		}
		if (m == 1 || m == 2 || m == 4) {
			if (c == "\\") {
				if (i == len) cont = 1
				else i++
			} else if (m == 1 && c == "\"") depth--
			else if (m == 2 && c == "}") {
				depth--
				emit_parent_dot(depth)
			} else if (m == 2 && c == "\"") push_frame(1, "\"", 0, 0)
			else if (m == 2 && c == "\047" && !p_dq[depth]) in_sq = 1
			else if (c == "$") {
				adv = try_dollar(line, i, len, m == 2 ? p_dq[depth] : 1)
				if (adv > 0) i += adv
			} else if (c == "`") {
				push_frame(5, "`", 1,
					m == 1 ? 1 : (m == 2 ? p_dq[depth] : 0))
			}
			continue
		}
		if (m == 3) {
			if (c == "\\") {
				if (i == len) cont = 1
				else i++
			} else if (c == "$") {
				adv = try_dollar(line, i, len, 0)
				if (adv > 0) i += adv
				else buf[depth] = buf[depth] c
			} else if (c == "`") push_frame(5, "`", 1, 0)
			else if (c == "(") {
				aparen[depth]++
				buf[depth] = buf[depth] c
			} else if (c == ")" && aparen[depth] > 0) {
				aparen[depth]--
				buf[depth] = buf[depth] c
			} else if (c == ")" && i < len &&
				substr(line, i + 1, 1) == ")") {
				scan_arith(buf[depth])
				depth--
				emit_parent_dot(depth)
				i++
			} else buf[depth] = buf[depth] c
			continue
		}
		if (c == "\\") {
			if (i == len) {
				cont = 1
				break
			}
			i++
			emit_parent_dot(depth)
			continue
		}
		if (c == "\047") {
			in_sq = 1
			emit_parent_dot(depth)
			continue
		}
		if (c == "\"") {
			emit_parent_dot(depth)
			push_frame(1, "\"", 0, 0)
			continue
		}
		if (c == "`") {
			push_frame(5, "`", 1, 0)
			continue
		}
		if (c == "$") {
			adv = try_dollar(line, i, len, 0)
			if (adv > 0) {
				i += adv
				continue
			}
		}
		if (c == "#") {
			if (c_pat[depth]) {
				if (pat_word[depth] == "") break
			} else {
				prev = (buf[depth] == "") ? "" : \
					substr(buf[depth], length(buf[depth]), 1)
				if (prev == "" || prev ~ /[ \t;&|()<>]/) {
					finish_word(depth)
					break
				}
			}
		}
		if (c_pat[depth] && !c_pat_seen[depth] &&
			pat_word[depth] == "esac" && c_depth[depth] > 0 &&
			c ~ /[ \t;&|<>)]/) {
			finish_word(depth)
		}
		if (c == ";" && i < len && substr(line, i + 1, 1) == ";" &&
			c_depth[depth] > 0 && !c_pat[depth]) {
			finish_word(depth)
			flush_frame(depth)
			c_pat[depth] = 1
			c_pat_seen[depth] = 0
			pat_word[depth] = ""
			i++
			continue
		}
		if (c_pat[depth]) {
			if (c == ")") {
				c_pat[depth] = 0
				pat_word[depth] = ""
				cmd_start[depth] = 1
			} else if (c ~ /[ \t|(]/) {
				finish_word(depth)
				if (c == "|" || c == "(") c_pat_seen[depth] = 1
			} else pat_word[depth] = pat_word[depth] c
			continue
		}
		if (c == "(") {
			finish_word(depth)
			if (c_pat[depth]) {
				c_pat_seen[depth] = 1
				continue
			}
			flush_frame(depth)
			push_frame(0, ")", 0, 0)
			continue
		}
		if (c == ")" && depth > base_d && close_tok[depth] == ")") {
			pop_code_frame()
			continue
		}
		if (c == "<" && i < len && substr(line, i + 1, 1) == "<" &&
			(i == 1 || substr(line, i - 1, 1) != "<") &&
			(i + 2 > len || substr(line, i + 2, 1) != "<")) {
			queue_heredoc(substr(line, i))
		}
		if (c ~ /[ \t]/) {
			finish_word(depth)
			buf[depth] = buf[depth] " "
		} else if (c ~ /[<>]/) {
			finish_word(depth)
			buf[depth] = buf[depth] c
			cmd_start[depth] = 0
		} else if (c ~ /[;&|]/) {
			prev = (buf[depth] == "") ? "" : \
				substr(buf[depth], length(buf[depth]), 1)
			finish_word(depth)
			buf[depth] = buf[depth] c
			if (!((c == "&" && (prev == ">" || prev == "<")) ||
				(c == "|" && prev == ">"))) {
				cmd_start[depth] = 1
			}
		} else {
			buf[depth] = buf[depth] c
			cur_word[depth] = cur_word[depth] c
		}
	}
	if (!cont && !in_sq) {
		if (mode[depth] == 0) {
			finish_word(depth)
			flush_frame(depth)
			cmd_start[depth] = 1
		} else if (mode[depth] == 5) buf[depth] = buf[depth] "\n"
	}
	return cont
}
function start_heredoc(owner, h) {
	hd_idx[owner] = h
	if (hd_q_quoted[owner, h]) push_frame(6, "", 0, 0)
	else push_frame(4, "", 0, 1)
	hd_owner[depth] = owner
}
function process_line(line,    owner, chk, line_cont, s) {
	if (mode[depth] == 4 || mode[depth] == 6) {
		owner = hd_owner[depth]
		chk = line
		if (hd_q_strip[owner, hd_idx[owner]]) sub(/^\t+/, "", chk)
		if (chk == hd_q_delim[owner, hd_idx[owner]]) {
			depth--
			if (hd_idx[owner] < hd_cnt[owner]) {
				start_heredoc(owner, hd_idx[owner] + 1)
			} else hd_cnt[owner] = hd_idx[owner] = 0
			return
		}
		if (mode[depth] == 6) return
	}
	line_cont = lex_line(line)
	if (!line_cont && !in_sq && mode[depth] == 0) {
		s = hd_scope(depth)
		if (hd_cnt[s] > 0) start_heredoc(s, 1)
	}
}
BEGIN {
	base_d = unbal = in_sq = depth = assigned_count = 0
	init_frame(0, 0, "", 0, 0)
}
{ process_line($0) }
END {
	if (!in_sq && depth == 0) {
		finish_word(0)
		flush_frame(0)
	}
	if (in_sq || depth != 0 || hd_cnt[0] > 0 ||
		c_depth[0] != 0 || c_wait_in[0] != 0 || unbal) {
		printf "skip-var-assigned: unbalanced state " \
			"(sq=%d depth=%d hq=%d case=%d win=%d u=%d)\n",
			in_sq, depth, hd_cnt[0], c_depth[0],
			c_wait_in[0], unbal
		exit 2
	}
	if (assigned_count > 0) {
		for (out_name in assigned) print out_name
	}
}
