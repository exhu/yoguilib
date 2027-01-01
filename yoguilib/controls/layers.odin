package controls

// The default window tree: `root -> content | dialog layer | popup menu layer
// | tooltip layer`. The overlays are above the content, so that they paint
// and are hit on top without reordering.

import yg ".."

Layer_Events :: struct {
	// A mouse button went down on the backdrop of the layer.
	dialog_backdrop_down:     yg.Event_Id,
	popup_menu_backdrop_down: yg.Event_Id,
}

// Of the dialog and popup menu layers.
Layer_Desc :: struct {
	// Empty is "dialog_layer" or "popup_menu_layer". The dialog layer's is
	// also its focus group.
	name:              string,
	// Nil is `Color_Role.Backdrop` for dialogs and none for menus.
	backdrop:          yg.Theme_Color,
	// 0 is the event of `Layer_Events`.
	backdrop_event:    yg.Event_Id,
	no_backdrop_event: bool,
}

Tooltip_Layer_Desc :: struct {
	name:   string,
	style:  Maybe(yg.Tooltip_Style),
	timing: Maybe(yg.Tooltip_Timing),
}

Ui_Layers_Desc :: struct {
	root_name:  string,
	// Of the root and the content.
	width:      f32,
	height:     f32,
	// Nil is none.
	content_bg: yg.Theme_Color,
	dialog:     Layer_Desc,
	popup_menu: Layer_Desc,
	tooltip:    Tooltip_Layer_Desc,
}

Ui_Layers :: struct {
	root, content:                ^yg.Widget,
	dialog, popup_menu, tooltip: ^yg.Widget,
}

// Builds the tree; the caller makes it the root, see `yg.ui_set_root`.
ui_layers :: proc(
	ui: ^yg.Ui,
	desc := Ui_Layers_Desc{},
	loc := #caller_location,
) -> (
	l: Ui_Layers,
) {
	name := desc.root_name if desc.root_name != "" else "root"
	l.root = yg.widget_create(ui, name, loc)
	l.root.rect = {0, 0, desc.width, desc.height}
	l.content = full_layer(ui, l.root, "content", loc)
	l.content.rect = l.root.rect
	if desc.content_bg != nil {
		yg.widget_add_background(
			l.content,
			{color = desc.content_bg, style = .Rect},
			loc,
		)
	}
	l.dialog = dialog_layer(ui, l.root, desc.dialog, loc)
	l.popup_menu = popup_menu_layer(ui, l.root, desc.popup_menu, loc)
	l.tooltip = tooltip_layer(ui, l.root, desc.tooltip, loc)
	return
}

// Hidden while it holds no shown dialog: a column centring its dialogs, and
// the focus scope while shown.
dialog_layer :: proc(
	ui: ^yg.Ui,
	parent: ^yg.Widget,
	desc := Layer_Desc{},
	loc := #caller_location,
) -> ^yg.Widget {
	events := layer_events(ui, loc)
	name := desc.name if desc.name != "" else "dialog_layer"
	w := overlay_layer(
		ui,
		parent,
		name,
		desc,
		desc.backdrop != nil ? desc.backdrop : yg.Color_Role.Backdrop,
		events.dialog_backdrop_down,
		loc,
	)
	yg.widget_add_flex(
		w,
		{direction = .Column, justify = .Center, align = .Center},
		loc,
	)
	yg.widget_add_focus(
		w,
		{modal_root = true, skip = true, focus_root = true, group_name = name},
		loc,
	)
	yg.ui_set_layer(ui, .Dialog, w, loc)
	return w
}

popup_menu_layer :: proc(
	ui: ^yg.Ui,
	parent: ^yg.Widget,
	desc := Layer_Desc{},
	loc := #caller_location,
) -> ^yg.Widget {
	events := layer_events(ui, loc)
	w := overlay_layer(
		ui,
		parent,
		desc.name if desc.name != "" else "popup_menu_layer",
		desc,
		desc.backdrop,
		events.popup_menu_backdrop_down,
		loc,
	)
	yg.ui_set_layer(ui, .Popup_Menu, w, loc)
	return w
}

// A pass through layer with a hidden popup.
tooltip_layer :: proc(
	ui: ^yg.Ui,
	parent: ^yg.Widget,
	desc := Tooltip_Layer_Desc{},
	loc := #caller_location,
) -> ^yg.Widget {
	name := desc.name if desc.name != "" else "tooltip_layer"
	w := full_layer(ui, parent, name, loc)
	style := desc.style.? or_else yg.tooltip_style_default()

	popup := part(w, "popup", loc)
	popup.hidden = true
	yg.widget_add_size(
		popup,
		{
			padding = style.padding,
			max_width = style.max_width,
			max_height = style.max_height,
		},
		loc,
	)
	add_face(
		popup,
		style.colors.bg,
		style.colors.border,
		style.border_width,
		style.corner_radius,
		loc = loc,
	)
	popup.background.shadow = style.shadow
	yg.widget_add_text(
		popup,
		{
			color = style.colors.text,
			font_size = style.font_size,
			multiline = true,
		},
		loc,
	)
	yg.widget_add_tooltip_layer(
		w,
		{
			popup = popup.handle,
			style = style,
			timing = desc.timing.? or_else yg.tooltip_timing_default(),
		},
		loc,
	)
	yg.ui_set_layer(ui, .Tooltip, w, loc)
	return w
}

// The events of the layers, registered on the first call.
layer_events :: proc(ui: ^yg.Ui, loc := #caller_location) -> (e: Layer_Events) {
	yg.event_set_register(ui, &e, "yoguilib.layer", loc)
	return
}

// Anchored to all edges of `parent` and sized by its content.
@(private = "file")
full_layer :: proc(
	ui: ^yg.Ui,
	parent: ^yg.Widget,
	name: string,
	loc := #caller_location,
) -> ^yg.Widget {
	w := yg.widget_create(ui, name, loc)
	yg.widget_add_size(w, {}, loc)
	yg.widget_add_anchor(w, {0, 0, 0, 0}, loc)
	if parent != nil {
		yg.widget_add_child(parent, w, loc)
	}
	return w
}

// A hidden, hittable switcher layer.
@(private = "file")
overlay_layer :: proc(
	ui: ^yg.Ui,
	parent: ^yg.Widget,
	name: string,
	desc: Layer_Desc,
	backdrop: yg.Theme_Color,
	default_event: yg.Event_Id,
	loc := #caller_location,
) -> ^yg.Widget {
	w := full_layer(ui, parent, name, loc)
	w.hidden = true
	w.handle_input = true
	model := yg.model_create_for_widget(
		&ui.models,
		w.handle,
		yg.Switcher_Model,
		loc = loc,
	).model
	model.select_none = true
	yg.widget_add_switcher(w, model, hide_when_empty = true, loc = loc)
	if yg.theme_color_is_visible(backdrop) {
		yg.widget_add_background(w, {color = backdrop, style = .Rect}, loc)
	}
	event := desc.backdrop_event
	if event == 0 {
		event = default_event
	}
	if !desc.no_backdrop_event {
		yg.widget_add_mouse_event(w, {mouse_down = event}, loc)
	}
	return w
}
