package yoguilib

// The flex container layout, with wrapping.

import "core:math"

import "render"

// Small tolerance of the fit checks of line wrapping.
@(private = "file")
WRAP_FIT_EPSILON :: 1e-4

// True if `w` takes no space in its parent.
widget_is_out_of_flow :: proc(w: ^Widget) -> bool {
	return w.anchor != nil || w.attached_to != nil
}

// The margins of an axis as (start, end); `horizontal` picks x.
@(private = "file")
margins :: proc(w: ^Widget, horizontal: bool) -> [2]f32 {
	if w.size == nil {
		return {}
	}
	m := w.size.margin
	return {m.left, m.right} if horizontal else {m.top, m.bottom}
}

// Size plus margins along x (`horizontal`) or y.
@(private = "file")
outer_size :: proc(w: ^Widget, horizontal: bool) -> f32 {
	m := margins(w, horizontal)
	return (w.rect.width if horizontal else w.rect.height) + m[0] + m[1]
}

@(private = "file")
assign_size :: proc(w: ^Widget, horizontal: bool, v: f32) {
	if horizontal {
		w.rect.width = v
	} else {
		w.rect.height = v
	}
}

@(private = "file")
assign_pos :: proc(w: ^Widget, horizontal: bool, v: f32) {
	if horizontal {
		w.rect.x = v
	} else {
		w.rect.y = v
	}
}

// The dimension and limits of an axis of a widget which has a size.
@(private = "file")
axis_size :: proc(
	w: ^Widget,
	horizontal: bool,
) -> (
	dim: Dimension,
	min_val, max_val: f32,
) {
	if w.size == nil {
		return {}, 0, math.inf_f32(1)
	}
	s := w.size^
	if horizontal {
		return s.width, s.min_width, size_max_width(s)
	}
	return s.height, s.min_height, size_max_height(s)
}

@(private = "file")
is_fraction :: proc(w: ^Widget, horizontal: bool) -> bool {
	dim, _, _ := axis_size(w, horizontal)
	return dim.mode == .Fraction
}

// Fraction children count as their minimum, so that line breaks stay the same
// over repeated layouts.
@(private = "file")
wrap_base_size :: proc(w: ^Widget, horizontal: bool) -> f32 {
	if is_fraction(w, horizontal) {
		_, min_val, _ := axis_size(w, horizontal)
		m := margins(w, horizontal)
		return max(0, min_val) + m[0] + m[1]
	}
	return outer_size(w, horizontal)
}

// Content size of the visible flow children of a flex container.
flex_content_size :: proc(w: ^Widget) -> (size: render.Point, ok: bool) {
	flex := w.flex
	row := flex.direction == .Row
	if flex.wrap {
		if available, known := available_main_extent(w, row); known {
			return wrapped_flex_content_size(w, available)
		}
	}
	count := 0
	main, cross: f32
	for child in w.children {
		if child.hidden || widget_is_out_of_flow(child) {
			continue
		}
		main += outer_size(child, row)
		cross = max(cross, outer_size(child, !row))
		count += 1
	}
	if count == 0 {
		return
	}
	if count > 1 {
		main += flex.gap * f32(count - 1)
	}
	return {main, cross} if row else {cross, main}, true
}

// Content size of a wrapping container with `available` main axis extent.
wrapped_flex_content_size :: proc(
	w: ^Widget,
	available: f32,
) -> (
	size: render.Point,
	ok: bool,
) {
	flex := w.flex
	row := flex.direction == .Row
	lines, items := 0, 0
	line_main, line_cross, max_main, total_cross: f32
	for child in w.children {
		if child.hidden || widget_is_out_of_flow(child) {
			continue
		}
		item_main := wrap_base_size(child, row)
		item_cross := outer_size(child, !row)
		if items > 0 &&
		   line_main + flex.gap + item_main <=
			   available + WRAP_FIT_EPSILON {
			line_main += flex.gap + item_main
			line_cross = max(line_cross, item_cross)
			items += 1
			continue
		}
		if items > 0 {
			max_main = max(max_main, line_main)
			total_cross += line_cross
			lines += 1
		}
		line_main, line_cross, items = item_main, item_cross, 1
	}
	if items == 0 {
		return
	}
	max_main = max(max_main, line_main)
	total_cross += line_cross
	lines += 1
	if lines > 1 {
		total_cross += flex_cross_gap(flex^) * f32(lines - 1)
	}
	if row {
		return {max_main, total_cross}, true
	}
	return {total_cross, max_main}, true
}

