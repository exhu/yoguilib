package yoguilib

// Turns Enter, keypad Enter and Space (without Ctrl, Alt or Gui) into the
// `Keyboard_Event.activate` of the focused widget and presses its
// `Press_Action`, before controllers and command bindings.
//
// - The key press is consumed; the event is sent when the key is released
//   while the widget is still focused. Auto-repeat sends nothing.
// - Space works only after keyboard or API focus.
// - A newer activation key replaces one still held.
// - Enter presses the default button of the shown dialog instead, unless the
//   focused widget has a `Press_Action` without `yields_enter`.
// - An access key press ends like the one of the default button, but also
//   sends `activate`, which checkboxes use.

import sdl "vendor:sdl3"

@(private = "file")
Press_Kind :: enum u8 {
	Focused,
	Default_Button,
	Access_Key,
}

Key_Activation_System :: struct {
	using system: Widget_System,
	// Widget whose activation key is held.
	pressed:      Widget_Handle,
	kind:         u8,
	scancode:     sdl.Scancode,
	mark:         Widget_Handle,
}

ui_require_key_activation_system :: proc(
	ui: ^Ui,
	loc := #caller_location,
) -> ^Key_Activation_System {
	if s := ui_find_system(ui, &ACTIVATION_PROCS); s != nil {
		return (^Key_Activation_System)(s.data)
	}
	s := new(Key_Activation_System, ui.allocator, loc)
	s.allocator = ui.allocator
	s.procs = &ACTIVATION_PROCS
	s.data = s
	s.capture_priority = 2
	s.phases = {.Capture, .Pre_Layout}
	ui_register_system(ui, s, loc)
	return s
}

// Presses `w`, whether it can be focused or not, until `key` is released.
// Does nothing if it is not usable or has nothing to activate.
ui_press_by_key :: proc(ui: ^Ui, w: ^Widget, key: sdl.Scancode) {
	s := ui_require_key_activation_system(ui)
	if can_be_pressed(w) {
		start_press(s, w, .Access_Key, key)
	}
}

@(private = "file")
has_activate :: proc(w: ^Widget) -> bool {
	return w.keyboard_event != nil && w.keyboard_event.activate != 0
}

@(private = "file")
can_be_pressed :: proc(w: ^Widget) -> bool {
	return widget_is_usable(w) && (has_activate(w) || w.press_action != nil)
}

@(private = "file")
focused_target :: proc(ui: ^Ui) -> ^Widget {
	w := ui_focused_widget(ui)
	return w if w != nil && can_be_pressed(w) else nil
}

// The first usable default button in the subtree of `w`.
@(private = "file")
default_button_in :: proc(w: ^Widget) -> ^Widget {
	if w.releasing || w.hidden || w.input_disabled {
		return nil
	}
	if w.default_button && w.press_action != nil {
		return w
	}
	for child in w.children {
		if found := default_button_in(child); found != nil {
			return found
		}
	}
	return nil
}

// The usable default button of the active modal root, or nil.
ui_default_button :: proc(ui: ^Ui) -> ^Widget {
	scope := focus_scope_root(ui_root(ui))
	if scope == nil || scope.focus == nil || !scope.focus.modal_root {
		return nil
	}
	return default_button_in(scope)
}

is_enter_key :: proc(k: Key_Data) -> bool {
	return(
		k.key == sdl.K_RETURN ||
		k.scancode == .RETURN ||
		k.key == sdl.K_KP_ENTER ||
		k.scancode == .KP_ENTER \
	)
}

is_space_key :: proc(k: Key_Data) -> bool {
	return k.key == sdl.K_SPACE || k.scancode == .SPACE
}

// Enter, keypad Enter or Space without Ctrl, Alt or Gui.
is_activation_key :: proc(k: Key_Data) -> bool {
	if k.mod & (sdl.KMOD_CTRL | sdl.KMOD_ALT | sdl.KMOD_GUI) != {} {
		return false
	}
	return is_enter_key(k) || is_space_key(k)
}

// The widget which `k` activates, or nil.
@(private = "file")
target_of :: proc(ui: ^Ui, k: Key_Data) -> (^Widget, Press_Kind) {
	if !is_activation_key(k) || (is_space_key(k) && !ui.focus_visible) {
		return nil, .Focused
	}
	w := focused_target(ui)
	if is_space_key(k) ||
	   (w != nil && w.press_action != nil && !w.press_action.yields_enter) {
		return w, .Focused
	}
	if button := ui_default_button(ui); button != nil {
		return button, .Default_Button
	}
	return w, .Focused
}

@(private = "file")
start_press :: proc(
	s: ^Key_Activation_System,
	w: ^Widget,
	kind: Press_Kind,
	key: sdl.Scancode,
) {
	ui := s.ui
	if old := ui_widget(ui, s.pressed); old != nil && ui.press != nil {
		ui.press.end(ui, old, .Key, false)
	}
	s.pressed = w.handle
	s.kind = u8(kind)
	s.scancode = key
	press_mark_move(ui, &s.mark, press_state_owner(w), true)
	if ui.press != nil {
		ui.press.begin(ui, w, .Key)
	}
}

// True if releasing the key now activates the pressed widget.
@(private = "file")
can_activate :: proc(s: ^Key_Activation_System) -> bool {
	w := ui_widget(s.ui, s.pressed)
	if w == nil {
		return false
	}
	if Press_Kind(s.kind) == .Focused {
		return focused_target(s.ui) == w
	}
	return widget_is_usable(w)
}

@(private = "file", rodata)
ACTIVATION_PROCS := Widget_System_Procs {
	handle_capture_event = proc(
		sys: ^Widget_System,
		ev: App_Event,
		ctx: ^System_Context,
	) -> (
		result: System_Event_Result,
	) {
		s := (^Key_Activation_System)(sys.data)
		k, ok := ev.data.(Key_Data)
		if !ok {
			return
		}
		ui := ctx.ui
		if k.down {
			w, kind := target_of(ui, k)
			if w == nil {
				return
			}
			if !k.repeat {
				start_press(s, w, kind, k.scancode)
			}
			result.consumed = true
			return
		}
		// modifiers may have changed while held: match by scancode
		if s.pressed == {} || k.scancode != s.scancode {
			w, _ := target_of(ui, k)
			result.consumed = w != nil
			return
		}
		w := ui_widget(ui, s.pressed)
		activated := can_activate(s)
		kind := Press_Kind(s.kind)
		s.pressed = {}
		press_mark_move(ui, &s.mark, nil, true)
		if w != nil {
			if activated && kind != .Default_Button && has_activate(w) {
				ui_pass_view_event(ui, w, w.keyboard_event.activate)
			}
			if ui.press != nil {
				ui.press.end(ui, w, .Key, activated)
			}
		}
		result.consumed = true
		return
	},
	pre_layout = proc(sys: ^Widget_System, ctx: ^System_Context) {
		s := (^Key_Activation_System)(sys.data)
		if s.mark != {} && !can_activate(s) {
			press_mark_move(ctx.ui, &s.mark, nil, true)
		}
	},
	on_widget_released = proc(sys: ^Widget_System, w: ^Widget) {
		s := (^Key_Activation_System)(sys.data)
		if s.pressed == w.handle {
			s.pressed = {}
			press_mark_move(s.ui, &s.mark, nil, true)
		}
	},
	destroy = system_free,
}
