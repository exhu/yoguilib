package yoguilib

// The widget tree. The `Ui` owns the widgets; refer to one which may be
// released by its handle.

import hm "core:container/handle_map"

import "render"

// The zero value is no widget.
Widget_Handle :: distinct hm.Handle64

Widget_Slot :: struct {
	handle: Widget_Handle,
	widget: ^Widget,
}

// What changed, so that `widget_update` can invalidate as much as needed.
Widget_Update_Scope :: enum u8 {
	// A view was added or removed, or a subtree attached.
	Parent_View,
	// Intrinsic content: redraws, and lays out auto sized widgets.
	Content,
	// Redraws only.
	Visuals,
	// Geometry or visibility: lays out the widget and its ancestors.
	Layout,
	// Everything, the whole subtree.
	All,
}

Widget :: struct {
	handle:               Widget_Handle,
	// Not unique, to find it in the tree. Borrowed.
	name:                 string,
	ui:                   ^Ui,
	parent:               ^Widget,
	// Nearest ancestor which is a view.
	parent_view:          ^Widget,
	children:             [dynamic]^Widget,
	// Relative to the parent; written by layout.
	rect:                 render.Rect,
	// Moves the drawn contents without affecting layout or hit tests.
	content_offset:       render.Point,
	hidden:               bool,
	// A widget is enabled only if this is unset on it and all ancestors.
	input_disabled:       bool,
	// Takes part in pointer hit tests and blocks the widgets behind it.
	handle_input:         bool,
	// Draw text and custom content outside the content rect too.
	unclipped_contents:   bool,
	clip_children:        bool,
	is_view:              bool,
	// Components, see `widget_add_*`; nil when absent.
	size:                 ^Size,
	flex:                 ^Flex_Container,
	anchor:               ^Anchor,
	attach_id:            ^Attach_Id,
	attached_to:          ^Attached_To,
	background:           ^Background,
	border:               ^Border,
	text:                 ^Text_Label,
	text_edit:            ^Text_Edit,
	text_view:            ^Text_View,
	access_key:           ^Access_Key,
	icon:                 ^Icon,
	custom_draw:          ^Custom_Draw,
	mouse_event:          ^Mouse_Event,
	array:                ^Widget_Array,
	scroll:               ^Scrollable_Area,
	virt_list:            ^Virt_List,
	video:                ^Video_Surface,
	focus:                ^Focus,
	keyboard_event:       ^Keyboard_Event,
	key_events:           ^Key_Events,
	press_state:          ^Press_State,
	hover_state:          ^Hover_State,
	press_action:         ^Press_Action,
	state_look:           ^State_Look,
	viewport_capture:     ^Viewport_Capture,
	// Enter presses it, see `widget_add_default_button`.
	default_button:       bool,
	view:                 ^Widget_View,
	switcher:             ^Switcher,
	tooltip:              ^Tooltip,
	tooltip_layer:        ^Tooltip_Layer,
	debug_draw:           ^Debug_Draw,
	dirty:                bool,
	layout_dirty:         bool,
	// Set when it or a descendant is dirty.
	subtree_dirty:        bool,
	subtree_layout_dirty: bool,
	// Released; torn down once no callback is running.
	releasing:            bool,
}

widget_create :: proc(
	ui: ^Ui,
	name := "",
	loc := #caller_location,
) -> ^Widget {
	w := new(Widget, ui.allocator, loc)
	handle, err := hm.add(&ui.widgets, Widget_Slot{widget = w}, loc)
	assert(err == nil, "out of memory", loc)
	w.handle = handle
	w.name = name
	w.ui = ui
	w.children.allocator = ui.allocator
	w.subtree_dirty = true
	w.subtree_layout_dirty = true
	return w
}

// The widget of `handle`, or nil if it was released.
ui_widget :: proc(ui: ^Ui, handle: Widget_Handle) -> ^Widget {
	slot, ok := hm.get(&ui.widgets, handle)
	if !ok || slot.widget.releasing {
		return nil
	}
	return slot.widget
}

// Number of widgets not yet torn down.
ui_widget_count :: proc(ui: ^Ui) -> int {
	return int(hm.dynamic_len(ui.widgets))
}

// Moves `child` under `parent`.
widget_add_child :: proc(
	parent, child: ^Widget,
	loc := #caller_location,
) {
	assert(!parent.releasing, "adding a child to a released widget", loc)
	assert(child != nil && !child.releasing, "child is nil or released", loc)
	assert(child != parent, "widget cannot be its own child", loc)
	assert(!widget_is_child_of(parent, child), "child is an ancestor", loc)
	if child.parent == parent {
		return
	}
	if child.parent != nil {
		widget_detach(child)
	}
	child.parent = parent
	append(&parent.children, child, loc)
	widget_update_parent_views(child)
	widget_mark_layout(parent)
	widget_mark_tree(child)
}

widget_remove_child :: proc(parent, child: ^Widget) -> bool {
	if child == nil || child.parent != parent || child.releasing {
		return false
	}
	widget_detach(child)
	widget_update_parent_views(child)
	widget_mark_tree(child)
	return true
}

// True if `ancestor` is above `w`.
widget_is_child_of :: proc(w, ancestor: ^Widget) -> bool {
	for p := w.parent; p != nil; p = p.parent {
		if p == ancestor {
			return true
		}
	}
	return false
}

