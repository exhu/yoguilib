package yoguilib

// Turns keys into the view events of `Key_Events` components within the focus
// scope.
//
// - Before the controllers: from the focused widget upwards, the first
//   component with `captures_focused` and a matching key.
// - After the controllers: the same walk over the other components, then the
//   visible ones with `works_unfocused`: the topmost preferred one, else the
//   topmost one.
// - Bindings match first, then `typed`, then `any_key`.
// - Nothing happens while a viewport is captured.

import "core:unicode"
import sdl "vendor:sdl3"

Key_Events_System :: struct {
	using system: Widget_System,
}

ui_require_key_events_system :: proc(ui: ^Ui, loc := #caller_location) {
	if ui_find_system(ui, &KEY_EVENTS_PROCS) != nil {
		return
	}
	s := new(Key_Events_System, ui.allocator, loc)
	s.allocator = ui.allocator
	s.procs = &KEY_EVENTS_PROCS
	s.data = s
	s.priority = -60
	s.capture_priority = 1
	s.phases = {.Capture, .Event}
	ui_register_system(ui, s, loc)
}

// True if a usable component with `captures_focused` and `any_key` is at or
// above `focused` within `scope`: then Tab and F6 belong to it.
key_events_capture_any :: proc(focused, scope: ^Widget) -> bool {
	for w := focused; w != nil; w = w.parent {
		keys := w.key_events
		if keys != nil &&
		   keys.captures_focused &&
		   keys.any_key != 0 &&
		   key_events_target(w, scope) != nil {
			return true
		}
		if w == scope {
			break
		}
	}
	return false
}

// The widget which sends the events of the component of `owner`, or nil if
// it is not usable now.
@(private = "file")
key_events_target :: proc(owner, scope: ^Widget) -> ^Widget {
	keys := owner.key_events
	if keys.inactive || !widget_is_usable(owner) {
		return nil
	}
	target := owner
	if keys.target != {} {
		target = ui_widget(owner.ui, keys.target)
	}
	if !widget_is_usable(target) ||
	   (scope != nil &&
			   target != scope &&
			   !widget_is_child_of(target, scope)) {
		return nil
	}
	return target
}

@(private = "file")
Match :: struct {
	target:  ^Widget,
	event:   Event_Id,
	repeats: bool,
	// Payload of `typed`; 0 for none.
	typed:   sdl.Keycode,
}

// The code point `k` types, or 0.
@(private = "file")
typed_key :: proc(k: Key_Data) -> sdl.Keycode {
	if k.mod & (sdl.KMOD_CTRL | sdl.KMOD_ALT | sdl.KMOD_GUI) != {} {
		return 0
	}
	key := k.typed_key if k.typed_key != 0 else k.key
	// keys without a character have codes above the Unicode range
	if u32(key) > u32(unicode.MAX_RUNE) || !unicode.is_graphic(rune(key)) {
		return 0
	}
	return key
}

// Only a modifier or a lock. The scancode counts only without a key code, so
// that a Caps Lock key remapped to Esc is Esc.
is_modifier_key :: proc(k: Key_Data) -> bool {
	switch k.key {
	case sdl.K_LCTRL,
	     sdl.K_RCTRL,
	     sdl.K_LSHIFT,
	     sdl.K_RSHIFT,
	     sdl.K_LALT,
	     sdl.K_RALT,
	     sdl.K_LGUI,
	     sdl.K_RGUI,
	     sdl.K_LMETA,
	     sdl.K_RMETA,
	     sdl.K_LHYPER,
	     sdl.K_RHYPER,
	     sdl.K_MODE,
	     sdl.K_LEVEL5_SHIFT,
	     sdl.K_CAPSLOCK,
	     sdl.K_NUMLOCKCLEAR,
	     sdl.K_SCROLLLOCK:
		return true
	case 0:
	case:
		return false
	}
	#partial switch k.scancode {
	case .LCTRL,
	     .RCTRL,
	     .LSHIFT,
	     .RSHIFT,
	     .LALT,
	     .RALT,
	     .LGUI,
	     .RGUI,
	     .MODE,
	     .CAPSLOCK,
	     .NUMLOCKCLEAR,
	     .SCROLLLOCK:
		return true
	}
	return false
}

@(private = "file")
match_widget :: proc(owner: ^Widget, k: Key_Data, scope: ^Widget) -> Match {
	target := key_events_target(owner, scope)
	if target == nil {
		return {}
	}
	keys := owner.key_events
	for b in keys.bindings {
		if key_chord_matches(b.chord, k) {
			return {target, b.event, b.repeats, 0}
		}
	}
	if keys.typed != 0 {
		if key := typed_key(k); key != 0 {
			return {target, keys.typed, true, key}
		}
	}
	if keys.any_key != 0 && !is_modifier_key(k) {
		return {target, keys.any_key, false, 0}
	}
	return {}
}

@(private = "file")
find_focused :: proc(
	k: Key_Data,
	focused, scope: ^Widget,
	capture: bool,
) -> Match {
	for w := focused; w != nil; w = w.parent {
		if w.key_events != nil && w.key_events.captures_focused == capture {
			if m := match_widget(w, k, scope); m.target != nil {
				return m
			}
		}
		if w == scope {
			break
		}
	}
	return {}
}

@(private = "file")
find_unfocused :: proc(
	k: Key_Data,
	visible: []Visible_Widget,
	scope: ^Widget,
) -> Match {
	topmost: Match
	#reverse for v in visible {
		keys := v.widget.key_events
		if keys == nil || !keys.works_unfocused {
			continue
		}
		m := match_widget(v.widget, k, scope)
		if m.target == nil {
			continue
		}
		if keys.is_preferred {
			return m
		}
		if topmost.target == nil {
			topmost = m
		}
	}
	return topmost
}

@(private = "file")
handle_key :: proc(
	ev: App_Event,
	ctx: ^System_Context,
	capture: bool,
) -> (
	result: System_Event_Result,
) {
	k, ok := ev.data.(Key_Data)
	ui := ctx.ui
	if !ok || !k.down || ui_widget(ui, ui.captured) != nil {
		return
	}
	scope := focus_scope_root(ctx.root)
	if ctx.root != nil && scope == nil {
		return
	}
	m := find_focused(k, ui_focused_widget(ui), scope, capture)
	if m.target == nil && !capture {
		m = find_unfocused(k, ctx.visible, scope)
	}
	if m.target == nil {
		return
	}
	if !k.repeat || m.repeats {
		payload: Payload
		if m.typed != 0 {
			payload = payload_make(m.typed)
		}
		ui_pass_view_event(ui, m.target, m.event, payload)
	}
	result.consumed = true
	return
}

@(private = "file", rodata)
KEY_EVENTS_PROCS := Widget_System_Procs {
	handle_capture_event = proc(
		s: ^Widget_System,
		ev: App_Event,
		ctx: ^System_Context,
	) -> System_Event_Result {
		return handle_key(ev, ctx, true)
	},
	handle_event = proc(
		s: ^Widget_System,
		ev: App_Event,
		ctx: ^System_Context,
	) -> System_Event_Result {
		return handle_key(ev, ctx, false)
	},
	destroy = system_free,
}
