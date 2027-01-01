package yoguilib

// Model storage, ownership, dirty tracking and watches.

import "base:intrinsics"
import "base:runtime"
import hm "core:container/handle_map"
import "core:strings"
import "core:sync"

_ :: sync

// Generational slot id; the zero value is no slot.
Model_Slot_Id :: distinct hm.Handle64

Model_Owner_Kind :: enum u8 {
	// One per type; lives until the loop ends.
	System,
	// Until disposed or the loop ends.
	Shared,
	// Until the controller is removed.
	Controller,
	// Until the widget is released.
	Widget,
}

Model_Owner :: union {
	^Controller,
	Widget_Handle,
}

// Frees a registered model, including its memory if the store is to free it.
Model_Destroy_Proc :: #type proc(model: rawptr, allocator: runtime.Allocator)

View_Callback :: struct {
	procedure: proc(data: rawptr),
	data:      rawptr,
}

View_Watch :: struct {
	// Nil for a system owned watch.
	owner:    Model_Owner,
	callback: View_Callback,
}

Model_Slot :: struct {
	handle:      Model_Slot_Id,
	model:       ^Model,
	type:        typeid,
	// The registered object, which `model` is part of.
	object:      rawptr,
	destroy:     Model_Destroy_Proc,
	allocator:   runtime.Allocator,
	kind:        Model_Owner_Kind,
	owner:       Model_Owner,
	dirty:       bool,
	controllers: [dynamic]^Controller,
	views:       [dynamic]View_Watch,
	systems:     [dynamic]^Widget_System,
}

@(private = "file")
Dead_Model :: struct {
	object:    rawptr,
	destroy:   Model_Destroy_Proc,
	allocator: runtime.Allocator,
}

// Main thread only.
Model_Store :: struct {
	slots:       hm.Dynamic_Handle_Map(Model_Slot, Model_Slot_Id),
	dirty:       [dynamic]Model_Slot_Id,
	// Disposed models whose memory is freed later.
	dead:        [dynamic]Dead_Model,
	// While > 0 disposed models are kept until `model_store_flush_dead`, so
	// that running callbacks can still use them.
	defer_frees: int,
	// Set while view callbacks run.
	in_present:  bool,
	// Thread checked in debug builds; 0 when unbound.
	thread:      int,
	allocator:   runtime.Allocator,
}

model_store_init :: proc(
	s: ^Model_Store,
	allocator := context.allocator,
	loc := #caller_location,
) {
	s^ = {
		allocator = allocator,
	}
	hm.dynamic_init(&s.slots, allocator)
	s.dirty = make([dynamic]Model_Slot_Id, 0, 16, allocator, loc)
	s.dead = make([dynamic]Dead_Model, 0, 0, allocator, loc)
}

model_store_destroy :: proc(s: ^Model_Store) {
	model_store_dispose_all(s)
	s.defer_frees = 0
	model_store_flush_dead(s)
	hm.dynamic_destroy(&s.slots)
	delete(s.dirty)
	delete(s.dead)
	s^ = {}
}

// A destroy proc for models the store must not free.
model_destroy_none :: proc(model: rawptr, allocator: runtime.Allocator) {
}

// The `register` procs take over a model allocated with `allocator`; without
// a `destroy` proc it is just freed. The `create` procs allocate it.
model_register_system :: proc(
	s: ^Model_Store,
	model: ^$T,
	destroy: Model_Destroy_Proc = nil,
	allocator := context.allocator,
	loc := #caller_location,
) -> Model_Handle(T) where intrinsics.type_is_subtype_of(T, Model) {
	assert(
		model_find_system(s, typeid_of(T)) == {},
		"duplicate system model type",
		loc,
	)
	model_register_raw(
		s,
		model,
		model,
		typeid_of(T),
		.System,
		nil,
		destroy,
		allocator,
		loc,
	)
	return model_handle(model)
}

model_register_shared :: proc(
	s: ^Model_Store,
	model: ^$T,
	destroy: Model_Destroy_Proc = nil,
	allocator := context.allocator,
	loc := #caller_location,
) -> Model_Handle(T) where intrinsics.type_is_subtype_of(T, Model) {
	model_register_raw(
		s,
		model,
		model,
		typeid_of(T),
		.Shared,
		nil,
		destroy,
		allocator,
		loc,
	)
	return model_handle(model)
}

