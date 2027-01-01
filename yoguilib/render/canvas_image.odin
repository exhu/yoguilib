// Images on the canvas: textured triangles under the transform, clip and
// shadow (unlike `renderer_draw_image`, which ignores all three).
package render

import gl "vendor:OpenGL"

// Draws the whole texture stretched to `dest`, multiplied by `tint`.
canvas_draw_image :: proc(cv: ^Canvas, t: Texture, dest: Rect, tint := WHITE) {
	src := Rect{0, 0, f32(t.width), f32(t.height)}
	canvas_draw_image_region(cv, t, dest, src, tint)
}

// Draws the `src` region (texture pixels, top-left origin; sampling clamps to
// the edge) of `t` stretched to `dest`, multiplied by `tint` (straight alpha).
// The shadow mask is the texture alpha times that of the tint. Premultiplied
// and bottom-up textures are handled. Nothing is drawn for a destroyed
// texture, an empty or non-finite rect, or a transparent tint. `t` must not
// belong to an active render target.
canvas_draw_image_region :: proc(
	cv: ^Canvas,
	t: Texture,
	dest, src: Rect,
	tint := WHITE,
) {
	drawable :: proc(r: Rect) -> bool {
		return rect_is_finite(r) && r.width > 0 && r.height > 0
	}
	if t.id == 0 || !drawable(src) || !drawable(dest) || !(tint.a > 0) {
		return
	}
	assert(
		!renderer_is_target_texture(cv.r, t.id),
		"drawing the texture of an active render target (feedback loop)",
	)
	clear(&cv.image_verts)
	canvas_append_quad(cv, dest, texture_uv(t, src))
	if shadow_is_visible(cv.state.shadow) {
		canvas_draw_image_shadow(cv, t.id, tint.a)
	}
	renderer_flush(cv.r)
	stencil_begin_clip_test(cv.state.clip_count > 0)
	mode := texture_mode_of(t)
	blend_for_mode(mode)
	canvas_draw_textured(
		cv,
		t.id,
		cv.image_verts[:],
		tint,
		mode,
		renderer_logic_size(cv.r),
	)
	stencil_end()
}

// Appends the quad of `dest`, under the transform, to `cv.image_verts`.
@(private)
canvas_append_quad :: proc(cv: ^Canvas, dest, uv: Rect) {
	v := quad_vertices(dest, uv)
	for i := 0; i < len(v); i += 4 {
		p := transform_apply(cv.state.transform, {v[i], v[i + 1]})
		v[i], v[i + 1] = p.x, p.y
	}
	append(&cv.image_verts, ..v[:])
}

// Textured (x, y, u, v) triangles; the blend state is left as it is.
@(private)
canvas_draw_textured :: proc(
	cv: ^Canvas,
	texture: u32,
	vertices: []f32,
	tint: Color,
	mode: Texture_Mode,
	resolution: Point,
) {
	p := renderer_use_at(cv.r, .Texture, tint, resolution)
	gl.Uniform1i(p.locations[.Mode], i32(mode))
	gl.ActiveTexture(gl.TEXTURE0)
	gl.BindTexture(gl.TEXTURE_2D, texture)
	pipeline_draw(p, gl.TRIANGLES, vertices)
	gl.BindTexture(gl.TEXTURE_2D, 0)
}
