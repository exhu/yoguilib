package gl_tests

// Textures, blending, readback and render targets.

import "core:testing"
import gl "vendor:OpenGL"

import yg "../../yoguilib"
import "../../yoguilib/render"

@(private = "file")
BLACK :: render.Color{0, 0, 0, 1}

@(private = "file")
pixel_of :: proc(img: render.Image, x, y: int) -> (p: [4]u8) {
	copy(p[:], img.pixels[(y * img.width + x) * 4:])
	return
}

@(private = "file")
near4 :: proc(p: [4]u8, r, g, b, a: int) -> bool {
	return near_pixel_rgba(p, r, g, b, a, 3)
}

// A `width` x `height` image with the given RGBA texels.
@(private = "file")
image_of :: proc(width, height: int, pixels: []u8) -> render.Image {
	img := render.image_make(width, height, context.temp_allocator)
	copy(img.pixels, pixels)
	return img
}

@(test)
test_draw_image_and_region :: proc(t: ^testing.T) {
	window: yg.Window
	if !gl_test_window_init(t, &window, "test_image") {
		return
	}
	defer yg.window_destroy(&window)
	r := window.renderer

	// red, green / blue, white
	img := image_of(
		2,
		2,
		{255, 0, 0, 255, 0, 255, 0, 255, 0, 0, 255, 255, 255, 255, 255, 255},
	)
	_, ok := render.renderer_create_texture(r, {})
	testing.expect(t, !ok)
	tex, created := render.renderer_create_texture(r, img)
	testing.expect(t, created && tex.id != 0)
	defer render.texture_destroy(&tex)
	testing.expect_value(t, [2]int{tex.width, tex.height}, [2]int{2, 2})

	// linear filtering bleeds a few levels from neighboring texels
	texel :: proc(x, y, r, g, b: int) -> bool {
		return near(x, y, r, g, b, 8)
	}

	render.renderer_clear_frame(r, BLACK)
	render.renderer_draw_image(r, tex, {0, 0, 100, 100})
	testing.expect(t, texel(25, 25, 255, 0, 0))
	testing.expect(t, texel(75, 25, 0, 255, 0))
	testing.expect(t, texel(25, 75, 0, 0, 255))
	testing.expect(t, texel(75, 75, 255, 255, 255))
	testing.expect(t, texel(150, 150, 0, 0, 0))

	// only the blue texel
	render.renderer_clear_frame(r, BLACK)
	render.renderer_draw_image_region(r, tex, {0, 0, 100, 100}, {0, 1, 1, 1})
	testing.expect(t, texel(50, 50, 0, 0, 255))
	testing.expect(t, texel(10, 90, 0, 0, 255))

	render.renderer_clear_frame(r, BLACK)
	render.renderer_draw_image(r, tex, {0, 0, 100, 100}, {1, 1, 1, 0.5})
	testing.expect(t, texel(25, 25, 128, 0, 0))
	testing.expect(t, texel(75, 75, 128, 128, 128))

	// an update re-uploads and resizes
	render.texture_update(&tex, image_of(1, 1, {0, 255, 0, 255}))
	testing.expect_value(t, [2]int{tex.width, tex.height}, [2]int{1, 1})
	render.renderer_clear_frame(r, BLACK)
	render.renderer_draw_image(r, tex, {0, 0, 100, 100})
	testing.expect(t, texel(25, 25, 0, 255, 0))
	testing.expect(t, texel(75, 75, 0, 255, 0))

	// zeroed and destroyed textures draw nothing
	render.renderer_clear_frame(r, BLACK)
	render.renderer_draw_image(r, {}, {0, 0, 100, 100})
	render.texture_destroy(&tex)
	render.texture_destroy(&tex)
	testing.expect_value(t, tex, render.Texture{})
	render.renderer_draw_image(r, tex, {0, 0, 100, 100})
	testing.expect(t, texel(50, 50, 0, 0, 0))
	testing.expect_value(t, gl.GetError(), gl.NO_ERROR)
}

