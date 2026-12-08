package odd_bufio

import "base:runtime"
import "core:bytes"
import "core:io"
import "core:unicode/utf8"

/*
Buffered wrapper for an io.Reader
*/
Reader :: struct {
	buf:                         []byte,
	reader:                      io.Reader,
	pos, staged:                 int,
	max_consecutive_empty_reads: int,
}

MIN_BUF_SIZE :: 1 << 4 // 16 bytes
DEFAULT_MAX_CONSECUTIVE_ATTEMPTS :: 128

/*
Initializes using a user provided buffer

Doesn't require deinitialization.
*/
reader_init :: proc(
	b: ^Reader,
	reader: io.Reader,
	buf: []byte,
	max_consecutive_empty_reads := DEFAULT_MAX_CONSECUTIVE_ATTEMPTS,
) {
	assert(len(buf) >= MIN_BUF_SIZE)
	#force_inline reader_reset(b, reader)
	b.max_consecutive_empty_reads = max_consecutive_empty_reads
	b.buf = buf
}

/*
Reset positions and reader to reuse the same Reader buffer
*/
reader_reset :: proc(b: ^Reader, r: io.Reader) {
	b.pos, b.staged = 0, 0
	b.reader = reader
}

/*
Returns the number of bytes in the backing buffer
*/
reader_size :: proc(b: ^Reader) -> int {return len(b.buf)}

/*
Returns the number of bytes that can be read from the current buffer
*/
reader_available :: proc(b: ^Reader) -> int {return b.staged - b.pos}

/*
Returns the number of bytes that have been writted into the current buffer
*/
reader_buffered :: proc(b: ^Reader) -> int {return b.staged}

/*
Writes all requested bytes to p
*/
reader_read :: proc(b: ^Reader, p: []byte) -> (written_bytes: int, err: io.Error) {
	n: int
	if n = len(p); n == 0 do return // nothing to do

	for written_bytes < n {
		if b.pos == b.staged {
			b.pos, b.staged = 0, 0

			// NOTE(aoc): if buffer is tinier, perform an unbuffered read
			if n - written_bytes >= len(b.buf) {
				m: int
				m, err = read_retry(b.reader, p[written_bytes:], b.max_consecutive_empty_reads)
				return written_bytes + m, err
			}

			err = reader_read_new_chunk(b)
			#partial switch err {
			case .No_Progress, .EOF:
				return written_bytes, .Unexpected_EOF
			case:
				return
			case nil, .Buffer_Full:
			}
		}

		leftover := b.staged - b.pos
		to_copy := min(n - written_bytes, leftover)

		written_bytes += copy(p[written_bytes:], b.buf[b.pos:b.pos + to_copy])

		b.pos += to_copy
	}

	return
}

/*
Skips the next 'n' bytes, and returns the number of bytes that were discarded
*/
reader_discard :: proc(b: ^Reader, n: int) -> (discarded: int, err: io.Error) {
	if n < 0 do return 0, .Negative_Count
	if n == 0 do return // nothing to do

	skipped_bytes: int

	for skipped_bytes < n {
		if b.pos == b.staged {
			b.pos, b.staged = 0, 0
			err = reader_read_new_chunk(b)
			#partial switch err {
			case .No_Progress, .EOF:
				return skipped_bytes, .Unexpected_EOF
			case:
				return skipped_bytes, err
			case nil, .Buffer_Full:
			}
		}
		leftover := b.staged - b.pos
		to_copy := min(n - skipped_bytes, leftover)
		skipped_bytes += to_copy
		b.pos += to_copy
	}

	return
}

