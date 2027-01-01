package yoguilib

// The main loop. One step:
//
//	wait for input, a timer or a frame
//	1. drain events
//	2. flush model updates
//	3. timed work: timers and frames
//	4. flush model updates again, so that changes from 3 show in this step
//	5. present: view callbacks, layout, render, swap

import "core:slice"
import "core:sync"
import sdl "vendor:sdl3"

@(private = "file")
MAX_EVENTS_PER_STEP :: 256
@(private = "file")
MAX_SYNC_PASSES :: 4
// Frame rate while the window cannot be seen: just enough to let the
// animations end.
@(private = "file")
HIDDEN_HZ :: 10

Loop_Step :: struct {
	// Run the widget pipeline although no widget is dirty.
	pipeline_pass: bool,
	frame_ran:     bool,
	// View callbacks to run in the presentation.
	views:         [dynamic]View_Watch,
}

// Opens the window (if `ui_init` gave a size) and runs until quit: a call of
// `ui_request_quit` or an unconsumed window close or quit event. Then pops the
// controllers, closes the window and disposes the models, so that handles are
// dead afterwards. False if SDL or the window could not be opened.
ui_run :: proc(ui: ^Ui) -> bool {
	ui.quit_requested = false
	if !sdl.InitSubSystem({.EVENTS}) {
		sdl.Log("yoguilib: SDL init failed: %s", sdl.GetError())
		return false
	}
	windowed := ui.initial_width > 0
	if windowed && !sdl.InitSubSystem({.GAMEPAD}) {
		sdl.Log("yoguilib: no gamepads: %s", sdl.GetError())
	}
	defer ui_shut_down(ui)

	// models committed before the loop must show from the first frame
	ui_flush_initial_models(ui)
	if windowed {
		if !window_init(
			&ui.window,
			ui.title,
			ui.initial_width,
			ui.initial_height,
			allocator = ui.allocator,
		) {
			return false
		}
		if ui.units_scaling > 0 {
			window_set_units_scaling(&ui.window, ui.units_scaling)
		}
		ui_sync_window_metrics(ui)
		// a new window has nothing drawn yet
		if root := ui_root(ui); root != nil {
			widget_update(root, .All)
		}
	}

	bus_bind_main_thread(&ui.bus)
	ui.models.thread = sync.current_thread_id()
	pipeline_update_and_render(ui)
	for ui_run_step(ui) {
	}
	return true
}

// One complete step, waiting first when there is nothing to do. False when
// quit was requested.
ui_run_step :: proc(ui: ^Ui) -> bool {
	if ui.quit_requested {
		return false
	}
	ui_wait_if_idle(ui)
	ev: sdl.Event
	for sdl.PollEvent(&ev) {
		ui_enqueue_sdl_event(ui, &ev)
	}
	return ui_step(ui)
}

// One step without waiting or reading SDL events. Frees the temporary
// allocator at its end. False when quit was requested.
ui_step :: proc(ui: ^Ui) -> bool {
	if ui.quit_requested {
		return false
	}
	defer free_all(context.temp_allocator)
	step := Loop_Step {
		views = make([dynamic]View_Watch, context.temp_allocator),
	}
	ui_drain_events(ui, &step)
	if ui.quit_requested {
		return false
	}
	ui_flush_updates(ui, &step)
	if ui.quit_requested {
		return false
	}
	ui_run_timed(ui, &step)
	if ui.quit_requested {
		return false
	}
	ui_flush_updates(ui, &step)
	if ui.quit_requested {
		return false
	}
	ui_present(ui, &step)
	return !ui.quit_requested
}

// For tests: handles the queued events, model updates, due timers and view
// callbacks in up to two steps, without waiting. False when quit was
// requested.
ui_run_queued_events :: proc(ui: ^Ui) -> bool {
	if !ui_step(ui) {
		return false
	}
	return !ui_has_pending_work(ui) || ui_step(ui)
}

