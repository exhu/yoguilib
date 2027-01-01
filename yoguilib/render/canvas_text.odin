// Canvas text: glyph quads of the shared atlas, rasterized at the effective
// scale. Solid colors go to the renderer's text batch; other paints are drawn
// through the glyph alpha as a mask.
//
// `canvas_stroke_text` draws an SDL_ttf outline ring: caps, joins and dashes
// are ignored. The direction affects only the `Start` and `End` alignment.
package render

import "core:math"

// Largest outline ring width in bitmap pixels.
@(private = "file")
MAX_TEXT_OUTLINE_PX :: 64

// Font used by text procs; ignored with a size which is not positive and
// finite. The name is borrowed while set.
canvas_set_font :: proc(cv: ^Canvas, font: Font_Spec) {
	if is_finite(font.size) && font.size > 0 {
		cv.state.font = font
	}
}

canvas_set_text_align :: proc(cv: ^Canvas, align: Text_Align) {
	cv.state.text_align = align
}

canvas_set_text_baseline :: proc(cv: ^Canvas, baseline: Text_Baseline) {
	cv.state.text_baseline = baseline
}

canvas_set_direction :: proc(cv: ^Canvas, direction: Text_Direction) {
	cv.state.direction = direction
}

// Display scaling times the transform scale.
@(private = "file")
canvas_raster_scale :: proc(cv: ^Canvas) -> f32 {
	det := transform_determinant(cv.state.transform)
	return renderer_scaling(cv.r) * math.sqrt(abs(det))
}

// The current font at the raster scale (the display scaling alone for a
// degenerate transform); nil if it cannot be opened.
@(private = "file")
canvas_text_font :: proc(cv: ^Canvas) -> ^Font {
	s := canvas_raster_scale(cv)
	if !(s > 0) {
		s = renderer_scaling(cv.r)
	}
	return renderer_font_at_scale(
		cv.r,
		cv.state.font.size,
		cv.state.font.name,
		s,
	)
}

@(private = "file")
canvas_metrics_of :: proc(f: ^Font, text: string) -> Text_Metrics {
	// bitmap pixels per user unit (the quantized font scale)
	q := font_scaled_size(f) / f.size
	return {
		font_measure(f, text).x / q,
		f32(font_ascent(f)) / q,
		f32(abs(font_descent(f))) / q,
	}
}

// `text` in user units with the current font, rasterized as
// `canvas_fill_text` would. Zeros for empty text.
canvas_measure_text :: proc(cv: ^Canvas, text: string) -> Text_Metrics {
	if len(text) == 0 {
		return {}
	}
	f := canvas_text_font(cv)
	if f == nil {
		return {}
	}
	return canvas_metrics_of(f, text)
}

// Fills `text` at `pos` with the fill style, font, alignment, baseline and
// direction, under the transform, clip and shadow.
canvas_fill_text :: proc(cv: ^Canvas, text: string, pos: Point) {
	canvas_draw_text(cv, text, pos, math.INF_F32, 0)
}

// `canvas_fill_text`, squeezed horizontally about `pos` to `max_width` user
// units if wider. Nothing is drawn unless `max_width` is positive and finite.
canvas_fill_text_max_width :: proc(
	cv: ^Canvas,
	text: string,
	pos: Point,
	max_width: f32,
) {
	if is_finite(max_width) && max_width > 0 {
		canvas_draw_text(cv, text, pos, max_width, 0)
	}
}

// Strokes the outline of `text` with the stroke style: a ring
// `max(1, round(line_width * scale / 2))` pixels (at most 64) wide to each
// side of the glyph edge.
canvas_stroke_text :: proc(cv: ^Canvas, text: string, pos: Point) {
	canvas_draw_text(cv, text, pos, math.INF_F32, canvas_outline_px(cv))
}

// `canvas_stroke_text` squeezed like `canvas_fill_text_max_width`.
canvas_stroke_text_max_width :: proc(
	cv: ^Canvas,
	text: string,
	pos: Point,
	max_width: f32,
) {
	if is_finite(max_width) && max_width > 0 {
		canvas_draw_text(cv, text, pos, max_width, canvas_outline_px(cv))
	}
}

@(private = "file")
canvas_outline_px :: proc(cv: ^Canvas) -> int {
	// the outline is centered on the contour: radius = line width / 2
	px := 0.5 * cv.state.line_width * canvas_raster_scale(cv)
	if !is_finite(px) {
		return 1
	}
	return int(clamp(math.round(px), 1, MAX_TEXT_OUTLINE_PX))
}

// Where the glyphs of a run go.
@(private = "file")
Text_Placement :: struct {
	// Bitmap pixels per user unit.
	q:      f32,
	origin: Point,
	// Horizontal squeeze.
	sx:     f32,
	texel:  f32,
}

@(private = "file")
Glyph_Quad :: struct {
	dest, uv: Rect,
}

// The local rect and atlas coordinates of `g`.
@(private = "file")
glyph_quad :: proc(g: Run_Glyph, p: Text_Placement) -> Glyph_Quad {
	return {
		{
			p.origin.x + f32(g.dx) / p.q * p.sx,
			p.origin.y + f32(g.dy) / p.q,
			f32(g.dw) / p.q * p.sx,
			f32(g.dh) / p.q,
		},
		{
			(f32(g.slot.x) + f32(g.src_x)) * p.texel,
			(f32(g.slot.y) + f32(g.src_y)) * p.texel,
			f32(g.src_w) * p.texel,
			f32(g.src_h) * p.texel,
		},
	}
}