// On a transparent target the alpha is `a`, not `a * a`, and premultiplied
// bottom-up textures draw like straight ones.
@(test)
test_blend_premultiplied :: proc(t: ^testing.T) {
	window: yg.Window
	if !gl_test_window_init(t, &window, "test_blend") {
		return
	}
	defer yg.window_destroy(&window)
	r := window.renderer

	rt, ok := render.renderer_create_render_target(r, 320, 240)
	testing.expect(t, ok)
	defer render.render_target_destroy(&rt)
	render.renderer_begin_target(r, &rt)
	render.renderer_fill_rect(r, {0, 0, 50, 50}, {1, 0, 0, 0.5})
	testing.expect(t, near4(read_at(25, 25), 128, 0, 0, 128))
	render.renderer_fill_rect(r, {60, 0, 50, 50}, {0, 1, 0, 1})
	testing.expect(t, near4(read_at(85, 25), 0, 255, 0, 255))
	render.renderer_fill_rect(r, {60, 0, 50, 50}, {1, 0, 0, 0.5})
	testing.expect(t, near4(read_at(85, 25), 128, 128, 0, 255))
	testing.expect(t, near4(read_at(200, 200), 0, 0, 0, 0))

	// red a=128, green / blue, white a=64
	straight, _ := render.renderer_create_texture(
		r,
		image_of(
			2,
			2,
			{
				255,
				0,
				0,
				128,
				0,
				255,
				0,
				255,
				0,
				0,
				255,
				255,
				255,
				255,
				255,
				64,
			},
		),
	)
	defer render.texture_destroy(&straight)
	// its twin: bottom row first, rgb multiplied by alpha
	twin, _ := render.renderer_create_texture(
		r,
		image_of(
			2,
			2,
			{0, 0, 255, 255, 64, 64, 64, 64, 128, 0, 0, 128, 0, 255, 0, 255},
		),
	)
	defer render.texture_destroy(&twin)
	twin.premultiplied = true
	twin.bottom_up = true

	testing.expect_value(
		t,
		render.texture_uv(twin, {0, 0, 2, 2}),
		render.Rect{0, 1, 1, -1},
	)
	testing.expect_value(
		t,
		render.texture_uv(straight, {0, 1, 1, 1}),
		render.Rect{0, 0.5, 0.5, 0.5},
	)

	Pass :: struct {
		tint, clear: render.Color,
	}
	opaque := render.WHITE
	half := render.Color{1, 0.5, 1, 0.5}
	blue_gray := render.Color{0.2, 0.4, 0.6, 1}
	passes := []Pass {
		{opaque, {}},
		{half, {}},
		{opaque, blue_gray},
		{half, blue_gray},
	}
	centers := [4][2]int{{25, 25}, {75, 25}, {25, 75}, {75, 75}}
	for pass in passes {
		render.renderer_clear_frame(r, pass.clear)
		render.renderer_draw_image(r, straight, {0, 0, 100, 100}, pass.tint)
		render.renderer_draw_image(r, twin, {100, 0, 100, 100}, pass.tint)
		for c in centers {
			a := read_at(c.x, c.y)
			b := read_at(c.x + 100, c.y)
			testing.expect(
				t,
				near4(b, int(a[0]), int(a[1]), int(a[2]), int(a[3])),
			)
		}
	}
	render.renderer_clear_frame(r, {})
	render.renderer_draw_image(r, straight, {0, 0, 100, 100})
	testing.expect(t, near4(read_at(25, 25), 128, 0, 0, 128))

	// a region of a bottom-up texture uses top-left source pixels: blue
	render.renderer_clear_frame(r, BLACK)
	render.renderer_draw_image_region(r, twin, {0, 0, 100, 100}, {0, 1, 1, 1})
	testing.expect(t, near4(read_at(50, 50), 0, 0, 255, 255))

	render.renderer_end_target(r)
	testing.expect_value(t, gl.GetError(), gl.NO_ERROR)
}

