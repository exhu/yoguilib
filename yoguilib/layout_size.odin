package yoguilib

// Sizes: dimensions, content size and anchors.

import "core:math"

import "render"

// Width of a border which takes space.
border_inset :: proc(b: ^Border) -> f32 {
	if b == nil || b.style == .None {
		return 0
	}
	return max(0, border_width(b^))
}

// Horizontal and vertical padding plus border of both sides.
padding_and_border :: proc(w: ^Widget) -> render.Point {
	border := border_inset(w.border) * 2
	p: Insets
	if w.size != nil {
		p = w.size.padding
	}
	return {p.left + p.right + border, p.top + p.bottom + border}
}

// The area inside border and padding, relative to the widget.
widget_content_area :: proc(w: ^Widget) -> render.Rect {
	border := border_inset(w.border)
	p: Insets
	if w.size != nil {
		p = w.size.padding
	}
	return {
		border + p.left,
		border + p.top,
		max(0, w.rect.width - (border * 2 + p.left + p.right)),
		max(0, w.rect.height - (border * 2 + p.top + p.bottom)),
	}
}

widget_has_auto_sizing :: proc(w: ^Widget) -> bool {
	return(
		w.size != nil &&
		(w.size.width.mode == .Auto || w.size.height.mode == .Auto) \
	)
}

// Clamps to [min_val, max_val] and to >= 0; non finite values become 0.
clamp_dimension :: proc(val, min_val, max_val: f32) -> f32 {
	v := val if render.is_finite(val) else 0
	if render.is_finite(max_val) && v > max_val {
		v = max_val
	}
	if render.is_finite(min_val) && v < min_val {
		v = min_val
	}
	return max(v, 0)
}

// Resolves a dimension by its mode, then clamps. Fraction sized widgets start
// at their minimum.
compute_dimension :: proc(
	dim: Dimension,
	current, content, pad_border, min_val, max_val: f32,
) -> f32 {
	v := current
	switch dim.mode {
	case .Fixed:
		v = dim.value
	case .Auto:
		v = content + pad_border
	case .Fraction:
		v = min_val
	}
	return clamp_dimension(v, min_val, max_val)
}

// Applies the `Size` of `w` to its rect.
layout_size :: proc(w: ^Widget, r: ^render.Renderer) {
	s := w.size
	if s == nil {
		return
	}
	content: render.Point
	if widget_has_auto_sizing(w) {
		content = widget_content_size(w, r)
	}
	pad := padding_and_border(w)
	w.rect.width = compute_dimension(
		s.width,
		w.rect.width,
		content.x,
		pad.x,
		s.min_width,
		size_max_width(s^),
	)
	w.rect.height = compute_dimension(
		s.height,
		w.rect.height,
		content.y,
		pad.y,
		s.min_height,
		size_max_height(s^),
	)
}

// The intrinsic size of the content: the flex or bounding box size of the
// children, else that of the text. `r` may be nil.
widget_content_size :: proc(
	w: ^Widget,
	r: ^render.Renderer,
) -> render.Point {
	if w.switcher != nil && w.switcher.size_to_largest {
		return largest_child_size(w)
	}
	if w.flex != nil {
		if size, ok := flex_content_size(w); ok {
			return size
		}
	} else if size, ok := children_bounds_size(w); ok {
		return size
	}

	available: render.Point
	if w.size != nil {
		s := w.size
		pad := padding_and_border(w)
		available.x = available_text_extent(
			s.width,
			s.min_width,
			size_max_width(s^),
			pad.x,
		)
		available.y = available_text_extent(
			s.height,
			s.min_height,
			size_max_height(s^),
			pad.y,
		)
	}
	if v := w.text_view; v != nil {
		fit :=
			v.fit_content && w.size != nil && w.size.width.mode == .Auto
		return v.ops.content_size(w, r, available.x, fit)
	}
	size := text_label_content_size(w.text, r, available)
	if w.text != nil && len(w.text.size_captions) > 0 {
		size.x = widest_caption(w.text, r, size.x)
	}
	return size
}

// Bounding box of the visible in flow children including margins.
largest_child_size :: proc(w: ^Widget) -> (size: render.Point) {
	for child in w.children {
		if !widget_is_out_of_flow(child) {
			size.x = max(size.x, outer_size(child, true))
			size.y = max(size.y, outer_size(child, false))
		}
	}
	return
}

children_bounds_size :: proc(w: ^Widget) -> (size: render.Point, ok: bool) {
	for child in w.children {
		if child.hidden || widget_is_out_of_flow(child) {
			continue
		}
		margin: Insets
		if child.size != nil {
			margin = child.size.margin
		}
		c := child.rect
		size.x = max(size.x, c.x + c.width + margin.right)
		size.y = max(size.y, c.y + c.height + margin.bottom)
		ok = true
	}
	return
}

// Width of the widest of `size_captions`, at least `min_width`, rounded up so
// that it is not ellipsized.
@(private = "file")
widest_caption :: proc(
	label: ^Text_Label,
	r: ^render.Renderer,
	min_width: f32,
) -> f32 {
	if r == nil {
		return min_width
	}
	font := render.renderer_font(r, label.font_size, label.font)
	if font == nil {
		return min_width
	}
	width := min_width
	for caption in label.size_captions {
		width = max(width, render.renderer_measure_text(r, caption, font).x)
	}
	return math.ceil(width)
}

@(private = "file")
available_text_extent :: proc(
	dim: Dimension,
	min_val, max_val, pad_border: f32,
) -> f32 {
	if dim.mode == .Fixed {
		return max(
			0,
			clamp_dimension(dim.value, min_val, max_val) - pad_border,
		)
	}
	if max_val < math.inf_f32(1) && max_val > 0 {
		return max(0, max_val - pad_border)
	}
	return 0
}

// Places, and with both anchors of an axis sizes, an anchored widget.
layout_anchor :: proc(w: ^Widget) {
	if w.anchor == nil || w.parent == nil {
		return
	}
	content := widget_content_area(w.parent)
	a := w.anchor
	s: Size
	if w.size != nil {
		s = w.size^
	}
	anchor_axis(
		&w.rect.x,
		&w.rect.width,
		a.left,
		a.right,
		{s.margin.left, s.margin.right},
		{content.x, content.width},
		{s.min_width, size_max_width(s)},
		w.size != nil && s.width.mode == .Fixed,
		w.size != nil,
	)
	anchor_axis(
		&w.rect.y,
		&w.rect.height,
		a.top,
		a.bottom,
		{s.margin.top, s.margin.bottom},
		{content.y, content.height},
		{s.min_height, size_max_height(s)},
		w.size != nil && s.height.mode == .Fixed,
		w.size != nil,
	)
}

// `margin` is (start, end), `content` (position, extent), `limits` (min, max).
@(private = "file")
anchor_axis :: proc(
	pos, extent: ^f32,
	start_anchor, end_anchor: Maybe(f32),
	margin, content, limits: [2]f32,
	fixed, has_size: bool,
) {
	start, has_start := start_anchor.?
	end, has_end := end_anchor.?
	if has_start {
		// over constrained: the start anchor wins
		if has_end && !fixed {
			insets := start + end + margin[0] + margin[1]
			target := max(0, content[1] - insets)
			if has_size {
				target = clamp_dimension(target, limits[0], limits[1])
			}
			extent^ = target
		}
		pos^ = content[0] + start + margin[0]
	} else if has_end {
		pos^ = content[0] + content[1] - extent^ - end - margin[1]
	}
}
