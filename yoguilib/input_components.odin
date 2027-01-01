package yoguilib

// Components of input, focus, press and state looks. The `widget_add_*`
// procs of the behaviour ones install the widget system which serves them,
// so that a program only links the systems it uses.

import "base:runtime"
import "core:slice"
import sdl "vendor:sdl3"

import "render"

// Cursor capture mode while a button pressed on the widget is held.
Cursor_Capture :: enum u8 {
	// Drag and release outside the window are not tracked.
	None,
	// Captures the mouse to the window while pressed.
	Capture,
	// Hides the cursor and enables relative mouse mode: drag events carry
	// unbounded `rel` deltas while the position stays at the press point, to
	// which the cursor is warped back on release. Implies `Capture`.
	Lock,
}

// Events sent for mouse and pinch actions on the widget; 0 is none.
Mouse_Event :: struct {
	mouse_down:     Event_Id,
	// To the widget which got `mouse_down`.
	mouse_up:       Event_Id,
	// After `mouse_up`, when the primary button is released over the widget
	// it was pressed on. A double click sends it twice, with `clicks` 1 and 2.
	click:          Event_Id,
	mouse_enter:    Event_Id,
	mouse_leave:    Event_Id,
	// Over the widget only, also while a button is held.
	mouse_move:     Event_Id,
	// While a button pressed on the widget is held, outside of it too.
	mouse_drag:     Event_Id,
	// Over the widget or a descendant; `rel` is the wheel delta.
	mouse_wheel:    Event_Id,
	// Routed like `mouse_wheel`; `pinch_scale` is the ratio since the
	// previous event and `rel` the motion of the fingers' centroid.
	pinch:          Event_Id,
	cursor_capture: Cursor_Capture,
}

// The payload of the `Mouse_Event` events.
Mouse_Event_Value :: struct {
	// Button index (1 = left), 0 for motion.
	button:      u8,
	// The pointer is inside the widget's hit area.
	inside:      bool,
	// Clicks in a row of a button event; 0 if not from a button.
	clicks:      u8,
	// Relative to the widget's top left corner.
	local:       render.Point,
	// Relative motion since the previous mouse event.
	rel:         render.Point,
	window:      render.Point,
	// Of a `pinch` event; 1 otherwise.
	pinch_scale: f32,
}

// Takes part in the focus loop. A widget is focusable when it has `Focus`,
// `skip` is false and it and its ancestors are visible, enabled and inside
// the focus scope.
Focus :: struct {
	// Kept in sync by the focus system; a widget marked before any focus
	// exists is focused by the first Tab in its scope.
	focused:       bool,
	// Focused by keyboard or API, so that the focus shows.
	focus_visible: bool,
	// Cannot be focused.
	skip:          bool,
	// Focusable by a press and the API, but not part of the Tab and F6
	// cycles and not restored as the last member of a group.
	no_tab_stop:   bool,
	// Starts a focus group: Tab cycles inside a group, F6 moves between
	// them. The root itself is a member unless `skip` is set.
	focus_root:    bool,
	// The last shown and enabled one in pre-order is the focus scope: nothing
	// outside of it can be focused.
	modal_root:    bool,
	// Of a group, see `ui_focus_group`. Borrowed.
	group_name:    string,
	// View events sent when the focus is gained and lost; 0 is none.
	focus_in:      Event_Id,
	focus_out:     Event_Id,
}

// Turns Enter and Space on the focused widget into a view event, sent when
// the key is released. Space works only after keyboard or API focus.
Keyboard_Event :: struct {
	activate: Event_Id,
}

Key_Event_Binding :: struct {
	chord:   Key_Chord,
	event:   Event_Id,
	// False: a repeated key is consumed without an event.
	repeats: bool,
}

// Turns keys into view events for a control.
Key_Events :: struct {
	// Owned by the widget.
	bindings:         []Key_Event_Binding,
	// For a key typing a character, without Ctrl, Alt or Gui, which no
	// binding matches; also when it repeats. The payload is the
	// `sdl.Keycode` of the code point typed in the current layout.
	typed:            Event_Id,
	// For any key down nothing above matches, whatever its modifiers; keys
	// which are only modifiers or locks are ignored, repeats are consumed
	// without an event. With `captures_focused` it also takes Tab and F6.
	any_key:          Event_Id,
	// Takes the keys before controllers while the focus is inside.
	captures_focused: bool,
	// Gets the keys while no other control claims them.
	works_unfocused:  bool,
	// Preferred over other unfocused controls.
	is_preferred:     bool,
	// Ignored, keys are not consumed.
	inactive:         bool,
	// Widget which sends the events; zero is the owner.
	target:           Widget_Handle,
}

// Whether a widget or a control inside it is pressed, for a pressed look.
// The input and key systems set the nearest one at or above the pressed
// widget and request a system update.
Press_State :: struct {
	by_mouse: bool,
	by_key:   bool,
}

press_state_is_pressed :: proc(s: Press_State) -> bool {
	return s.by_mouse || s.by_key
}

