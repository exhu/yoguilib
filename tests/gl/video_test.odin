package gl_tests

// Video textures: every pixel format, odd sizes, padded pitches,
// orientation, reallocation, frame release and no-op cases.

import "core:testing"
import gl "vendor:OpenGL"

import yg "../../yoguilib"
import "../../yoguilib/render"
import "../../yoguilib/video"

@(private = "file")
BLACK :: render.Color{0, 0, 0, 1}
@(private = "file")
BLUE :: render.Color{0, 0, 1, 1}

// A frame with one color in the top and one in the bottom half.
@(private = "file")
Frame_Spec :: struct {
	format:        video.Pixel_Format,
	width, height: int,
	// Y, U, V (or R, G, B, A) of rows `< height / 2`, and of the others.
	top, bottom:   [4]u8,
	// Garbage bytes after each row (a multiple of 4).
	pad:           int,
}

// Builds the frame in the temp allocator; its release counts into `released`.
@(private = "file")
build_frame :: proc(s: Frame_Spec, released: ^int) -> video.Frame {
	f := video.Frame {
		format = s.format,
		width  = s.width,
		height = s.height,
		pts_us = 1000,
	}
	for i in 0 ..< video.pixel_format_plane_count(s.format) {
		w, h := video.pixel_format_plane_size(s.format, i, s.width, s.height)
		bpp := video.pixel_format_bytes_per_pixel(s.format, i)
		pitch := w * bpp + s.pad
		data := make([]u8, pitch * h, context.temp_allocator)
		for &b in data {
			b = 0xA5
		}
		for row in 0 ..< h {
			chroma := i > 0 && s.format != .Rgba8
			luma_row := row * 2 if chroma else row
			c := s.top if luma_row < s.height / 2 else s.bottom
			dst := data[row * pitch:]
			for x in 0 ..< w {
				switch s.format {
				case .Rgba8:
					copy(dst[x * 4:], c[:])
				case .I420:
					dst[x] = c[i]
				case .Nv12:
					if i == 0 {
						dst[x] = c[0]
					} else {
						dst[x * 2] = c[1]
						dst[x * 2 + 1] = c[2]
					}
				}
			}
		}
		f.planes[i] = {raw_data(data), pitch}
	}
	f.release = proc(ctx: rawptr) {
		(^int)(ctx)^ += 1
	}
	f.release_ctx = released
	return f
}

// Presents `s` (checking the single release) and draws it 1:1 at (10, 10)
// over blue.
@(private = "file")
present_and_draw :: proc(
	t: ^testing.T,
	r: ^render.Renderer,
	vt: ^render.Video_Texture,
	s: Frame_Spec,
	loc := #caller_location,
) {
	released := 0
	f := build_frame(s, &released)
	render.video_texture_present(vt, &f)
	testing.expect_value(t, released, 1, loc = loc)
	testing.expect(t, f.release == nil && f.planes[0].data == nil, loc = loc)
	render.renderer_clear_frame(r, BLUE)
	size := [2]f32{f32(s.width), f32(s.height)}
	render.renderer_draw_video(
		r,
		vt^,
		{10, 10, size.x, size.y},
		{0, 0, size.x, size.y},
	)
}

// Every pixel of the `w` x `h` rect at (10, 10) is (cr, cg, cb) +-3.
@(private = "file")
rect_is :: proc(w, h: int, cr, cg, cb: int) -> bool {
	for y in 0 ..< h {
		for x in 0 ..< w {
			if !near(10 + x, 10 + y, cr, cg, cb, 3) {
				return false
			}
		}
	}
	return true
}

