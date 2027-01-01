package gl_tests

// Canvas pixel tests: fills, strokes, clips, gradients, shadows and the
// state kept across render targets.

import "core:math"
import "core:mem"
import "core:testing"
import gl "vendor:OpenGL"

import yg "../../yoguilib"
import "../../yoguilib/render"

@(private = "file")
BLACK :: render.Color{0, 0, 0, 1}
@(private = "file")
RED :: render.Color{1, 0, 0, 1}
@(private = "file")
GREEN :: render.Color{0, 1, 0, 1}
@(private = "file")
BLUE :: render.Color{0, 0, 1, 1}
@(private = "file")
WHITE :: render.Color{1, 1, 1, 1}
@(private = "file")
FULL :: render.Rect{0, 0, TEST_WIDTH, TEST_HEIGHT}

// A path of the temporary allocator.
temp_path :: proc() -> ^render.Path2d {
	p := new(render.Path2d, context.temp_allocator)
	render.path_init(p, context.temp_allocator)
	return p
}

rect_path :: proc(r: render.Rect) -> ^render.Path2d {
	p := temp_path()
	render.path_rect(p, r)
	return p
}

line_path :: proc(points: ..render.Point) -> ^render.Path2d {
	p := temp_path()
	render.path_move_to(p, points[0])
	for at in points[1:] {
		render.path_line_to(p, at)
	}
	return p
}

circle_path :: proc(center: render.Point, radius: f32) -> ^render.Path2d {
	p := temp_path()
	render.path_arc(p, center, radius, 0, math.TAU)
	render.path_close(p)
	return p
}

@(private = "file")
star_path :: proc() -> ^render.Path2d {
	points: [5]render.Point
	for &p, k in points {
		a := -f32(math.PI) / 2 + f32(k) * 4 * math.PI / 5
		p = {160 + 80 * math.cos(a), 120 + 80 * math.sin(a)}
	}
	path := line_path(..points[:])
	render.path_close(path)
	return path
}

linear :: proc(
	p0, p1: render.Point,
	colors: ..render.Color,
) -> (
	g: render.Linear_Gradient,
) {
	g.p0, g.p1 = p0, p1
	for c, i in colors {
		at := f32(i) / f32(max(len(colors) - 1, 1))
		render.gradient_stops_add(&g.stops, at, c)
	}
	return
}

@(private = "file")
no_gl_error :: proc(t: ^testing.T, loc := #caller_location) {
	testing.expect_value(t, gl.GetError(), u32(gl.NO_ERROR), loc = loc)
}

@(test)
test_canvas_fills :: proc(t: ^testing.T) {
	window: yg.Window
	if !gl_test_window_init(t, &window, "test_canvas") {
		return
	}
	defer yg.window_destroy(&window)
	r := window.renderer
	cv := render.renderer_canvas(r)

	bits: i32
	gl.GetFramebufferAttachmentParameteriv(
		gl.FRAMEBUFFER,
		gl.STENCIL,
		gl.FRAMEBUFFER_ATTACHMENT_STENCIL_SIZE,
		&bits,
	)
	testing.expect(t, bits >= 8)

	render.renderer_clear_frame(r, RED)
	render.canvas_set_fill_style(cv, GREEN)
	render.canvas_fill(cv, rect_path({20, 20, 60, 40}))
	testing.expect(t, is_rgb(50, 40, 0, 255, 0))
	testing.expect(t, is_rgb(150, 150, 255, 0, 0))

	// a star: non-zero fills the center, even-odd does not
	star := star_path()
	render.renderer_clear_frame(r, BLACK)
	render.canvas_set_fill_style(cv, GREEN)
	render.canvas_fill(cv, star)
	testing.expect(t, is_rgb(160, 120, 0, 255, 0))
	testing.expect(t, is_rgb(160, 60, 0, 255, 0))
	render.renderer_clear_frame(r, BLACK)
	render.canvas_set_fill_style(cv, GREEN)
	render.canvas_set_fill_rule(cv, .Even_Odd)
	render.canvas_fill(cv, star)
	testing.expect(t, is_rgb(160, 120, 0, 0, 0))
	testing.expect(t, is_rgb(160, 60, 0, 255, 0))
	render.canvas_set_fill_rule(cv, .Non_Zero)

	// transforms and save / restore
	render.renderer_clear_frame(r, BLACK)
	render.canvas_set_fill_style(cv, GREEN)
	render.canvas_save(cv)
	render.canvas_translate(cv, {100, 50})
	render.canvas_rotate(cv, math.PI / 4)
	render.canvas_fill(cv, rect_path({-10, -10, 20, 20}))
	render.canvas_restore(cv)
	testing.expect_value(t, cv.state.transform, render.TRANSFORM_IDENTITY)
	testing.expect(t, is_rgb(100, 50, 0, 255, 0))
	testing.expect(t, is_rgb(112, 50, 0, 255, 0))
	testing.expect(t, is_rgb(108, 42, 0, 0, 0))
	render.canvas_save(cv)
	render.canvas_scale(cv, {2, 3})
	render.canvas_fill(cv, rect_path({10, 10, 10, 10}))
	render.canvas_restore(cv)
	testing.expect(t, is_rgb(30, 45, 0, 255, 0))
	testing.expect(t, is_rgb(15, 45, 0, 0, 0))
	testing.expect(t, is_rgb(30, 65, 0, 0, 0))
	render.canvas_restore(cv) // empty stack: nothing
	render.canvas_fill(cv, rect_path({200, 200, 10, 10}))
	testing.expect(t, is_rgb(205, 205, 0, 255, 0))
	no_gl_error(t)
}

