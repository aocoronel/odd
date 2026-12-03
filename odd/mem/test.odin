package odd_mem
import "core:fmt"
import "core:mem"

import "core:testing"

@(test)
_allocate :: proc(t: ^testing.T) {
	{
		f, s, e := bundle(int, [2]i8)
		assert(uintptr(f) % uintptr(align_of(int)) == 0)
		assert(uintptr(s) % uintptr(align_of([2]i8)) == 0)
		free(f)
	}

	{
		f, s, t, e := bundle(int, [2]i8, u16)
		assert(uintptr(f) % uintptr(align_of(int)) == 0)
		assert(uintptr(s) % uintptr(align_of([2]i8)) == 0)
		assert(uintptr(t) % uintptr(align_of(u16)) == 0)
		free(f)
	}

	{
		f, s, t, fr, e := bundle(int, [2]i8, u16, string)
		assert(uintptr(f) % uintptr(align_of(int)) == 0)
		assert(uintptr(s) % uintptr(align_of([2]i8)) == 0)
		assert(uintptr(t) % uintptr(align_of(u16)) == 0)
		assert(uintptr(fr) % uintptr(align_of(string)) == 0)
		free(f)
	}

	// Slices

	{
		f, s, e := bundle(f32, f64, {2, 3})
		assert(uintptr(f) % uintptr(align_of(f32)) == 0)
		assert(uintptr(s) % uintptr(align_of(f64)) == 0)
		free(f)
	}

	{
		f, s, t, e := bundle(f32, f64, string, {2, 3, 4})
		assert(uintptr(f) % uintptr(align_of(f32)) == 0)
		assert(uintptr(s) % uintptr(align_of(f64)) == 0)
		assert(uintptr(t) % uintptr(align_of(string)) == 0)
		free(f)
	}

	{
		f, s, t, fr, e := bundle(f32, f64, string, bool, {2, 3, 4, 5})
		assert(uintptr(f) % uintptr(align_of(f32)) == 0)
		assert(uintptr(s) % uintptr(align_of(f64)) == 0)
		assert(uintptr(t) % uintptr(align_of(string)) == 0)
		assert(uintptr(fr) % uintptr(align_of(bool)) == 0)
		free(f)
	}
}
