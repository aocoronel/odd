package odd_slice

/*
Tarjan's strongly connected components algorithm.

Tarjan's strongly connected components algorithm is an algorithm in graph theory for finding the strongly connected components (SCCs) of a directed graph. It runs in linear time, matching the time bound for alternative methods including Kosaraju's algorithm and the path-based strong component algorithm.

https://en.wikipedia.org/wiki/Tarjan%27s_strongly_connected_components_algorithm
*/

tarjan_scc_find :: proc(
	u: int,
	adj: [][dynamic]int,
	disc: []int,
	low: []int,
	in_st: []bool,
	st: ^[dynamic]int,
	timer: ^int,
	all_sccs: ^[dynamic][dynamic]int,
	allocator := context.temp_allocator,
) {
	context.allocator = allocator

	timer^ += 1
	disc[u] = timer^
	low[u] = timer^

	append(st, u)
	in_st[u] = true

	for v in adj[u] {
		if disc[v] == -1 {
			tarjan_scc_find(v, adj, disc, low, in_st, st, timer, all_sccs)
			low[u] = min(low[u], low[v])
		} else if in_st[v] {
			low[u] = min(low[u], disc[v])
		}
	}

	if low[u] == disc[u] {
		scc := make([dynamic]int)

		for {
			x := pop(st)
			in_st[x] = false
			append(&scc, x)
			if x == u {
				break
			}
		}

		append(all_sccs, scc)
	}
}

tarjan_scc_get :: proc(
	adj: [][dynamic]int,
	allocator := context.temp_allocator,
) -> [dynamic][dynamic]int {
	context.allocator = allocator

	n := len(adj)

	disc := make([]int, n)
	low := make([]int, n)
	in_st := make([]bool, n)
	defer delete(disc)
	defer delete(low)
	defer delete(in_st)

	for i in 0 ..< n {
		disc[i] = -1
		low[i] = -1
	}

	st := make([dynamic]int)
	timer: int
	all_sccs := make([dynamic][dynamic]int)

	for i in 0 ..< n {
		if disc[i] == -1 {
			tarjan_scc_find(i, adj, disc, low, in_st, &st, &timer, &all_sccs)
		}
	}

	return all_sccs
}
