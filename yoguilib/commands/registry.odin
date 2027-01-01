// Named commands, their key, mouse and gamepad bindings, labels and state.
// A command is a view event with a `Command_Payload`, so a controller handles
// each action in one branch whatever triggered it. Programs which do not
// import this package link none of it. Main thread only.
package commands

import "base:runtime"
import "core:strings"
import sdl "vendor:sdl3"

import yg ".."

// Whether a command fires when its input goes down or comes back up.
Phase :: enum u8 {
	Press,
	Release,
}

Source :: enum u8 {
	Key,
	Mouse,
	Gamepad,
	Button,
	Menu,
	Api,
}

// The payload of every command event.
Command_Payload :: struct {
	phase:  Phase,
	// An auto-repeat of a held key.
	repeat: bool,
	source: Source,
}

// A field of a command set, see `register_set`.
Command :: yg.View_Event(Command_Payload)

// Data of one command of a set.
Info :: struct {
	// Name of the field of the set.
	field:     string,
	// For tooltips and help.
	label:     string,
	checkable: bool,
}

Trigger :: union {
	yg.Key_Chord,
	yg.Mouse_Chord,
	sdl.GamepadButton,
}

Binding :: struct {
	trigger:      Trigger,
	command:      yg.Event_Id,
	// Input context; empty is `yg.MAIN_INPUT_CONTEXT`.
	context_name: string,
	// Also fire on key auto-repeat.
	repeat:       bool,
	// Fire on release instead of press.
	release:      bool,
}

Rebind_Result :: struct {
	// The active bindings changed.
	applied:   bool,
	// Command whose binding was removed or swapped, or 0.
	displaced: yg.Event_Id,
}

// Commits when an enabled or checked state changes (see `yg.Model_Reader`).
State_Model :: struct {
	using model: yg.Model,
}

// Commits when the active bindings change.
Bindings_Model :: struct {
	using model: yg.Model,
}

@(private)
Entry :: struct {
	id:        yg.Event_Id,
	label:     string,
	checkable: bool,
	checked:   bool,
	disabled:  bool,
	defaults:  [dynamic]Binding,
	bindings:  [dynamic]Binding,
}

// The registry of a `Ui`, see `registry_of`. A command may have several
// bindings; an input is bound once per context and phase.
Registry :: struct {
	using system: yg.Widget_System,
	state:        State_Model,
	changes:      Bindings_Model,
	entries:      [dynamic]Entry,
	// Owned copies of the context names.
	contexts:     [dynamic]string,
	// Inputs held for their release binding.
	held:         [dynamic]Held,
	// Modifiers of the last key event, for mouse chords.
	mods:         sdl.Keymod,
}

// The registry of `ui`, created on the first call and freed with it.
registry_of :: proc(ui: ^yg.Ui, loc := #caller_location) -> ^Registry {
	if s := yg.ui_find_system(ui, &KEY_PROCS); s != nil {
		return (^Registry)(s.data)
	}
	r := new(Registry, ui.allocator, loc)
	r.allocator = ui.allocator
	r.entries.allocator = ui.allocator
	r.contexts.allocator = ui.allocator
	r.held.allocator = ui.allocator
	r.procs = &KEY_PROCS
	r.data = r
	// after every widget local key system
	r.capture_priority = 100
	r.phases = {.Capture}
	yg.model_register_system(
		&ui.models,
		&r.state,
		yg.model_destroy_none,
		loc = loc,
	)
	yg.model_register_system(
		&ui.models,
		&r.changes,
		yg.model_destroy_none,
		loc = loc,
	)
	yg.ui_register_system(ui, r, loc)
	// releases held bindings of contexts which became inactive
	slot := yg.model_find_system(&ui.models, typeid_of(yg.Input_State_Model))
	yg.model_watch_system(&ui.models, slot, r)
	return r
}

@(private)
entry_of :: proc(r: ^Registry, id: yg.Event_Id) -> ^Entry {
	for &e in r.entries {
		if e.id == id {
			return &e
		}
	}
	return nil
}

