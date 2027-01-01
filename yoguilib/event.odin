package yoguilib

// Application events. Controllers decide which events they consume; the rest
// travels on to older controllers and widget systems.

import "base:intrinsics"
import "base:runtime"
import "core:strings"
import sdl "vendor:sdl3"

Window_Event_Kind :: enum u8 {
	Close,
	Resized,
	// Damaged or exposed.
	Exposed,
	Display_Scale_Changed,
	Mouse_Enter,
	Mouse_Leave,
	Enter_Fullscreen,
	Leave_Fullscreen,
	Focus_Lost,
	// Synthetic redraw trigger.
	Redraw,
}

Window_Data :: struct {
	kind:      Window_Event_Kind,
	// 0 means any window.
	window_id: u32,
	// Framebuffer pixels and display scale, set for the redraw kinds except
	// `Redraw`; 0 if unknown.
	width:     int,
	height:    int,
	scale:     f32,
}

Mouse_Motion_Data :: struct {
	window_id: u32,
	x, y:      f32,
	// Buttons held down.
	state:     sdl.MouseButtonFlags,
	xrel:      f32,
	yrel:      f32,
}

Mouse_Button_Data :: struct {
	window_id: u32,
	x, y:      f32,
	// 1 = left, 2 = middle, 3 = right, ... (see `Mouse_Button`).
	button:    u8,
	down:      bool,
	// 1 = single click, 2 = double click, ...
	clicks:    u8,
}

Mouse_Wheel_Data :: struct {
	window_id: u32,
	// Positive is right and up in the natural direction.
	x, y:      f32,
	// Pointer position at scroll time.
	mouse_x:   f32,
	mouse_y:   f32,
	direction: sdl.MouseWheelDirection,
	integer_x: i32,
	integer_y: i32,
}

Pinch_Data :: struct {
	window_id:    u32,
	// Scale ratio since the previous pinch event; > 1 zooms in.
	scale:        f32,
	// Centroid of the fingers, with `has_position`.
	x, y:         f32,
	// False for touchpad pinches, which are reported without a position.
	has_position: bool,
	// Centroid motion since the previous pinch event.
	dx, dy:       f32,
}

Key_Data :: struct {
	window_id: u32,
	// Layout dependent key code without the modifiers applied. In a non-Latin
	// layout SDL reports the Latin letter of the key.
	key:       sdl.Keycode,
	scancode:  sdl.Scancode,
	mod:       sdl.Keymod,
	down:      bool,
	repeat:    bool,
	// Key code in the actual layout, non-Latin ones too, with `mod` applied:
	// the code point of the character for a printable key. 0 in an event not
	// made from an SDL one.
	typed_key: sdl.Keycode,
}

// IME composition in progress.
Text_Editing_Data :: struct {
	window_id: u32,
	text:      string,
	start:     int,
	length:    int,
}

Text_Input_Data :: struct {
	window_id: u32,
	text:      string,
}

Gamepad_Device_Data :: struct {
	gamepad_id: u32,
	added:      bool,
}

Gamepad_Button_Data :: struct {
	gamepad_id: u32,
	button:     sdl.GamepadButton,
	down:       bool,
}

Gamepad_Axis_Data :: struct {
	gamepad_id: u32,
	axis:       sdl.GamepadAxis,
	value:      i16,
	// -1..1
	normalized: f32,
}

Quit_Data :: struct {}

PAYLOAD_SIZE :: 40

// Typed inline storage of user and view events. Data behind pointers in it is
// not copied: give the event a `destroy` proc if it owns some.
Payload :: struct {
	// Nil when empty.
	type: typeid,
	data: [PAYLOAD_SIZE / 8]u64,
}

User_Data :: struct {
	id:      Event_Id,
	payload: Payload,
}

View_Data :: struct {
	id:          Event_Id,
	// Originating widget and its nearest view ancestor; may be zero, and may
	// have been released since the event was sent.
	widget:      Widget_Handle,
	view_widget: Widget_Handle,
	payload:     Payload,
}

// An event for one widget system: routed straight to it, controllers never
// see it.
System_Data :: struct {
	target: ^Widget_System,
	// Registration of the target; set by `system_post_event`.
	serial: u32,
	widget: Widget_Handle,
	code:   u32,
}

Event_Data :: union {
	Window_Data,
	Mouse_Motion_Data,
	Mouse_Button_Data,
	Mouse_Wheel_Data,
	Pinch_Data,
	Key_Data,
	Text_Editing_Data,
	Text_Input_Data,
	Gamepad_Device_Data,
	Gamepad_Button_Data,
	Gamepad_Axis_Data,
	Quit_Data,
	User_Data,
	View_Data,
	System_Data,
}

