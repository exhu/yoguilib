package yoguilib

// Helpers for views which copy model state into widgets.

// Assigns and returns true if `value` differed. Marks nothing: call
// `widget_update` once after a batch (collect with `|=`).
assign_if_changed :: proc(field: ^$T, value: T) -> bool {
	if field^ == value {
		return false
	}
	field^ = value
	return true
}

// Shows `caption` in the text label of `w`, if it has one.
widget_update_caption :: proc(w: ^Widget, caption: string) {
	if w == nil || w.releasing || w.text == nil {
		return
	}
	if widget_set_caption(w, caption) {
		widget_update(w, .Content)
	}
}

// Shows or hides `w`.
widget_update_visibility :: proc(w: ^Widget, visible: bool) {
	if w != nil && assign_if_changed(&w.hidden, !visible) {
		widget_update(w, .Layout)
	}
}

// Enables or disables input of `w`.
widget_update_input_enabled :: proc(w: ^Widget, enabled: bool) {
	if w != nil &&
	   !w.releasing &&
	   assign_if_changed(&w.input_disabled, !enabled) {
		widget_update(w, .Visuals)
	}
}
