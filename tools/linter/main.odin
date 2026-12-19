package odd_linter

import "core:flags"
import "core:fmt"
import "core:log"
import "core:odin/ast"
import parse "core:odin/parser"
import "core:os"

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
		pkg:             string `args:"pos=0,required" usage:"Package to inspect"`,
		max_error_count: u8,
	}

	opt: Option
	opt.max_error_count = 20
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

	_recursion_test: [dynamic]Procedure
	_map_recursion_test: map[string]int
	for filename, &file in pkg.files {
		for tag in file.tags {
			switch tag.text {
			case "#+dynamic-literals":
				_any_constraint(DYNAMIC_CONSTRAINT, file.src, tag)
			case "#+global-context":
				_any_constraint(GLOBAL_CONTEXT_CONSTRAINT, file.src, tag)
			}
		}
		for decl in file.decls {
			visitor := Visitor {
				visit          = process_node,
				file           = file,
				all_procedures = &_recursion_test,
				map_procedures = &_map_recursion_test,
			}
			walk(&visitor, decl)
			if constraint_catched > int(opt.max_error_count) {
				return
			}
		}
	}

	recursion_constraint(_recursion_test, _map_recursion_test)
}
