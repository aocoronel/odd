package odd_odin_ast

import "core:fmt"
import "core:odin/ast"
import "core:reflect"
import "core:strings"

print_source_code :: proc {
	print_source_code_relative,
	print_source_code_line,
}

/*
Prints source code line, marking "curr".

Uses "base" to determinate it's location.
*/
print_source_code_relative :: proc(src: string, curr, base: ast.Node) {
	fmt.eprintfln(
		"\t%s\n\t%*s",
		src[base.pos.offset:base.end.offset],
		1 + (curr.pos.offset - base.pos.offset),
		"^",
	)
}

/*
Prints source code line, marking "curr".

Figures the line out from "curr" info.
*/
print_source_code_line :: proc(src: string, offset: int) {
	line, content_start := extract_line(src, offset)
	fmt.eprintfln("\t%s\n\t%*s^", line, offset - content_start, "")
}

/*
Figures the line out from "curr" info.
*/
extract_line :: proc(src: string, offset: int) -> (line: string, content_start: int) {
	offset := offset
	start := offset

	for start > 0 && src[start - 1] != '\n' {
		start -= 1
	}

	end := offset
	for end < len(src) && src[end] != '\n' {
		end += 1
	}

	content_start = start
	for content_start < end {
		c := src[content_start]
		if c != ' ' && c != '\t' {
			break
		}
		content_start += 1
	}

	return src[content_start:end], content_start
}

/*
Includes the procedure signature and block statement.
*/
proc_lines_total :: proc "contextless" (p: ^ast.Proc_Lit) -> i64 {
	return i64(p.end.line - p.pos.line)
}

/*
Returns only lines of code.

Only skips empty lines. Collecting comment lines externally is necessary to get
LOC properly.
*/
proc_lines_of_code :: proc(src: string, p: ^ast.Proc_Lit) -> int {
	body := src[p.body.pos.offset:p.body.end.offset]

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
inspect :: proc(node: ^ast.Node) {
	ident, ok := node.derived.(^ast.Ident)
	if ok {
		fmt.println(reflect.union_variant_typeid(node.derived), "->", ident.name)
	} else {
		fmt.println(reflect.union_variant_typeid(node.derived))
	}
}
