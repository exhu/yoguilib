package controls

// A checkbox is a pressable root with a box and a label:
//
//	root   Press_Action, Focus, Press_State, Tooltip, flex row, view
//	 |- box    face, check mark icon and State_Look
//	 `- label  caption and State_Look
//
// It never changes what it shows: a click or key sends the action (or
// `Checkbox_Events.toggled`), and the application changes the model; or it
// fires the command.

import "base:runtime"

import yg ".."
import "../commands"
import "../render"

Checkbox_Events :: struct {
	// Sent when there is no action and no command.
	toggled: yg.Event_Id,
}

// The zero value is unchecked and enabled.
Checkbox_Model :: struct {
	using model: yg.Model,
	checked:     bool,
	disabled:    bool,
}

// Commits only if the value changes.
checkbox_model_set_checked :: proc(m: ^Checkbox_Model, value: bool) {
	if m.checked != value {
		yg.model_edit(m)
		m.checked = value
		yg.model_commit(m)
	}
}

checkbox_model_set_enabled :: proc(m: ^Checkbox_Model, value: bool) {
	if m.disabled == value {
		yg.model_edit(m)
		m.disabled = !value
		yg.model_commit(m)
	}
}

Checkbox_Style :: struct {
	// Side of the square box.
	box_size:            f32,
	box_radius:          f32,
	// Between the box and the caption.
	box_gap:             f32,
	border_width:        f32,
	// Points.
	font_size:           f32,
	padding:             yg.Insets,
	box_bg:              yg.Theme_Color,
	box_border:          yg.Theme_Color,
	pressed_box_bg:      yg.Theme_Color,
	pressed_check:       yg.Theme_Color,
	checked_box_bg:      yg.Theme_Color,
	checked_box_border:  yg.Theme_Color,
	check_color:         yg.Theme_Color,
	text_color:          yg.Theme_Color,
	disabled_box_bg:     yg.Theme_Color,
	disabled_box_border: yg.Theme_Color,
	disabled_check:      yg.Theme_Color,
	disabled_text:       yg.Theme_Color,
}

checkbox_style_default :: proc() -> Checkbox_Style {
	return {
		box_size = 18,
		box_radius = 3,
		box_gap = 8,
		border_width = 1.5,
		font_size = 13,
		padding = {4, 4, 4, 4},
		box_bg = yg.Color_Role.Field_Bg,
		box_border = yg.Color_Role.Control_Border,
		pressed_box_bg = yg.Color_Role.Control_Pressed_Bg,
		pressed_check = yg.Color_Role.Text,
		checked_box_bg = yg.Color_Role.Toggle_Bg,
		checked_box_border = yg.Color_Role.Toggle_Border,
		check_color = yg.Color_Role.On_Accent,
		text_color = yg.Color_Role.Text,
		disabled_box_bg = yg.Color_Role.Control_Disabled_Bg,
		disabled_box_border = yg.Color_Role.Control_Disabled_Border,
		disabled_check = yg.Color_Role.Text_Disabled,
		disabled_text = yg.Color_Role.Text_Disabled,
	}
}

Checkbox_Desc :: struct {
	using control:    Control_Options,
	// Sized to content by default.
	using sizing:     Size_Options,
	// A command must be checkable; it excludes `model`.
	using activation: Activation_Options,
	// Empty shows the label of the command, if any.
	text:             string,
	model:            ^Checkbox_Model,
	style:            Maybe(Checkbox_Style),
	// Alt+key toggles it; underlined in the caption.
	access_key:       u8,
}

@(private = "file")
Checkbox_View :: struct {
	allocator: runtime.Allocator,
	root:      ^yg.Widget,
	box:       ^yg.Widget,
	// One of the two is set.
	model:     ^Checkbox_Model,
	registry:  ^commands.Registry,
	command:   yg.Event_Id,
	seen:      u64,
	style:     Checkbox_Style,
}