// Frees what an event owns; must be callable from any thread.
Event_Destroy_Proc :: #type proc(ev: ^App_Event)

// Whoever holds an event calls `event_destroy` on it exactly once; sending it
// passes that duty on. Handlers only borrow it: copy strings to keep them.
App_Event :: struct {
	data:      Event_Data,
	// Dropped when an equal event is already queued.
	no_repeat: bool,
	// Nil when the event owns nothing.
	destroy:   Event_Destroy_Proc,
	// For `destroy`.
	allocator: runtime.Allocator,
}

event_destroy :: proc(ev: ^App_Event) {
	if ev.destroy != nil {
		ev.destroy(ev)
		ev.destroy = nil
	}
}

// Same kind and content; strings are compared by content, payloads bitwise.
event_equals :: proc(a, b: App_Event) -> bool {
	return a.data == b.data
}

// A text input event owning a copy of `text`.
event_text_input :: proc(
	window_id: u32,
	text: string,
	allocator := context.allocator,
	loc := #caller_location,
) -> App_Event {
	copied := strings.clone(text, allocator, loc)
	return {
		data = Text_Input_Data{window_id, copied},
		destroy = event_destroy_text,
		allocator = allocator,
	}
}

// A text editing event owning a copy of `text`.
event_text_editing :: proc(
	window_id: u32,
	text: string,
	start, length: int,
	allocator := context.allocator,
	loc := #caller_location,
) -> App_Event {
	copied := strings.clone(text, allocator, loc)
	return {
		data = Text_Editing_Data{window_id, copied, start, length},
		destroy = event_destroy_text,
		allocator = allocator,
	}
}

@(private = "file")
event_destroy_text :: proc(ev: ^App_Event) {
	#partial switch v in ev.data {
	case Text_Input_Data:
		delete(v.text, ev.allocator)
	case Text_Editing_Data:
		delete(v.text, ev.allocator)
	}
}

event_is_window :: proc(ev: App_Event) -> bool {
	_, ok := ev.data.(Window_Data)
	return ok
}

// Window events after which everything must be drawn again.
event_is_window_redraw :: proc(ev: App_Event) -> bool {
	w, ok := ev.data.(Window_Data)
	if !ok {
		return false
	}
	#partial switch w.kind {
	case .Close, .Mouse_Enter, .Mouse_Leave, .Focus_Lost:
		return false
	}
	return true
}

event_is_keyboard :: proc(ev: App_Event) -> bool {
	#partial switch _ in ev.data {
	case Key_Data, Text_Editing_Data, Text_Input_Data:
		return true
	}
	return false
}

event_is_mouse :: proc(ev: App_Event) -> bool {
	#partial switch _ in ev.data {
	case Mouse_Motion_Data,
	     Mouse_Button_Data,
	     Mouse_Wheel_Data,
	     Pinch_Data:
		return true
	}
	return false
}

event_is_gamepad :: proc(ev: App_Event) -> bool {
	#partial switch _ in ev.data {
	case Gamepad_Device_Data, Gamepad_Button_Data, Gamepad_Axis_Data:
		return true
	}
	return false
}

// Window close and application quit requests.
event_is_quit :: proc(ev: App_Event) -> bool {
	#partial switch v in ev.data {
	case Quit_Data:
		return true
	case Window_Data:
		return v.kind == .Close
	}
	return false
}

payload_make :: proc(
	value: $T,
) -> (
	p: Payload,
) where size_of(T) <= PAYLOAD_SIZE,
	align_of(T) <= align_of(u64) {
	payload_set(&p, value)
	return
}

payload_set :: proc(
	p: ^Payload,
	value: $T,
) where size_of(T) <= PAYLOAD_SIZE,
	align_of(T) <= align_of(u64) {
	v := value
	// all bytes are cleared, so that equal payloads compare equal
	p^ = {
		type = typeid_of(T),
	}
	intrinsics.mem_copy_non_overlapping(&p.data, &v, size_of(T))
}

// The stored value; false when empty or holding another type.
payload_get :: proc(p: Payload, $T: typeid) -> (value: T, ok: bool) {
	if p.type != typeid_of(T) {
		return
	}
	data := p.data
	intrinsics.mem_copy_non_overlapping(&value, &data, size_of(T))
	return value, true
}

payload_is_empty :: proc(p: Payload) -> bool {
	return p.type == nil
}
