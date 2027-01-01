package yoguilib

// The application window with its OpenGL ES 3.0 context.
//
// Sizes come in two kinds: pixels of the framebuffer and logic units, which
// are pixels divided by the display and units scaling.

import "base:runtime"
import "core:math"
import "core:strings"
import gl "vendor:OpenGL"
import sdl "vendor:sdl3"

import "render"

Window :: struct {
	handle:          ^sdl.Window,
	gl_context:      sdl.GLContext,
	id:              sdl.WindowID,
	// Logic units.
	width:           int,
	height:          int,
	// Framebuffer pixels.
	pixel_width:     int,
	pixel_height:    int,
	// Scale of the display showing the window.
	display_scaling: f32,
	// Additional factor on top of it, for a user's zoom preference.
	units_scaling:   f32,
	// True if `window_swap` waits for the display.
	vsync_on:        bool,
	// Draws into this window. Nil before `window_init` and after destroy.
	renderer:        ^render.Renderer,
}

@(private = "file")
WINDOW_FLAGS :: sdl.WindowFlags{.OPENGL, .RESIZABLE, .HIGH_PIXEL_DENSITY}

// Opens a window of `width` x `height` window coordinates, makes its GL
// context current and shows `clear_color` until the first frame. Initializes
// the SDL video subsystem. The renderer is allocated with `allocator`. On
// failure logs the reason, leaves `window` zeroed and returns false. Main
// thread only.
window_init :: proc(
	window: ^Window,
	title: string,
	width, height: int,
	clear_color := [4]f32{0, 0, 0, 1},
	allocator := context.allocator,
	loc := #caller_location,
) -> bool {
	assert(width > 0 && height > 0, "window dimensions must be > 0")
	window^ = {
		display_scaling = 1,
		units_scaling   = 1,
	}
	if !sdl.InitSubSystem({.VIDEO}) {
		sdl.Log("yoguilib: SDL video init failed: %s", sdl.GetError())
		window^ = {}
		return false
	}
	if !window_open(window, title, width, height) {
		window_destroy(window)
		return false
	}
	// queried after the context: a no-MSAA fallback may recreate the window
	window.id = sdl.GetWindowID(window.handle)
	sdl.GL_MakeCurrent(window.handle, window.gl_context)
	window.vsync_on = sdl.GL_SetSwapInterval(1)
	gl.load_gles_up_to(3, 0, sdl.gl_set_proc_address)
	window.renderer = render.renderer_create(0, 0, 1, allocator, loc)
	if window.renderer == nil {
		window_destroy(window)
		return false
	}

	// tests must not depend on the installed fonts
	when !ODIN_TEST {
		render.renderer_set_font_finder(
			window.renderer,
			render.system_font_finder(),
		)
	}

	window_set_display_scaling(
		window,
		sdl.GetWindowDisplayScale(window.handle),
	)
	window_sync_pixel_size(window)

	render.renderer_clear_frame(window.renderer, clear_color)
	window_swap(window)
	return true
}

// Destroys the context and the window; safe on a zeroed `Window` and to call
// more than once. Quits SDL when no other subsystem is in use.
window_destroy :: proc(window: ^Window) {
	// display_scaling is set by every `window_init` that reached SDL
	if window.display_scaling == 0 {
		return
	}
	if window.renderer != nil {
		window_make_current(window)
		render.renderer_destroy(window.renderer)
	}
	if window.gl_context != nil {
		sdl.GL_DestroyContext(window.gl_context)
	}
	if window.handle != nil {
		sdl.DestroyWindow(window.handle)
	}
	sdl.QuitSubSystem({.VIDEO})
	if sdl.WasInit({}) == {} {
		sdl.Quit()
	}
	window^ = {}
}

window_make_current :: proc(window: ^Window) {
	sdl.GL_MakeCurrent(window.handle, window.gl_context)
}

// Shows what was drawn since the last swap.
window_swap :: proc(window: ^Window) {
	if window.renderer != nil {
		render.renderer_flush(window.renderer)
	}
	sdl.GL_SwapWindow(window.handle)
}

// Makes SDL send text and IME events, and may show a screen keyboard.
window_start_text_input :: proc(window: ^Window) {
	_ = sdl.StartTextInput(window.handle)
}

window_stop_text_input :: proc(window: ^Window) {
	_ = sdl.SetTextInputArea(window.handle, nil, 0)
	_ = sdl.StopTextInput(window.handle)
}

// Where the IME window must not cover: `area` in logic units, `cursor` from
// its left edge.
window_set_text_input_area :: proc(
	window: ^Window,
	area: render.Rect,
	cursor: f32,
) {
	k := window_points_per_unit(window)
	rect := sdl.Rect {
		i32(area.x * k),
		i32(area.y * k),
		i32(area.width * k),
		i32(area.height * k),
	}
	_ = sdl.SetTextInputArea(window.handle, &rect, i32(cursor * k))
}

// Physical pixels per logic unit.
window_scaling :: proc(window: ^Window) -> f32 {
	return window.display_scaling * window.units_scaling
}

