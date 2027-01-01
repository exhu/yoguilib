package gl_tests

// Canvas pixel tests of text.

import "core:math"
import "core:testing"
import gl "vendor:OpenGL"

import yg "../../yoguilib"
import "../../yoguilib/render"

@(private = "file")
BLACK :: render.Color{0, 0, 0, 1}
@(private = "file")
WHITE :: render.Color{1, 1, 1, 1}
@(private = "file")
RED :: render.Color{1, 0, 0, 1}
@(private = "file")
GREEN :: render.Color{0, 1, 0, 1}
@(private = "file")
BLUE :: render.Color{0, 0, 1, 1}

// A new frame with the font of `size` points and top baseline; the text is
// white.
@(private = "file")
begin_text :: proc(r: ^render.Renderer, size: f32) -> ^render.Canvas {
	cv := render.renderer_canvas(r)
	render.renderer_clear_frame(r, BLACK)
	render.canvas_set_font(cv, {size = size})
	render.canvas_set_text_baseline(cv, .Top)
	render.canvas_set_fill_style(cv, WHITE)
	return cv
}

@(private = "file")
box_of :: proc(r: ^render.Renderer, channel := 0) -> Pixel_Box {
	render.renderer_flush(r)
	return frame_bounds(channel)
}

@(private = "file")
empty :: proc(r: ^render.Renderer, channel := 0) -> bool {
	return pixel_box_empty(box_of(r, channel))
}

@(private = "file")
no_gl_error :: proc(t: ^testing.T, loc := #caller_location) {
	testing.expect_value(t, gl.GetError(), u32(gl.NO_ERROR), loc = loc)
}

@(test)
test_canvas_text_state_and_measure :: proc(t: ^testing.T) {
	window: yg.Window
	if !gl_test_window_init(t, &window, "test_canvas_text_state") {
		return
	}
	defer yg.window_destroy(&window)
	cv := render.renderer_canvas(window.renderer)

	testing.expect_value(t, cv.state.font.size, render.DEFAULT_FONT_PT_SIZE)
	testing.expect_value(t, cv.state.text_align, render.Text_Align.Start)
	testing.expect_value(
		t,
		cv.state.text_baseline,
		render.Text_Baseline.Alphabetic,
	)
	testing.expect_value(t, cv.state.direction, render.Text_Direction.Ltr)

	render.canvas_set_font(cv, {size = 20})
	render.canvas_set_text_align(cv, .Center)
	render.canvas_set_text_baseline(cv, .Middle)
	render.canvas_set_direction(cv, .Rtl)
	render.canvas_save(cv)
	render.canvas_set_font(cv, {size = 30})
	render.canvas_set_text_align(cv, .End)
	render.canvas_set_text_baseline(cv, .Top)
	render.canvas_set_direction(cv, .Ltr)
	testing.expect_value(t, cv.state.font.size, 30)
	render.canvas_restore(cv)
	testing.expect_value(t, cv.state.font.size, 20)
	testing.expect_value(t, cv.state.text_align, render.Text_Align.Center)
	testing.expect_value(
		t,
		cv.state.text_baseline,
		render.Text_Baseline.Middle,
	)
	testing.expect_value(t, cv.state.direction, render.Text_Direction.Rtl)
	for size in ([]f32{0, -3, math.nan_f32(), math.INF_F32}) {
		render.canvas_set_font(cv, {size = size})
	}
	testing.expect_value(t, cv.state.font.size, 20)

	testing.expect_value(
		t,
		render.canvas_measure_text(cv, ""),
		render.Text_Metrics{},
	)
	m := render.canvas_measure_text(cv, "Hello")
	testing.expect(t, m.width > 0 && m.ascent > 0 && m.descent >= 0)
	render.canvas_set_font(cv, {size = 40})
	m2 := render.canvas_measure_text(cv, "Hello")
	testing.expect(t, m2.width > m.width && m2.ascent > m.ascent)
	// user units under a transform
	render.canvas_save(cv)
	render.canvas_scale(cv, {2, 2})
	m3 := render.canvas_measure_text(cv, "Hello")
	render.canvas_restore(cv)
	testing.expect(t, abs(m3.width - m2.width) <= 0.05 * m2.width)
	testing.expect(t, abs(m3.ascent - m2.ascent) <= 0.05 * m2.ascent)
	// a degenerate transform measures at the display scale
	render.canvas_save(cv)
	render.canvas_scale(cv, {0, 1})
	m4 := render.canvas_measure_text(cv, "Hello")
	render.canvas_restore(cv)
	testing.expect(t, m4.width == m2.width && m4.ascent == m2.ascent)
	no_gl_error(t)
}