ui_has_pending_work :: proc(ui: ^Ui) -> bool {
	return(
		bus_has_pending(&ui.bus) ||
		ui.pending_system_update ||
		model_store_has_dirty(&ui.models) \
	)
}

// Milliseconds the loop may sleep: until the next timer or frame; 0 with
// pending updates, -1 when idle.
ui_next_wait_ms :: proc(ui: ^Ui) -> int {
	if ui.pending_system_update || model_store_has_dirty(&ui.models) {
		return 0
	}
	now := clock_now_ns(ui.timers.clock)
	timer := timer_next_wait_ms(&ui.timers, now)
	frame := frame_clock_next_wait_ms(&ui.frames, now)
	if timer < 0 || frame < 0 {
		return max(timer, frame)
	}
	return min(timer, frame)
}

// Dispatches one event now, without taking it over:
// 1. capture: `.Capture` systems; consumed ends it.
// 2. controllers from newest to oldest, until one consumes. While input is
//    blocked, keyboard, mouse and gamepad events skip them.
// 3. bubble: `.Event` systems.
// Without a consuming controller, window close and quit events then quit.
ui_dispatch_event :: proc(ui: ^Ui, ev: App_Event) {
	step: Loop_Step
	ui_dispatch(ui, ev, &step)
}

// Delivers models committed before the loop and updates their views.
ui_flush_initial_models :: proc(ui: ^Ui) {
	if !model_store_has_dirty(&ui.models) {
		return
	}
	step := Loop_Step {
		views = make([dynamic]View_Watch, context.temp_allocator),
	}
	ui_flush_updates(ui, &step)
	ui_run_views(ui, &step)
}

@(private = "file")
ui_shut_down :: proc(ui: ^Ui) {
	ui_pop_all_controllers(ui)
	bus_unbind_main_thread(&ui.bus)
	ui.models.thread = 0
	if ui.window.handle != nil {
		ui_dispatch_begin(ui)
		defer ui_dispatch_end(ui)
		for s in slice.clone(ui.systems[:], context.temp_allocator) {
			if s.procs != nil && s.procs.on_window_closed != nil {
				s.procs.on_window_closed(s, &ui.window)
			}
		}
	}
	ui_destroy_cursors(ui)
	if ui.window.handle != nil {
		window_destroy(&ui.window)
	}
	model_store_dispose_all(&ui.models)
	sdl_input_destroy(&ui.sdl_input)
	if ui.initial_width > 0 {
		sdl.QuitSubSystem({.GAMEPAD})
	}
	sdl.QuitSubSystem({.EVENTS})
	if sdl.WasInit({}) == {} {
		sdl.Quit()
	}
}

@(private = "file")
ui_enqueue_sdl_event :: proc(ui: ^Ui, ev: ^sdl.Event) {
	out, ok := sdl_event_convert(&ui.sdl_input, ev, ui.allocator)
	if !ok {
		return
	}
	if ui.window.handle != nil {
		event_to_logic_units(&out, window_points_per_unit(&ui.window))
	}
	ui_send_event(ui, out)
}

@(private = "file")
ui_wait_if_idle :: proc(ui: ^Ui) {
	if ui.pending_system_update || model_store_has_dirty(&ui.models) {
		return
	}
	if !bus_prepare_to_wait(&ui.bus) {
		return
	}
	timeout := ui_next_wait_ms(ui)
	if timeout == 0 {
		return
	}
	ev: sdl.Event
	if sdl.WaitEventTimeout(&ev, i32(timeout)) {
		ui_enqueue_sdl_event(ui, &ev)
	}
}

@(private = "file")
ui_drain_events :: proc(ui: ^Ui, step: ^Loop_Step) {
	for processed in 0 ..< MAX_EVENTS_PER_STEP {
		if processed > 0 &&
		   timer_has_due(&ui.timers, clock_now_ns(ui.timers.clock)) {
			break
		}
		ev, ok := bus_get(&ui.bus)
		if !ok {
			break
		}
		defer event_destroy(&ev)
		if data, is_system := ev.data.(System_Data); is_system {
			// straight to its system; controllers never see it
			ui_dispatch_begin(ui)
			defer ui_dispatch_end(ui)
			r := pipeline_system_event(ui, data)
			step.pipeline_pass |= r.request_pipeline_pass
		} else {
			ui_dispatch(ui, ev, step)
		}
		if ui.quit_requested {
			return
		}
	}
}

