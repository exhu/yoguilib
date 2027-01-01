// A 2D drawing API after the HTML canvas: paths filled and stroked with the
// stencil-then-cover technique, transforms, clips, gradients, patterns,
// shadows, images and text.
//
// The transform is applied on the CPU. A clip lives in stencil bit 7 and
// affects only canvas procs: `renderer_draw_*` ignore the canvas clip and
// transform. The renderer scissor clip limits both. `renderer_clear_frame`
// resets the canvas state.
//
// Square caps on zero-length segments stay axis-aligned instead of turning
// with the path.
package render

import "base:runtime"
import "core:math"
import gl "vendor:OpenGL"

// Drawing state, as saved by `canvas_save`.
Canvas_State :: struct {
	fill:          Fill_Style,
	stroke:        Stroke_Style,
	line_width:    f32,
	miter_limit:   f32,
	dash_offset:   f32,
	dash:          Line_Dash,
	cap:           Line_Cap,
	join:          Line_Join,
	fill_rule:     Fill_Rule,
	clip_rule:     Fill_Rule,
	// Path to logic coordinates.
	transform:     Transform2d,
	// Number of active entries of `Canvas.clips`.
	clip_count:    int,
	shadow:        Shadow,
	font:          Font_Spec,
	text_align:    Text_Align,
	text_baseline: Text_Baseline,
	direction:     Text_Direction,
}

// `canvas_save` copies the state.
#assert(size_of(Canvas_State) < 800)

CANVAS_DEFAULT_STATE :: Canvas_State {
	line_width = 1,
	miter_limit = DEFAULT_MITER_LIMIT,
	transform = TRANSFORM_IDENTITY,
	font = {size = DEFAULT_FONT_PT_SIZE},
}

// One `canvas_clip`, replayed to rebuild the clip bit on restore: its fan
// triangles, in logic coordinates, are the floats
// `clip_tris[start:][:count]`.
Clip_Entry :: struct {
	start, count: int,
	rule:         Fill_Rule,
}

// State, save stack and clips, which a render target pass keeps apart. The
// buffers are swapped with the canvas, never copied.
Canvas_Frame :: struct {
	state:     Canvas_State,
	stack:     [dynamic]Canvas_State,
	// The clips of the state and their triangles. Append-only between save
	// and restore, so that the clips of every saved state are a prefix.
	clips:     [dynamic]Clip_Entry,
	clip_tris: [dynamic]f32,
}

// Counts of the ways taken by fills and clears (for tests).
Canvas_Stats :: struct {
	// Fills drawn directly as a convex fan.
	convex_fills:   int,
	// Fills and clears drawn by stencil-then-cover.
	stencil_fills:  int,
	// `canvas_clear_rect` done as a scissored clear.
	scissor_clears: int,
}

// Owned by its renderer, see `renderer_canvas`. Read `state` freely; change
// it with the `canvas_set_*` and transform procs.
Canvas :: struct {
	using frame:   Canvas_Frame,
	r:             ^Renderer,
	stats:         Canvas_Stats,
	// Scratch buffers, reused by all draws.
	contours:      Contours,
	dash_contours: Contours,
	// (x, y) triangles in logic coordinates.
	verts:         [dynamic]f32,
	// `verts` or `image_verts` moved into a shadow mask.
	shadow_verts:  [dynamic]f32,
	// (x, y, u, v) triangles of images and glyphs.
	image_verts:   [dynamic]f32,
	rect_path:     Path2d,
}

renderer_canvas :: proc(r: ^Renderer) -> ^Canvas {
	return &r.canvas
}

@(private)
canvas_frame_init :: proc(
	f: ^Canvas_Frame,
	allocator: runtime.Allocator,
	loc: runtime.Source_Code_Location,
) {
	f.state = CANVAS_DEFAULT_STATE
	f.stack = make([dynamic]Canvas_State, allocator, loc)
	f.clips = make([dynamic]Clip_Entry, allocator, loc)
	f.clip_tris = make([dynamic]f32, allocator, loc)
}

@(private)
canvas_frame_destroy :: proc(f: ^Canvas_Frame) {
	delete(f.stack)
	delete(f.clips)
	delete(f.clip_tris)
}