@(test)
test_canvas_fill_text :: proc(t: ^testing.T) {
	window: yg.Window
	if !gl_test_window_init(t, &window, "test_canvas_fill_text") {
		return
	}
	defer yg.window_destroy(&window)
	r := window.renderer

	// the box starts at the anchor and is as wide as measured
	cv := begin_text(r, 24)
	render.canvas_fill_text(cv, "Hello", {40, 50})
	base := box_of(r)
	mw := render.canvas_measure_text(cv, "Hello").width
	testing.expect(t, !pixel_box_empty(base))
	testing.expect(t, base.x0 >= 38 && base.x0 <= 46)
	testing.expect(t, base.y0 >= 50 && base.y0 <= 60)
	base_w := base.x1 - base.x0 + 1
	base_h := base.y1 - base.y0 + 1
	testing.expect(t, base_w <= int(mw) + 2 && base_w >= int(mw) - 10)

	// translation moves it rigidly
	cv = begin_text(r, 24)
	render.canvas_save(cv)
	render.canvas_translate(cv, {100, 60})
	render.canvas_fill_text(cv, "Hello", {40, 50})
	render.canvas_restore(cv)
	tr := box_of(r)
	testing.expect(t, tr.x0 == base.x0 + 100 && tr.y0 == base.y0 + 60)
	testing.expect_value(t, tr.x1 - tr.x0, base.x1 - base.x0)

	// a quarter turn swaps width and height
	cv = begin_text(r, 24)
	render.canvas_save(cv)
	render.canvas_translate(cv, {160, 40})
	render.canvas_rotate(cv, math.PI / 2)
	render.canvas_fill_text(cv, "Hello", {0, 0})
	render.canvas_restore(cv)
	rot := box_of(r)
	testing.expect(t, !pixel_box_empty(rot))
	testing.expect(t, abs(rot.x1 - rot.x0 + 1 - base_h) <= 3)
	testing.expect(t, abs(rot.y1 - rot.y0 + 1 - base_w) <= 3)
	testing.expect(t, rot.x1 <= 162 && rot.y0 >= 38)

	// scaling rasterizes at the larger size
	cv = begin_text(r, 24)
	render.canvas_save(cv)
	render.canvas_scale(cv, {2, 2})
	render.canvas_fill_text(cv, "Hello", {20, 20})
	render.canvas_restore(cv)
	sc := box_of(r)
	testing.expect(t, abs(sc.x1 - sc.x0 + 1 - 2 * base_w) <= 6)

	// clip
	cv = begin_text(r, 24)
	render.canvas_save(cv)
	render.canvas_clip(cv, rect_path({0, 0, 60, 240}))
	render.canvas_fill_text(cv, "Hello", {40, 50})
	render.canvas_restore(cv)
	cl := box_of(r)
	testing.expect(t, !pixel_box_empty(cl) && cl.x1 < 60)

	// color
	cv = begin_text(r, 24)
	render.canvas_set_fill_style(cv, BLUE)
	render.canvas_fill_text(cv, "Hello", {40, 50})
	testing.expect(t, empty(r, 0))
	testing.expect_value(t, box_of(r, 2).x0, base.x0)

	// a hard shadow is a copy at the offset
	cv = begin_text(r, 24)
	render.canvas_set_shadow(cv, {offset = {60, 50}, color = RED})
	render.canvas_set_fill_style(cv, GREEN)
	render.canvas_fill_text(cv, "Hello", {40, 50})
	sg := box_of(r, 1)
	sr := box_of(r, 0)
	testing.expect(t, !pixel_box_empty(sg) && !pixel_box_empty(sr))
	testing.expect(t, sr.x1 == sg.x1 + 60 && sr.y1 == sg.y1 + 50)

	// max width squeezes about the anchor
	cv = begin_text(r, 24)
	render.canvas_fill_text_max_width(cv, "Hello", {40, 50}, mw * 0.5)
	mx := box_of(r)
	testing.expect(t, mx.x0 >= 38 && mx.x0 <= 46)
	testing.expect(t, abs(mx.x1 - mx.x0 + 1 - base_w / 2) <= 4)
	testing.expect(t, mx.y0 == base.y0 && mx.y1 == base.y1)
	cv = begin_text(r, 24)
	render.canvas_fill_text_max_width(cv, "Hello", {40, 50}, 1000)
	testing.expect_value(t, box_of(r), base)

	// nothing to draw
	cv = begin_text(r, 24)
	render.canvas_fill_text(cv, "", {40, 50})
	render.canvas_fill_text(cv, "Hello", {math.nan_f32(), 50})
	render.canvas_fill_text(cv, "Hello", {40, math.INF_F32})
	for w in ([]f32{0, -5, math.nan_f32(), math.INF_F32}) {
		render.canvas_fill_text_max_width(cv, "Hello", {40, 50}, w)
	}
	clear_white := render.Color{1, 1, 1, 0}
	styles := []render.Fill_Style {
		clear_white,
		linear({0, 0}, {100, 0}, clear_white, clear_white),
		render.Pattern{},
	}
	for style in styles {
		render.canvas_set_fill_style(cv, style)
		render.canvas_fill_text(cv, "Hello", {40, 50})
	}
	render.canvas_set_fill_style(cv, WHITE)
	render.canvas_save(cv)
	render.canvas_scale(cv, {0, 1})
	render.canvas_fill_text(cv, "Hello", {40, 50})
	render.canvas_restore(cv)
	testing.expect(t, empty(r))
	// only spaces, with a shadow
	render.canvas_set_shadow(cv, {offset = {0, 60}, color = GREEN})
	render.canvas_fill_text(cv, "   ", {20, 20})
	testing.expect(t, empty(r))
	// clear_rect after queued text clears it
	render.canvas_set_shadow(cv, {})
	render.canvas_fill_text(cv, "Hello", {40, 40})
	render.canvas_clear_rect(cv, {0, 0, TEST_WIDTH, TEST_HEIGHT})
	testing.expect(t, empty(r))
	no_gl_error(t)
}