model_register_for_controller :: proc(
	s: ^Model_Store,
	owner: ^Controller,
	model: ^$T,
	destroy: Model_Destroy_Proc = nil,
	allocator := context.allocator,
	loc := #caller_location,
) -> Model_Handle(T) where intrinsics.type_is_subtype_of(T, Model) {
	assert(owner != nil, "owner controller must not be nil", loc)
	model_register_raw(
		s,
		model,
		model,
		typeid_of(T),
		.Controller,
		owner,
		destroy,
		allocator,
		loc,
	)
	return model_handle(model)
}

model_register_for_widget :: proc(
	s: ^Model_Store,
	owner: Widget_Handle,
	model: ^$T,
	destroy: Model_Destroy_Proc = nil,
	allocator := context.allocator,
	loc := #caller_location,
) -> Model_Handle(T) where intrinsics.type_is_subtype_of(T, Model) {
	assert(owner != {}, "owner widget must not be nil", loc)
	model_register_raw(
		s,
		model,
		model,
		typeid_of(T),
		.Widget,
		owner,
		destroy,
		allocator,
		loc,
	)
	return model_handle(model)
}

// Registers `model` for the widget unless it is registered already, which
// keeps its owner.
model_ensure_for_widget :: proc(
	s: ^Model_Store,
	owner: Widget_Handle,
	model: ^$T,
	destroy: Model_Destroy_Proc = nil,
	allocator := context.allocator,
	loc := #caller_location,
) -> Model_Handle(T) where intrinsics.type_is_subtype_of(T, Model) {
	if model_is_registered(model) {
		return model_handle(model)
	}
	return model_register_for_widget(s, owner, model, destroy, allocator, loc)
}

model_create_system :: proc(
	s: ^Model_Store,
	$T: typeid,
	destroy: Model_Destroy_Proc = nil,
	loc := #caller_location,
) -> Model_Handle(T) {
	model := new(T, s.allocator, loc)
	return model_register_system(s, model, destroy, s.allocator, loc)
}

model_create_shared :: proc(
	s: ^Model_Store,
	$T: typeid,
	destroy: Model_Destroy_Proc = nil,
	loc := #caller_location,
) -> Model_Handle(T) {
	model := new(T, s.allocator, loc)
	return model_register_shared(s, model, destroy, s.allocator, loc)
}

model_create_for_controller :: proc(
	s: ^Model_Store,
	owner: ^Controller,
	$T: typeid,
	destroy: Model_Destroy_Proc = nil,
	loc := #caller_location,
) -> Model_Handle(T) {
	model := new(T, s.allocator, loc)
	return model_register_for_controller(
		s,
		owner,
		model,
		destroy,
		s.allocator,
		loc,
	)
}

model_create_for_widget :: proc(
	s: ^Model_Store,
	owner: Widget_Handle,
	$T: typeid,
	destroy: Model_Destroy_Proc = nil,
	loc := #caller_location,
) -> Model_Handle(T) {
	model := new(T, s.allocator, loc)
	return model_register_for_widget(
		s,
		owner,
		model,
		destroy,
		s.allocator,
		loc,
	)
}

model_register_raw :: proc(
	s: ^Model_Store,
	object: rawptr,
	model: ^Model,
	type: typeid,
	kind: Model_Owner_Kind,
	owner: Model_Owner,
	destroy: Model_Destroy_Proc,
	allocator: runtime.Allocator,
	loc := #caller_location,
) {
	model_store_check_thread(s)
	assert(model != nil, "model must not be nil", loc)
	assert(!model_is_registered(model), "model already registered", loc)
	slot := Model_Slot {
		model     = model,
		type      = type,
		object    = object,
		destroy   = destroy,
		allocator = allocator,
		kind      = kind,
		owner     = owner,
	}
	slot.controllers.allocator = s.allocator
	slot.views.allocator = s.allocator
	slot.systems.allocator = s.allocator
	id, err := hm.add(&s.slots, slot, loc)
	assert(err == nil, "out of memory", loc)
	model.store = s
	model.slot = id
}

model_store_is_alive :: proc(s: ^Model_Store, id: Model_Slot_Id) -> bool {
	return hm.is_valid(&s.slots, id)
}

