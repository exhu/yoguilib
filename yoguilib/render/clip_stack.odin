// The scissor clip stack: nested logic rects, each intersected with its
// parent, applied as the GL scissor box snapped outward to whole pixels. The
// stack owns the scissor: the test is on exactly while it is not empty.
package render

import "core:math"
import gl "vendor:OpenGL"

Clip_Stack :: struct {
	rects: [dynamic]Rect,
	// Scissor box last set from the stack (`[x, y, w, h]`, see
	// `scissor_box`); valid while the stack is not empty.
	box:   [4]i32,
}

// GL scissor box `[x, y, w, h]` (bottom-left origin) of a logic rect in a
// `pixel_width` x `pixel_height` framebuffer.
scissor_box :: proc(
	rect: Rect,
	pixel_width, pixel_height: int,
	scale: f32,
) -> [4]i32 {
	if !rect_is_finite(rect) || !is_finite(scale) {
		return {}
	}
	pw, ph := f32(pixel_width), f32(pixel_height)
	x, y := rect.x * scale, rect.y * scale
	// Snap outward to whole pixels: floor the left/top edges and ceil the
	// right/bottom edges independently. Truncating origin and size
	// separately would pull the right/bottom edge inward by up to ~2 px for
	// fractional rects (e.g. cursor-positioned tooltips).
	left := min(math.floor(max(x, 0)), pw)
	top := min(math.floor(max(y, 0)), ph)
	right := max(left, math.ceil(min(pw, x + rect.width * scale)))
	bottom := max(top, math.ceil(min(ph, y + rect.height * scale)))
	return {i32(left), i32(ph - bottom), i32(right - left), i32(bottom - top)}
}

// Clips to `rect` intersected with the current clip (or the viewport).
renderer_push_clip :: proc(r: ^Renderer, rect: Rect) {
	n := len(r.clips.rects)
	size := renderer_logic_size(r)
	active := r.clips.rects[n - 1] if n > 0 else Rect{0, 0, size.x, size.y}
	append(&r.clips.rects, rect_intersect(active, rect))
	clip_apply(r, n > 0)
}

// Removes the innermost clip; does nothing without one.
renderer_pop_clip :: proc(r: ^Renderer) {
	if len(r.clips.rects) == 0 {
		return
	}
	pop(&r.clips.rects)
	if len(r.clips.rects) == 0 {
		clip_disable(r)
	} else {
		clip_apply(r, true)
	}
}

// Replaces the whole stack with `rect`.
renderer_set_clip :: proc(r: ^Renderer, rect: Rect) {
	was_on := len(r.clips.rects) > 0
	clear(&r.clips.rects)
	append(&r.clips.rects, rect)
	clip_apply(r, was_on)
}

renderer_reset_clip :: proc(r: ^Renderer) {
	if len(r.clips.rects) > 0 {
		clear(&r.clips.rects)
		clip_disable(r)
	}
}

// Visible area in logic units: the innermost clip within the viewport, or
// the whole viewport.
renderer_clip_rect :: proc(r: ^Renderer) -> Rect {
	size := renderer_logic_size(r)
	viewport := Rect{0, 0, size.x, size.y}
	n := len(r.clips.rects)
	return(
		rect_intersect(viewport, r.clips.rects[n - 1]) if n > 0 else viewport \
	)
}

@(private = "file")
clip_disable :: proc(r: ^Renderer) {
	renderer_flush(r)
	gl.Disable(gl.SCISSOR_TEST)
	telemetry_clip_change()
}

// Sets the scissor to the top of a non-empty stack, unless it is on with
// that box already: a redundant change would break up batches.
@(private = "file")
clip_apply :: proc(r: ^Renderer, was_on: bool) {
	box := scissor_box(
		r.clips.rects[len(r.clips.rects) - 1],
		r.pixel_width,
		r.pixel_height,
		renderer_scaling(r),
	)
	if was_on && box == r.clips.box {
		return
	}
	renderer_flush(r)
	gl.Enable(gl.SCISSOR_TEST)
	gl.Scissor(box.x, box.y, box.z, box.w)
	r.clips.box = box
	telemetry_clip_change()
}

// Sets the scissor again from the stack, after the viewport, the scaling or
// the framebuffer changed.
@(private)
clip_reapply :: proc(r: ^Renderer) {
	if len(r.clips.rects) == 0 {
		gl.Disable(gl.SCISSOR_TEST)
	} else {
		clip_apply(r, false)
	}
}
