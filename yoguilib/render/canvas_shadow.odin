// Canvas shadows: a mask with the alpha of the paint is drawn into offscreen
// target 0, blurred through target 1, then composited with the shadow color
// at the offset under the canvas clip, so that the shadow alpha is that of
// the shadow color times that of the paint, as in HTML.
package render

import "core:math"
import gl "vendor:OpenGL"

// What `Canvas.verts` holds for a shadow.
@(private)
Shadow_Shape :: enum {
	// Fan triangles, filled by stencil-then-cover.
	Fill,
	// Stroke triangles, drawn directly.
	Stroke,
}

// A shadow pass in progress: `x`, `y`, `width`, `height` are its box in mask
// pixels (y down), `scale` mask pixels per logic unit.
@(private = "file")
Shadow_Pass :: struct {
	x, y, width, height: int,
	scale:               f32,
	sigma:               f32,
}

// The logic position of the mask origin.
@(private = "file")
shadow_origin :: proc(p: Shadow_Pass) -> Point {
	return {f32(p.x), f32(p.y)} / p.scale
}

// The logic size of the mask viewport.
@(private = "file")
shadow_size :: proc(p: Shadow_Pass) -> Point {
	return {f32(p.width), f32(p.height)} / p.scale
}

// The box of a pass: the bounds of `cv.verts` padded by 3 sigma, limited to
// what can reach the visible area after the offset (padded too, so that the
// blur reads every pixel it needs there). False when nothing is visible.
@(private = "file")
canvas_shadow_box :: proc(
	cv: ^Canvas,
	sigma, scale: f32,
) -> (
	pass: Shadow_Pass,
	ok: bool,
) {
	visible := renderer_clip_rect(cv.r)
	if !(visible.width > 0) || !(visible.height > 0) {
		return
	}
	b := vertex_bounds(cv.verts[:])
	pad := math.ceil(3 * sigma) + 1
	off := cv.state.shadow.offset * scale
	vx0 := visible.x * scale - off.x
	vy0 := visible.y * scale - off.y
	vx1 := (visible.x + visible.width) * scale - off.x
	vy1 := (visible.y + visible.height) * scale - off.y
	rx0, ry0 := b.x * scale, b.y * scale
	rx1, ry1 := (b.x + b.width) * scale, (b.y + b.height) * scale
	if rx0 - pad >= vx1 ||
	   rx1 + pad <= vx0 ||
	   ry0 - pad >= vy1 ||
	   ry1 + pad <= vy0 {
		return
	}
	x0 := max(math.floor(rx0), math.floor(vx0)) - pad
	y0 := max(math.floor(ry0), math.floor(vy0)) - pad
	x1 := min(math.ceil(rx1), math.ceil(vx1)) + pad
	y1 := min(math.ceil(ry1), math.ceil(vy1)) + pad
	if !(x1 > x0 && y1 > y0) {
		return
	}
	pass = {int(x0), int(y0), int(x1 - x0), int(y1 - y0), scale, sigma}
	return pass, true
}

// Binds the cleared mask for the shadow of `cv.verts`. False (nothing bound:
// the shape is drawn without a shadow) when nothing is visible or the targets
// cannot hold the box.
@(private = "file")
canvas_begin_shadow :: proc(cv: ^Canvas) -> (pass: Shadow_Pass, ok: bool) {
	r := cv.r
	total := renderer_scaling(r)
	blur := shadow_blur_from_sigma_px(cv.state.shadow.blur * 0.5 * total)
	pass = canvas_shadow_box(
		cv,
		blur.sigma,
		total / f32(blur.downsample),
	) or_return
	a, b := &r.offscreen[0], &r.offscreen[1]
	offscreen_ensure_size(a, r, pass.width, pass.height) or_return
	if blur.sigma > 0 {
		offscreen_ensure_size(b, r, pass.width, pass.height) or_return
	}
	renderer_flush(r)
	offscreen_bind(a, pass.width, pass.height, true)
	return pass, true
}

