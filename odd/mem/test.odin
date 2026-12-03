package odd_mem

import "core:testing"

@(test)
_allocate :: proc(t: ^testing.T) {
	f, s, t, e := bundle(int, [2]i8, u16)
	defer free(f)

	f^ = 10
	f^ += 2

	s^ = {20, 20}
	s^ += {1, 2}

	t^ = 30

	assert(f^ == 12)
	assert(s^ == {21, 22})
	assert(t^ == 30)
}
