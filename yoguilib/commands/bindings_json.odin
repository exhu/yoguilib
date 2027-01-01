package commands

// Command bindings as JSON: default bindings, and the user overrides of them,
// in one format:
//
//	{"version": 2, "bindings": {
//	  "app.play": ["Space", {"mouse": "Ctrl+RMB"}, {"gamepad": "Pad A"}],
//	  "app.step": [{"key": "Left", "repeat": true}],
//	  "app.shuttle": [{"key": "L", "hold": true}]
//	}}
//
// A string is short for `{"key": name}`. An entry may also set `context`,
// `release` and `hold` (bind press and release). A command listed in an
// override file has exactly the listed bindings; `[]` unbinds it. Malformed
// input is reported, never asserted.

import "core:encoding/json"
import "core:strings"
import sdl "vendor:sdl3"

import yg ".."

@(private = "file")
JSON_VERSION :: 2

Import_Result :: struct {
	// Commands whose bindings were applied.
	applied: int,
	// Skipped entries and commands, or 1 for an unusable document.
	skipped: int,
	// A message for each skip.
	errors:  [dynamic]string,
}

// The commands with custom bindings; unbound ones are `[]`.
export_overrides :: proc(
	r: ^Registry,
	allocator := context.allocator,
	loc := #caller_location,
) -> string {
	b := strings.builder_make(allocator, loc)
	strings.write_string(&b, "{\n\t\"version\": ")
	strings.write_int(&b, JSON_VERSION)
	strings.write_string(&b, ",\n\t\"bindings\": {")
	first := true
	for e in r.entries {
		if !has_custom_bindings(r, e.id) {
			continue
		}
		strings.write_string(&b, "\n\t\t" if first else ",\n\t\t")
		first = false
		strings.write_quoted_string(&b, yg.event_name(&r.ui.events, e.id))
		strings.write_string(&b, ": [")
		for bound, i in e.bindings {
			strings.write_string(&b, "\n\t\t\t" if i == 0 else ",\n\t\t\t")
			write_binding(&b, bound)
		}
		strings.write_string(&b, "]" if len(e.bindings) == 0 else "\n\t\t]")
	}
	strings.write_string(&b, "\n\t}\n}\n")
	return strings.to_string(b)
}

@(private = "file")
write_binding :: proc(b: ^strings.Builder, bound: Binding) {
	strings.write_string(b, "{\"context\": ")
	strings.write_quoted_string(b, bound.context_name)
	switch _ in bound.trigger {
	case yg.Key_Chord:
		strings.write_string(b, ", \"key\": ")
	case yg.Mouse_Chord:
		strings.write_string(b, ", \"mouse\": ")
	case sdl.GamepadButton:
		strings.write_string(b, ", \"gamepad\": ")
	}
	name := trigger_name(bound.trigger, context.temp_allocator)
	strings.write_quoted_string(b, name)
	strings.write_string(b, ", \"repeat\": ")
	strings.write_string(b, "true" if bound.repeat else "false")
	strings.write_string(b, ", \"release\": ")
	strings.write_string(b, "true" if bound.release else "false")
	strings.write_string(b, ", \"hold\": false}")
}

// Adds the bindings of `data` as defaults with `bind`: the commands must be
// registered and no input bound twice.
bind_defaults :: proc(
	r: ^Registry,
	data: string,
	allocator := context.temp_allocator,
	loc := #caller_location,
) -> (
	result: Import_Result,
) {
	result.errors.allocator = allocator
	commands := read_bindings(data, &result)
	for name in sorted_keys(commands) {
		id, list := command_entries(r, name, commands[name], &result)
		if id == 0 {
			continue
		}
		for elem in list {
			parsed, n := parse_entry(elem, id, {})
			if n == 0 {
				skip(&result, name, "invalid entry or unknown input")
			}
			for b in parsed[:n] {
				bind(r, b, loc)
			}
		}
		result.applied += 1
	}
	return
}

// Replaces the bindings of each command listed in `data`. An omitted context,
// `repeat` or `hold` is that of the command's defaults. An input given to a
// command is taken from any other; of two listed commands claiming one input
// the first by name keeps it. `changes` commits once if anything applied.
import_overrides :: proc(
	r: ^Registry,
	data: string,
	allocator := context.temp_allocator,
	loc := #caller_location,
) -> (
	result: Import_Result,
) {
	result.errors.allocator = allocator
	commands := read_bindings(data, &result)
	claimed := make([dynamic]Binding, context.temp_allocator)
	for name in sorted_keys(commands) {
		id, list := command_entries(r, name, commands[name], &result)
		if id == 0 {
			continue
		}
		traits := default_traits(r, id)
		accepted := make([dynamic]Binding, context.temp_allocator)
		for elem in list {
			parsed, n := parse_entry(elem, id, traits)
			if n == 0 {
				skip(&result, name, "invalid entry or unknown input")
				continue
			}
			taken := false
			for b in parsed[:n] {
				context_name := normalize_context(r, b.context_name)
				taken |=
					find_trigger(
						claimed[:],
						b.trigger,
						context_name,
						b.release,
					) >=
					0
			}
			if taken {
				skip(&result, name, "input is given to another command")
				continue
			}
			append(&accepted, ..parsed[:n])
		}
		if len(list) == 0 || len(accepted) > 0 {
			added := sanitize(r, id, accepted[:], "", loc)
			for b in added {
				remove_conflicts(r, b)
			}
			set_list(&entry_of(r, id).bindings, added)
			append(&claimed, ..added)
			result.applied += 1
		}
	}
	if result.applied > 0 {
		notify_changed(r)
	}
	return
}