/*
Returns the next 'n' bytes without advancing the reader.

Subsequent reader calls invalidate the returned buffer.
*/
reader_peek :: proc(b: ^Reader, n: int) -> (data: []byte, err: io.Error) {
	if n < 0 do return nil, .Negative_Count
	if n == 0 do return // nothing to do

	if b.pos == b.staged {
		b.pos, b.staged = 0, 0
		err = reader_read_new_chunk(b)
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
Peek and returns a single byte
*/
reader_peek_byte :: proc(b: ^Reader) -> (c: byte, err: io.Error) {
	if b.pos == b.staged {
		b.pos, b.staged = 0, 0
		err = reader_read_new_chunk(b)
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
Reads and returns a single byte
*/
reader_read_byte :: proc(b: ^Reader) -> (c: byte, err: io.Error) {
	c = #force_inline reader_peek_byte(b) or_return
	b.pos += 1
	return
}

/*
Peek a single UTF-8 encoded unicode character, and returns the rune and its size in bytes

Invalid rune:

- Returns utf8.RUNE_ERROR (U+FFFD) in 'r', with a size of 1
*/
reader_peek_rune :: proc(b: ^Reader) -> (r: rune, size: int, err: io.Error) {
	if b.pos == b.staged {
		b.pos, b.staged = 0, 0
		err = reader_read_new_chunk(b)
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
		err = reader_read_new_chunk(b)
		#partial switch err {
		case .No_Progress, .EOF:
			err = .Unexpected_EOF; return
		case:
			return
		case nil, .Buffer_Full:
		}
	}

	r, size = rune(b.buf[b.pos]), 1
	if r >= utf8.RUNE_SELF {
		r, size = utf8.decode_rune(b.buf[b.pos:b.staged])
	}

	return
}

/*
Reads a single UTF-8 encoded unicode character, and returns the rune and its size in bytes

Invalid rune:

- Consumes one byte and returns utf8.RUNE_ERROR (U+FFFD) in 'r', with a size of 1
*/
reader_read_rune :: proc(b: ^Reader) -> (r: rune, size: int, err: io.Error) {
	r, size = #force_inline reader_peek_rune(b) or_return
	b.pos += size
	return
}

/*
Tries to read until max_consecutive_empty_reads
*/
reader_read_new_chunk :: proc(b: ^Reader) -> io.Error {
	// If the cursor wasn't zeroed, we shift the buffer to the beginning,
	// so we can append more at the end
	if b.pos > 0 {
		copy(b.buf, b.buf[b.pos:b.staged])
		b.staged -= b.pos
		b.pos = 0
	}

	// Nothing to do
	if b.staged >= len(b.buf) {
		return .Buffer_Full
	}

	m, err := read_retry(b.reader, b.buf[b.staged:], b.max_consecutive_empty_reads)
	b.staged += m
	return
}

/*
Tries to read until max_consecutive_empty_reads
*/
read_retry :: #force_inline proc(
	r: io.Reader,
	p: []byte,
	max_consecutive_empty_reads: int,
) -> (
	written_bytes: int,
	err: io.Error,
) {
	ASSERT_MSG ::
		"Odin's bufio handles a case where a read can be negative. I don't think it ever happens. " +
		"So I'm leaving this here to warn anyone who gets a negative read. Just in case."

	p := p
	for len(p) > 0 {
		n: int
		out: {
			for i := max_consecutive_empty_reads; i > 0; i -= 1 {
				n, err = io.read(r, p)
				assert(n >= 0, ASSERT_MSG)
				// Ignore EOF with data
				if n > 0 {break out}
				if err == nil {continue} else {return 0, err}
			}
			return written_bytes, .No_Progress
		}
		written_bytes += n
		p = p[n:]
	}
	return written_bytes, nil
}

/*
Streams the reader contents to writer stream.
*/
reader_write_to :: proc(b: ^Reader, w: io.Writer) -> (written_bytes: i64, err: io.Error) {
	for {
		if b.pos == b.staged {
			b.pos, b.staged = 0, 0

			err = reader_read_new_chunk(b)
			#partial switch err {
			case .No_Progress:
				return written_bytes, .Unexpected_EOF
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
Converts a Reader into an io.Stream
*/
reader_to_stream :: proc(b: ^Reader) -> (s: io.Stream) {
	s.data = b
	s.procedure = reader_proc
	return
}

/*
Converts a Reader into an io.Reader
*/
reader_to_reader :: proc(b: ^Reader) -> (s: io.Reader) {
	return reader_to_stream(b)
}

@(private)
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
		return io._i64_err(reader_read(b, p))
	case .Query:
		return io.query_utility({.Read, .Query})
	}
	return 0, .Unsupported
}
