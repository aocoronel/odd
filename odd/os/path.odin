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
current_working_directory: [PATH_MAX]u8

getcwd :: get_working_directory
/*
Thread unsafe.
*/
@(require_results)
get_working_directory :: proc() -> (path: string, err: os.Error) {
	return _get_working_directory()
}

chdir :: set_working_directory
/*
Thread unsafe.
 */
@(require_results)
set_working_directory :: proc(dir: string) -> os.Error {
	return _set_working_directory(dir)
}