// The main extent known before the parent arranges `w`.
@(private = "file")
available_main_extent :: proc(w: ^Widget, row: bool) -> (f32, bool) {
	if w.size == nil {
		return 0, false
	}
	pad := padding_and_border(w)
	pb := pad.x if row else pad.y
	dim, min_val, max_val := axis_size(w, row)
	if dim.mode == .Fixed {
		return max(
				0,
				clamp_dimension(dim.value, min_val, max_val) - pb,
			),
			true
	}
	if max_val < math.inf_f32(1) && max_val > 0 {
		return max(0, max_val - pb), true
	}
	return 0, false
}

// Re-measures the auto cross size of a wrapping container once its main
// extent is resolved (by parent stretch, fraction or anchor).
flex_update_wrapped_cross_size :: proc(w: ^Widget) {
	if w.flex == nil || !w.flex.wrap || w.size == nil {
		return
	}
	row := w.flex.direction == .Row
	dim, min_val, max_val := axis_size(w, !row)
	if dim.mode != .Auto {
		return
	}
	if a := w.anchor; a != nil {
		if row && a.top != nil && a.bottom != nil {
			return
		}
		if !row && a.left != nil && a.right != nil {
			return
		}
	}
	content := widget_content_area(w)
	size, ok := wrapped_flex_content_size(
		w,
		content.width if row else content.height,
	)
	if !ok {
		return
	}
	pad := padding_and_border(w)
	v := size.y + pad.y if row else size.x + pad.x
	assign_size(w, !row, clamp_dimension(v, min_val, max_val))
}

// Re-measures the auto height of a text after its width was resolved.
flex_update_text_height :: proc(w: ^Widget, r: ^render.Renderer) {
	if w.size == nil || w.size.height.mode != .Auto {
		return
	}
	if w.text_view == nil && (r == nil || w.text == nil) {
		return
	}
	s := w.size^
	pad := padding_and_border(w)
	max_height := size_max_height(s)
	available := render.Point{max(0, w.rect.width - pad.x), 0}
	if max_height < math.inf_f32(1) && max_height > 0 {
		available.y = max(0, max_height - pad.y)
	}
	size: render.Point
	if w.text_view != nil {
		size = w.text_view.ops.content_size(w, r, available.x, false)
	} else {
		size = text_label_content_size(w.text, r, available)
	}
	w.rect.height = clamp_dimension(
		size.y + pad.y,
		s.min_height,
		max_height,
	)
}

// Arranges the children of `w` if it is a flex container. `r` may be nil.
layout_flex :: proc(w: ^Widget, r: ^render.Renderer) {
	flex := w.flex
	if flex == nil || len(w.children) == 0 {
		return
	}
	children := make(
		[dynamic]^Widget,
		0,
		len(w.children),
		context.temp_allocator,
	)
	for child in w.children {
		if !child.hidden && !widget_is_out_of_flow(child) {
			append(&children, child)
		}
	}
	if len(children) == 0 {
		return
	}
	row := flex.direction == .Row
	content := widget_content_area(w)
	main_pos := content.x if row else content.y
	main_extent := content.width if row else content.height
	cross_pos := content.y if row else content.x
	cross_extent := content.height if row else content.width

	if flex.wrap {
		start := 0
		line_main: f32
		line_pos := cross_pos
		// break into lines; each has at least one child
		for i := 0; i <= len(children); i += 1 {
			item: f32
			if i < len(children) {
				item = wrap_base_size(children[i], row)
				if i == start {
					line_main = item
					continue
				}
				needed := line_main + flex.gap + item
				if needed <= main_extent + WRAP_FIT_EPSILON {
					line_main = needed
					continue
				}
			}
			line_pos += layout_line(
				flex,
				children[start:i],
				main_pos,
				main_extent,
				line_pos,
				r,
			)
			line_pos += flex_cross_gap(flex^)
			start = i
			line_main = item
		}
		return
	}

	// A column stretches widths, and re-measures the height for them, before
	// the fraction heights are distributed.
	stretched_column := !row && flex.align == .Stretch
	if !stretched_column {
		resolve_fractions(children[:], row, main_extent, flex.gap)
	}
	if row {
		for child in children {
			if is_fraction(child, true) {
				flex_update_text_height(child, r)
				flex_update_wrapped_cross_size(child)
			}
		}
	} else if stretched_column {
		for child in children {
			align_cross(child, row, flex.align, cross_pos, cross_extent)
			flex_update_text_height(child, r)
			flex_update_wrapped_cross_size(child)
		}
		resolve_fractions(children[:], row, main_extent, flex.gap)
	}
	arrange_main(flex, children[:], main_pos, main_extent)
	if !stretched_column {
		for child in children {
			align_cross(child, row, flex.align, cross_pos, cross_extent)
		}
	}
}

