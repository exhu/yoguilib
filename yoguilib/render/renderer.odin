package render

// The renderer: lifetime, viewport, scaling and frame state.
//
// Drawing is in logic units (pixels = logic * `renderer_scaling`). The GL
// context it was created in must be current for every proc which draws,
// creates or destroys GL objects. Main thread only.

import "base:runtime"
import gl "vendor:OpenGL"

Pipeline_Kind :: enum {
	Color,
	Texture,
	Round_Rect,
	Relief,
	Yuv,
	Gradient,
	Gradient_Mask,
	Pattern,
	Pattern_Mask,
	Blur,
}

Renderer :: struct {
	// Size of the bound framebuffer (window or render target) in pixels.
	pixel_width:     int,
	pixel_height:    int,
	// Use the `renderer_set_*` procs to change these.
	display_scaling: f32,
	units_scaling:   f32,
	programs:        Program_Tracker,
	state:           Target_State,
	clips:           Clip_Stack,
	// `renderer_begin_target` slots indexed by depth; the first `depth` are
	// active, the rest are kept with their buffers for reuse.
	targets:         [dynamic]Target_Frame,
	depth:           int,
	pipelines:       [Pipeline_Kind]Pipeline,
	yuv_cache:       Yuv_Cache,
	// Of the canvas: pattern samplers and shadow targets.
	samplers:        [4]u32,
	offscreen:       [2]Offscreen_Target,
	canvas:          Canvas,
	text:            Text_State,
	max_target_size: int,
	// MSAA samples of render targets; 0 if not supported.
	target_samples:  int,
	// Called by `renderer_flush`: a batch of queued draws submits itself
	// here, before the state it was queued in changes.
	flush_hook:      proc(data: rawptr),
	flush_data:      rawptr,
	allocator:       runtime.Allocator,
}

// Takes over the current GLES 3.0 context, of a `pixel_width` x
// `pixel_height` framebuffer. Returns nil if a shader program cannot be
// built. Free with `renderer_destroy`.
renderer_create :: proc(
	pixel_width, pixel_height: int,
	display_scaling: f32 = 1,
	allocator := context.allocator,
	loc := #caller_location,
) -> ^Renderer {
	r := new(Renderer, allocator, loc)
	r.allocator = allocator
	r.display_scaling = display_scaling if display_scaling > 0 else 1
	r.units_scaling = 1
	r.clips.rects = make([dynamic]Rect, allocator, loc)
	r.targets = make([dynamic]Target_Frame, allocator, loc)
	canvas_init(&r.canvas, r, allocator, loc)

	// from here on the target state is tracked, never read back
	gl.BindFramebuffer(gl.FRAMEBUFFER, 0)
	gl.Disable(gl.SCISSOR_TEST)
	renderer_clear_color(r, BLACK)
	renderer_set_viewport(r, pixel_width, pixel_height)

	max_texture, max_renderbuffer, max_samples: i32
	gl.GetIntegerv(gl.MAX_TEXTURE_SIZE, &max_texture)
	gl.GetIntegerv(gl.MAX_RENDERBUFFER_SIZE, &max_renderbuffer)
	gl.GetIntegerv(gl.MAX_SAMPLES, &max_samples)
	limit := int(min(max_texture, max_renderbuffer))
	// a failed query must not reject every size
	r.max_target_size = limit if limit > 0 else max(int)
	samples := int(min(max_samples, 4))
	r.target_samples = samples if samples >= 2 else 0
	// the glyph atlas needs the size limit
	if !renderer_init_pipelines(r) || !renderer_text_init(r, loc) {
		renderer_destroy(r)
		return nil
	}

	return r
}

@(private = "file")
renderer_init_pipelines :: proc(r: ^Renderer) -> bool {
	Sources :: struct {
		vertex, fragment: string,
		components:       int,
	}
	sources := [Pipeline_Kind]Sources {
		.Color         = {COLOR_VERT_SOURCE, COLOR_FRAG_SOURCE, 2},
		.Texture       = {TEXTURE_VERT_SOURCE, TEXTURE_FRAG_SOURCE, 4},
		.Round_Rect    = {ROUND_RECT_VERT_SOURCE, ROUND_RECT_FRAG_SOURCE, 4},
		.Relief        = {ROUND_RECT_VERT_SOURCE, RELIEF_FRAG_SOURCE, 4},
		.Yuv           = {TEXTURE_VERT_SOURCE, YUV_FRAG_SOURCE, 4},
		.Gradient      = {PAINT_VERT_SOURCE, PAINT_FRAG_SOURCE, 2},
		.Gradient_Mask = {PAINT_MASK_VERT_SOURCE, PAINT_MASK_FRAG_SOURCE, 4},
		.Pattern       = {PAINT_VERT_SOURCE, PATTERN_FRAG_SOURCE, 2},
		.Pattern_Mask  = {PAINT_MASK_VERT_SOURCE, PATTERN_MASK_FRAG_SOURCE, 4},
		.Blur          = {TEXTURE_VERT_SOURCE, BLUR_FRAG_SOURCE, 4},
	}
	for s, kind in sources {
		p := &r.pipelines[kind]
		if !pipeline_init(p, s.vertex, s.fragment, s.components) {
			return false
		}
		// the texture units never change
		program_tracker_use(&r.programs, p.program)
		gl.Uniform1i(p.locations[.Texture], 0)
		gl.Uniform1i(p.locations[.Y], 0)
		gl.Uniform1i(p.locations[.U], 1)
		gl.Uniform1i(p.locations[.V], 2)
		// the gradient has no texture but its mask
		gl.Uniform1i(p.locations[.Mask], 1 if kind == .Pattern_Mask else 0)
	}
	pattern_samplers_init(&r.samplers)
	return true
}

