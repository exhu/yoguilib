package yoguilib

// The UI system: owns the models, controllers, widget systems, widgets and the
// window. Everything but `ui_send_event` is for the main thread.

import "base:runtime"
import hm "core:container/handle_map"
import "core:slice"
import "core:strings"
import sdl "vendor:sdl3"

// Must not be moved or copied once initialized.
Ui :: struct {
	allocator:             runtime.Allocator,
	events:                Event_Registry,
	models:                Model_Store,
	bus:                   Message_Bus,
	timers:                Timer_Service,
	frames:                Frame_Clock,
	// Oldest first.
	controllers:           [dynamic]^Controller,
	in_transition:         bool,
	// In priority order.
	systems:               [dynamic]^Widget_System,
	last_system_serial:    u32,
	widgets:               hm.Dynamic_Handle_Map(Widget_Slot, Widget_Handle),
	root:                  Widget_Handle,
	// System models.
	settings:              Ui_Settings_Model,
	window_metrics:        Window_Metrics_Model,
	theme:                 Theme_Model,
	// Keyboard focus, written by the focus system.
	focused:               Widget_Handle,
	// Overlay layers, see `ui_layer`.
	layers:                [Layer_Kind]Widget_Handle,
	// Focused by keyboard or API, so that the focus shows.
	focus_visible:         bool,
	// The widget in captured viewport mode.
	captured:              Widget_Handle,
	// Set by the press system; the input and key systems report to it.
	press:                 ^Press_Hooks,
	input_contexts:        Input_Contexts,
	input_state:           Input_State_Model,
	cursor:                System_Cursor,
	cursors:               [System_Cursor]^sdl.Cursor,
	// Built-in widget systems.
	layout_system:         Widget_System,
	painter:               Painter_System,
	input_system:          Input_System,
	// Of the last pipeline pass, for painting and hit tests.
	visible:               [dynamic]Visible_Widget,
	unclipped:             [dynamic]Visible_Widget,
	// Theme version of the last painted frame.
	painted_theme:         u64,
	// Stands in for the system clipboard without a window; owned.
	clipboard:             string,
	// Saved after the next rendered frame; owned.
	screenshot_path:       string,
	// Debug builds: finds changes without `widget_update`.
	checker:               Update_Checker,
	// Zero when headless or before `ui_run`.
	window:                Window,
	// Of the window `ui_run` opens; no window when the size is 0.
	title:                 string,
	initial_width:         int,
	initial_height:        int,
	sdl_input:             Sdl_Input,
	fullscreen:            bool,
	// Of the application, see `ui_set_units_scaling`; 0 is 1.
	units_scaling:         f32,
	// Keyboard, mouse and gamepad events skip the controllers (a modal
	// dialog).
	input_blocked:         bool,
	quit_requested:        bool,
	pending_system_update: bool,
	// Nesting of running callbacks; removals are completed at 0.
	dispatch_depth:        int,
	released:              [dynamic]^Widget,
	dead_controllers:      [dynamic]^Controller,
	dead_systems:          [dynamic]^Widget_System,
}

// A UI whose window is opened by `ui_run`.
ui_init :: proc(
	ui: ^Ui,
	title: string,
	width, height: int,
	allocator := context.allocator,
	loc := #caller_location,
) {
	assert(width > 0 && height > 0, "window dimensions must be > 0", loc)
	ui_init_headless(ui, allocator, loc)
	ui.title = strings.clone(title, allocator, loc)
	ui.initial_width = width
	ui.initial_height = height
}

// A UI without a window, for tests: drive it with `ui_run_queued_events`.
ui_init_headless :: proc(
	ui: ^Ui,
	allocator := context.allocator,
	loc := #caller_location,
) {
	ui^ = {
		allocator = allocator,
	}
	event_registry_init(&ui.events, allocator, loc)
	model_store_init(&ui.models, allocator, loc)
	bus_init(&ui.bus, allocator, loc)
	timer_service_init(&ui.timers, allocator, loc)
	frame_clock_init(&ui.frames, allocator, loc)
	ui.controllers = make([dynamic]^Controller, 0, 4, allocator, loc)
	ui.systems = make([dynamic]^Widget_System, 0, 32, allocator, loc)
	ui.visible = make([dynamic]Visible_Widget, allocator, loc)
	ui.unclipped = make([dynamic]Visible_Widget, allocator, loc)
	update_checker_init(&ui.checker, allocator, loc)
	ui.released = make([dynamic]^Widget, 0, 0, allocator, loc)
	ui.dead_controllers = make([dynamic]^Controller, 0, 0, allocator, loc)
	ui.dead_systems = make([dynamic]^Widget_System, 0, 0, allocator, loc)
	hm.dynamic_init(&ui.widgets, allocator)

	ui.window_metrics.metrics = {
		pixel_scaling   = 1,
		display_scaling = 1,
		units_scaling   = 1,
	}
	model_register_system(
		&ui.models,
		&ui.settings,
		model_destroy_none,
		loc = loc,
	)
	model_register_system(
		&ui.models,
		&ui.window_metrics,
		model_destroy_none,
		loc = loc,
	)
	model_register_system(
		&ui.models,
		&ui.theme,
		model_destroy_none,
		loc = loc,
	)
	input_contexts_init(&ui.input_contexts)
	model_register_system(
		&ui.models,
		&ui.input_state,
		model_destroy_none,
		loc = loc,
	)

	layout_system_init(&ui.layout_system)
	painter_system_init(&ui.painter)
	input_system_init(&ui.input_system, allocator)
	ui_register_system(ui, &ui.layout_system, loc)
	ui_register_system(ui, &ui.painter, loc)
	ui_register_system(ui, &ui.input_system, loc)
}

