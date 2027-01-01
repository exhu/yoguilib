package yoguilib

// Named event ids and typed view events.

import "base:runtime"
import "core:strconv"
import "core:strings"
import "core:sync"

// Dense index of a registered event name; 0 is the null id. Not stable across
// runs: never persist ids, persist names.
Event_Id :: distinct u32

// A view event of an event set, carrying a `T`; `struct{}` for none.
View_Event :: struct($T: typeid) {
	id:     Event_Id,
	// only tells `event_set_register` the payload type
	marker: [0]T,
}

// Runtime registry of event names. Append only. Main thread only; other
// threads just carry ids.
Event_Registry :: struct {
	// Index 0 is the null id.
	names:         [dynamic]string,
	ids:           map[string]Event_Id,
	// Copies of the registered event sets, by type.
	sets:          map[typeid][]byte,
	// Debug builds: payload type of the view events.
	payload_types: map[Event_Id]typeid,
	thread:        int,
	allocator:     runtime.Allocator,
}

event_registry_init :: proc(
	reg: ^Event_Registry,
	allocator := context.allocator,
	loc := #caller_location,
) {
	reg^ = {
		thread    = sync.current_thread_id(),
		allocator = allocator,
	}
	reg.names = make([dynamic]string, 1, 16, allocator, loc)
	reg.ids = make(map[string]Event_Id, allocator = allocator)
	reg.sets = make(map[typeid][]byte, allocator = allocator)
	reg.payload_types = make(map[Event_Id]typeid, allocator = allocator)
}

event_registry_destroy :: proc(reg: ^Event_Registry) {
	for name in reg.names {
		delete(name, reg.allocator)
	}
	for _, bytes in reg.sets {
		delete(bytes, reg.allocator)
	}
	delete(reg.names)
	delete(reg.ids)
	delete(reg.sets)
	delete(reg.payload_types)
	reg^ = {}
}

// Number of registered names.
event_count :: proc(reg: ^Event_Registry) -> int {
	event_check_thread(reg)
	return len(reg.names) - 1
}

// Registers `name` (not empty) and returns its id; a known name keeps its id.
event_register :: proc(
	reg: ^Event_Registry,
	name: string,
	loc := #caller_location,
) -> Event_Id {
	event_check_thread(reg)
	assert(len(name) != 0, "event name must not be empty", loc)
	if id, ok := reg.ids[name]; ok {
		return id
	}
	id := Event_Id(len(reg.names))
	owned := strings.clone(name, reg.allocator, loc)
	append(&reg.names, owned, loc)
	reg.ids[owned] = id
	return id
}

// The id of `name`, or 0 when not registered.
event_find :: proc(reg: ^Event_Registry, name: string) -> Event_Id {
	event_check_thread(reg)
	return reg.ids[name]
}

event_is_registered :: proc(reg: ^Event_Registry, id: Event_Id) -> bool {
	event_check_thread(reg)
	return id != 0 && int(id) < len(reg.names)
}

// The name of `id`, or "#<index>" in the temporary allocator when unknown.
event_name :: proc(reg: ^Event_Registry, id: Event_Id) -> string {
	if event_is_registered(reg, id) {
		return reg.names[id]
	}
	buf: [16]byte
	digits := strconv.write_int(buf[:], i64(id), 10)
	return strings.concatenate({"#", digits}, context.temp_allocator)
}

// Registers every `Event_Id` and `View_Event(T)` field of `set` as
// "<prefix>.<field>", or under the name in its `event:"..."` tag, and fills
// the fields with the ids. Registering again gives the same ids.
event_set_register :: proc(
	ui: ^Ui,
	set: ^$S,
	prefix: string,
	loc := #caller_location,
) {
	event_set_register_raw(&ui.events, set, typeid_of(S), prefix, loc)
}

// Fills `set` with the stored copy of a registered set; false if there is
// none.
event_set_find :: proc(ui: ^Ui, set: ^$S) -> bool {
	event_check_thread(&ui.events)
	bytes, ok := ui.events.sets[typeid_of(S)]
	if ok {
		runtime.mem_copy(set, raw_data(bytes), size_of(S))
	}
	return ok
}