@(test)
test_read_pixels :: proc(t: ^testing.T) {
	window: yg.Window
	if !gl_test_window_init(t, &window, "test_readback") {
		return
	}
	defer yg.window_destroy(&window)
	r := window.renderer

	render.renderer_clear_frame(r, BLACK)
	render.renderer_fill_rect(r, {0, 0, 10, 10}, {1, 0, 0, 1})
	red := [4]u8{255, 0, 0, 255}
	black := [4]u8{0, 0, 0, 255}

	frame, ok := render.renderer_capture_frame(r, context.temp_allocator)
	testing.expect(t, ok)
	testing.expect_value(
		t,
		[2]int{frame.width, frame.height},
		[2]int{320, 240},
	)
	// rows are top-down
	testing.expect_value(t, pixel_of(frame, 0, 0), red)
	testing.expect_value(t, pixel_of(frame, 319, 239), black)

	part, part_ok := render.renderer_read_pixels(r, -5, -5, 20, 20)
	defer render.image_destroy(&part)
	testing.expect(t, part_ok)
	testing.expect_value(t, [2]int{part.width, part.height}, [2]int{15, 15})
	testing.expect_value(t, pixel_of(part, 0, 0), red)
	testing.expect_value(t, pixel_of(part, 12, 12), black)

	edge, edge_ok := render.renderer_read_pixels(r, 310, 230, 50, 50)
	defer render.image_destroy(&edge)
	testing.expect(t, edge_ok)
	testing.expect_value(t, [2]int{edge.width, edge.height}, [2]int{10, 10})

	_, ok = render.renderer_read_pixels(r, 0, 0, 0, 10)
	testing.expect(t, !ok)
	_, ok = render.renderer_read_pixels(r, 400, 0, 10, 10)
	testing.expect(t, !ok)
	_, ok = render.renderer_read_pixels(r, 0, -20, 10, 10)
	testing.expect(t, !ok)
	testing.expect_value(t, gl.GetError(), gl.NO_ERROR)
}

@(test)
test_render_target_and_state :: proc(t: ^testing.T) {
	window: yg.Window
	if !gl_test_window_init(t, &window, "test_target") {
		return
	}
	defer yg.window_destroy(&window)
	r := window.renderer

	rt, ok := render.renderer_create_render_target(r, 40, 30)
	testing.expect(t, ok && render.render_target_is_valid(rt))
	defer render.render_target_destroy(&rt)
	testing.expect_value(t, rt.samples, 0)
	testing.expect_value(
		t,
		rt.texture,
		render.Texture{rt.texture.id, 40, 30, true, true, true},
	)
	testing.expect(t, !render.renderer_in_target(r))

	// half transparent red in the top half reads back straight
	render.renderer_begin_target(r, &rt)
	testing.expect(t, render.renderer_in_target(r) && rt.active)
	testing.expect_value(
		t,
		[2]int{r.pixel_width, r.pixel_height},
		[2]int{40, 30},
	)
	testing.expect(t, render.renderer_is_target_texture(r, rt.texture.id))
	render.renderer_fill_rect(r, {0, 0, 40, 15}, {1, 0, 0, 0.5})
	render.renderer_end_target(r)
	testing.expect(t, !render.renderer_in_target(r) && !rt.active)
	testing.expect(t, !render.renderer_is_target_texture(r, rt.texture.id))
	img, _ := render.renderer_target_to_image(r, &rt, context.temp_allocator)
	testing.expect_value(t, [2]int{img.width, img.height}, [2]int{40, 30})
	testing.expect(t, near4(pixel_of(img, 5, 5), 255, 0, 0, 128))
	testing.expect(t, near4(pixel_of(img, 35, 14), 255, 0, 0, 128))
	testing.expect(t, near4(pixel_of(img, 5, 25), 0, 0, 0, 0))

	// framebuffer, viewport, scissor, clear color and clips are restored
	render.renderer_clear_frame(r, BLACK)
	render.renderer_push_clip(r, {10, 10, 50, 50})
	render.renderer_begin_target(r, &rt)
	testing.expect(t, !gl.IsEnabled(gl.SCISSOR_TEST))
	// not clipped inside the target
	render.renderer_fill_rect(r, {0, 0, 40, 30}, {0, 1, 0, 1})
	render.renderer_end_target(r)
	framebuffer: i32
	gl.GetIntegerv(gl.FRAMEBUFFER_BINDING, &framebuffer)
	testing.expect_value(t, framebuffer, 0)
	viewport, box: [4]i32
	gl.GetIntegerv(gl.VIEWPORT, &viewport[0])
	testing.expect_value(t, viewport, [4]i32{0, 0, 320, 240})
	testing.expect_value(t, r.pixel_width, 320)
	testing.expect(t, gl.IsEnabled(gl.SCISSOR_TEST))
	gl.GetIntegerv(gl.SCISSOR_BOX, &box[0])
	testing.expect_value(
		t,
		box,
		render.scissor_box({10, 10, 50, 50}, 320, 240, 1),
	)
	clear_color: [4]f32
	gl.GetFloatv(gl.COLOR_CLEAR_VALUE, &clear_color[0])
	testing.expect_value(t, clear_color, [4]f32{0, 0, 0, 1})
	render.renderer_fill_rect(r, {0, 0, 320, 240}, render.WHITE)
	testing.expect(t, near4(read_at(20, 20), 255, 255, 255, 255))
	testing.expect(t, near4(read_at(100, 100), 0, 0, 0, 255))
	render.renderer_pop_clip(r)
	img, _ = render.renderer_target_to_image(r, &rt, context.temp_allocator)
	testing.expect(t, near4(pixel_of(img, 0, 0), 0, 255, 0, 255))
	testing.expect(t, near4(pixel_of(img, 39, 29), 0, 255, 0, 255))
	testing.expect_value(t, gl.GetError(), gl.NO_ERROR)
}