model_owner_kind :: proc(
	s: ^Model_Store,
	id: Model_Slot_Id,
	loc := #caller_location,
) -> Model_Owner_Kind {
	return model_slot(s, id, loc).kind
}

// The system slot holding exactly `type`, or the zero id.
model_find_system :: proc(s: ^Model_Store, type: typeid) -> Model_Slot_Id {
	it := hm.iterator_make(&s.slots)
	for slot, id in hm.iterate(&it) {
		if slot.kind == .System && slot.type == type {
			return id
		}
	}
	return {}
}

model_live_count :: proc(s: ^Model_Store) -> int {
	return int(hm.dynamic_len(s.slots))
}

// Disposes `id` if it is alive: its handles die and its watches end.
model_dispose :: proc(s: ^Model_Store, id: Model_Slot_Id) -> bool {
	model_store_check_thread(s)
	slot, ok := hm.get(&s.slots, id)
	if !ok {
		return false
	}
	slot.model.store = nil
	slot.model.slot = {}
	dead := Dead_Model{slot.object, slot.destroy, slot.allocator}
	delete(slot.controllers)
	delete(slot.views)
	delete(slot.systems)
	slot.controllers, slot.views, slot.systems = nil, nil, nil
	if slot.dirty {
		for d, i in s.dirty {
			if d == id {
				ordered_remove(&s.dirty, i)
				break
			}
		}
	}
	hm.remove(&s.slots, id)
	if s.defer_frees > 0 {
		append(&s.dead, dead)
	} else {
		model_free(dead)
	}
	return true
}

model_store_dispose_all :: proc(s: ^Model_Store) {
	it := hm.iterator_make(&s.slots)
	for _, id in hm.iterate(&it) {
		model_dispose(s, id)
	}
}

// Frees the models disposed while frees were deferred.
model_store_flush_dead :: proc(s: ^Model_Store) {
	// a destroy proc may dispose further models
	for len(s.dead) > 0 {
		model_free(pop(&s.dead))
	}
}

// Watching twice with the same observer has no effect.
model_watch_controller :: proc(
	s: ^Model_Store,
	id: Model_Slot_Id,
	c: ^Controller,
	loc := #caller_location,
) {
	assert(c != nil, "controller must not be nil", loc)
	append_unique(&model_slot(s, id, loc).controllers, c)
}

model_unwatch_controller :: proc(
	s: ^Model_Store,
	id: Model_Slot_Id,
	c: ^Controller,
	loc := #caller_location,
) {
	remove_value(&model_slot(s, id, loc).controllers, c)
}

model_watch_system :: proc(
	s: ^Model_Store,
	id: Model_Slot_Id,
	system: ^Widget_System,
	loc := #caller_location,
) {
	assert(system != nil, "system must not be nil", loc)
	append_unique(&model_slot(s, id, loc).systems, system)
}

model_unwatch_system :: proc(
	s: ^Model_Store,
	id: Model_Slot_Id,
	system: ^Widget_System,
	loc := #caller_location,
) {
	remove_value(&model_slot(s, id, loc).systems, system)
}

model_watch_widget_view :: proc(
	s: ^Model_Store,
	id: Model_Slot_Id,
	owner: Widget_Handle,
	callback: View_Callback,
	loc := #caller_location,
) {
	assert(owner != {}, "owner widget must not be nil", loc)
	model_watch_view(s, id, owner, callback, loc)
}

model_watch_controller_view :: proc(
	s: ^Model_Store,
	id: Model_Slot_Id,
	owner: ^Controller,
	callback: View_Callback,
	loc := #caller_location,
) {
	assert(owner != nil, "owner controller must not be nil", loc)
	model_watch_view(s, id, owner, callback, loc)
}

// The watch lasts as long as the model: `callback.data` must too.
model_watch_system_view :: proc(
	s: ^Model_Store,
	id: Model_Slot_Id,
	callback: View_Callback,
	loc := #caller_location,
) {
	model_watch_view(s, id, nil, callback, loc)
}

// Disposes the models of the widget and ends its watches.
model_store_on_widget_released :: proc(s: ^Model_Store, w: Widget_Handle) {
	model_store_remove_owner(s, w, nil)
}