@(test)
test_canvas_text_paints :: proc(t: ^testing.T) {
	window: yg.Window
	if !gl_test_window_init(t, &window, "test_canvas_text_paint") {
		return
	}
	defer yg.window_destroy(&window)
	r := window.renderer

	cv := begin_text(r, 40)
	render.canvas_fill_text(cv, "Hello", {40, 50})
	base := box_of(r)
	testing.expect(t, !pixel_box_empty(base))

	// a gradient across the text
	cv = begin_text(r, 40)
	render.canvas_set_fill_style(
		cv,
		linear({40, 0}, {f32(40 + base.x1 - base.x0), 0}, RED, BLUE),
	)
	render.canvas_fill_text(cv, "Hello", {40, 50})
	red := box_of(r, 0)
	blue := box_of(r, 2)
	testing.expect(t, !pixel_box_empty(red) && !pixel_box_empty(blue))
	testing.expect(t, empty(r, 1))
	testing.expect(t, red.x0 < blue.x0 - 10 && red.x1 < blue.x1)
	testing.expect(t, red.x0 <= base.x0 + 2 && blue.x1 >= base.x1 - 2)

	rad := render.Radial_Gradient {
		c0 = {40, 70},
		c1 = {40, 70},
		r1 = 200,
	}
	render.gradient_stops_add(&rad.stops, 0, GREEN)
	render.gradient_stops_add(&rad.stops, 1, GREEN)
	cv = begin_text(r, 40)
	render.canvas_set_fill_style(cv, rad)
	render.canvas_fill_text(cv, "Hello", {40, 50})
	green := box_of(r, 1)
	testing.expect(t, !pixel_box_empty(green))
	testing.expect(t, green.x0 >= base.x0 - 1 && green.x1 <= base.x1 + 1)
	testing.expect(t, empty(r, 0) && empty(r, 2))

	// a pattern: red left of x = 80, green from there
	image := render.image_make(320, 1, context.temp_allocator)
	for x in 0 ..< 320 {
		c := [4]u8{255, 0, 0, 255} if x < 80 else {0, 255, 0, 255}
		copy(image.pixels[x * 4:], c[:])
	}
	tex, ok := render.renderer_create_texture(r, image)
	testing.expect(t, ok)
	defer render.texture_destroy(&tex)
	pattern := render.Pattern {
		texture = &tex,
		repeat  = .Repeat_Y,
	}
	cv = begin_text(r, 40)
	render.canvas_set_fill_style(cv, pattern)
	render.canvas_fill_text(cv, "Hello", {40, 50})
	pr := box_of(r, 0)
	pg := box_of(r, 1)
	testing.expect(t, !pixel_box_empty(pr) && !pixel_box_empty(pg))
	testing.expect(t, empty(r, 2))
	testing.expect(t, pr.x1 < 80 && pg.x0 >= 78 && pr.x0 <= base.x0 + 2)
	testing.expect(t, pg.x1 >= base.x1 - 2)
	// the pattern moves with the transform
	cv = begin_text(r, 40)
	render.canvas_set_fill_style(cv, pattern)
	render.canvas_save(cv)
	render.canvas_translate(cv, {100, 0})
	render.canvas_fill_text(cv, "Hello", {40, 50})
	render.canvas_restore(cv)
	tr := box_of(r)
	testing.expect(t, !pixel_box_empty(tr))
	testing.expect(t, tr.x0 >= base.x0 + 98 && tr.x1 < 180)

	// a gradient paint casts a shadow of the glyphs
	cv = begin_text(r, 40)
	render.canvas_set_shadow(cv, {offset = {0, 80}, color = RED})
	render.canvas_set_fill_style(cv, rad)
	render.canvas_fill_text(cv, "Hello", {40, 50})
	testing.expect(t, !empty(r, 0) && !empty(r, 1))

	// invisible paints
	cv = begin_text(r, 40)
	clear_white := render.Color{1, 1, 1, 0}
	styles := []render.Fill_Style {
		linear({0, 0}, {100, 0}, clear_white, clear_white),
		render.Pattern{texture = &tex, tint = clear_white},
		render.Pattern{},
	}
	for style in styles {
		render.canvas_set_fill_style(cv, style)
		render.canvas_fill_text(cv, "Hello", {40, 50})
	}
	testing.expect(t, empty(r, 0) && empty(r, 1) && empty(r, 2))
	no_gl_error(t)
}