@(test)
test_render_target_nesting_and_msaa :: proc(t: ^testing.T) {
	window: yg.Window
	if !gl_test_window_init(t, &window, "test_nesting") {
		return
	}
	defer yg.window_destroy(&window)
	r := window.renderer

	rt, _ := render.renderer_create_render_target(r, 40, 30)
	defer render.render_target_destroy(&rt)
	inner, _ := render.renderer_create_render_target(r, 20, 20)
	defer render.render_target_destroy(&inner)
	ms, ok := render.renderer_create_render_target(r, 40, 30, true)
	testing.expect(t, ok)
	defer render.render_target_destroy(&ms)

	// the inner target drawn into the outer one, which has a clip
	render.renderer_begin_target(r, &rt)
	render.renderer_push_clip(r, {0, 0, 30, 30})
	render.renderer_begin_target(r, &inner)
	testing.expect_value(t, r.pixel_width, 20)
	testing.expect(t, render.renderer_is_target_texture(r, rt.texture.id))
	render.renderer_fill_rect(r, {0, 0, 20, 10}, {1, 0, 0, 1})
	render.renderer_end_target(r)
	testing.expect_value(t, r.pixel_width, 40)
	testing.expect(t, render.renderer_in_target(r))
	testing.expect_value(
		t,
		render.renderer_clip_rect(r),
		render.Rect{0, 0, 30, 30},
	)
	render.renderer_draw_image(r, inner.texture, {0, 0, 20, 20})
	render.renderer_end_target(r)
	img, _ := render.renderer_target_to_image(r, &rt, context.temp_allocator)
	testing.expect(t, near4(pixel_of(img, 5, 5), 255, 0, 0, 255))
	testing.expect(t, near4(pixel_of(img, 5, 15), 0, 0, 0, 0))
	testing.expect(t, near4(pixel_of(img, 30, 5), 0, 0, 0, 0))

	// MSAA and plain: same interior, only the MSAA edge has partial alpha.
	// A clip left pushed inside the pass does not clip the resolve.
	partial :: proc(img: render.Image) -> bool {
		for i := 3; i < len(img.pixels); i += 4 {
			if img.pixels[i] > 0 && img.pixels[i] < 255 {
				return true
			}
		}
		return false
	}
	for target in ([]^render.Render_Target{&rt, &ms}) {
		render.renderer_begin_target(r, target)
		render.renderer_push_clip(r, {0, 0, 40, 30})
		render.renderer_draw_line(r, {0, 0}, {40, 30}, 10, render.WHITE)
		render.renderer_push_clip(r, {0, 0, 1, 1})
		render.renderer_end_target(r)
		testing.expect(t, !gl.IsEnabled(gl.SCISSOR_TEST))
		img, _ = render.renderer_target_to_image(
			r,
			target,
			context.temp_allocator,
		)
		testing.expect(t, near4(pixel_of(img, 20, 15), 255, 255, 255, 255))
		testing.expect(t, near4(pixel_of(img, 36, 3), 0, 0, 0, 0))
		testing.expect_value(t, partial(img), target.samples > 0)
	}

	// drawn onto an opaque window there is no dark fringe
	render.renderer_begin_target(r, &rt)
	render.renderer_fill_rect(r, {0, 0, 20, 30}, {1, 1, 1, 0.5})
	render.renderer_fill_rect(r, {20, 0, 20, 30}, {1, 0, 0, 0.5})
	render.renderer_end_target(r)
	render.renderer_clear_frame(r, BLACK)
	render.renderer_draw_image(r, rt.texture, {100, 100, 40, 30})
	testing.expect(t, near4(read_at(110, 115), 128, 128, 128, 255))
	testing.expect(t, near4(read_at(130, 115), 128, 0, 0, 255))
	// a half tint halves the premultiplied color
	render.renderer_clear_frame(r, BLACK)
	render.renderer_draw_image(
		r,
		rt.texture,
		{100, 100, 40, 30},
		{1, 1, 1, 0.5},
	)
	testing.expect(t, near4(read_at(110, 115), 64, 64, 64, 255))
	testing.expect_value(t, gl.GetError(), gl.NO_ERROR)
}

