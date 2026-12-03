package odd_simd

import "core:mem"
import "core:testing"

/*
Makes a SIMD Vector by pointer
*/
from_slice_ptr :: #force_inline proc "contextless" (
	$T: typeid/[$LANES]$E,
	slice: []E,
) -> ^#simd[LANES]E {
	assert_contextless(len(slice) >= LANES, "slice length must be a least the number of lanes")
	return cast(^#simd[LANES]E)raw_data(slice)
}

/*
Makes a SIMD Vector by pointer
*/
from_array_ptr :: #force_inline proc "contextless" (
	$T: typeid/[$LANES]$E,
	array: ^[$N]E,
) -> ^#simd[LANES]E where N >
	LANES {
	return cast(^#simd[LANES]E)raw_data(array)
}

@(test)
_from_ptr :: proc(t: ^testing.T) {
	origin := [9]u8{1, 2, 3, 4, 5, 6, 7, 8, 9}
	sorigin := []u8{1, 2, 3, 4, 5, 6, 7, 8, 9}

	xs := from_array_ptr([8]u8, &origin)
	zs := from_slice_ptr([4]u8, sorigin)

	xs^ += 2

	for i in 0 ..< len(sorigin) / 4 {
		zs^ += 2; zs = auto_cast (uintptr(zs) + uintptr(size_of(zs^)))
	}

	assert(origin == {3, 4, 5, 6, 7, 8, 9, 10, 9})
	assert(mem.compare(sorigin, []u8{3, 4, 5, 6, 7, 8, 9, 10, 9}) == 0)
}
