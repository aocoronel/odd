package configure

/*
Lightweight mini library for Odin build system.
*/

import rt "base:runtime"
import "core:log"
import "core:os"

/*
Check os.error and log error
*/
os_error :: proc(err: os.Error, ctx: any = nil, loc := #caller_location) -> bool {
	if err != nil {
		if ctx == nil {
			log.error(os.error_string(err), location = loc)
		} else {
			log.error(ctx, os.error_string(err), location = loc)
		}
		return false
	}
	return true
}

/*
Prints error for you to return a bool instead
Convenience to run multiple processes
*/
start :: proc(
	commands: []string,
	stdin := os.stdin,
	stderr := os.stderr,
	stdout := os.stdout,
	working_dir := "",
	loc := #caller_location,
) -> (
	p: os.Process,
	ok: bool,
) {
	err: os.Error
	p, err = os.process_start(
		{
			stderr = stderr,
			stdout = stdout,
			stdin = stdin,
			command = commands,
			working_dir = working_dir,
		},
	)
	os_error(err, commands, loc) or_return
	return p, true
}

/*
Prints error for you to return a bool instead
*/
wait :: proc(process: os.Process, loc := #caller_location) -> bool {
	state, err := os.process_wait(process)
	os_error(err, loc = loc) or_return
	return state.exit_code == 0
}

sh :: proc {
	sh_static,
	sh_dynamic,
}

/*
Executes a command
*/
sh_static :: proc(commands: []string, working_dir := "", loc := #caller_location) -> bool {
	rt.print_string("| ")
	for cmd in commands {
		rt.print_string(cmd)
		rt.print_byte(' ')
	}
	rt.print_byte('\n')
	process := start(commands, working_dir = working_dir, loc = loc) or_return
	return wait(process, loc = loc)
}

/*
Convenient wrapper to sh_static.
Use case: You can define reusable flags/args
*/
sh_dynamic :: proc(args: ..union {
		[]string,
		string,
	}, working_dir := "", loc := #caller_location) -> bool {
	cmds := make([dynamic]string, allocator = context.temp_allocator)
	for flags in args {
		switch v in flags {
		case []string:
			length := len(cmds)
			resize(&cmds, len(cmds) + len(v))
			copy(cmds[length:], v)
		case string:
			append(&cmds, v)
		}

	}
	return sh(cmds[:], working_dir, loc = loc)
}

/*
Lightweight RTTI flag parser
*/
parse_flags :: proc(opts: []struct {
		name: string,
		var:  any,
	}, help: string, args := os.args) {
	is_opt :: proc(arg: string) -> bool {return !(arg[0] == '-')}
	i: int

	for arg in args {
		if len(arg) < 2 do continue
		switch arg[1:] {
		case "h", "help":
			rt.print_string(help)
			os.exit(0)
		}
	}

	for ; i < len(args); i += 1 {
		arg := args[i]

		for &opt in opts {
			if len(arg) < 2 do continue
			if arg[1:] != opt.name do continue

			switch v in opt.var {
			case ^bool:
				v^ = !v^
			case ^string:
				if i + 1 >= len(args) do return
				value := args[i + 1]
				is_opt(value) or_continue
				v^ = value
			}
			break
		}
	}
	return
}

/*
main :: proc() {
  if !go_build_urself() { return }
}
*/
go_build_urself :: proc() -> bool {
	BUILD_FILE :: "configure"
	source, bin: os.File_Info
	err: os.Error
	source, err = os.stat(BUILD_FILE + ".odin", context.temp_allocator)
	if err != nil {
		log.error(os.error_string(err))
		return false
	}
	bin, err = os.stat(BUILD_FILE, context.temp_allocator)
	if err != nil {
		log.error(os.error_string(err))
		return false
	}
	if source.modification_time._nsec > bin.modification_time._nsec {
		log.info(BUILD_FILE + ".odin", "changed.", "Recompiling...")
		sh("odin", "run", ".", "-keep-executable", "-out:" + BUILD_FILE, "--", os.args[1:])
		return false
	}
	return true
}
