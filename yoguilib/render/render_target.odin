// Offscreen render targets: drawn into between `renderer_begin_target` and
// `renderer_end_target`, then drawn with their texture or read back.
package render

import gl "vendor:OpenGL"
import sdl "vendor:sdl3"

// RGBA8 color and depth24-stencil8, optionally multisampled: with MSAA
// drawing goes to renderbuffers which `renderer_end_target` resolves into
// the texture.
//
// Owned by the caller: free with `render_target_destroy` while the GL
// context is current. Do not move or copy it while it is active.
Render_Target :: struct {
	// Color, premultiplied and bottom-up, borrowed from the target; a resize
	// creates a new one. With MSAA it holds the content of the last finished
	// pass.
	texture:       Texture,
	// MSAA samples, 0 for none.
	samples:       int,
	// Between `renderer_begin_target` and `renderer_end_target`.
	active:        bool,
	// The only framebuffer without MSAA.
	resolve_fbo:   u32,
	msaa_fbo:      u32,
	msaa_color:    u32,
	depth_stencil: u32,
}

// State saved by `renderer_begin_target`.
Target_Frame :: struct {
	target:       ^Render_Target,
	state:        Target_State,
	pixel_width:  int,
	pixel_height: int,
	clips:        Clip_Stack,
	canvas:       Canvas_Frame,
}

render_target_is_valid :: proc(rt: Render_Target) -> bool {
	return rt.resolve_fbo != 0
}

// Safe on a zeroed target and to call more than once.
render_target_destroy :: proc(rt: ^Render_Target) {
	assert(!rt.active, "destroy of an active render target")
	// also without a GL context, which a headless application has not
	if rt.resolve_fbo == 0 && rt.msaa_fbo == 0 && rt.texture.id == 0 {
		return
	}
	gl.DeleteFramebuffers(1, &rt.resolve_fbo)
	gl.DeleteFramebuffers(1, &rt.msaa_fbo)
	texture_delete(&rt.texture.id)
	renderbuffer_delete(&rt.msaa_color)
	renderbuffer_delete(&rt.depth_stencil)
	rt^ = {}
}

// A target of `width` x `height` logic units, that is
// `max(1, ceil(logic * scaling))` pixels. `msaa` uses up to 4 samples,
// falling back to none. Returns false if the size is not finite and
// positive, exceeds the GL limit, or the framebuffer is incomplete.
renderer_create_render_target :: proc(
	r: ^Renderer,
	width, height: f32,
	msaa := false,
) -> (
	rt: Render_Target,
	ok: bool,
) {
	pw := renderer_target_pixels(r, width) or_return
	ph := renderer_target_pixels(r, height) or_return
	samples := r.target_samples if msaa else 0
	if render_target_allocate(&rt, r, pw, ph, samples) {
		return rt, true
	}
	if samples != 0 && render_target_allocate(&rt, r, pw, ph, 0) {
		return rt, true
	}
	return
}

// Resizes an inactive target, reallocating only if the pixel size changes or
// the target is invalid; the content is then undefined. Returns false, and
// ignores a size which `renderer_create_render_target` rejects.
renderer_resize_render_target :: proc(
	r: ^Renderer,
	rt: ^Render_Target,
	width, height: f32,
) -> bool {
	assert(!rt.active, "resize of an active render target")
	pw := renderer_target_pixels(r, width) or_return
	ph := renderer_target_pixels(r, height) or_return
	if render_target_is_valid(rt^) &&
	   rt.texture.width == pw &&
	   rt.texture.height == ph {
		return true
	}
	return render_target_allocate(rt, r, pw, ph, rt.samples)
}

@(private = "file")
renderer_target_pixels :: proc(r: ^Renderer, logic: f32) -> (int, bool) {
	if !is_finite(logic) || logic <= 0 {
		return 0, false
	}
	px := f64(logic) * f64(renderer_scaling(r))
	if px > f64(r.max_target_size) {
		return 0, false
	}
	whole := int(px)
	if f64(whole) < px {
		whole += 1
	}
	return max(whole, 1), true
}

@(private)
renderbuffer_make :: proc(format: u32, samples, width, height: int) -> u32 {
	rb: u32
	gl.GenRenderbuffers(1, &rb)
	gl.BindRenderbuffer(gl.RENDERBUFFER, rb)
	if samples >= 2 {
		gl.RenderbufferStorageMultisample(
			gl.RENDERBUFFER,
			i32(samples),
			format,
			i32(width),
			i32(height),
		)
	} else {
		gl.RenderbufferStorage(
			gl.RENDERBUFFER,
			format,
			i32(width),
			i32(height),
		)
	}
	gl.BindRenderbuffer(gl.RENDERBUFFER, 0)
	// both formats used here take 4 bytes per sample
	telemetry_renderbuffer_alloc(rb, width, height, 4 * max(samples, 1))
	return rb
}

