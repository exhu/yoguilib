package yoguilib

// Widget components: plain structs whose zero value is the default. The
// `widget_add_*` procs allocate one with the `Ui` allocator (or overwrite the
// existing one); `widget_destroy` frees it. After changing a component of a
// live widget call `widget_update`.

import "base:runtime"
import "core:math"
import "core:slice"
import "core:strings"

import "render"

Sizing_Mode :: enum u8 {
	// Measured from the content or the children.
	Auto,
	// `value` logic units.
	Fixed,
	// Shares the free space of the flex container with weight `value`.
	Fraction,
}

Dimension :: struct {
	value: f32,
	mode:  Sizing_Mode,
}

Insets :: struct {
	top, right, bottom, left: f32,
}

insets_all :: proc(v: f32) -> Insets {
	return {v, v, v, v}
}

insets_vh :: proc(vertical, horizontal: f32) -> Insets {
	return {vertical, horizontal, vertical, horizontal}
}

// The sizing style of a widget.
Size :: struct {
	width, height:         Dimension,
	min_width, min_height: f32,
	// Nil is unconstrained.
	max_width, max_height: Maybe(f32),
	// Shrinks the content area; the border width adds to it.
	padding:               Insets,
	// Clearance from siblings, applied by the parent flex container.
	margin:                Insets,
}

size_fixed :: proc(width, height: f32) -> Size {
	return {width = {width, .Fixed}, height = {height, .Fixed}}
}

// A non-positive weight means `.Auto`.
size_fraction :: proc(width, height: f32) -> (s: Size) {
	if width > 0 {
		s.width = {width, .Fraction}
	}
	if height > 0 {
		s.height = {height, .Fraction}
	}
	return
}

size_max_width :: proc(s: Size) -> f32 {
	return s.max_width.? or_else math.inf_f32(1)
}

size_max_height :: proc(s: Size) -> f32 {
	return s.max_height.? or_else math.inf_f32(1)
}

Flex_Direction :: enum u8 {
	Row,
	Column,
}

Justify_Content :: enum u8 {
	Start,
	End,
	Center,
	Space_Between,
}

Align_Items :: enum u8 {
	Stretch,
	Start,
	End,
	Center,
}

// Lays out the children of a widget. Without it there is no automatic layout.
Flex_Container :: struct {
	direction: Flex_Direction,
	// Between children on the main axis.
	gap:       f32,
	justify:   Justify_Content,
	align:     Align_Items,
	// Children which do not fit the main axis go to further lines.
	wrap:      bool,
	// Between wrapped lines; nil takes `gap`.
	cross_gap: Maybe(f32),
}

flex_cross_gap :: proc(f: Flex_Container) -> f32 {
	return f.cross_gap.? or_else f.gap
}

// Offsets from the parent content edges. Out of flow: a parent flex container
// ignores the widget.
Anchor :: struct {
	left, top, right, bottom: Maybe(f32),
}

// Names a widget as a target of `Attached_To`.
Attach_Id :: struct {
	name: string,
}

// Places the widget over the widget with the `Attach_Id` named `target`. Out
// of flow. While no target is shown the widget is neither painted nor hit.
Attached_To :: struct {
	target:         string,
	// Point of this widget, (0, 0) top left to (1, 1); nil is the center.
	pivot:          Maybe(render.Point),
	// Point of the target the pivot is put on; nil is the center.
	target_point:   Maybe(render.Point),
	keep_in_parent: bool,
	// The last layout found the target.
	is_resolved:    bool,
}

Open_Side :: enum u8 {
	None,
	Top,
	Right,
	Bottom,
	Left,
}

Background_Style :: enum u8 {
	Rect,
	Round,
	None,
}

Background :: struct {
	// Nil is transparent.
	color:         Theme_Color,
	style:         Background_Style,
	// Nil is `DEFAULT_BACKGROUND_RADIUS`.
	corner_radius: Maybe(f32),
	open_side:     Open_Side,
	// From -1 (sunken) to 1 (raised), see `Control_Look`.
	relief:        f32,
	relief_fill:   render.Relief_Fill,
	shadow:        Box_Shadow,
}