@(test)
test_video_yuv_colors :: proc(t: ^testing.T) {
	window: yg.Window
	if !gl_test_window_init(t, &window, "test_video_yuv") {
		return
	}
	defer yg.window_destroy(&window)
	r := window.renderer
	vt: render.Video_Texture
	defer render.video_texture_destroy(&vt)

	Case :: struct {
		yuv: [4]u8,
		rgb: [3]int,
	}
	cases := []Case {
		{{235, 128, 128, 0}, {255, 255, 255}},
		{{16, 128, 128, 0}, {0, 0, 0}},
		{{63, 102, 240, 0}, {255, 0, 0}}, // 100% red, BT.709 limited
		{{51, 109, 212, 0}, {191, 0, 0}}, // 75% red
	}
	for format in ([]video.Pixel_Format{.I420, .Nv12}) {
		for size in ([][2]int{{6, 4}, {5, 3}}) {
			for pad in ([]int{0, 8}) {
				for c in cases {
					s := Frame_Spec{format, size.x, size.y, c.yuv, c.yuv, pad}
					present_and_draw(t, r, &vt, s)
					testing.expect(
						t,
						rect_is(size.x, size.y, c.rgb.r, c.rgb.g, c.rgb.b),
					)
					// outside the destination stays blue
					testing.expect(t, is_rgb(10 + size.x + 2, 10, 0, 0, 255))
				}
			}
		}
	}
	testing.expect_value(t, vt.pts_us, 1000)
	testing.expect_value(t, vt.format, video.Pixel_Format.Nv12)
	testing.expect_value(t, gl.GetError(), gl.NO_ERROR)
}

@(test)
test_video_orientation_and_tint :: proc(t: ^testing.T) {
	window: yg.Window
	if !gl_test_window_init(t, &window, "test_video_rgba") {
		return
	}
	defer yg.window_destroy(&window)
	r := window.renderer
	vt: render.Video_Texture
	defer render.video_texture_destroy(&vt)

	rgba := [4]u8{10, 200, 30, 255}
	for pad in ([]int{0, 8}) {
		present_and_draw(t, r, &vt, {.Rgba8, 6, 4, rgba, rgba, pad})
		testing.expect(t, rect_is(6, 4, 10, 200, 30))
		present_and_draw(t, r, &vt, {.Rgba8, 5, 3, rgba, rgba, pad})
		testing.expect(t, rect_is(5, 3, 10, 200, 30))
	}

	// top-down: the top half first, scaled 10x
	white := [4]u8{235, 128, 128, 0}
	red := [4]u8{63, 102, 240, 0}
	Orient :: struct {
		spec:               Frame_Spec,
		top_rgb, other_rgb: [3]int,
	}
	orients := []Orient {
		{
			{.Rgba8, 8, 8, {255, 0, 0, 255}, {0, 0, 255, 255}, 8},
			{255, 0, 0},
			{0, 0, 255},
		},
		{{.I420, 8, 8, white, red, 8}, {255, 255, 255}, {255, 0, 0}},
		{{.Nv12, 8, 8, white, red, 8}, {255, 255, 255}, {255, 0, 0}},
	}
	for o in orients {
		released := 0
		f := build_frame(o.spec, &released)
		render.video_texture_present(&vt, &f)
		top, bottom := o.top_rgb, o.other_rgb
		render.renderer_clear_frame(r, BLACK)
		render.renderer_draw_video(r, vt, {0, 0, 80, 80}, {0, 0, 8, 8})
		testing.expect(t, near(40, 10, top.r, top.g, top.b, 3))
		testing.expect(t, near(40, 70, bottom.r, bottom.g, bottom.b, 3))
		// a source sub-rect: only the bottom half
		render.renderer_clear_frame(r, BLACK)
		render.renderer_draw_video(r, vt, {0, 0, 80, 80}, {0, 4, 8, 4})
		testing.expect(t, near(40, 20, bottom.r, bottom.g, bottom.b, 3))
		// a negative height mirrors
		render.renderer_clear_frame(r, BLACK)
		render.renderer_draw_video(r, vt, {0, 0, 80, 80}, {0, 8, 8, -8})
		testing.expect(t, near(40, 70, top.r, top.g, top.b, 3))
	}

	// a half transparent tint over black halves the color
	present_and_draw(t, r, &vt, {.I420, 6, 4, white, white, 0})
	render.renderer_clear_frame(r, BLACK)
	render.renderer_draw_video(
		r,
		vt,
		{10, 10, 6, 4},
		{0, 0, 6, 4},
		{1, 1, 1, 0.5},
	)
	testing.expect(t, rect_is(6, 4, 128, 128, 128))

	// the plane uploads restore the default unpack state
	alignment, row_length: i32
	gl.GetIntegerv(gl.UNPACK_ALIGNMENT, &alignment)
	gl.GetIntegerv(gl.UNPACK_ROW_LENGTH, &row_length)
	testing.expect_value(t, [2]i32{alignment, row_length}, [2]i32{4, 0})

	// the other matrix and range reach the shader: full range 16 is gray
	released := 0
	black := [4]u8{16, 128, 128, 0}
	f := build_frame({.I420, 6, 4, black, black, 0}, &released)
	f.range = .Full
	f.yuv_matrix = .Bt601
	render.video_texture_present(&vt, &f)
	render.renderer_clear_frame(r, BLACK)
	render.renderer_draw_video(r, vt, {10, 10, 6, 4}, {0, 0, 6, 4})
	testing.expect(t, rect_is(6, 4, 16, 16, 16))
	testing.expect_value(t, gl.GetError(), gl.NO_ERROR)
}

