package tests

import "core:testing"

import "../yoguilib/render"

@(test)
test_sort_small :: proc(t: ^testing.T) {
	less :: proc(a, b: int) -> bool {
		return a < b
	}
	for n in 0 ..< 40 {
		data := make([]int, n, context.temp_allocator)
		for &v, i in data {
			v = (i * 7919) % 11
		}
		sum := 0
		for v in data {
			sum += v
		}
		render.sort_small(data, less)
		for i in 1 ..< n {
			testing.expect(t, data[i - 1] <= data[i])
		}
		for v in data {
			sum -= v
		}
		testing.expect_value(t, sum, 0)
	}
}
