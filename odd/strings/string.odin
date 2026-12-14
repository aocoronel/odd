package odd_strings

import "core:strings"
import "core:testing"
import "core:unicode/utf8"

skip_whitespace_forward :: proc(s: []byte) -> uint {
	start: uint = 0

	for start < len(s) && strings.is_space(rune(s[start])) {
		start += 1
	}

	return start
}

skip_whitespace_backward :: proc(s: []byte) -> uint {
	end: uint = len(s)

	for end > 0 && strings.is_space(rune(s[end - 1])) {
		end -= 1
	}

	return end
}

trim :: proc(s: []byte) -> []byte {
	start := skip_whitespace_forward(s)

	if start == len(s) {
		return nil
	}

	end := skip_whitespace_backward(s)

	return s[start:end]
}

/*
Example:
  for line in next_line(str) {}
*/
next_line :: proc "contextless" (s: ^string) -> (line: string, ok: bool) {
	newline := strings.index_byte(s^, '\n')

	if newline == -1 {
		if len(s) > 0 {
			newline = len(s)
			line = s[0:newline]
			s^ = ""
			return line, true
		} else {
			return
		}
	}

	line = s[0:newline]
	s^ = s[newline + 1:]

	return line, true
}


next_word :: proc(s: []byte) -> (word: []byte, rest: []byte) {
	start := skip_whitespace_forward(s)

	if start == len(s) {
		return nil, nil
	}

	end := start

	for end < len(s) && !strings.is_space(rune(s[end])) {
		end += 1
	}

	word = s[start:end]
	rest = s[end:]
	return
}

substring_end :: proc(s: []byte) -> (length: uint, ok: bool) {
	if len(s) == 0 || s[0] != '"' {
		return 0, false
	}

	for i: uint = 1; i < uint(len(s)); i += 1 {
		if s[i] == '\\' {
			if i + 1 < uint(len(s)) {
				i += 1
			}
		} else if s[i] == '"' {
			return i + 1, true
		}
	}

	return 0, false
}

parse_word :: proc(s: []byte) -> (word: []byte, rest: []byte) {
	start := skip_whitespace_forward(s)

	if start == len(s) {
		return
	}

	is_string := s[start] == '"'

	if is_string {
		string_end, ok := substring_end(s[start:])
		if !ok {
			return nil, nil
		}
		assert(s[string_end] == '"')
		word = s[start:start + string_end]
		rest = s[start + string_end:]
		return
	} else {
		// fallback to what next_word() do
		end := start
		for end < len(s) && !strings.is_space(rune(s[end])) {
			end += 1
		}

		word = s[start:end]
		rest = s[end:]
		return
	}
}

/*
Each rune in "old" is replaced with the entire "new" string.
*/
@(require_results)
replace_multi :: proc(
	s, old, new: string,
	allocator := context.allocator,
	loc := #caller_location,
) -> (
	output: string,
) {
	context.allocator = allocator
	if len(old) == 0 || len(new) == 0 || len(s) == 0 {
		output = strings.clone(s, allocator, loc)
		return
	}

	count: int
	for c in s {
		if strings.index_byte(old, byte(c)) >= 0 {
			count += 1
		}
	}

	if count == 0 {
		output = strings.clone(s, allocator, loc)
		return
	}

	t, err := make([]byte, len(s) + count * (len(new) - 1), allocator, loc)
	if err != nil {
		return
	}

	w := 0
	for c in s {
		if strings.index_byte(old, byte(c)) >= 0 {
			w += copy(t[w:], new)
		} else {
			w += copy(t[w:], utf8.runes_to_string({c}))
		}
	}
	output = string(t[:w])
	return
}

@(test)
next_word_test :: proc(t: ^testing.T) {
	data: strings.Builder
	defer strings.builder_destroy(&data)
	strings.write_string(&data, "hello, world")

	word, rest: []byte
	rest = data.buf[:]

	i := 0
	for word, rest = next_word(rest); rest != nil; word, rest = next_word(rest) {
		if i == 0 {
			assert(strings.compare("hello,", string(word)) == 0)
		} else if i == 1 {
			assert(strings.compare("world", string(word)) == 0)
		}
		assert(i < 2)
		i += 1
	}
}

@(test)
parse_word_test :: proc(t: ^testing.T) {
	data: strings.Builder
	defer strings.builder_destroy(&data)
	strings.write_string(&data, "hello, \"world \'e\'\" !")

	word, rest: []byte
	rest = data.buf[:]

	i := 0
	for word, rest = parse_word(rest); rest != nil; word, rest = parse_word(rest) {
		if i == 0 {
			assert(strings.compare("hello,", string(word)) == 0)
		} else if i == 1 {
			assert(strings.compare("\"world \'e\'\"", string(word)) == 0)

		} else if i == 2 {
			assert(strings.compare("!", string(word)) == 0)
		}
		assert(i < 3)
		i += 1
	}
}

@(test)
next_line_test :: proc(t: ^testing.T) {
	sb: strings.Builder
	defer strings.builder_destroy(&sb)
	strings.write_string(&sb, "hello, \"world \'e\'\" !\nhi\n")

	line: string
	ok: bool
	str := strings.to_string(sb)

	line, ok = next_line(&str)
	assert(strings.compare("hello, \"world \'e\'\" !", line) == 0)
	assert(ok)

	line, ok = next_line(&str)
	assert(strings.compare("hi", line) == 0)
	assert(ok)

	line, ok = next_line(&str)
	assert(line == "")
	assert(!ok)
}