@(test)
test_canvas_strokes_and_clips :: proc(t: ^testing.T) {
	window: yg.Window
	if !gl_test_window_init(t, &window, "test_canvas_clips") {
		return
	}
	defer yg.window_destroy(&window)
	r := window.renderer
	cv := render.renderer_canvas(r)
	full := rect_path(FULL)

	// a self-overlapping stroke is painted once
	render.renderer_clear_frame(r, BLACK)
	cross := line_path({50, 50}, {200, 200}, {200, 50}, {50, 200})
	render.canvas_set_stroke_style(cv, render.Color{1, 1, 1, 0.5})
	render.canvas_set_line_width(cv, 10)
	render.canvas_stroke(cv, cross)
	testing.expect(t, near(125, 125, 128, 128, 128, 3))
	testing.expect(t, near(80, 80, 128, 128, 128, 3))

	// dashes
	render.renderer_clear_frame(r, BLACK)
	render.canvas_set_stroke_style(cv, WHITE)
	render.canvas_set_line_width(cv, 6)
	render.canvas_set_line_dash(cv, render.line_dash_from_segments({20, 20}))
	testing.expect_value(t, cv.state.dash.count, 2)
	render.canvas_stroke(cv, line_path({20, 100}, {220, 100}))
	testing.expect(t, is_rgb(30, 100, 255, 255, 255))
	testing.expect(t, is_rgb(50, 100, 0, 0, 0))
	testing.expect(t, is_rgb(70, 100, 255, 255, 255))
	testing.expect(t, is_rgb(30, 110, 0, 0, 0))

	// a circle clip; restore removes it
	render.renderer_clear_frame(r, BLACK)
	render.canvas_set_fill_style(cv, BLUE)
	render.canvas_save(cv)
	render.canvas_clip(cv, circle_path({160, 120}, 60))
	render.canvas_fill(cv, full)
	testing.expect(t, is_rgb(160, 120, 0, 0, 255))
	testing.expect(t, is_rgb(5, 5, 0, 0, 0))
	testing.expect(t, is_rgb(315, 235, 0, 0, 0))
	testing.expect(t, is_rgb(160, 50, 0, 0, 0))
	render.canvas_restore(cv)
	render.canvas_set_fill_style(cv, GREEN)
	render.canvas_fill(cv, full)
	testing.expect(t, is_rgb(5, 5, 0, 255, 0))
	testing.expect(t, is_rgb(160, 120, 0, 255, 0))

	// nested clips intersect; restoring one keeps the outer
	render.renderer_clear_frame(r, BLACK)
	render.canvas_set_fill_style(cv, GREEN)
	render.canvas_save(cv)
	render.canvas_clip(cv, rect_path({20, 20, 100, 100}))
	render.canvas_save(cv)
	render.canvas_clip(cv, rect_path({70, 70, 100, 100}))
	render.canvas_fill(cv, full)
	testing.expect(t, is_rgb(90, 90, 0, 255, 0))
	testing.expect(t, is_rgb(40, 40, 0, 0, 0))
	testing.expect(t, is_rgb(150, 150, 0, 0, 0))
	render.canvas_restore(cv)
	render.canvas_set_fill_style(cv, BLUE)
	render.canvas_fill(cv, full)
	testing.expect(t, is_rgb(40, 40, 0, 0, 255))
	testing.expect(t, is_rgb(150, 150, 0, 0, 0))
	// renderer draws ignore the canvas clip
	render.renderer_fill_rect(r, FULL, RED)
	testing.expect(t, is_rgb(150, 150, 255, 0, 0))
	testing.expect(t, is_rgb(5, 5, 255, 0, 0))
	render.canvas_restore(cv)

	// an even-odd star clip excludes the center
	render.renderer_clear_frame(r, BLACK)
	render.canvas_save(cv)
	render.canvas_set_clip_fill_rule(cv, .Even_Odd)
	render.canvas_clip(cv, star_path())
	render.canvas_set_fill_style(cv, GREEN)
	render.canvas_fill(cv, full)
	testing.expect(t, is_rgb(160, 120, 0, 0, 0))
	testing.expect(t, is_rgb(160, 60, 0, 255, 0))
	testing.expect(t, is_rgb(5, 5, 0, 0, 0))
	render.canvas_restore(cv)
	testing.expect_value(t, cv.state.clip_rule, render.Fill_Rule.Non_Zero)

	// an empty path clips everything
	render.renderer_clear_frame(r, BLACK)
	render.canvas_save(cv)
	render.canvas_clip(cv, temp_path())
	render.canvas_set_fill_style(cv, WHITE)
	render.canvas_fill(cv, full)
	render.canvas_restore(cv)
	testing.expect(t, pixel_box_empty(frame_bounds(0)))

	// the renderer scissor limits canvas fills
	render.renderer_clear_frame(r, BLACK)
	render.canvas_set_fill_style(cv, GREEN)
	render.renderer_push_clip(r, {50, 50, 50, 50})
	render.canvas_fill(cv, full)
	render.renderer_pop_clip(r)
	testing.expect(t, is_rgb(60, 60, 0, 255, 0))
	testing.expect(t, is_rgb(10, 10, 0, 0, 0))
	testing.expect(t, is_rgb(150, 150, 0, 0, 0))

	// clear_rect writes transparent black
	render.renderer_clear_frame(r, WHITE)
	render.canvas_clear_rect(cv, {10, 10, 50, 50})
	testing.expect(t, is_rgb(30, 30, 0, 0, 0))
	testing.expect(t, is_rgb(100, 100, 255, 255, 255))
	render.renderer_fill_rect(r, FULL, {1, 1, 1, 0.5})
	testing.expect_value(t, read_at(100, 100).r, 255)

	// clear_frame resets the canvas state
	render.canvas_save(cv)
	render.canvas_translate(cv, {5, 5})
	render.canvas_clip(cv, rect_path({0, 0, 1, 1}))
	render.renderer_clear_frame(r, BLACK)
	testing.expect_value(t, cv.state.transform, render.TRANSFORM_IDENTITY)
	testing.expect(t, cv.state.fill == nil)
	testing.expect_value(t, len(cv.stack), 0)
	render.canvas_set_fill_style(cv, GREEN)
	render.canvas_fill(cv, full)
	testing.expect(t, is_rgb(100, 100, 0, 255, 0))
	no_gl_error(t)
}