@(private)
canvas_init :: proc(
	cv: ^Canvas,
	r: ^Renderer,
	allocator: runtime.Allocator,
	loc: runtime.Source_Code_Location,
) {
	cv.r = r
	canvas_frame_init(&cv.frame, allocator, loc)
	for c in ([]^Contours{&cv.contours, &cv.dash_contours}) {
		c.points = make([dynamic]Point, allocator, loc)
		c.infos = make([dynamic]Contour_Info, allocator, loc)
	}
	cv.verts = make([dynamic]f32, allocator, loc)
	cv.shadow_verts = make([dynamic]f32, allocator, loc)
	cv.image_verts = make([dynamic]f32, allocator, loc)
	path_init(&cv.rect_path, allocator, loc)
}

@(private)
canvas_destroy :: proc(cv: ^Canvas) {
	canvas_frame_destroy(&cv.frame)
	contours_destroy(&cv.contours)
	contours_destroy(&cv.dash_contours)
	delete(cv.verts)
	delete(cv.shadow_verts)
	delete(cv.image_verts)
	path_destroy(&cv.rect_path)
}

// The default state with an empty save stack (a new frame or target).
@(private)
canvas_reset :: proc(cv: ^Canvas) {
	cv.state = CANVAS_DEFAULT_STATE
	clear(&cv.stack)
	clear(&cv.clips)
	clear(&cv.clip_tris)
}

// Swaps the canvas state with that of `slot`, for a target pass and back.
// The clip bit needs no rebuild: it stays in the stencil of its framebuffer.
@(private)
canvas_swap_frame :: proc(cv: ^Canvas, slot: ^Canvas_Frame) {
	cv.frame, slot^ = slot^, cv.frame
}

canvas_save :: proc(cv: ^Canvas, loc := #caller_location) {
	append(&cv.stack, cv.state, loc)
}

// Does nothing without a saved state.
canvas_restore :: proc(cv: ^Canvas) {
	if len(cv.stack) == 0 {
		return
	}
	cv.state = pop(&cv.stack)
	n := cv.state.clip_count
	if n < len(cv.clips) {
		resize(&cv.clip_tris, cv.clips[n].start)
		resize(&cv.clips, n)
		canvas_rebuild_clip(cv)
	}
}

canvas_set_fill_style :: proc(cv: ^Canvas, style: Fill_Style) {
	cv.state.fill = style
}

canvas_set_stroke_style :: proc(cv: ^Canvas, style: Stroke_Style) {
	cv.state.stroke = style
}

// Ignores zero, negative and non-finite widths.
canvas_set_line_width :: proc(cv: ^Canvas, width: f32) {
	if is_finite(width) && width > 0 {
		cv.state.line_width = width
	}
}

canvas_set_line_cap :: proc(cv: ^Canvas, cap: Line_Cap) {
	cv.state.cap = cap
}

canvas_set_line_join :: proc(cv: ^Canvas, join: Line_Join) {
	cv.state.join = join
}

// Ignores zero, negative and non-finite limits.
canvas_set_miter_limit :: proc(cv: ^Canvas, limit: f32) {
	if is_finite(limit) && limit > 0 {
		cv.state.miter_limit = limit
	}
}

canvas_set_line_dash :: proc(cv: ^Canvas, dash: Line_Dash) {
	cv.state.dash = dash
}

// Ignores non-finite offsets.
canvas_set_line_dash_offset :: proc(cv: ^Canvas, offset: f32) {
	if is_finite(offset) {
		cv.state.dash_offset = offset
	}
}

canvas_set_fill_rule :: proc(cv: ^Canvas, rule: Fill_Rule) {
	cv.state.fill_rule = rule
}

canvas_set_clip_fill_rule :: proc(cv: ^Canvas, rule: Fill_Rule) {
	cv.state.clip_rule = rule
}

// Shadow of later drawing; ignored with a non-finite offset or blur, or a
// negative blur.
canvas_set_shadow :: proc(cv: ^Canvas, shadow: Shadow) {
	if point_is_finite(shadow.offset) &&
	   is_finite(shadow.blur) &&
	   shadow.blur >= 0 {
		cv.state.shadow = shadow
	}
}

