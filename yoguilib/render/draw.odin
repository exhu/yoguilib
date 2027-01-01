package render

// Flat, rounded, dashed, relief and textured primitives.

import "core:math"
import gl "vendor:OpenGL"

// How the texture shader combines a texture with the tint (`uMode`).
Texture_Mode :: enum {
	// `texture * tint`, straight-alpha blending.
	Straight,
	// Premultiplied texture (e.g. a render target): `texture * (tint.rgb *
	// tint.a, tint.a)`, premultiplied blending.
	Premultiplied,
	// White with alpha `texture.a * tint.a` (shadow masks).
	Alpha_Mask,
}

// Makes the program of `kind` current and uploads the logic viewport size
// and the color.
@(private)
renderer_use :: proc(
	r: ^Renderer,
	kind: Pipeline_Kind,
	color: Color,
) -> ^Pipeline {
	return renderer_use_at(r, kind, color, renderer_logic_size(r))
}

// `renderer_use` for a viewport of `resolution` logic units.
@(private)
renderer_use_at :: proc(
	r: ^Renderer,
	kind: Pipeline_Kind,
	color: Color,
	resolution: Point,
) -> ^Pipeline {
	p := &r.pipelines[kind]
	program_tracker_use(&r.programs, p.program)
	vec2_cache_upload(
		&p.resolution,
		p.locations[.Resolution],
		resolution,
		program_tracker_epoch(&r.programs),
	)
	gl.Uniform4f(p.locations[.Color], color.r, color.g, color.b, color.a)
	return p
}

// Flat triangles or lines of vec2 vertices with alpha blending.
@(private = "file")
renderer_draw_flat :: proc(
	r: ^Renderer,
	mode: u32,
	vertices: []f32,
	color: Color,
) {
	blend_straight()
	pipeline_draw(renderer_use(r, .Color, color), mode, vertices)
}

renderer_fill_rect :: proc(r: ^Renderer, rect: Rect, color: Color) {
	renderer_flush(r)
	vertices := rect_vertices(rect)
	renderer_draw_flat(r, gl.TRIANGLES, vertices[:], color)
}

// A 1 pixel line.
renderer_draw_thin_line :: proc(r: ^Renderer, p1, p2: Point, color: Color) {
	renderer_flush(r)
	vertices := [4]f32{p1.x, p1.y, p2.x, p2.y}
	renderer_draw_flat(r, gl.LINES, vertices[:], color)
}

// A line `width` logic units thick, dashed if both lengths of `dash` are
// positive. A non-positive width or a zero length draws nothing.
renderer_draw_line :: proc(
	r: ^Renderer,
	p1, p2: Point,
	width: f32,
	color: Color,
	dash := Dash_Pattern{},
) {
	renderer_flush(r)
	if !is_finite(width) ||
	   !(width > 0) ||
	   !point_is_finite(p1) ||
	   !point_is_finite(p2) {
		return
	}
	delta := p2 - p1
	length := math.sqrt(delta.x * delta.x + delta.y * delta.y)
	if !is_finite(length) || !(length > 0) {
		return
	}
	unit := delta / length
	normal := Point{-unit.y, unit.x} * (width * 0.5)

	quad :: proc(a, b, n: Point) -> [12]f32 {
		return {
			a.x + n.x,
			a.y + n.y,
			a.x - n.x,
			a.y - n.y,
			b.x - n.x,
			b.y - n.y,
			a.x + n.x,
			a.y + n.y,
			b.x - n.x,
			b.y - n.y,
			b.x + n.x,
			b.y + n.y,
		}
	}

	if !is_finite(dash.dash) ||
	   !is_finite(dash.gap) ||
	   !(dash.dash > 0) ||
	   !(dash.gap > 0) {
		vertices := quad(p1, p2, normal)
		renderer_draw_flat(r, gl.TRIANGLES, vertices[:], color)
		return
	}

	period := dash.dash + dash.gap
	if !is_finite(period) {
		return
	}
	vertices := make([dynamic]f32, context.temp_allocator)
	for at: f32 = 0; at < length; {
		end := min(at + dash.dash, length)
		if end > at {
			q := quad(p1 + unit * at, p1 + unit * end, normal)
			append(&vertices, ..q[:])
		}
		next := at + period
		if next <= at {
			break
		}
		at = next
	}
	renderer_draw_flat(r, gl.TRIANGLES, vertices[:], color)
}