@(test)
test_canvas_gradients :: proc(t: ^testing.T) {
	window: yg.Window
	if !gl_test_window_init(t, &window, "test_canvas_gradients") {
		return
	}
	defer yg.window_destroy(&window)
	r := window.renderer
	cv := render.renderer_canvas(r)
	bar := rect_path({0, 0, 200, 50})

	rb := linear({0, 0}, {200, 0}, RED, BLUE)
	render.renderer_clear_frame(r, BLACK)
	render.canvas_set_fill_style(cv, rb)
	render.canvas_fill(cv, bar)
	testing.expect(t, near(10, 25, 242, 0, 13, 6))
	testing.expect(t, near(190, 25, 13, 0, 242, 6))
	testing.expect(t, near(100, 25, 128, 0, 128, 4))
	testing.expect(t, near(250, 25, 0, 0, 0, 0))

	render.renderer_clear_frame(r, BLACK)
	render.canvas_set_fill_style(
		cv,
		linear({0, 0}, {200, 0}, RED, GREEN, BLUE),
	)
	render.canvas_fill(cv, bar)
	testing.expect(t, near(100, 25, 0, 255, 0, 3))
	testing.expect(t, near(50, 25, 128, 128, 0, 4))
	// a degenerate linear gradient draws nothing
	render.canvas_set_fill_style(cv, linear({0, 0}, {0, 0}, RED))
	render.canvas_fill(cv, bar)
	testing.expect(t, near(100, 25, 0, 255, 0, 3))

	rad := render.Radial_Gradient {
		c0 = {160, 120},
		c1 = {160, 120},
		r1 = 50,
	}
	render.gradient_stops_add(&rad.stops, 0, RED)
	render.gradient_stops_add(&rad.stops, 1, BLUE)
	render.renderer_clear_frame(r, BLACK)
	render.canvas_set_fill_style(cv, rad)
	render.canvas_fill(cv, rect_path(FULL))
	testing.expect(t, near(160, 120, 255, 0, 0, 6))
	testing.expect(t, near(205, 120, 25, 0, 230, 8))
	testing.expect(t, near(160, 165, 25, 0, 230, 8))
	testing.expect(t, near(240, 120, 0, 0, 255, 0))
	testing.expect(t, near(5, 5, 0, 0, 255, 0))
	// a negative radius draws nothing
	rad.r0 = -1
	render.renderer_clear_frame(r, BLACK)
	render.canvas_set_fill_style(cv, rad)
	render.canvas_fill(cv, rect_path(FULL))
	testing.expect(t, near(160, 120, 0, 0, 0, 0))

	// the gradient follows the transform
	render.renderer_clear_frame(r, BLACK)
	render.canvas_save(cv)
	render.canvas_translate(cv, {100, 0})
	render.canvas_set_fill_style(cv, rb)
	render.canvas_fill(cv, bar)
	render.canvas_restore(cv)
	testing.expect(t, near(110, 25, 242, 0, 13, 6))
	testing.expect(t, near(290, 25, 13, 0, 242, 6))
	testing.expect(t, near(200, 25, 128, 0, 128, 4))
	testing.expect(t, near(50, 25, 0, 0, 0, 0))

	// stroke
	render.renderer_clear_frame(r, BLACK)
	render.canvas_set_stroke_style(cv, linear({20, 0}, {220, 0}, RED, BLUE))
	render.canvas_set_line_width(cv, 10)
	render.canvas_stroke(cv, line_path({20, 150}, {220, 150}))
	testing.expect(t, near(30, 150, 242, 0, 13, 6))
	testing.expect(t, near(210, 150, 13, 0, 242, 6))
	testing.expect(t, near(120, 150, 128, 0, 128, 4))
	testing.expect(t, near(120, 170, 0, 0, 0, 0))
	no_gl_error(t)
}

