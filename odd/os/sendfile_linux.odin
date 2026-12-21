#+build linux
package odd_os

import "core:os"
import "core:sys/linux"

_sendfile :: proc(dst, src: ^os.File, offset: ^i64, count: uint) -> (i64, os.Error) {
	n, errno := linux.sendfile(linux.Fd(os.fd(dst)), linux.Fd(os.fd(src)), offset, count)
	return i64(n), _get_platform_error(errno)
}