@(private)
require_entry :: proc(
	r: ^Registry,
	id: yg.Event_Id,
	loc: runtime.Source_Code_Location,
) -> ^Entry {
	e := entry_of(r, id)
	assert(e != nil, "command is not registered", loc)
	return e
}

is_registered :: proc(r: ^Registry, id: yg.Event_Id) -> bool {
	return entry_of(r, id) != nil
}

// Registers the event `id` as a command; again only replaces the label and
// `checkable`.
add_command :: proc(
	r: ^Registry,
	id: yg.Event_Id,
	label: string,
	checkable := false,
	loc := #caller_location,
) {
	assert(
		yg.event_is_registered(&r.ui.events, id),
		"command id is not a registered event",
		loc,
	)
	e := entry_of(r, id)
	if e == nil {
		append(&r.entries, Entry{id = id}, loc)
		e = &r.entries[len(r.entries) - 1]
		e.defaults.allocator = r.allocator
		e.bindings.allocator = r.allocator
	}
	delete(e.label, r.allocator)
	e.label = strings.clone(label, r.allocator, loc)
	e.checkable = checkable
}

// Registers every `Command` field of `set` under `prefix.field` with the
// label of its `Info`; each field needs one.
register_set :: proc(
	r: ^Registry,
	set: ^$S,
	prefix: string,
	infos: []Info,
	loc := #caller_location,
) {
	yg.event_set_register(r.ui, set, prefix, loc)
	register_infos(r, set, type_info_of(S), infos, loc)
}

@(private)
register_infos :: proc(
	r: ^Registry,
	set: rawptr,
	type: ^runtime.Type_Info,
	infos: []Info,
	loc: runtime.Source_Code_Location,
) {
	base := runtime.type_info_base(type)
	// `ok` form: a failing assertion would link the type printer
	fields, is_struct := base.variant.(^runtime.Type_Info_Struct)
	assert(is_struct, "a command set is a struct", loc)
	count := 0
	for i in 0 ..< int(fields.field_count) {
		for info in infos {
			if info.field == fields.names[i] {
				id := (^yg.Event_Id)(uintptr(set) + fields.offsets[i])^
				add_command(r, id, info.label, info.checkable, loc)
				count += 1
				break
			}
		}
	}
	assert(
		count == int(fields.field_count) && count == len(infos),
		"command set fields and infos do not match",
		loc,
	)
}

get_enabled :: proc(
	r: ^Registry,
	id: yg.Event_Id,
	loc := #caller_location,
) -> bool {
	return !require_entry(r, id, loc).disabled
}

// Commands start enabled.
set_enabled :: proc(
	r: ^Registry,
	id: yg.Event_Id,
	value: bool,
	loc := #caller_location,
) {
	e := require_entry(r, id, loc)
	if e.disabled != value {
		return
	}
	yg.model_edit(&r.state)
	e.disabled = !value
	yg.model_commit(&r.state)
}

get_checked :: proc(
	r: ^Registry,
	id: yg.Event_Id,
	loc := #caller_location,
) -> bool {
	return require_entry(r, id, loc).checked
}

set_checked :: proc(
	r: ^Registry,
	id: yg.Event_Id,
	value: bool,
	loc := #caller_location,
) {
	e := require_entry(r, id, loc)
	assert(e.checkable, "command is not checkable", loc)
	if e.checked == value {
		return
	}
	yg.model_edit(&r.state)
	e.checked = value
	yg.model_commit(&r.state)
}

is_checkable :: proc(
	r: ^Registry,
	id: yg.Event_Id,
	loc := #caller_location,
) -> bool {
	return require_entry(r, id, loc).checkable
}

label :: proc(
	r: ^Registry,
	id: yg.Event_Id,
	loc := #caller_location,
) -> string {
	return require_entry(r, id, loc).label
}

// The active bindings in binding order; valid until the next change.
bindings :: proc(
	r: ^Registry,
	id: yg.Event_Id,
	loc := #caller_location,
) -> []Binding {
	return require_entry(r, id, loc).bindings[:]
}

default_bindings :: proc(
	r: ^Registry,
	id: yg.Event_Id,
	loc := #caller_location,
) -> []Binding {
	return require_entry(r, id, loc).defaults[:]
}

