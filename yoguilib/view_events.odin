package yoguilib

// View events of widgets, and widget views which rename them on the way up.

// The callbacks of a widget view; any of them may be nil.
Widget_View_Procs :: struct {
	// A model watched with `widget_view_watch` was committed: copy it into
	// the widgets below `w`.
	update:    proc(data: rawptr, w: ^Widget),
	// Rewrites an event which `renames` maps to `new_id`, instead of the
	// plain renaming.
	translate: proc(
		data: rawptr,
		ev: ^View_Data,
		w: ^Widget,
		new_id: Event_Id,
	),
	// The widget is torn down.
	destroy:   proc(data: rawptr),
}

// The component of a view widget.
Widget_View :: struct {
	procs:   ^Widget_View_Procs,
	data:    rawptr,
	widget:  ^Widget,
	// Events from the widget or below are renamed here; a 0 target drops the
	// event.
	renames: Event_Id_Map,
}

// Makes `w` a view; `procs` may be nil for one which only renames. Again
// replaces the procs and drops the renames, keeping the model watches.
widget_add_view :: proc(
	w: ^Widget,
	procs: ^Widget_View_Procs = nil,
	data: rawptr = nil,
	loc := #caller_location,
) -> ^Widget_View {
	if w.view != nil {
		view_clear(w.view)
	} else {
		// watches point at it, so it is never moved
		w.view = new(Widget_View, w.ui.allocator, loc)
	}
	w.view^ = {
		procs  = procs,
		data   = data,
		widget = w,
	}
	w.is_view = true
	widget_update(w, .Parent_View)
	return w.view
}

widget_view_rename :: proc(
	w: ^Widget,
	from, to: Event_Id,
	loc := #caller_location,
) {
	assert(w.view != nil, "widget has no view", loc)
	event_id_map_set(&w.view.renames, from, to, w.ui.allocator, loc)
}

// Calls `update` of the view when the model of `slot` was committed.
widget_view_watch :: proc(w: ^Widget, slot: Model_Slot_Id) {
	assert(w.view != nil, "widget has no view")
	model_watch_widget_view(&w.ui.models, slot, w.handle, {proc(data: rawptr) {
			v := (^Widget_View)(data)
			if v.procs != nil && v.procs.update != nil {
				v.procs.update(v.data, v.widget)
			}
		}, w.view})
}

// Sends the view event `id` of `w` (may be nil) through the views from `w`
// up, which may rename or drop it.
ui_pass_view_event :: proc(
	ui: ^Ui,
	w: ^Widget,
	id: Event_Id,
	payload := Payload{},
) {
	ev := View_Data {
		id      = id,
		payload = payload,
	}
	if w != nil {
		ev.widget = w.handle
		if w.parent_view != nil {
			ev.view_widget = w.parent_view.handle
		}
		v := w if w.view != nil else w.parent_view
		for ; v != nil; v = v.parent_view {
			if v.view == nil {
				continue
			}
			to, ok := event_id_map_lookup(v.view.renames, ev.id)
			if !ok {
				continue
			}
			if to == 0 {
				return
			}
			procs := v.view.procs
			if procs != nil && procs.translate != nil {
				procs.translate(v.view.data, &ev, v, to)
			} else {
				ev.id = to
				ev.view_widget = v.handle
			}
		}
	}
	ui_send_event(ui, {data = ev})
}

@(private)
widget_view_destroy :: proc(w: ^Widget) {
	if w.view == nil {
		return
	}
	view_clear(w.view)
	free(w.view, w.ui.allocator)
	w.view = nil
}

@(private = "file")
view_clear :: proc(v: ^Widget_View) {
	if v.procs != nil && v.procs.destroy != nil {
		v.procs.destroy(v.data)
	}
	event_id_map_destroy(&v.renames)
}
