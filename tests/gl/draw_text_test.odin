package gl_tests

// Pixel tests of the renderer's text procs.

import "core:fmt"
import "core:mem"
import "core:strings"
import "core:testing"
import gl "vendor:OpenGL"
import sdl "vendor:sdl3"
import "vendor:sdl3/ttf"

import yg "../../yoguilib"
import "../../yoguilib/render"

@(private = "file")
BLACK :: render.Color{0, 0, 0, 1}
@(private = "file")
WHITE :: render.Color{1, 1, 1, 1}

// Pixels of a logic rect whose channel `c` exceeds 100, at scaling 1.
@(private = "file")
lit :: proc(r: ^render.Renderer, x, y, w, h: int, c := 0) -> (n: int) {
	image, ok := render.renderer_read_pixels(
		r,
		x,
		y,
		w,
		h,
		context.temp_allocator,
	)
	assert(ok)
	for i := 0; i < len(image.pixels); i += 4 {
		if image.pixels[i + c] > 100 {
			n += 1
		}
	}
	return
}

@(test)
test_draw_and_measure_text :: proc(t: ^testing.T) {
	window: yg.Window
	if !gl_test_window_init(t, &window, "test_draw_text") {
		return
	}
	defer yg.window_destroy(&window)
	r := window.renderer
	f := open_default_font(16)
	defer render.font_destroy(f)

	testing.expect_value(
		t,
		render.renderer_measure_text(r, "", f),
		render.Point{},
	)
	short := render.renderer_measure_text(r, "Hi", f)
	long := render.renderer_measure_text(r, "Hello World!", f)
	testing.expect(t, short.x > 0 && short.y > 0 && long.x > short.x)
	testing.expect_value(
		t,
		render.renderer_measure_text_by_name(r, "Hi", 16),
		short,
	)

	// colors
	render.renderer_clear_frame(r, BLACK)
	render.renderer_draw_text(r, "ABC", {20, 30}, WHITE, f)
	testing.expect(t, lit(r, 20, 30, 40, 24) > 0)
	render.renderer_clear_frame(r, BLACK)
	render.renderer_draw_text(r, "ABC", {20, 30}, {0, 1, 0, 1}, f)
	testing.expect(t, lit(r, 20, 30, 40, 24, 1) > 0)
	testing.expect_value(t, lit(r, 20, 30, 40, 24, 0), 0)
	testing.expect_value(t, lit(r, 20, 30, 40, 24, 2), 0)

	// the default font
	render.renderer_clear_frame(r, BLACK)
	render.renderer_draw_text(r, "DefaultFont", {10, 10})
	testing.expect(t, lit(r, 10, 10, 80, 20) > 0)
	d := render.renderer_default_font(r)
	testing.expect_value(t, d.size, render.DEFAULT_FONT_PT_SIZE)

	// by name
	render.renderer_clear_frame(r, BLACK)
	render.renderer_draw_text_by_name(r, "ABC", {10, 10}, WHITE, 20)
	testing.expect(t, lit(r, 10, 10, 50, 30) > 0)

	// clipped away
	render.renderer_clear_frame(r, BLACK)
	render.renderer_push_clip(r, {0, 0, 10, 10})
	render.renderer_draw_text(r, "Clipped", {50, 50}, WHITE, f)
	render.renderer_pop_clip(r)
	testing.expect_value(t, lit(r, 50, 50, 60, 20), 0)

	// an outline run is larger than the fill
	render.renderer_clear_frame(r, BLACK)
	render.renderer_draw_text(r, "O", {10, 10}, WHITE, f)
	fill := lit(r, 0, 0, 60, 60)
	render.renderer_clear_frame(r, BLACK)
	ring := render.renderer_text_run(r, "O", f, 3)
	render.renderer_draw_text_run(r, ring, {10, 10}, WHITE)
	testing.expect(t, lit(r, 0, 0, 60, 60) > fill)
	testing.expect_value(t, gl.GetError(), gl.NO_ERROR)
}

