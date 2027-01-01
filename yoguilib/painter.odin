package yoguilib

// The widget painter, a render system of every `Ui`.

import "core:math"

import "render"

// How far the shading of a relief edge reaches into a face, at most.
@(private = "file")
RELIEF_EDGE_EXTENT :: 8

Painter_System :: struct {
	using system: Widget_System,
	// Reused by background shadows.
	shadow_path:  render.Path2d,
}

@(private)
painter_system_init :: proc(p: ^Painter_System) {
	p.procs = &PAINTER_PROCS
	p.data = p
	p.phases = {.Render}
}

@(private = "file", rodata)
PAINTER_PROCS := Widget_System_Procs {
	render = proc(s: ^Widget_System, ctx: ^System_Context) {
		if ctx.renderer != nil {
			painter_draw((^Painter_System)(s.data), ctx)
		}
	},
	destroy = proc(s: ^Widget_System) {
		render.path_destroy(&(^Painter_System)(s.data).shadow_path)
	},
}

@(private = "file")
Paint :: struct {
	system: ^Painter_System,
	r:      ^render.Renderer,
	kind:   Theme_Kind,
	look:   Control_Look,
}

@(private = "file")
painter_draw :: proc(system: ^Painter_System, ctx: ^System_Context) {
	p := Paint {
		system,
		ctx.renderer,
		ctx.ui.theme.kind,
		ctx.ui.theme.look,
	}
	clipping := false
	clip: render.Rect
	for v in ctx.visible {
		if clipping && (!v.has_clip || v.clip_rect != clip) {
			render.renderer_pop_clip(p.r)
			clipping = false
		}
		if v.has_clip && !clipping {
			render.renderer_push_clip(p.r, v.clip_rect)
			clipping = true
			clip = v.clip_rect
		}
		draw_widget(&p, v.widget, v.abs_rect)
		if tv := v.widget.text_view; tv != nil {
			shown := v.clip_rect if v.has_clip else v.abs_rect
			tv.ops.paint(v.widget, p.r, p.kind, v.abs_rect, shown)
		}
	}
	if clipping {
		render.renderer_pop_clip(p.r)
	}
}

@(private = "file")
draw_widget :: proc(p: ^Paint, w: ^Widget, abs: render.Rect) {
	if w.background != nil {
		draw_background(p, w, abs)
	}
	content := widget_content_area(w)
	content.x += abs.x + w.content_offset.x
	content.y += abs.y + w.content_offset.y

	if w.video != nil {
		w.video.ops.paint(w, p.r, p.kind, content)
	}
	if !w.unclipped_contents {
		render.renderer_push_clip(p.r, content)
	}
	if w.icon != nil {
		draw_icon(p, w, content)
	} else if w.text != nil {
		draw_text(p, w, content)
	}
	if w.text_edit != nil {
		w.text_edit.ops.paint(w.text_edit, p.r, p.kind, content)
	}
	draw_custom(p, w, content)
	if !w.unclipped_contents {
		render.renderer_pop_clip(p.r)
	}
	// the border outlines the outer box: outside the content clip
	if w.border != nil {
		draw_border(p, w, abs)
	}
}

@(private = "file")
draw_custom :: proc(p: ^Paint, w: ^Widget, content: render.Rect) {
	d := w.custom_draw
	if d == nil || d.procedure == nil {
		return
	}
	canvas := render.renderer_canvas(p.r)
	render.canvas_save(canvas)
	defer render.canvas_restore(canvas)
	render.canvas_translate(canvas, {content.x, content.y})
	d.procedure(p.r, w, d.data)
}

@(private = "file")
corner_radius :: proc(b: ^Background) -> f32 {
	return b.corner_radius.? or_else DEFAULT_BACKGROUND_RADIUS
}

@(private = "file")
draw_shadow :: proc(p: ^Paint, bg: ^Background, rect: render.Rect) {
	if bg.style == .None {
		return
	}
	path := &p.system.shadow_path
	if path.verbs.allocator.procedure == nil {
		render.path_init(path, p.system.ui.allocator)
	}
	render.path_clear(path)
	if bg.style == .Round {
		render.path_round_rect(path, rect, corner_radius(bg))
	} else {
		render.path_rect(path, rect)
	}
	canvas := render.renderer_canvas(p.r)
	render.canvas_save(canvas)
	defer render.canvas_restore(canvas)
	render.canvas_set_shadow(
		canvas,
		{
			bg.shadow.offset,
			bg.shadow.blur,
			theme_color_resolve(bg.shadow.color, p.kind),
		},
	)
	render.canvas_fill_shadow_only(canvas, path)
}

// `rect` extended by `extent` past its open side.
@(private = "file")
extend_side :: proc(
	rect: render.Rect,
	side: Open_Side,
	extent: f32,
) -> render.Rect {
	out := rect
	switch side {
	case .None:
	case .Top:
		out.y -= extent
		out.height += extent
	case .Right:
		out.width += extent
	case .Bottom:
		out.height += extent
	case .Left:
		out.x -= extent
		out.width += extent
	}
	return out
}

