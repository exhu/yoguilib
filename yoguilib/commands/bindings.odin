package commands

// Changing the bindings of commands.

import "base:runtime"
import "core:strings"

import yg ".."

@(private)
normalize_context :: proc(r: ^Registry, name: string) -> string {
	if name == "" {
		return yg.MAIN_INPUT_CONTEXT
	}
	for c in r.contexts {
		if c == name {
			return c
		}
	}
	copied := strings.clone(name, r.allocator)
	append(&r.contexts, copied)
	return copied
}

// The index of the binding of the input in the context and phase, or -1.
@(private)
find_trigger :: proc(
	list: []Binding,
	trigger: Trigger,
	context_name: string,
	release: bool,
) -> int {
	for b, i in list {
		if b.context_name == context_name &&
		   b.release == release &&
		   trigger_same(b.trigger, trigger) {
			return i
		}
	}
	return -1
}

@(private)
bindings_equal :: proc(a, b: []Binding) -> bool {
	if len(a) != len(b) {
		return false
	}
	for x, i in a {
		y := b[i]
		if x.command != y.command ||
		   x.context_name != y.context_name ||
		   x.repeat != y.repeat ||
		   x.release != y.release ||
		   !trigger_same(x.trigger, y.trigger) {
			return false
		}
	}
	return true
}

@(private)
notify_changed :: proc(r: ^Registry) {
	yg.model_edit(&r.changes)
	yg.model_commit(&r.changes)
}

@(private)
set_list :: proc(list: ^[dynamic]Binding, from: []Binding) {
	clear(list)
	append(list, ..from)
}

// Adds a default binding of a registered command. The input must not be bound
// yet in the context and phase.
bind :: proc(r: ^Registry, b: Binding, loc := #caller_location) {
	e := require_entry(r, b.command, loc)
	assert(trigger_is_valid(b.trigger), "invalid input trigger", loc)
	n := b
	n.context_name = normalize_context(r, b.context_name)
	for &other in r.entries {
		assert(
			find_trigger(
				other.bindings[:],
				n.trigger,
				n.context_name,
				n.release,
			) <
			0,
			"input is already bound in this context",
			loc,
		)
	}
	append(&e.defaults, n, loc)
	append(&e.bindings, n, loc)
	notify_changed(r)
}

// Takes the inputs of `b` from other commands. A command which loses a held
// input loses its release binding too.
@(private)
remove_conflicts :: proc(r: ^Registry, b: Binding) -> (removed: bool) {
	for &other in r.entries {
		if other.id == b.command {
			continue
		}
		i := find_trigger(
			other.bindings[:],
			b.trigger,
			b.context_name,
			b.release,
		)
		if i < 0 {
			continue
		}
		ordered_remove(&other.bindings, i)
		removed = true
		if b.release {
			continue
		}
		up := find_trigger(other.bindings[:], b.trigger, b.context_name, true)
		if up >= 0 {
			ordered_remove(&other.bindings, up)
		}
	}
	return
}

// Rebinds the command in the context and phase of `b` to its input. Another
// command using it either takes the previous input (with `swap`, if there is
// one) or loses it.
rebind :: proc(
	r: ^Registry,
	b: Binding,
	swap := false,
	loc := #caller_location,
) -> (
	result: Rebind_Result,
) {
	target := require_entry(r, b.command, loc)
	assert(trigger_is_valid(b.trigger), "invalid input trigger", loc)
	n := b
	n.context_name = normalize_context(r, b.context_name)
	same := find_trigger(
		target.bindings[:],
		n.trigger,
		n.context_name,
		n.release,
	)
	if same >= 0 {
		if target.bindings[same].repeat == n.repeat {
			return
		}
		target.bindings[same].repeat = n.repeat
		notify_changed(r)
		return {applied = true}
	}
	own := -1
	for x, i in target.bindings {
		if x.context_name == n.context_name && x.release == n.release {
			own = i
			break
		}
	}
	for &other in r.entries {
		if other.id == n.command {
			continue
		}
		i := find_trigger(
			other.bindings[:],
			n.trigger,
			n.context_name,
			n.release,
		)
		if i < 0 {
			continue
		}
		if swap && own >= 0 {
			other.bindings[i].trigger = target.bindings[own].trigger
			if _, is_key := other.bindings[i].trigger.(yg.Key_Chord); !is_key {
				other.bindings[i].repeat = false
			}
		} else {
			ordered_remove(&other.bindings, i)
		}
		result.displaced = other.id
		break
	}
	if own >= 0 {
		target.bindings[own] = n
	} else {
		append(&target.bindings, n, loc)
	}
	notify_changed(r)
	result.applied = true
	return
}