// Frees every GL object the renderer owns, and `r`. Textures, video textures
// and render targets belong to the caller. Safe on nil.
renderer_destroy :: proc(r: ^Renderer) {
	if r == nil {
		return
	}
	renderer_text_destroy(r)
	for &frame, i in r.targets {
		if i < r.depth {
			frame.target.active = false
		}
		delete(frame.clips.rects)
		canvas_frame_destroy(&frame.canvas)
	}
	delete(r.targets)
	delete(r.clips.rects)
	canvas_destroy(&r.canvas)
	for &o in r.offscreen {
		offscreen_destroy(&o)
	}
	gl.DeleteSamplers(4, &r.samplers[0])
	for &p in r.pipelines {
		pipeline_destroy(&p)
	}
	free(r, r.allocator)
}

// Submits queued (batched) draws. Call it before issuing raw GL calls such
// as `ReadPixels` or `Finish`; every renderer proc does so itself.
renderer_flush :: proc(r: ^Renderer) {
	if r.flush_hook != nil {
		r.flush_hook(r.flush_data)
	}
}

// Takes over a new framebuffer size. Not inside a render target.
renderer_set_viewport :: proc(r: ^Renderer, pixel_width, pixel_height: int) {
	assert(r.depth == 0, "viewport set while a render target is active")
	renderer_flush(r)
	r.pixel_width = pixel_width
	r.pixel_height = pixel_height
	r.state.viewport = {0, 0, i32(pixel_width), i32(pixel_height)}
	gl.Viewport(0, 0, i32(pixel_width), i32(pixel_height))
	program_tracker_invalidate(&r.programs)
	if len(r.clips.rects) > 0 {
		clip_reapply(r)
	}
}

// Physical pixels per logic unit.
renderer_scaling :: proc(r: ^Renderer) -> f32 {
	return r.display_scaling * r.units_scaling
}

// Additional factor on top of the display scaling (1 if not positive).
renderer_set_units_scaling :: proc(r: ^Renderer, scaling: f32) {
	value := scaling if scaling > 0 else 1
	if value != r.units_scaling {
		renderer_flush(r)
		r.units_scaling = value
		renderer_scaling_changed(r)
	}
}

renderer_set_display_scaling :: proc(r: ^Renderer, scaling: f32) {
	value := scaling if scaling > 0 else 1
	if value != r.display_scaling {
		renderer_flush(r)
		r.display_scaling = value
		renderer_scaling_changed(r)
	}
}

// The clip rects are in logic units, so the scissor box changes.
@(private = "file")
renderer_scaling_changed :: proc(r: ^Renderer) {
	program_tracker_invalidate(&r.programs)
	if len(r.clips.rects) > 0 {
		clip_reapply(r)
	}
	renderer_text_scaling_changed(r)
}

renderer_pixels_from_logic :: proc {
	renderer_pixels_from_logic_value,
	renderer_pixels_from_logic_point,
	renderer_pixels_from_logic_rect,
}

renderer_logic_from_pixels :: proc {
	renderer_logic_from_pixels_value,
	renderer_logic_from_pixels_point,
	renderer_logic_from_pixels_rect,
}

renderer_pixels_from_logic_value :: proc(r: ^Renderer, value: f32) -> f32 {
	return value * renderer_scaling(r)
}

renderer_pixels_from_logic_point :: proc(r: ^Renderer, p: Point) -> Point {
	return p * renderer_scaling(r)
}

renderer_pixels_from_logic_rect :: proc(r: ^Renderer, rect: Rect) -> Rect {
	s := renderer_scaling(r)
	return {rect.x * s, rect.y * s, rect.width * s, rect.height * s}
}

renderer_logic_from_pixels_value :: proc(r: ^Renderer, value: f32) -> f32 {
	return value / renderer_scaling(r)
}

