package odd_os

import rt "base:runtime"
import "core:os"
import "core:sys/linux"

@(require_results)
_get_working_directory :: proc() -> (path: string, err: os.Error) {
	#no_bounds_check n, errno := linux.getcwd(current_working_directory[:])
	if errno == .NONE {
		return string(current_working_directory[:n - 1]), nil
	}
	if errno != .ERANGE {
		return "", _get_platform_error(errno)
	}
	panic("PATH_MAX is too short for the path length")
}

@(require_results)
_set_working_directory :: proc(dir: string) -> os.Error {
	if len(dir) < PATH_MAX {
		return .Out_Of_Memory
	}

	rt.mem_copy(&current_working_directory, raw_data(dir), len(dir))
	current_working_directory[len(dir)] = 0

	return _get_platform_error(linux.chdir(cstring(&current_working_directory[0])))
}
