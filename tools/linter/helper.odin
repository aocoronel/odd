package odd_linter

import "core:fmt"
import "core:reflect"
import "core:strings"

/*
Prints source code line, marking "curr".

Uses "base" to determinate it's location.
*/
print_source_code_relative :: proc(v: Visitor, curr, base: Node) {
	fmt.eprintfln(
		"\t%s\n\t%*s",
		v.file.src[base.pos.offset:base.end.offset],
		1 + (curr.pos.offset - base.pos.offset),
		"^",
	)
}

/*
Prints source code line, marking "curr".

Figures the line out from "curr" info.
*/
print_source_code_line :: proc(v: Visitor, offset: int) {
	line, content_start := extract_line(v, offset)
	fmt.eprintfln("\t%s\n\t%*s^", line, offset - content_start, "")
}

/*
Figures the line out from "curr" info.
*/
extract_line :: proc(v: Visitor, offset: int) -> (line: string, content_start: int) {
	offset := offset
	start := offset

	for start > 0 && v.file.src[start - 1] != '\n' {
		start -= 1
	}

	end := offset
	for end < len(v.file.src) && v.file.src[end] != '\n' {
		end += 1
	}

	content_start = start
	for content_start < end {
		c := v.file.src[content_start]
		if c != ' ' && c != '\t' {
			break
		}
		content_start += 1
	}

	return v.file.src[content_start:end], content_start
}

/*
Includes the procedure signature and block statement.
*/
proc_lines_total :: proc "contextless" (p: ^Proc_Lit) -> i64 {
	return i64(p.end.line - p.pos.line)
}

/*
Returns only lines of code.

Only skips empty lines. Collecting comment lines externally is necessary to get
LOC properly.
*/
proc_lines_of_code :: proc(v: Visitor, p: ^Proc_Lit) -> int {
	body := v.file.src[p.body.pos.offset:p.body.end.offset]

	body = _skip_curly_braces(body)
	if len(body) == 0 {
		return 0
	}

	lines: int
	i := 0
	for i < len(body) {
		c := body[i]
		i += 1
		if c == '\n' {
			continue
		}
		idx := strings.index_byte(body[i:], '\n')
		lines += 1
		if idx == -1 {
			break
		}
		i += idx
	}
	return lines
}

/*
Skips the curly braces in a block statement
*/
_skip_curly_braces :: proc "contextless" (body: string) -> string {
	start: int
	end := len(body)

	for end > 0 &&
	    (body[end - 1] == '\n' ||
			    body[end - 1] == '\r' ||
			    body[end - 1] == ' ' ||
			    body[end - 1] == '\t') {
		end -= 1
	}
	if end > 0 && body[end - 1] == '}' {
		end -= 1
	}
	for end > 0 &&
	    (body[end - 1] == '\n' ||
			    body[end - 1] == '\r' ||
			    body[end - 1] == ' ' ||
			    body[end - 1] == '\t') {
		end -= 1
	}
	if len(body) > 0 && body[0] == '{' {
		start = 1
	}
	return body[start:end]
}

/*
Prints the node type, and identifier names.

Useful to learn how Odin's AST works.
*/
inspect :: proc(node: ^Node) {
	ident, ok := node.derived.(^Ident)
	if ok {
		fmt.println(reflect.union_variant_typeid(node.derived), "->", ident.name)
	} else {
		fmt.println(reflect.union_variant_typeid(node.derived))
	}
}

/*
Improved upon odd/strings.next_line, and simpler than
core/strings.split_lines_iterator.

Example:
  for line in next_line(str) {}
*/
next_line :: proc "contextless" (s: ^string) -> (line: string, ok: bool) {
	newline := strings.index_byte(s^, '\n')

	if newline == -1 {
		if len(s) > 0 {
			newline = len(s)
			line = s[0:newline]
			s^ = ""
			return line, true
		} else {
			return
		}
	}

	line = s[0:newline]
	s^ = s[newline + 1:]

	return line, true
}