@(test)
test_canvas_stroke_text :: proc(t: ^testing.T) {
	window: yg.Window
	if !gl_test_window_init(t, &window, "test_canvas_stroke_text") {
		return
	}
	defer yg.window_destroy(&window)
	r := window.renderer

	grab :: proc(r: ^render.Renderer) -> []u8 {
		render.renderer_flush(r)
		return grab_frame(context.temp_allocator)
	}
	begin :: proc(r: ^render.Renderer) -> ^render.Canvas {
		cv := begin_text(r, 100)
		render.canvas_set_line_width(cv, 4)
		render.canvas_set_stroke_style(cv, RED)
		return cv
	}

	cv := begin(r)
	render.canvas_fill_text(cv, "O", {100, 40})
	fill := lit_span(grab(r), 0)
	testing.expect(t, fill.count > 0)

	// a ring around the glyph, with a hole
	cv = begin(r)
	render.canvas_stroke_text(cv, "O", {100, 40})
	buf := grab(r)
	st := lit_span(buf, 0)
	testing.expect(t, st.count > 0)
	testing.expect(t, st.x0 < fill.x0 && st.x1 > fill.x1)
	cx := (st.x0 + st.x1) / 2
	lit := false
	for y in 40 ..< 160 {
		lit |= channel_at(buf, cx, y, 0) > 60
	}
	testing.expect(t, lit)
	testing.expect(t, channel_at(buf, cx, 90, 0) < 30)
	testing.expect(t, channel_at(buf, cx, 90, 1) < 30)

	// a wider line draws more
	render.canvas_set_line_width(cv, 8)
	render.canvas_stroke_text(cv, "O", {100, 40})
	testing.expect(t, lit_span(grab(r), 0).count > st.count)

	cv = begin(r)
	render.canvas_set_stroke_style(cv, linear({0, 0}, {320, 0}, GREEN, GREEN))
	render.canvas_stroke_text(cv, "O", {100, 40})
	buf = grab(r)
	testing.expect(t, lit_span(buf, 1).count > 0)
	testing.expect(t, channel_at(buf, cx, 90, 1) < 30)

	cv = begin(r)
	render.canvas_stroke_text_max_width(cv, "OOOO", {20, 40}, 60)
	mx := lit_span(grab(r), 0)
	testing.expect(t, mx.count > 0 && mx.x1 - mx.x0 <= 60 + 2 * 8)

	cv = begin(r)
	render.canvas_stroke_text(cv, "", {100, 40})
	render.canvas_stroke_text(cv, "O", {math.nan_f32(), 40})
	render.canvas_stroke_text_max_width(cv, "O", {100, 40}, 0)
	render.canvas_stroke_text_max_width(cv, "O", {100, 40}, math.nan_f32())
	render.canvas_set_stroke_style(cv, render.Color{1, 0, 0, 0})
	render.canvas_stroke_text(cv, "O", {100, 40})
	testing.expect_value(t, lit_span(grab(r), 0).count, 0)
	no_gl_error(t)
}

