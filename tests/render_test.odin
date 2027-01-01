package tests

// Tests of `render` which need no GL context.

import "core:testing"

import "../yoguilib/render"

@(private = "file")
near_color :: proc(a, b: render.Color) -> bool {
	for i in 0 ..< 4 {
		if abs(a[i] - b[i]) > 1e-5 {
			return false
		}
	}
	return true
}

@(test)
test_rect_helpers :: proc(t: ^testing.T) {
	r := render.Rect{10, 12, 25, 35}
	testing.expect(t, render.rect_contains(r, {10, 12}))
	testing.expect(t, !render.rect_contains(r, {0, 0}))
	testing.expect(t, !render.rect_contains(r, {35, 12}))

	a := render.Rect{10, 10, 50, 50}
	testing.expect_value(
		t,
		render.rect_intersect(a, {20, 30, 60, 40}),
		render.Rect{20, 30, 40, 30},
	)
	disjoint := render.rect_intersect(a, {100, 100, 10, 10})
	testing.expect_value(t, [2]f32{disjoint.width, disjoint.height}, 0)

	inside := []render.Rect {
		{10, 10, 100, 100},
		{-50, 10, 100, 100},
		{10, -50, 100, 100},
		{600, 10, 100, 100},
		{10, 450, 100, 100},
	}
	for rect in inside {
		testing.expect(t, render.rect_is_visible(rect, 640, 480))
	}
	outside := []render.Rect {
		{-150, 10, 100, 100},
		{10, -150, 100, 100},
		{700, 10, 100, 100},
		{10, 500, 100, 100},
		{10, 10, 0, 100},
		{10, 10, 100, 0},
		{10, 10, -10, 100},
	}
	for rect in outside {
		testing.expect(t, !render.rect_is_visible(rect, 640, 480))
	}
}

@(test)
test_finite_and_bounds :: proc(t: ^testing.T) {
	zero: f32
	nan := zero / zero
	inf := max(f32) * 2
	testing.expect(t, render.point_is_finite({1, -2}))
	testing.expect(t, !render.point_is_finite({nan, 0}))
	testing.expect(t, !render.point_is_finite({0, inf}))
	testing.expect(t, render.rect_is_finite({0, 0, -5, 3}))
	testing.expect(t, !render.rect_is_finite({0, 0, nan, 3}))

	testing.expect_value(t, render.points_bounds(nil), render.Rect{})
	points := []render.Point{{3, 4}, {-1, 10}, {5, 2}}
	bounds := render.Rect{-1, 2, 6, 8}
	testing.expect_value(t, render.points_bounds(points), bounds)
	xy := []f32{3, 4, -1, 10, 5, 2, 99}
	testing.expect_value(t, render.xy_bounds(xy), bounds)
	testing.expect_value(t, render.xy_bounds(nil), render.Rect{})
}

@(test)
test_color_lerp_and_normalize :: proc(t: ^testing.T) {
	a := render.Color{0, 0.2, 0.4, 0.6}
	b := render.Color{1, 0.6, 0.8, 1}
	testing.expect(t, near_color(render.color_lerp(a, b, 0), a))
	testing.expect(
		t,
		near_color(render.color_lerp(a, b, 0.5), {0.5, 0.4, 0.6, 0.8}),
	)
	testing.expect_value(t, render.color_lerp(a, b, 1), b)
	testing.expect_value(t, render.color_lerp(a, b, -0.5), a)
	testing.expect_value(t, render.color_lerp(a, b, 2), b)

	r := render.Rect{10, 20, 100, 50}
	norm :: render.rect_normalize
	testing.expect_value(t, norm(r, {60, 45}), render.Point{0.5, 0.5})
	testing.expect_value(t, norm(r, {10, 20}), render.Point{0, 0})
	testing.expect_value(t, norm(r, {110, 70}), render.Point{1, 1})
	testing.expect_value(t, norm(r, {-5, 100}), render.Point{0, 1})
	testing.expect_value(t, norm({0, 0, 0, 10}, {5, 5}), render.Point(0.5))
	testing.expect_value(t, norm({0, 0, 10, -2}, {5, 5}), render.Point(0.5))
}

