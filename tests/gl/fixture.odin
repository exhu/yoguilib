// Tests which need a GL context. They run on one thread
// (`-define:ODIN_TEST_THREADS=1`), offscreen.
package gl_tests

// Shared GL test fixture and pixel helpers. `gl_test_window_init` opens a
// 320x240 window with a GL context at display scaling 1. The helpers read
// back pixels in logic coordinates (y down) from the bound framebuffer.

import "core:testing"
import gl "vendor:OpenGL"
import sdl "vendor:sdl3"

import yg "../../yoguilib"

TEST_WIDTH :: 320
TEST_HEIGHT :: 240

// Selects the offscreen video driver unless the environment names one, so
// that a test started without the Makefile opens nothing on the desktop.
// Must run before SDL is initialized.
gl_test_use_offscreen :: proc() {
	if sdl.getenv(sdl.HINT_VIDEO_DRIVER) == nil {
		sdl.SetHint(sdl.HINT_VIDEO_DRIVER, "offscreen")
	}
}

// Fails the test and returns false if there is no GLES context. Declare
// `defer yg.window_destroy(&window)` after it.
gl_test_window_init :: proc(
	t: ^testing.T,
	window: ^yg.Window,
	title: string,
	loc := #caller_location,
) -> bool {
	gl_test_use_offscreen()
	if !yg.window_init(window, title, TEST_WIDTH, TEST_HEIGHT) {
		testing.expectf(
			t,
			false,
			"no OpenGL ES 3.0 context: %s",
			sdl.GetError(),
			loc = loc,
		)
		return false
	}
	yg.window_set_display_scaling(window, 1)
	yg.window_set_pixel_size(window, TEST_WIDTH, TEST_HEIGHT)
	return true
}

// RGBA at logic pixel (x, y), top row 0.
read_at :: proc(x, y: int) -> (p: [4]u8) {
	gl.ReadPixels(
		i32(x),
		i32(TEST_HEIGHT - 1 - y),
		1,
		1,
		gl.RGBA,
		gl.UNSIGNED_BYTE,
		&p,
	)
	return
}

// True when every rgb channel of `p` is within `tol` of (r, g, b).
near_pixel :: proc(p: [4]u8, r, g, b, tol: int) -> bool {
	return(
		abs(int(p[0]) - r) <= tol &&
		abs(int(p[1]) - g) <= tol &&
		abs(int(p[2]) - b) <= tol \
	)
}

// True when every channel of `p` is within `tol` of (r, g, b, a).
near_pixel_rgba :: proc(p: [4]u8, r, g, b, a, tol: int) -> bool {
	return near_pixel(p, r, g, b, tol) && abs(int(p[3]) - a) <= tol
}

// `read_at(x, y)` rgb is within `tol` of (r, g, b).
near :: proc(x, y, r, g, b, tol: int) -> bool {
	return near_pixel(read_at(x, y), r, g, b, tol)
}

// `read_at(x, y)` rgb is exactly (r, g, b).
is_rgb :: proc(x, y, r, g, b: int) -> bool {
	return near(x, y, r, g, b, 0)
}

// Pixel bounding box in logic coordinates; empty when `x1 < 0`.
Pixel_Box :: struct {
	x0, y0, x1, y1: int,
}

pixel_box_empty :: proc(b: Pixel_Box) -> bool {
	return b.x1 < 0
}

// Bounding box of pixels whose channel `ch` exceeds 60, in a region.
bounds :: proc(rx, ry, rw, rh, ch: int) -> Pixel_Box {
	buf := make([]u8, rw * rh * 4, context.temp_allocator)
	gl.ReadPixels(
		i32(rx),
		i32(TEST_HEIGHT - ry - rh),
		i32(rw),
		i32(rh),
		gl.RGBA,
		gl.UNSIGNED_BYTE,
		raw_data(buf),
	)
	b := Pixel_Box{max(int), max(int), -1, -1}
	for y in 0 ..< rh {
		for x in 0 ..< rw {
			if buf[((rh - 1 - y) * rw + x) * 4 + ch] > 60 {
				b.x0 = min(b.x0, x + rx)
				b.y0 = min(b.y0, y + ry)
				b.x1 = max(b.x1, x + rx)
				b.y1 = max(b.y1, y + ry)
			}
		}
	}
	return b
}

// `bounds` of the whole frame for channel `ch`.
frame_bounds :: proc(ch: int) -> Pixel_Box {
	return bounds(0, 0, TEST_WIDTH, TEST_HEIGHT, ch)
}

// The whole frame as RGBA, GL rows (bottom row first).
grab_frame :: proc(
	allocator := context.allocator,
	loc := #caller_location,
) -> []u8 {
	buf := make([]u8, TEST_WIDTH * TEST_HEIGHT * 4, allocator, loc)
	gl.ReadPixels(
		0,
		0,
		TEST_WIDTH,
		TEST_HEIGHT,
		gl.RGBA,
		gl.UNSIGNED_BYTE,
		raw_data(buf),
	)
	return buf
}

// Channel `c` at logic (x, y) of a `grab_frame` buffer.
channel_at :: proc(buf: []u8, x, y, c: int) -> int {
	return int(buf[((TEST_HEIGHT - 1 - y) * TEST_WIDTH + x) * 4 + c])
}

// Lit pixel count and horizontal extent; `x1 < 0` when none.
Lit_Span :: struct {
	count, x0, x1: int,
}

// Lit pixels (channel `c` > 60) of a `grab_frame` buffer.
lit_span :: proc(buf: []u8, c: int) -> Lit_Span {
	s := Lit_Span{0, max(int), -1}
	for y in 0 ..< TEST_HEIGHT {
		for x in 0 ..< TEST_WIDTH {
			if channel_at(buf, x, y, c) > 60 {
				s.count += 1
				s.x0 = min(s.x0, x)
				s.x1 = max(s.x1, x)
			}
		}
	}
	return s
}
