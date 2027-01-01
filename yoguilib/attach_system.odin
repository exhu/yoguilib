package yoguilib

// Places `Attached_To` widgets over the widgets named by an `Attach_Id`, in
// tree order, after every system which places widgets.

import "render"

ui_require_attach_system :: proc(ui: ^Ui, loc := #caller_location) {
	if ui_find_system(ui, &ATTACH_PROCS) != nil {
		return
	}
	s := new(Widget_System, ui.allocator, loc)
	s.allocator = ui.allocator
	s.procs = &ATTACH_PROCS
	s.data = s
	s.priority = 30
	s.phases = {.Layout}
	ui_register_system(ui, s, loc)
}

// False if it or an ancestor is attached and has no position yet, which also
// excludes the widget being placed and its descendants.
@(private = "file")
is_placed :: proc(w: ^Widget) -> bool {
	for p := w; p != nil; p = p.parent {
		if p.attached_to != nil && !p.attached_to.is_resolved {
			return false
		}
	}
	return true
}

// `pos` shifted so that `pos .. pos + size` is within the range; the start
// wins if it does not fit.
@(private = "file")
pos_in_range :: proc(pos, size, range_pos, range_size: f32) -> f32 {
	return max(range_pos, min(pos, range_pos + range_size - size))
}

@(private = "file")
place_over :: proc(w, target: ^Widget) {
	a := w.attached_to
	t := widget_window_rect(target)
	origin: render.Rect
	if w.parent != nil {
		origin = widget_window_rect(w.parent)
	}
	center := render.Point{0.5, 0.5}
	pivot := a.pivot.? or_else center
	at := a.target_point.? or_else center
	w.rect.x = t.x + at.x * t.width - pivot.x * w.rect.width - origin.x
	w.rect.y = t.y + at.y * t.height - pivot.y * w.rect.height - origin.y
	if a.keep_in_parent && w.parent != nil {
		area := widget_content_area(w.parent)
		w.rect.x = pos_in_range(w.rect.x, w.rect.width, area.x, area.width)
		w.rect.y = pos_in_range(w.rect.y, w.rect.height, area.y, area.height)
	}
}

@(private = "file", rodata)
ATTACH_PROCS := Widget_System_Procs {
	layout = proc(s: ^Widget_System, ctx: ^System_Context) {
		// clear first, so that a widget attached later in the tree is not
		// used as a target
		for v in ctx.unclipped {
			if v.widget.attached_to != nil {
				v.widget.attached_to.is_resolved = false
			}
		}
		for v in ctx.unclipped {
			a := v.widget.attached_to
			if a == nil {
				continue
			}
			for other in ctx.unclipped {
				id := other.widget.attach_id
				if id != nil &&
				   id.name == a.target &&
				   is_placed(other.widget) {
					place_over(v.widget, other.widget)
					a.is_resolved = true
					break
				}
			}
		}
	},
	destroy = system_free,
}