@(private = "file")
ui_dispatch :: proc(ui: ^Ui, ev: App_Event, step: ^Loop_Step) {
	_, is_system := ev.data.(System_Data)
	assert(!is_system, "system events bypass the controllers")
	ui_dispatch_begin(ui)
	defer ui_dispatch_end(ui)

	step.pipeline_pass |= ui_handle_window_event(ui, ev)

	captured := pipeline_handle_event(ui, ev, .Capture)
	step.pipeline_pass |= captured.request_pipeline_pass
	if captured.consumed || ui_dispatch_to_controllers(ui, ev) {
		return
	}
	bubbled := pipeline_handle_event(ui, ev, .Event)
	step.pipeline_pass |= bubbled.request_pipeline_pass
	if event_is_quit(ev) {
		ui_request_quit(ui)
	}
}

// True if the whole window must be drawn again.
@(private = "file")
ui_handle_window_event :: proc(ui: ^Ui, ev: App_Event) -> bool {
	data, ok := ev.data.(Window_Data)
	if !ok {
		return false
	}
	mine := data.window_id == 0 || ui.window.id == 0
	if !mine && data.window_id != u32(ui.window.id) {
		return false
	}
	#partial switch data.kind {
	case .Enter_Fullscreen:
		ui.fullscreen = true
	case .Leave_Fullscreen:
		ui.fullscreen = false
	}
	if ui.window.handle != nil {
		window_handle_event(&ui.window, data)
	}
	ui_sync_window_metrics(ui)
	root := ui_root(ui)
	if ui.window.handle != nil && root != nil && event_is_window_redraw(ev) {
		widget_update(root, .All)
		return true
	}
	return false
}

// True if consumed or quit.
@(private = "file")
ui_dispatch_to_controllers :: proc(ui: ^Ui, ev: App_Event) -> bool {
	if ui.input_blocked &&
	   (event_is_keyboard(ev) ||
			   event_is_mouse(ev) ||
			   event_is_gamepad(ev)) {
		return false
	}
	#reverse for c in controllers_snapshot(ui) {
		if c.procs == nil || c.procs.handle_event == nil {
			continue
		}
		consumed := c.procs.handle_event(c, ev)
		if ui.quit_requested || consumed {
			return true
		}
	}
	return false
}

@(private = "file")
ui_flush_updates :: proc(ui: ^Ui, step: ^Loop_Step) {
	system_update := ui.pending_system_update
	ui.pending_system_update = false
	if !system_update && !model_store_has_dirty(&ui.models) {
		return
	}
	ui_dispatch_begin(ui)
	defer ui_dispatch_end(ui)
	ui_converge_models(ui, step)
	if !ui.quit_requested && system_update {
		pipeline_run_update(ui)
	}
}

// Calls `on_models_changed` of the watching controllers until no model is
// dirty, then once that of the watching systems.
@(private = "file")
ui_converge_models :: proc(ui: ^Ui, step: ^Loop_Step) {
	store := &ui.models
	if !model_store_has_dirty(store) {
		return
	}
	dirty := make([dynamic]Model_Slot_Id, context.temp_allocator)
	controllers := make([dynamic]^Controller, context.temp_allocator)
	systems := make([dynamic]^Widget_System, context.temp_allocator)

	for _ in 0 ..< MAX_SYNC_PASSES {
		if !model_store_has_dirty(store) {
			break
		}
		model_store_take_dirty(store, &dirty)
		clear(&controllers)
		model_store_collect_observers(
			store,
			dirty[:],
			&controllers,
			&step.views,
			&systems,
		)
		if len(controllers) == 0 {
			continue
		}
		#reverse for c in controllers_snapshot(ui) {
			if ui.quit_requested {
				return
			}
			if slice.contains(controllers[:], c) &&
			   c.procs != nil &&
			   c.procs.on_models_changed != nil {
				c.procs.on_models_changed(c)
			}
		}
	}
	when ODIN_DEBUG {
		if model_store_has_dirty(store) {
			panic(model_store_describe_dirty(store))
		}
	}
	for s in systems {
		step.pipeline_pass |= pipeline_models_changed(ui, s)
	}
}

