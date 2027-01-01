package gl_tests

// Pixel tests of the renderer: shapes, scaling, dashes and relief.

import "core:testing"
import gl "vendor:OpenGL"

import yg "../../yoguilib"
import "../../yoguilib/render"

@(private = "file")
BLACK :: render.Color{0, 0, 0, 1}

// Pixels of row `y` in `[x0, x1)` whose channel `c` exceeds 100.
@(private = "file")
lit_in_row :: proc(x0, x1, y, c: int) -> (n: int) {
	for x in x0 ..< x1 {
		if read_at(x, y)[c] > 100 {
			n += 1
		}
	}
	return
}

@(test)
test_fill_clip_and_lines :: proc(t: ^testing.T) {
	window: yg.Window
	if !gl_test_window_init(t, &window, "test_fill") {
		return
	}
	defer yg.window_destroy(&window)
	r := window.renderer

	w, h := render.renderer_viewport_size(r)
	testing.expect_value(t, [2]int{w, h}, [2]int{320, 240})
	testing.expect(t, render.renderer_is_on_screen(r, {10, 10, 100, 100}))
	testing.expect(t, !render.renderer_is_on_screen(r, {700, 10, 100, 100}))

	render.renderer_clear_frame(r, {1, 0, 0, 1})
	testing.expect_value(t, read_at(160, 120), [4]u8{255, 0, 0, 255})
	render.renderer_fill_rect(r, {10, 10, 30, 30}, {0, 1, 0, 1})
	testing.expect_value(t, read_at(20, 20), [4]u8{0, 255, 0, 255})
	testing.expect_value(t, read_at(100, 100), [4]u8{255, 0, 0, 255})

	// half transparent white over black
	render.renderer_clear_frame(r, BLACK)
	render.renderer_fill_rect(r, {0, 0, 320, 240}, {1, 1, 1, 0.5})
	testing.expect(t, near(160, 120, 128, 128, 128, 2))

	render.renderer_clear_frame(r, BLACK)
	render.renderer_push_clip(r, {50, 50, 50, 50})
	render.renderer_fill_rect(r, {0, 0, 320, 240}, {0, 0, 1, 1})
	render.renderer_pop_clip(r)
	testing.expect(t, is_rgb(60, 60, 0, 0, 255))
	testing.expect(t, is_rgb(10, 10, 0, 0, 0))

	render.renderer_clear_frame(r, BLACK)
	render.renderer_draw_thin_line(r, {0, 0.5}, {100, 0.5}, {1, 1, 0, 1})
	testing.expect(t, is_rgb(50, 0, 255, 255, 0))
	render.renderer_draw_rect(r, {150, 100, 40, 40}, {0, 1, 1, 1})
	testing.expect(t, is_rgb(170, 100, 0, 255, 255))
	testing.expect(t, is_rgb(170, 101, 0, 0, 0))

	// a wide outline grows inside
	render.renderer_clear_frame(r, BLACK)
	render.renderer_draw_rect(r, {100, 50, 60, 40}, {0, 1, 0, 1}, 4)
	testing.expect_value(t, read_at(99, 50)[1], 0)
	testing.expect_value(t, read_at(161, 50)[1], 0)
	testing.expect_value(t, read_at(101, 51)[1], 255)
	testing.expect_value(t, read_at(130, 70)[1], 0)

	// a thick solid line
	render.renderer_clear_frame(r, BLACK)
	render.renderer_draw_line(r, {50, 100}, {150, 100}, 6, {1, 0, 0, 1})
	testing.expect(t, is_rgb(100, 100, 255, 0, 0))
	testing.expect_value(t, read_at(100, 98)[0], 255)
	testing.expect_value(t, read_at(100, 102)[0], 255)
	testing.expect_value(t, read_at(100, 95)[0], 0)
	testing.expect_value(t, read_at(100, 105)[0], 0)
	testing.expect_value(t, read_at(45, 100)[0], 0)
	testing.expect_value(t, read_at(155, 100)[0], 0)

	// a dashed line: 10 lit, 10 dark
	render.renderer_clear_frame(r, BLACK)
	render.renderer_draw_line(
		r,
		{50, 150},
		{200, 150},
		4,
		{0, 1, 0, 1},
		{10, 10},
	)
	testing.expect_value(t, read_at(55, 150)[1], 255)
	testing.expect_value(t, read_at(65, 150)[1], 0)
	testing.expect_value(t, read_at(75, 150)[1], 255)

	// degenerate lines draw nothing
	render.renderer_clear_frame(r, BLACK)
	white := render.WHITE
	render.renderer_draw_line(r, {10, 10}, {10, 10}, 5, white)
	render.renderer_draw_line(r, {10, 10}, {50, 50}, 0, white)
	render.renderer_draw_line(r, {10, 10}, {50, 50}, -2, white)
	testing.expect(t, pixel_box_empty(frame_bounds(0)))
	testing.expect_value(t, gl.GetError(), gl.NO_ERROR)
}

