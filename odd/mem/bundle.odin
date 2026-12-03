package odd_mem

import rt "base:runtime"
import "core:mem"

/*
Allocate multiple types at once. Think of it as a lightweight arena that
stores no metadata.

Each variant, is the number of types that can be allocated.

Freeing the memory is done by free(T1)

Doesn't support slices.

Example:

	str, float, array := bundle(string, f64, [12]u8)
	free(str)
*/
bundle :: proc {
	bundle2,
	bundle3,
	bundle4,
	bundle_slice2,
	bundle_slice3,
	bundle_slice4,
}

bundle2 :: #force_inline proc(
	$T1, $T2: typeid,
	allocator := context.allocator,
	loc := #caller_location,
) -> (
	p1: ^T1,
	p2: ^T2,
	err: rt.Allocator_Error,
) {
	align2 :: align_of(T2)
	max_align :: max(align_of(T1), align2)

	off2 := mem.align_formula(size_of(T1), align2)
	total := off2 + size_of(T2)

	data := allocator.procedure(
		allocator.data,
		.Alloc,
		total,
		max_align,
		nil,
		0,
		location = loc,
	) or_return

	base := uintptr(raw_data(data))
	p1 = cast(^T1)(base)
	p2 = cast(^T2)(base + uintptr(off2))
	return
}

bundle3 :: #force_inline proc(
	$T1, $T2, $T3: typeid,
	allocator := context.allocator,
	loc := #caller_location,
) -> (
	p1: ^T1,
	p2: ^T2,
	p3: ^T3,
	err: rt.Allocator_Error,
) {
	align2 :: align_of(T2)
	align3 :: align_of(T3)
	max_align :: max(align_of(T1), align2, align3)

	off2 := mem.align_formula(size_of(T1), align2)
	off3 := mem.align_formula(off2 + size_of(T2), align3)
	total := off3 + size_of(T3)

	data := allocator.procedure(
		allocator.data,
		.Alloc,
		total,
		max_align,
		nil,
		0,
		location = loc,
	) or_return

	base := uintptr(raw_data(data))
	p1 = cast(^T1)(base)
	p2 = cast(^T2)(base + uintptr(off2))
	p3 = cast(^T3)(base + uintptr(off3))
	return
}

bundle4 :: #force_inline proc(
	$T1, $T2, $T3, $T4: typeid,
	allocator := context.allocator,
	loc := #caller_location,
) -> (
	p1: ^T1,
	p2: ^T2,
	p3: ^T3,
	p4: ^T4,
	err: rt.Allocator_Error,
) {
	align2 :: align_of(T2)
	align3 :: align_of(T3)
	align4 :: align_of(T4)
	max_align :: max(align_of(T1), align2, align3, align4)

	off2 := mem.align_formula(size_of(T1), align2)
	off3 := mem.align_formula(off2 + size_of(T2), align3)
	off4 := mem.align_formula(off3 + size_of(T3), align4)
	total := off4 + size_of(T4)

	data := allocator.procedure(
		allocator.data,
		.Alloc,
		total,
		max_align,
		nil,
		0,
		location = loc,
	) or_return

	base := uintptr(raw_data(data))
	p1 = cast(^T1)(base)
	p2 = cast(^T2)(base + uintptr(off2))
	p3 = cast(^T3)(base + uintptr(off3))
	p4 = cast(^T4)(base + uintptr(off4))
	return
}

bundle_slice2 :: #force_inline proc(
	$T1, $T2: typeid,
	lens: [2]int,
	allocator := context.allocator,
	loc := #caller_location,
) -> (
	p1: ^T1,
	p2: ^T2,
	err: rt.Allocator_Error,
) {
	align2 :: align_of(T2)
	max_align :: max(align_of(T1), align2)

	off2 := mem.align_formula(size_of(T1) * lens[0], align2)
	total := off2 + (size_of(T2) * lens[1])

	data := allocator.procedure(
		allocator.data,
		.Alloc,
		total,
		max_align,
		nil,
		0,
		location = loc,
	) or_return

	base := uintptr(raw_data(data))
	p1 = cast(^T1)(base)
	p2 = cast(^T2)(base + uintptr(off2))
	return
}

bundle_slice3 :: #force_inline proc(
	$T1, $T2, $T3: typeid,
	lens: [3]int,
	allocator := context.allocator,
	loc := #caller_location,
) -> (
	p1: ^T1,
	p2: ^T2,
	p3: ^T3,
	err: rt.Allocator_Error,
) {
	align2 :: align_of(T2)
	align3 :: align_of(T3)
	max_align :: max(align_of(T1), align2, align3)

	off2 := mem.align_formula(size_of(T1) * lens[0], align2)
	off3 := mem.align_formula(off2 + (size_of(T2) * lens[1]), align3)
	total := off3 + (size_of(T3) * lens[2])

	data := allocator.procedure(
		allocator.data,
		.Alloc,
		total,
		max_align,
		nil,
		0,
		location = loc,
	) or_return

	base := uintptr(raw_data(data))
	p1 = cast(^T1)(base)
	p2 = cast(^T2)(base + uintptr(off2))
	p3 = cast(^T3)(base + uintptr(off3))
	return
}

bundle_slice4 :: #force_inline proc(
	$T1, $T2, $T3, $T4: typeid,
	lens: [4]int,
	allocator := context.allocator,
	loc := #caller_location,
) -> (
	p1: ^T1,
	p2: ^T2,
	p3: ^T3,
	p4: ^T4,
	err: rt.Allocator_Error,
) {
	align2 :: align_of(T2)
	align3 :: align_of(T3)
	align4 :: align_of(T4)
	max_align :: max(align_of(T1), align2, align3, align4)

	off2 := mem.align_formula((size_of(T1) * lens[0]), align2)
	off3 := mem.align_formula(off2 + (size_of(T2) * lens[1]), align3)
	off4 := mem.align_formula(off3 + (size_of(T3) * lens[2]), align4)
	total := off4 + (size_of(T4) * lens[3])

	data := allocator.procedure(
		allocator.data,
		.Alloc,
		total,
		max_align,
		nil,
		0,
		location = loc,
	) or_return

	base := uintptr(raw_data(data))
	p1 = cast(^T1)(base)
	p2 = cast(^T2)(base + uintptr(off2))
	p3 = cast(^T3)(base + uintptr(off3))
	p4 = cast(^T4)(base + uintptr(off4))
	return
}