@(private = "file")
skip :: proc(result: ^Import_Result, command, reason: string) {
	result.skipped += 1
	append(
		&result.errors,
		strings.concatenate(
			{command, ": ", reason} if command != "" else {reason},
			result.errors.allocator,
		),
	)
}

// The `bindings` object of the document; empty if it is unusable.
@(private = "file")
read_bindings :: proc(data: string, result: ^Import_Result) -> json.Object {
	root, err := json.parse_string(data, .JSON, true, context.temp_allocator)
	if err != .None {
		skip(result, "", "malformed JSON")
		return nil
	}
	object, ok := root.(json.Object)
	if !ok {
		skip(result, "", "the root must be an object")
		return nil
	}
	if version, found := object["version"]; found {
		if v, is_int := version.(json.Integer); !is_int || v != JSON_VERSION {
			skip(result, "", "unsupported version")
			return nil
		}
	}
	commands, has := object["bindings"].(json.Object)
	if !has {
		skip(result, "", "missing or invalid 'bindings'")
	}
	return commands
}

@(private = "file")
sorted_keys :: proc(object: json.Object) -> []string {
	keys := make([dynamic]string, context.temp_allocator)
	for name in object {
		append(&keys, name)
		// an insertion sort: `slice.sort` costs much code
		for i := len(keys) - 1; i > 0 && keys[i] < keys[i - 1]; i -= 1 {
			keys[i], keys[i - 1] = keys[i - 1], keys[i]
		}
	}
	return keys[:]
}

@(private = "file")
command_entries :: proc(
	r: ^Registry,
	name: string,
	value: json.Value,
	result: ^Import_Result,
) -> (
	yg.Event_Id,
	json.Array,
) {
	id := yg.event_find(&r.ui.events, name)
	list, ok := value.(json.Array)
	if id == 0 || !is_registered(r, id) || !ok {
		skip(result, name, "unknown command or not an array")
		return 0, nil
	}
	return id, list
}

// Values of the fields an entry leaves out.
@(private = "file")
Traits :: struct {
	context_name: string,
	repeat, hold: bool,
}

@(private = "file")
default_traits :: proc(r: ^Registry, id: yg.Event_Id) -> (t: Traits) {
	down, up := false, false
	list := default_bindings(r, id)
	if len(list) > 0 {
		t.context_name = list[0].context_name
	}
	for b in list {
		t.repeat |= b.repeat
		down |= !b.release
		up |= b.release
	}
	t.hold = down && up
	return
}

// One binding, or the press and release pair of a held input; 0 when invalid.
@(private = "file")
parse_entry :: proc(
	elem: json.Value,
	id: yg.Event_Id,
	traits: Traits,
) -> (
	out: [2]Binding,
	count: int,
) {
	key, mouse, gamepad, context_name: string
	inputs := 0
	release, has_release := false, false
	repeat := traits.repeat
	hold, has_hold := false, false
	#partial switch v in elem {
	case json.String:
		key = v
		inputs = 1
	case json.Object:
		for field, value in v {
			text, is_text := value.(json.String)
			flag, is_flag := value.(json.Boolean)
			switch field {
			case "key":
				key = text
				inputs += 1
			case "mouse":
				mouse = text
				inputs += 1
			case "gamepad":
				gamepad = text
				inputs += 1
			case "context":
				context_name = text
			case "repeat":
				repeat = flag
			case "release":
				release, has_release = flag, true
			case "hold":
				hold, has_hold = flag, true
			case:
				return
			}
			switch field {
			case "repeat", "release", "hold":
				if !is_flag {
					return
				}
			case:
				if !is_text {
					return
				}
			}
		}
	}
	if inputs != 1 || (hold && release) {
		return
	}
	b := Binding {
		command      = id,
		context_name = context_name,
		release      = release,
	}
	if context_name == "" {
		b.context_name = traits.context_name
	}
	if key != "" {
		chord, ok := yg.key_chord_from_name(key)
		if !ok {
			return
		}
		b.trigger = chord
		b.repeat = repeat
	} else if mouse != "" {
		chord, ok := yg.mouse_chord_from_name(mouse)
		if !ok {
			return
		}
		b.trigger = chord
	} else {
		button := yg.gamepad_button_from_name(gamepad)
		if button == .INVALID {
			return
		}
		b.trigger = button
	}
	if !has_hold {
		hold = !has_release && traits.hold
	}
	out[0] = b
	if !hold {
		return out, 1
	}
	out[1] = b
	out[1].release = true
	out[1].repeat = false
	return out, 2
}
