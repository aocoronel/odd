package odd_linter

import "core:flags"
import "core:fmt"
import "core:log"
import "core:odin/ast"
import "core:odin/parser"
import "core:odin/tokenizer"
import "core:os"
import "core:strings"
import "shared:odd/debug"

Option :: struct {
	pkg:             string `args:"pos=0,required" usage:"Package to inspect"`,
	max_error_count: u8,
}

main :: proc() {
	debug.register_backtrace()
	debug.lowercase_level_headers()

	context.logger = log.create_console_logger(opt = debug.LOGGER_OPT)
	defer log.destroy_console_logger(context.logger)

	opt: Option
	opt.max_error_count = 20
	flags.parse_or_exit(&opt, os.args)

	if !os.is_dir(opt.pkg) {
		fmt.eprintln("provided path must be a directory")
		return
	}

	state: State
	// First indices are hard to set to -1, so we just don't use them.
	append(&state.all_packages, {}) // unused
	append(&state.all_procedures, {}) // unused

	assert(lint_rc(opt.pkg, opt, &state) == nil)

	// for p in state.map_procedures {
	// 	fmt.println(p)
	// }

	recursion_constraint(&state)
}

/*
Recurse into all packages. I'm gonna do something about this recursion some
moment else, since os.read_directory* procedures are highly reliant on
dynamic memory anyway, so there is no point to harden this code yet.
*/
@(unreliable)
lint_rc :: proc(dir: string, opt: Option, state: ^State) -> os.Error {
	// Process here
	lint(dir, opt, state) or_return

	// This recursion will lint all packages in a directory.
	// A package could import a package from somewhere else, and it won't be
	// included.
	// TBD: pass multiple directories in the CLI to include the other packages
	files := os.read_directory_by_path(dir, -1, context.temp_allocator) or_return
	for file in files {
		if file.type == .Directory {
			lint_rc(file.fullpath, opt, state) or_return
		}
	}

	return nil
}

/*
Parse a package.

Save package state into a map, so we never parse the same package twice.
*/
add_package :: proc(
	dir: string,
	state: ^State,
	loc := #caller_location,
) -> (
	pkg: ^Package,
	err: os.Error,
) {
	if _, val, inserted := map_entry(&state.map_packages, dir) or_return; inserted {

		_pkg, ok := parser.parse_package_from_path(dir)
		if !ok {
			fmt.println(loc, "failed to parse package")
			return nil, .Invalid_Dir
		}

		id := len(state.all_packages)
		val^ = id
		_pkg.id = id
		append(&state.all_packages, Package{_pkg.name, _pkg.fullpath, _pkg})
		return &state.all_packages[len(state.all_packages) - 1], nil
	} else {
		return &state.all_packages[val^], nil
	}
}

/*
Build tags are included in the very first lines of a package declaration.
To give unique semantics per-file basis.

Example:
  #+build linux, darwin
  package foobar

Available build tags:

#+build:
  Only builds the file if the OS, target or architecture matches.

  OS: windows, linux, darwin, freebsd, openbsd, netbsd, android, freestanding
  Web: js, wasm32, wasm64p32, js wasm32, js wasm64p32
  Arch: amd64, i386, arm32, arm64, riscv64
  Target: bedrock

#+vet:
  cast              - cannot cast to it's own type; or transmute misuse.
  deprecated        - deprecated Odin syntax.
  semicolon         - semicolons followed be newlines are disallowed.
  shadowing         - cannot reuse the name from another variable in scope.
  style             - includes semicolon, deprecated, tabs.
  tabs              - tabs cannot be used for anything else than indentation.
  unused            - includes unused-variable and unused-imports.
  unused-imports    - imports that are never used.
  unused-procedures - procedures never used; only useful for programs not libs.
  unused-variables  - variables that are never used.
  using-param       - proc(f: Struct) { using f }
  using-stmt        - import "core:fmt"; using fmt
  when-shadowing    - "when" cannot shadow a built-in or package-level name.
  explicit-allocators - forces to pass allocators.

I got these values from the Odin overview, but the CLI has more options.

#+test:
  Ignores the file, unless ran with "odin test".

#+ignore:
  Fully ignore a file.

#+build-project-name:
  Only builds a file if the project name (ODIN_BUILD_PROJECT_NAME) matches.

#+private:
  All declarations are private.

#+feature:
  Enables/change a specific feature

  dynamic-literals
    Enables dynamic-literals for types map and [dynamic]T.
  integer-division-by-zero
    Makes all integer division within this file operation a specific way.
      trap
        Trap on division/modulo/remainder by zero
      zero
        x/0 == 0 and x%0 == x and x%%0 == x
      self
        x/0 == x and x%0 == 0 and x%%0 == 0
      all-bits
        x/0 == ~T(0) and x%0 == x and x%%0 == x
  global-context
    The context becomes a global variable
  using-stmt
    Enables the use of using as a statement and on procedure parameters.
  force-type-assert
    -no-type-assert won't disable type assertions

#+no-instrumentation:
  Disables instrumentation within the entire file

#+lazy:
  Compiler internal.

This procedure will take care of the following build tags:

#+global-context:
  context always goes in the same callee-saved register:
    r13 on amd64
    x20 on arm64
    r10 on arm32
  This lets the context stays put across calls.
  The default behavior of the context is thread-local, and has useful gimmicks,
  specially due to context.user_ptr and context.user_index.
  If it was a global in a threadded program, it could be a source of pain,
  because ALL procedures would USE it.

#+dynamic-literals:
  This is blocked to discourage dynamic memory usage.
*/
lint_file_tags :: proc(file: ^File) {
	for tag in file.tags {
		switch tag.text {
		case "#+dynamic-literals":
			_any_constraint(DYNAMIC_CONSTRAINT, file.src, tag)
		case "#+global-context":
			_any_constraint(GLOBAL_CONTEXT_CONSTRAINT, file.src, tag)
		}
	}
}

