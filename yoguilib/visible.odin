package yoguilib

// The visible widgets in pre-order (back to front) with their window rects.

import "render"

Visible_Widget :: struct {
	widget:    ^Widget,
	abs_rect:  render.Rect,
	// Set when an ancestor clips its children.
	has_clip:  bool,
	clip_rect: render.Rect,
}

visible_widget_contains :: proc(v: Visible_Widget, p: render.Point) -> bool {
	if v.has_clip && !render.rect_contains(v.clip_rect, p) {
		return false
	}
	return render.rect_contains(v.abs_rect, p)
}

// Replaces `out` with the visible widgets of the tree. With `ignore_clip`
// (for layout) everything not hidden is kept; otherwise widgets outside the
// `viewport` or their clip rect are culled with their children, as are
// attached widgets without a target.
widgets_collect_visible :: proc(
	root: ^Widget,
	viewport: render.Point,
	ignore_clip: bool,
	out: ^[dynamic]Visible_Widget,
) {
	clear(out)
	if root != nil {
		collect(root, viewport, ignore_clip, {}, out)
	}
}

@(private = "file")
collect :: proc(
	w: ^Widget,
	viewport: render.Point,
	ignore_clip: bool,
	// `widget` unused; `abs_rect` is that of the parent
	parent: Visible_Widget,
	out: ^[dynamic]Visible_Widget,
) {
	if w.hidden {
		return
	}
	if !ignore_clip &&
	   w.attached_to != nil &&
	   !w.attached_to.is_resolved {
		return
	}
	abs := render.Rect {
		parent.abs_rect.x + w.rect.x,
		parent.abs_rect.y + w.rect.y,
		w.rect.width,
		w.rect.height,
	}
	if !ignore_clip {
		if !render.rect_is_visible(abs, viewport.x, viewport.y) {
			return
		}
		if parent.has_clip {
			inter := render.rect_intersect(abs, parent.clip_rect)
			if inter.width <= 0 || inter.height <= 0 {
				return
			}
		}
	}
	entry := Visible_Widget{w, abs, parent.has_clip, parent.clip_rect}
	append(out, entry)

	if !ignore_clip && w.clip_children {
		content := widget_content_area(w)
		content.x += abs.x
		content.y += abs.y
		if parent.has_clip {
			content = render.rect_intersect(parent.clip_rect, content)
		}
		entry.clip_rect = content
		entry.has_clip = true
	}
	for child in w.children {
		collect(child, viewport, ignore_clip, entry, out)
	}
}
