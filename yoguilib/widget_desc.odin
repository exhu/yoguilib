package yoguilib

// Creating a widget with its components in one call.

import "render"

// What `widget_make` sets up; the zero value is a bare widget.
Widget_Desc :: struct {
	// Borrowed.
	name:       string,
	// Relative to the parent; layout overrides it as the components say.
	rect:       render.Rect,
	size:       Maybe(Size),
	flex:       Maybe(Flex_Container),
	anchor:     Maybe(Anchor),
	background: Maybe(Background),
	// A border without a width gets `DEFAULT_DESC_BORDER_WIDTH`.
	border:     Maybe(Border),
	// Its strings are cloned.
	text:       Maybe(Text_Label),
	// A widget with mouse events takes pointer input.
	mouse:      Mouse_Event,
}

// A new widget, added to `parent` unless that is nil.
widget_make :: proc(
	ui: ^Ui,
	parent: ^Widget,
	desc: Widget_Desc,
	loc := #caller_location,
) -> ^Widget {
	w := widget_create(ui, desc.name, loc)
	w.rect = desc.rect
	if v, ok := desc.size.?; ok {
		widget_add_size(w, v, loc)
	}
	if v, ok := desc.flex.?; ok {
		widget_add_flex(w, v, loc)
	}
	if v, ok := desc.anchor.?; ok {
		widget_add_anchor(w, v, loc)
	}
	if v, ok := desc.background.?; ok {
		widget_add_background(w, v, loc)
	}
	if v, ok := desc.border.?; ok {
		if v.width == nil {
			v.width = DEFAULT_DESC_BORDER_WIDTH
		}
		widget_add_border(w, v, loc)
	}
	if v, ok := desc.text.?; ok {
		widget_add_text(w, v, loc)
	}
	if desc.mouse != {} {
		widget_add_mouse_event(w, desc.mouse, loc)
	}
	if parent != nil {
		widget_add_child(parent, w, loc)
	}
	return w
}