@(private)
renderbuffer_delete :: proc(rb: ^u32) {
	if rb^ != 0 {
		telemetry_renderbuffer_free(rb^)
		gl.DeleteRenderbuffers(1, rb)
		rb^ = 0
	}
}

// Attaches a color texture or renderbuffer and an optional depth-stencil to
// `fbo`, checks completeness and rebinds the tracked framebuffer.
@(private)
framebuffer_attach :: proc(
	r: ^Renderer,
	fbo, color_texture, color_renderbuffer, depth_stencil: u32,
) -> bool {
	gl.BindFramebuffer(gl.FRAMEBUFFER, fbo)
	if color_texture != 0 {
		gl.FramebufferTexture2D(
			gl.FRAMEBUFFER,
			gl.COLOR_ATTACHMENT0,
			gl.TEXTURE_2D,
			color_texture,
			0,
		)
	} else {
		gl.FramebufferRenderbuffer(
			gl.FRAMEBUFFER,
			gl.COLOR_ATTACHMENT0,
			gl.RENDERBUFFER,
			color_renderbuffer,
		)
	}
	if depth_stencil != 0 {
		gl.FramebufferRenderbuffer(
			gl.FRAMEBUFFER,
			gl.DEPTH_STENCIL_ATTACHMENT,
			gl.RENDERBUFFER,
			depth_stencil,
		)
	}
	status := gl.CheckFramebufferStatus(gl.FRAMEBUFFER)
	gl.BindFramebuffer(gl.FRAMEBUFFER, r.state.framebuffer)
	if status != gl.FRAMEBUFFER_COMPLETE {
		sdl.Log("yoguilib: render target incomplete: 0x%x", status)
		return false
	}
	return true
}

// Replaces the attachments with ones of `width` x `height` pixels. On
// failure the target is left invalid.
@(private = "file")
render_target_allocate :: proc(
	rt: ^Render_Target,
	r: ^Renderer,
	width, height, samples: int,
) -> bool {
	render_target_destroy(rt)
	rt.samples = samples
	gl.GenFramebuffers(1, &rt.resolve_fbo)
	gl.GenTextures(1, &rt.texture.id)
	texture_specify(rt.texture.id, width, height, 4, nil)
	ok: bool
	if samples > 0 {
		ok = framebuffer_attach(r, rt.resolve_fbo, rt.texture.id, 0, 0)
		if ok {
			gl.GenFramebuffers(1, &rt.msaa_fbo)
			rt.msaa_color = renderbuffer_make(gl.RGBA8, samples, width, height)
			rt.depth_stencil = renderbuffer_make(
				gl.DEPTH24_STENCIL8,
				samples,
				width,
				height,
			)
			ok = framebuffer_attach(
				r,
				rt.msaa_fbo,
				0,
				rt.msaa_color,
				rt.depth_stencil,
			)
		}
	} else {
		rt.depth_stencil = renderbuffer_make(
			gl.DEPTH24_STENCIL8,
			0,
			width,
			height,
		)
		ok = framebuffer_attach(
			r,
			rt.resolve_fbo,
			rt.texture.id,
			0,
			rt.depth_stencil,
		)
	}
	if !ok {
		render_target_destroy(rt)
		return false
	}
	rt.texture.width = width
	rt.texture.height = height
	rt.texture.premultiplied = true
	rt.texture.bottom_up = true
	rt.texture.borrowed = true
	return true
}

