package commands

// Fires the commands of bound inputs, after every widget local key system
// and before the controllers.
//
// - A press fires when the command is enabled and its context active.
//   Auto-repeat fires only with `Binding.repeat`, else it is consumed. A
//   binding which cannot fire does not consume the input.
// - Release bindings: the press is remembered; letting go fires whatever the
//   modifiers, even if the command was disabled meanwhile. Focus loss and a
//   context becoming inactive release too, so that a hold cannot stick.

import sdl "vendor:sdl3"

import yg ".."

@(private)
Pad :: struct {
	id:     u32,
	button: sdl.GamepadButton,
}

// What identifies a held input until it is let go.
@(private)
Held_Input :: union {
	sdl.Scancode,
	yg.Mouse_Button,
	Pad,
}

@(private)
Held :: struct {
	input:        Held_Input,
	command:      yg.Event_Id,
	context_name: string,
}

@(private = "file")
Pressed_Mouse :: struct {
	button: u8,
	mods:   sdl.Keymod,
}

// An input going down or up, to match bindings with.
@(private = "file")
Input :: union {
	yg.Key_Data,
	Pressed_Mouse,
	sdl.GamepadButton,
}

@(private = "file")
trigger_matches :: proc(t: Trigger, input: Input) -> bool {
	switch v in input {
	case yg.Key_Data:
		c, ok := t.(yg.Key_Chord)
		return ok && yg.key_chord_matches(c, v)
	case Pressed_Mouse:
		c, ok := t.(yg.Mouse_Chord)
		return ok && yg.mouse_chord_matches(c, v.button, v.mods)
	case sdl.GamepadButton:
		b, ok := t.(sdl.GamepadButton)
		return ok && b == v
	}
	return false
}

@(private = "file")
find_binding :: proc(
	r: ^Registry,
	input: Input,
	release: bool,
	active: []string,
) -> ^Binding {
	for name in active {
		for &e in r.entries {
			for &b in e.bindings {
				if b.context_name == name &&
				   b.release == release &&
				   trigger_matches(b.trigger, input) {
					return &b
				}
			}
		}
	}
	return nil
}

@(private = "file")
fire_release :: proc(r: ^Registry, h: Held) {
	source: Source
	switch _ in h.input {
	case sdl.Scancode:
		source = .Key
	case yg.Mouse_Button:
		source = .Mouse
	case Pad:
		source = .Gamepad
	}
	fire(r, h.command, {phase = .Release, source = source})
}

@(private = "file")
release_inactive :: proc(r: ^Registry) {
	if len(r.held) == 0 {
		return
	}
	buf: [yg.MAX_INPUT_CONTEXTS + 1]string
	active := yg.input_contexts_active(&r.ui.input_contexts, &buf)
	for i := 0; i < len(r.held); {
		h := r.held[i]
		found := false
		for name in active {
			found |= name == h.context_name
		}
		if found {
			i += 1
			continue
		}
		ordered_remove(&r.held, i)
		fire_release(r, h)
	}
}

// True if the press was consumed.
@(private = "file")
press :: proc(
	r: ^Registry,
	input: Input,
	held: Held_Input,
	source: Source,
	repeat: bool,
) -> bool {
	release_inactive(r)
	buf: [yg.MAX_INPUT_CONTEXTS + 1]string
	active := yg.input_contexts_active(&r.ui.input_contexts, &buf)
	down := find_binding(r, input, false, active)
	up := find_binding(r, input, true, active)
	down_ok := down != nil && get_enabled(r, down.command)
	up_ok := up != nil && get_enabled(r, up.command)
	if !down_ok && !up_ok {
		return false
	}
	if up_ok && !repeat {
		entry := Held{held, up.command, up.context_name}
		found := false
		for &h in r.held {
			if h.input == held {
				h = entry
				found = true
			}
		}
		if !found {
			append(&r.held, entry)
		}
	}
	if down_ok && (!repeat || down.repeat) {
		fire(r, down.command, {.Press, repeat, source})
	}
	return true
}

// True if the release was consumed.
@(private = "file")
let_go :: proc(r: ^Registry, held: Held_Input) -> bool {
	release_inactive(r)
	for h, i in r.held {
		if h.input == held {
			ordered_remove(&r.held, i)
			fire_release(r, h)
			return true
		}
	}
	return false
}

@(private)
KEY_PROCS := yg.Widget_System_Procs {
	handle_capture_event = proc(
		s: ^yg.Widget_System,
		ev: yg.App_Event,
		ctx: ^yg.System_Context,
	) -> (
		result: yg.System_Event_Result,
	) {
		r := (^Registry)(s.data)
		#partial switch v in ev.data {
		case yg.Key_Data:
			bit := yg.mod_bit_from_key(v.key, v.scancode)
			if v.down {
				r.mods = v.mod | bit
				result.consumed = press(r, v, v.scancode, .Key, v.repeat)
			} else {
				r.mods = v.mod - bit
				result.consumed = let_go(r, v.scancode)
			}
		case yg.Mouse_Button_Data:
			button := yg.Mouse_Button(v.button)
			if v.down {
				result.consumed = press(
					r,
					Pressed_Mouse{v.button, r.mods},
					button,
					.Mouse,
					false,
				)
			} else {
				result.consumed = let_go(r, button)
			}
		case yg.Gamepad_Button_Data:
			pad := Pad{v.gamepad_id, v.button}
			if v.down {
				result.consumed = press(r, v.button, pad, .Gamepad, false)
			} else {
				result.consumed = let_go(r, pad)
			}
		case yg.Gamepad_Device_Data:
			if v.added {
				return
			}
			for i := 0; i < len(r.held); {
				h := r.held[i]
				if p, ok := h.input.(Pad); ok && p.id == v.gamepad_id {
					ordered_remove(&r.held, i)
					fire_release(r, h)
				} else {
					i += 1
				}
			}
		case yg.Window_Data:
			if v.kind == .Focus_Lost {
				r.mods = {}
				for h in r.held {
					fire_release(r, h)
				}
				clear(&r.held)
			}
		}
		return
	},
	on_models_changed = proc(
		s: ^yg.Widget_System,
		ctx: ^yg.System_Context,
	) -> bool {
		release_inactive((^Registry)(s.data))
		return false
	},
	destroy = proc(s: ^yg.Widget_System) {
		r := (^Registry)(s.data)
		for e in r.entries {
			delete(e.label, r.allocator)
			delete(e.defaults)
			delete(e.bindings)
		}
		for c in r.contexts {
			delete(c, r.allocator)
		}
		delete(r.entries)
		delete(r.contexts)
		delete(r.held)
		yg.system_free(s)
	},
}