// An outline `line_width` thick growing inside `rect`.
renderer_draw_rect :: proc(
	r: ^Renderer,
	rect: Rect,
	color: Color,
	line_width: f32 = 1,
) {
	renderer_flush(r)
	if !rect_is_finite(rect) ||
	   !is_finite(line_width) ||
	   !(rect.width > 0 && rect.height > 0 && line_width > 0) {
		return
	}
	lw := min(line_width, min(rect.width, rect.height) * 0.5)
	x, y, w, h := rect.x, rect.y, rect.width, rect.height
	// four strips which do not overlap: top, bottom, left, right
	strips := [4]Rect {
		{x, y, w, lw},
		{x, y + h - lw, w, lw},
		{x, y + lw, lw, h - 2 * lw},
		{x + w - lw, y + lw, lw, h - 2 * lw},
	}
	vertices: [48]f32
	for strip, i in strips {
		v := rect_vertices(strip)
		copy(vertices[i * 12:], v[:])
	}
	renderer_draw_flat(r, gl.TRIANGLES, vertices[:], color)
}

// `renderer_draw_rect` with dashes along the perimeter.
renderer_draw_rect_dashed :: proc(
	r: ^Renderer,
	rect: Rect,
	line_width: f32,
	dash: Dash_Pattern,
	color: Color,
) {
	renderer_draw_round_rect(r, rect, 0, line_width, color, dash)
}

// An anti-aliased filled rounded rectangle; `radius` is clamped to half the
// smaller side.
renderer_fill_round_rect :: proc(
	r: ^Renderer,
	rect: Rect,
	radius: f32,
	color: Color,
) {
	renderer_draw_round_rect(r, rect, radius, 0, color)
}

// An outline `line_width` thick growing inside `rect` (0 fills).
renderer_draw_round_rect :: proc(
	r: ^Renderer,
	rect: Rect,
	radius, line_width: f32,
	color: Color,
	dash := Dash_Pattern{},
) {
	renderer_flush(r)
	if !rect_is_finite(rect) || !(rect.width > 0 && rect.height > 0) {
		return
	}
	half := Point{rect.width, rect.height} * 0.5
	corner: f32
	if is_finite(radius) && radius > 0 {
		corner = min(radius, half.x, half.y)
	}
	px := 1 / renderer_scaling(r)
	blend_straight()
	p := renderer_use(r, .Round_Rect, color)
	gl.Uniform2f(p.locations[.Half_Size], half.x, half.y)
	gl.Uniform1f(p.locations[.Radius], corner)
	gl.Uniform1f(p.locations[.Line_Width], line_width)
	gl.Uniform1f(p.locations[.Dash_Len], dash.dash)
	gl.Uniform1f(p.locations[.Gap_Len], dash.gap)
	gl.Uniform1f(p.locations[.Pixel_Size], px)
	renderer_draw_local_quad(p, rect, px)
}

// The quad of `rect` with room for the anti-aliased edge; the second
// attribute is the position relative to the center.
@(private = "file")
renderer_draw_local_quad :: proc(p: ^Pipeline, rect: Rect, px: f32) {
	margin := px * 2
	dest := Rect {
		rect.x - margin,
		rect.y - margin,
		rect.width + margin * 2,
		rect.height + margin * 2,
	}
	local := Rect {
		-rect.width * 0.5 - margin,
		-rect.height * 0.5 - margin,
		dest.width,
		dest.height,
	}
	vertices := quad_vertices(dest, local)
	pipeline_draw(p, gl.TRIANGLES, vertices[:])
}