@(test)
test_canvas_shadows :: proc(t: ^testing.T) {
	window: yg.Window
	if !gl_test_window_init(t, &window, "test_canvas_shadows") {
		return
	}
	defer yg.window_destroy(&window)
	r := window.renderer
	cv := render.renderer_canvas(r)
	// the right angle at the top left catches flipped shadow textures
	tri := line_path({50, 50}, {110, 50}, {50, 90})
	render.path_close(tri)

	// an invisible shadow takes no offscreen path
	render.renderer_clear_frame(r, BLACK)
	render.canvas_set_fill_style(cv, GREEN)
	render.canvas_fill(cv, tri)
	plain := grab_frame(context.temp_allocator)
	hidden := render.Shadow {
		offset = {10, 10},
		blur   = 4,
	}
	render.renderer_clear_frame(r, BLACK)
	render.canvas_set_shadow(cv, hidden)
	render.canvas_set_fill_style(cv, GREEN)
	render.canvas_fill(cv, tri)
	same := grab_frame(context.temp_allocator)
	testing.expect(t, string(plain) == string(same))
	testing.expect_value(t, r.offscreen[0].fbo, 0)

	// a hard shadow under the shape
	hard := render.Shadow {
		offset = {10, 10},
		color  = RED,
	}
	render.renderer_clear_frame(r, BLACK)
	render.canvas_save(cv)
	render.canvas_set_shadow(cv, hard)
	render.canvas_set_fill_style(cv, GREEN)
	render.canvas_fill(cv, tri)
	render.canvas_restore(cv)
	testing.expect(t, !render.shadow_is_visible(cv.state.shadow))
	testing.expect(t, r.offscreen[0].fbo != 0)
	testing.expect(t, is_rgb(55, 55, 0, 255, 0))
	testing.expect(t, is_rgb(65, 65, 0, 255, 0))
	testing.expect(t, is_rgb(115, 62, 255, 0, 0))
	testing.expect(t, is_rgb(62, 97, 255, 0, 0))
	testing.expect(t, is_rgb(115, 95, 0, 0, 0))
	testing.expect(t, is_rgb(45, 45, 0, 0, 0))

	// shadow alpha is the shadow alpha times the paint alpha
	render.renderer_clear_frame(r, BLACK)
	render.canvas_set_shadow(cv, hard)
	render.canvas_set_fill_style(cv, render.Color{0, 1, 0, 0.5})
	render.canvas_fill(cv, tri)
	testing.expect(t, near(115, 62, 128, 0, 0, 3))
	testing.expect(t, near(65, 65, 64, 128, 0, 3))
	// a fading gradient fades its shadow too
	render.renderer_clear_frame(r, BLACK)
	render.canvas_set_shadow(cv, hard)
	fade := linear({100, 0}, {200, 0}, GREEN, render.Color{0, 1, 0, 0})
	render.canvas_set_fill_style(cv, fade)
	render.canvas_fill(cv, rect_path({100, 100, 100, 40}))
	testing.expect(t, read_at(112, 145).r > 200)
	testing.expect(t, abs(int(read_at(160, 145).r) - 128) <= 3)
	testing.expect(t, read_at(205, 145).r < 20)
	render.canvas_set_shadow(cv, {})

	// invalid shadows are ignored
	bad := hard
	bad.blur = -1
	render.canvas_set_shadow(cv, bad)
	testing.expect(t, !render.shadow_is_visible(cv.state.shadow))

	// blur falls off outward
	soft := render.Shadow {
		blur  = 8,
		color = RED,
	}
	render.renderer_clear_frame(r, BLACK)
	render.canvas_set_shadow(cv, soft)
	render.canvas_set_fill_style(cv, GREEN)
	render.canvas_fill(cv, rect_path({100, 80, 80, 60}))
	edge := read_at(181, 110)
	testing.expect(t, edge.r > 0 && edge.r < 255 && edge.g == 0)
	for x in 181 ..< 196 {
		testing.expect(t, read_at(x, 110).r >= read_at(x + 1, 110).r)
	}
	testing.expect(t, read_at(181, 110).r > read_at(186, 110).r)
	testing.expect(t, read_at(196, 110).r <= 2)
	testing.expect(t, is_rgb(178, 110, 0, 255, 0))

	// a stroke
	render.renderer_clear_frame(r, BLACK)
	render.canvas_set_shadow(cv, hard)
	render.canvas_set_stroke_style(cv, BLUE)
	render.canvas_set_line_width(cv, 6)
	render.canvas_stroke(cv, line_path({20, 200}, {120, 200}))
	testing.expect(t, is_rgb(60, 200, 0, 0, 255))
	testing.expect(t, is_rgb(60, 210, 255, 0, 0))
	testing.expect(t, is_rgb(60, 190, 0, 0, 0))

	// only the shadow
	render.renderer_clear_frame(r, BLACK)
	render.canvas_set_shadow(cv, hard)
	render.canvas_fill_shadow_only(cv, rect_path({100, 80, 40, 40}))
	testing.expect(t, is_rgb(105, 85, 0, 0, 0))
	testing.expect(t, is_rgb(145, 125, 255, 0, 0))
	no_gl_error(t)
}

@(test)
test_canvas_shadow_clips_and_limits :: proc(t: ^testing.T) {
	window: yg.Window
	if !gl_test_window_init(t, &window, "test_canvas_shadow_clips") {
		return
	}
	defer yg.window_destroy(&window)
	r := window.renderer
	cv := render.renderer_canvas(r)
	hard := render.Shadow {
		offset = {10, 10},
		color  = RED,
	}

	// the canvas clip applies; scissor and viewport are restored
	render.renderer_clear_frame(r, BLACK)
	render.renderer_push_clip(r, {0, 0, 200, 200})
	box, viewport: [4]i32
	gl.GetIntegerv(gl.SCISSOR_BOX, &box[0])
	gl.GetIntegerv(gl.VIEWPORT, &viewport[0])
	render.canvas_save(cv)
	render.canvas_clip(cv, rect_path({0, 0, 160, 240}))
	render.canvas_set_shadow(cv, hard)
	render.canvas_set_fill_style(cv, GREEN)
	render.canvas_fill(cv, rect_path({140, 50, 40, 40}))
	render.canvas_restore(cv)
	testing.expect(t, is_rgb(155, 95, 255, 0, 0))
	testing.expect(t, is_rgb(165, 95, 0, 0, 0))
	testing.expect(t, is_rgb(150, 70, 0, 255, 0))
	render.renderer_check_state(r)
	box_after, viewport_after: [4]i32
	gl.GetIntegerv(gl.SCISSOR_BOX, &box_after[0])
	gl.GetIntegerv(gl.VIEWPORT, &viewport_after[0])
	testing.expect_value(t, box_after, box)
	testing.expect_value(t, viewport_after, viewport)
	render.renderer_fill_rect(r, FULL, BLUE)
	render.renderer_pop_clip(r)
	testing.expect(t, is_rgb(5, 5, 0, 0, 255))
	testing.expect(t, is_rgb(210, 210, 0, 0, 0))
	testing.expect(t, is_rgb(250, 100, 0, 0, 0))

	// the scissor limits the shadow too
	render.renderer_clear_frame(r, BLACK)
	render.renderer_push_clip(r, {0, 0, 100, 240})
	render.canvas_set_shadow(cv, hard)
	render.canvas_set_fill_style(cv, GREEN)
	render.canvas_fill(cv, rect_path({60, 50, 40, 40}))
	render.renderer_pop_clip(r)
	testing.expect(t, is_rgb(95, 95, 255, 0, 0))
	testing.expect(t, is_rgb(105, 95, 0, 0, 0))

	// a huge blur is clamped to a sigma of 64 px (at 1/4 resolution)
	huge := render.Shadow {
		blur  = 1000,
		color = RED,
	}
	render.renderer_clear_frame(r, BLACK)
	render.canvas_set_shadow(cv, huge)
	render.canvas_set_fill_style(cv, GREEN)
	render.canvas_fill(cv, rect_path({-1000, -1000, 1060, 2240}))
	render.canvas_set_shadow(cv, {})
	testing.expect(t, is_rgb(30, 120, 0, 255, 0))
	testing.expect(t, read_at(70, 120).r > 80 && read_at(70, 120).g == 0)
	one_sigma := read_at(124, 120).r
	testing.expect(t, one_sigma > 20 && one_sigma < 70)
	for x in 256 ..< 320 {
		testing.expect_value(t, read_at(x, 120).r, 0)
	}

	// targets too small for the box: no shadow, but the shape
	render.offscreen_destroy(&r.offscreen[0])
	r.offscreen[0].max_size = 8
	testing.expect(t, !render.offscreen_ensure_size(&r.offscreen[0], r, 9, 9))
	render.renderer_clear_frame(r, BLACK)
	render.canvas_set_shadow(cv, hard)
	render.canvas_set_fill_style(cv, GREEN)
	render.canvas_fill(cv, rect_path({100, 80, 40, 40}))
	testing.expect(t, is_rgb(120, 100, 0, 255, 0))
	testing.expect(t, is_rgb(145, 125, 0, 0, 0))
	render.renderer_check_state(r)
	render.offscreen_destroy(&r.offscreen[0])
	render.renderer_clear_frame(r, BLACK)
	render.canvas_set_shadow(cv, hard)
	render.canvas_set_fill_style(cv, GREEN)
	render.canvas_fill(cv, rect_path({100, 80, 40, 40}))
	testing.expect(t, is_rgb(145, 125, 255, 0, 0))

	// a blurred shadow in a scissor: the same pixels in the visible area,
	// nothing outside, and a smaller mask
	soft := render.Shadow {
		blur   = 8,
		offset = {5, 5},
		color  = RED,
	}
	shape := render.Rect{40, 60, 200, 100}
	render.offscreen_destroy(&r.offscreen[0])
	render.offscreen_destroy(&r.offscreen[1])
	render.renderer_clear_frame(r, BLACK)
	render.renderer_push_clip(r, {150, 0, 60, 240})
	render.canvas_set_shadow(cv, soft)
	render.canvas_set_fill_style(cv, GREEN)
	render.canvas_fill(cv, rect_path(shape))
	render.renderer_pop_clip(r)
	clipped_width := r.offscreen[0].width
	clipped := grab_frame(context.temp_allocator)
	render.offscreen_destroy(&r.offscreen[0])
	render.offscreen_destroy(&r.offscreen[1])
	render.renderer_clear_frame(r, BLACK)
	render.canvas_set_shadow(cv, soft)
	render.canvas_set_fill_style(cv, GREEN)
	render.canvas_fill(cv, rect_path(shape))
	full := grab_frame(context.temp_allocator)
	testing.expect(t, r.offscreen[0].width >= 226 && clipped_width < 100)
	testing.expect(t, channel_at(full, 180, 165, 0) > 60)
	wrong := 0
	for y in 0 ..< TEST_HEIGHT {
		for x in 0 ..< TEST_WIDTH {
			inside := x >= 150 && x < 210
			for c in 0 ..< 3 {
				a := channel_at(clipped, x, y, c)
				b := channel_at(full, x, y, c) if inside else 0
				wrong += int(abs(a - b) > 1)
			}
		}
	}
	testing.expect_value(t, wrong, 0)
	// nothing visible: no shadow pass
	render.offscreen_destroy(&r.offscreen[0])
	render.renderer_clear_frame(r, BLACK)
	render.renderer_push_clip(r, {400, 0, 10, 10})
	render.canvas_set_shadow(cv, soft)
	render.canvas_fill(cv, rect_path(shape))
	render.renderer_pop_clip(r)
	testing.expect_value(t, r.offscreen[0].fbo, 0)
	no_gl_error(t)
}