// Pops the controllers, disposes the models, destroys the systems and frees
// the widgets.
ui_destroy :: proc(ui: ^Ui) {
	ui_pop_all_controllers(ui)
	model_store_dispose_all(&ui.models)
	for len(ui.systems) > 0 {
		ui_unregister_system(ui, ui.systems[len(ui.systems) - 1])
	}
	it := hm.iterator_make(&ui.widgets)
	for slot, _ in hm.iterate(&it) {
		widget_destroy(ui, slot.widget)
	}
	hm.dynamic_destroy(&ui.widgets)
	model_store_destroy(&ui.models)
	event_registry_destroy(&ui.events)
	bus_destroy(&ui.bus)
	timer_service_destroy(&ui.timers)
	frame_clock_destroy(&ui.frames)
	ui_destroy_cursors(ui)
	delete(ui.controllers)
	delete(ui.systems)
	delete(ui.released)
	delete(ui.dead_controllers)
	delete(ui.dead_systems)
	delete(ui.title, ui.allocator)
	delete(ui.clipboard, ui.allocator)
	delete(ui.screenshot_path, ui.allocator)
	delete(ui.visible)
	delete(ui.unclipped)
	update_checker_destroy(&ui.checker)
	ui^ = {}
}

// Queues an event and takes it over; callable from any thread.
ui_send_event :: proc(ui: ^Ui, ev: App_Event) {
	bus_send(&ui.bus, ev)
}

// Ends the loop after the running callback; the rest of the step is skipped.
ui_request_quit :: proc(ui: ^Ui) {
	ui.quit_requested = true
}

// Runs the `.Update` systems in the next flush, without waking controllers.
ui_request_system_update :: proc(ui: ^Ui) {
	ui.pending_system_update = true
}

// Puts text on the system clipboard; without a window it stays in the `Ui`.
ui_set_clipboard :: proc(ui: ^Ui, text: string, loc := #caller_location) {
	if ui.window.handle == nil {
		// cloned first: `text` may be the old one
		copied := strings.clone(text, ui.allocator, loc)
		delete(ui.clipboard, ui.allocator)
		ui.clipboard = copied
		return
	}
	ctext := strings.clone_to_cstring(text, context.temp_allocator)
	if !sdl.SetClipboardText(ctext) {
		sdl.Log("yoguilib: cannot set the clipboard: %s", sdl.GetError())
	}
}

// A copy of the clipboard text, empty if it holds none.
ui_clipboard :: proc(
	ui: ^Ui,
	allocator := context.temp_allocator,
	loc := #caller_location,
) -> string {
	if ui.window.handle == nil {
		return strings.clone(ui.clipboard, allocator, loc)
	}
	text := sdl.GetClipboardText()
	defer sdl.free(text)
	return strings.clone_from_cstring(cstring(text), allocator, loc)
}

// Saves the next rendered frame as a PNG file at `path`. Does not cause a
// frame by itself.
ui_request_screenshot :: proc(
	ui: ^Ui,
	path: string,
	loc := #caller_location,
) {
	delete(ui.screenshot_path, ui.allocator)
	ui.screenshot_path = strings.clone(path, ui.allocator, loc)
}

// Replaces the clock of timers and frames.
ui_set_clock :: proc(ui: ^Ui, clock: Clock) {
	ui.timers.clock = clock
}

ui_request_frame :: proc(
	ui: ^Ui,
	owner: Timer_Owner,
	max_fps := DISPLAY_FPS,
	loc := #caller_location,
) {
	now := clock_now_ns(ui.timers.clock)
	frame_clock_request(&ui.frames, owner, max_fps, now, loc)
}

// The root widget, or nil.
ui_root :: proc(ui: ^Ui) -> ^Widget {
	return ui_widget(ui, ui.root)
}

ui_set_root :: proc(ui: ^Ui, w: ^Widget) {
	ui.root = w.handle if w != nil else {}
	if w != nil {
		widget_update(w, .All)
	}
}

ui_set_fullscreen :: proc(ui: ^Ui, enabled: bool) {
	ui.fullscreen = enabled
	if ui.window.handle != nil {
		sdl.SetWindowFullscreen(ui.window.handle, enabled)
	}
	ui_sync_window_metrics(ui)
}