// Clip rect cutting a shape extended past `side` back to `rect`. The open
// edge is rounded to whole pixels at `scale`, like the edge of a filled rect:
// the scissor alone would snap it outward over the neighbour.
painter_open_clip :: proc(
	rect: render.Rect,
	side: Open_Side,
	scale: f32,
) -> render.Rect {
	// keeps the outward snapping of the scissor on the rounded pixel
	MARGIN :: 0.01
	right := rect.x + rect.width
	bottom := rect.y + rect.height
	switch side {
	case .None:
	case .Top:
		top := (math.round(rect.y * scale) + MARGIN) / scale
		return {rect.x, top, rect.width, bottom - top}
	case .Right:
		end := (math.round(right * scale) - MARGIN) / scale
		return {rect.x, rect.y, end - rect.x, rect.height}
	case .Bottom:
		end := (math.round(bottom * scale) - MARGIN) / scale
		return {rect.x, rect.y, rect.width, end - rect.y}
	case .Left:
		left := (math.round(rect.x * scale) + MARGIN) / scale
		return {left, rect.y, right - left, rect.height}
	}
	return rect
}

// True if the face of `w` is drawn with relief shading.
@(private = "file")
is_shaded :: proc(p: ^Paint, w: ^Widget) -> bool {
	bg := w.background
	return(
		p.look == .Relief &&
		bg != nil &&
		bg.relief != 0 &&
		bg.style != .None \
	)
}

// The face into `rect`, which may reach past `abs` on an open side.
@(private = "file")
draw_face :: proc(
	p: ^Paint,
	w: ^Widget,
	rect, abs: render.Rect,
	shaded: bool,
) {
	bg := w.background
	color := theme_color_resolve(bg.color, p.kind)
	if shaded {
		render.renderer_draw_relief(
			p.r,
			{
				rect = rect,
				radius = corner_radius(bg) if bg.style == .Round else 0,
				inset = border_inset(w.border),
				relief = bg.relief,
				fill = bg.relief_fill,
				gradient_rect = abs,
				shades = relief_shades(p.kind),
			},
			color,
		)
		return
	}
	switch bg.style {
	case .Rect:
		render.renderer_fill_rect(p.r, rect, color)
	case .Round:
		render.renderer_fill_round_rect(p.r, rect, corner_radius(bg), color)
	case .None:
	}
}

@(private = "file")
draw_background :: proc(p: ^Paint, w: ^Widget, abs: render.Rect) {
	bg := w.background
	if box_shadow_is_visible(bg.shadow) {
		draw_shadow(p, bg, abs)
	}
	shaded := is_shaded(p, w)
	if bg.open_side == .None {
		draw_face(p, w, abs, abs, shaded)
		return
	}
	scale := render.renderer_scaling(p.r)
	render.renderer_push_clip(
		p.r,
		painter_open_clip(abs, bg.open_side, scale),
	)
	defer render.renderer_pop_clip(p.r)
	// one more unit moves the anti-aliased edge fully behind the clip
	extent := corner_radius(bg) + 1
	if shaded {
		// also moves the shading of the far edge there
		extent += RELIEF_EDGE_EXTENT
	}
	draw_face(p, w, extend_side(abs, bg.open_side, extent), abs, shaded)
}

@(private = "file")
border_radius :: proc(b: ^Border) -> f32 {
	return b.corner_radius.? or_else DEFAULT_BORDER_RADIUS
}

@(private = "file")
draw_border_shape :: proc(p: ^Paint, b: ^Border, rect: render.Rect) {
	color := theme_color_resolve(b.color, p.kind, Color_Role.Text)
	width := border_width(b^)
	dash := render.Dash_Pattern {
		b.dash_len.? or_else DEFAULT_BORDER_DASH_LEN,
		b.gap.? or_else DEFAULT_BORDER_DASH_GAP,
	}
	switch b.style {
	case .Rect:
		render.renderer_draw_rect(p.r, rect, color, width)
	case .Dashed:
		render.renderer_draw_rect_dashed(p.r, rect, width, dash, color)
	case .Round:
		render.renderer_draw_round_rect(
			p.r,
			rect,
			border_radius(b),
			width,
			color,
		)
	case .Round_Dashed:
		render.renderer_draw_round_rect(
			p.r,
			rect,
			border_radius(b),
			width,
			color,
			dash,
		)
	case .None:
	}
}

@(private = "file")
draw_border :: proc(p: ^Paint, w: ^Widget, abs: render.Rect) {
	b := w.border
	if b.open_side != .None {
		scale := render.renderer_scaling(p.r)
		render.renderer_push_clip(
			p.r,
			painter_open_clip(abs, b.open_side, scale),
		)
		defer render.renderer_pop_clip(p.r)
		extent := border_radius(b) + border_width(b^) + 1
		draw_border_shape(p, b, extend_side(abs, b.open_side, extent))
		return
	}
	solid := b.style == .Rect || b.style == .Round
	if !solid || !is_shaded(p, w) {
		draw_border_shape(p, b, abs)
		return
	}
	// a square border follows the corners of a rounded background
	if !(border_width(b^) > 0) {
		return
	}
	bg := w.background
	radius: f32
	if b.style == .Round {
		radius = border_radius(b)
	} else if bg.style == .Round {
		radius = corner_radius(bg)
	}
	render.renderer_draw_relief(
		p.r,
		{
			rect = abs,
			radius = radius,
			line_width = border_width(b^),
			relief = bg.relief,
			fill = bg.relief_fill,
			shades = relief_shades(p.kind),
		},
		theme_color_resolve(b.color, p.kind, Color_Role.Text),
	)
}

