package odd_bufio

import "base:runtime"
import "core:bytes"
import "core:io"
import "core:unicode/utf8"

/*
Buffered wrapper for an io.Reader.

"pos" determinates how many bytes from the buffer have already been read. It
works like a cursor.

"staged" determinates how many bytes were written to the buffer.

"pos" and "staged" are i32, for a reasonable reason to limit you from reserving
buffers larger than 2 GBs. Obviously, the API should let you write more than
this, but not to hold this much in memory at once.
*/
Reader :: struct {
	buf:                      []byte, // 16
	reader:                   io.Reader, // 16
	pos:                      i32, // 4
	staged:                   i32, // 4
	max_consecutive_attempts: u8, // 1
}
#assert(size_of(Reader) == 48)

/*
Initializes using a user provided buffer.

Doesn't require deinitialization.
*/
reader_init :: proc(
	b: ^Reader,
	reader: io.Reader,
	buf: []byte,
	max_consecutive_empty_reads: u8 = DEFAULT_MAX_CONSECUTIVE_ATTEMPTS,
) {
	assert(len(buf) >= MIN_BUF_SIZE)
	assert(len(buf) <= int(MAX_BUF_SIZE))
	#force_inline reader_reset(b, reader)
	b.buf = buf
	b.max_consecutive_attempts = max_consecutive_empty_reads
}

/*
Reset positions and reader to reuse the same Reader buffer.
*/
reader_reset :: proc(b: ^Reader, r: io.Reader) {
	b.pos, b.staged = 0, 0
	b.reader = r
}

/*
Returns the number of bytes in the backing buffer.
*/
reader_size :: proc(b: Reader) -> int {return len(b.buf)}

/*
Returns the number of bytes that can be read from the current buffer.
*/
reader_available :: proc(b: Reader) -> i32 {return b.staged - b.pos}

/*
Returns the number of bytes that have been writted into the current buffer.
*/
reader_buffered :: proc(b: Reader) -> i32 {return b.staged}

/*
Writes all requested bytes to p.
*/
reader_read :: proc(b: ^Reader, p: []byte) -> (written_bytes: i64, err: io.Error) {
	n: i64
	if n = i64(len(p)); n == 0 do return // nothing to do

	for written_bytes < n {
		if b.pos == b.staged {
			b.pos, b.staged = 0, 0

			// NOTE(aoc): if buffer is tinier, perform an unbuffered read
			if n - written_bytes >= i64(len(b.buf)) {
				m: i64
				m, err = read_retry(b.reader, p[written_bytes:], b.max_consecutive_attempts)
				return written_bytes + m, err
			}

			err = _reader_read_new_chunk(b)
			#partial switch err {
			case .No_Progress, .EOF:
				return written_bytes, .Unexpected_EOF
			case:
				return
			case nil, .Buffer_Full:
			}
		}

		leftover := b.staged - b.pos

		to_copy := min(n - written_bytes, i64(leftover))
		assert(to_copy <= i64(max(i32)))

		written_bytes += i64(copy(p[written_bytes:], b.buf[b.pos:b.pos + i32(to_copy)]))

		b.pos += i32(to_copy)
	}

	return
}

/*
Skips the next 'n' bytes, and returns the number of bytes that were discarded.
*/
reader_discard :: proc(b: ^Reader, n: i64) -> (discarded: i64, err: io.Error) {
	if n < 0 do return 0, .Negative_Count
	if n == 0 do return // nothing to do

	skipped_bytes: i64

	for skipped_bytes < n {
		if b.pos == b.staged {
			b.pos, b.staged = 0, 0
			err = _reader_read_new_chunk(b)
			#partial switch err {
			case .No_Progress, .EOF:
				return skipped_bytes, .Unexpected_EOF
			case:
				return skipped_bytes, err
			case nil, .Buffer_Full:
			}
		}
		leftover := b.staged - b.pos
		to_copy := i64(min(n - skipped_bytes, i64(leftover)))
		assert(to_copy <= i64(max(i32)))
		skipped_bytes += to_copy
		b.pos += i32(to_copy)
	}

	return
}

/*
Returns the next 'n' bytes without advancing the reader.

Subsequent reader calls invalidate the returned buffer.
*/
reader_peek :: proc(b: ^Reader, n: i32) -> (data: []byte, err: io.Error) {
	if n < 0 do return nil, .Negative_Count
	if n == 0 do return // nothing to do

	if b.pos == b.staged {
		b.pos, b.staged = 0, 0
		err = _reader_read_new_chunk(b)
		#partial switch err {
		case .No_Progress, .EOF:
			err = .Unexpected_EOF; return
		case:
			return
		case nil, .Buffer_Full:
		}
	}

	if b.pos + n > b.staged do return nil, .Short_Buffer

	return b.buf[b.pos:b.pos + n], nil
}

/*
Peek and returns a single byte.

Tip: when you peek a byte, followed by reader_read_byte, you may increment b.pos
by one, and skip the call.
*/
reader_peek_byte :: proc(b: ^Reader) -> (c: byte, err: io.Error) {
	if b.pos == b.staged {
		b.pos, b.staged = 0, 0
		err = _reader_read_new_chunk(b)
		#partial switch err {
		case .No_Progress, .EOF:
			err = .Unexpected_EOF; return
		case:
			return
		case nil, .Buffer_Full:
		}
	}
	c = b.buf[b.pos]
	return
}