canvas_translate :: proc(cv: ^Canvas, offset: Point) {
	if point_is_finite(offset) {
		canvas_transform(cv, transform_translation(offset))
	}
}

canvas_rotate :: proc(cv: ^Canvas, radians: f32) {
	if is_finite(radians) {
		canvas_transform(cv, transform_rotation(radians))
	}
}

// Negative factors mirror.
canvas_scale :: proc(cv: ^Canvas, factor: Point) {
	if point_is_finite(factor) {
		canvas_transform(cv, transform_scaling(factor))
	}
}

canvas_current_transform :: proc(cv: ^Canvas) -> Transform2d {
	return cv.state.transform
}

canvas_reset_transform :: proc(cv: ^Canvas) {
	cv.state.transform = TRANSFORM_IDENTITY
}

@(private = "file")
canvas_transform :: proc(cv: ^Canvas, t: Transform2d) {
	cv.state.transform = transform_mul(cv.state.transform, t)
}

// Sets `rect` (under the current transform) to transparent black, within the
// canvas clip and the scissor. Without a canvas clip and with only
// translation and scaling this is a scissored clear of the pixels whose
// centers are inside; it is not anti-aliased.
canvas_clear_rect :: proc(cv: ^Canvas, rect: Rect) {
	if cv.state.clip_count == 0 {
		if box, ok := canvas_clear_box(cv, rect); ok {
			cv.stats.scissor_clears += 1
			renderer_clear_pixel_box(cv.r, box)
			return
		}
	}
	path_clear(&cv.rect_path)
	path_rect(&cv.rect_path, rect)
	none: Fill_Style = Color{}
	canvas_fill_with_rule(cv, &cv.rect_path, .Non_Zero, &none, false)
}

// GL pixel box `[x, y, w, h]` of the pixels whose centers are inside `rect`
// under the transform; false if the transform rotates or skews, or the
// result is not finite.
@(private = "file")
canvas_clear_box :: proc(cv: ^Canvas, rect: Rect) -> (box: [4]i32, ok: bool) {
	m := cv.state.transform
	if m.b != 0 || m.c != 0 || !rect_is_finite(rect) {
		return
	}
	s := renderer_scaling(cv.r)
	ax := (m.a * rect.x + m.e) * s
	bx := (m.a * (rect.x + rect.width) + m.e) * s
	ay := (m.d * rect.y + m.f) * s
	by := (m.d * (rect.y + rect.height) + m.f) * s
	if !is_finite(ax) || !is_finite(bx) || !is_finite(ay) || !is_finite(by) {
		return
	}
	pw, ph := f32(cv.r.pixel_width), f32(cv.r.pixel_height)
	// pixel i is covered when its center i + 0.5 is in [lo, hi)
	edge :: proc(v, low, high: f32) -> f32 {
		return clamp(math.ceil(v - 0.5), low, high)
	}
	left := edge(min(ax, bx), 0, pw)
	right := edge(max(ax, bx), left, pw)
	top := edge(min(ay, by), 0, ph)
	bottom := edge(max(ay, by), top, ph)
	box = {i32(left), i32(ph - bottom), i32(right - left), i32(bottom - top)}
	return box, true
}

// Fills `path` with the fill style and rule.
canvas_fill :: proc(cv: ^Canvas, path: ^Path2d) {
	canvas_fill_with_rule(cv, path, cv.state.fill_rule, &cv.state.fill, true)
}

// Draws only the shadow of `path` filled, as if it were opaque. Does nothing
// when the shadow is not visible.
canvas_fill_shadow_only :: proc(cv: ^Canvas, path: ^Path2d) {
	if !shadow_is_visible(cv.state.shadow) || path_is_empty(path) {
		return
	}
	canvas_build_fan(cv, path)
	if len(cv.verts) == 0 {
		return
	}
	black: Fill_Style = BLACK
	canvas_draw_shadow(cv, .Fill, cv.state.fill_rule, &black)
	renderer_flush(cv.r)
}