@(test)
test_canvas_text_shadows_and_atlas :: proc(t: ^testing.T) {
	window: yg.Window
	if !gl_test_window_init(t, &window, "test_canvas_text_atlas") {
		return
	}
	defer yg.window_destroy(&window)
	r := window.renderer

	// a turned glyph shows nothing of its atlas neighbors
	cv := begin_text(r, 48)
	render.canvas_fill_text(cv, "W", {40, 50})
	cv = begin_text(r, 48)
	render.canvas_fill_text(cv, "I", {150, 80})
	ib := box_of(r)
	testing.expect(t, !pixel_box_empty(ib))
	center := render.Point{f32(ib.x0 + ib.x1 + 1), f32(ib.y0 + ib.y1 + 1)} / 2
	angle: f32 = math.PI / 6
	cv = begin_text(r, 48)
	render.canvas_save(cv)
	render.canvas_translate(cv, center)
	render.canvas_rotate(cv, angle)
	render.canvas_translate(cv, -center)
	render.canvas_fill_text(cv, "I", {150, 80})
	render.canvas_restore(cv)
	render.renderer_flush(r)
	buf := grab_frame(context.temp_allocator)
	lit, outside := 0, 0
	for y in 0 ..< TEST_HEIGHT {
		for x in 0 ..< TEST_WIDTH {
			if channel_at(buf, x, y, 0) <= 20 {
				continue
			}
			lit += 1
			d := render.Point{f32(x) + 0.5, f32(y) + 0.5} - center
			ux := d.x * math.cos(angle) + d.y * math.sin(angle)
			uy := -d.x * math.sin(angle) + d.y * math.cos(angle)
			outside += int(
				abs(ux) > 0.5 * f32(ib.x1 - ib.x0 + 1) + 3 ||
				abs(uy) > 0.5 * f32(ib.y1 - ib.y0 + 1) + 3,
			)
		}
	}
	testing.expect(t, lit > 20)
	testing.expect_value(t, outside, 0)

	// every glyph of a gradient fill casts a shadow
	cv = begin_text(r, 48)
	render.canvas_set_fill_style(cv, linear({20, 0}, {140, 0}, RED, BLUE))
	render.canvas_set_shadow(cv, {offset = {0, 100}, color = GREEN})
	render.canvas_fill_text(cv, "I I I", {20, 20})
	render.renderer_flush(r)
	buf = grab_frame(context.temp_allocator)
	runs := 0
	in_run := false
	for x in 0 ..< TEST_WIDTH {
		found := false
		for y in 0 ..< TEST_HEIGHT {
			found |= channel_at(buf, x, y, 1) > 60
		}
		runs += int(found && !in_run)
		in_run = found
	}
	testing.expect_value(t, runs, 3)
	gs, red, blue := box_of(r, 1), box_of(r, 0), box_of(r, 2)
	testing.expect(t, gs.y0 >= red.y0 + 95)
	testing.expect(t, abs(gs.x0 - red.x0) <= 2 && abs(gs.x1 - blue.x1) <= 2)

	// rtl start is the same as ltr end
	cv = begin_text(r, 48)
	render.canvas_set_direction(cv, .Rtl)
	render.canvas_fill_text(cv, "Hello", {200, 50})
	rtl := box_of(r)
	cv = begin_text(r, 48)
	render.canvas_set_text_align(cv, .End)
	render.canvas_fill_text(cv, "Hello", {200, 50})
	testing.expect(t, !pixel_box_empty(rtl) && rtl.x1 <= 202)
	testing.expect_value(t, box_of(r), rtl)

	// overlapping outline quads keep the neighbor shadows
	shadow := render.Shadow {
		offset = {0, 60},
		color  = GREEN,
	}
	ring :: proc(
		r: ^render.Renderer,
		text: string,
		shadow: render.Shadow,
	) -> int {
		cv := begin_text(r, 48)
		render.canvas_set_shadow(cv, shadow)
		render.canvas_set_line_width(cv, 12)
		render.canvas_set_stroke_style(cv, RED)
		render.canvas_stroke_text(cv, text, {40, 20})
		render.renderer_flush(r)
		return lit_span(grab_frame(context.temp_allocator), 1).count
	}
	one := ring(r, "O", shadow)
	two := ring(r, "OO", shadow)
	testing.expect(t, one > 0 && two > one + one / 2)
	cv = begin_text(r, 48)
	render.canvas_set_shadow(cv, shadow)
	render.canvas_set_fill_style(cv, RED)
	render.canvas_fill_text_max_width(cv, "HHHH", {40, 20}, 25)
	squeezed := box_of(r, 1)
	testing.expect(t, !pixel_box_empty(squeezed))
	testing.expect(t, squeezed.x1 - squeezed.x0 >= 15)

	// the paint alpha scales the shadow
	peak :: proc(r: ^render.Renderer, style: render.Fill_Style) -> int {
		cv := begin_text(r, 60)
		render.canvas_set_shadow(cv, {offset = {0, 70}, color = GREEN})
		render.canvas_set_fill_style(cv, style)
		render.canvas_fill_text(cv, "H", {40, 20})
		render.renderer_flush(r)
		buf := grab_frame(context.temp_allocator)
		best := 0
		for y in 85 ..< 150 {
			for x in 35 ..< 110 {
				best = max(best, channel_at(buf, x, y, 1))
			}
		}
		return best
	}
	half := render.Color{1, 0, 0, 0.5}
	full_peak := peak(r, linear({0, 0}, {200, 0}, RED, RED))
	half_peak := peak(r, linear({0, 0}, {200, 0}, half, half))
	testing.expect(t, full_peak > 220 && half_peak > 90 && half_peak < 160)
	image := render.image_make(4, 4, context.temp_allocator)
	for i in 0 ..< 16 {
		c := [4]u8{255, 0, 0, 255}
		copy(image.pixels[i * 4:], c[:])
	}
	tex, ok := render.renderer_create_texture(r, image)
	testing.expect(t, ok)
	defer render.texture_destroy(&tex)
	full_peak = peak(r, render.Pattern{texture = &tex})
	half_peak = peak(r, render.Pattern{texture = &tex, tint = {1, 1, 1, 0.5}})
	testing.expect(t, full_peak > 220 && half_peak > 90 && half_peak < 160)
	no_gl_error(t)
}