// Refresh rate in Hz of the display showing the window; 0 if unknown.
window_refresh_hz :: proc(window: ^Window) -> f32 {
	display := sdl.GetDisplayForWindow(window.handle)
	if display == 0 {
		return 0
	}
	mode := sdl.GetCurrentDisplayMode(display)
	return mode.refresh_rate if mode != nil else 0
}

// Resizes the window, in window coordinates.
window_resize :: proc(window: ^Window, width, height: int) {
	assert(width > 0 && height > 0, "window dimensions must be > 0")
	sdl.SetWindowSize(window.handle, i32(width), i32(height))
	window_sync_pixel_size(window)
}

// Takes over a new framebuffer size: sets the viewport and the logic size.
// Not inside a render target.
window_set_pixel_size :: proc(
	window: ^Window,
	pixel_width, pixel_height: int,
) {
	window.pixel_width = pixel_width
	window.pixel_height = pixel_height
	if window.renderer != nil {
		render.renderer_set_viewport(
			window.renderer,
			pixel_width,
			pixel_height,
		)
	}
	window_update_logic_size(window)
}

// Ignores values which are not finite and positive, as SDL may report them.
window_set_display_scaling :: proc(window: ^Window, scaling: f32) {
	if scaling > 0 && !math.is_inf(scaling) {
		window.display_scaling = scaling
		if window.renderer != nil {
			render.renderer_set_display_scaling(window.renderer, scaling)
		}
		window_update_logic_size(window)
	}
}

// Sets the zoom factor applied on top of the display scaling (default 1).
window_set_units_scaling :: proc(window: ^Window, scaling: f32) {
	assert(
		scaling > 0 && !math.is_inf(scaling),
		"scaling must be finite and > 0",
	)
	window.units_scaling = scaling
	if window.renderer != nil {
		render.renderer_set_units_scaling(window.renderer, scaling)
	}
	window_update_logic_size(window)
}

@(private = "file")
window_update_logic_size :: proc(window: ^Window) {
	scale := window_scaling(window)
	window.width = int(f32(window.pixel_width) / scale)
	window.height = int(f32(window.pixel_height) / scale)
}

@(private = "file")
window_sync_pixel_size :: proc(window: ^Window) {
	w, h: i32
	if sdl.GetWindowSizeInPixels(window.handle, &w, &h) {
		window_set_pixel_size(window, int(w), int(h))
	}
}

// Requests an 8-bit stencil and, when `msaa` is true, 4x MSAA.
@(private = "file")
window_set_framebuffer_attributes :: proc(msaa: bool) {
	sdl.GL_SetAttribute(.STENCIL_SIZE, 8)
	sdl.GL_SetAttribute(.MULTISAMPLEBUFFERS, 1 if msaa else 0)
	sdl.GL_SetAttribute(.MULTISAMPLESAMPLES, 4 if msaa else 0)
}

@(private = "file")
window_create_shown :: proc(
	title: cstring,
	width, height: i32,
) -> ^sdl.Window {
	handle := sdl.CreateWindow(title, width, height, WINDOW_FLAGS)
	if handle != nil {
		sdl.ShowWindow(handle)
		sdl.SyncWindow(handle)
	}
	return handle
}

// Creates the SDL window and the GL context, each with a retry without MSAA.
@(private = "file")
window_open :: proc(
	window: ^Window,
	title: string,
	width, height: int,
) -> bool {
	runtime.DEFAULT_TEMP_ALLOCATOR_TEMP_GUARD()
	ctitle := strings.clone_to_cstring(title, context.temp_allocator)
	w, h := i32(width), i32(height)

	es := transmute(i32)sdl.GL_CONTEXT_PROFILE_ES
	sdl.GL_SetAttribute(.CONTEXT_PROFILE_MASK, es)
	sdl.GL_SetAttribute(.CONTEXT_MAJOR_VERSION, 3)
	sdl.GL_SetAttribute(.CONTEXT_MINOR_VERSION, 0)

	msaa := true
	window_set_framebuffer_attributes(msaa)
	window.handle = window_create_shown(ctitle, w, h)
	if window.handle == nil {
		sdl.Log(
			"yoguilib: window with 4x MSAA failed (%s), retrying without",
			sdl.GetError(),
		)
		msaa = false
		window_set_framebuffer_attributes(msaa)
		window.handle = window_create_shown(ctitle, w, h)
	}
	if window.handle == nil {
		sdl.Log("yoguilib: cannot create window: %s", sdl.GetError())
		return false
	}

	window.gl_context = sdl.GL_CreateContext(window.handle)
	if window.gl_context == nil && msaa {
		sdl.Log(
			"yoguilib: GL context with 4x MSAA failed (%s), retrying without",
			sdl.GetError(),
		)
		window_set_framebuffer_attributes(false)
		// The pixel format is fixed at window creation: make a new one.
		sdl.DestroyWindow(window.handle)
		window.handle = window_create_shown(ctitle, w, h)
		if window.handle != nil {
			window.gl_context = sdl.GL_CreateContext(window.handle)
		}
	}
	if window.gl_context == nil {
		sdl.Log(
			"yoguilib: cannot create OpenGL ES 3.0 context: %s",
			sdl.GetError(),
		)
		return false
	}
	return true
}
