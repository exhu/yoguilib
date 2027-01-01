package yoguilib

// Captured viewport mode: one widget gets all pointer input with the cursor
// locked, and the "captured" input context blocks the others. Left by Esc,
// F6, or when the widget is released, hidden or disabled.

ui_require_viewport_capture :: proc(ui: ^Ui, loc := #caller_location) {
	ui_require_focus_system(ui, loc)
	ui.input_system.enter_capture = ui_enter_captured_mode
	ui.input_system.leave_capture = ui_leave_captured_mode
}

// The captured widget, or nil.
ui_captured_widget :: proc(ui: ^Ui) -> ^Widget {
	return ui_widget(ui, ui.captured)
}

// `w` needs a `Viewport_Capture`. Does nothing while it is not usable or a
// dialog is open.
ui_enter_captured_mode :: proc(ui: ^Ui, w: ^Widget) {
	assert(w != nil && !w.releasing, "captured widget is nil or released")
	assert(w.viewport_capture != nil, "widget has no viewport capture")
	if !widget_is_usable(w) ||
	   input_contexts_has(&ui.input_contexts, DIALOG_INPUT_CONTEXT) ||
	   ui.captured == w.handle {
		return
	}
	ui_leave_captured_mode(ui)
	s := ui_require_focus_system(ui)
	s.pre_capture = ui.focused
	ui_clear_focus(ui)
	vp := w.viewport_capture
	ui.captured = w.handle
	s.capture_ctx = vp.context_name
	if s.capture_ctx == "" {
		s.capture_ctx = CAPTURED_INPUT_CONTEXT
	}
	ui_push_input_context(ui, s.capture_ctx, true)
	input_set_persistent(ui, w)
	if vp.capture_entered != 0 {
		ui_pass_view_event(ui, w, vp.capture_entered)
	}
}

ui_leave_captured_mode :: proc(ui: ^Ui) {
	if ui.captured == {} {
		return
	}
	// nil while it is released
	prev := ui_widget(ui, ui.captured)
	ui.captured = {}
	s := ui_require_focus_system(ui)
	input_clear_persistent(ui)
	ui_pop_input_context(ui, s.capture_ctx)
	if prev != nil {
		ui_focus_widget(ui, prev)
	}
	if ui_focused_widget(ui) == nil {
		if before := ui_widget(ui, s.pre_capture); before != nil {
			ui_focus_widget(ui, before)
		}
	}
	s.pre_capture = {}
	if prev != nil &&
	   prev.viewport_capture != nil &&
	   prev.viewport_capture.capture_left != 0 {
		ui_pass_view_event(ui, prev, prev.viewport_capture.capture_left)
	}
}