// Queues the glyphs of a run, painted with `color`, into the text batch.
@(private = "file")
canvas_queue_text :: proc(
	cv: ^Canvas,
	atlas: u32,
	glyphs: []Run_Glyph,
	p: Text_Placement,
	color: Color,
) {
	r := cv.r
	batch := &r.text.batch
	xf := cv.state.transform
	stencil := cv.state.clip_count > 0
	packed: [4]u8
	for v, i in color {
		packed[i] = u8(clamp(v, 0, 1) * 255 + 0.5)
	}
	for g in glyphs {
		if g.slot.w <= 0 {
			continue
		}
		q := glyph_quad(g, p)
		x0, y0 := q.dest.x, q.dest.y
		x1, y1 := x0 + q.dest.width, y0 + q.dest.height
		u0, v0 := q.uv.x, q.uv.y
		u1, v1 := u0 + q.uv.width, v0 + q.uv.height
		p0 := transform_apply(xf, {x0, y0})
		p1 := transform_apply(xf, {x1, y0})
		p2 := transform_apply(xf, {x0, y1})
		p3 := transform_apply(xf, {x1, y1})
		if text_batch_needs_flush(batch, atlas, stencil) {
			renderer_flush(r)
		}
		text_batch_push(
			batch,
			atlas,
			stencil,
			{
				{p0.x, p0.y, u0, v0, packed},
				{p1.x, p1.y, u1, v0, packed},
				{p2.x, p2.y, u0, v1, packed},
				{p3.x, p3.y, u1, v1, packed},
			},
		)
	}
}

// Draws the glyph fill (`outline` 0) or the outline ring of that width,
// painted with the stroke style; an infinite `max_width` is no limit.
@(private = "file")
canvas_draw_text :: proc(
	cv: ^Canvas,
	text: string,
	pos: Point,
	max_width: f32,
	outline: int,
) {
	style := &cv.state.stroke if outline > 0 else &cv.state.fill
	if len(text) == 0 ||
	   !point_is_finite(pos) ||
	   !canvas_paint_drawable(cv, style) ||
	   !transform_is_invertible(cv.state.transform) {
		return
	}
	r := cv.r
	f := canvas_text_font(cv)
	if f == nil {
		return
	}
	run := renderer_text_run(r, text, f, outline)
	if run == nil {
		return
	}
	atlas := r.text.cache.atlas.texture
	atlas_size := r.text.cache.atlas.size
	if atlas == 0 || atlas_size <= 0 {
		return
	}
	glyphs := text_cache_glyphs(&r.text.cache, run)

	q := font_scaled_size(f) / f.size
	m := canvas_metrics_of(f, text)
	off := text_anchor_offset(
		m,
		cv.state.text_align,
		cv.state.text_baseline,
		cv.state.direction,
	)
	// the squeeze is about the anchor
	sx := max_width / m.width if m.width > max_width else 1
	margin := f32(outline) / q
	place := Text_Placement {
		q      = q,
		origin = {pos.x + off.x * sx - margin * sx, pos.y + off.y - margin},
		sx     = sx,
		texel  = 1 / f32(atlas_size),
	}

	color := BLACK
	solid := true
	switch s in style {
	case nil:
	case Color:
		color = s
	case Linear_Gradient, Radial_Gradient, Pattern:
		solid = false
	}
	shadow := shadow_is_visible(cv.state.shadow)
	if solid && !shadow {
		canvas_queue_text(cv, atlas, glyphs, place, color)
		return
	}
	clear(&cv.image_verts)
	for g in glyphs {
		if g.slot.w > 0 {
			quad := glyph_quad(g, place)
			canvas_append_quad(cv, quad.dest, quad.uv)
		}
	}
	if len(cv.image_verts) == 0 {
		return
	}
	if shadow {
		canvas_draw_text_shadow(cv, atlas, style)
	}
	if solid {
		canvas_queue_text(cv, atlas, glyphs, place, color)
		return
	}
	renderer_flush(r)
	stencil_begin_clip_test(cv.state.clip_count > 0)
	canvas_draw_masked_paint(cv, cv.image_verts[:], atlas, style)
	stencil_end()
}

// Gradient or pattern over (x, y, u, v) triangles, its alpha multiplied by
// that of `mask`.
@(private = "file")
canvas_draw_masked_paint :: proc(
	cv: ^Canvas,
	vertices: []f32,
	mask: u32,
	style: ^Fill_Style,
) {
	size := renderer_logic_size(cv.r)
	#partial switch s in style {
	case Linear_Gradient, Radial_Gradient:
		u := canvas_gradient_uniforms(
			style,
			transform_inverse(cv.state.transform),
		)
		blend_straight()
		renderer_draw_gradient(cv.r, vertices, &u, size, mask)
	case Pattern:
		mode := texture_mode_of(s.texture^)
		u := canvas_pattern_uniforms(cv, s, TRANSFORM_IDENTITY, mode)
		blend_for_mode(mode)
		renderer_draw_pattern(cv.r, vertices, &u, size, mask)
	}
}
