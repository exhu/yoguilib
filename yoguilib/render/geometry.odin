// Vertex data of rectangles.
package render

// Two vec2 triangles covering `r`, corners in the order of `quad_vertices`.
rect_vertices :: proc(r: Rect) -> [12]f32 {
	x0, y0 := r.x, r.y
	x1, y1 := r.x + r.width, r.y + r.height
	return {x0, y0, x1, y0, x0, y1, x0, y1, x1, y0, x1, y1}
}

// Two triangles of interleaved (x, y, u, v) for `dest` mapped to `uv`.
quad_vertices :: proc(dest, uv: Rect) -> [24]f32 {
	x0, y0 := dest.x, dest.y
	x1, y1 := dest.x + dest.width, dest.y + dest.height
	u0, v0 := uv.x, uv.y
	u1, v1 := uv.x + uv.width, uv.y + uv.height
	return {
		x0,
		y0,
		u0,
		v0,
		x1,
		y0,
		u1,
		v0,
		x0,
		y1,
		u0,
		v1,
		x0,
		y1,
		u0,
		v1,
		x1,
		y0,
		u1,
		v0,
		x1,
		y1,
		u1,
		v1,
	}
}

// `quad_vertices` with `uv` turned clockwise by `quarter_turns`.
turned_quad_vertices :: proc(dest, uv: Rect, quarter_turns: int) -> [24]f32 {
	u1, v1 := uv.x + uv.width, uv.y + uv.height
	// source corners clockwise from the top left
	corners := [4][2]f32{{uv.x, uv.y}, {u1, uv.y}, {u1, v1}, {uv.x, v1}}
	turns := quarter_turns %% 4
	vertices := quad_vertices(dest, uv)
	// clockwise corner number of each of the six vertices
	corner_of_vertex := [6]int{0, 1, 3, 3, 1, 2}
	for corner, i in corner_of_vertex {
		source := corners[(corner + 4 - turns) % 4]
		vertices[i * 4 + 2] = source.x
		vertices[i * 4 + 3] = source.y
	}
	return vertices
}