@(test)
test_text_scaling :: proc(t: ^testing.T) {
	window: yg.Window
	if !gl_test_window_init(t, &window, "test_text_scaling") {
		return
	}
	defer yg.window_destroy(&window)
	r := window.renderer

	d := render.renderer_default_font(r)
	height := render.font_height(d)
	unscaled := render.renderer_measure_text(r, "Scaled text")

	// the managed font is resized in place, its logic size stays
	yg.window_set_units_scaling(&window, 2)
	testing.expect(t, render.renderer_default_font(r) == d)
	testing.expect_value(t, d.size, 11)
	testing.expect_value(t, render.font_scaled_size(d), 22)
	testing.expect(t, render.font_height(d) > height)
	scaled := render.renderer_measure_text(r, "Scaled text")
	testing.expect(t, abs(scaled.x - unscaled.x) <= unscaled.x * 0.1)

	render.renderer_clear_frame(r, BLACK)
	render.renderer_draw_text(r, "ABC", {10, 10})
	render.renderer_flush(r)
	testing.expect(t, !pixel_box_empty(bounds(20, 20, 60, 40, 0)))
	testing.expect(t, pixel_box_empty(bounds(0, 0, 320, 19, 0)))

	yg.window_set_display_scaling(&window, 1.5)
	testing.expect_value(t, render.font_scaled_size(d), 33)

	data := render.DEFAULT_FONT
	own := render.renderer_create_font(r, data, 14)
	defer render.font_destroy(own)
	testing.expect_value(t, render.font_scaled_size(own), 42)
	render.renderer_set_default_font(r, own)
	yg.window_set_units_scaling(&window, 1)
	testing.expect(t, render.renderer_default_font(r) == own)
	testing.expect_value(t, render.font_scaled_size(own), 21)
	render.renderer_set_default_font(r, nil)
	testing.expect(t, render.renderer_default_font(r) == d)

	// the position is snapped to whole pixels
	render.renderer_clear_frame(r, BLACK)
	render.renderer_draw_text(r, "H", {10.2, 10})
	render.renderer_flush(r)
	first := grab_frame(context.temp_allocator)
	render.renderer_clear_frame(r, BLACK)
	render.renderer_draw_text(r, "H", {10, 10})
	render.renderer_flush(r)
	second := grab_frame(context.temp_allocator)
	testing.expect(t, string(first) == string(second))
}

@(test)
test_text_batching :: proc(t: ^testing.T) {
	window: yg.Window
	if !gl_test_window_init(t, &window, "test_text_batching") {
		return
	}
	defer yg.window_destroy(&window)
	r := window.renderer
	b := &r.text.batch
	data := render.DEFAULT_FONT
	render.renderer_register_font_memory(r, "Alt", data)
	testing.expect(t, render.renderer_has_font(r, "Alt"))

	// fonts, sizes and colors share one batch
	render.renderer_clear_frame(r, BLACK)
	render.renderer_draw_text_by_name(r, "Red", {10, 10}, {1, 0, 0, 1}, 11)
	render.renderer_draw_text_by_name(r, "Green", {10, 40}, {0, 1, 0, 1}, 18)
	blue := render.Color{0, 0, 1, 1}
	render.renderer_draw_text_by_name(r, "Blue", {10, 80}, blue, 24, "Alt")
	testing.expect_value(t, b.flushes, 0)
	render.renderer_flush(r)
	testing.expect_value(t, b.flushes, 1)
	testing.expect_value(t, b.flushed_quads, 12)
	testing.expect(t, lit(r, 10, 10, 60, 20, 0) > 0)
	testing.expect(t, lit(r, 10, 40, 60, 25, 1) > 0)
	testing.expect(t, lit(r, 10, 80, 60, 30, 2) > 0)

	// a shape between two texts submits the first: it covers it, the
	// second text covers the shape
	render.renderer_clear_frame(r, BLACK)
	render.renderer_draw_text_by_name(r, "HHHH", {10, 20}, WHITE, 24)
	flushes := b.flushes
	render.renderer_fill_rect(r, {0, 0, 100, 70}, {0, 0, 1, 1})
	testing.expect_value(t, b.flushes, flushes + 1)
	green := render.Color{0, 1, 0, 1}
	render.renderer_draw_text_by_name(r, "IIII", {10, 20}, green, 24)
	testing.expect_value(t, b.flushes, flushes + 1)
	testing.expect_value(t, lit(r, 10, 20, 80, 35, 0), 0)
	testing.expect(t, lit(r, 10, 20, 80, 35, 1) > 0)
	testing.expect_value(t, b.flushes, flushes + 2)

	// only a changed scissor box flushes
	render.renderer_clear_frame(r, BLACK)
	flushes = b.flushes
	render.renderer_push_clip(r, {0, 0, 200, 200})
	render.renderer_draw_text(r, "A", {10, 10})
	render.renderer_push_clip(r, {0, 0, 250, 250})
	render.renderer_draw_text(r, "B", {30, 10})
	render.renderer_pop_clip(r)
	render.renderer_draw_text(r, "C", {50, 10})
	testing.expect_value(t, b.flushes, flushes)
	render.renderer_push_clip(r, {10, 10, 100, 100})
	testing.expect_value(t, b.flushes, flushes + 1)
	render.renderer_draw_text(r, "D", {20, 40})
	render.renderer_pop_clip(r)
	testing.expect_value(t, b.flushes, flushes + 2)
	render.renderer_draw_text(r, "E", {70, 10})
	render.renderer_pop_clip(r)
	testing.expect_value(t, b.flushes, flushes + 3)

	// a run which does not fit starts a new batch
	long := strings.repeat("x", 1500, context.temp_allocator)
	flushes = b.flushes
	quads := b.flushed_quads
	render.renderer_draw_text(r, long, {0, 100})
	render.renderer_draw_text(r, long, {0, 120})
	testing.expect_value(t, b.flushes, flushes + 1)
	testing.expect_value(t, b.flushed_quads, quads + 1500)
	// and a longer one than a batch is split
	huge := strings.repeat("y", 5000, context.temp_allocator)
	render.renderer_draw_text(r, huge, {0, 140})
	render.renderer_flush(r)
	testing.expect_value(t, b.flushed_quads, quads + 8000)

	// registering a name again drops its runs; the queued quads stay
	render.renderer_draw_text_by_name(r, "Alt", {10, 10}, WHITE, 12, "Alt")
	runs := len(r.text.cache.entries)
	render.renderer_register_font_memory(r, "Alt", data)
	testing.expect_value(t, b.quads, 3)
	testing.expect(t, len(r.text.cache.entries) < runs)
	testing.expect_value(t, gl.GetError(), gl.NO_ERROR)
}