@(test)
test_canvas_state_across_targets :: proc(t: ^testing.T) {
	window: yg.Window
	if !gl_test_window_init(t, &window, "test_canvas_targets") {
		return
	}
	defer yg.window_destroy(&window)
	r := window.renderer
	cv := render.renderer_canvas(r)
	rt, ok := render.renderer_create_render_target(r, 320, 240)
	testing.expect(t, ok)
	defer render.render_target_destroy(&rt)
	rt2, ok2 := render.renderer_create_render_target(r, 320, 240)
	testing.expect(t, ok2)
	defer render.render_target_destroy(&rt2)

	full := rect_path(FULL)
	outer := rect_path({20, 20, 100, 100})
	inner := rect_path({70, 70, 100, 100})
	small := rect_path({0, 0, 40, 40})
	nested :: proc(
		t: ^testing.T,
		cv: ^render.Canvas,
		full, outer, inner: ^render.Path2d,
	) {
		render.canvas_set_fill_style(cv, GREEN)
		render.canvas_save(cv)
		render.canvas_clip(cv, outer)
		render.canvas_save(cv)
		render.canvas_clip(cv, inner)
		render.canvas_fill(cv, full)
		testing.expect(t, is_rgb(90, 90, 0, 255, 0))
		testing.expect(t, is_rgb(40, 40, 0, 0, 0))
		testing.expect(t, is_rgb(150, 150, 0, 0, 0))
		render.canvas_restore(cv)
		render.canvas_set_fill_style(cv, BLUE)
		render.canvas_fill(cv, full)
		testing.expect(t, is_rgb(40, 40, 0, 0, 255))
		testing.expect(t, is_rgb(150, 150, 0, 0, 0))
		render.canvas_restore(cv)
		render.canvas_set_fill_style(cv, GREEN)
		render.canvas_fill(cv, full)
		testing.expect(t, is_rgb(150, 150, 0, 255, 0))
		testing.expect(t, is_rgb(5, 5, 0, 255, 0))
	}

	render.renderer_clear_frame(r, BLACK)
	render.renderer_begin_target(r, &rt)
	nested(t, cv, full, outer, inner)
	render.renderer_end_target(r)

	// the outer clips stay on the window; the target starts unclipped
	render.renderer_clear_frame(r, BLACK)
	render.canvas_save(cv)
	render.canvas_clip(cv, outer)
	render.canvas_save(cv)
	render.canvas_clip(cv, inner)
	render.renderer_begin_target(r, &rt)
	testing.expect_value(t, cv.state.clip_count, 0)
	testing.expect_value(t, len(cv.stack), 0)
	render.canvas_set_fill_style(cv, BLUE)
	render.canvas_fill(cv, full)
	testing.expect(t, is_rgb(5, 5, 0, 0, 255))
	render.canvas_save(cv)
	render.canvas_clip(cv, small)
	render.canvas_set_fill_style(cv, GREEN)
	render.canvas_fill(cv, full)
	testing.expect(t, is_rgb(10, 10, 0, 255, 0))
	testing.expect(t, is_rgb(100, 100, 0, 0, 255))
	render.renderer_end_target(r)
	testing.expect_value(t, cv.state.clip_count, 2)
	render.canvas_set_fill_style(cv, GREEN)
	render.canvas_fill(cv, full)
	testing.expect(t, is_rgb(90, 90, 0, 255, 0))
	testing.expect(t, is_rgb(40, 40, 0, 0, 0))
	testing.expect(t, is_rgb(10, 10, 0, 0, 0))
	render.canvas_restore(cv)
	render.canvas_set_fill_style(cv, BLUE)
	render.canvas_fill(cv, full)
	testing.expect(t, is_rgb(40, 40, 0, 0, 255))
	testing.expect(t, is_rgb(150, 150, 0, 0, 0))
	render.canvas_restore(cv)
	render.canvas_set_fill_style(cv, BLUE)
	render.canvas_fill(cv, full)
	testing.expect(t, is_rgb(150, 150, 0, 0, 255))
	testing.expect(t, is_rgb(5, 5, 0, 0, 255))

	// a nested pass while the outer pass has clips
	render.renderer_clear_frame(r, BLACK)
	render.renderer_begin_target(r, &rt)
	render.canvas_save(cv)
	render.canvas_clip(cv, small)
	render.renderer_begin_target(r, &rt2)
	nested(t, cv, full, outer, inner)
	render.renderer_end_target(r)
	render.canvas_set_fill_style(cv, GREEN)
	render.canvas_fill(cv, full)
	testing.expect(t, is_rgb(10, 10, 0, 255, 0))
	testing.expect(t, is_rgb(100, 100, 0, 0, 0))
	render.canvas_restore(cv)
	render.renderer_end_target(r)
	no_gl_error(t)
}