// Centered text is shifted by half the measured width.
@(test)
test_canvas_text_align_center :: proc(t: ^testing.T) {
	window: yg.Window
	if !gl_test_window_init(t, &window, "test_canvas_text_align") {
		return
	}
	defer yg.window_destroy(&window)
	r := window.renderer

	draw :: proc(
		r: ^render.Renderer,
		align: render.Text_Align,
		scale: f32,
	) -> Pixel_Box {
		cv := begin_text(r, 24)
		render.canvas_set_text_align(cv, align)
		render.canvas_save(cv)
		render.canvas_scale(cv, {scale, scale})
		render.canvas_fill_text(cv, "Hello", {160 / scale, 60 / scale})
		render.canvas_restore(cv)
		return box_of(r)
	}
	for scale in ([]f32{1, 1.5}) {
		left := draw(r, .Left, scale)
		center := draw(r, .Center, scale)
		right := draw(r, .Right, scale)
		testing.expect(t, !pixel_box_empty(left) && !pixel_box_empty(right))
		cv := render.renderer_canvas(r)
		render.canvas_set_font(cv, {size = 24})
		render.canvas_save(cv)
		render.canvas_scale(cv, {scale, scale})
		measured := render.canvas_measure_text(cv, "Hello").width * scale
		render.canvas_restore(cv)
		testing.expect(t, abs(f32(left.x0 - right.x0) - measured) <= 1)
		half := measured / 2
		testing.expect(t, abs(f32(center.x0) - (f32(left.x0) - half)) <= 1)
		testing.expect(t, abs(f32(center.x1) - (f32(left.x1) - half)) <= 1)
	}
	no_gl_error(t)
}

