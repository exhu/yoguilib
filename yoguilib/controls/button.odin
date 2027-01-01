package controls

// A push button is one widget: a `Press_Action`, a `State_Look` and a face.
// `Widget.input_disabled` is its disabled flag.

import yg ".."
import "../commands"

DEFAULT_BUTTON_WIDTH :: 100
DEFAULT_BUTTON_HEIGHT :: 36

// Shape, caption font and padding of a button.
Button_Shape :: struct {
	// 0 is square.
	corner_radius: f32,
	// 0 is no border.
	border_width:  f32,
	font_size:     f32,
	padding:       yg.Insets,
}

button_shape_default :: proc() -> Button_Shape {
	return {6, 1, 13, {6, 14, 6, 14}}
}

Button_Desc :: struct {
	using control:    Control_Options,
	// The default size is that of `rect`, else 100 x 36.
	using sizing:     Size_Options,
	using activation: Activation_Options,
	text:             string,
	// Shown instead of the caption, in the text color.
	icon:             Maybe(yg.Vector_Icon),
	icon_style:       yg.Icon_Style,
	// Zero is `yg.button_style_default`. With default resting colors, focus
	// and `default_button` change them.
	style:            yg.Button_Style,
	shape:            Maybe(Button_Shape),
	// Fade to `style.hovered` under the pointer.
	hover:            bool,
	// Initial; a checkable command wins.
	checked:          bool,
	// Enter presses it while its dialog is shown.
	default_button:   bool,
	// Alt+key presses it; an ASCII letter or digit.
	access_key:       u8,
	trigger:          yg.Press_Trigger,
	// Needs `.Press`.
	repeat:           yg.Press_Repeat,
}

button :: proc(
	ui: ^yg.Ui,
	parent: ^yg.Widget,
	desc: Button_Desc,
	loc := #caller_location,
) -> ^yg.Widget {
	assert(
		!desc.repeat.enabled || desc.trigger == .Press,
		"repeat requires the Press trigger",
		loc,
	)
	assert(desc.action == 0 || desc.command == 0, "action or command", loc)
	width := desc.rect.width
	height := desc.rect.height
	size := size_resolve(
		desc.sizing,
		yg.size_fixed(
			width if width > 0 else DEFAULT_BUTTON_WIDTH,
			height if height > 0 else DEFAULT_BUTTON_HEIGHT,
		),
	)
	shape := desc.shape.? or_else button_shape_default()
	size.padding = shape.padding

	style := desc.style
	if style == {} {
		style = yg.button_style_default()
	}
	// not for own resting colors: focus would replace them
	if style.normal == yg.button_style_default().normal {
		if style.focused == nil {
			style.focused = yg.Widget_Colors {
				yg.Color_Role.Control_Hover_Bg,
				yg.Color_Role.Control_Hover_Border,
				yg.Color_Role.Text,
			}
		}
		if desc.default_button {
			style.normal.border = yg.Color_Role.Accent_Border
		}
	}

	w := control_root(
		ui,
		parent,
		desc.control,
		desc.sizing,
		size,
		"button",
		loc,
	)
	add_face(
		w,
		style.normal.bg,
		style.normal.border,
		shape.border_width,
		shape.corner_radius,
		loc = loc,
	)
	icon, has_icon := desc.icon.?
	yg.widget_add_text(
		w,
		{
			caption = "" if has_icon else desc.text,
			color = style.normal.text,
			font_size = shape.font_size,
			alignment = .Center,
		},
		loc,
	)
	if has_icon {
		yg.widget_add_icon(w, icon, desc.icon_style, loc)
	}

	press := yg.widget_add_press_action(
		w,
		{event = desc.action, trigger = desc.trigger, repeat = desc.repeat},
		loc,
	)
	checked := desc.checked
	tooltip, has_tooltip := desc.tooltip.?
	if desc.command != 0 {
		r := commands.registry_of(ui, loc)
		commands.press_action_bind(r, w, desc.command, loc)
		// applied here, so that a later sync does not override `disabled`
		press.seen = press.binding.version(press.binding.data)
		enabled, is_checked, checkable := press.binding.state(
			press.binding.data,
			desc.command,
		)
		w.input_disabled = desc.disabled || !enabled
		if checkable {
			checked = is_checked
		}
		if !has_tooltip {
			tooltip = command_tooltip_text(ui, desc.command)
			has_tooltip = true
		}
	}
	if has_tooltip {
		yg.widget_add_tooltip(w, tooltip, loc = loc)
	}
	yg.widget_add_press_state(w, loc)
	if desc.hover {
		yg.widget_add_hover_state(w, loc)
	}
	if desc.default_button {
		yg.widget_add_default_button(w, loc)
	}
	if desc.access_key != 0 {
		yg.widget_add_access_key(w, {key = desc.access_key}, loc)
	}
	if !desc.not_focusable {
		yg.widget_add_focus(w, loc = loc)
	}
	yg.widget_add_state_look(w, style, checked, loc)
	return w
}