@(private = "file")
draw_text :: proc(p: ^Paint, w: ^Widget, content: render.Rect) {
	label := w.text
	if len(label.caption) == 0 ||
	   content.width <= 0 ||
	   content.height <= 0 {
		return
	}
	font := render.renderer_font(p.r, label.font_size, label.font)
	if font == nil {
		return
	}
	lines := text_layout_cached(
		&label.layout_cache,
		p.r,
		font,
		{
			label.caption,
			label.multiline,
			label.no_ellipsis,
			label.alignment,
			{content.width, content.height},
		},
		w.ui.allocator,
	)
	step := text_line_step(p.r, font)
	color := theme_color_resolve(label.color, p.kind, Color_Role.Text)
	for line, i in lines {
		if len(line.text) == 0 {
			continue
		}
		pos := render.Point {
			content.x + line.x_offset,
			content.y + f32(i) * step,
		}
		render.renderer_draw_text(p.r, line.text, pos, color, font)
	}
	if w.access_key != nil && w.access_key.shown {
		draw_access_key(p, w, lines, content, font, color)
	}
}

// Underlines the letter of the access key, if the caption shows it.
@(private = "file")
draw_access_key :: proc(
	p: ^Paint,
	w: ^Widget,
	lines: []Text_Line,
	content: render.Rect,
	font: ^render.Font,
	color: render.Color,
) {
	place := access_key_place(
		lines,
		w.text.caption,
		w.text.multiline,
		w.access_key.key,
	)
	scale := render.renderer_scaling(p.r)
	if place.start == place.end || !(scale > 0) {
		return
	}
	line := lines[place.line]
	left := render.renderer_measure_text(p.r, line.text[:place.start], font).x
	right := render.renderer_measure_text(p.r, line.text[:place.end], font).x
	// in whole pixels from the text origin, which is rounded the same way
	origin_x := math.round((content.x + line.x_offset) * scale)
	origin_y := math.round(
		(content.y + f32(place.line) * text_line_step(p.r, font)) * scale,
	)
	rect := render.Rect {
		origin_x + math.round(left * scale),
		origin_y +
		f32(render.font_ascent(font)) +
		math.round(ACCESS_KEY_GAP * scale),
		max(1, math.round((right - left) * scale)),
		max(1, math.round(ACCESS_KEY_LINE_WIDTH * scale)),
	}
	rect.x /= scale
	rect.y /= scale
	rect.width /= scale
	rect.height /= scale
	render.renderer_fill_rect(p.r, rect, color)
}

// The icon centered in `area`, in the caption color.
@(private = "file")
draw_icon :: proc(p: ^Paint, w: ^Widget, area: render.Rect) {
	icon := w.icon
	if area.width <= 0 || area.height <= 0 {
		return
	}
	style := icon.style
	size := style.size if style.size > 0 else DEFAULT_ICON_SIZE
	stroke_width := style.stroke_width
	if !(stroke_width > 0) {
		stroke_width = DEFAULT_ICON_STROKE_WIDTH
	}
	view_box := icon.icon.view_box if icon.icon.view_box > 0 else 24
	side := min(size, area.width, area.height)
	factor := side / view_box
	label_color: Theme_Color
	if w.text != nil {
		label_color = w.text.color
	}
	color := theme_color_resolve(label_color, p.kind, Color_Role.Text)

	canvas := render.renderer_canvas(p.r)
	render.canvas_save(canvas)
	defer render.canvas_restore(canvas)
	// whole logic units keep the straight edges of the glyphs sharp
	render.canvas_translate(
		canvas,
		{
			math.floor(area.x + (area.width - side) * 0.5),
			math.floor(area.y + (area.height - side) * 0.5),
		},
	)
	render.canvas_scale(canvas, {factor, factor})
	filled := !render.path_is_empty(&icon.fill_path)
	if filled {
		render.canvas_set_fill_style(canvas, color)
		render.canvas_fill(canvas, &icon.fill_path)
	}
	render.canvas_set_stroke_style(canvas, color)
	render.canvas_set_line_width(canvas, stroke_width / factor)
	render.canvas_set_line_cap(canvas, .Round)
	render.canvas_set_line_join(canvas, .Round)
	if filled {
		// a stroked outline rounds the corners of the filled shapes
		render.canvas_stroke(canvas, &icon.fill_path)
	}
	if !render.path_is_empty(&icon.stroke_path) {
		render.canvas_stroke(canvas, &icon.stroke_path)
	}
}
