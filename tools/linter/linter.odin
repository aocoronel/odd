package odd_linter

import "core:flags"
import "core:fmt"
import "core:log"
import "core:odin/ast"
import "core:odin/tokenizer"
import "core:os"
import "core:reflect"
import "core:strings"
import oast "shared:odd/odin/ast"

Visitor :: struct {
	visit:      proc(visitor: ^Visitor, node: ^Node) -> ^Node,
	using info: Info,
}

/*
Cascade storage.

Every AST traversal will update these fields so they refer to the parent of the
next node. This way we can write smart procedures that only work in a part of
the AST, but in all references.
*/
Info :: struct {
	pkg:         ^ast.Package,
	file:        ^ast.File,
	decl:        ^Value_Decl,
	procedure:   Procedure,
	imports:     map[string]int,
	using state: ^State,
}

State :: struct {
	all_procedures: [dynamic]Procedure,
	map_procedures: map[string]int,
	all_packages:   [dynamic]Package,
	map_packages:   map[string]int,
}

Package :: struct {
	name:     string,
	fullpath: string,
	// Odin packages will be nil, this is temporary to avoid
	// forgetting to check a pointer isn't nil
	pkg:      Maybe(^ast.Package),
}

Call :: struct {
	name, caller: string,
	expr:         ^Call_Expr,
}

Procedure_Flags :: bit_field u8 {
	disallow: bool | 1,
}

Procedure :: struct {
	decl:      ^Value_Decl,
	file:      ^ast.File,
	ident:     ^Ident,
	lines:     int,
	type:      ^Proc_Lit,
	flags:     Procedure_Flags,
	all_calls: [dynamic]Call,
}

process_node :: proc(v: ^Visitor, node: ^Node) -> ^Node {
	if node == nil do return nil
	// _inspect(node)
	// if true do return node

	#partial switch nd in node.derived {
	case ^Value_Decl:
		flags: Procedure_Flags
		for attribute in nd.attributes {
			for elem in attribute.elems {
				#partial switch e in elem.derived {
				case ^Ident:
					// skip all checks
					switch e.name {
					case "unreliable":
						return nil
					case "disallow_use":
						flags.disallow = true
					}
				}
			}
		}
		value_decl(v, nd, flags)
		return nil
	case ^Comment_Group:
		comment_group(v, nd)
	case ^Proc_Lit:
	// unreachable() // handled in Value_Decl
	case ^Call_Expr:
		call: Call
		call.caller = v.procedure.ident.name
		call.expr = nd
		#partial switch e in nd.expr.derived {
		case ^Ident:
			call.name = fmt.tprintf("%s.%s", v.pkg.name, e.name)
			if v.procedure.decl != nil {
				if v.procedure.ident.name == e.name {
					recursion_basic_constraint(nd, v.procedure)
				}
			}
		case ^Selector_Expr:
			// consider this case:
			// import ofmt "core:fmt"
			// { ofmt.println() }

			// Selector = ofmt
			selector := e.expr.derived.(^Ident).name

			imported := v.imports[selector]
			pkg := v.all_packages[imported]

			// Selector = fmt
			// fmt not because core:fmt, but because the Odin fmt package is
			// named "fmt". If the fmt package name was "odin_fmt", so it
			// would be
			pkgname := pkg.name
			call.name = fmt.tprintf("%s.%s", pkgname, e.field)
		}

		append(&v.procedure.all_calls, call)
	case ^ast.Field:
		type_expr(v, nd.type, nd)
	}

	return node
}

comment_group :: proc(v: ^Visitor, cg: ^Comment_Group) {
	// only comments associated to value declaration
	v.procedure.lines -= cg.end.line - cg.pos.line
	for list in cg.list {
		comment_column_constraint(v^, list)
	}
}

proc_lit :: proc(v: ^Visitor, p: ^Proc_Lit) {
	optional_ok_constraint(v, p)
	optional_allocator_error_constraint(v, p)
	procedure_line_constraint(v, p)
}

type_expr :: proc(v: ^Visitor, type_expr: ^Expr, base: ^Node) {
	if type_expr == nil do return
	#partial switch type in type_expr.derived {
	case ^Ident:
		architecture_type_constraint(v, type, base)
	case ^Dynamic_Array_Type:
		dynamic_constraint(v, type, base)
	}
}

/*
TBD: suggest to reduce variable scope. Lifetime markers helps with reusing stack
memory.
*/
value_decl :: proc(v: ^Visitor, vdecl: ^Value_Decl, flags: Procedure_Flags) {
	v.decl = vdecl
	if vdecl.docs != nil {
		walk(v, vdecl.docs)
	}
	walk_attribute_list(v, vdecl.attributes[:])
	for name in vdecl.names {
		walk(v, name)
	}
	if vdecl.type != nil {
		type_expr(v, vdecl.type, vdecl)
	}
	for value, i in vdecl.values {
		#partial switch val in value.derived {
		case ^ast.Ident:
			architecture_type_constraint(v, val, vdecl)
		case ^ast.Proc_Lit:
			if val.body != nil {
				visitor := v^
				visitor.procedure.decl = vdecl
				visitor.procedure.lines = 0
				visitor.procedure.file = v.file
				visitor.procedure.type = val
				visitor.procedure.flags = flags
				visitor.procedure.ident = vdecl.names[i].derived_expr.(^ast.Ident)

				lines := oast.proc_lines_of_code(v.file.src, val)
				visitor.procedure.lines += lines
				// Nested procedures are ignored in procedure line count
				v.procedure.lines -= (val.end.line - val.pos.line) + 1

				walk(&visitor, val.type)
				walk(&visitor, val.body)
				walk_expr_list(&visitor, val.where_clauses)

				proc_lit(&visitor, val)

				// nested procedure
				if v.procedure.decl != nil {
					name := fmt.tprintf(
						"%s.%s.%s",
						v.pkg.name,
						v.procedure.ident.name,
						visitor.procedure.ident.name,
					)
					key, value, inserted, err := map_entry(&v.map_procedures, name)
					if inserted && err == nil {
						key^ = name
						value^ = len(v.all_procedures)
						append(&v.all_procedures, visitor.procedure)
					}
				} else {
					name := fmt.tprintf("%s.%s", v.pkg.name, visitor.procedure.ident.name)
					key, value, inserted, err := map_entry(&v.map_procedures, name)
					if inserted && err == nil {
						key^ = name
						value^ = len(v.all_procedures)
						append(&v.all_procedures, visitor.procedure)
					}
				}

				continue
			}
			walk(v, value)
		}
	}
	if vdecl.comment != nil {
		walk(v, vdecl.comment)
	}
}