// Blurs the mask, restores the target and composites the shadow.
@(private = "file")
canvas_end_shadow :: proc(cv: ^Canvas, p: Shadow_Pass) {
	r := cv.r
	a, b := &r.offscreen[0], &r.offscreen[1]
	if p.sigma > 0 {
		offscreen_bind(b, p.width, p.height, false)
		renderer_blur_pass(r, a, p.width, p.height, p.sigma, false)
		offscreen_bind(a, p.width, p.height, false)
		renderer_blur_pass(r, b, p.width, p.height, p.sigma, true)
	}
	renderer_restore_target(r)

	// inset by half a mask pixel (of alpha 0: the box is padded), so that
	// filtering reads nothing outside of the region
	tw, th := f32(a.width), f32(a.height)
	w, h := f32(p.width - 1), f32(p.height - 1)
	shadow := cv.state.shadow
	dest := Rect {
		(f32(p.x) + 0.5) / p.scale + shadow.offset.x,
		(f32(p.y) + 0.5) / p.scale + shadow.offset.y,
		w / p.scale,
		h / p.scale,
	}
	// GL rows grow upward while logic y grows downward: flip v
	uv := Rect{0.5 / tw, (f32(p.height) - 0.5) / th, w / tw, -h / th}
	vertices := quad_vertices(dest, uv)
	stencil_begin_clip_test(cv.state.clip_count > 0)
	blend_straight()
	canvas_draw_textured(
		cv,
		a.texture,
		vertices[:],
		shadow.color,
		.Straight,
		renderer_logic_size(r),
	)
	stencil_end()
}

// Shadow of `cv.verts` painted with `style`.
@(private)
canvas_draw_shadow :: proc(
	cv: ^Canvas,
	shape: Shadow_Shape,
	rule: Fill_Rule,
	style: ^Fill_Style,
) {
	pass, ok := canvas_begin_shadow(cv)
	if !ok {
		return
	}
	origin := shadow_origin(pass)
	size := shadow_size(pass)
	clear(&cv.shadow_verts)
	for i := 0; i + 1 < len(cv.verts); i += 2 {
		append(
			&cv.shadow_verts,
			cv.verts[i] - origin.x,
			cv.verts[i + 1] - origin.y,
		)
	}
	switch shape {
	case .Fill:
		stencil_begin_winding(rule)
		blend_straight()
		p := renderer_use_at(cv.r, .Color, {}, size)
		pipeline_draw(p, gl.TRIANGLES, cv.shadow_verts[:])
		stencil_begin_cover(rule, false)
		cover := rect_vertices({0, 0, size.x, size.y})
		canvas_draw_mask_paint(cv, cover[:], style, origin, size)
		stencil_end()
	case .Stroke:
		// no blending: overlapping triangles rewrite the same alpha
		canvas_draw_mask_paint(cv, cv.shadow_verts[:], style, origin, size)
	}
	canvas_end_shadow(cv, pass)
}

// The gradient of `style` in the mask at `origin`, with white stops: the
// composite tints the mask color too, so only the alphas matter.
@(private = "file")
canvas_mask_gradient :: proc(
	cv: ^Canvas,
	style: ^Fill_Style,
	origin: Point,
) -> Gradient_Uniforms {
	inverse := transform_mul(
		transform_inverse(cv.state.transform),
		transform_translation(origin),
	)
	u := canvas_gradient_uniforms(style, inverse)
	for &c in u.stop_colors[:u.stop_count] {
		c.rgb = {1, 1, 1}
	}
	return u
}

// Writes the alpha of `style` over the triangles, without blending, so that
// the mask alpha equals the paint alpha.
@(private = "file")
canvas_draw_mask_paint :: proc(
	cv: ^Canvas,
	verts: []f32,
	style: ^Fill_Style,
	origin, size: Point,
) {
	// the next draw turns blending on again
	gl.Disable(gl.BLEND)
	switch &s in style {
	case nil:
		p := renderer_use_at(cv.r, .Color, WHITE, size)
		pipeline_draw(p, gl.TRIANGLES, verts)
	case Color:
		p := renderer_use_at(cv.r, .Color, {1, 1, 1, s.a}, size)
		pipeline_draw(p, gl.TRIANGLES, verts)
	case Linear_Gradient, Radial_Gradient:
		u := canvas_mask_gradient(cv, style, origin)
		renderer_draw_gradient(cv.r, verts, &u, size)
	case Pattern:
		u := canvas_pattern_uniforms(
			cv,
			s,
			transform_translation(origin),
			.Alpha_Mask,
		)
		renderer_draw_pattern(cv.r, verts, &u, size)
	}
}