// Whether the pointer is over a widget or a control inside it. The input
// system sets the nearest one at or above the topmost input widget under the
// pointer.
Hover_State :: struct {
	is_hovered:  bool,
	// Set on every enter and cleared by the state look system, which so
	// notices an enter and leave within one loop step.
	was_entered: bool,
}

// When a `Press_Action` fires.
Press_Trigger :: enum u8 {
	Release,
	Press,
}

// Auto-repeat of a `.Press` action while it is held.
Press_Repeat :: struct {
	enabled:     bool,
	// Before the first repeat; 0 is 400.
	delay_ms:    u32,
	// Between repeats; 0 is 80.
	interval_ms: u32,
}

// How a `Press_Action` reaches its command; set by the `commands` package,
// which programs without commands do not link.
Press_Command :: struct {
	data:    rawptr,
	fire:    proc(data: rawptr, command: Event_Id, repeat: bool),
	version: proc(data: rawptr) -> u64,
	state:   proc(
		data: rawptr,
		command: Event_Id,
	) -> (
		enabled, checked, checkable: bool,
	),
}

// What a press of the widget does, by the primary button (needs
// `handle_input`) or by Enter or Space (needs `Focus`). Repeating pauses
// while the pointer is dragged off only if there is a `Press_State`.
Press_Action :: struct {
	// View event without a payload; 0 is none.
	event:        Event_Id,
	// Fired instead of `event`, see `commands.press_action_bind`.
	command:      Event_Id,
	binding:      Press_Command,
	trigger:      Press_Trigger,
	// Needs `.Press`.
	repeat:       Press_Repeat,
	// Enter presses the default button of the dialog instead of this focused
	// widget.
	yields_enter: bool,
	// Command state version the widget shows.
	seen:         u64,
}

// Colors a widget by its state with animated hover and press: disabled,
// pressed, hovered (not shown while checked), checked and focused.
Button_Style :: struct {
	normal, pressed, hovered: Widget_Colors,
	// While focus is visible; nil keeps `normal`.
	focused:                  Maybe(Widget_Colors),
	checked, disabled:        Widget_Colors,
	// `Background.relief` by state.
	relief, pressed_relief:   f32,
	checked_relief:           f32,
	disabled_relief:          f32,
	// Logic units the contents sink when pressed.
	sink_px:                  f32,
	// Seconds.
	press_in, press_out:      f32,
	hover_in, hover_out:      f32,
}

button_style_default :: proc() -> Button_Style {
	return {
		normal = {
			Color_Role.Control_Bg,
			Color_Role.Control_Border,
			Color_Role.Text,
		},
		pressed = {
			Color_Role.Control_Pressed_Bg,
			Color_Role.Control_Pressed_Border,
			Color_Role.Text,
		},
		hovered = {
			Color_Role.Control_Hover_Bg,
			Color_Role.Control_Hover_Border,
			Color_Role.Text,
		},
		checked = {
			Color_Role.Toggle_Bg,
			Color_Role.Toggle_Border,
			Color_Role.On_Accent,
		},
		disabled = {
			Color_Role.Control_Disabled_Bg,
			Color_Role.Control_Disabled_Border,
			Color_Role.Text_Disabled,
		},
		relief = RELIEF_RAISED,
		pressed_relief = RELIEF_SUNKEN,
		checked_relief = -0.7,
		disabled_relief = 0.3,
		sink_px = 2,
		press_in = 0.06,
		press_out = 0.15,
		hover_in = 0.28,
		hover_out = 0.28,
	}
}

State_Look :: struct {
	// Call `widget_set_rest_colors` to change `normal` on a live widget.
	style:           Button_Style,
	// Set by the owner; shown on the next update or layout pass.
	is_checked:      bool,
	// Written by the state look system: the state the colors are for.
	applied_off:     bool,
	applied_checked: bool,
	is_focused:      bool,
	is_pressed:      bool,
	is_hovered:      bool,
	// The hover must reach its peak before it may run back.
	pulse_pending:   bool,
	// 0..1.
	press_progress:  f32,
	hover_progress:  f32,
}

// A widget which can keep the input for itself, see `ui_enter_captured_mode`.
Viewport_Capture :: struct {
	// Input context pushed while captured; empty is "captured". Borrowed.
	context_name:     string,
	// A left press on the widget enters captured mode.
	capture_on_click: bool,
	// View events; 0 is none.
	capture_entered:  Event_Id,
	capture_left:     Event_Id,
}

widget_add_focus :: proc(
	w: ^Widget,
	value := Focus{},
	loc := #caller_location,
) -> ^Focus {
	ui_require_focus_system(w.ui, loc)
	return component_set(w, &w.focus, value, loc)
}

// Marks the button which Enter presses while its dialog is shown. It also
// needs a `Press_Action`.
widget_add_default_button :: proc(w: ^Widget, loc := #caller_location) {
	ui_require_key_activation_system(w.ui, loc)
	w.default_button = true
}

