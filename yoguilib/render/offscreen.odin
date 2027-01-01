// Offscreen targets of the canvas shadow passes. Not multisampled, and apart
// from `Render_Target`: they bypass the tracked target state, which is
// restored after a pass.
package render

import gl "vendor:OpenGL"
import sdl "vendor:sdl3"

// RGBA8 color texture and depth24-stencil8. It only grows; passes draw into
// its `(0, 0, w, h)` region.
Offscreen_Target :: struct {
	fbo, texture, depth_stencil: u32,
	// Allocated size in pixels.
	width, height:               int,
	// Lowers the size limit below the GL one if positive (for tests).
	max_size:                    int,
}

// Grows to hold at least `w` x `h` pixels. Returns false, keeping the
// current allocation, for a size which is not positive or over the limit;
// returns false and frees the GL objects if the framebuffer is incomplete.
offscreen_ensure_size :: proc(
	o: ^Offscreen_Target,
	r: ^Renderer,
	w, h: int,
) -> bool {
	limit := r.max_target_size
	if o.max_size > 0 {
		limit = min(limit, o.max_size)
	}
	if w <= 0 || h <= 0 || w > limit || h > limit {
		return false
	}
	if w <= o.width && h <= o.height && o.fbo != 0 {
		return true
	}
	nw, nh := max(w, o.width), max(h, o.height)
	if o.fbo == 0 {
		gl.GenFramebuffers(1, &o.fbo)
		gl.GenTextures(1, &o.texture)
	}
	texture_specify(o.texture, nw, nh, 4, nil)
	renderbuffer_delete(&o.depth_stencil)
	o.depth_stencil = renderbuffer_make(gl.DEPTH24_STENCIL8, 0, nw, nh)
	if !framebuffer_attach(r, o.fbo, o.texture, 0, o.depth_stencil) {
		sdl.Log("yoguilib: no offscreen target, no shadow")
		offscreen_destroy(o)
		return false
	}
	o.width, o.height = nw, nh
	return true
}

// Binds the region with viewport and scissor `(0, 0, w, h)`; `clear_it`
// clears it to transparent and the stencil to 0.
offscreen_bind :: proc(o: ^Offscreen_Target, w, h: int, clear_it: bool) {
	assert(o.fbo != 0 && w <= o.width && h <= o.height)
	gl.BindFramebuffer(gl.FRAMEBUFFER, o.fbo)
	gl.Viewport(0, 0, i32(w), i32(h))
	gl.Enable(gl.SCISSOR_TEST)
	gl.Scissor(0, 0, i32(w), i32(h))
	if clear_it {
		gl.ClearColor(0, 0, 0, 0)
		gl.StencilMask(0xFF)
		gl.ClearStencil(0)
		gl.Clear(gl.COLOR_BUFFER_BIT | gl.STENCIL_BUFFER_BIT)
	}
}

// Deletes the GL objects and resets the limit. Safe on a zeroed target.
offscreen_destroy :: proc(o: ^Offscreen_Target) {
	gl.DeleteFramebuffers(1, &o.fbo)
	texture_delete(&o.texture)
	renderbuffer_delete(&o.depth_stencil)
	o^ = {}
}

// Binds the tracked framebuffer, viewport, scissor and clear color again
// after passes which bypassed the tracking.
@(private)
renderer_restore_target :: proc(r: ^Renderer) {
	gl.BindFramebuffer(gl.FRAMEBUFFER, r.state.framebuffer)
	v := r.state.viewport
	gl.Viewport(v.x, v.y, v.z, v.w)
	if len(r.clips.rects) > 0 {
		b := r.clips.box
		gl.Enable(gl.SCISSOR_TEST)
		gl.Scissor(b.x, b.y, b.z, b.w)
	} else {
		gl.Disable(gl.SCISSOR_TEST)
	}
	c := r.state.clear_color
	gl.ClearColor(c.r, c.g, c.b, c.a)
}
