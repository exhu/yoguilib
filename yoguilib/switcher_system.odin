package yoguilib

// Shows at most one direct child of a widget, chosen by a `Switcher_Model`.
// Installed by `widget_add_switcher`.

import "render"

Switcher_Model :: struct {
	using model:  Model,
	// Direct child to show while `active_name` is empty; out of range shows
	// none.
	active_index: int,
	// Wins over `active_index`; without a child of this name none is shown.
	// Borrowed.
	active_name:  string,
	select_none:  bool,
}

Switcher :: struct {
	model:           ^Switcher_Model,
	// Hides the widget itself while no child is selected.
	hide_when_empty: bool,
	// The auto size covers the largest child which is in flow, hidden ones
	// included, so that switching does not resize.
	size_to_largest: bool,
}

// A nil `model` creates one owned by the widget. An unregistered one becomes
// owned by the widget too (it is not freed); register a model shared by
// several widgets first.
widget_add_switcher :: proc(
	w: ^Widget,
	model: ^Switcher_Model = nil,
	hide_when_empty := false,
	size_to_largest := false,
	loc := #caller_location,
) -> ^Switcher {
	system := switcher_require_system(w.ui, loc)
	store := &w.ui.models
	model := model
	if model == nil {
		model = model_create_for_widget(
			store,
			w.handle,
			Switcher_Model,
			loc = loc,
		).model
	} else {
		model_ensure_for_widget(
			store,
			w.handle,
			model,
			model_destroy_none,
			loc = loc,
		)
	}
	model_watch_system(store, model.slot, system, loc)
	return component_set(
		w,
		&w.switcher,
		Switcher{model, hide_when_empty, size_to_largest},
		loc,
	)
}

// The child which the model of `container` selects, or nil.
widget_switcher_active :: proc(container: ^Widget) -> ^Widget {
	return switcher_target(container, nil)
}

// Shows what the model of `container` selects at once, not only with the next
// frame. Not in a view callback.
widget_switcher_sync :: proc(container: ^Widget) {
	switcher_sync(container, nil)
}

// Selects `child` (nil for none) and shows it at once. Not in a view
// callback.
widget_switcher_select :: proc(container, child: ^Widget) {
	switcher_select(container, child, nil)
}

@(private = "file")
switcher_select :: proc(container, child, excluded: ^Widget) {
	m := container.switcher.model
	model_edit(m)
	m.active_name = ""
	m.select_none = child == nil
	if child != nil {
		m.active_name = child.name
		if child.name == "" {
			index := 0
			for c in container.children {
				if c == child {
					break
				}
				index += int(c != excluded)
			}
			m.active_index = index
		}
	}
	model_commit(m)
	switcher_sync(container, excluded)
}

// `excluded` counts as already removed.
@(private = "file")
switcher_target :: proc(container, excluded: ^Widget) -> ^Widget {
	m := container.switcher.model
	if m.select_none {
		return nil
	}
	index := 0
	for child in container.children {
		if child == excluded {
			continue
		}
		if m.active_name != "" {
			if child.name == m.active_name && !child.releasing {
				return child
			}
		} else if index == m.active_index {
			return nil if child.releasing else child
		}
		index += 1
	}
	return nil
}

// True if the visibility of a widget changed.
@(private = "file")
switcher_sync :: proc(container, excluded: ^Widget) -> (changed: bool) {
	s := container.switcher
	if container.releasing ||
	   !model_store_is_alive(&container.ui.models, s.model.slot) {
		return false
	}
	target := switcher_target(container, excluded)
	for child in container.children {
		if child != excluded &&
		   !child.releasing &&
		   child.hidden == (child == target) {
			widget_update_visibility(child, child == target)
			changed = true
		}
	}
	if s.hide_when_empty && container.hidden == (target != nil) {
		widget_update_visibility(container, target != nil)
		changed = true
	}
	return
}

// Hidden widgets too, so that a model change can show a hidden container.
@(private = "file")
switcher_sync_tree :: proc(w: ^Widget) -> (changed: bool) {
	if w == nil || w.releasing {
		return false
	}
	if w.switcher != nil {
		changed = switcher_sync(w, nil)
	}
	for child in w.children {
		changed |= switcher_sync_tree(child)
	}
	return
}

// Sizes the hidden children of a `size_to_largest` widget, which the layout
// does not visit.
@(private)
switcher_measure_hidden :: proc(w: ^Widget, r: ^render.Renderer) {
	measure :: proc(w: ^Widget, r: ^render.Renderer) {
		for child in w.children {
			measure(child, r)
		}
		layout_size(w, r)
	}
	for child in w.children {
		if child.hidden {
			measure(child, r)
		}
	}
}

@(private = "file")
switcher_require_system :: proc(
	ui: ^Ui,
	loc := #caller_location,
) -> ^Widget_System {
	if s := ui_find_system(ui, &SWITCHER_PROCS); s != nil {
		return s
	}
	s := new(Widget_System, ui.allocator, loc)
	s.allocator = ui.allocator
	s.procs = &SWITCHER_PROCS
	s.data = s
	// before the data and layout systems
	s.priority = -50
	s.phases = {.Pre_Layout}
	ui_register_system(ui, s, loc)
	return s
}

@(private = "file", rodata)
SWITCHER_PROCS := Widget_System_Procs {
	on_models_changed = proc(s: ^Widget_System, ctx: ^System_Context) -> bool {
		return switcher_sync_tree(ctx.root)
	},
	pre_layout = proc(s: ^Widget_System, ctx: ^System_Context) {
		if switcher_sync_tree(ctx.root) {
			ctx.unclipped_dirty = true
		}
	},
	on_widget_released = proc(s: ^Widget_System, w: ^Widget) {
		// called before `w` is detached
		p := w.parent
		if p != nil && p.switcher != nil && !p.releasing {
			switcher_sync(p, w)
		}
	},
	destroy = system_free,
}
