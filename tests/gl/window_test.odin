package gl_tests

import "core:testing"
import gl "vendor:OpenGL"
import sdl "vendor:sdl3"

import yg "../../yoguilib"

@(test)
test_context_is_gles3_with_stencil :: proc(t: ^testing.T) {
	window: yg.Window
	if !gl_test_window_init(t, &window, "test_context") {
		return
	}
	defer yg.window_destroy(&window)

	profile: i32
	sdl.GL_GetAttribute(.CONTEXT_PROFILE_MASK, &profile)
	testing.expect_value(t, profile, transmute(i32)sdl.GL_CONTEXT_PROFILE_ES)
	version := string(gl.GetString(gl.VERSION))
	testing.expectf(
		t,
		len(version) > 12 && version[:12] == "OpenGL ES 3.",
		"GL_VERSION %q",
		version,
	)
	stencil: i32
	gl.GetFramebufferAttachmentParameteriv(
		gl.FRAMEBUFFER,
		gl.STENCIL,
		gl.FRAMEBUFFER_ATTACHMENT_STENCIL_SIZE,
		&stencil,
	)
	testing.expect_value(t, stencil, 8)
	testing.expect_value(t, gl.GetError(), gl.NO_ERROR)
}

@(test)
test_clear_reads_back :: proc(t: ^testing.T) {
	window: yg.Window
	if !gl_test_window_init(t, &window, "test_clear") {
		return
	}
	defer yg.window_destroy(&window)

	gl.ClearColor(1, 0.5, 0, 1)
	gl.Clear(gl.COLOR_BUFFER_BIT)
	testing.expect(t, near(0, 0, 255, 128, 0, 1))
	testing.expect(t, near_pixel_rgba(read_at(319, 239), 255, 128, 0, 255, 1))

	frame := grab_frame()
	defer delete(frame)
	testing.expect_value(t, lit_span(frame, 0).count, 320 * 240)
	testing.expect_value(t, frame_bounds(0), Pixel_Box{0, 0, 319, 239})
	testing.expect(t, pixel_box_empty(frame_bounds(2)))
}

@(test)
test_window_sizes_and_scaling :: proc(t: ^testing.T) {
	window: yg.Window
	if !gl_test_window_init(t, &window, "test_gl_window") {
		return
	}
	defer yg.window_destroy(&window)

	testing.expect(t, window.handle != nil)
	testing.expect(t, window.gl_context != nil)
	testing.expect(t, window.id > 0)
	title := string(sdl.GetWindowTitle(window.handle))
	testing.expect_value(t, title, "test_gl_window")
	testing.expect_value(
		t,
		[2]int{window.width, window.height},
		[2]int{320, 240},
	)
	testing.expect(t, yg.window_refresh_hz(&window) >= 0)

	yg.window_set_pixel_size(&window, 640, 480)
	testing.expect_value(
		t,
		[2]int{window.width, window.height},
		[2]int{640, 480},
	)
	yg.window_make_current(&window)
	yg.window_swap(&window)

	yg.window_set_units_scaling(&window, 2)
	testing.expect_value(
		t,
		[2]int{window.width, window.height},
		[2]int{320, 240},
	)
	// the units scaling stays when the display scaling changes
	yg.window_set_display_scaling(&window, 1.5)
	testing.expect_value(t, window.units_scaling, 2)
	testing.expect_value(t, yg.window_scaling(&window), 3)
	testing.expect_value(
		t,
		[2]int{window.width, window.height},
		[2]int{213, 160},
	)
	yg.window_set_display_scaling(&window, 0)
	testing.expect_value(t, window.display_scaling, 1.5)

	yg.window_resize(&window, 400, 300)
	testing.expect_value(
		t,
		[2]int{window.pixel_width, window.pixel_height},
		[2]int{400, 300},
	)
	testing.expect_value(
		t,
		[2]int{window.width, window.height},
		[2]int{133, 100},
	)
}

@(test)
test_window_destroy_twice :: proc(t: ^testing.T) {
	window: yg.Window
	if !gl_test_window_init(t, &window, "test_destroy") {
		return
	}
	yg.window_destroy(&window)
	yg.window_destroy(&window)
	testing.expect_value(t, window, yg.Window{})
	testing.expect_value(t, sdl.WasInit({}), sdl.InitFlags{})
}