// Moves the (x, y) of `cv.image_verts` into `cv.verts`, for the box.
@(private = "file")
canvas_image_positions :: proc(cv: ^Canvas) {
	clear(&cv.verts)
	for i := 0; i + 3 < len(cv.image_verts); i += 4 {
		append(&cv.verts, cv.image_verts[i], cv.image_verts[i + 1])
	}
}

// `cv.image_verts` moved to the mask origin, into `cv.shadow_verts`.
@(private = "file")
canvas_image_shadow_verts :: proc(cv: ^Canvas, origin: Point) {
	clear(&cv.shadow_verts)
	v := cv.image_verts[:]
	for i := 0; i + 3 < len(v); i += 4 {
		append(
			&cv.shadow_verts,
			v[i] - origin.x,
			v[i + 1] - origin.y,
			v[i + 2],
			v[i + 3],
		)
	}
}

// The texture alpha times `alpha` of the image triangles. `MAX` blending, so
// that overlapping glyph quads neither erase nor darken their neighbors.
@(private = "file")
canvas_image_mask :: proc(
	cv: ^Canvas,
	texture: u32,
	alpha: f32,
	pass: Shadow_Pass,
) {
	canvas_image_shadow_verts(cv, shadow_origin(pass))
	gl.Enable(gl.BLEND)
	gl.BlendEquation(gl.MAX)
	canvas_draw_textured(
		cv,
		texture,
		cv.shadow_verts[:],
		{1, 1, 1, alpha},
		.Alpha_Mask,
		shadow_size(pass),
	)
	gl.BlendEquation(gl.FUNC_ADD)
}

// Shadow of the image triangles of `texture`.
@(private)
canvas_draw_image_shadow :: proc(cv: ^Canvas, texture: u32, alpha: f32) {
	canvas_image_positions(cv)
	pass, ok := canvas_begin_shadow(cv)
	if !ok {
		return
	}
	canvas_image_mask(cv, texture, alpha, pass)
	canvas_end_shadow(cv, pass)
}

// Shadow of the glyph quads in `cv.image_verts`, masked by `atlas` and
// painted with `style`.
@(private)
canvas_draw_text_shadow :: proc(cv: ^Canvas, atlas: u32, style: ^Fill_Style) {
	canvas_image_positions(cv)
	pass, ok := canvas_begin_shadow(cv)
	if !ok {
		return
	}
	origin := shadow_origin(pass)
	size := shadow_size(pass)
	switch &s in style {
	case nil:
		canvas_image_mask(cv, atlas, 1, pass)
	case Color:
		canvas_image_mask(cv, atlas, s.a, pass)
	case Linear_Gradient, Radial_Gradient:
		canvas_image_shadow_verts(cv, origin)
		u := canvas_mask_gradient(cv, style, origin)
		blend_straight()
		gl.BlendEquation(gl.MAX)
		renderer_draw_gradient(cv.r, cv.shadow_verts[:], &u, size, atlas)
		gl.BlendEquation(gl.FUNC_ADD)
	case Pattern:
		canvas_image_shadow_verts(cv, origin)
		u := canvas_pattern_uniforms(
			cv,
			s,
			transform_translation(origin),
			.Alpha_Mask,
		)
		blend_straight()
		gl.BlendEquation(gl.MAX)
		renderer_draw_pattern(cv.r, cv.shadow_verts[:], &u, size, atlas)
		gl.BlendEquation(gl.FUNC_ADD)
	}
	canvas_end_shadow(cv, pass)
}
