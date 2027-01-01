package yoguilib

// Keyboard shortcuts and their names.

import "core:strings"
import "core:unicode"
import "core:unicode/utf8"
import sdl "vendor:sdl3"

// A key and modifiers. It matches an event when its key code or its scancode
// equals the event's (a zero member is ignored) and its ctrl/alt/shift/gui
// groups (either side) equal `mods` exactly; lock keys are ignored.
Key_Chord :: struct {
	key:      sdl.Keycode,
	scancode: sdl.Scancode,
	mods:     sdl.Keymod,
}

key_chord_matches :: proc(c: Key_Chord, k: Key_Data) -> bool {
	key := c.key != 0 && c.key == k.key
	scan := c.scancode != .UNKNOWN && c.scancode == k.scancode
	return (key || scan) && mod_groups_equal(c.mods, k.mod)
}

// A key down which is not a repeat and matches `c`.
key_chord_matches_key_down :: proc(c: Key_Chord, ev: App_Event) -> bool {
	k, ok := ev.data.(Key_Data)
	return ok && k.down && !k.repeat && key_chord_matches(c, k)
}

key_chords_match_key_down :: proc(
	chords: []Key_Chord,
	ev: App_Event,
) -> bool {
	for c in chords {
		if key_chord_matches_key_down(c, ev) {
			return true
		}
	}
	return false
}

// For example "Shift+Left", "?" or "Ctrl+S": the modifiers in the order Ctrl,
// Alt, Shift, Gui, then the SDL name of the key code, or of the scancode when
// the key code has none.
key_chord_name :: proc(
	c: Key_Chord,
	allocator := context.allocator,
	loc := #caller_location,
) -> string {
	name: string
	if c.key != 0 {
		name = string(sdl.GetKeyName(c.key))
	}
	if len(name) == 0 && c.scancode != .UNKNOWN {
		name = string(sdl.GetScancodeName(c.scancode))
	}
	b := strings.builder_make(allocator, loc)
	mod_prefix_write(&b, c.mods)
	strings.write_string(&b, name)
	return strings.to_string(b)
}

// Parses a chord as `key_chord_name` formats it (case insensitive); false
// when SDL knows neither a key code nor a scancode by the name.
key_chord_from_name :: proc(name: string) -> (c: Key_Chord, ok: bool) {
	mods, key := chord_text_from_name(name)
	if len(key) == 0 {
		return
	}
	ckey := strings.clone_to_cstring(key, context.temp_allocator)
	// A single character is its own key code: SDL's lookup would turn "?"
	// into "/" and "+" into "=".
	r, size := utf8.decode_rune_in_string(key)
	code := sdl.Keycode(unicode.to_lower(r))
	if size != len(key) {
		code = sdl.GetKeyFromName(ckey)
	}
	c = {code, sdl.GetScancodeFromName(ckey), mods}
	if c.key == 0 && c.scancode == .UNKNOWN {
		return {}, false
	}
	return c, true
}

// The ctrl/shift/alt/gui groups of `a` and `b` are equal (either side; lock,
// mode and level5 bits are ignored).
mod_groups_equal :: proc(a, b: sdl.Keymod) -> bool {
	for group in MOD_NAMES {
		if (a & group.mods == {}) != (b & group.mods == {}) {
			return false
		}
	}
	return true
}

// The `Keymod` bit of a modifier key, by key code or else scancode; none for
// other keys. The modifiers of its own key event may lack this bit on key
// down and still have it on key up.
mod_bit_from_key :: proc(
	key: sdl.Keycode,
	scancode: sdl.Scancode,
) -> sdl.Keymod {
	switch key {
	case sdl.K_LCTRL:
		return sdl.KMOD_LCTRL
	case sdl.K_RCTRL:
		return sdl.KMOD_RCTRL
	case sdl.K_LSHIFT:
		return sdl.KMOD_LSHIFT
	case sdl.K_RSHIFT:
		return sdl.KMOD_RSHIFT
	case sdl.K_LALT:
		return sdl.KMOD_LALT
	case sdl.K_RALT:
		return sdl.KMOD_RALT
	case sdl.K_LGUI:
		return sdl.KMOD_LGUI
	case sdl.K_RGUI:
		return sdl.KMOD_RGUI
	}
	#partial switch scancode {
	case .LCTRL:
		return sdl.KMOD_LCTRL
	case .RCTRL:
		return sdl.KMOD_RCTRL
	case .LSHIFT:
		return sdl.KMOD_LSHIFT
	case .RSHIFT:
		return sdl.KMOD_RSHIFT
	case .LALT:
		return sdl.KMOD_LALT
	case .RALT:
		return sdl.KMOD_RALT
	case .LGUI:
		return sdl.KMOD_LGUI
	case .RGUI:
		return sdl.KMOD_RGUI
	}
	return {}
}

// Splits leading "Ctrl+", "Alt+", "Shift+" and "Gui+" off `name`, so that
// "Ctrl++" leaves the key "+".
chord_text_from_name :: proc(name: string) -> (mods: sdl.Keymod, key: string) {
	key = name
	for found := true; found; {
		found = false
		for m in MOD_NAMES {
			n := len(m.prefix)
			if len(key) > n && strings.equal_fold(key[:n], m.prefix) {
				mods |= m.mods
				key = key[n:]
				found = true
			}
		}
	}
	return
}

// Writes the "Ctrl+Shift+" style prefix of the modifier groups in `mods`.
mod_prefix_write :: proc(b: ^strings.Builder, mods: sdl.Keymod) {
	for m in MOD_NAMES {
		if mods & m.mods != {} {
			strings.write_string(b, m.prefix)
		}
	}
}

@(private = "file")
Mod_Name :: struct {
	mods:   sdl.Keymod,
	prefix: string,
}

@(private = "file", rodata)
MOD_NAMES := [4]Mod_Name {
	{sdl.KMOD_CTRL, "Ctrl+"},
	{sdl.KMOD_ALT, "Alt+"},
	{sdl.KMOD_SHIFT, "Shift+"},
	{sdl.KMOD_GUI, "Gui+"},
}
