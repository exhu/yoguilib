package gl_tests

// Canvas pixel tests of images and patterns.

import "core:math"
import "core:testing"
import gl "vendor:OpenGL"

import yg "../../yoguilib"
import "../../yoguilib/render"

@(private = "file")
BLACK :: render.Color{0, 0, 0, 1}
@(private = "file")
RED :: render.Color{1, 0, 0, 1}
@(private = "file")
HARD :: render.Shadow {
	offset = {10, 10},
	color  = {1, 0, 0, 1},
}

// A texture whose pixel (x, y) is `at(x, y)`; destroy it.
@(private = "file")
make_texture :: proc(
	r: ^render.Renderer,
	w, h: int,
	at: proc(x, y: int) -> [4]u8,
) -> render.Texture {
	image := render.image_make(w, h, context.temp_allocator)
	for y in 0 ..< h {
		for x in 0 ..< w {
			p := at(x, y)
			copy(image.pixels[(y * w + x) * 4:], p[:])
		}
	}
	texture, ok := render.renderer_create_texture(r, image)
	assert(ok)
	return texture
}

@(test)
test_canvas_draw_image :: proc(t: ^testing.T) {
	window: yg.Window
	if !gl_test_window_init(t, &window, "test_canvas_image") {
		return
	}
	defer yg.window_destroy(&window)
	r := window.renderer
	cv := render.renderer_canvas(r)
	tex := make_texture(r, 80, 40, proc(x, y: int) -> [4]u8 {
		return {255, 0, 0, 255} if x < 40 else {0, 0, 255, 255}
	})
	defer render.texture_destroy(&tex)
	dest := render.Rect{20, 20, 80, 40}

	// untransformed: the pixels of `renderer_draw_image`
	render.renderer_clear_frame(r, BLACK)
	render.renderer_draw_image(r, tex, dest)
	expected := grab_frame(context.temp_allocator)
	render.renderer_clear_frame(r, BLACK)
	render.canvas_draw_image(cv, tex, dest)
	actual := grab_frame(context.temp_allocator)
	testing.expect(t, string(expected) == string(actual))
	testing.expect(t, is_rgb(30, 40, 255, 0, 0) && is_rgb(90, 40, 0, 0, 255))
	testing.expect(t, is_rgb(10, 40, 0, 0, 0) && is_rgb(30, 65, 0, 0, 0))

	// turned by 90 degrees: (x, y) -> (200 - y, 20 + x)
	render.renderer_clear_frame(r, BLACK)
	render.canvas_save(cv)
	render.canvas_translate(cv, {200, 20})
	render.canvas_rotate(cv, math.PI / 2)
	render.canvas_draw_image(cv, tex, {0, 0, 80, 40})
	render.canvas_restore(cv)
	testing.expect(t, is_rgb(180, 30, 255, 0, 0))
	testing.expect(t, is_rgb(180, 55, 255, 0, 0))
	testing.expect(t, is_rgb(180, 65, 0, 0, 255))
	testing.expect(t, is_rgb(165, 95, 0, 0, 255))
	testing.expect(t, is_rgb(205, 40, 0, 0, 0))
	testing.expect(t, is_rgb(155, 40, 0, 0, 0))
	testing.expect(t, is_rgb(180, 105, 0, 0, 0))

	// rect and circle clips
	render.renderer_clear_frame(r, BLACK)
	render.canvas_save(cv)
	render.canvas_clip(cv, rect_path({0, 0, 40, 240}))
	render.canvas_draw_image(cv, tex, dest)
	render.canvas_restore(cv)
	testing.expect(t, is_rgb(30, 40, 255, 0, 0))
	testing.expect(t, is_rgb(50, 40, 0, 0, 0) && is_rgb(90, 40, 0, 0, 0))
	render.renderer_clear_frame(r, BLACK)
	render.canvas_save(cv)
	render.canvas_clip(cv, circle_path({60, 40}, 15))
	render.canvas_draw_image(cv, tex, dest)
	render.canvas_restore(cv)
	testing.expect(t, is_rgb(50, 40, 255, 0, 0))
	testing.expect(t, is_rgb(70, 40, 0, 0, 255))
	testing.expect(t, is_rgb(60, 22, 0, 0, 0) && is_rgb(30, 40, 0, 0, 0))
	testing.expect(t, is_rgb(90, 40, 0, 0, 0))

	// a source region, and a tint
	render.renderer_clear_frame(r, BLACK)
	render.canvas_draw_image_region(cv, tex, dest, {40, 0, 40, 40})
	testing.expect(t, is_rgb(22, 40, 0, 0, 255))
	testing.expect(t, is_rgb(98, 40, 0, 0, 255))
	testing.expect(t, is_rgb(60, 40, 0, 0, 255))
	render.renderer_clear_frame(r, BLACK)
	render.canvas_draw_image(cv, tex, dest, {1, 1, 1, 0.5})
	testing.expect(t, near(30, 40, 128, 0, 0, 2))
	testing.expect(t, near(90, 40, 0, 0, 128, 2))

	// invalid input draws nothing
	render.renderer_clear_frame(r, BLACK)
	render.canvas_draw_image(cv, {}, dest)
	render.canvas_draw_image(cv, tex, dest, {1, 1, 1, 0})
	render.canvas_draw_image(cv, tex, {20, 20, 0, 40})
	render.canvas_draw_image(cv, tex, {20, math.nan_f32(), 80, 40})
	render.canvas_draw_image_region(cv, tex, dest, {0, 0, -5, 40})
	testing.expect(t, is_rgb(30, 40, 0, 0, 0) && is_rgb(90, 40, 0, 0, 0))

	// the shadow has the shape of the image alpha
	half := make_texture(r, 80, 40, proc(x, y: int) -> [4]u8 {
		return {0, 255, 0, 255} if x < 40 else {}
	})
	defer render.texture_destroy(&half)
	render.renderer_clear_frame(r, BLACK)
	render.canvas_set_shadow(cv, HARD)
	render.canvas_draw_image(cv, half, {100, 100, 80, 40})
	testing.expect(t, is_rgb(105, 105, 0, 255, 0))
	testing.expect(t, is_rgb(135, 135, 0, 255, 0))
	testing.expect(t, is_rgb(145, 120, 255, 0, 0))
	testing.expect(t, is_rgb(120, 145, 255, 0, 0))
	testing.expect(t, is_rgb(160, 130, 0, 0, 0))
	testing.expect(t, is_rgb(175, 145, 0, 0, 0))
	testing.expect(t, is_rgb(105, 145, 0, 0, 0))
	// times the tint alpha
	render.renderer_clear_frame(r, BLACK)
	render.canvas_set_shadow(cv, HARD)
	render.canvas_draw_image(cv, half, {100, 100, 80, 40}, {1, 1, 1, 0.5})
	testing.expect(t, near(145, 120, 128, 0, 0, 3))
	render.canvas_set_shadow(cv, {})

	// a render target texture is upright
	rt, ok := render.renderer_create_render_target(r, 80, 40)
	testing.expect(t, ok)
	defer render.render_target_destroy(&rt)
	render.renderer_begin_target(r, &rt)
	render.renderer_fill_rect(r, {0, 0, 80, 20}, RED)
	render.renderer_fill_rect(r, {0, 20, 80, 20}, {0, 0, 1, 0.5})
	render.renderer_end_target(r)
	render.renderer_clear_frame(r, BLACK)
	render.canvas_draw_image(cv, rt.texture, {200, 150, 80, 40})
	testing.expect(t, is_rgb(240, 160, 255, 0, 0))
	testing.expect(t, near(240, 180, 0, 0, 128, 2))
	render.renderer_clear_frame(r, BLACK)
	render.canvas_save(cv)
	render.canvas_translate(cv, {100, 0})
	render.canvas_draw_image(
		cv,
		rt.texture,
		{100, 150, 80, 40},
		{1, 1, 1, 0.5},
	)
	render.canvas_restore(cv)
	testing.expect(t, near(240, 160, 128, 0, 0, 2))
	testing.expect(t, near(240, 180, 0, 0, 64, 2))
	testing.expect_value(t, gl.GetError(), u32(gl.NO_ERROR))
}