@(test)
test_round_rects :: proc(t: ^testing.T) {
	window: yg.Window
	if !gl_test_window_init(t, &window, "test_round_rect") {
		return
	}
	defer yg.window_destroy(&window)
	r := window.renderer

	render.renderer_clear_frame(r, BLACK)
	render.renderer_fill_round_rect(r, {20, 20, 60, 40}, 10, {0, 1, 0, 1})
	testing.expect_value(t, read_at(50, 40), [4]u8{0, 255, 0, 255})
	testing.expect(t, is_rgb(21, 21, 0, 0, 0))
	testing.expect(t, is_rgb(5, 5, 0, 0, 0))

	render.renderer_clear_frame(r, BLACK)
	render.renderer_draw_round_rect(r, {100, 100, 80, 60}, 8, 4, {0, 0, 1, 1})
	testing.expect(t, is_rgb(140, 130, 0, 0, 0))
	testing.expect(t, read_at(140, 101)[2] > 100)

	render.renderer_clear_frame(r, BLACK)
	render.renderer_draw_round_rect(
		r,
		{50, 50, 100, 60},
		10,
		3,
		{1, 1, 0, 1},
		{8, 6},
	)
	testing.expect(t, is_rgb(100, 80, 0, 0, 0))
	testing.expect(t, lit_in_row(60, 140, 51, 0) > 0)
	testing.expect(t, lit_in_row(60, 140, 51, 0) < 80)

	// an excess radius is clamped
	render.renderer_clear_frame(r, BLACK)
	render.renderer_fill_round_rect(r, {10, 10, 40, 40}, 100, {1, 0, 0, 1})
	testing.expect_value(t, read_at(30, 30), [4]u8{255, 0, 0, 255})

	render.renderer_clear_frame(r, BLACK)
	render.renderer_draw_rect_dashed(
		r,
		{50, 50, 100, 60},
		3,
		{8, 6},
		{1, 1, 0, 1},
	)
	testing.expect(t, is_rgb(100, 80, 0, 0, 0))
	testing.expect(t, is_rgb(48, 50, 0, 0, 0))
	dashed := lit_in_row(60, 140, 51, 0)
	testing.expect(t, dashed > 0 && dashed < 80)

	render.renderer_clear_frame(r, BLACK)
	render.renderer_draw_round_rect(
		r,
		{20, 20, 30, 20},
		4,
		2,
		{0, 0, 1, 1},
		{4, 3},
	)
	testing.expect_value(t, read_at(35, 30)[2], 0)
	testing.expect(t, lit_in_row(20, 50, 21, 2) > 0)
	testing.expect_value(t, gl.GetError(), gl.NO_ERROR)
}

