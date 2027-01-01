package render

// A heap sort, not stable. Used instead of `slice.sort_by`, whose code adds
// over 100 KB to a binary.
sort_small :: proc(data: []$E, less: proc(a, b: E) -> bool) {
	sift_down :: proc(data: []E, start: int, less: proc(a, b: E) -> bool) {
		root := start
		for child := 2 * root + 1; child < len(data); child = 2 * root + 1 {
			if child + 1 < len(data) && less(data[child], data[child + 1]) {
				child += 1
			}
			if !less(data[root], data[child]) {
				return
			}
			data[root], data[child] = data[child], data[root]
			root = child
		}
	}

	for i := len(data) / 2 - 1; i >= 0; i -= 1 {
		sift_down(data, i, less)
	}
	for end := len(data) - 1; end > 0; end -= 1 {
		data[0], data[end] = data[end], data[0]
		sift_down(data[:end], 0, less)
	}
}