// TL red, TR green, BL blue, BR white.
@(private = "file")
quadrants :: proc(x, y: int) -> [4]u8 {
	if y < 10 {
		return {255, 0, 0, 255} if x < 10 else {0, 255, 0, 255}
	}
	return {0, 0, 255, 255} if x < 10 else {255, 255, 255, 255}
}

// The colors of the quadrants at the four points of a tile, whose top left
// point is (x, y) and whose quadrants are `step` apart.
@(private = "file")
expect_tile :: proc(
	t: ^testing.T,
	x, y: int,
	step := 10,
	loc := #caller_location,
) {
	testing.expect(t, is_rgb(x, y, 255, 0, 0), loc = loc)
	testing.expect(t, is_rgb(x + step, y, 0, 255, 0), loc = loc)
	testing.expect(t, is_rgb(x, y + step, 0, 0, 255), loc = loc)
	testing.expect(t, is_rgb(x + step, y + step, 255, 255, 255), loc = loc)
}

@(test)
test_canvas_patterns :: proc(t: ^testing.T) {
	window: yg.Window
	if !gl_test_window_init(t, &window, "test_canvas_patterns") {
		return
	}
	defer yg.window_destroy(&window)
	r := window.renderer
	cv := render.renderer_canvas(r)
	tex := make_texture(r, 20, 20, quadrants)
	defer render.texture_destroy(&tex)
	box := rect_path({0, 0, 100, 60})
	fill :: proc(
		r: ^render.Renderer,
		p: render.Pattern,
		path: ^render.Path2d,
	) {
		cv := render.renderer_canvas(r)
		render.renderer_clear_frame(r, BLACK)
		render.canvas_set_fill_style(cv, p)
		render.canvas_fill(cv, path)
	}

	fill(r, {texture = &tex}, box)
	expect_tile(t, 5, 5)
	expect_tile(t, 25, 5)
	expect_tile(t, 65, 45)
	testing.expect(t, is_rgb(120, 30, 0, 0, 0) && is_rgb(50, 80, 0, 0, 0))

	fill(r, {texture = &tex, repeat = .Repeat_X}, box)
	testing.expect(t, is_rgb(5, 5, 255, 0, 0) && is_rgb(25, 5, 255, 0, 0))
	testing.expect(t, is_rgb(75, 15, 255, 255, 255))
	testing.expect(t, is_rgb(5, 25, 0, 0, 0) && is_rgb(65, 45, 0, 0, 0))
	fill(r, {texture = &tex, repeat = .Repeat_Y}, box)
	testing.expect(t, is_rgb(5, 5, 255, 0, 0) && is_rgb(5, 25, 255, 0, 0))
	testing.expect(t, is_rgb(15, 55, 255, 255, 255))
	testing.expect(t, is_rgb(25, 5, 0, 0, 0) && is_rgb(65, 45, 0, 0, 0))

	// once; the stencil stays clean
	fill(r, {texture = &tex, repeat = .No_Repeat}, box)
	expect_tile(t, 5, 5)
	testing.expect(t, is_rgb(25, 5, 0, 0, 0) && is_rgb(5, 25, 0, 0, 0))
	testing.expect(t, is_rgb(65, 45, 0, 0, 0))
	render.canvas_set_fill_style(cv, render.Color{0, 1, 0, 1})
	render.canvas_fill(cv, box)
	testing.expect(t, is_rgb(5, 5, 0, 255, 0) && is_rgb(25, 5, 0, 255, 0))
	testing.expect(t, is_rgb(65, 45, 0, 255, 0))

	// pattern transforms
	fill(
		r,
		{texture = &tex, transform = render.transform_translation({10, 5})},
		box,
	)
	expect_tile(t, 15, 10)
	// (u, v) shows pattern (v, -u mod 20)
	fill(
		r,
		{texture = &tex, transform = render.transform_rotation(math.PI / 2)},
		box,
	)
	testing.expect(t, is_rgb(5, 5, 0, 0, 255) && is_rgb(15, 5, 255, 0, 0))
	testing.expect(
		t,
		is_rgb(5, 15, 255, 255, 255) && is_rgb(15, 15, 0, 255, 0),
	)
	fill(
		r,
		{texture = &tex, transform = render.transform_scaling({2, 2})},
		box,
	)
	expect_tile(t, 10, 10, 20)
	render.renderer_clear_frame(r, BLACK)
	render.canvas_save(cv)
	render.canvas_translate(cv, {40, 20})
	render.canvas_set_fill_style(
		cv,
		render.Pattern {
			texture = &tex,
			transform = render.transform_translation({10, 0}),
		},
	)
	render.canvas_fill(cv, rect_path({0, 0, 60, 40}))
	render.canvas_restore(cv)
	testing.expect(t, is_rgb(55, 25, 255, 0, 0) && is_rgb(65, 25, 0, 255, 0))
	testing.expect(t, is_rgb(45, 25, 0, 255, 0) && is_rgb(30, 25, 0, 0, 0))

	// tints
	half_pattern := render.Pattern {
		texture = &tex,
		tint    = {1, 1, 1, 0.5},
	}
	fill(r, half_pattern, box)
	testing.expect(t, near(5, 5, 128, 0, 0, 3))
	testing.expect(t, near(15, 15, 128, 128, 128, 3))
	fill(r, {texture = &tex, tint = {1, 0, 0.5, 1}}, box)
	testing.expect(t, near(15, 15, 255, 0, 128, 3))
	testing.expect(t, near(15, 5, 0, 0, 0, 2))

	// strokes: a line, a self-overlapping cross, dashes
	whole := render.Pattern {
		texture = &tex,
	}
	render.renderer_clear_frame(r, BLACK)
	render.canvas_set_stroke_style(cv, whole)
	render.canvas_set_line_width(cv, 10)
	render.canvas_stroke(cv, line_path({0, 5}, {60, 5}))
	testing.expect(t, is_rgb(5, 5, 255, 0, 0) && is_rgb(15, 5, 0, 255, 0))
	testing.expect(t, is_rgb(25, 5, 255, 0, 0) && is_rgb(35, 5, 0, 255, 0))
	testing.expect(t, is_rgb(5, 20, 0, 0, 0))
	render.renderer_clear_frame(r, BLACK)
	render.canvas_set_stroke_style(cv, half_pattern)
	render.canvas_set_line_width(cv, 10)
	render.canvas_stroke(
		cv,
		line_path({50, 50}, {200, 200}, {200, 50}, {50, 200}),
	)
	testing.expect(t, near(125, 125, 128, 0, 0, 3))
	testing.expect(t, near(85, 85, 128, 0, 0, 3))
	render.renderer_clear_frame(r, BLACK)
	render.canvas_set_stroke_style(cv, whole)
	render.canvas_set_line_width(cv, 8)
	render.canvas_set_line_dash(cv, render.line_dash_from_segments({20, 20}))
	render.canvas_stroke(cv, line_path({0, 5}, {80, 5}))
	testing.expect(t, is_rgb(5, 5, 255, 0, 0) && is_rgb(15, 5, 0, 255, 0))
	testing.expect(t, is_rgb(25, 5, 0, 0, 0) && is_rgb(35, 5, 0, 0, 0))
	testing.expect(t, is_rgb(45, 5, 255, 0, 0) && is_rgb(55, 5, 0, 255, 0))

	// clip, and save / restore of the styles
	render.renderer_clear_frame(r, BLACK)
	render.canvas_save(cv)
	render.canvas_set_fill_style(cv, whole)
	render.canvas_set_stroke_style(cv, whole)
	render.canvas_clip(cv, rect_path({0, 0, 30, 30}))
	render.canvas_fill(cv, box)
	testing.expect(t, is_rgb(5, 5, 255, 0, 0) && is_rgb(25, 5, 255, 0, 0))
	testing.expect(t, is_rgb(45, 5, 0, 0, 0) && is_rgb(5, 45, 0, 0, 0))
	render.canvas_save(cv)
	render.canvas_set_fill_style(cv, render.Color{0, 0, 1, 1})
	render.canvas_set_stroke_style(cv, render.Color{0, 1, 0, 1})
	render.canvas_restore(cv)
	fill_style, fill_ok := cv.state.fill.(render.Pattern)
	stroke_style, stroke_ok := cv.state.stroke.(render.Pattern)
	testing.expect(t, fill_ok && fill_style.texture == &tex)
	testing.expect(t, stroke_ok && stroke_style.texture == &tex)
	render.canvas_restore(cv)
	testing.expect(t, cv.state.fill == nil)

	// shadows follow the pattern alpha and tint
	half := make_texture(r, 20, 20, proc(x, y: int) -> [4]u8 {
		return {0, 255, 0, 255} if x < 10 else {}
	})
	defer render.texture_destroy(&half)
	render.renderer_clear_frame(r, BLACK)
	render.canvas_set_shadow(cv, HARD)
	render.canvas_set_fill_style(cv, render.Pattern{texture = &half})
	render.canvas_fill(cv, rect_path({20, 20, 40, 20}))
	testing.expect(t, is_rgb(25, 25, 0, 255, 0))
	testing.expect(t, is_rgb(35, 35, 255, 0, 0) && is_rgb(35, 45, 255, 0, 0))
	testing.expect(t, is_rgb(45, 45, 0, 0, 0) && is_rgb(55, 45, 255, 0, 0))
	render.renderer_clear_frame(r, BLACK)
	render.canvas_set_shadow(cv, HARD)
	once := render.Pattern {
		texture = &half,
		repeat  = .No_Repeat,
	}
	render.canvas_set_fill_style(cv, once)
	render.canvas_fill(cv, rect_path({0, 0, 60, 40}))
	testing.expect(t, is_rgb(5, 5, 0, 255, 0))
	testing.expect(t, is_rgb(15, 15, 255, 0, 0) && is_rgb(15, 25, 255, 0, 0))
	testing.expect(t, is_rgb(35, 25, 0, 0, 0))
	render.renderer_clear_frame(r, BLACK)
	render.canvas_set_shadow(cv, HARD)
	once.tint = {1, 1, 1, 0.5}
	render.canvas_set_fill_style(cv, once)
	render.canvas_fill(cv, rect_path({0, 0, 60, 40}))
	testing.expect(t, near(15, 25, 128, 0, 0, 3))
	render.canvas_set_shadow(cv, {})

	// a render target as a pattern: upright and tiled
	rt, ok := render.renderer_create_render_target(r, 20, 20)
	testing.expect(t, ok)
	defer render.render_target_destroy(&rt)
	render.renderer_begin_target(r, &rt)
	render.renderer_fill_rect(r, {0, 0, 20, 10}, RED)
	render.renderer_fill_rect(r, {0, 10, 20, 10}, {0, 0, 1, 0.5})
	render.renderer_end_target(r)
	fill(r, {texture = &rt.texture}, rect_path({0, 0, 60, 40}))
	testing.expect(t, is_rgb(10, 5, 255, 0, 0))
	testing.expect(t, near(10, 15, 0, 0, 128, 2))
	testing.expect(t, is_rgb(50, 25, 255, 0, 0))
	testing.expect(t, near(50, 35, 0, 0, 128, 2))

	// invalid patterns draw nothing
	render.renderer_clear_frame(r, BLACK)
	dead := make_texture(r, 20, 20, quadrants)
	render.texture_destroy(&dead)
	invalid := []render.Pattern {
		{},
		{texture = &dead},
		{texture = &tex, tint = {1, 1, 1, 0}},
		{texture = &tex, transform = render.transform_scaling({0, 1})},
	}
	for p in invalid {
		render.canvas_set_fill_style(cv, p)
		render.canvas_fill(cv, box)
	}
	render.canvas_save(cv)
	render.canvas_scale(cv, {0, 1})
	render.canvas_set_fill_style(cv, whole)
	render.canvas_fill(cv, box)
	render.canvas_restore(cv)
	testing.expect(t, is_rgb(5, 5, 0, 0, 0) && is_rgb(15, 15, 0, 0, 0))
	testing.expect(t, is_rgb(50, 30, 0, 0, 0))
	testing.expect_value(t, gl.GetError(), u32(gl.NO_ERROR))
}
