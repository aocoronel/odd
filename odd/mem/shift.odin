package odd_mem

import rt "base:runtime"

/*
Like Odin's, but "contextless" calling convention
*/
align_forward :: proc {
	align_forward_int,
	align_forward_uint,
	align_forward_uintptr,
}

align_forward_uint :: #force_inline proc "contextless" (ptr, align: uint) -> uint {
	assert_contextless(rt.is_power_of_two_uint(align))
	return (ptr + align - 1) & ~(align - 1)
}

align_forward_int :: #force_inline proc "contextless" (ptr, align: int) -> int {
	assert_contextless(rt.is_power_of_two_int(align))
	return int(align_forward_uint(uint(ptr), uint(align)))
}

align_forward_uintptr :: #force_inline proc "contextless" (ptr, align: uintptr) -> uintptr {
	return uintptr(align_forward_uint(uint(ptr), uint(align)))
}

/*
Pointer arithmetics
*/
shift :: proc {
	shift_bytes_unaligned,
	shift_bytes_aligned,
	shift_self,
}

shift_bytes_unaligned :: #force_inline proc "contextless" (
	ptr: rawptr,
	#any_int size: int,
) -> rawptr {
	return rawptr(uintptr(ptr) + uintptr(size))
}

shift_bytes_aligned :: #force_inline proc "contextless" (
	ptr: rawptr,
	#any_int size: int,
	align: uintptr, // tip: mem.DEFAULT_ALIGNMENT
) -> rawptr {
	return rawptr(align_forward_uintptr(uintptr(ptr) + uintptr(size), align))
}

shift_self :: #force_inline proc "contextless" (ptr: ^$T) -> ^T {
	return cast(^T)(uintptr(ptr) + uintptr(size_of(T)))
}
