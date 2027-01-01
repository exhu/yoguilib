package controls

// A framed single line text field, edited by the text edit system of the
// core. The controller validates: it writes the text of an `edited` event to
// the model, else the field shows the old text again.
//
// `text_input_add_menu` adds the right click Cut, Copy and Paste menu; fields
// without it link no menu code.

import yg ".."

Text_Input_Events :: struct {
	// Sent on commit with a `Text_Edit_Payload`, unless
	// `Text_Input_Desc.edited` is set.
	edited:                yg.View_Event(yg.Text_Edit_Payload),
	// Sent when the selection changes, unless `Text_Input_Desc.selection` is
	// set.
	selection:             yg.View_Event(yg.Text_Selection),
	// Internal: the context menu.
	menu_press, menu_pick: yg.Event_Id,
}

// The frame; the text is styled by `edit`.
Text_Input_Style :: struct {
	edit:          yg.Text_Edit_Style,
	bg:            yg.Theme_Color,
	border:        yg.Theme_Color,
	border_width:  f32,
	corner_radius: f32,
	padding:       yg.Insets,
}

text_input_style_default :: proc() -> Text_Input_Style {
	return {
		bg = yg.Color_Role.Field_Bg,
		border = yg.Color_Role.Control_Border,
		border_width = 1,
		corner_radius = 4,
		padding = {4, 6, 4, 6},
	}
}

Text_Input_Desc :: struct {
	using control:   Control_Options,
	// The default size is that of `rect`.
	using sizing:    Size_Options,
	// Nil creates one; get it from the `text_edit` of the widget.
	model:           ^yg.Text_Edit_Model,
	// Shown while there is no text.
	placeholder:     string,
	style:           Maybe(Text_Input_Style),
	// Sent on commit; 0 is `Text_Input_Events.edited`.
	edited:          yg.Event_Id,
	// 0 is `Text_Input_Events.selection`.
	selection:       yg.Event_Id,
	// Selects all when focused.
	select_on_focus: bool,
	read_only:       bool,
}

text_input :: proc(
	ui: ^yg.Ui,
	parent: ^yg.Widget,
	desc: Text_Input_Desc,
	loc := #caller_location,
) -> ^yg.Widget {
	events: Text_Input_Events
	yg.event_set_register(ui, &events, "yoguilib.text_input", loc)
	style := desc.style.? or_else text_input_style_default()
	size := size_resolve(
		desc.sizing,
		{
			width = fixed_or_auto(desc.rect.width),
			height = fixed_or_auto(desc.rect.height),
		},
	)
	size.padding = style.padding
	w := control_root(
		ui,
		parent,
		desc.control,
		desc.sizing,
		size,
		"text_input",
		loc,
	)
	add_face(
		w,
		style.bg,
		style.border,
		style.border_width,
		style.corner_radius,
		yg.RELIEF_SUNKEN,
		loc = loc,
	)
	if tooltip := desc.tooltip.? or_else ""; tooltip != "" {
		yg.widget_add_tooltip(w, tooltip, loc = loc)
	}
	// so that a drag selection goes on outside of the window
	yg.widget_add_mouse_event(w, {cursor_capture = .Capture}, loc)
	if !desc.not_focusable {
		yg.widget_add_focus(w, loc = loc)
	} else {
		yg.widget_add_focus(w, {no_tab_stop = true}, loc)
	}

	model: yg.Model_Handle(yg.Text_Edit_Model)
	if desc.model == nil {
		model = yg.model_create_for_widget(
			&ui.models,
			w.handle,
			yg.Text_Edit_Model,
			loc = loc,
		)
	} else {
		model = yg.model_ensure_for_widget(
			&ui.models,
			w.handle,
			desc.model,
			yg.model_destroy_none,
			loc = loc,
		)
	}
	edited := desc.edited if desc.edited != 0 else events.edited.id
	selection := events.selection.id
	if desc.selection != 0 {
		selection = desc.selection
	}
	yg.widget_add_text_edit(
		w,
		{
			model = model,
			edited_event = edited,
			selection_event = selection,
			style = style.edit,
			placeholder = desc.placeholder,
			select_on_focus = desc.select_on_focus,
			read_only = desc.read_only,
		},
		loc,
	)
	return w
}

@(private = "file")
Text_Menu_System :: struct {
	using system: yg.Widget_System,
	events:       Text_Input_Events,
}

// Adds the right click Cut, Copy and Paste menu to the text input `w`. Needs
// the popup menu layer.
text_input_add_menu :: proc(w: ^yg.Widget, loc := #caller_location) {
	assert(
		w.text_edit != nil && w.mouse_event != nil,
		"not a text input",
		loc,
	)
	s := text_menu_require_system(w.ui, loc)
	w.mouse_event.mouse_down = s.events.menu_press
}

@(private = "file")
text_menu_open :: proc(
	s: ^Text_Menu_System,
	w: ^yg.Widget,
	pos: [2]f32,
) {
	yg.ui_focus_widget(s.ui, w)
	editable := !w.text_edit.read_only
	selected := yg.text_edit_selected_text(w) != ""
	clip := yg.ui_clipboard(s.ui) != ""
	items := [?]Menu_Item {
		{label = "Cut", shortcut = "Ctrl+X"},
		{label = "Copy", shortcut = "Ctrl+C"},
		{label = "Paste", shortcut = "Ctrl+V"},
	}
	items[0].disabled = !(selected && editable)
	items[1].disabled = !selected
	items[2].disabled = !(clip && editable)
	popup_menu_open(
		s.ui,
		pos,
		{
			name = "text_input_menu",
			items = items[:],
			owner = w,
			action = s.events.menu_pick,
			no_closed_event = true,
		},
	)
}

@(private = "file")
text_menu_require_system :: proc(
	ui: ^yg.Ui,
	loc := #caller_location,
) -> ^Text_Menu_System {
	if s := yg.ui_find_system(ui, &TEXT_MENU_PROCS); s != nil {
		return (^Text_Menu_System)(s.data)
	}
	s := new(Text_Menu_System, ui.allocator, loc)
	s.allocator = ui.allocator
	s.procs = &TEXT_MENU_PROCS
	s.data = s
	s.phases = {.Capture}
	yg.event_set_register(ui, &s.events, "yoguilib.text_input", loc)
	yg.ui_register_system(ui, s, loc)
	return s
}

@(private = "file", rodata)
TEXT_MENU_PROCS := yg.Widget_System_Procs {
	handle_capture_event = proc(
		sys: ^yg.Widget_System,
		ev: yg.App_Event,
		ctx: ^yg.System_Context,
	) -> (
		result: yg.System_Event_Result,
	) {
		data, ok := ev.data.(yg.View_Data)
		if !ok {
			return
		}
		s := (^Text_Menu_System)(sys.data)
		press := data.id == s.events.menu_press
		if !press && data.id != s.events.menu_pick {
			return
		}
		result.consumed = true
		w := yg.ui_widget(ctx.ui, data.widget)
		if w == nil || w.text_edit == nil || !yg.widget_is_enabled(w) {
			return
		}
		if press {
			mouse, _ := yg.payload_get(data.payload, yg.Mouse_Event_Value)
			if mouse.button == 3 {
				text_menu_open(s, w, mouse.window)
			}
			return
		}
		pick, _ := yg.payload_get(data.payload, Menu_Action)
		actions := [?]yg.Clipboard_Action{.Cut, .Copy, .Paste}
		if pick.index >= 0 && pick.index < len(actions) {
			result.request_pipeline_pass = yg.text_edit_apply_clipboard(
				w,
				actions[pick.index],
			)
		}
		return
	},
	destroy = yg.system_free,
}
