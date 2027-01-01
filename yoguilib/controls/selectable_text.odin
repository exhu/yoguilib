package controls

// Read only text which can be selected and copied: one widget with a
// `Text_View`. A press focuses it, but Tab does not reach it.

import yg ".."

Selectable_Text_Desc :: struct {
	using control: Control_Options,
	// An axis with a positive `rect` extent is fixed, else it fits the text;
	// a fitted width is that of the widest row, so set `max_width` to wrap.
	using sizing:  Size_Options,
	// Cloned.
	text:          string,
	// Shows it as one line, its line breaks turned into spaces.
	single_line:   bool,
	// Breaks rows only at line breaks.
	no_wrap:       bool,
	// Points; 0 is the default size.
	font_size:     f32,
	// Nil is `Color_Role.Text`.
	color:         yg.Theme_Color,
	alignment:     yg.Text_Alignment,
}

selectable_text :: proc(
	ui: ^yg.Ui,
	parent: ^yg.Widget,
	desc: Selectable_Text_Desc,
	loc := #caller_location,
) -> ^yg.Widget {
	size := size_resolve(
		desc.sizing,
		{
			width = fixed_or_auto(desc.rect.width),
			height = fixed_or_auto(desc.rect.height),
		},
	)
	w := control_root(
		ui,
		parent,
		desc.control,
		desc.sizing,
		size,
		"selectable_text",
		loc,
	)
	if tooltip := desc.tooltip.? or_else ""; tooltip != "" {
		yg.widget_add_tooltip(w, tooltip, loc = loc)
	}
	if !desc.not_focusable {
		yg.widget_add_focus(w, {no_tab_stop = true}, loc)
	}
	text := desc.text
	if desc.single_line {
		text = yg.text_single_line(text)
	}
	yg.widget_add_text_view(
		w,
		{
			text = text,
			color = desc.color,
			font_size = desc.font_size,
			alignment = desc.alignment,
			no_wrap = desc.no_wrap,
			fit_content = true,
		},
		loc,
	)
	return w
}
