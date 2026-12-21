#+build linux
package odd_os

import "core:os"
import "core:sys/linux"

/*
Ported from core:os
*/
_get_platform_error :: proc(errno: linux.Errno) -> os.Error {
	#partial switch errno {
	case .NONE:
		return nil
	case .EPERM, .EACCES:
		return .Permission_Denied
	case .EEXIST:
		return .Exist
	case .ENOENT:
		return .Not_Exist
	case .ETIMEDOUT:
		return .Timeout
	case .EPIPE:
		return .Broken_Pipe
	case .EBADF:
		return .Invalid_File
	case .EISDIR:
		return .Is_Dir
	case .ENOMEM:
		return .Out_Of_Memory
	case .ENOSYS:
		return .Unsupported
	}

	return os.Platform_Error(i32(errno))
}
