package yoguilib

// The layout system. A leaf to root pass sizes the widgets, then a root to
// leaf pass places anchored widgets and arranges flex containers.

import "render"

// Lays out the unclipped visible widgets (pre-order). `r` may be nil, then
// text measures as empty.
layout_run :: proc(unclipped: []Visible_Widget, r: ^render.Renderer) {
	#reverse for v in unclipped {
		s := v.widget.switcher
		if s != nil && s.size_to_largest {
			switcher_measure_hidden(v.widget, r)
		}
		layout_size(v.widget, r)
	}
	for v in unclipped {
		w := v.widget
		layout_anchor(w)
		if w.flex != nil && w.flex.wrap {
			before := w.rect
			flex_update_wrapped_cross_size(w)
			if w.rect != before && w.anchor != nil {
				layout_anchor(w)
			}
		}
		layout_flex(w, r)
	}
	// Re-measure auto height flex parents after wrapped text changed child
	// heights during the root to leaf pass.
	#reverse for v in unclipped {
		w := v.widget
		if w.flex == nil || w.size == nil || w.size.height.mode != .Auto {
			continue
		}
		if w.anchor != nil && w.anchor.top != nil && w.anchor.bottom != nil {
			continue
		}
		previous := w.rect.height
		content: render.Point
		wrapped := false
		if w.flex.wrap && w.flex.direction == .Row {
			content, wrapped = wrapped_flex_content_size(
				w,
				widget_content_area(w).width,
			)
		}
		if !wrapped {
			content = widget_content_size(w, r)
		}
		pad := padding_and_border(w)
		w.rect.height = compute_dimension(
			w.size.height,
			w.rect.height,
			content.y,
			pad.y,
			w.size.min_height,
			size_max_height(w.size^),
		)
		if w.rect.height != previous && w.anchor != nil {
			layout_anchor(w)
		}
	}
}

// Lays out the tree of `root` at once: marks moved widgets dirty and clears
// the layout dirty flags. `r` may be nil.
layout_tree :: proc(root: ^Widget, r: ^render.Renderer) {
	if root == nil || root.hidden {
		return
	}
	list := make([dynamic]Visible_Widget, context.temp_allocator)
	widgets_collect_visible(root, {}, true, &list)
	old := layout_snapshot(list[:])
	layout_run(list[:], r)
	layout_mark_moved(list[:], old)
	widget_clear_layout_dirty(root)
}

// The rects before a layout, in the temporary allocator.
layout_snapshot :: proc(list: []Visible_Widget) -> []render.Rect {
	rects := make([]render.Rect, len(list), context.temp_allocator)
	for v, i in list {
		rects[i] = v.widget.rect
	}
	return rects
}

layout_mark_moved :: proc(list: []Visible_Widget, old: []render.Rect) {
	for v, i in list {
		if v.widget.rect != old[i] {
			widget_update(v.widget, .Visuals)
		}
	}
}
