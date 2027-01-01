package yoguilib

// Versioned models and the handles to them.
//
// A model is a struct embedding `using model: Model`. Change it between
// `model_edit` and `model_commit`. A shared model is changed in event
// handlers, `on_models_changed`, timers and frames, never in a view callback:
// readers that have already run would keep showing the old values.
//
// One time requests (e.g. "scroll to X") are numbered by the model; each view
// remembers the last number it applied instead of clearing the request.

Model :: struct {
	commits: u64,
	// Zero when not registered in a store.
	slot:    Model_Slot_Id,
	store:   ^Model_Store,
	editing: bool,
}

// Starts at 1, so that a new reader sees a change.
model_version :: proc(m: ^Model) -> u64 {
	return m.commits + 1
}

model_is_registered :: proc(m: ^Model) -> bool {
	return m.store != nil
}

model_edit :: proc(m: ^Model, loc := #caller_location) {
	assert(!m.editing, "contains previously undeclared changes", loc)
	m.editing = true
}

// Increments the version and wakes the watchers.
model_commit :: proc(m: ^Model, loc := #caller_location) {
	assert(m.editing, "changes not previously declared", loc)
	m.commits += 1
	m.editing = false
	if m.store != nil {
		model_store_mark_dirty(m.store, m.slot, loc)
	}
}

// Read and write access to a model. Using it after its registered model was
// disposed asserts.
Model_Handle :: struct($T: typeid) {
	model: ^T,
	// Nil for a model which was never registered.
	store: ^Model_Store,
	slot:  Model_Slot_Id,
}

// Read access to a model, with its own record of the version it has seen.
Model_Reader :: struct($T: typeid) {
	model:     ^T,
	store:     ^Model_Store,
	slot:      Model_Slot_Id,
	last_seen: u64,
}

model_handle :: proc(model: ^$T) -> Model_Handle(T) {
	assert(model != nil, "model must not be nil")
	return {model, model.store, model.slot}
}

model_reader :: proc(model: ^$T) -> Model_Reader(T) {
	assert(model != nil, "model must not be nil")
	return {model = model, store = model.store, slot = model.slot}
}

handle_is_alive :: proc(h: Model_Handle($T)) -> bool {
	return h.store == nil || model_store_is_alive(h.store, h.slot)
}

// For reading.
handle_get :: proc(
	h: Model_Handle($T),
	loc := #caller_location,
) -> ^T {
	assert(handle_is_alive(h), "handle of a disposed model", loc)
	return h.model
}

handle_edit :: proc(h: Model_Handle($T), loc := #caller_location) -> ^T {
	m := handle_get(h, loc)
	model_edit(m, loc)
	return m
}

handle_commit :: proc(h: Model_Handle($T), loc := #caller_location) {
	model_commit(handle_get(h, loc), loc)
}

handle_reader :: proc(h: Model_Handle($T)) -> Model_Reader(T) {
	return model_reader(handle_get(h))
}

reader_is_alive :: proc(r: Model_Reader($T)) -> bool {
	return r.store == nil || model_store_is_alive(r.store, r.slot)
}

// Readers must not write through it.
reader_get :: proc(r: Model_Reader($T), loc := #caller_location) -> ^T {
	assert(reader_is_alive(r), "reader of a disposed model", loc)
	return r.model
}

// True if the version changed since the previous call; true the first time.
reader_changed :: proc(
	r: ^Model_Reader($T),
	loc := #caller_location,
) -> bool {
	version := model_version(reader_get(r^, loc))
	changed := version != r.last_seen
	r.last_seen = version
	return changed
}