@(test)
test_canvas_convex_fill :: proc(t: ^testing.T) {
	window: yg.Window
	if !gl_test_window_init(t, &window, "test_canvas_convex") {
		return
	}
	defer yg.window_destroy(&window)
	r := window.renderer
	cv := render.renderer_canvas(r)
	half := render.Color{1, 1, 1, 0.5}

	// no pixel blended twice; with `exact` every pixel is 0 or ~128
	single_blend :: proc(
		t: ^testing.T,
		min_full: int,
		exact: bool,
		loc := #caller_location,
	) {
		buf := grab_frame(context.temp_allocator)
		full, wrong := 0, 0
		for y in 0 ..< TEST_HEIGHT {
			for x in 0 ..< TEST_WIDTH {
				v := channel_at(buf, x, y, 0)
				once := v >= 126 && v <= 129
				wrong += int(v > 129 || (exact && v != 0 && !once))
				full += int(once)
			}
		}
		testing.expect_value(t, wrong, 0, loc = loc)
		testing.expect(t, full >= min_full, loc = loc)
	}

	rounded := temp_path()
	render.path_round_rect(rounded, {30, 40, 250, 150}, 30)
	// the round rect ends with a lone move, which makes no contour
	shapes := []^render.Path2d {
		rect_path({20, 30, 200, 120}),
		circle_path({160, 120}, 60),
		rounded,
	}
	for rule in render.Fill_Rule {
		for shape, i in shapes {
			render.renderer_clear_frame(r, BLACK)
			render.canvas_set_fill_rule(cv, rule)
			render.canvas_set_fill_style(cv, half)
			before := cv.stats
			render.canvas_fill(cv, shape)
			testing.expect_value(
				t,
				cv.stats.convex_fills,
				before.convex_fills + 1,
			)
			testing.expect_value(
				t,
				cv.stats.stencil_fills,
				before.stencil_fills,
			)
			single_blend(t, 10_000, i == 0)
		}
	}
	// a transformed rect stays convex
	render.renderer_clear_frame(r, BLACK)
	render.canvas_set_fill_style(cv, half)
	render.canvas_translate(cv, {160, 120})
	render.canvas_rotate(cv, 0.3)
	render.canvas_scale(cv, {-1.5, 1})
	s0 := cv.stats
	render.canvas_fill(cv, rect_path({-40, -30, 80, 60}))
	testing.expect_value(t, cv.stats.convex_fills, s0.convex_fills + 1)
	single_blend(t, 4000, false)
	testing.expect(t, near(160, 120, 128, 128, 128, 1))

	// a concave star takes the stencil path
	star := star_path()
	render.renderer_clear_frame(r, BLACK)
	render.canvas_set_fill_style(cv, half)
	s1 := cv.stats
	render.canvas_fill(cv, star)
	testing.expect_value(t, cv.stats.stencil_fills, s1.stencil_fills + 1)
	testing.expect_value(t, cv.stats.convex_fills, s1.convex_fills)
	single_blend(t, 1000, false)
	testing.expect(t, near(160, 120, 128, 128, 128, 1))
	render.renderer_clear_frame(r, BLACK)
	render.canvas_set_fill_style(cv, half)
	render.canvas_set_fill_rule(cv, .Even_Odd)
	render.canvas_fill(cv, star)
	testing.expect(t, is_rgb(160, 120, 0, 0, 0))
	testing.expect(t, near(160, 60, 128, 128, 128, 1))
	render.canvas_set_fill_rule(cv, .Non_Zero)

	// a canvas clip forces the stencil path
	render.renderer_clear_frame(r, BLACK)
	render.canvas_set_fill_style(cv, half)
	render.canvas_save(cv)
	render.canvas_clip(cv, rect_path({0, 0, 100, 240}))
	s2 := cv.stats
	render.canvas_fill(cv, rect_path({50, 50, 100, 100}))
	render.canvas_restore(cv)
	testing.expect_value(t, cv.stats.stencil_fills, s2.stencil_fills + 1)
	testing.expect(t, near(75, 100, 128, 128, 128, 1))
	testing.expect(t, is_rgb(125, 100, 0, 0, 0))

	// with a shadow the shape still blends once over it
	render.renderer_clear_frame(r, BLACK)
	render.canvas_set_shadow(cv, {offset = {100, 0}, color = BLUE})
	render.canvas_set_fill_style(cv, half)
	render.canvas_fill(cv, rect_path({20, 20, 60, 60}))
	testing.expect(t, near(50, 50, 128, 128, 128, 1))
	testing.expect(t, near(150, 50, 0, 0, 128, 1))
	no_gl_error(t)
}