renderer_logic_from_pixels_point :: proc(r: ^Renderer, p: Point) -> Point {
	return p / renderer_scaling(r)
}

renderer_logic_from_pixels_rect :: proc(r: ^Renderer, rect: Rect) -> Rect {
	s := renderer_scaling(r)
	return {rect.x / s, rect.y / s, rect.width / s, rect.height / s}
}

// Size of the viewport in logic units.
renderer_logic_size :: proc(r: ^Renderer) -> Point {
	size := Point{f32(r.pixel_width), f32(r.pixel_height)}
	return size / renderer_scaling(r)
}

// `renderer_logic_size`, truncated.
renderer_viewport_size :: proc(r: ^Renderer) -> (width, height: int) {
	size := renderer_logic_size(r)
	return int(size.x), int(size.y)
}

renderer_is_on_screen :: proc(r: ^Renderer, rect: Rect) -> bool {
	size := renderer_logic_size(r)
	return rect_is_visible(rect, size.x, size.y)
}

// Converts window points (as of mouse events) to logic units.
renderer_logic_from_window :: proc(r: ^Renderer, p: Point) -> Point {
	return p / r.units_scaling
}

// Sets and tracks the GL clear color, clamped to [0, 1] as GL does. All
// clear color changes on the renderer's context go through it.
renderer_clear_color :: proc(r: ^Renderer, color: Color) {
	c := color
	for &v in c {
		v = clamp(v, 0, 1)
	}
	r.state.clear_color = c
	gl.ClearColor(c.r, c.g, c.b, c.a)
}

// Starts a frame: clears the color to `color` and the stencil to 0, both
// within the clip, and resets the canvas state. Inside a render target it
// clears the target, and `color` is stored as is, so it should be
// premultiplied.
renderer_clear_frame :: proc(r: ^Renderer, color: Color) {
	renderer_flush(r)
	renderer_clear_color(r, color)
	gl.StencilMask(0xFF)
	gl.ClearStencil(0)
	gl.Clear(gl.COLOR_BUFFER_BIT | gl.STENCIL_BUFFER_BIT)
	canvas_reset(&r.canvas)
	// keeps the text runs of this frame from eviction
	if r.depth == 0 {
		text_cache_begin_frame(&r.text.cache)
	}
}

// Clears a pixel box `[x, y, w, h]` (bottom-left origin) to transparent
// black, within the scissor clip.
@(private)
renderer_clear_pixel_box :: proc(r: ^Renderer, box: [4]i32) {
	renderer_flush(r)
	low := [2]i32{box.x, box.y}
	high := low + {box.z, box.w}
	clipped := len(r.clips.rects) > 0
	scissor := r.clips.box
	if clipped {
		low = {max(low.x, scissor.x), max(low.y, scissor.y)}
		high = {
			min(high.x, scissor.x + scissor.z),
			min(high.y, scissor.y + scissor.w),
		}
	}
	if high.x <= low.x || high.y <= low.y {
		return
	}
	gl.Enable(gl.SCISSOR_TEST)
	gl.Scissor(low.x, low.y, high.x - low.x, high.y - low.y)
	gl.ClearColor(0, 0, 0, 0)
	gl.Clear(gl.COLOR_BUFFER_BIT)
	renderer_restore_target(r)
}

// Reads back a pixel rect (top-left origin) of the bound framebuffer,
// clamped to the viewport. Call it before the buffer swap. Returns false if
// the clamped rect is empty. The image is top-down RGBA8.
renderer_read_pixels :: proc(
	r: ^Renderer,
	x, y, width, height: int,
	allocator := context.allocator,
	loc := #caller_location,
) -> (
	image: Image,
	ok: bool,
) {
	renderer_flush(r)
	x0, y0 := max(x, 0), max(y, 0)
	x1 := min(x + width, r.pixel_width)
	y1 := min(y + height, r.pixel_height)
	if x1 <= x0 || y1 <= y0 {
		return
	}
	image = image_make(x1 - x0, y1 - y0, allocator, loc)
	gl.ReadPixels(
		i32(x0),
		i32(r.pixel_height - y1),
		i32(x1 - x0),
		i32(y1 - y0),
		gl.RGBA,
		gl.UNSIGNED_BYTE,
		raw_data(image.pixels),
	)
	image_flip_vertical(&image)
	return image, true
}

// `renderer_read_pixels` of the whole viewport.
renderer_capture_frame :: proc(
	r: ^Renderer,
	allocator := context.allocator,
	loc := #caller_location,
) -> (
	image: Image,
	ok: bool,
) {
	return renderer_read_pixels(
		r,
		0,
		0,
		r.pixel_width,
		r.pixel_height,
		allocator,
		loc,
	)
}