// Disposes the models of the controller and ends its watches.
model_store_on_controller_removed :: proc(s: ^Model_Store, c: ^Controller) {
	model_store_remove_owner(s, c, c)
}

model_store_on_system_unregistered :: proc(
	s: ^Model_Store,
	system: ^Widget_System,
) {
	it := hm.iterator_make(&s.slots)
	for slot, _ in hm.iterate(&it) {
		remove_value(&slot.systems, system)
	}
}

model_store_mark_dirty :: proc(
	s: ^Model_Store,
	id: Model_Slot_Id,
	loc := #caller_location,
) {
	model_store_check_thread(s)
	slot := model_slot(s, id, loc)
	when ODIN_DEBUG {
		assert(!s.in_present, "model committed during presentation", loc)
	}
	if !slot.dirty {
		slot.dirty = true
		append(&s.dirty, id)
	}
}

model_store_has_dirty :: proc(s: ^Model_Store) -> bool {
	return len(s.dirty) > 0
}

// Moves the dirty slot ids to `dst` and clears their dirty flags.
model_store_take_dirty :: proc(
	s: ^Model_Store,
	dst: ^[dynamic]Model_Slot_Id,
) {
	clear(dst)
	for id in s.dirty {
		if slot, ok := hm.get(&s.slots, id); ok {
			slot.dirty = false
		}
		append(dst, id)
	}
	clear(&s.dirty)
}

// Appends the observers of `ids`, each once.
model_store_collect_observers :: proc(
	s: ^Model_Store,
	ids: []Model_Slot_Id,
	controllers: ^[dynamic]^Controller,
	views: ^[dynamic]View_Watch,
	systems: ^[dynamic]^Widget_System,
) {
	for id in ids {
		slot := hm.get(&s.slots, id) or_continue
		for c in slot.controllers {
			append_unique(controllers, c)
		}
		for v in slot.views {
			append_unique(views, v)
		}
		for system in slot.systems {
			append_unique(systems, system)
		}
	}
}

// Type names of the dirty models, in the temporary allocator.
model_store_describe_dirty :: proc(s: ^Model_Store) -> string {
	b := strings.builder_make(context.temp_allocator)
	strings.write_string(&b, "cyclic model update: ")
	for id in s.dirty {
		slot := hm.get(&s.slots, id) or_continue
		named, ok := type_info_of(slot.type).variant.(^runtime.Type_Info_Named)
		if ok {
			strings.write_string(&b, named.name)
			strings.write_byte(&b, ' ')
		}
	}
	return strings.to_string(b)
}

@(private = "file")
model_slot :: proc(
	s: ^Model_Store,
	id: Model_Slot_Id,
	loc: runtime.Source_Code_Location,
) -> ^Model_Slot {
	slot, ok := hm.get(&s.slots, id)
	assert(ok, "model slot is not alive", loc)
	return slot
}

@(private = "file")
model_watch_view :: proc(
	s: ^Model_Store,
	id: Model_Slot_Id,
	owner: Model_Owner,
	callback: View_Callback,
	loc: runtime.Source_Code_Location,
) {
	model_store_check_thread(s)
	assert(callback.procedure != nil, "callback must not be nil", loc)
	append_unique(&model_slot(s, id, loc).views, View_Watch{owner, callback})
}

@(private = "file")
model_store_remove_owner :: proc(
	s: ^Model_Store,
	owner: Model_Owner,
	c: ^Controller,
) {
	model_store_check_thread(s)
	it := hm.iterator_make(&s.slots)
	for slot, id in hm.iterate(&it) {
		if slot.owner == owner {
			model_dispose(s, id)
			continue
		}
		if c != nil {
			remove_value(&slot.controllers, c)
		}
		#reverse for v, i in slot.views {
			if v.owner == owner {
				ordered_remove(&slot.views, i)
			}
		}
	}
}

@(private = "file")
model_free :: proc(dead: Dead_Model) {
	if dead.destroy != nil {
		dead.destroy(dead.object, dead.allocator)
	} else {
		free(dead.object, dead.allocator)
	}
}

@(private = "file")
model_store_check_thread :: proc(s: ^Model_Store) {
	when ODIN_DEBUG {
		assert(
			s.thread == 0 || s.thread == sync.current_thread_id(),
			"Model_Store used off the main thread",
		)
	}
}
