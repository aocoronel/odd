package odd_sanitizer

import "base:runtime"
import "core:flags"
import "core:fmt"
import "core:log"
import "core:odin/ast"
import parse "core:odin/parser"
import "core:os"

MAX_FUNCTION_LINE :: 70

main :: proc() {
	log.Level_Headers = {
		0 ..< 10 = "debug: ",
		10 ..< 20 = "info: ",
		20 ..< 30 = "warn: ",
		30 ..< 40 = "error: ",
		40 ..< 50 = "fatal: ",
	}

	context.logger = log.create_console_logger(
		opt = {.Level, .Terminal_Color, .Short_File_Path, .Line},
	)
	defer log.destroy_console_logger(context.logger)

	Option :: struct {
		pkg: string `args:"pos=0,required" usage:"Package to inspect"`,
	}

	opt: Option
	flags.parse_or_exit(&opt, os.args)

	if !os.is_dir(opt.pkg) {
		fmt.eprintln("provided path must be a directory")
		return
	}

	pkg, ok := parse.parse_package_from_path(opt.pkg)
	if !ok {
		fmt.println("failed to parse package")
		return
	}

	for filename, &file in pkg.files {
		walk_ast(file)
	}
}

walk_ast :: proc(file: ^ast.File) {
	visitor := ast.Visitor {
		visit = proc(v: ^ast.Visitor, node: ^ast.Node) -> ^ast.Visitor {
			ok := process_node(node)
			if !ok {
				return nil
			}
			return v
		},
	}
	ast.walk(&visitor, file)
}

process_node :: proc(node: ^ast.Node) -> (ok: bool) {
	ok = true
	if node == nil do return false

	#partial switch n in node.derived {
	case ^ast.Value_Decl:
		if len(n.values) > 0 {
			#partial switch e in n.values[0].derived {
			case ^ast.Proc_Lit:
				if e.body.end.line - e.body.pos.line > MAX_FUNCTION_LINE {
					fmt.printfln(
						"%v: procedure is more than %d lines",
						runtime.Source_Code_Location {
							file_path = n.pos.file,
							line = i32(n.pos.line),
							procedure = n.names[0].derived.(^ast.Ident).name,
						},
						MAX_FUNCTION_LINE,
					)
				}
			}
		}
	}

	return true
}
