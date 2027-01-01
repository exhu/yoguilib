package yoguilib

// Registration of widget systems and dispatch to them.

import "core:slice"

// Adds `s` in priority order and calls `on_register`.
ui_register_system :: proc(
	ui: ^Ui,
	s: ^Widget_System,
	loc := #caller_location,
) {
	assert(s != nil, "system must not be nil", loc)
	if s.serial != 0 {
		assert(s.ui == ui, "system belongs to another Ui", loc)
		return
	}
	index := len(ui.systems)
	for other, i in ui.systems {
		if s.priority < other.priority {
			index = i
			break
		}
	}
	inject_at(&ui.systems, index, s, loc)
	ui.last_system_serial += 1
	s.serial = ui.last_system_serial
	s.ui = ui
	remove_value(&ui.dead_systems, s)
	if s.procs != nil && s.procs.on_register != nil {
		s.procs.on_register(s)
	}
}

// Removes `s` with its timers, frame request and watches; its `destroy` runs
// once no callback is running.
ui_unregister_system :: proc(ui: ^Ui, s: ^Widget_System) {
	if s.ui != ui || s.serial == 0 {
		return
	}
	ui_dispatch_begin(ui)
	defer ui_dispatch_end(ui)
	remove_value(&ui.systems, s)
	s.serial = 0
	if s.procs != nil && s.procs.on_unregister != nil {
		s.procs.on_unregister(s)
	}
	s.ui = nil
	// after `on_unregister`, which may still have started some
	timer_stop_owner(&ui.timers, s)
	frame_clock_cancel(&ui.frames, s)
	model_store_on_system_unregistered(&ui.models, s)
	append(&ui.dead_systems, s)
}

// The systems of `phase` in running order, in the temporary allocator, so
// that callbacks may register and unregister.
pipeline_systems :: proc(ui: ^Ui, phase: System_Phase) -> []^Widget_System {
	list := make([dynamic]^Widget_System, context.temp_allocator)
	for s in ui.systems {
		if phase in s.phases && s.procs != nil {
			append(&list, s)
		}
	}
	if phase == .Capture {
		slice.stable_sort_by(
			list[:],
			proc(a, b: ^Widget_System) -> bool {
				return(
					(a.capture_priority.? or_else a.priority) <
					(b.capture_priority.? or_else b.priority) \
				)
			},
		)
	}
	return list[:]
}

system_context :: proc(ui: ^Ui) -> System_Context {
	ctx := System_Context {
		ui   = ui,
		root = ui_root(ui),
	}
	if ui.window.handle != nil {
		ctx.window = &ui.window
		ctx.renderer = ui.window.renderer
	}
	return ctx
}

// Capture or bubble pass; stops at the first system which consumes.
pipeline_handle_event :: proc(
	ui: ^Ui,
	ev: App_Event,
	phase: System_Phase,
) -> (
	result: System_Event_Result,
) {
	ctx := system_context(ui)
	for s in pipeline_systems(ui, phase) {
		handle := s.procs.handle_event
		if phase == .Capture {
			handle = s.procs.handle_capture_event
		}
		if handle == nil || s.serial == 0 {
			continue
		}
		r := handle(s, ev, &ctx)
		result.request_pipeline_pass |= r.request_pipeline_pass
		if r.consumed {
			result.consumed = true
			break
		}
	}
	return
}

// Delivers to the target only; drops the event of a target which was
// unregistered since.
pipeline_system_event :: proc(
	ui: ^Ui,
	data: System_Data,
) -> System_Event_Result {
	for s in ui.systems {
		if s == data.target && s.serial == data.serial {
			if s.procs == nil || s.procs.handle_system_event == nil {
				break
			}
			ctx := system_context(ui)
			return s.procs.handle_system_event(s, data, &ctx)
		}
	}
	return {}
}

// Calls `on_models_changed` if `s` is still registered; true requests a
// pipeline pass.
pipeline_models_changed :: proc(ui: ^Ui, s: ^Widget_System) -> bool {
	if !slice.contains(ui.systems[:], s) ||
	   s.procs == nil ||
	   s.procs.on_models_changed == nil {
		return false
	}
	ctx := system_context(ui)
	return s.procs.on_models_changed(s, &ctx)
}

pipeline_run_update :: proc(ui: ^Ui) {
	pipeline_run_phase(ui, .Update)
}

// Runs pre layout, layout and post layout (if the layout is dirty) and render
// (if anything is dirty), then swaps. True if it did; nothing runs without a
// window.
pipeline_update_and_render :: proc(ui: ^Ui) -> bool {
	ui_dispatch_begin(ui)
	defer ui_dispatch_end(ui)
	root := ui_root(ui)
	if root == nil || ui.window.renderer == nil {
		return false
	}
	pipeline_run_phase(ui, .Pre_Layout)
	if widget_is_tree_layout_dirty(root) {
		pipeline_run_phase(ui, .Layout)
		pipeline_run_phase(ui, .Post_Layout)
		widget_clear_layout_dirty(root)
	}
	if !widget_is_tree_dirty(root) {
		return false
	}
	pipeline_run_phase(ui, .Render)
	widget_clear_dirty(root)
	window_swap(&ui.window)
	return true
}

@(private = "file")
pipeline_run_phase :: proc(ui: ^Ui, phase: System_Phase) {
	ctx := system_context(ui)
	for s in pipeline_systems(ui, phase) {
		run: proc(s: ^Widget_System, ctx: ^System_Context)
		#partial switch phase {
		case .Update:
			run = s.procs.update
		case .Pre_Layout:
			run = s.procs.pre_layout
		case .Layout:
			run = s.procs.layout
		case .Post_Layout:
			run = s.procs.post_layout
		case .Render:
			run = s.procs.render
		}
		if run != nil && s.serial != 0 {
			run(s, &ctx)
		}
	}
}
