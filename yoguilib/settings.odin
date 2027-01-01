package yoguilib

// Global UI behavior settings.

// How mouse clicks open items in lists such as file dialogs.
Mouse_Open_Action :: enum u8 {
	// First click selects, double click opens.
	Double_Click,
	Single_Click,
}

// A system model of the `Ui` (`ui.settings`).
Ui_Settings_Model :: struct {
	using model:       Model,
	mouse_open_action: Mouse_Open_Action,
}

// Commits only when the value changes.
ui_settings_set_mouse_open_action :: proc(
	m: ^Ui_Settings_Model,
	action: Mouse_Open_Action,
) {
	if action == m.mouse_open_action {
		return
	}
	model_edit(m)
	m.mouse_open_action = action
	model_commit(m)
}