widget_add_keyboard_event :: proc(
	w: ^Widget,
	value: Keyboard_Event,
	loc := #caller_location,
) -> ^Keyboard_Event {
	ui_require_key_activation_system(w.ui, loc)
	return component_set(w, &w.keyboard_event, value, loc)
}

// The bindings are cloned.
widget_add_key_events :: proc(
	w: ^Widget,
	value: Key_Events,
	loc := #caller_location,
) -> ^Key_Events {
	ui_require_key_events_system(w.ui, loc)
	v := value
	v.bindings = slice.clone(value.bindings, w.ui.allocator, loc)
	if w.key_events != nil {
		delete(w.key_events.bindings, w.ui.allocator)
	}
	return component_set(w, &w.key_events, v, loc)
}

// `value.key` is an ASCII letter or digit; a zero `target` is the widget
// itself.
widget_add_access_key :: proc(
	w: ^Widget,
	value: Access_Key,
	loc := #caller_location,
) -> ^Access_Key {
	v := value
	if v.key != 0 {
		assert(is_access_key(rune(v.key)), "not a letter or digit", loc)
		if v.key >= 'A' && v.key <= 'Z' {
			v.key += 'a' - 'A'
		}
	}
	ui_require_access_key_system(w.ui, loc)
	return component_set(w, &w.access_key, v, loc)
}

widget_add_press_state :: proc(
	w: ^Widget,
	loc := #caller_location,
) -> ^Press_State {
	return component_set(w, &w.press_state, Press_State{}, loc)
}

widget_add_hover_state :: proc(
	w: ^Widget,
	loc := #caller_location,
) -> ^Hover_State {
	return component_set(w, &w.hover_state, Hover_State{}, loc)
}

// The widget takes pointer input.
widget_add_press_action :: proc(
	w: ^Widget,
	value: Press_Action,
	loc := #caller_location,
) -> ^Press_Action {
	ui_require_press_system(w.ui, loc)
	ui_require_key_activation_system(w.ui, loc)
	w.handle_input = true
	return component_set(w, &w.press_action, value, loc)
}

// A zero style is `button_style_default`. Add the background, border and
// text first: the resting colors are shown on them at once.
widget_add_state_look :: proc(
	w: ^Widget,
	style := Button_Style{},
	checked := false,
	loc := #caller_location,
) -> ^State_Look {
	ui_require_state_look_system(w.ui, loc)
	look := State_Look {
		style      = style,
		is_checked = checked,
	}
	if style == {} {
		look.style = button_style_default()
	}
	component_set(w, &w.state_look, look, loc)
	state_look_reset(w)
	return w.state_look
}

// The context name is borrowed.
widget_add_viewport_capture :: proc(
	w: ^Widget,
	value: Viewport_Capture,
	loc := #caller_location,
) -> ^Viewport_Capture {
	ui_require_viewport_capture(w.ui, loc)
	w.handle_input = true
	return component_set(w, &w.viewport_capture, value, loc)
}

// The cursor shapes of `ui_set_system_cursor`.
System_Cursor :: enum u8 {
	Default,
	Nwse_Resize,
}

ui_set_system_cursor :: proc(ui: ^Ui, cursor: System_Cursor) {
	if ui.cursor == cursor {
		return
	}
	ui.cursor = cursor
	if ui.window.handle == nil {
		return
	}
	shape: sdl.SystemCursor = .DEFAULT
	if cursor == .Nwse_Resize {
		shape = .NWSE_RESIZE
	}
	if ui.cursors[cursor] == nil {
		ui.cursors[cursor] = sdl.CreateSystemCursor(shape)
	}
	_ = sdl.SetCursor(ui.cursors[cursor])
}

@(private)
ui_destroy_cursors :: proc(ui: ^Ui) {
	for &cursor in ui.cursors {
		if cursor != nil {
			sdl.DestroyCursor(cursor)
			cursor = nil
		}
	}
	ui.cursor = .Default
}

// `w` and all its ancestors are shown.
widget_is_shown :: proc(w: ^Widget) -> bool {
	for p := w; p != nil; p = p.parent {
		if p.hidden {
			return false
		}
	}
	return w != nil
}

// Not released, shown and enabled.
widget_is_usable :: proc(w: ^Widget) -> bool {
	return(
		w != nil &&
		!w.releasing &&
		widget_is_enabled(w) &&
		widget_is_shown(w) \
	)
}

// The rect of `w` in the window, from the tree.
widget_window_rect :: proc(w: ^Widget) -> render.Rect {
	r := render.Rect{0, 0, w.rect.width, w.rect.height}
	for p := w; p != nil; p = p.parent {
		r.x += p.rect.x
		r.y += p.rect.y
	}
	return r
}

@(private)
component_set :: proc(
	w: ^Widget,
	slot: ^^$T,
	value: T,
	loc: runtime.Source_Code_Location,
) -> ^T {
	if slot^ == nil {
		slot^ = new(T, w.ui.allocator, loc)
	}
	slot^^ = value
	return slot^
}