// One wrapped line; returns its cross size.
@(private = "file")
layout_line :: proc(
	flex: ^Flex_Container,
	children: []^Widget,
	main_pos, main_extent, cross_pos: f32,
	r: ^render.Renderer,
) -> (
	cross: f32,
) {
	row := flex.direction == .Row
	resolve_fractions(children, row, main_extent, flex.gap)
	if row {
		for child in children {
			if is_fraction(child, true) {
				flex_update_text_height(child, r)
				flex_update_wrapped_cross_size(child)
			}
		}
	}
	for child in children {
		cross = max(cross, outer_size(child, !row))
	}
	arrange_main(flex, children, main_pos, main_extent)
	for child in children {
		align_cross(child, row, flex.align, cross_pos, cross)
	}
	return
}

// Distributes the free main axis space to the fraction sized children.
@(private = "file")
resolve_fractions :: proc(
	children: []^Widget,
	row: bool,
	extent, gap: f32,
) {
	weight_of :: proc(dim: Dimension) -> f32 {
		if render.is_finite(dim.value) && dim.value > 0 {
			return dim.value
		}
		return 1
	}
	fixed_sum, total_weight: f32
	fractions := 0
	for child in children {
		dim, _, _ := axis_size(child, row)
		if dim.mode == .Fraction {
			total_weight += weight_of(dim)
			m := margins(child, row)
			fixed_sum += m[0] + m[1]
			fractions += 1
		} else {
			fixed_sum += outer_size(child, row)
		}
	}
	if fractions == 0 {
		return
	}
	gaps := gap * f32(len(children) - 1) if len(children) > 1 else 0
	space := max(0, extent - fixed_sum - gaps)
	weight := total_weight
	clamped := make([]bool, len(children), context.temp_allocator)

	for weight > 0 {
		any_clamped := false
		next_space := space
		next_weight: f32
		for child, i in children {
			dim, min_val, max_val := axis_size(child, row)
			if clamped[i] || dim.mode != .Fraction {
				continue
			}
			share := weight_of(dim)
			tentative := (space * share) / weight
			v := clamp_dimension(tentative, min_val, max_val)
			if v != tentative {
				assign_size(child, row, v)
				clamped[i] = true
				next_space = max(0, next_space - v)
				any_clamped = true
			} else {
				next_weight += share
			}
		}
		if !any_clamped {
			for child, i in children {
				dim, _, _ := axis_size(child, row)
				if !clamped[i] && dim.mode == .Fraction {
					v := (space * weight_of(dim)) / weight
					assign_size(child, row, v)
				}
			}
			break
		}
		space = next_space
		weight = next_weight
	}
}

// Positions the children on the main axis as `justify` says.
@(private = "file")
arrange_main :: proc(
	flex: ^Flex_Container,
	children: []^Widget,
	main_pos, extent: f32,
) {
	row := flex.direction == .Row
	total: f32
	for child in children {
		total += outer_size(child, row)
	}
	count := len(children)
	gaps := flex.gap * f32(count - 1) if count > 1 else 0
	free_space := extent - total - gaps

	pos := main_pos
	gap := flex.gap
	switch flex.justify {
	case .Start:
	case .End:
		pos += max(0, free_space)
	case .Center:
		pos += math.round(max(0, free_space) * 0.5)
	case .Space_Between:
		if count <= 1 {
			gap = 0
		} else if free_space > 0 {
			gap += free_space / f32(count - 1)
		}
	}
	for child in children {
		assign_pos(child, row, pos + margins(child, row)[0])
		pos += outer_size(child, row) + gap
	}
}

@(private = "file")
align_cross :: proc(
	child: ^Widget,
	row: bool,
	align: Align_Items,
	pos, extent: f32,
) {
	m := margins(child, !row)
	size := child.rect.height if row else child.rect.width
	switch align {
	case .Start:
		assign_pos(child, !row, pos + m[0])
	case .End:
		assign_pos(child, !row, pos + extent - m[1] - size)
	case .Center:
		offset := (extent - m[0] - m[1] - size) * 0.5
		assign_pos(child, !row, pos + m[0] + math.round(offset))
	case .Stretch:
		assign_pos(child, !row, pos + m[0])
		dim, min_val, max_val := axis_size(child, !row)
		if child.size != nil && dim.mode == .Fixed {
			return
		}
		target := max(0, extent - m[0] - m[1])
		if child.size != nil {
			target = clamp_dimension(target, min_val, max_val)
		}
		assign_size(child, !row, target)
	}
}