// Strokes `path` with the stroke style; overlaps are painted once.
canvas_stroke :: proc(cv: ^Canvas, path: ^Path2d) {
	st := &cv.state
	if path_is_empty(path) || !canvas_paint_drawable(cv, &st.stroke) {
		return
	}
	tol := flatten_tolerance(renderer_scaling(cv.r), st.transform)
	path_flatten(path, tol, &cv.contours)
	params := Stroke_Params {
		width       = st.line_width,
		cap         = st.cap,
		join        = st.join,
		miter_limit = st.miter_limit,
		dash        = st.dash,
		dash_offset = st.dash_offset,
		tolerance   = tol,
	}
	// stroked in path space, then moved to logic space in place
	clear(&cv.verts)
	contours_stroke(&cv.contours, params, &cv.verts, &cv.dash_contours)
	if st.transform != TRANSFORM_IDENTITY {
		for i := 0; i + 1 < len(cv.verts); i += 2 {
			p := transform_apply(st.transform, {cv.verts[i], cv.verts[i + 1]})
			cv.verts[i], cv.verts[i + 1] = p.x, p.y
		}
	}
	if len(cv.verts) == 0 {
		return
	}
	if shadow_is_visible(st.shadow) {
		canvas_draw_shadow(cv, .Stroke, .Non_Zero, &st.stroke)
	}
	renderer_flush(cv.r)
	stencil_begin_stroke_once(st.clip_count > 0)
	canvas_draw_paint(cv, cv.verts[:], &st.stroke)
	stencil_begin_reset_low()
	canvas_draw_verts(cv, cv.verts[:])
	stencil_end()
}

// Intersects the clip with `path`; `canvas_save` and `canvas_restore` undo
// it. An empty path clips everything.
canvas_clip :: proc(cv: ^Canvas, path: ^Path2d, loc := #caller_location) {
	assert(cv.state.clip_count == len(cv.clips))
	// the fan is stored flattened: a clip keeps the tolerance (scaling) of
	// when it was made
	tol := flatten_tolerance(renderer_scaling(cv.r), cv.state.transform)
	path_flatten(path, tol, &cv.contours)
	start := len(cv.clip_tris)
	canvas_append_fan(cv, &cv.clip_tris)
	entry := Clip_Entry{start, len(cv.clip_tris) - start, cv.state.clip_rule}
	first := cv.state.clip_count == 0
	append(&cv.clips, entry, loc)
	cv.state.clip_count += 1

	renderer_flush(cv.r)
	// the clip bit must be valid outside of a later, larger scissor
	gl.Disable(gl.SCISSOR_TEST)
	if first {
		canvas_clear_clip_bit(true)
	}
	canvas_apply_clip(cv, entry)
	canvas_restore_scissor(cv)
}

@(private = "file")
canvas_restore_scissor :: proc(cv: ^Canvas) {
	if len(cv.r.clips.rects) > 0 {
		gl.Enable(gl.SCISSOR_TEST)
	}
}

// Sets or clears the clip bit in the whole viewport.
@(private = "file")
canvas_clear_clip_bit :: proc(inside: bool) {
	gl.StencilMask(STENCIL_CLIP_BIT)
	gl.ClearStencil(STENCIL_CLIP_BIT if inside else 0)
	gl.Clear(gl.STENCIL_BUFFER_BIT)
	gl.ClearStencil(0)
	gl.StencilMask(0xFF)
}

// Intersects the clip bit with `e`; the scissor must be off.
@(private = "file")
canvas_apply_clip :: proc(cv: ^Canvas, e: Clip_Entry) {
	verts := cv.clip_tris[e.start:][:e.count]
	stencil_begin_winding(e.rule)
	canvas_draw_verts(cv, verts)
	stencil_begin_clip_intersect(e.rule)
	size := renderer_logic_size(cv.r)
	all := rect_vertices({-1, -1, size.x + 2, size.y + 2})
	canvas_draw_verts(cv, all[:])
	if len(verts) > 0 {
		cover := rect_vertices(vertex_bounds(verts))
		stencil_begin_reset_low()
		canvas_draw_verts(cv, cover[:])
	}
	stencil_end()
}