// The fill or the outline of `shape` with relief shading of `color`.
renderer_draw_relief :: proc(r: ^Renderer, shape: Relief_Shape, color: Color) {
	renderer_flush(r)
	rect := shape.rect
	if !rect_is_finite(rect) || !(rect.width > 0 && rect.height > 0) {
		return
	}
	half := Point{rect.width, rect.height} * 0.5
	px := 1 / renderer_scaling(r)
	across := shape.fill == .Horizontal || shape.fill == .Horizontal_Fade
	span := shape.gradient_rect
	if !(span.width > 0 && span.height > 0) {
		span = rect
	}
	// middle and half length of the gradient on its axis, from the center
	center := span.y + span.height * 0.5 - rect.y - half.y
	half_span := span.height * 0.5
	if across {
		center = span.x + span.width * 0.5 - rect.x - half.x
		half_span = span.width * 0.5
	}
	// `uGradient` of the shader
	gradient: i32
	switch shape.fill {
	case .None:
		gradient = 0
	case .Vertical, .Horizontal:
		gradient = 1
	case .Vertical_Fade, .Horizontal_Fade:
		gradient = 2
	}

	blend_straight()
	p := renderer_use(r, .Relief, color)
	l := &p.locations
	gl.Uniform2f(l[.Half_Size], half.x, half.y)
	gl.Uniform1f(l[.Radius], clamp(shape.radius, 0, min(half.x, half.y)))
	gl.Uniform1f(l[.Line_Width], shape.line_width)
	gl.Uniform1f(l[.Inset], shape.inset)
	gl.Uniform1f(l[.Pixel_Size], px)
	gl.Uniform1f(l[.Relief], clamp(shape.relief, -1, 1))
	gl.Uniform2f(l[.Axis], 1 if across else 0, 0 if across else 1)
	gl.Uniform2f(l[.Span], center, half_span)
	gl.Uniform1i(l[.Gradient], gradient)
	s := shape.shades
	gl.Uniform4f(l[.Shades], s.light, s.dark, s.highlight, s.inner_shadow)
	gl.Uniform1f(l[.Line_Shade], s.border)
	renderer_draw_local_quad(p, rect, px)
}

// Normalized uv rect of the `src` region (texture pixels, top-left origin as
// displayed) of a non-empty texture. For bottom-up textures v is flipped:
// `y` is the top edge measured from the bottom and `height` is negative.
texture_uv :: proc(t: Texture, src: Rect) -> Rect {
	assert(t.width > 0 && t.height > 0)
	w, h := f32(t.width), f32(t.height)
	uv := Rect{src.x / w, src.y / h, src.width / w, src.height / h}
	if t.bottom_up {
		uv.y = 1 - uv.y
		uv.height = -uv.height
	}
	return uv
}

// Draws the whole texture stretched to `dest`, multiplied by `tint`
// (straight alpha). A destroyed or zeroed texture draws nothing.
renderer_draw_image :: proc(
	r: ^Renderer,
	t: Texture,
	dest: Rect,
	tint := WHITE,
) {
	src := Rect{0, 0, f32(t.width), f32(t.height)}
	renderer_draw_image_region(r, t, dest, src, tint)
}

// `renderer_draw_image` of the `src` region (texture pixels, top-left
// origin). Premultiplied and bottom-up textures are handled.
renderer_draw_image_region :: proc(
	r: ^Renderer,
	t: Texture,
	dest, src: Rect,
	tint := WHITE,
) {
	if t.id == 0 {
		return
	}
	assert(
		!renderer_is_target_texture(r, t.id),
		"drawing the texture of an active render target (feedback loop)",
	)
	renderer_flush(r)
	mode := Texture_Mode.Straight
	if t.premultiplied {
		mode = .Premultiplied
		blend_premultiplied()
	} else {
		blend_straight()
	}
	p := renderer_use(r, .Texture, tint)
	gl.Uniform1i(p.locations[.Mode], i32(mode))
	gl.ActiveTexture(gl.TEXTURE0)
	gl.BindTexture(gl.TEXTURE_2D, t.id)
	vertices := quad_vertices(dest, texture_uv(t, src))
	pipeline_draw(p, gl.TRIANGLES, vertices[:])
	gl.BindTexture(gl.TEXTURE_2D, 0)
}