Border_Style :: enum u8 {
	Rect,
	Dashed,
	Round,
	Round_Dashed,
	None,
}

// Drawn inside the widget rect; its width shrinks the content area.
Border :: struct {
	// Nil is `Color_Role.Text`.
	color:         Theme_Color,
	style:         Border_Style,
	// Nil fields take the `DEFAULT_BORDER_*` values.
	width:         Maybe(f32),
	dash_len:      Maybe(f32),
	gap:           Maybe(f32),
	corner_radius: Maybe(f32),
	open_side:     Open_Side,
}

border_width :: proc(b: Border) -> f32 {
	return b.width.? or_else DEFAULT_BORDER_WIDTH
}

// Change the strings of an attached label with `widget_set_caption`,
// `widget_set_font` and `widget_set_size_captions`: the widget owns them.
Text_Label :: struct {
	caption:       string,
	// Registered font name; empty is the default font.
	font:          string,
	// Points; 0 is the default size.
	font_size:     f32,
	// Nil is `Color_Role.Text`.
	color:         Theme_Color,
	multiline:     bool,
	// Overflowing text is cut instead of ending with an ellipsis.
	no_ellipsis:   bool,
	alignment:     Text_Alignment,
	// An auto width fits the widest of these too.
	size_captions: []string,
	layout_cache:  Text_Layout_Cache `json:"-"`,
	size_cache:    Text_Size_Cache `json:"-"`,
}

// What an access key does with its target.
Access_Key_Action :: enum u8 {
	// Focuses it (if possible) and presses it as Enter does.
	Activate,
	// Only focuses it, e.g. for the label of a text field.
	Focus,
}

// The Alt+key shortcut of a control, see `widget_add_access_key`. Put
// it on the widget whose `Text_Label` shows the key: while Alt is held, the
// letter is underlined there.
Access_Key :: struct {
	// Lower case ASCII letter or digit; 0 is none.
	key:    u8,
	// The key works now and Alt is held. Written by the access key system.
	shown:  bool,
	action: Access_Key_Action,
	// The control; zero is the owner.
	target: Widget_Handle,
}

// A monochrome glyph as SVG path data in a square box.
Vector_Icon :: struct {
	// Areas filled, and lines stroked, with the icon color; may be empty.
	fill, stroke: string,
	// Side of the box the data is written in; 0 is 24.
	view_box:     f32,
}

// Shows an icon centered in the content rect, in the color of the text label,
// which it replaces. Does not affect auto size.
Icon :: struct {
	// Set with `widget_set_icon`. The strings are borrowed.
	icon:        Vector_Icon,
	style:       Icon_Style,
	fill_path:   render.Path2d `json:"-"`,
	stroke_path: render.Path2d `json:"-"`,
}

// Custom content painter, run after the text inside the content clip. The
// canvas is translated to the content rect origin and restored afterwards;
// direct renderer calls stay in window coordinates.
Custom_Draw :: struct {
	procedure: proc(r: ^render.Renderer, w: ^Widget, data: rawptr),
	data:      rawptr,
}

// Creates child widgets for a number of items.
Widget_Array_Provider :: struct {
	add_widget:       proc(data: rawptr, parent: ^Widget),
	update_widget_at: proc(data: rawptr, w: ^Widget, index: int),
	data:             rawptr,
}

Widget_Array :: struct {
	provider:      Widget_Array_Provider,
	items_count:   int,
	model_changed: bool,
}

widget_add_size :: proc(
	w: ^Widget,
	value: Size,
	loc := #caller_location,
) -> ^Size {
	return component_set(w, &w.size, value, loc)
}

widget_add_flex :: proc(
	w: ^Widget,
	value: Flex_Container,
	loc := #caller_location,
) -> ^Flex_Container {
	return component_set(w, &w.flex, value, loc)
}