// Rebuilds the clip bit from the clips after a restore.
@(private = "file")
canvas_rebuild_clip :: proc(cv: ^Canvas) {
	renderer_flush(cv.r)
	gl.Disable(gl.SCISSOR_TEST)
	canvas_clear_clip_bit(cv.state.clip_count > 0)
	for e in cv.clips {
		canvas_apply_clip(cv, e)
	}
	canvas_restore_scissor(cv)
}

// Bounds of (x, y) vertices grown by 1 unit, so that a cover hits the edge
// samples.
@(private)
vertex_bounds :: proc(verts: []f32) -> Rect {
	b := xy_bounds(verts)
	return {b.x - 1, b.y - 1, b.width + 2, b.height + 2}
}

// The fan triangles of `path` under the transform, into `cv.verts`.
@(private = "file")
canvas_build_fan :: proc(cv: ^Canvas, path: ^Path2d) {
	tol := flatten_tolerance(renderer_scaling(cv.r), cv.state.transform)
	path_flatten(path, tol, &cv.contours)
	clear(&cv.verts)
	canvas_append_fan(cv, &cv.verts)
}

// Appends the fan triangles of the contours, under the transform.
@(private = "file")
canvas_append_fan :: proc(cv: ^Canvas, dst: ^[dynamic]f32) {
	xf := cv.state.transform
	for info in cv.contours.infos {
		if info.count < 3 {
			continue
		}
		pts := cv.contours.points[info.start:][:info.count]
		p0 := transform_apply(xf, pts[0])
		prev := transform_apply(xf, pts[1])
		for p in pts[2:] {
			cur := transform_apply(xf, p)
			append(dst, p0.x, p0.y, prev.x, prev.y, cur.x, cur.y)
			prev = cur
		}
	}
}

// Stencil-then-cover fill. With `blend` off the cover overwrites the pixels
// with the solid color of `style`; with it on an invisible style draws
// nothing. A blended fill of a single convex contour without a clip draws its
// fan directly: it covers each pixel once, and both rules agree.
@(private = "file")
canvas_fill_with_rule :: proc(
	cv: ^Canvas,
	path: ^Path2d,
	rule: Fill_Rule,
	style: ^Fill_Style,
	blend: bool,
) {
	if path_is_empty(path) || (blend && !canvas_paint_drawable(cv, style)) {
		return
	}
	canvas_build_fan(cv, path)
	if len(cv.verts) == 0 {
		return
	}
	if blend && shadow_is_visible(cv.state.shadow) {
		canvas_draw_shadow(cv, .Fill, rule, style)
	}
	renderer_flush(cv.r)
	clip_active := cv.state.clip_count > 0
	if blend && !clip_active && contours_is_single_convex(&cv.contours) {
		cv.stats.convex_fills += 1
		stencil_begin_clip_test(false)
		canvas_draw_paint(cv, cv.verts[:], style)
		return
	}
	cv.stats.stencil_fills += 1
	cover := rect_vertices(vertex_bounds(cv.verts[:]))
	stencil_begin_winding(rule)
	canvas_draw_verts(cv, cv.verts[:])
	stencil_begin_cover(rule, clip_active)
	if blend {
		canvas_draw_paint(cv, cover[:], style)
	} else {
		// the next draw turns blending on again
		gl.Disable(gl.BLEND)
		// `ok` form: a failing assertion would link the type printer
		color, _ := style.(Color)
		p := renderer_use_at(cv.r, .Color, color, renderer_logic_size(cv.r))
		pipeline_draw(p, gl.TRIANGLES, cover[:])
	}
	stencil_end()
}

// Flat blended triangles in logic coordinates; also the stencil passes, whose
// color writes are off.
@(private = "file")
canvas_draw_verts :: proc(cv: ^Canvas, verts: []f32, color := Color{}) {
	if len(verts) == 0 {
		return
	}
	blend_straight()
	p := renderer_use_at(cv.r, .Color, color, renderer_logic_size(cv.r))
	pipeline_draw(p, gl.TRIANGLES, verts)
}