@(test)
test_relief :: proc(t: ^testing.T) {
	window: yg.Window
	if !gl_test_window_init(t, &window, "test_relief") {
		return
	}
	defer yg.window_destroy(&window)
	r := window.renderer
	gray := render.Color{0.5, 0.5, 0.5, 1}
	shape := render.Relief_Shape {
		rect   = {20, 20, 100, 80},
		relief = 1,
		shades = {0.5, 0.5, 0.5, 0.5, 0.5},
	}
	red :: proc(x, y: int) -> int {
		return int(read_at(x, y)[0])
	}
	draw :: proc(
		r: ^render.Renderer,
		shape: render.Relief_Shape,
		color: render.Color,
	) {
		render.renderer_clear_frame(r, BLACK)
		render.renderer_draw_relief(r, shape, color)
	}

	// raised: light at the top, dark at the bottom, plain in the middle
	draw(r, shape, gray)
	testing.expect(t, red(70, 30) > 150)
	testing.expect(t, abs(red(70, 60) - 128) <= 3)
	testing.expect(t, red(70, 90) < 105)
	testing.expect(t, red(10, 10) == 0)
	// the highlight line is at the lit edge only
	testing.expect(t, red(70, 20) > red(70, 22) + 20)

	shape.fill = .Horizontal
	draw(r, shape, gray)
	testing.expect(t, red(30, 60) > 150 && red(110, 60) < 105)

	shape.fill = .Vertical_Fade
	draw(r, shape, gray)
	testing.expect(t, red(70, 30) > 150 && abs(red(70, 95) - 128) <= 6)

	shape.fill = .Horizontal_Fade
	draw(r, shape, gray)
	testing.expect(t, red(30, 60) > 150 && abs(red(115, 60) - 128) <= 6)

	shape.fill = .None
	draw(r, shape, gray)
	testing.expect(t, abs(red(70, 30) - 128) <= 3)
	testing.expect(t, abs(red(70, 90) - 128) <= 3)

	// a gradient over a larger area changes less across the shape
	shape.fill = .Vertical
	shape.gradient_rect = {20, -60, 100, 240}
	draw(r, shape, gray)
	testing.expect(t, red(70, 30) > 130 && red(70, 30) < 160)
	shape.gradient_rect = {}

	// sunken: a shadow along the lit edge
	shape.relief = -1
	draw(r, shape, gray)
	testing.expect(t, red(70, 20) < 100)
	testing.expect(t, abs(red(70, 60) - 128) <= 3)

	// outline: darker away from the light, towards it if sunken
	shape.line_width = 4
	shape.relief = 1
	draw(r, shape, gray)
	testing.expect(t, red(70, 21) > red(70, 98) + 30)
	testing.expect_value(t, red(70, 60), 0)
	shape.relief = -1
	draw(r, shape, gray)
	testing.expect(t, red(70, 98) > red(70, 21) + 30)

	// empty and non-finite rects draw nothing
	zero: f32
	shape.rect = {20, 20, 0, 80}
	draw(r, shape, gray)
	testing.expect(t, pixel_box_empty(frame_bounds(0)))
	shape.rect = {zero / zero, 20, 10, 80}
	draw(r, shape, gray)
	testing.expect(t, pixel_box_empty(frame_bounds(0)))
	testing.expect_value(t, gl.GetError(), gl.NO_ERROR)
}