@(test)
test_color_parse :: proc(t: ^testing.T) {
	Case :: struct {
		text:  string,
		color: render.Color,
	}
	hex := render.Color{0x2b / 255.0, 0x31 / 255.0, 0x40 / 255.0, 1}
	rgb := render.Color{43 / 255.0, 49 / 255.0, 64 / 255.0, 1}
	cases := []Case {
		{"transparent", {}},
		{"TRANSPARENT", {}},
		{" \ttransparent\n ", {}},
		{"#3aF", {3 / 15.0, 10 / 15.0, 1, 1}},
		{" #3AfC ", {3 / 15.0, 10 / 15.0, 1, 12 / 15.0}},
		{"#2b3140", hex},
		{"#2B314080", {hex.r, hex.g, hex.b, 0x80 / 255.0}},
		{"rgb(43, 49, 64)", rgb},
		{"rgba(43, 49, 64, 0.5)", {rgb.r, rgb.g, rgb.b, 0.5}},
		{"RGB(50%, 100%, 0%)", {0.5, 1, 0, 1}},
		{"RgBa(100%, 0%, 50%, 50%)", {1, 0, 0.5, 0.5}},
		{"rgb(43 49 64)", rgb},
		{"rgb(43 49 64 / 0.25)", {rgb.r, rgb.g, rgb.b, 0.25}},
		{"rgba(100% 50% 0 / 50%)", {1, 0.5, 0, 0.5}},
		{"rgba(-10, 300, 100, -0.5)", {0, 1, 100 / 255.0, 0}},
		{"rgba(150%, -20%, 0%, 2.0)", {1, 0, 0, 1}},
		{"rgb(1e2, 2.5e1, .5e2)", {100 / 255.0, 25 / 255.0, 50 / 255.0, 1}},
	}
	for c in cases {
		color, ok := render.color_parse(c.text)
		testing.expectf(
			t,
			ok && near_color(color, c.color),
			"%q: %v, %v",
			c.text,
			color,
			ok,
		)
	}
	testing.expect(t, near_color(render.color_from_string("#2b3140"), hex))

	invalid := []string {
		"",
		"   ",
		"#12",
		"#12345",
		"#1234567",
		"#gggggg",
		"2b3140",
		"rgb (1, 2, 3)",
		"rgb()",
		"rgb(1, 2)",
		"rgb(1, 2, 3,)",
		"rgb(1, 2, 3, 4, 5)",
		"rgb(1, 2 3)",
		"rgb(10 20, 30)",
		"rgb(1, 2, 3 / 0.5)",
		"rgb(100%, 50, 0)",
		"rgb(1, 2, 3) extra",
		"hsl(0, 100%, 50%)",
		"rgb(1e500, 0, 0)",
		"rgb(1., 0, 0)",
		"rgb(inf, 0, 0)",
		"rgb(0x1, 0, 0)",
		"rgb(1_0, 0, 0)",
	}
	for text in invalid {
		color, ok := render.color_parse(text)
		testing.expectf(t, !ok, "%q parsed as %v", text, color)
	}
}

@(test)
test_unpremultiply :: proc(t: ^testing.T) {
	px := [20]u8 {
		128,
		0,
		0,
		128,
		64,
		64,
		64,
		64,
		10,
		20,
		30,
		0,
		200,
		100,
		50,
		255,
		90,
		10,
		0,
		80,
	}
	render.unpremultiply(px[:])
	// 90 * 255 / 80 = 286 is clamped; 10 * 255 / 80 = 31.9 is 32
	testing.expect_value(
		t,
		px,
		[20]u8 {
			255,
			0,
			0,
			128,
			255,
			255,
			255,
			64,
			10,
			20,
			30,
			0,
			200,
			100,
			50,
			255,
			255,
			32,
			0,
			80,
		},
	)
}

@(test)
test_buffer_and_texel_helpers :: proc(t: ^testing.T) {
	testing.expect_value(t, render.vbo_capacity_for(1), 256)
	testing.expect_value(t, render.vbo_capacity_for(256), 256)
	testing.expect_value(t, render.vbo_capacity_for(257), 512)
	testing.expect_value(t, render.vbo_capacity_for(5000), 8192)
	for bpp in ([]int{1, 2, 4}) {
		internal, format := render.texel_format(bpp)
		testing.expect(t, internal != 0 && format != 0)
	}
}