checkbox :: proc(
	ui: ^yg.Ui,
	parent: ^yg.Widget,
	desc: Checkbox_Desc,
	loc := #caller_location,
) -> ^yg.Widget {
	assert(desc.action == 0 || desc.command == 0, "action or command", loc)
	assert(desc.command == 0 || desc.model == nil, "command or model", loc)
	events: Checkbox_Events
	yg.event_set_register(ui, &events, "yoguilib.checkbox", loc)
	style := desc.style.? or_else checkbox_style_default()

	size := size_resolve(desc.sizing, {})
	size.padding = style.padding
	root := control_root(
		ui,
		parent,
		desc.control,
		desc.sizing,
		size,
		"checkbox",
		loc,
	)
	yg.widget_add_flex(
		root,
		{direction = .Row, gap = style.box_gap, align = .Center},
		loc,
	)

	box := part(root, "box", loc)
	yg.widget_add_size(box, yg.size_fixed(style.box_size, style.box_size), loc)
	add_face(
		box,
		style.box_bg,
		style.box_border,
		style.border_width,
		style.box_radius,
		loc = loc,
	)
	// holds the color of the mark
	yg.widget_add_text(box, {color = style.check_color}, loc)
	// drawn inside the border, in box units relative to the whole box
	inner := style.box_size - style.border_width * 2
	assert(inner > 0, "the border leaves no room for the mark", loc)
	yg.widget_add_icon(
		box,
		{view_box = inner},
		{style.box_size, style.box_size * 0.13},
		loc,
	)

	label := part(root, "label", loc)
	text := desc.text
	registry: ^commands.Registry
	if desc.command != 0 {
		registry = commands.registry_of(ui, loc)
		if text == "" {
			text = commands.label(registry, desc.command, loc)
		}
	}
	label_size := yg.Size{}
	if size.width.mode != .Auto {
		// takes the rest, so that a long caption is cut at the edge
		label_size.width = {1, .Fraction}
	}
	yg.widget_add_size(label, label_size, loc)
	yg.widget_add_text(
		label,
		{
			caption = text,
			color = style.text_color,
			font_size = style.font_size,
			no_ellipsis = true,
		},
		loc,
	)
	label.hidden = text == ""

	press := yg.widget_add_press_action(
		root,
		{event = desc.action if desc.action != 0 else events.toggled},
		loc,
	)
	tooltip := desc.tooltip.? or_else ""
	if desc.command != 0 {
		press.event = 0
		commands.press_action_bind(registry, root, desc.command, loc)
		if desc.tooltip == nil {
			tooltip = command_tooltip_text(ui, desc.command)
		}
	}
	if tooltip != "" {
		yg.widget_add_tooltip(root, tooltip, loc = loc)
	}
	yg.widget_add_press_state(root, loc)
	if !desc.not_focusable {
		yg.widget_add_focus(root, loc = loc)
	}
	if desc.access_key != 0 {
		yg.widget_add_access_key(
			label,
			{key = desc.access_key, target = root.handle},
			loc,
		)
	}

	v := new(Checkbox_View, ui.allocator, loc)
	v^ = {
		allocator = ui.allocator,
		root      = root,
		box       = box,
		registry  = registry,
		command   = desc.command,
		style     = style,
	}
	yg.widget_add_view(root, &CHECKBOX_VIEW, v, loc)
	if desc.command != 0 {
		yg.widget_view_watch(root, registry.state.slot)
	} else {
		v.model = desc.model
		if v.model == nil {
			v.model = yg.model_create_for_widget(
				&ui.models,
				root.handle,
				Checkbox_Model,
				loc = loc,
			).model
		} else {
			yg.model_ensure_for_widget(
				&ui.models,
				root.handle,
				v.model,
				yg.model_destroy_none,
				loc = loc,
			)
		}
		yg.widget_view_watch(root, v.model.slot)
	}

	checked, enabled := checkbox_state(v)
	// applied here, so that a later sync does not override `disabled`
	v.seen = checkbox_version(v)
	if desc.command != 0 {
		press.seen = press.binding.version(press.binding.data)
	}
	root.input_disabled = desc.disabled || !enabled
	box_look := yg.button_style_default()
	box_look.normal = {style.box_bg, style.box_border, style.check_color}
	box_look.checked = {
		style.checked_box_bg,
		style.checked_box_border,
		style.check_color,
	}
	box_look.pressed = {
		style.pressed_box_bg,
		style.box_border,
		style.pressed_check,
	}
	box_look.disabled = {
		style.disabled_box_bg,
		style.disabled_box_border,
		style.disabled_check,
	}
	box_look.sink_px = 0
	// the mark shows the checked state; the box only sinks while pressed
	box_look.checked_relief = yg.RELIEF_RAISED
	yg.widget_add_state_look(box, box_look, checked, loc)
	checkbox_show(v, checked)

	label_look := yg.button_style_default()
	colors := yg.Widget_Colors{text = style.text_color}
	label_look.normal = colors
	label_look.checked = colors
	label_look.hovered = colors
	label_look.pressed = colors
	label_look.focused = nil
	label_look.disabled = {text = style.disabled_text}
	label_look.sink_px = 0
	yg.widget_add_state_look(label, label_look, loc = loc)
	return root
}

// The box of a checkbox shows a check mark.
checkbox_is_checked :: proc(w: ^yg.Widget) -> bool {
	v := (^Checkbox_View)(view_data(w, &CHECKBOX_VIEW))
	return v != nil && v.box.state_look.is_checked
}

@(private = "file")
checkbox_state :: proc(v: ^Checkbox_View) -> (checked, enabled: bool) {
	if v.command != 0 {
		return commands.get_checked(v.registry, v.command),
			commands.get_enabled(v.registry, v.command)
	}
	return v.model.checked, !v.model.disabled
}

// Of the state which is shown.
@(private = "file")
checkbox_version :: proc(v: ^Checkbox_View) -> u64 {
	if v.command != 0 {
		return yg.model_version(&v.registry.state)
	}
	return yg.model_version(v.model)
}

// Puts the mark and the pressed border of `checked` on the box.
@(private = "file")
checkbox_show :: proc(v: ^Checkbox_View, checked: bool) {
	box := v.box
	look := box.state_look
	look.is_checked = checked
	// a press changes the fill and the mark, not the border
	look.style.pressed.border =
		v.style.checked_box_border if checked else v.style.box_border
	path := &box.icon.stroke_path
	render.path_clear(path)
	if checked {
		side := v.style.box_size
		// icons start on a whole logic unit inside the border
		inset := f32(int(v.style.border_width))
		point :: proc(x, y, side, inset: f32) -> render.Point {
			return {x * side - inset, y * side - inset}
		}
		render.path_move_to(path, point(0.22, 0.52, side, inset))
		render.path_line_to(path, point(0.43, 0.74, side, inset))
		render.path_line_to(path, point(0.79, 0.28, side, inset))
	}
	yg.widget_update(box, .Visuals)
}

@(private = "file", rodata)
CHECKBOX_VIEW := yg.Widget_View_Procs {
	update = proc(data: rawptr, w: ^yg.Widget) {
		v := (^Checkbox_View)(data)
		checked, enabled := checkbox_state(v)
		version := checkbox_version(v)
		if version != v.seen {
			v.seen = version
			yg.widget_update_input_enabled(w, enabled)
		}
		if checked != v.box.state_look.is_checked {
			checkbox_show(v, checked)
			yg.ui_request_system_update(w.ui)
		}
	},
	destroy = proc(data: rawptr) {
		v := (^Checkbox_View)(data)
		free(v, v.allocator)
	},
}