event_set_register_raw :: proc(
	reg: ^Event_Registry,
	set: rawptr,
	type: typeid,
	prefix: string,
	loc := #caller_location,
) {
	event_check_thread(reg)
	assert(len(prefix) != 0, "event set prefix must not be empty", loc)
	base := runtime.type_info_base(type_info_of(type))
	info, is_struct := base.variant.(^runtime.Type_Info_Struct)
	assert(is_struct, "event set must be a struct", loc)
	for i in 0 ..< int(info.field_count) {
		payload, is_view := event_field_payload(info.types[i])
		_ = payload
		assert(
			is_view || info.types[i].id == typeid_of(Event_Id),
			"event set field must be Event_Id or View_Event(T)",
			loc,
		)
		id: Event_Id
		if name, ok := event_tag_name(info.tags[i]); ok {
			id = event_register(reg, name, loc)
		} else {
			full := strings.concatenate(
				{prefix, ".", info.names[i]},
				context.temp_allocator,
			)
			id = event_register(reg, full, loc)
		}
		// both field types start with the id
		(^Event_Id)(uintptr(set) + info.offsets[i])^ = id
		when ODIN_DEBUG {
			if is_view {
				known, found := reg.payload_types[id]
				assert(
					!found || known == payload,
					"event registered with two payload types",
					loc,
				)
				reg.payload_types[id] = payload
			}
		}
	}
	size := type_info_of(type).size
	bytes, found := reg.sets[type]
	if !found {
		bytes = make([]byte, size, reg.allocator, loc)
		reg.sets[type] = bytes
	}
	runtime.mem_copy(raw_data(bytes), set, size)
}

view_event_make :: proc(
	def: View_Event($T),
	widget: Widget_Handle,
	value: T,
) -> App_Event {
	assert(def.id != 0, "view event is not registered")
	return {data = View_Data{def.id, widget, {}, payload_make(value)}}
}

// A view event without a payload.
view_event_signal :: proc(
	def: View_Event(struct{}),
	widget: Widget_Handle,
) -> App_Event {
	assert(def.id != 0, "view event is not registered")
	return {data = View_Data{id = def.id, widget = widget}}
}

view_event_matches :: proc(def: View_Event($T), ev: App_Event) -> bool {
	v, ok := ev.data.(View_Data)
	return ok && def.id != 0 && v.id == def.id
}

// The typed payload of a matching event.
view_event_payload :: proc(def: View_Event($T), ev: App_Event) -> T {
	assert(view_event_matches(def, ev), "event does not match the view event")
	value, ok := payload_get(ev.data.(View_Data).payload, T)
	assert(ok, "view event payload type mismatch")
	return value
}

Event_Id_Pair :: struct {
	from, to: Event_Id,
}

// A small linear map of ids; a null target means "suppress the event".
Event_Id_Map :: struct {
	pairs: [dynamic]Event_Id_Pair,
}

// Maps `from` (not null) to `to`, replacing an entry for `from`. `allocator`
// is used by the first entry.
event_id_map_set :: proc(
	m: ^Event_Id_Map,
	from, to: Event_Id,
	allocator := context.allocator,
	loc := #caller_location,
) {
	assert(from != 0, "Event_Id_Map key must not be null", loc)
	for &p in m.pairs {
		if p.from == from {
			p.to = to
			return
		}
	}
	if m.pairs.allocator.procedure == nil {
		m.pairs.allocator = allocator
	}
	append(&m.pairs, Event_Id_Pair{from, to}, loc)
}

// The target of `from`; false when unmapped.
event_id_map_lookup :: proc(
	m: Event_Id_Map,
	from: Event_Id,
) -> (
	to: Event_Id,
	ok: bool,
) {
	for p in m.pairs {
		if p.from == from {
			return p.to, true
		}
	}
	return
}

// Copies the entries of `other`, replacing those with the same key.
event_id_map_append :: proc(
	m: ^Event_Id_Map,
	other: Event_Id_Map,
	allocator := context.allocator,
	loc := #caller_location,
) {
	for p in other.pairs {
		event_id_map_set(m, p.from, p.to, allocator, loc)
	}
}

event_id_map_destroy :: proc(m: ^Event_Id_Map) {
	delete(m.pairs)
	m^ = {}
}

@(private = "file")
event_check_thread :: proc(reg: ^Event_Registry) {
	assert(
		reg.thread == sync.current_thread_id(),
		"Event_Registry used off its creating thread",
	)
}

// The payload type of a `View_Event(T)` field.
@(private = "file")
event_field_payload :: proc(
	field: ^runtime.Type_Info,
) -> (
	payload: typeid,
	ok: bool,
) {
	base := runtime.type_info_base(field)
	info := base.variant.(^runtime.Type_Info_Struct) or_return
	if info.field_count != 2 ||
	   info.names[0] != "id" ||
	   info.names[1] != "marker" ||
	   info.types[0].id != typeid_of(Event_Id) {
		return
	}
	marker := info.types[1].variant.(^runtime.Type_Info_Array) or_return
	return marker.elem.id, marker.count == 0
}

// The value of `event:"..."` in a struct tag.
@(private = "file")
event_tag_name :: proc(tag: string) -> (name: string, ok: bool) {
	KEY :: `event:"`
	start := strings.index(tag, KEY)
	if start < 0 {
		return
	}
	rest := tag[start + len(KEY):]
	end := strings.index_byte(rest, '"')
	if end <= 0 {
		return
	}
	return rest[:end], true
}