@(test)
test_scaling_and_conversions :: proc(t: ^testing.T) {
	window: yg.Window
	if !gl_test_window_init(t, &window, "test_scaling") {
		return
	}
	defer yg.window_destroy(&window)
	r := window.renderer

	testing.expect_value(t, r.display_scaling, 1)
	testing.expect_value(t, r.units_scaling, 1)
	testing.expect_value(t, render.renderer_pixels_from_logic(r, f32(10)), 10)

	yg.window_set_units_scaling(&window, 2)
	testing.expect_value(t, r.units_scaling, 2)
	testing.expect_value(t, render.renderer_pixels_from_logic(r, f32(15)), 30)
	testing.expect_value(t, render.renderer_logic_from_pixels(r, f32(30)), 15)
	p := render.renderer_pixels_from_logic(r, render.Point{10, 20})
	testing.expect_value(t, p, render.Point{20, 40})
	testing.expect_value(
		t,
		render.renderer_logic_from_pixels(r, p),
		render.Point{10, 20},
	)
	rect := render.renderer_pixels_from_logic(r, render.Rect{5, 10, 50, 60})
	testing.expect_value(t, rect, render.Rect{10, 20, 100, 120})
	testing.expect_value(
		t,
		render.renderer_logic_from_pixels(r, rect),
		render.Rect{5, 10, 50, 60},
	)
	w, h := render.renderer_viewport_size(r)
	testing.expect_value(t, [2]int{w, h}, [2]int{160, 120})
	testing.expect_value(t, r.pixel_width, 320)

	// logic (0, 0, 160, 120) covers all pixels
	render.renderer_clear_frame(r, BLACK)
	render.renderer_fill_rect(r, {0, 0, 160, 120}, {0, 1, 0, 1})
	testing.expect(t, is_rgb(160, 120, 0, 255, 0))
	testing.expect(t, is_rgb(318, 1, 0, 255, 0))

	// logic (10, 10, 50, 50) is pixels (20, 20, 100, 100)
	render.renderer_clear_frame(r, BLACK)
	render.renderer_fill_round_rect(r, {10, 10, 50, 50}, 5, {0, 1, 1, 1})
	testing.expect(t, is_rgb(70, 70, 0, 255, 255))
	testing.expect_value(t, frame_bounds(1), Pixel_Box{20, 20, 119, 119})

	yg.window_set_display_scaling(&window, 2)
	yg.window_set_units_scaling(&window, 1.5)
	testing.expect_value(t, render.renderer_scaling(r), 3)
	w, h = render.renderer_viewport_size(r)
	testing.expect_value(t, [2]int{w, h}, [2]int{106, 80})
	testing.expect_value(t, [2]int{w, h}, [2]int{window.width, window.height})

	// window points to logic units depend on the units scaling only
	from_window :: render.renderer_logic_from_window
	yg.window_set_units_scaling(&window, 1)
	testing.expect_value(t, from_window(r, {100, 50}), render.Point{100, 50})
	yg.window_set_units_scaling(&window, 2)
	testing.expect_value(t, from_window(r, {100, 50}), render.Point{50, 25})
	yg.window_set_display_scaling(&window, 1)
	yg.window_set_units_scaling(&window, 0.5)
	testing.expect_value(t, from_window(r, {100, 50}), render.Point{200, 100})
	render.renderer_set_units_scaling(r, -1)
	testing.expect_value(t, r.units_scaling, 1)

	// a scaling change applies the clip scissor again
	render.renderer_push_clip(r, {10, 10, 20, 20})
	defer render.renderer_pop_clip(r)
	box: [4]i32
	render.renderer_set_units_scaling(r, 2)
	gl.GetIntegerv(gl.SCISSOR_BOX, &box[0])
	testing.expect_value(t, [2]i32{box.x, box.z}, [2]i32{20, 40})
	render.renderer_set_units_scaling(r, 1.5)
	gl.GetIntegerv(gl.SCISSOR_BOX, &box[0])
	testing.expect_value(t, [2]i32{box.x, box.z}, [2]i32{15, 30})
	render.renderer_set_units_scaling(r, 1)
	testing.expect_value(t, gl.GetError(), gl.NO_ERROR)
}

