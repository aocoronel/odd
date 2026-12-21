package odd_os

import "core:os"

/*
Copies data between one file descriptor and another.

Perform buffered read and write on non-Linux systems.

On Linux, use sendfile syscall.
*/
sendfile :: proc(
	dst, src: ^os.File,
	offset: ^i64,
	count: uint,
	buf_size: u64 = 8 * 1024,
) -> (
	written_bytes: i64,
	err: os.Error,
) {
	when ODIN_OS == .Linux {
		return _sendfile(dst, src, offset, count)
	} else {
		buf := make([]byte, buf_size, context.temp_allocator)
		defer delete(buf, context.temp_allocator)

		stream := os.to_writer(dst)
		read_n: int
		for {
			read_n, err = os.read(src, buf)
			if read_n > 0 {
				written_bytes += os.write_slice(stream, buf[:read_n]) or_return
				continue
			}
			if err != nil {
				if err == .EOF do err = nil
				return
			}
		}
	}
}
