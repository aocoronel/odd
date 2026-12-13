package odd_bufio

import "base:runtime"
import "core:io"
import "core:unicode/utf8"

/*
Buffered wrapper for an io.Writer

"staged" determinates how many bytes were written to the buffer. Flushing will
set it back to 0. It follows the same rationale as the Reader structure.
*/
Writer :: struct {
	buf:                      []byte, // 16
	writer:                   io.Writer, // 16
	staged:                   i32, // 4
	max_consecutive_attempts: u8, // 1
}
#assert(size_of(Writer) == 40)

/*
Initializes using a user provided buffer.

Doesn't require deinitialization.
*/
writer_init :: proc(
	b: ^Writer,
	wr: io.Writer,
	buf: []byte,
	max_consecutive_empty_writes: u8 = DEFAULT_MAX_CONSECUTIVE_ATTEMPTS,
) {
	assert(len(buf) >= MIN_BUF_SIZE)
	assert(len(buf) <= int(MAX_BUF_SIZE))
	#force_inline writer_reset(b, wr)
	b.buf = buf
	b.max_consecutive_attempts = max_consecutive_empty_writes
}

/*
Reset staged memory and writer to reuse the same Writer buffer.
*/
writer_reset :: proc(b: ^Writer, w: io.Writer) {
	b.writer = w
	b.staged = 0
}

/*
Returns the number of bytes in the backing buffer.
*/
writer_size :: proc(b: Writer) -> i32 {return i32(len(b.buf))}

/*
Returns how many bytes are unused in the buffer.
*/
writer_available :: proc(b: Writer) -> i32 {return i32(len(b.buf)) - b.staged}

/*
Returns the number of bytes that have been writted into the current buffer.
*/
writer_buffered :: proc(b: Writer) -> i32 {return b.staged}

/*
Writes any buffered data into the underlying io.Writer.

This is the only procedure which can actually perform syscalls to write, when
buffering makes sense. Other procedures are going to write to the Writer's
buffer.
*/
writer_flush :: proc(b: ^Writer) -> io.Error {
	if b.staged == 0 do return nil // do nothing
	n, err := write_retry(b.writer, b.buf[:b.staged], b.max_consecutive_attempts)
	if n < i64(b.staged) {
		copy(b.buf[:i64(b.staged) - n], b.buf[n:i64(b.staged)])
		assert(n > 0); assert(n <= i64(max(i32)))
		b.staged -= i32(n)
		return err
	}
	b.staged = 0
	return err
}

/*
Writes the contents of p, and returns the number of bytes written.
*/
writer_write :: proc(b: ^Writer, p: []byte) -> (written_bytes: i64, err: io.Error) {
	n: i64
	if n = i64(len(p)); n == 0 do return // nothing to do

	// if the buffer can't store it all, flush
	if n + i64(b.staged) >= i64(len(b.buf)) {
		writer_flush(b) or_return
		// if p itself can't fit in the buffer, do unbuffered write
		if n >= i64(len(b.buf)) {
			return write_retry(b.writer, p, b.max_consecutive_attempts)
		}
	}

	written_bytes = i64(copy(b.buf[b.staged:], p))
	assert(written_bytes <= i64(max(i32)))
	b.staged += i32(written_bytes)
	return
}

/*
Writes a byte.
*/
writer_write_byte :: proc(b: ^Writer, p: byte) -> (written_bytes: int, err: io.Error) {
	// if the buffer can't store it all, flush
	if 1 + b.staged >= i32(len(b.buf)) {
		writer_flush(b) or_return
	}
	b.buf[b.staged] = p
	b.staged += 1
	return
}

/*
Writes a rune, and returns written bytes.
*/
writer_write_rune :: proc(b: ^Writer, r: rune) -> (written_bytes: int, err: io.Error) {
	needs_new_chunk := b.staged + utf8.UTF_MAX >= i32(len(b.buf))

	// if the buffer can't store it all, flush
	if needs_new_chunk {
		writer_flush(b) or_return
	}

	size: int
	buf: [4]u8
	if r >= utf8.RUNE_SELF {
		buf, size = utf8.encode_rune(r)
	}

	written_bytes = copy(b.buf[b.staged:], buf[:size])
	b.staged += i32(written_bytes)

	return
}

/*
Tries to write until max_consecutive_attempts.

Make sure 'p' has len > 0, otherwise it will loop max_consecutive_attempts times.
*/
write_retry :: #force_inline proc(
	w: io.Writer,
	p: []byte,
	max_consecutive_attempts: u8,
) -> (
	written_bytes: i64,
	err: io.Error,
) {
	ASSERT_MSG ::
		"Odin's bufio handles a case where a write can be negative. " +
		"I don't think it ever happens. " +
		"So I'm leaving this here to warn anyone who gets a negative write. " +
		"Just in case."

	p := p
	for len(p) > 0 {
		n: int
		out: {
			for i := max_consecutive_attempts; i > 0; i -= 1 {
				n, err = io.write(w, p)
				assert(n >= 0, ASSERT_MSG)
				if n > 0 {break out}
				if err == nil || err == .Short_Write {continue} else {return}
			}
			return written_bytes, .No_Progress
		}
		written_bytes += i64(n)
		p = p[n:]
	}
	return written_bytes, nil
}

/*
Writes a string into the buffer, and returns the number of bytes written.
*/
writer_write_string :: #force_inline proc(b: ^Writer, s: string) -> (i64, io.Error) {
	return writer_write(b, transmute([]byte)s)
}

/*
Streams the reader contents to writer stream.

Works like reader_write_to.
*/
writer_read_from :: proc(b: ^Writer, r: io.Reader) -> (written_bytes: i64, err: io.Error) {
	for {
		n: i64
		n, err = read_retry(r, b.buf[b.staged:], b.max_consecutive_attempts)
		written_bytes += n
		b.staged += i32(n)
		writer_flush(b) or_return
		#partial switch err {
		case .EOF:
			return written_bytes, nil
		case:
			return
		case nil:
		}
	}
}

/*
Converts a Writer into an io.Stream.
*/
writer_to_stream :: proc(b: ^Writer) -> (s: io.Stream) {
	s.data = b
	s.procedure = writer_proc
	return
}

/*
Converts a Writer into an io.Stream.
*/
writer_to_writer :: proc(b: ^Writer) -> (s: io.Writer) {
	return writer_to_stream(b)
}

/*
IO interface.
*/
writer_proc :: proc(
	stream_data: rawptr,
	mode: io.Stream_Mode,
	p: []byte,
	offset: i64,
	whence: io.Seek_From,
) -> (
	n: i64,
	err: io.Error,
) {
	b := (^Writer)(stream_data)
	#partial switch mode {
	case .Flush:
		err = writer_flush(b)
		return
	case .Write:
		n, err = writer_write(b, p)
		return
	case .Query:
		return io.query_utility({.Flush, .Write, .Query})
	}
	return 0, .Unsupported
}
