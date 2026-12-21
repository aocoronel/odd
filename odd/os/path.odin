package odd_os

import "core:os"

/*
Although, there is the question where a path could go bigger than PATH_MAX.
It's generally not a OS limitation, but it sucks for for the userspace let this
even happen. Set a limit!
*/
PATH_MAX :: 4096

/*
chdir changes the cwd for all threads, thus cwd is shared.
*/
_current_working_directory: [PATH_MAX]u8
_current_working_directory_slice: []u8

getcwd :: get_working_directory
/*
Thread unsafe.
*/
@(require_results)
get_working_directory :: proc() -> (path: string, err: os.Error) {
	return _get_working_directory()
}

chdir :: set_working_directory_path
/*
Thread unsafe.
 */
@(require_results)
set_working_directory_path :: proc(dir: string) -> os.Error {
	return _set_working_directory_path(dir)
}

fchdir :: set_working_directory_file
/*
Thread unsafe.
*/
@(require_results)
set_working_directory_file :: proc(dir: ^os.File) -> os.Error {
	return _set_working_directory_file(dir)
}