// Redirects all drawing into `rt` until the matching `renderer_end_target`.
// Targets nest. The viewport becomes the target size, the clip stack starts
// empty and the canvas state is the default. `clear` clears the color to
// transparent and the stencil to 0.
renderer_begin_target :: proc(
	r: ^Renderer,
	rt: ^Render_Target,
	clear_it := true,
	loc := #caller_location,
) {
	assert(render_target_is_valid(rt^), "invalid render target", loc)
	assert(!rt.active, "render target is already active", loc)
	renderer_flush(r)
	renderer_check_state(r, loc)
	if r.depth == len(r.targets) {
		frame := Target_Frame {
			clips = {rects = make([dynamic]Rect, r.allocator, loc)},
		}
		canvas_frame_init(&frame.canvas, r.allocator, loc)
		append(&r.targets, frame, loc)
	}
	f := &r.targets[r.depth]
	f.target = rt
	f.state = r.state
	f.pixel_width = r.pixel_width
	f.pixel_height = r.pixel_height
	r.clips, f.clips = f.clips, r.clips
	clear(&r.clips.rects)
	canvas_swap_frame(&r.canvas, &f.canvas)
	canvas_reset(&r.canvas)
	r.depth += 1
	rt.active = true

	r.pixel_width = rt.texture.width
	r.pixel_height = rt.texture.height
	r.state.framebuffer = rt.msaa_fbo if rt.samples > 0 else rt.resolve_fbo
	r.state.viewport = {0, 0, i32(r.pixel_width), i32(r.pixel_height)}
	program_tracker_invalidate(&r.programs)
	gl.BindFramebuffer(gl.FRAMEBUFFER, r.state.framebuffer)
	gl.Viewport(0, 0, i32(r.pixel_width), i32(r.pixel_height))
	gl.Disable(gl.SCISSOR_TEST)
	if clear_it {
		renderer_clear_frame(r, {})
	}
}

// Finishes the innermost target: resolves MSAA and restores the framebuffer,
// viewport, scissor, clear color, clip stack and canvas state.
renderer_end_target :: proc(r: ^Renderer, loc := #caller_location) {
	assert(r.depth > 0, "no active render target", loc)
	renderer_flush(r)
	renderer_check_state(r, loc)
	r.depth -= 1
	f := &r.targets[r.depth]
	rt := f.target
	if rt.samples > 0 {
		// the blit is clipped by the scissor
		gl.Disable(gl.SCISSOR_TEST)
		gl.BindFramebuffer(gl.READ_FRAMEBUFFER, rt.msaa_fbo)
		gl.BindFramebuffer(gl.DRAW_FRAMEBUFFER, rt.resolve_fbo)
		w, h := i32(rt.texture.width), i32(rt.texture.height)
		gl.BlitFramebuffer(
			0,
			0,
			w,
			h,
			0,
			0,
			w,
			h,
			gl.COLOR_BUFFER_BIT,
			gl.NEAREST,
		)
	}
	rt.active = false
	f.target = nil

	r.state = f.state
	gl.BindFramebuffer(gl.FRAMEBUFFER, r.state.framebuffer)
	v := r.state.viewport
	gl.Viewport(v.x, v.y, v.z, v.w)
	renderer_clear_color(r, r.state.clear_color)
	program_tracker_invalidate(&r.programs)
	r.pixel_width = f.pixel_width
	r.pixel_height = f.pixel_height
	r.clips, f.clips = f.clips, r.clips
	clear(&f.clips.rects)
	canvas_swap_frame(&r.canvas, &f.canvas)
	clip_reapply(r)
}

renderer_in_target :: proc(r: ^Renderer) -> bool {
	return r.depth > 0
}

// True if `id` is the color of an active target: drawing it would be a
// feedback loop.
renderer_is_target_texture :: proc(r: ^Renderer, id: u32) -> bool {
	for f in r.targets[:r.depth] {
		if f.target.texture.id == id {
			return true
		}
	}
	return false
}

// Reads an inactive target back as a straight-alpha, top-down image; false
// if the target is invalid.
renderer_target_to_image :: proc(
	r: ^Renderer,
	rt: ^Render_Target,
	allocator := context.allocator,
	loc := #caller_location,
) -> (
	image: Image,
	ok: bool,
) {
	assert(!rt.active, "readback of an active render target", loc)
	if !render_target_is_valid(rt^) {
		return
	}
	image = image_make(rt.texture.width, rt.texture.height, allocator, loc)
	gl.BindFramebuffer(gl.READ_FRAMEBUFFER, rt.resolve_fbo)
	gl.ReadPixels(
		0,
		0,
		i32(image.width),
		i32(image.height),
		gl.RGBA,
		gl.UNSIGNED_BYTE,
		raw_data(image.pixels),
	)
	gl.BindFramebuffer(gl.READ_FRAMEBUFFER, r.state.framebuffer)
	unpremultiply(image.pixels)
	image_flip_vertical(&image)
	return image, true
}

// Premultiplied RGBA8 to straight alpha in place: rgb * 255 / a, rounded and
// clamped.
unpremultiply :: proc(pixels: []u8) {
	for i := 0; i + 3 < len(pixels); i += 4 {
		a := u32(pixels[i + 3])
		if a == 0 || a == 255 {
			continue
		}
		for k in 0 ..< 3 {
			v := (u32(pixels[i + k]) * 255 + a / 2) / a
			pixels[i + k] = u8(min(v, 255))
		}
	}
}
