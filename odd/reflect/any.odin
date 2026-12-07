package odd_reflect

any_to_maybe :: #force_inline proc "contextless" (arg: any, $T: typeid) -> (T, bool) {
	return (cast(^T)arg.data)^, arg.id == T
}

any_to :: #force_inline proc "contextless" (arg: any, $T: typeid, loc := #caller_location) -> T {
	assert_contextless(arg.id == T, loc = loc)
	return (cast(^T)arg.data)^
}