@(test)
test_render_target_resize_and_limits :: proc(t: ^testing.T) {
	window: yg.Window
	if !gl_test_window_init(t, &window, "test_resize") {
		return
	}
	defer yg.window_destroy(&window)
	r := window.renderer
	zero: f32
	nan := zero / zero
	inf := max(f32) * 2
	resize :: render.renderer_resize_render_target

	rt, _ := render.renderer_create_render_target(r, 40, 30)
	defer render.render_target_destroy(&rt)
	before := rt.texture.id
	// the same pixel size keeps the texture
	testing.expect(t, resize(r, &rt, 39.5, 29.2))
	testing.expect_value(t, rt.texture.id, before)
	testing.expect_value(t, rt.texture.width, 40)
	testing.expect(t, resize(r, &rt, 64, 48))
	testing.expect_value(
		t,
		[2]int{rt.texture.width, rt.texture.height},
		[2]int{64, 48},
	)
	limit := f32(r.max_target_size)
	testing.expect(t, !resize(r, &rt, nan, 10))
	testing.expect(t, !resize(r, &rt, 1e30, 16))
	testing.expect(t, !resize(r, &rt, limit + 1, 16))
	testing.expect_value(t, rt.texture.width, 64)

	for size in ([][2]f32{{0, 10}, {inf, 10}, {10, 1e30}, {limit + 1, 10}}) {
		_, ok := render.renderer_create_render_target(r, size.x, size.y, true)
		testing.expect(t, !ok)
	}

	yg.window_set_display_scaling(&window, 1.5)
	tiny, ok := render.renderer_create_render_target(r, 0.1, 11)
	testing.expect(t, ok)
	testing.expect_value(
		t,
		[2]int{tiny.texture.width, tiny.texture.height},
		[2]int{1, 17},
	)
	render.render_target_destroy(&tiny)
	render.render_target_destroy(&tiny)
	testing.expect(t, !render.render_target_is_valid(tiny))
	testing.expect_value(t, tiny.texture.id, 0)
	_, ok = render.renderer_target_to_image(r, &tiny)
	testing.expect(t, !ok)
	// a destroyed target may be resized into a new one
	testing.expect(t, resize(r, &tiny, 4, 4))
	testing.expect_value(t, tiny.texture.width, 6)
	render.render_target_destroy(&tiny)
	testing.expect_value(t, gl.GetError(), gl.NO_ERROR)
}