@(test)
test_video_lifecycle_and_turns :: proc(t: ^testing.T) {
	window: yg.Window
	if !gl_test_window_init(t, &window, "test_video_lifecycle") {
		return
	}
	defer yg.window_destroy(&window)
	r := window.renderer
	vt: render.Video_Texture
	defer render.video_texture_destroy(&vt)

	// an empty video texture draws nothing
	testing.expect(t, !vt.has_frame)
	render.renderer_clear_frame(r, BLUE)
	render.renderer_draw_video(r, vt, {10, 10, 6, 4}, {0, 0, 6, 4})
	testing.expect(t, rect_is(6, 4, 0, 0, 255))

	white := [4]u8{235, 128, 128, 0}
	present_and_draw(t, r, &vt, {.I420, 6, 4, white, white, 0})
	testing.expect(t, vt.has_frame)
	testing.expect_value(t, [2]int{vt.width, vt.height}, [2]int{6, 4})
	ids := vt.ids
	testing.expect(t, ids[0] != 0 && ids[1] != 0 && ids[2] != 0)

	// the same format and size keeps the plane textures
	present_and_draw(t, r, &vt, {.I420, 6, 4, white, white, 8})
	testing.expect_value(t, vt.ids, ids)

	present_and_draw(t, r, &vt, {.I420, 5, 3, white, white, 0})
	testing.expect_value(t, [2]int{vt.width, vt.height}, [2]int{5, 3})
	testing.expect(t, rect_is(5, 3, 255, 255, 255))

	// NV12 has two planes
	present_and_draw(t, r, &vt, {.Nv12, 5, 3, white, white, 0})
	testing.expect(t, vt.ids[0] != 0 && vt.ids[1] != 0 && vt.ids[2] == 0)
	testing.expect(t, rect_is(5, 3, 255, 255, 255))

	render.video_texture_destroy(&vt)
	render.video_texture_destroy(&vt)
	testing.expect_value(t, vt, render.Video_Texture{})
	render.renderer_clear_frame(r, BLUE)
	render.renderer_draw_video(r, vt, {10, 10, 5, 3}, {0, 0, 5, 3})
	testing.expect(t, rect_is(5, 3, 0, 0, 255))

	green := [4]u8{0, 255, 0, 255}
	present_and_draw(t, r, &vt, {.Rgba8, 2, 2, green, green, 0})
	testing.expect(t, rect_is(2, 2, 0, 255, 0))

	// quarter turns move the green top row right, down and left
	present_and_draw(t, r, &vt, {.Rgba8, 2, 2, green, {0, 0, 255, 255}, 0})
	// middle of the top, right, bottom and left side of the drawn square
	sides := [4][2]int{{18, 12}, {23, 18}, {18, 23}, {12, 18}}
	for turns in 0 ..< 4 {
		render.renderer_clear_frame(r, BLACK)
		render.renderer_draw_video(
			r,
			vt,
			{10, 10, 16, 16},
			{0, 0, 2, 2},
			quarter_turns = turns,
		)
		top, bottom := sides[turns], sides[(turns + 2) % 4]
		testing.expect(t, near(top.x, top.y, 0, 255, 0, 8))
		testing.expect(t, near(bottom.x, bottom.y, 0, 0, 255, 8))
	}
	testing.expect_value(t, gl.GetError(), gl.NO_ERROR)
}