@(test)
test_canvas_clear_rect :: proc(t: ^testing.T) {
	window: yg.Window
	if !gl_test_window_init(t, &window, "test_canvas_clear_rect") {
		return
	}
	defer yg.window_destroy(&window)
	r := window.renderer
	cv := render.renderer_canvas(r)
	all := rect_path(FULL)

	clear_scaled :: proc(
		r: ^render.Renderer,
		rect: render.Rect,
		dy: f32,
		clip: ^render.Path2d,
	) {
		cv := render.renderer_canvas(r)
		render.renderer_clear_frame(r, GREEN)
		render.canvas_save(cv)
		if clip != nil {
			render.canvas_clip(cv, clip)
		}
		render.canvas_translate(cv, {10, dy})
		render.canvas_scale(cv, {2, 1.5})
		render.canvas_clear_rect(cv, rect)
		render.canvas_restore(cv)
	}
	black :: proc(x, y: int) -> bool {
		return near(x, y, 0, 0, 0, 0)
	}
	green :: proc(x, y: int) -> bool {
		return near(x, y, 0, 255, 0, 0)
	}

	// fractional edges: rows with centers in [27.7, 42.7), columns [20, 60)
	s0 := cv.stats
	clear_scaled(r, {5, 5, 20, 10}, 20.2, nil)
	testing.expect_value(t, cv.stats.scissor_clears, s0.scissor_clears + 1)
	testing.expect_value(t, cv.stats.stencil_fills, s0.stencil_fills)
	testing.expect(t, black(20, 28) && black(59, 42))
	testing.expect(t, green(19, 30) && green(60, 30))
	testing.expect(t, green(30, 27) && green(30, 43))
	testing.expect_value(t, read_at(30, 35).a, 0)

	// a canvas clip takes the stencil path: the same pixels
	aligned := render.Rect{5, 6, 20, 10}
	clear_scaled(r, aligned, 20, nil)
	fast := grab_frame(context.temp_allocator)
	testing.expect(t, black(20, 29) && green(20, 44))
	s1 := cv.stats
	clear_scaled(r, aligned, 20, all)
	testing.expect_value(t, cv.stats.scissor_clears, s1.scissor_clears)
	testing.expect_value(t, cv.stats.stencil_fills, s1.stencil_fills + 1)
	clipped := grab_frame(context.temp_allocator)
	testing.expect(t, string(clipped) == string(fast))

	// mirrored
	render.renderer_clear_frame(r, GREEN)
	s2 := cv.stats
	render.canvas_translate(cv, {100, 0})
	render.canvas_scale(cv, {-1, 1})
	render.canvas_clear_rect(cv, {10, 10, 20, 20})
	render.canvas_reset_transform(cv)
	testing.expect_value(t, cv.stats.scissor_clears, s2.scissor_clears + 1)
	testing.expect(t, black(70, 10) && black(89, 29))
	testing.expect(t, green(69, 20) && green(90, 20))

	// rotation takes the stencil path
	render.renderer_clear_frame(r, GREEN)
	render.canvas_translate(cv, {160, 120})
	render.canvas_rotate(cv, 0.5)
	s3 := cv.stats
	render.canvas_clear_rect(cv, {-20, -20, 40, 40})
	render.canvas_reset_transform(cv)
	testing.expect_value(t, cv.stats.stencil_fills, s3.stencil_fills + 1)
	testing.expect_value(t, cv.stats.scissor_clears, s3.scissor_clears)
	testing.expect(t, black(160, 120) && green(160, 90))

	// the scissor limits the clear and is restored
	render.renderer_clear_frame(r, GREEN)
	render.renderer_push_clip(r, {0, 0, 40, 240})
	render.canvas_clear_rect(cv, {20, 20, 40, 20})
	testing.expect(t, black(25, 30) && green(45, 30))
	render.renderer_check_state(r)
	render.renderer_fill_rect(r, {0, 100, 320, 10}, RED)
	render.renderer_pop_clip(r)
	testing.expect(t, near(20, 105, 255, 0, 0, 0) && green(60, 105))
	render.renderer_fill_rect(r, {0, 200, 320, 10}, RED)
	testing.expect(t, near(300, 205, 255, 0, 0, 0))

	// inside a render target
	rt, ok := render.renderer_create_render_target(r, 32, 32)
	testing.expect(t, ok)
	defer render.render_target_destroy(&rt)
	render.renderer_begin_target(r, &rt, false)
	render.renderer_clear_frame(r, GREEN)
	render.canvas_clear_rect(cv, {0, 0, 16, 32})
	pixel: [4]u8
	gl.ReadPixels(4, 4, 1, 1, gl.RGBA, gl.UNSIGNED_BYTE, &pixel)
	testing.expect_value(t, pixel, [4]u8{})
	render.renderer_end_target(r)
	no_gl_error(t)
}