// Call after changing what a widget shows.
widget_update :: proc(w: ^Widget, scope: Widget_Update_Scope) {
	if w.releasing {
		return
	}
	switch scope {
	case .Parent_View:
		widget_update_parent_views(w)
	case .Visuals:
		widget_mark_dirty(w)
	case .Content:
		widget_mark_dirty(w)
		if widget_has_auto_sizing(w) {
			widget_mark_layout(w)
		}
	case .Layout:
		widget_mark_layout(w)
	case .All:
		widget_update_parent_views(w)
		widget_mark_layout(w)
		widget_mark_tree(w)
	}
}

// True if it or a visible descendant needs redrawing.
widget_is_tree_dirty :: proc(w: ^Widget) -> bool {
	if w.hidden || !w.subtree_dirty {
		return false
	}
	if w.dirty {
		return true
	}
	for child in w.children {
		if widget_is_tree_dirty(child) {
			return true
		}
	}
	return false
}

// True if it or a visible descendant needs layout.
widget_is_tree_layout_dirty :: proc(w: ^Widget) -> bool {
	if w.hidden || !w.subtree_layout_dirty {
		return false
	}
	if w.layout_dirty {
		return true
	}
	for child in w.children {
		if widget_is_tree_layout_dirty(child) {
			return true
		}
	}
	return false
}

widget_clear_dirty :: proc(w: ^Widget) {
	if w.hidden {
		return
	}
	w.dirty = false
	w.subtree_dirty = false
	for child in w.children {
		widget_clear_dirty(child)
	}
}

widget_clear_layout_dirty :: proc(w: ^Widget) {
	if w.hidden {
		return
	}
	w.layout_dirty = false
	w.subtree_layout_dirty = false
	for child in w.children {
		widget_clear_layout_dirty(child)
	}
}

// The first widget named `name` in the subtree.
widget_find :: proc(w: ^Widget, name: string) -> ^Widget {
	if w.name == name {
		return w
	}
	for child in w.children {
		if found := widget_find(child, name); found != nil {
			return found
		}
	}
	return nil
}

// False if it or an ancestor has its input disabled.
widget_is_enabled :: proc(w: ^Widget) -> bool {
	for p := w; p != nil; p = p.parent {
		if p.input_disabled {
			return false
		}
	}
	return true
}

// Releases the widget and its subtree. Its handle dies at once; the teardown,
// children first, happens when no callback is running.
ui_release_widget :: proc(ui: ^Ui, w: ^Widget) {
	if w == nil || w.releasing {
		return
	}
	ui_dispatch_begin(ui)
	defer ui_dispatch_end(ui)
	widget_mark_releasing(w)
	append(&ui.released, w)
}

// Tells controllers, systems and the model store, then frees. Run by the `Ui`
// when no callback is running.
widget_teardown :: proc(ui: ^Ui, w: ^Widget) {
	for len(w.children) > 0 {
		widget_teardown(ui, w.children[len(w.children) - 1])
	}
	for c in controllers_snapshot(ui) {
		if c.procs != nil && c.procs.on_widget_released != nil {
			c.procs.on_widget_released(c, w)
		}
	}
	systems := make([dynamic]^Widget_System, context.temp_allocator)
	append(&systems, ..ui.systems[:])
	for s in systems {
		if s.serial != 0 &&
		   s.procs != nil &&
		   s.procs.on_widget_released != nil {
			s.procs.on_widget_released(s, w)
		}
	}
	model_store_on_widget_released(&ui.models, w.handle)
	if ui.root == w.handle {
		ui.root = {}
	}
	if w.parent != nil {
		widget_detach(w)
	}
	// they refer to widgets by pointer
	clear(&ui.visible)
	clear(&ui.unclipped)
	when ODIN_DEBUG {
		update_checker_remove(&ui.checker, w.handle)
	}
	widget_destroy(ui, w)
}

// Frees one widget and its components without telling anybody.
widget_destroy :: proc(ui: ^Ui, w: ^Widget) {
	widget_destroy_components(w)
	hm.remove(&ui.widgets, w.handle)
	delete(w.children)
	free(w, ui.allocator)
}

@(private = "file")
widget_mark_releasing :: proc(w: ^Widget) {
	w.releasing = true
	for child in w.children {
		widget_mark_releasing(child)
	}
}

@(private = "file")
widget_detach :: proc(w: ^Widget) {
	parent := w.parent
	remove_value(&parent.children, w)
	w.parent = nil
	w.parent_view = nil
	widget_mark_layout(parent)
}

@(private = "file")
widget_mark_dirty :: proc(w: ^Widget) {
	w.dirty = true
	for p := w; p != nil && !p.subtree_dirty; p = p.parent {
		p.subtree_dirty = true
	}
}

// Marks it and its ancestors.
@(private = "file")
widget_mark_layout :: proc(w: ^Widget) {
	for p := w; p != nil; p = p.parent {
		p.layout_dirty = true
		p.dirty = true
		p.subtree_layout_dirty = true
		p.subtree_dirty = true
	}
}

// Marks it and its descendants.
@(private = "file")
widget_mark_tree :: proc(w: ^Widget) {
	w.dirty = true
	w.layout_dirty = true
	w.subtree_dirty = true
	w.subtree_layout_dirty = true
	for child in w.children {
		widget_mark_tree(child)
	}
}

@(private = "file")
widget_update_parent_views :: proc(w: ^Widget) {
	w.parent_view = nil
	for p := w.parent; p != nil; p = p.parent {
		if p.is_view {
			w.parent_view = p
			break
		}
	}
	for child in w.children {
		widget_update_parent_views(child)
	}
}
