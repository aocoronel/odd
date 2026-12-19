package odd_linter

import "core:fmt"
import "core:odin/tokenizer"
import oast "shared:odd/odin/ast"
import ostrings "shared:odd/strings"

/*
This hard limit doesn't enforce column 80. Only that comments cannot have more
than 80 columns, because Odin's AST doesn't store this information.
*/
MAX_COMMENT_COLUMN :: 80
MAX_PROC_BODY_LINES :: 70

@(thread_local)
constraint_catched: int

DYNAMIC_CONSTRAINT :: `Constraint error: dynamic literals are disallowed`
GLOBAL_CONTEXT_CONSTRAINT :: `Constraint error: global context is disallowed`

when ODIN_ERROR_POS_STYLE == .Default {
	PRINT_STYLE :: `%s(%d:%d) `
} else {
	PRINT_STYLE :: `%s:%d:%d: `
}

/*
This only exist to deduplicate DYNAMIC_CONSTRAINT, GLOBAL_CONTEXT_CONSTRAINT...
*/
_any_constraint :: proc(errmsg: string, src: string, token: tokenizer.Token, args: ..any) {
	fmt.eprintf(PRINT_STYLE, token.pos.file, token.pos.line, token.pos.column)
	fmt.eprintfln(errmsg, ..args)
	line, start := oast.extract_line(src, token.pos.offset)
	fmt.eprintfln("\t%s\n\t%*s^", line, start, "")
	_error_counter()
}

_error_counter :: proc() {
	constraint_catched += 1
}

/*
Column constraints only apply to comments associated to value declaration.
*/
comment_column_constraint :: proc(v: Visitor, token: tokenizer.Token) {
	COLUMN_CONSTRAINT :: PRINT_STYLE + `Constraint error: comment is more than %d columns`
	text := token.text
	lc: int = token.pos.line
	for line in ostrings.next_line(&text) {
		if len(line) > MAX_COMMENT_COLUMN {
			fmt.eprintfln(
				COLUMN_CONSTRAINT,
				token.pos.file,
				lc,
				token.pos.column,
				MAX_COMMENT_COLUMN,
			)
			fmt.eprintfln("\t%s\n\t^", line)
		}
		lc += 1
	}
	_error_counter()
}

/*
Comments associated to value declaration and empty lines are ignored from the
count.
*/
procedure_line_constraint :: proc(v: ^Visitor, p: ^Proc_Lit) {
	LINE_CONSTRAINT :: PRINT_STYLE + `Constraint error: procedure is more than %d lines`
	if v.procedure.lines > MAX_PROC_BODY_LINES {
		fmt.eprintfln(LINE_CONSTRAINT, p.pos.file, p.pos.line, p.pos.column, MAX_PROC_BODY_LINES)
		oast.print_source_code(v.file.src, v.procedure.decl.pos.offset)
	}
	_error_counter()
}

optional_ok_constraint :: proc(v: ^Visitor, p: ^Proc_Lit) {
	OPTIONAL_OK_CONSTRAINT ::
		PRINT_STYLE +
		`Constraint error: procedure must not induce the user to ignore error boolean`
	if .Optional_Ok in p.tags {
		fmt.eprintfln(OPTIONAL_OK_CONSTRAINT, p.pos.file, p.pos.line, p.pos.column)
		oast.print_source_code(v.file.src, v.procedure.decl.pos.offset)
	}
	_error_counter()
}

optional_allocator_error_constraint :: proc(v: ^Visitor, p: ^Proc_Lit) {
	OPTIONAL_ALLOCATOR_CONSTRAINT ::
		PRINT_STYLE +
		`Constraint error: procedure must not induce the user to ignore allocator failure`
	if .Optional_Allocator_Error in p.tags {
		fmt.eprintfln(OPTIONAL_ALLOCATOR_CONSTRAINT, p.pos.file, p.pos.line, p.pos.column)
		oast.print_source_code(v.file.src, v.procedure.decl.pos.offset)
	}
	_error_counter()
}

dynamic_constraint :: proc(v: ^Visitor, ident: ^Dynamic_Array_Type, base: ^Node) {
	DYNAMIC_CONSTRAINT :: PRINT_STYLE + `Constraint error: dynamic is disallowed`
	fmt.eprintfln(DYNAMIC_CONSTRAINT, base.pos.file, base.pos.line, base.pos.column)
	oast.print_source_code(v.file.src, ident, base^)
	_error_counter()
}

architecture_type_constraint :: proc(v: ^Visitor, ident: ^Ident, base: ^Node) {
	TYPE_CONSTRAINT :: PRINT_STYLE + `Constraint error: architecture-specific types are disallowed`
	type_name := ident.name
	switch type_name {
	case "size_t", "ssize_t":
		fallthrough
	case "int", "uint":
		fmt.eprintfln(TYPE_CONSTRAINT, base.pos.file, base.pos.line, base.pos.column)
		oast.print_source_code(v.file.src, ident, base^)
		_error_counter()
	}
}

/*
NOTE: catches obvious recursions in the same procedure. Doesn't catches
foo -> bar -> foo, neither callback recursion.
*/
recursion_constraint :: proc(v: Visitor, ce: ^Call_Expr) {
	RECURSION_CONSTRAINT :: PRINT_STYLE + `Constraint error: recursion is disallowed`

	base := ce.expr_base
	name := ce.expr.derived.(^Ident).name
	if name == v.procedure.ident.name {
		fmt.eprintfln(RECURSION_CONSTRAINT, ce.pos.file, ce.pos.line, ce.pos.column)
		oast.print_source_code(v.file.src, ce^, base)
	}
	_error_counter()
}
