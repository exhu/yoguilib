package yoguilib

// Keeps the children of `Widget_Array` widgets in step with the number of
// items. Installed by `widget_add_array`.

ui_require_data_system :: proc(ui: ^Ui, loc := #caller_location) {
	if ui_find_system(ui, &DATA_PROCS) != nil {
		return
	}
	s := new(Widget_System, ui.allocator, loc)
	s.allocator = ui.allocator
	s.procs = &DATA_PROCS
	s.data = s
	s.phases = {.Pre_Layout}
	ui_register_system(ui, s, loc)
}

// Sets the number of items; their widgets are updated by the next frame.
// Also call it after the items changed.
widget_set_items :: proc(w: ^Widget, count: int, loc := #caller_location) {
	assert(w.array != nil, "widget has no array", loc)
	w.array.items_count = count
	w.array.model_changed = true
	widget_update(w, .Layout)
}

// True if the number of shown children changed. Surplus children are hidden,
// not released.
@(private = "file")
sync_array :: proc(w: ^Widget) -> bool {
	c := w.array
	p := c.provider
	shown := 0
	for child in w.children {
		shown += int(!child.hidden)
	}
	changed := shown != c.items_count
	update := changed || c.model_changed
	if changed {
		for _ in len(w.children) ..< c.items_count {
			p.add_widget(p.data, w)
		}
		for child, i in w.children {
			widget_update_visibility(child, i < c.items_count)
		}
		widget_update(w, .Layout)
	}
	if update {
		for i in 0 ..< min(c.items_count, len(w.children)) {
			p.update_widget_at(p.data, w.children[i], i)
		}
		c.model_changed = false
	}
	return changed
}

@(private = "file", rodata)
DATA_PROCS := Widget_System_Procs {
	pre_layout = proc(s: ^Widget_System, ctx: ^System_Context) {
		for v in ctx.unclipped {
			a := v.widget.array
			if a != nil &&
			   a.provider.add_widget != nil &&
			   sync_array(v.widget) {
				ctx.unclipped_dirty = true
			}
		}
	},
	destroy = system_free,
}