/*
Collect all imports from a file, in a more digestible format.

All imports that consume Odin's collections will not be parsed for now.
core:parser cannot ignore files with the #+ignore build tag yet.
Nonetheless, Odin collections are also very disaligned with the constraints
imposed by this linter, just assume Odin has @(unreliable) everywhere.

Normally we would generate the AST for all import statements, but not traverse,
otherwise the CLI asks for it
*/
collect_imports :: proc(file: ^File, state: ^State) -> (imports: map[string]int, err: os.Error) {
	// Assumption: ODIN_ROOT has to end with /
	#assert(ODIN_ROOT[len(ODIN_ROOT) - 1] == '/')

	for _import in file.imports {
		// "core:fmt" -> core:fmt
		import_path := _import.relpath.text[1:len(_import.relpath.text) - 1]
		has_alias := len(_import.name.text) > 0
		alias := _import.name.text

		// If core:fmt -> separate collection from path
		// Else ./fmt/
		if idx := strings.index_byte(import_path, ':'); idx != -1 {
			collection := import_path[:idx]
			path := import_path[idx + 1:]

			switch collection {
			case "core", "runtime", "intrinsics", "vendor":
				// ignore Odin stuff for now
				if _, val, inserted := map_entry(&state.map_packages, path) or_return; inserted {
					pkg: Package
					fullpath := fmt.tprintf("%s%s/%s", ODIN_ROOT, collection, path)
					pkg = {
						name     = path,
						fullpath = fullpath,
						pkg      = nil,
					}
					id := len(state.all_packages)
					val^ = id
					append(&state.all_packages, pkg)
					if has_alias {
						imports[alias] = id
					} else {
						imports[path] = id
					}
				} else {
					if has_alias {
						imports[alias] = val^
					} else {
						imports[path] = val^
					}
				}
				continue
			case "shared":
				if _, val, inserted := map_entry(&state.map_packages, path) or_return; inserted {
					pkg: ^Package
					fullpath := fmt.tprintf("%s%s/%s", ODIN_ROOT, collection, path)
					pkg = add_package(fullpath, state) or_return
					if has_alias {
						imports[alias] = pkg.pkg.?.id
					} else {
						imports[path] = pkg.pkg.?.id
					}
				} else {
					if has_alias {
						imports[alias] = val^
					} else {
						imports[path] = val^
					}
				}
				continue
			case:
				unimplemented(
					"Tried to use non Odin collection. " +
					"We will need to to pass some CLI flags to tell the linter " +
					"where to find collections.",
				)
			}
		} else {
			// no collection
			if _, val, inserted := map_entry(&state.map_packages, import_path) or_return;
			   inserted {
				pkg: ^Package
				pkg = add_package(import_path, state) or_return
				if has_alias {
					imports[alias] = pkg.pkg.?.id
				} else {
					imports[import_path] = pkg.pkg.?.id
				}
			} else {
				if has_alias {
					imports[alias] = val^
				} else {
					imports[import_path] = val^
				}
			}
		}
	}

	return
}

lint :: proc(dir: string, opt: Option, state: ^State) -> os.Error {
	pkg := add_package(dir, state) or_return

	for filename, &file in pkg.pkg.?.files {
		lint_file_tags(file)
		imports := collect_imports(file, state) or_return
		// for k, i in imports {
		// 	fmt.println(k, state.all_packages[i].name)
		// }
		for decl in file.decls {
			visitor := Visitor {
				visit   = process_node,
				pkg     = pkg.pkg.?,
				file    = file,
				state   = state,
				imports = imports,
			}
			walk(&visitor, decl)
			if constraint_catched > int(opt.max_error_count) {
				return nil
			}
		}
	}
	return nil
}