@(private = "file")
ui_run_timed :: proc(ui: ^Ui, step: ^Loop_Step) {
	now := clock_now_ns(ui.timers.clock)
	timer_fire_due(
		&ui.timers,
		now,
		ui,
		proc(data: rawptr, entry: Timer_Entry, dt: f32) {
			ui := (^Ui)(data)
			if ui.quit_requested {
				return
			}
			ui_dispatch_begin(ui)
			defer ui_dispatch_end(ui)
			switch o in entry.owner {
			case ^Controller:
				if o.procs != nil && o.procs.on_timer != nil {
					o.procs.on_timer(o, entry.id, dt)
				}
			case ^Widget_System:
				if o.procs != nil && o.procs.on_timer != nil {
					ctx := system_context(ui)
					o.procs.on_timer(o, &ctx, entry.id, dt)
				}
			}
		},
	)
	if ui.quit_requested {
		return
	}

	now = clock_now_ns(ui.timers.clock)
	if frame_clock_next_wait_ms(&ui.frames, now) < 0 {
		return
	}
	hz: f32 = FALLBACK_REFRESH_HZ
	if ui.window.handle != nil {
		shown := window_is_shown(&ui.window)
		hz = window_refresh_hz(&ui.window) if shown else HIDDEN_HZ
	}
	frame_clock_set_refresh_hz(&ui.frames, hz)
	step.frame_ran = frame_clock_run(
		&ui.frames,
		now,
		ui,
		proc(data: rawptr, owner: Timer_Owner, time: Frame_Time) {
			ui := (^Ui)(data)
			if ui.quit_requested {
				return
			}
			ui_dispatch_begin(ui)
			defer ui_dispatch_end(ui)
			switch o in owner {
			case ^Controller:
				if o.procs != nil && o.procs.on_frame != nil {
					o.procs.on_frame(o, time)
				}
			case ^Widget_System:
				if o.procs != nil && o.procs.on_frame != nil {
					ctx := system_context(ui)
					o.procs.on_frame(o, &ctx, time)
				}
			}
		},
	)
}

@(private = "file")
ui_run_views :: proc(ui: ^Ui, step: ^Loop_Step) {
	ui_dispatch_begin(ui)
	defer ui_dispatch_end(ui)
	ui.models.in_present = true
	defer ui.models.in_present = false
	for watch in step.views {
		// skip those whose owner went away since
		alive := true
		switch owner in watch.owner {
		case ^Controller:
			alive = ui_has_controller(ui, owner)
		case Widget_Handle:
			alive = ui_widget(ui, owner) != nil
		}
		if alive {
			watch.callback.procedure(watch.callback.data)
		}
	}
}

@(private = "file")
ui_present :: proc(ui: ^Ui, step: ^Loop_Step) {
	ui_run_views(ui, step)
	swapped := false
	root := ui_root(ui)
	if step.pipeline_pass ||
	   (root != nil &&
			   (widget_is_tree_dirty(root) ||
					   widget_is_tree_layout_dirty(root) ||
					   ui.painted_theme != model_version(&ui.theme))) {
		swapped = pipeline_update_and_render(ui)
	} else {
		when ODIN_DEBUG {
			pipeline_check_missed_updates(ui)
		}
	}
	if step.frame_ran {
		waits :=
			swapped && ui.window.vsync_on && window_is_shown(&ui.window)
		frame_clock_end(&ui.frames, waits)
	}
}