widget_add_anchor :: proc(
	w: ^Widget,
	value: Anchor,
	loc := #caller_location,
) -> ^Anchor {
	return component_set(w, &w.anchor, value, loc)
}

// The name is borrowed.
widget_add_attach_id :: proc(
	w: ^Widget,
	value: Attach_Id,
	loc := #caller_location,
) -> ^Attach_Id {
	return component_set(w, &w.attach_id, value, loc)
}

// The target name is borrowed.
widget_add_attached_to :: proc(
	w: ^Widget,
	value: Attached_To,
	loc := #caller_location,
) -> ^Attached_To {
	ui_require_attach_system(w.ui, loc)
	return component_set(w, &w.attached_to, value, loc)
}

widget_add_background :: proc(
	w: ^Widget,
	value: Background,
	loc := #caller_location,
) -> ^Background {
	return component_set(w, &w.background, value, loc)
}

widget_add_border :: proc(
	w: ^Widget,
	value: Border,
	loc := #caller_location,
) -> ^Border {
	return component_set(w, &w.border, value, loc)
}

// The strings of `value` are cloned; its caches are ignored.
widget_add_text :: proc(
	w: ^Widget,
	value: Text_Label,
	loc := #caller_location,
) -> ^Text_Label {
	v := value
	v.layout_cache = {}
	v.size_cache = {}
	allocator := w.ui.allocator
	v.caption = strings.clone(value.caption, allocator, loc)
	v.font = strings.clone(value.font, allocator, loc)
	v.size_captions = captions_clone(value.size_captions, allocator, loc)
	if w.text != nil {
		text_label_delete(w.text, allocator)
	}
	return component_set(w, &w.text, v, loc)
}

widget_add_icon :: proc(
	w: ^Widget,
	icon: Vector_Icon,
	style := Icon_Style{},
	loc := #caller_location,
) -> ^Icon {
	if w.icon == nil {
		w.icon = new(Icon, w.ui.allocator, loc)
		render.path_init(&w.icon.fill_path, w.ui.allocator, loc)
		render.path_init(&w.icon.stroke_path, w.ui.allocator, loc)
	}
	w.icon.style = style
	widget_set_icon(w, icon, loc)
	return w.icon
}

widget_add_custom_draw :: proc(
	w: ^Widget,
	value: Custom_Draw,
	loc := #caller_location,
) -> ^Custom_Draw {
	return component_set(w, &w.custom_draw, value, loc)
}

widget_add_mouse_event :: proc(
	w: ^Widget,
	value: Mouse_Event,
	loc := #caller_location,
) -> ^Mouse_Event {
	w.handle_input = true
	return component_set(w, &w.mouse_event, value, loc)
}

widget_add_array :: proc(
	w: ^Widget,
	value: Widget_Array,
	loc := #caller_location,
) -> ^Widget_Array {
	ui_require_data_system(w.ui, loc)
	return component_set(w, &w.array, value, loc)
}

// The setters clone, and return whether the value changed. They need the
// component and do not mark the widget.
widget_set_caption :: proc(
	w: ^Widget,
	caption: string,
	loc := #caller_location,
) -> bool {
	assert(w.text != nil, "widget has no text label", loc)
	return string_set(&w.text.caption, caption, w.ui.allocator, loc)
}

widget_set_font :: proc(
	w: ^Widget,
	font: string,
	loc := #caller_location,
) -> bool {
	assert(w.text != nil, "widget has no text label", loc)
	return string_set(&w.text.font, font, w.ui.allocator, loc)
}

widget_set_size_captions :: proc(
	w: ^Widget,
	captions: []string,
	loc := #caller_location,
) -> bool {
	assert(w.text != nil, "widget has no text label", loc)
	if slice.equal(w.text.size_captions, captions) {
		return false
	}
	copied := captions_clone(captions, w.ui.allocator, loc)
	captions_delete(w.text.size_captions, w.ui.allocator)
	w.text.size_captions = copied
	return true
}

