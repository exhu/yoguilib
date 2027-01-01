// Opens a window and clears it. `--quit-after <ms>` closes it after that
// time (for smoke runs).
package main

import "core:os"
import "core:strconv"
import sdl "vendor:sdl3"

import yg "../../yoguilib"
import "../../yoguilib/render"

// Frame time when `window_swap` does not wait for the display.
FRAME_MS :: 16

main :: proc() {
	context.allocator = yg.memcheck_begin()
	if !run(quit_after_ms()) {
		os.exit(1)
	}
}

// Value of `--quit-after`; 0 if not given.
quit_after_ms :: proc() -> u64 {
	for arg, i in os.args {
		if arg == "--quit-after" && i + 1 < len(os.args) {
			ms, _ := strconv.parse_u64(os.args[i + 1])
			return ms
		}
	}
	return 0
}

run :: proc(quit_after: u64) -> bool {
	window: yg.Window
	if !yg.window_init(&window, "Hello World", 640, 480) {
		return false
	}
	defer yg.window_destroy(&window)

	start := sdl.GetTicks()
	for quit_after == 0 || sdl.GetTicks() - start < quit_after {
		event: sdl.Event
		for sdl.PollEvent(&event) {
			#partial switch event.type {
			case .QUIT, .WINDOW_CLOSE_REQUESTED:
				return true
			case .WINDOW_PIXEL_SIZE_CHANGED:
				yg.window_set_pixel_size(
					&window,
					int(event.window.data1),
					int(event.window.data2),
				)
			}
		}
		render.renderer_clear_frame(window.renderer, {0.12, 0.14, 0.18, 1})
		yg.window_swap(&window)
		if !window.vsync_on {
			sdl.Delay(FRAME_MS)
		}
	}
	return true
}