@(test)
test_canvas_text_batching :: proc(t: ^testing.T) {
	window: yg.Window
	if !gl_test_window_init(t, &window, "test_canvas_text_batch") {
		return
	}
	defer yg.window_destroy(&window)
	r := window.renderer
	batch := &r.text.batch

	// solid texts of several colors and transforms are one batch
	cv := begin_text(r, 20)
	start := batch.flushes
	render.canvas_set_fill_style(cv, RED)
	render.canvas_fill_text(cv, "Red", {10, 10})
	render.canvas_save(cv)
	render.canvas_translate(cv, {20, 50})
	render.canvas_rotate(cv, math.PI / 12)
	render.canvas_set_fill_style(cv, GREEN)
	render.canvas_fill_text(cv, "Green", {0, 0})
	render.canvas_restore(cv)
	render.canvas_save(cv)
	render.canvas_scale(cv, {1.25, 1.25})
	render.canvas_set_stroke_style(cv, BLUE)
	render.canvas_set_line_width(cv, 2)
	render.canvas_stroke_text(cv, "Blue", {10, 90})
	render.canvas_restore(cv)
	testing.expect_value(t, batch.flushes, start)
	render.renderer_flush(r)
	testing.expect_value(t, batch.flushes, start + 1)
	red, green, blue := box_of(r, 0), box_of(r, 1), box_of(r, 2)
	testing.expect(t, !pixel_box_empty(red) && red.y1 < 45)
	testing.expect(
		t,
		!pixel_box_empty(green) && green.y0 >= 45 && green.y1 < 105,
	)
	testing.expect(t, !pixel_box_empty(blue) && blue.y0 >= 105)

	// clipped text batches under its clip
	cv = begin_text(r, 22)
	start = batch.flushes
	render.canvas_save(cv)
	render.canvas_clip(cv, rect_path({0, 0, 120, 240}))
	render.canvas_set_fill_style(cv, RED)
	render.canvas_fill_text(cv, "MMMMM", {80, 10})
	render.canvas_set_fill_style(cv, GREEN)
	render.canvas_fill_text(cv, "NNNNN", {10, 50})
	testing.expect_value(t, batch.flushes, start)
	render.renderer_draw_text(r, "OOO", {150, 10}, BLUE)
	testing.expect_value(t, batch.flushes, start + 1)
	render.canvas_set_fill_style(cv, RED)
	render.canvas_fill_text(cv, "PP", {10, 90})
	testing.expect_value(t, batch.flushes, start + 2)
	render.canvas_clip(cv, rect_path({20, 0, 200, 240}))
	testing.expect_value(t, batch.flushes, start + 3)
	render.canvas_set_fill_style(cv, GREEN)
	render.canvas_fill_text(cv, "QQ", {25, 130})
	render.canvas_fill_text(cv, "RR", {25, 170})
	testing.expect_value(t, batch.flushes, start + 3)
	render.canvas_restore(cv)
	testing.expect_value(t, batch.flushes, start + 4)
	red, green, blue = box_of(r, 0), box_of(r, 1), box_of(r, 2)
	testing.expect(t, !pixel_box_empty(red) && red.x1 < 120)
	testing.expect(
		t,
		!pixel_box_empty(green) && green.x0 >= 10 && green.x1 < 120,
	)
	testing.expect(t, !pixel_box_empty(blue) && blue.x0 >= 150)
	no_gl_error(t)
}