// The colored pass of a fill or stroke; the stencil state must be set.
@(private = "file")
canvas_draw_paint :: proc(cv: ^Canvas, verts: []f32, style: ^Fill_Style) {
	size := renderer_logic_size(cv.r)
	switch &s in style {
	case nil:
		canvas_draw_verts(cv, verts, BLACK)
	case Color:
		canvas_draw_verts(cv, verts, s)
	case Linear_Gradient, Radial_Gradient:
		u := canvas_gradient_uniforms(
			style,
			transform_inverse(cv.state.transform),
		)
		blend_straight()
		renderer_draw_gradient(cv.r, verts, &u, size)
	case Pattern:
		mode := texture_mode_of(s.texture^)
		u := canvas_pattern_uniforms(cv, s, TRANSFORM_IDENTITY, mode)
		blend_for_mode(mode)
		renderer_draw_pattern(cv.r, verts, &u, size)
	}
}

@(private)
texture_mode_of :: proc(t: Texture) -> Texture_Mode {
	return .Premultiplied if t.premultiplied else .Straight
}

@(private)
blend_for_mode :: proc(mode: Texture_Mode) {
	if mode == .Premultiplied {
		blend_premultiplied()
	} else {
		blend_straight()
	}
}

@(private = "file")
stops_visible :: proc(stops: ^Gradient_Stops) -> bool {
	for stop in stops.items[:stops.count] {
		if stop.color.a > 0 {
			return true
		}
	}
	return false
}

// False when `style` cannot paint anything: a transparent color, a gradient
// without visible stops, a negative radius, or an unusable pattern (also one
// whose combined transform is singular).
@(private)
canvas_paint_drawable :: proc(cv: ^Canvas, style: ^Fill_Style) -> bool {
	switch &s in style {
	case nil:
		return true
	case Color:
		return s.a > 0
	case Linear_Gradient:
		return stops_visible(&s.stops)
	case Radial_Gradient:
		return s.r0 >= 0 && s.r1 >= 0 && stops_visible(&s.stops)
	case Pattern:
		t := s.texture
		xf := pattern_transform(s)
		return(
			t != nil &&
			t.id != 0 &&
			t.width > 0 &&
			t.height > 0 &&
			pattern_tint(s).a > 0 &&
			transform_is_invertible(xf) &&
			transform_is_invertible(transform_mul(cv.state.transform, xf)) \
		)
	}
	return false
}

// Of a gradient `style`; `inverse` maps logic coordinates to its user space.
@(private)
canvas_gradient_uniforms :: proc(
	style: ^Fill_Style,
	inverse: Transform2d,
) -> (
	u: Gradient_Uniforms,
) {
	u.inverse = transform_mat3(inverse)
	stops: ^Gradient_Stops
	#partial switch &s in style {
	case Linear_Gradient:
		u.p0, u.p1 = s.p0, s.p1
		stops = &s.stops
	case Radial_Gradient:
		u.kind = 1
		u.p0, u.p1 = s.c0, s.c1
		u.r0, u.r1 = s.r0, s.r1
		stops = &s.stops
	case:
		panic("not a gradient")
	}
	for stop, i in stops.items[:stops.count] {
		u.stop_offsets[i] = stop.offset
		u.stop_colors[i] = stop.color
	}
	u.stop_count = i32(stops.count)
	return
}

// Of a pattern under the transform, with `extra` applied to the logic
// coordinates first (the shadow mask origin).
@(private)
canvas_pattern_uniforms :: proc(
	cv: ^Canvas,
	p: Pattern,
	extra: Transform2d,
	mode: Texture_Mode,
) -> Pattern_Uniforms {
	t := p.texture
	assert(
		!renderer_is_target_texture(cv.r, t.id),
		"drawing the texture of an active render target (feedback loop)",
	)
	to_pattern := transform_mul(
		transform_inverse(
			transform_mul(cv.state.transform, pattern_transform(p)),
		),
		extra,
	)
	uv := transform_mul(
		transform_scaling({1 / f32(t.width), 1 / f32(t.height)}),
		to_pattern,
	)
	masks := [Pattern_Repeat]i32 {
		.Repeat    = 3,
		.Repeat_X  = 1,
		.Repeat_Y  = 2,
		.No_Repeat = 0,
	}
	return {
		texture = t.id,
		inverse = transform_mat3(uv),
		tint = pattern_tint(p),
		repeat = masks[p.repeat],
		mode = mode,
		bottom_up = t.bottom_up,
	}
}