@(test)
test_canvas_svg_and_arc_to :: proc(t: ^testing.T) {
	window: yg.Window
	if !gl_test_window_init(t, &window, "test_canvas_svg") {
		return
	}
	defer yg.window_destroy(&window)
	r := window.renderer
	cv := render.renderer_canvas(r)

	shape, err := render.path_from_svg(
		"M 60 120 C 60 60, 140 60, 140 120 " +
		"A 60 60 0 0 1 260 120 L 260 200 L 60 200 Z",
		context.temp_allocator,
	)
	testing.expect_value(t, err, render.Svg_Error.None)
	render.renderer_clear_frame(r, BLACK)
	render.canvas_set_fill_style(cv, render.color_from_string("#2b3140"))
	render.canvas_set_stroke_style(cv, render.color_from_string("#ef4444"))
	render.canvas_set_line_width(cv, 6)
	render.canvas_fill(cv, &shape)
	render.canvas_stroke(cv, &shape)
	testing.expect(t, is_rgb(100, 100, 43, 49, 64))
	testing.expect(t, is_rgb(200, 90, 43, 49, 64))
	testing.expect(t, is_rgb(160, 160, 43, 49, 64))
	testing.expect(t, is_rgb(100, 75, 239, 68, 68))
	testing.expect(t, is_rgb(200, 60, 239, 68, 68))
	testing.expect(t, is_rgb(160, 200, 239, 68, 68))
	testing.expect(t, is_rgb(20, 20, 0, 0, 0))
	testing.expect(t, is_rgb(100, 50, 0, 0, 0))
	testing.expect(t, is_rgb(200, 40, 0, 0, 0))

	// arc_to on an empty path only moves: nothing to stroke
	render.renderer_clear_frame(r, BLACK)
	p := temp_path()
	render.path_arc_to(p, {100, 100}, {200, 150}, 20)
	render.canvas_set_stroke_style(cv, WHITE)
	render.canvas_set_line_width(cv, 20)
	render.canvas_set_line_cap(cv, .Round)
	render.canvas_stroke(cv, p)
	testing.expect(t, pixel_box_empty(frame_bounds(0)))
	render.path_line_to(p, {150, 100})
	render.canvas_stroke(cv, p)
	line := frame_bounds(0)
	testing.expect(t, line.x0 >= 88 && line.x0 <= 92)
	no_gl_error(t)
}

// A dashed stroke under a transform, with a shadow.
@(test)
test_canvas_dashed_shadow :: proc(t: ^testing.T) {
	window: yg.Window
	if !gl_test_window_init(t, &window, "test_canvas_dash") {
		return
	}
	defer yg.window_destroy(&window)
	r := window.renderer
	cv := render.renderer_canvas(r)

	render.renderer_clear_frame(r, BLACK)
	render.canvas_set_stroke_style(cv, WHITE)
	render.canvas_set_line_width(cv, 6)
	render.canvas_set_line_dash(cv, render.line_dash_from_segments({20, 20}))
	render.canvas_set_shadow(cv, {offset = {0, 20}, color = GREEN})
	render.canvas_translate(cv, {20, 100})
	render.canvas_stroke(cv, line_path({0, 0}, {100, 0}))
	testing.expect(t, is_rgb(30, 100, 255, 255, 255))
	testing.expect(t, is_rgb(50, 100, 0, 0, 0))
	testing.expect(t, is_rgb(70, 100, 255, 255, 255))
	testing.expect(t, is_rgb(30, 120, 0, 255, 0))
	testing.expect(t, is_rgb(50, 120, 0, 0, 0))
	testing.expect(t, is_rgb(70, 120, 0, 255, 0))
	no_gl_error(t)
}

// Repeating the same frame allocates nothing after warm-up.
@(test)
test_canvas_frame_does_not_allocate :: proc(t: ^testing.T) {
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	context.allocator = mem.tracking_allocator(&track)

	window: yg.Window
	if !gl_test_window_init(t, &window, "test_canvas_alloc") {
		return
	}
	defer yg.window_destroy(&window)
	r := window.renderer
	rt, ok := render.renderer_create_render_target(r, 64, 64)
	testing.expect(t, ok)
	defer render.render_target_destroy(&rt)
	image := render.image_make(4, 4, context.temp_allocator)
	for &v in image.pixels {
		v = 255
	}
	texture, _ := render.renderer_create_texture(r, image)
	defer render.texture_destroy(&texture)

	Scene :: struct {
		clip, shape, line, star: ^render.Path2d,
		gradient:                render.Linear_Gradient,
		pattern:                 render.Pattern,
	}
	scene := Scene {
		clip = circle_path({160, 120}, 100),
		shape = rect_path({10, 10, 80, 60}),
		line = line_path({0, 0}, {100, 40}, {20, 90}),
		star = star_path(),
		gradient = linear({0, 0}, {100, 0}, RED, BLUE),
		pattern = {texture = &texture},
	}
	frame :: proc(r: ^render.Renderer, rt: ^render.Render_Target, s: ^Scene) {
		cv := render.renderer_canvas(r)
		render.renderer_clear_frame(r, BLACK)
		render.canvas_save(cv)
		render.canvas_clip(cv, s.clip)
		render.canvas_set_shadow(cv, {offset = {4, 4}, blur = 6, color = RED})
		render.canvas_set_fill_style(cv, s.gradient)
		render.canvas_fill(cv, s.shape)
		render.canvas_set_fill_style(cv, s.pattern)
		render.canvas_fill(cv, s.star)
		render.canvas_set_line_width(cv, 5)
		render.canvas_set_line_join(cv, .Round)
		render.canvas_set_line_dash(
			cv,
			render.line_dash_from_segments({7, 3, 2}),
		)
		render.canvas_stroke(cv, s.line)
		render.canvas_draw_image(cv, s.pattern.texture^, {20, 20, 30, 30})
		render.canvas_fill_text(cv, "Shadowed", {40, 100})
		render.canvas_set_fill_style(cv, s.gradient)
		render.canvas_stroke_text(cv, "Ring", {40, 130})
		render.canvas_set_shadow(cv, {})
		render.canvas_fill_text(cv, "Gradient", {40, 160})
		render.canvas_set_fill_style(cv, GREEN)
		render.canvas_fill_text(cv, "Solid", {40, 190})
		render.canvas_clear_rect(cv, {0, 0, 8, 8})
		render.renderer_begin_target(r, rt)
		render.canvas_save(cv)
		render.canvas_clip(cv, s.shape)
		render.canvas_fill(cv, s.star)
		render.canvas_restore(cv)
		render.renderer_end_target(r)
		render.canvas_restore(cv)
		render.canvas_clear_rect(cv, {0, 0, 4, 4})
		render.renderer_flush(r)
	}

	for _ in 0 ..< 3 {
		frame(r, &rt, &scene)
	}
	count := track.total_allocation_count
	for _ in 0 ..< 30 {
		frame(r, &rt, &scene)
	}
	testing.expect_value(t, track.total_allocation_count, count)
	testing.expect_value(t, len(track.bad_free_array), 0)
	no_gl_error(t)
}