@(test)
test_text_atlas_reset :: proc(t: ^testing.T) {
	window: yg.Window
	if !gl_test_window_init(t, &window, "test_text_reset") {
		return
	}
	defer yg.window_destroy(&window)
	r := window.renderer
	b := &r.text.batch

	render.renderer_clear_frame(r, BLACK)
	render.renderer_draw_text_by_name(r, "ABC", {10, 10}, WHITE, 16)
	size := r.text.cache.atlas.size
	testing.expect_value(t, size, 512)
	testing.expect_value(t, b.flushes, 0)
	for i in 0 ..< 40 {
		text := fmt.tprintf("G%dWXYZQMRK", i)
		render.renderer_draw_text_by_name(
			r,
			text,
			{10, 90},
			{0, 1, 0, 1},
			90 + f32(i),
		)
		if r.text.cache.atlas.size > size {
			break
		}
	}
	testing.expect(t, r.text.cache.atlas.size > size)
	testing.expect(t, b.flushes >= 1)
	// the text queued before the growth is intact
	testing.expect(t, lit(r, 10, 10, 60, 25, 0) > 0)

	render.renderer_clear_frame(r, BLACK)
	render.renderer_draw_text_by_name(r, "DEF", {10, 10}, WHITE, 16)
	flushes := b.flushes
	render.glyph_atlas_clear(&r.text.cache.atlas)
	testing.expect_value(t, b.flushes, flushes + 1)
	testing.expect(t, lit(r, 10, 10, 60, 25) > 0)

	render.renderer_draw_text_by_name(r, "GHI", {10, 40}, WHITE, 16)
	render.renderer_clear_text_cache(r)
	testing.expect_value(t, b.flushes, flushes + 2)
	testing.expect_value(t, r.text.cache.atlas.texture, 0)
	testing.expect(t, lit(r, 10, 40, 60, 25) > 0)
	render.renderer_draw_text_by_name(r, "JKL", {10, 70}, WHITE, 16)
	testing.expect(t, lit(r, 10, 70, 60, 25) > 0)
	testing.expect_value(t, gl.GetError(), gl.NO_ERROR)
}

@(test)
test_text_in_render_target :: proc(t: ^testing.T) {
	window: yg.Window
	if !gl_test_window_init(t, &window, "test_text_target") {
		return
	}
	defer yg.window_destroy(&window)
	r := window.renderer
	b := &r.text.batch
	rt, ok := render.renderer_create_render_target(r, 100, 60)
	testing.expect(t, ok)
	defer render.render_target_destroy(&rt)

	render.renderer_clear_frame(r, BLACK)
	render.renderer_draw_text(r, "Main", {10, 100})
	frame := r.text.cache.frame_start
	render.renderer_begin_target(r, &rt)
	testing.expect_value(t, b.flushes, 1)
	// a clear in a target starts no frame of the cache
	testing.expect_value(t, r.text.cache.frame_start, frame)
	render.renderer_draw_text(r, "RT", {10, 10}, {0, 1, 0, 1})
	render.renderer_end_target(r)
	testing.expect_value(t, b.flushes, 2)

	render.renderer_clear_frame(r, BLACK)
	render.renderer_draw_image(r, rt.texture, {0, 0, 100, 60})
	testing.expect(t, lit(r, 10, 10, 30, 20, 1) > 0)
	testing.expect_value(t, lit(r, 10, 10, 30, 20, 0), 0)
}