has_custom_bindings :: proc(
	r: ^Registry,
	id: yg.Event_Id,
	loc := #caller_location,
) -> bool {
	e := require_entry(r, id, loc)
	return !bindings_equal(e.bindings[:], e.defaults[:])
}

trigger_is_valid :: proc(t: Trigger) -> bool {
	switch v in t {
	case yg.Key_Chord:
		return v.key != 0 || v.scancode != .UNKNOWN
	case yg.Mouse_Chord:
		return v.button != .None
	case sdl.GamepadButton:
		return v != .INVALID
	}
	return false
}

trigger_same :: proc(a, b: Trigger) -> bool {
	switch v in a {
	case yg.Key_Chord:
		o, ok := b.(yg.Key_Chord)
		return(
			ok &&
			v.key == o.key &&
			v.scancode == o.scancode &&
			yg.mod_groups_equal(v.mods, o.mods) \
		)
	case yg.Mouse_Chord:
		o, ok := b.(yg.Mouse_Chord)
		return(
			ok &&
			v.button == o.button &&
			yg.mod_groups_equal(v.mods, o.mods) \
		)
	case sdl.GamepadButton:
		o, ok := b.(sdl.GamepadButton)
		return ok && v == o
	}
	return b == nil
}

// For example "Ctrl+S", "RMB" or "Pad A".
trigger_name :: proc(
	t: Trigger,
	allocator := context.allocator,
	loc := #caller_location,
) -> string {
	switch v in t {
	case yg.Key_Chord:
		return yg.key_chord_name(v, allocator, loc)
	case yg.Mouse_Chord:
		return yg.mouse_chord_name(v, allocator, loc)
	case sdl.GamepadButton:
		return strings.clone(yg.gamepad_button_name(v), allocator, loc)
	}
	return ""
}

// The names of the bound inputs joined with " / ", each once.
shortcut_text :: proc(
	r: ^Registry,
	id: yg.Event_Id,
	allocator := context.allocator,
	loc := #caller_location,
) -> string {
	list := require_entry(r, id, loc).bindings
	names := make([dynamic]string, context.temp_allocator)
	outer: for b in list {
		name := trigger_name(b.trigger, context.temp_allocator)
		if name == "" {
			continue
		}
		for other in names {
			if other == name {
				continue outer
			}
		}
		append(&names, name)
	}
	return strings.join(names[:], " / ", allocator, loc)
}

// Queues the command as a view event; does not check `enabled`.
fire :: proc(
	r: ^Registry,
	id: yg.Event_Id,
	payload: Command_Payload,
	loc := #caller_location,
) {
	require_entry(r, id, loc)
	yg.ui_send_event(
		r.ui,
		{data = yg.View_Data{id = id, payload = yg.payload_make(payload)}},
	)
}

// Makes the press action of `w` fire the command `id`; the widget mirrors its
// enabled state, and the checked state of a checkable one.
press_action_bind :: proc(
	r: ^Registry,
	w: ^yg.Widget,
	id: yg.Event_Id,
	loc := #caller_location,
) {
	require_entry(r, id, loc)
	a := w.press_action
	assert(a != nil, "widget has no press action", loc)
	assert(a.event == 0, "a press action has a command or an event", loc)
	a.command = id
	a.seen = max(u64)
	a.binding = {
		data = r,
		fire = proc(data: rawptr, command: yg.Event_Id, repeat: bool) {
			fire((^Registry)(data), command, {.Press, repeat, .Button})
		},
		version = proc(data: rawptr) -> u64 {
			return yg.model_version(&(^Registry)(data).state)
		},
		state = proc(
			data: rawptr,
			command: yg.Event_Id,
		) -> (
			enabled, checked, checkable: bool,
		) {
			e := entry_of((^Registry)(data), command)
			return !e.disabled, e.checked, e.checkable
		},
	}
	system := yg.ui_require_press_system(w.ui)
	slot := yg.model_find_system(&w.ui.models, typeid_of(State_Model))
	yg.model_watch_system(&w.ui.models, slot, system)
	yg.widget_update(w, .Visuals)
}
