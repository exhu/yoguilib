// Controls built from plain widgets. Programs which do not import this
// package link none of it.
//
// The pattern of every control:
// - `name(ui, parent, Name_Desc) -> ^yg.Widget` builds it; `parent` may be
//   nil. Composites return their root and keep the order of their children.
// - The zero `Name_Desc` is the default control. It embeds `Control_Options`,
//   `Size_Options` and, if activated, `Activation_Options` with `using`.
//   `name` and icon strings are borrowed, other strings cloned.
// - The constructor installs the widget systems it uses and registers its
//   event set (`<Name>_Events`, prefix "yoguilib.<name>").
// - A composite takes a `^Name_Model` of the caller, or creates one owned by
//   its widget when nil. An unregistered model of the caller is registered
//   for the widget: register one shared by several widgets first.
// - View state is the `Widget_View` of the root, freed with it: do not
//   replace that view. Rename events on an ancestor view instead.
package controls

import "core:strings"

import yg ".."
import "../commands"
import "../render"

Control_Options :: struct {
	// Not unique; borrowed. Empty is the name of the control.
	name:          string,
	hidden:        bool,
	disabled:      bool,
	// Tab does not reach it.
	not_focusable: bool,
	anchor:        Maybe(yg.Anchor),
	// Nil is the default of the control (that of its command, if any); empty
	// is the caption of a button, and none for other controls.
	tooltip:       Maybe(string),
}

Size_Options :: struct {
	// Initial rect; layout overrides it. Positive extents are the default
	// size of some controls.
	rect:       render.Rect,
	// Replaces the default size of the control.
	size:       Maybe(yg.Size),
	// Override one axis.
	width:      Maybe(yg.Dimension),
	height:     Maybe(yg.Dimension),
	min_width:  f32,
	min_height: f32,
	max_width:  Maybe(f32),
	max_height: Maybe(f32),
}

// What activating a control does: send a view event or fire a command, never
// both.
Activation_Options :: struct {
	action:  yg.Event_Id,
	// Registered with `commands`, with its bindings already added: the
	// tooltip is composed when the control is built. The control mirrors the
	// command's states.
	command: yg.Event_Id,
}

// `default_size` with the overrides of `o`.
size_resolve :: proc(o: Size_Options, default_size: yg.Size) -> yg.Size {
	s := o.size.? or_else default_size
	if v, ok := o.width.?; ok {
		s.width = v
	}
	if v, ok := o.height.?; ok {
		s.height = v
	}
	if o.min_width > 0 {
		s.min_width = o.min_width
	}
	if o.min_height > 0 {
		s.min_height = o.min_height
	}
	if o.max_width != nil {
		s.max_width = o.max_width
	}
	if o.max_height != nil {
		s.max_height = o.max_height
	}
	return s
}

// A fixed dimension for a positive `v`, else sized to content.
@(private)
fixed_or_auto :: proc(v: f32) -> yg.Dimension {
	return {v, .Fixed} if v > 0 else {}
}

// The root widget of a control with its size, added to `parent`.
@(private)
control_root :: proc(
	ui: ^yg.Ui,
	parent: ^yg.Widget,
	o: Control_Options,
	sizing: Size_Options,
	size: yg.Size,
	default_name: string,
	loc := #caller_location,
) -> ^yg.Widget {
	w := yg.widget_create(
		ui,
		o.name if o.name != "" else default_name,
		loc,
	)
	w.rect = sizing.rect
	if size.width.mode == .Fixed && size.width.value > 0 {
		w.rect.width = size.width.value
	}
	if size.height.mode == .Fixed && size.height.value > 0 {
		w.rect.height = size.height.value
	}
	yg.widget_add_size(w, size, loc)
	w.hidden = o.hidden
	w.input_disabled = o.disabled
	if v, ok := o.anchor.?; ok {
		yg.widget_add_anchor(w, v, loc)
	}
	if parent != nil {
		yg.widget_add_child(parent, w, loc)
	}
	return w
}

// A child widget; `name` is borrowed.
@(private)
part :: proc(
	parent: ^yg.Widget,
	name: string,
	loc := #caller_location,
) -> ^yg.Widget {
	w := yg.widget_create(parent.ui, name, loc)
	yg.widget_add_child(parent, w, loc)
	return w
}

// Background and border; a radius of 0 is square, a width of 0 no border.
@(private)
add_face :: proc(
	w: ^yg.Widget,
	bg, border: yg.Theme_Color,
	border_width, radius: f32,
	relief: f32 = yg.RELIEF_FLAT,
	fill := render.Relief_Fill.Vertical,
	loc := #caller_location,
) {
	rounded := radius > 0
	yg.widget_add_background(
		w,
		{
			color = bg,
			style = .Round if rounded else .Rect,
			corner_radius = radius,
			relief = relief,
			relief_fill = fill,
		},
		loc,
	)
	if border_width > 0 {
		yg.widget_add_border(
			w,
			{
				color = border,
				width = border_width,
				style = .Round if rounded else .Rect,
				corner_radius = radius,
			},
			loc,
		)
	}
}

// The label of the command `id`, followed by its shortcut in parentheses, in
// the temporary allocator.
command_tooltip_text :: proc(ui: ^yg.Ui, id: yg.Event_Id) -> string {
	r := commands.registry_of(ui)
	label := commands.label(r, id)
	shortcut := commands.shortcut_text(r, id, context.temp_allocator)
	if shortcut == "" {
		return label
	}
	return strings.concatenate(
		{label, " (", shortcut, ")"},
		context.temp_allocator,
	)
}

// The data of the view of `w` if it has these procs.
@(private)
view_data :: proc(w: ^yg.Widget, procs: ^yg.Widget_View_Procs) -> rawptr {
	if w == nil || w.view == nil || w.view.procs != procs {
		return nil
	}
	return w.view.data
}

// A view event of a composite, sent as by its root: ancestors do not rename
// it.
@(private)
emit :: proc(root: ^yg.Widget, id: yg.Event_Id, value: $T) {
	if id == 0 {
		return
	}
	yg.ui_send_event(
		root.ui,
		{
			data = yg.View_Data {
				id,
				root.handle,
				root.handle,
				yg.payload_make(value),
			},
		},
	)
}