// Glyph quads of the atlas match SDL_ttf's own rendering of the string.
@(test)
test_text_matches_sdl_ttf :: proc(t: ^testing.T) {
	window: yg.Window
	if !gl_test_window_init(t, &window, "test_text_oracle") {
		return
	}
	defer yg.window_destroy(&window)
	r := window.renderer
	f := render.renderer_font_at_scale(r, 14, "", 1)
	text := "Hello, Ag"

	render.renderer_clear_frame(r, BLACK)
	render.renderer_draw_text(r, text, {10, 10}, WHITE, f)
	render.renderer_flush(r)
	glyphs := grab_frame(context.temp_allocator)

	blended := ttf.RenderText_Blended(
		f.handle,
		raw_data(text),
		len(text),
		{255, 255, 255, 255},
	)
	defer sdl.DestroySurface(blended)
	surface := sdl.ConvertSurface(blended, .RGBA32)
	defer sdl.DestroySurface(surface)
	image, ok := render.image_from_surface(surface, context.temp_allocator)
	testing.expect(t, ok)
	texture, created := render.renderer_create_texture(r, image)
	testing.expect(t, created)
	defer render.texture_destroy(&texture)
	render.renderer_clear_frame(r, BLACK)
	render.renderer_draw_image(
		r,
		texture,
		{10, 10, f32(image.width), f32(image.height)},
	)
	whole := grab_frame(context.temp_allocator)

	difference, count := 0, 0
	for v, i in glyphs {
		difference = max(difference, abs(int(v) - int(whole[i])))
		count += int(i % 4 == 0 && v > 60)
	}
	testing.expect(t, count > 50)
	testing.expect(t, difference <= 2)

	// many strings in one frame: one atlas growth at most
	render.renderer_clear_frame(r, BLACK)
	texture_name := r.text.cache.atlas.texture
	changes := 0
	for i in 0 ..< 600 {
		s := fmt.tprintf("str%d", i)
		pos := render.Point{f32(i % 20) * 15, f32(i / 20) * 7}
		render.renderer_draw_text(r, s, pos, WHITE, f)
		if r.text.cache.atlas.texture != texture_name {
			texture_name = r.text.cache.atlas.texture
			changes += 1
		}
	}
	testing.expect(t, changes <= 1)
	testing.expect_value(t, gl.GetError(), gl.NO_ERROR)
}

@(test)
test_draw_fallback_text :: proc(t: ^testing.T) {
	window: yg.Window
	if !gl_test_window_init(t, &window, "test_draw_fallback") {
		return
	}
	defer yg.window_destroy(&window)
	r := window.renderer
	fonts: Fake_Fonts
	render.renderer_set_font_finder(r, fake_fonts_finder(&fonts))
	f := render.renderer_font(r, 32)

	// the missing glyph box has far fewer pixels than the character
	render.renderer_clear_frame(r, BLACK)
	render.renderer_draw_text(r, "\uD55C", {10, 10}, WHITE, f)
	box := lit(r, 0, 0, 100, 80)
	render.renderer_clear_frame(r, BLACK)
	render.renderer_draw_text(r, "\u8A9E", {10, 10}, WHITE, f)
	glyph := lit(r, 0, 0, 100, 80)
	testing.expect(t, glyph > box && glyph > 100)
	testing.expect_value(t, gl.GetError(), gl.NO_ERROR)
}

// Repeated frames of the same texts allocate nothing.
@(test)
test_text_steady_state :: proc(t: ^testing.T) {
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)

	gl_test_use_offscreen()
	window: yg.Window
	ok := yg.window_init(
		&window,
		"test_text_steady",
		TEST_WIDTH,
		TEST_HEIGHT,
		allocator = mem.tracking_allocator(&track),
	)
	if !testing.expect(t, ok) {
		return
	}
	defer yg.window_destroy(&window)
	r := window.renderer

	frame :: proc(r: ^render.Renderer) {
		render.renderer_clear_frame(r, BLACK)
		render.renderer_draw_text_by_name(r, "One", {10, 10}, WHITE, 12)
		render.renderer_draw_text_by_name(r, "Two", {10, 35}, WHITE, 18)
		render.renderer_draw_text(r, "Three", {10, 65})
		render.renderer_flush(r)
	}
	for _ in 0 ..< 3 {
		frame(r)
	}
	count := track.total_allocation_count
	for _ in 0 ..< 50 {
		frame(r)
	}
	testing.expect_value(t, track.total_allocation_count, count)
}