// Parses the paths of `icon`, which must be valid path data.
widget_set_icon :: proc(
	w: ^Widget,
	icon: Vector_Icon,
	loc := #caller_location,
) -> bool {
	assert(w.icon != nil, "widget has no icon", loc)
	assert(icon.view_box >= 0, "view_box must be >= 0", loc)
	c := w.icon
	if c.icon == icon {
		return false
	}
	c.icon = icon
	render.path_clear(&c.fill_path)
	render.path_clear(&c.stroke_path)
	fill := render.path_add_svg(&c.fill_path, icon.fill, loc)
	stroke := render.path_add_svg(&c.stroke_path, icon.stroke, loc)
	assert(fill == .None && stroke == .None, "invalid icon path data", loc)
	return true
}

// Frees the components; part of `widget_destroy`.
widget_destroy_components :: proc(w: ^Widget) {
	allocator := w.ui.allocator
	free(w.size, allocator)
	free(w.flex, allocator)
	free(w.anchor, allocator)
	free(w.attach_id, allocator)
	free(w.attached_to, allocator)
	free(w.background, allocator)
	free(w.border, allocator)
	if w.text != nil {
		text_label_delete(w.text, allocator)
		free(w.text, allocator)
	}
	if w.text_edit != nil {
		w.text_edit.ops.destroy(w)
	}
	if w.text_view != nil {
		w.text_view.ops.destroy(w)
	}
	free(w.access_key, allocator)
	if w.icon != nil {
		render.path_destroy(&w.icon.fill_path)
		render.path_destroy(&w.icon.stroke_path)
		free(w.icon, allocator)
	}
	free(w.custom_draw, allocator)
	free(w.mouse_event, allocator)
	free(w.array, allocator)
	free(w.scroll, allocator)
	if w.virt_list != nil {
		w.virt_list.ops.destroy(w)
	}
	if w.video != nil {
		w.video.ops.destroy(w)
	}
	free(w.debug_draw, allocator)
	free(w.focus, allocator)
	free(w.keyboard_event, allocator)
	if w.key_events != nil {
		delete(w.key_events.bindings, allocator)
		free(w.key_events, allocator)
	}
	free(w.press_state, allocator)
	free(w.hover_state, allocator)
	free(w.press_action, allocator)
	free(w.state_look, allocator)
	free(w.viewport_capture, allocator)
	free(w.switcher, allocator)
	if w.tooltip != nil {
		delete(w.tooltip.text, allocator)
		free(w.tooltip, allocator)
	}
	free(w.tooltip_layer, allocator)
	widget_view_destroy(w)
}

@(private = "file")
string_set :: proc(
	field: ^string,
	value: string,
	allocator: runtime.Allocator,
	loc: runtime.Source_Code_Location,
) -> bool {
	if field^ == value {
		return false
	}
	// cloned first: `value` may be part of the old string
	copied := strings.clone(value, allocator, loc)
	delete(field^, allocator)
	field^ = copied
	return true
}

@(private = "file")
captions_clone :: proc(
	captions: []string,
	allocator: runtime.Allocator,
	loc: runtime.Source_Code_Location,
) -> []string {
	if len(captions) == 0 {
		return nil
	}
	out := make([]string, len(captions), allocator, loc)
	for caption, i in captions {
		out[i] = strings.clone(caption, allocator, loc)
	}
	return out
}

@(private = "file")
captions_delete :: proc(captions: []string, allocator: runtime.Allocator) {
	for caption in captions {
		delete(caption, allocator)
	}
	delete(captions, allocator)
}

@(private = "file")
text_label_delete :: proc(t: ^Text_Label, allocator: runtime.Allocator) {
	delete(t.caption, allocator)
	delete(t.font, allocator)
	captions_delete(t.size_captions, allocator)
	text_layout_cache_destroy(&t.layout_cache)
}
