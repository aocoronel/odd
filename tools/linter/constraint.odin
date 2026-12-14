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

/*
Column constraints only apply to comments associated to value declaration.
*/
comment_column_constraint :: proc(v: Visitor, token: tokenizer.Token) {
	COLUMN_CONSTRAINT :: `%s(%d:%d) Constraint error: comment is more than %d columns`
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
}

/*
Comments associated to value declaration and empty lines are ignored from the
count.
*/
procedure_line_constraint :: proc(v: ^Visitor, p: ^Proc_Lit) {
	LINE_CONSTRAINT :: `%s(%d:%d) Constraint error: procedure is more than %d lines`
	if v.procedure.lines > MAX_PROC_BODY_LINES {
		fmt.eprintfln(LINE_CONSTRAINT, p.pos.file, p.pos.line, p.pos.column, MAX_PROC_BODY_LINES)
		oast.print_source_code(v.file.src, v.procedure.decl.pos.offset)
	}
}

optional_ok_constraint :: proc(v: ^Visitor, p: ^Proc_Lit) {
	OPTIONAL_OK_CONSTRAINT :: `%s(%d:%d) Constraint error: procedure must not induce the user to ignore error boolean`
	if .Optional_Ok in p.tags {
		fmt.eprintfln(OPTIONAL_OK_CONSTRAINT, p.pos.file, p.pos.line, p.pos.column)
		oast.print_source_code(v.file.src, v.procedure.decl.pos.offset)
	}
}

optional_allocator_error_constraint :: proc(v: ^Visitor, p: ^Proc_Lit) {
	OPTIONAL_ALLOCATOR_CONSTRAINT :: `%s(%d:%d) Constraint error: procedure must not induce the user to ignore allocator failure`
	if .Optional_Allocator_Error in p.tags {
		fmt.eprintfln(OPTIONAL_ALLOCATOR_CONSTRAINT, p.pos.file, p.pos.line, p.pos.column)
		oast.print_source_code(v.file.src, v.procedure.decl.pos.offset)
	}
}

dynamic_constraint :: proc(v: ^Visitor, ident: ^Dynamic_Array_Type, base: ^Node) {
	DYNAMIC_CONSTRAINT :: `%s(%d:%d) Constraint error: dynamic is not permitted`
	fmt.eprintfln(DYNAMIC_CONSTRAINT, base.pos.file, base.pos.line, base.pos.column)
	oast.print_source_code(v.file.src, ident, base^)
}

architecture_type_constraint :: proc(v: ^Visitor, ident: ^Ident, base: ^Node) {
	TYPE_CONSTRAINT :: `%s(%d:%d) Constraint error: architecture-specific types are not permitted`
	type_name := ident.name
	switch type_name {
	case "":
	case "int", "uint":
		fmt.eprintfln(TYPE_CONSTRAINT, base.pos.file, base.pos.line, base.pos.column)
		oast.print_source_code(v.file.src, ident, base^)
	}
}

/*
NOTE: catches obvious recursions in the same procedure. Doesn't catches
foo -> bar -> foo, neither callback recursion.
*/
recursion_constraint :: proc(v: Visitor, ce: ^Call_Expr) {
	RECURSION_CONSTRAINT :: `%s(%d:%d) Constraint error: recursion is not permitted`

	base := ce.expr_base
	name := ce.expr.derived.(^Ident).name
	if name == v.procedure.ident.name {
		fmt.eprintfln(RECURSION_CONSTRAINT, ce.pos.file, ce.pos.line, ce.pos.column)
		oast.print_source_code(v.file.src, ce^, base)
	}
}