@(test)
test_clip_flushes_and_stack :: proc(t: ^testing.T) {
	window: yg.Window
	if !gl_test_window_init(t, &window, "test_clip") {
		return
	}
	defer yg.window_destroy(&window)
	r := window.renderer

	flushes := 0
	r.flush_data = &flushes
	r.flush_hook = proc(data: rawptr) {
		(^int)(data)^ += 1
	}
	// flushes since the last call
	taken :: proc(flushes: ^int) -> int {
		n := flushes^
		flushes^ = 0
		return n
	}
	scissor_on :: proc() -> bool {
		return gl.IsEnabled(gl.SCISSOR_TEST)
	}

	render.renderer_pop_clip(r)
	render.renderer_reset_clip(r)
	testing.expect_value(t, taken(&flushes), 0)
	render.renderer_push_clip(r, {0, 0, 200, 200})
	testing.expect_value(t, taken(&flushes), 1)
	testing.expect(t, scissor_on())
	// the intersection keeps the scissor box: no flush
	render.renderer_push_clip(r, {0, 0, 250, 250})
	render.renderer_pop_clip(r)
	render.renderer_set_clip(r, {0, 0, 200, 200})
	testing.expect_value(t, taken(&flushes), 0)
	render.renderer_push_clip(r, {10, 10, 100, 100})
	testing.expect_value(t, taken(&flushes), 1)
	testing.expect_value(
		t,
		render.renderer_clip_rect(r),
		render.Rect{10, 10, 100, 100},
	)
	render.renderer_pop_clip(r)
	testing.expect_value(t, taken(&flushes), 1)
	// the last pop turns the scissor off
	render.renderer_pop_clip(r)
	testing.expect_value(t, taken(&flushes), 1)
	testing.expect(t, !scissor_on())
	testing.expect_value(
		t,
		render.renderer_clip_rect(r),
		render.Rect{0, 0, 320, 240},
	)
	// the same rect again must turn it on again
	render.renderer_set_clip(r, {0, 0, 200, 200})
	testing.expect_value(t, taken(&flushes), 1)
	testing.expect(t, scissor_on())
	render.renderer_reset_clip(r)
	testing.expect_value(t, taken(&flushes), 1)
	testing.expect(t, !scissor_on())

	// draws, targets and the viewport flush too
	render.renderer_fill_rect(r, {0, 0, 1, 1}, render.WHITE)
	testing.expect_value(t, taken(&flushes), 1)
	rt, ok := render.renderer_create_render_target(r, 8, 8)
	testing.expect(t, ok)
	defer render.render_target_destroy(&rt)
	render.renderer_begin_target(r, &rt)
	testing.expect(t, taken(&flushes) >= 1)
	render.renderer_end_target(r)
	testing.expect(t, taken(&flushes) >= 1)
	render.renderer_set_viewport(r, 320, 240)
	testing.expect_value(t, taken(&flushes), 1)
	render.renderer_set_display_scaling(r, 2)
	testing.expect(t, taken(&flushes) >= 1)
	render.renderer_set_display_scaling(r, 1)
	r.flush_hook = nil
	testing.expect_value(t, gl.GetError(), gl.NO_ERROR)
}

@(test)
test_invalid_input_and_resize :: proc(t: ^testing.T) {
	window: yg.Window
	if !gl_test_window_init(t, &window, "test_edge") {
		return
	}
	defer yg.window_destroy(&window)
	r := window.renderer
	zero: f32
	nan := zero / zero
	white := render.WHITE

	render.renderer_clear_frame(r, BLACK)
	render.renderer_draw_line(r, {0, 0}, {50, 50}, nan, white, {4, 4})
	render.renderer_draw_line(r, {nan, 0}, {50, 50}, 2, white, {4, 4})
	render.renderer_draw_rect(r, {nan, 0, 20, 20}, white, 2)
	render.renderer_draw_rect(r, {10, 10, 20, 20}, white, nan)
	render.renderer_fill_round_rect(r, {10, 10, nan, 20}, 4, white)
	testing.expect(t, pixel_box_empty(frame_bounds(0)))
	// a NaN dash draws solid, a NaN radius square corners
	render.renderer_draw_line(r, {0, 10}, {100, 10}, 2, white, {nan, 4})
	testing.expect_value(t, lit_in_row(0, 100, 10, 0), 100)
	render.renderer_fill_round_rect(r, {10, 20, 20, 20}, nan, white)
	testing.expect(t, is_rgb(10, 20, 255, 255, 255))
	testing.expect_value(t, gl.GetError(), gl.NO_ERROR)

	// a new viewport applies the clip scissor again
	render.renderer_push_clip(r, {10, 20, 30, 40})
	yg.window_set_pixel_size(&window, 200, 150)
	box: [4]i32
	gl.GetIntegerv(gl.SCISSOR_BOX, &box[0])
	testing.expect_value(
		t,
		box,
		render.scissor_box({10, 20, 30, 40}, 200, 150, 1),
	)
	render.renderer_pop_clip(r)
	yg.window_set_pixel_size(&window, 320, 240)
	testing.expect_value(t, gl.GetError(), gl.NO_ERROR)
}