// Scales the UI on top of the display scaling, also of a window opened
// later.
ui_set_units_scaling :: proc(ui: ^Ui, scaling: f32) {
	ui.units_scaling = scaling
	if ui.window.handle == nil {
		return
	}
	window_set_units_scaling(&ui.window, scaling)
	// relayouts as a display scale change does (window id 0: the main one)
	ui_send_event(
		ui,
		{
			data = Window_Data {
				kind = .Display_Scale_Changed,
				scale = ui.window.display_scaling,
			},
		},
	)
}

ui_sync_window_metrics :: proc(ui: ^Ui) {
	if ui.models.in_present {
		return
	}
	metrics := Window_Metrics {
		pixel_scaling   = 1,
		display_scaling = 1,
		units_scaling   = 1,
		fullscreen      = ui.fullscreen,
	}
	if ui.window.handle != nil {
		metrics = window_metrics(&ui.window, ui.fullscreen)
	}
	window_metrics_sync(&ui.window_metrics, metrics)
}

// Adds `c` as the newest controller and calls `on_push`.
ui_push_controller :: proc(
	ui: ^Ui,
	c: ^Controller,
	loc := #caller_location,
) {
	assert(c != nil, "controller must not be nil", loc)
	assert(!ui.in_transition, "re-entrant controller push or pop", loc)
	assert(!ui_has_controller(ui, c), "controller already pushed", loc)
	ui_dispatch_begin(ui)
	defer ui_dispatch_end(ui)
	c.ui = ui
	remove_value(&ui.dead_controllers, c)
	append(&ui.controllers, c, loc)
	if c.procs != nil && c.procs.on_push != nil {
		ui.in_transition = true
		defer ui.in_transition = false
		c.procs.on_push(c)
	}
}

// Removes the newest controller.
ui_pop_controller :: proc(ui: ^Ui) {
	if len(ui.controllers) > 0 {
		ui_remove_controller(ui, ui.controllers[len(ui.controllers) - 1])
	}
}

// Stops the timers of `c`, calls `on_pop`, then drops its frame request,
// models and watches; its `destroy` runs once no callback is running. False
// if it is not pushed.
ui_remove_controller :: proc(
	ui: ^Ui,
	c: ^Controller,
	loc := #caller_location,
) -> bool {
	assert(c != nil, "controller must not be nil", loc)
	assert(!ui.in_transition, "re-entrant controller push or pop", loc)
	if !ui_has_controller(ui, c) {
		return false
	}
	ui_dispatch_begin(ui)
	defer ui_dispatch_end(ui)
	timer_stop_owner(&ui.timers, c)
	remove_value(&ui.controllers, c)
	if c.procs != nil && c.procs.on_pop != nil {
		ui.in_transition = true
		defer ui.in_transition = false
		c.procs.on_pop(c)
	}
	frame_clock_cancel(&ui.frames, c)
	model_store_on_controller_removed(&ui.models, c)
	append(&ui.dead_controllers, c)
	return true
}

ui_has_controller :: proc(ui: ^Ui, c: ^Controller) -> bool {
	return slice.contains(ui.controllers[:], c)
}

ui_pop_all_controllers :: proc(ui: ^Ui) {
	for len(ui.controllers) > 0 {
		ui_pop_controller(ui)
	}
}

// The controllers, oldest first, in the temporary allocator, so that
// callbacks may push and remove.
controllers_snapshot :: proc(ui: ^Ui) -> []^Controller {
	return slice.clone(ui.controllers[:], context.temp_allocator)
}

// Brackets a running callback: what it removes stays valid until the
// outermost one ends.
ui_dispatch_begin :: proc(ui: ^Ui) {
	ui.dispatch_depth += 1
	ui.models.defer_frees += 1
}

ui_dispatch_end :: proc(ui: ^Ui) {
	if ui.dispatch_depth == 1 {
		// still nested, so that what the teardown removes is queued here
		ui_complete_removals(ui)
	}
	ui.dispatch_depth -= 1
	ui.models.defer_frees -= 1
	if ui.models.defer_frees == 0 {
		model_store_flush_dead(&ui.models)
	}
}

@(private = "file")
ui_complete_removals :: proc(ui: ^Ui) {
	for {
		if len(ui.released) > 0 {
			w := ui.released[0]
			ordered_remove(&ui.released, 0)
			widget_teardown(ui, w)
		} else if len(ui.dead_controllers) > 0 {
			c := pop(&ui.dead_controllers)
			if c.procs != nil && c.procs.destroy != nil {
				c.procs.destroy(c)
			}
		} else if len(ui.dead_systems) > 0 {
			s := pop(&ui.dead_systems)
			if s.procs != nil && s.procs.destroy != nil {
				s.procs.destroy(s)
			}
		} else {
			break
		}
	}
}