@(test)
test_scissor_box :: proc(t: ^testing.T) {
	// x 10.7 + w 20.6 = right 31.3 must cover [10, 32); y 5.6 + h 9.7 =
	// bottom 15.3 gives rows [5, 16), that is GL y = 50 - 16.
	testing.expect_value(
		t,
		render.scissor_box({10.7, 5.6, 20.6, 9.7}, 100, 50, 1),
		[4]i32{10, 34, 22, 11},
	)
	testing.expect_value(
		t,
		render.scissor_box({10, 5, 20, 10}, 100, 50, 1),
		[4]i32{10, 35, 20, 10},
	)
	// HiDPI scale and clamping to the framebuffer
	testing.expect_value(
		t,
		render.scissor_box({-5, 40, 80, 20}, 100, 50, 1.5),
		[4]i32{0, 0, 100, 0},
	)
	outside := render.scissor_box({200, 10, 10, 10}, 100, 50, 1)
	testing.expect_value(t, outside.z, 0)
	zero: f32
	testing.expect_value(
		t,
		render.scissor_box({zero / zero, 0, 1, 1}, 100, 50, 1),
		[4]i32{},
	)
}

@(test)
test_turned_quad_vertices :: proc(t: ^testing.T) {
	dest := render.Rect{0, 0, 10, 20}
	uv := render.Rect{0, 0, 1, 1}
	plain := render.quad_vertices(dest, uv)
	testing.expect_value(t, render.turned_quad_vertices(dest, uv, 0), plain)
	testing.expect_value(t, render.turned_quad_vertices(dest, uv, 4), plain)
	// one clockwise turn: the shown top left is the source bottom left
	q := render.turned_quad_vertices(dest, uv, 1)
	first := [4]f32{q[0], q[1], q[2], q[3]}
	second := [4]f32{q[4], q[5], q[6], q[7]}
	testing.expect_value(t, first, [4]f32{0, 0, 0, 1})
	testing.expect_value(t, second, [4]f32{10, 0, 0, 0})
	testing.expect_value(t, render.turned_quad_vertices(dest, uv, -3), q)
	half := render.turned_quad_vertices(dest, uv, 2)
	testing.expect_value(t, [2]f32{half[2], half[3]}, [2]f32{1, 1})
	three := render.turned_quad_vertices(dest, uv, 3)
	testing.expect_value(t, [2]f32{three[2], three[3]}, [2]f32{1, 0})
}

@(test)
test_gpu_image_stats :: proc(t: ^testing.T) {
	s: render.Gpu_Image_Stats
	defer delete(s.live)
	alloc :: render.gpu_image_stats_alloc
	free_image :: render.gpu_image_stats_free
	Image :: render.Gpu_Image

	alloc(&s, 1, 10, 10, 4)
	testing.expect_value(t, s.smallest, Image{10, 10, 400})
	alloc(&s, 2, 20, 5, 4)
	testing.expect_value(t, s.current_bytes, 800)
	testing.expect_value(t, s.peak_count, 2)
	alloc(&s, 1, 30, 10, 4) // a resize replaces the old size
	testing.expect_value(t, s.current_bytes, 1600)
	testing.expect_value(t, s.peak_bytes, 1600)
	testing.expect_value(t, s.largest, Image{30, 10, 1200})
	free_image(&s, 1)
	free_image(&s, 1) // a double free is harmless
	testing.expect_value(t, s.current_bytes, 400)
	testing.expect_value(t, s.peak_bytes, 1600)
	alloc(&s, 3, 4, 8, 4)
	testing.expect_value(t, s.smallest, Image{4, 8, 128})
	alloc(&s, 2, 2, 3, 4) // a smaller resize updates the minimum
	free_image(&s, 2)
	testing.expect_value(t, s.smallest, Image{2, 3, 24})
	alloc(&s, 4, 0, 0, 4) // ignored for the minimum
	testing.expect_value(t, s.smallest, Image{2, 3, 24})
}

when ODIN_DEBUG {
	@(test)
	test_telemetry_frame_counters :: proc(t: ^testing.T) {
		// the only test without GL which records
		render.telemetry_end_frame()
		render.telemetry_draw()
		render.telemetry_text_draw(12)
		render.telemetry_clip_change()
		testing.expect_value(
			t,
			render.telemetry_end_frame(),
			render.Frame_Stats{2, 1, 12, 1},
		)
		testing.expect_value(
			t,
			render.telemetry_end_frame(),
			render.Frame_Stats{},
		)
	}
}

when !testing.INLINE {
	@(test)
	test_borrowed_texture_is_not_destroyed :: proc(t: ^testing.T) {
		testing.expect_assert(t, "destroy of a borrowed texture")
		texture := render.Texture {
			id       = 1234,
			borrowed = true,
		}
		render.texture_destroy(&texture)
	}

	@(test)
	test_borrowed_texture_is_not_updated :: proc(t: ^testing.T) {
		testing.expect_assert(t, "update of a borrowed texture")
		texture := render.Texture {
			id       = 1234,
			borrowed = true,
		}
		render.texture_update(&texture, {})
	}
}