// Other canvas draws submit queued text first, keeping the order.
@(test)
test_canvas_text_order :: proc(t: ^testing.T) {
	window: yg.Window
	if !gl_test_window_init(t, &window, "test_canvas_text_order") {
		return
	}
	defer yg.window_destroy(&window)
	r := window.renderer
	batch := &r.text.batch
	image := render.image_make(8, 8, context.temp_allocator)
	for i := 0; i < len(image.pixels); i += 4 {
		image.pixels[i + 2] = 255
		image.pixels[i + 3] = 255
	}
	tex, ok := render.renderer_create_texture(r, image)
	testing.expect(t, ok)
	defer render.texture_destroy(&tex)

	cv := begin_text(r, 24)
	start := batch.flushes
	render.canvas_fill_text(cv, "HHHH", {20, 20})
	testing.expect_value(t, batch.flushes, start)
	render.canvas_set_fill_style(cv, RED)
	render.canvas_fill(cv, rect_path({15, 15, 90, 35}))
	testing.expect_value(t, batch.flushes, start + 1)

	render.canvas_save(cv)
	render.canvas_clip(cv, rect_path({0, 0, 320, 240}))
	render.canvas_set_fill_style(cv, WHITE)
	render.canvas_fill_text(cv, "IIII", {120, 20})
	testing.expect_value(t, batch.flushes, start + 1)
	render.canvas_set_stroke_style(cv, GREEN)
	render.canvas_set_line_width(cv, 30)
	render.canvas_stroke(cv, line_path({115, 32}, {210, 32}))
	testing.expect_value(t, batch.flushes, start + 2)
	render.canvas_fill_text(cv, "JJJJ", {220, 20})
	testing.expect_value(t, batch.flushes, start + 2)
	render.canvas_draw_image(cv, tex, {215, 15, 80, 35})
	testing.expect_value(t, batch.flushes, start + 3)
	render.canvas_restore(cv)
	testing.expect_value(t, batch.flushes, start + 3)

	// gradient text over solid text
	render.canvas_set_fill_style(cv, GREEN)
	render.canvas_fill_text(cv, "KKKK", {20, 80})
	testing.expect_value(t, batch.flushes, start + 3)
	render.canvas_set_fill_style(cv, linear({20, 80}, {120, 80}, RED, RED))
	render.canvas_fill_text(cv, "KKKK", {20, 80})
	testing.expect_value(t, batch.flushes, start + 4)

	// shadowed text submits what came before
	render.canvas_set_fill_style(cv, WHITE)
	render.canvas_fill_text(cv, "MMMM", {140, 80})
	testing.expect_value(t, batch.flushes, start + 4)
	render.canvas_set_shadow(cv, {offset = {0, 50}, color = RED})
	render.canvas_set_fill_style(cv, GREEN)
	render.canvas_fill_text(cv, "NNNN", {140, 120})
	render.canvas_set_shadow(cv, {})
	testing.expect_value(t, batch.flushes, start + 5)
	render.renderer_flush(r)
	testing.expect_value(t, batch.flushes, start + 6)

	testing.expect(t, pixel_box_empty(bounds(15, 15, 90, 35, 2)))
	testing.expect(t, pixel_box_empty(bounds(115, 17, 95, 30, 2)))
	testing.expect(t, pixel_box_empty(bounds(215, 15, 80, 35, 0)))
	testing.expect(t, !pixel_box_empty(bounds(215, 15, 80, 35, 2)))
	buf := grab_frame(context.temp_allocator)
	red_top, green_leaked := 0, 0
	for y in 80 ..< 115 {
		for x in 20 ..< 120 {
			red := channel_at(buf, x, y, 0)
			green := channel_at(buf, x, y, 1)
			red_top += int(red > 200 && green < 20)
			green_leaked += int(green > 200 && red < 20)
		}
	}
	testing.expect(t, red_top > 0)
	testing.expect_value(t, green_leaked, 0)
	testing.expect(t, !pixel_box_empty(bounds(140, 120, 100, 35, 1)))
	testing.expect(t, !pixel_box_empty(bounds(140, 170, 100, 35, 0)))
	no_gl_error(t)
}