/*
Reads and returns a single byte.
*/
reader_read_byte :: proc(b: ^Reader) -> (c: byte, err: io.Error) {
	c = #force_inline reader_peek_byte(b) or_return
	b.pos += 1
	return
}

/*
Peek a single UTF-8 encoded unicode character, and returns the rune and its size
in bytes.

Tip: when you peek a rune, followed by reader_read_rune, you may increment b.pos
by the rune size, and skip the call.

Invalid rune:

- Returns utf8.RUNE_ERROR (U+FFFD) in 'r', with a size of 1
*/
reader_peek_rune :: proc(b: ^Reader) -> (r: rune, size: u8, err: io.Error) {
	if b.pos == b.staged {
		b.pos, b.staged = 0, 0
		err = _reader_read_new_chunk(b)
		#partial switch err {
		case .No_Progress, .EOF:
			err = .Unexpected_EOF; return
		case:
			return
		case nil, .Buffer_Full:
		}
	}

	needs_new_chunk := b.pos + utf8.UTF_MAX > b.staged && !utf8.full_rune(b.buf[b.pos:b.staged])

	if needs_new_chunk {
		err = _reader_read_new_chunk(b)
		#partial switch err {
		case .No_Progress, .EOF:
			err = .Unexpected_EOF; return
		case:
			return
		case nil, .Buffer_Full:
		}
	}

	size_int: int
	r, size_int = rune(b.buf[b.pos]), 1
	if r >= utf8.RUNE_SELF {
		r, size_int = utf8.decode_rune(b.buf[b.pos:b.staged])
	}

	return r, u8(size), nil
}

/*
Reads a single UTF-8 encoded unicode character, and returns the rune and its
size in bytes.

Invalid rune:

- Consumes one byte and returns utf8.RUNE_ERROR (U+FFFD) in 'r', with a size of
  1
*/
reader_read_rune :: proc(b: ^Reader) -> (r: rune, size: u8, err: io.Error) {
	r, size = #force_inline reader_peek_rune(b) or_return
	b.pos += i32(size)
	return
}

/*
Writes data from the Reader stream until the buffer is full, or till
max_consecutive_attempts, or until EOF.
*/
_reader_read_new_chunk :: proc(b: ^Reader) -> io.Error {
	// If the cursor wasn't zeroed, we shift the buffer to the beginning,
	// so we can append more at the end
	if b.pos > 0 {
		copy(b.buf, b.buf[b.pos:b.staged])
		b.staged -= b.pos
		b.pos = 0
	}

	// Nothing to do
	if b.staged >= i32(len(b.buf)) {
		return .Buffer_Full
	}

	m, err := read_retry(b.reader, b.buf[b.staged:], b.max_consecutive_attempts)
	b.staged += i32(m)
	return err
}

/*
Tries to read until max_consecutive_attempts.
*/
read_retry :: #force_inline proc(
	r: io.Reader,
	p: []byte,
	max_consecutive_attempts: u8,
) -> (
	written_bytes: i64,
	err: io.Error,
) {
	ASSERT_MSG ::
		"Odin's bufio handles a case where a read can be negative. " +
		"I don't think it ever happens. " +
		"So I'm leaving this here to warn anyone who gets a negative read. " +
		"Just in case."

	p := p
	for len(p) > 0 {
		n: int
		out: {
			for i := max_consecutive_attempts; i > 0; i -= 1 {
				n, err = io.read(r, p)
				assert(n >= 0, ASSERT_MSG)
				// Ignore EOF with data
				if n > 0 {break out}
				if err == nil {continue} else {return}
			}
			return written_bytes, .No_Progress
		}
		written_bytes += i64(n)
		p = p[n:]
	}
	return written_bytes, nil
}

/*
Streams the reader contents to writer stream.

Works like writer_read_from.
*/
reader_write_to :: proc(b: ^Reader, w: io.Writer) -> (written_bytes: i64, err: io.Error) {
	for {
		if b.pos == b.staged {
			b.pos, b.staged = 0, 0

			err = _reader_read_new_chunk(b)
			#partial switch err {
			case .EOF:
				return written_bytes, nil
			case:
				return written_bytes, err
			case nil, .Buffer_Full:
			}
		}

		leftover := b.staged - b.pos
		written_bytes += i64(io.write(w, b.buf[b.pos:b.pos + leftover]) or_return)
		b.pos += leftover
	}
}

/*
Converts a Reader into an io.Stream.
*/
reader_to_stream :: proc(b: ^Reader) -> (s: io.Stream) {
	s.data = b
	s.procedure = reader_proc
	return
}

/*
Converts a Reader into an io.Reader.
*/
reader_to_reader :: proc(b: ^Reader) -> (s: io.Reader) {
	return reader_to_stream(b)
}

/*
IO interface.
*/
reader_proc :: proc(
	stream_data: rawptr,
	mode: io.Stream_Mode,
	p: []byte,
	offset: i64,
	whence: io.Seek_From,
) -> (
	n: i64,
	err: io.Error,
) {
	b := (^Reader)(stream_data)
	#partial switch mode {
	case .Read:
		return reader_read(b, p)
	case .Query:
		return io.query_utility({.Read, .Query})
	}
	return 0, .Unsupported
}
