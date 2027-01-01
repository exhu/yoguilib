package yoguilib

// Mouse button chords and their names.

import "core:strings"
import sdl "vendor:sdl3"

// SDL mouse button numbering.
Mouse_Button :: enum u8 {
	None,
	Left,
	Middle,
	Right,
	X1,
	X2,
}

// A mouse button with keyboard modifiers; `None` never matches.
Mouse_Chord :: struct {
	button: Mouse_Button,
	mods:   sdl.Keymod,
}

// The button is equal and the ctrl/alt/shift/gui groups of `current_mods`
// equal those of the chord exactly (lock keys ignored).
mouse_chord_matches :: proc(
	c: Mouse_Chord,
	button: u8,
	current_mods: sdl.Keymod,
) -> bool {
	return(
		c.button != .None &&
		u8(c.button) == button &&
		mod_groups_equal(c.mods, current_mods) \
	)
}

// "" for `None` and unknown values.
mouse_button_name :: proc(button: Mouse_Button) -> string {
	switch button {
	case .None:
		return ""
	case .Left:
		return "LMB"
	case .Middle:
		return "MMB"
	case .Right:
		return "RMB"
	case .X1:
		return "Mouse4"
	case .X2:
		return "Mouse5"
	}
	return ""
}

// Case insensitive; `None` when unknown.
mouse_button_from_name :: proc(name: string) -> Mouse_Button {
	if len(name) == 0 {
		return .None
	}
	for button in Mouse_Button {
		if strings.equal_fold(name, mouse_button_name(button)) {
			return button
		}
	}
	return .None
}

// For example "Ctrl+RMB"; "" without a button.
mouse_chord_name :: proc(
	c: Mouse_Chord,
	allocator := context.allocator,
	loc := #caller_location,
) -> string {
	name := mouse_button_name(c.button)
	if len(name) == 0 {
		return ""
	}
	b := strings.builder_make(allocator, loc)
	mod_prefix_write(&b, c.mods)
	strings.write_string(&b, name)
	return strings.to_string(b)
}

// Reverses `mouse_chord_name` (case insensitive).
mouse_chord_from_name :: proc(name: string) -> (c: Mouse_Chord, ok: bool) {
	mods, key := chord_text_from_name(name)
	button := mouse_button_from_name(key)
	if button == .None {
		return
	}
	return {button, mods}, true
}