// `list` as bindings of `command` without duplicates, in the temp allocator.
@(private)
sanitize :: proc(
	r: ^Registry,
	command: yg.Event_Id,
	list: []Binding,
	context_name: string,
	loc: runtime.Source_Code_Location,
) -> []Binding {
	out := make([dynamic]Binding, context.temp_allocator)
	for raw in list {
		assert(trigger_is_valid(raw.trigger), "invalid input trigger", loc)
		b := raw
		b.command = command
		b.context_name = normalize_context(
			r,
			context_name if context_name != "" else b.context_name,
		)
		if find_trigger(out[:], b.trigger, b.context_name, b.release) < 0 {
			append(&out, b)
		}
	}
	return out[:]
}

// Replaces the bindings of the command in one context, taking the inputs from
// other commands.
replace_in_context :: proc(
	r: ^Registry,
	command: yg.Event_Id,
	context_name: string,
	list: []Binding,
	loc := #caller_location,
) {
	target := require_entry(r, command, loc)
	name := normalize_context(r, context_name)
	added := sanitize(r, command, list, name, loc)
	changed := false
	for b in added {
		changed |= remove_conflicts(r, b)
	}
	rebuilt := make([dynamic]Binding, context.temp_allocator)
	for b in target.bindings {
		if b.context_name != name {
			append(&rebuilt, b)
		}
	}
	append(&rebuilt, ..added)
	if !bindings_equal(target.bindings[:], rebuilt[:]) {
		set_list(&target.bindings, rebuilt[:])
		changed = true
	}
	if changed {
		notify_changed(r)
	}
}

unbind_in_context :: proc(
	r: ^Registry,
	command: yg.Event_Id,
	context_name: string,
	loc := #caller_location,
) -> bool {
	e := require_entry(r, command, loc)
	name := normalize_context(r, context_name)
	before := len(e.bindings)
	#reverse for b, i in e.bindings {
		if b.context_name == name {
			ordered_remove(&e.bindings, i)
		}
	}
	if len(e.bindings) == before {
		return false
	}
	notify_changed(r)
	return true
}

// Removes the binding of the input, whichever command has it.
unbind_trigger :: proc(
	r: ^Registry,
	trigger: Trigger,
	context_name: string,
	release: bool,
) -> (
	removed: bool,
) {
	name := normalize_context(r, context_name)
	for &e in r.entries {
		i := find_trigger(e.bindings[:], trigger, name, release)
		if i >= 0 {
			ordered_remove(&e.bindings, i)
			removed = true
		}
	}
	if removed {
		notify_changed(r)
	}
	return
}

reset_bindings :: proc(
	r: ^Registry,
	command: yg.Event_Id,
	loc := #caller_location,
) {
	e := require_entry(r, command, loc)
	if bindings_equal(e.bindings[:], e.defaults[:]) {
		return
	}
	for b in e.defaults {
		remove_conflicts(r, b)
	}
	set_list(&e.bindings, e.defaults[:])
	notify_changed(r)
}

reset_all_bindings :: proc(r: ^Registry) {
	changed := false
	for &e in r.entries {
		if !bindings_equal(e.bindings[:], e.defaults[:]) {
			set_list(&e.bindings, e.defaults[:])
			changed = true
		}
	}
	if changed {
		notify_changed(r)
	}
}
