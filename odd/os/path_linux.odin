#+build linux
package odd_os

import rt "base:runtime"
import "core:os"
import "core:sys/linux"

current_working_directory_reuse: bool

@(require_results)
_get_working_directory :: proc() -> (path: string, err: os.Error) {
	if current_working_directory_reuse {
		return string(cstring(&current_working_directory[0])), nil
	}

	#no_bounds_check n, errno := linux.getcwd(current_working_directory[:])
	if errno == .NONE {
		current_working_directory_reuse = true
		return string(current_working_directory[:n - 1]), nil
	}
	if errno != .ERANGE {
		return "", _get_platform_error(errno)
	}

	return "", .Short_Buffer
}

@(require_results)
_set_working_directory_path :: proc(dir: string) -> os.Error {
	if len(dir) < PATH_MAX {
		return .Out_Of_Memory
	}

	buf: [PATH_MAX]u8 = ---
	rt.mem_copy(&buf, raw_data(dir), len(dir))
	buf[len(dir)] = 0

	errno := linux.chdir(cstring(&buf[0]))
	if errno == .NONE {
		rt.mem_copy(&current_working_directory, &buf, len(dir))
		current_working_directory_reuse = true
	}
	return _get_platform_error(errno)
}

@(require_results)
_set_working_directory_file :: proc(file: ^os.File) -> os.Error {
	errno := linux.fchdir(linux.Fd(os.fd(file)))
	if errno == .NONE {
		current_working_directory_reuse = false
		_, err := _get_working_directory()
		return err
	}
	return _get_platform_error(errno)
}
