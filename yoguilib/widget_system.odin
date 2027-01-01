package yoguilib

// Widget systems implement generic widget behavior for the whole tree.

import "base:runtime"

import "render"

System_Phase :: enum u8 {
	// `handle_event`, after the controllers.
	Event,
	// `update`, on request.
	Update,
	Pre_Layout,
	Layout,
	Post_Layout,
	Render,
	// `handle_capture_event`, before the controllers.
	Capture,
}

System_Phases :: bit_set[System_Phase;u8]

System_Event_Result :: struct {
	consumed:              bool,
	// Run the widget pipeline in this step although no widget is dirty.
	request_pipeline_pass: bool,
}

System_Context :: struct {
	ui:       ^Ui,
	// Nil without a window, as are `root` (empty tree) and `renderer`.
	window:   ^Window,
	root:     ^Widget,
	renderer: ^render.Renderer,
	// The visible widgets, clipped and culled, and all not hidden ones (for
	// layout); of the last pipeline pass.
	visible:  []Visible_Widget,
	unclipped: []Visible_Widget,
	// Set by a pre layout system which changed the tree.
	unclipped_dirty: bool,
}

// The callbacks of a widget system; any of them may be nil.
Widget_System_Procs :: struct {
	on_register:          proc(s: ^Widget_System),
	on_unregister:        proc(s: ^Widget_System),
	on_window_closed:     proc(s: ^Widget_System, window: ^Window),
	on_widget_released:   proc(s: ^Widget_System, widget: ^Widget),
	// Before the controllers: consume only what must win over application
	// shortcuts.
	handle_capture_event: proc(
		s: ^Widget_System,
		ev: App_Event,
		ctx: ^System_Context,
	) -> System_Event_Result,
	// Events no controller consumed.
	handle_event:         proc(
		s: ^Widget_System,
		ev: App_Event,
		ctx: ^System_Context,
	) -> System_Event_Result,
	// The events this system posted with `system_post_event`; needs no phase.
	handle_system_event:  proc(
		s: ^Widget_System,
		data: System_Data,
		ctx: ^System_Context,
	) -> System_Event_Result,
	update:               proc(s: ^Widget_System, ctx: ^System_Context),
	// Watched models committed; true requests a pipeline pass.
	on_models_changed:    proc(
		s: ^Widget_System,
		ctx: ^System_Context,
	) -> bool,
	on_timer:             proc(
		s: ^Widget_System,
		ctx: ^System_Context,
		id: Timer_Id,
		dt: f32,
	),
	on_frame:             proc(
		s: ^Widget_System,
		ctx: ^System_Context,
		time: Frame_Time,
	),
	pre_layout:           proc(s: ^Widget_System, ctx: ^System_Context),
	layout:               proc(s: ^Widget_System, ctx: ^System_Context),
	post_layout:          proc(s: ^Widget_System, ctx: ^System_Context),
	render:               proc(s: ^Widget_System, ctx: ^System_Context),
	// Frees the system; run after unregistration, once no callback runs.
	destroy:              proc(s: ^Widget_System),
}

// Embed it in the system's struct and point `data` at that. Set `priority`,
// `capture_priority` and `phases` before registering.
Widget_System :: struct {
	procs:            ^Widget_System_Procs,
	data:             rawptr,
	// Lower runs earlier.
	priority:         int,
	// In the capture pass; `priority` when not set.
	capture_priority: Maybe(int),
	phases:           System_Phases,
	// Set while registered.
	ui:               ^Ui,
	// Registration number; 0 when not registered.
	serial:           u32,
	// Of a system installed on demand, see `system_free`.
	allocator:        runtime.Allocator,
}

// The `destroy` of a system allocated with `allocator`.
system_free :: proc(s: ^Widget_System) {
	free(s.data, s.allocator)
}

// The registered system with these procs, or nil.
ui_find_system :: proc(
	ui: ^Ui,
	procs: ^Widget_System_Procs,
) -> ^Widget_System {
	for s in ui.systems {
		if s.procs == procs {
			return s
		}
	}
	return nil
}

system_start_timer :: proc(
	s: ^Widget_System,
	interval_ms: int,
	mode: Timer_Mode,
	loc := #caller_location,
) -> Timer_Id {
	if s.ui == nil {
		return INVALID_TIMER_ID
	}
	return timer_start(&s.ui.timers, s, interval_ms, mode, loc)
}

// Stops the timer and resets `id`.
system_stop_timer :: proc(s: ^Widget_System, id: ^Timer_Id) {
	if s.ui != nil {
		timer_stop(&s.ui.timers, id^)
	}
	id^ = INVALID_TIMER_ID
}

// Requests one `on_frame` call, at most `max_fps` per second.
system_request_frame :: proc(
	s: ^Widget_System,
	max_fps := DISPLAY_FPS,
	loc := #caller_location,
) {
	if s.ui != nil {
		ui_request_frame(s.ui, s, max_fps, loc)
	}
}

// Sends an event for `widget` (may be zero) with `code` to this system's
// `handle_system_event`, in order with other events. Callable from any thread
// while the system stays registered.
system_post_event :: proc(
	s: ^Widget_System,
	widget: Widget_Handle,
	code: u32,
) {
	if s.ui != nil {
		ui_send_event(s.ui, {data = System_Data{s, s.serial, widget, code}})
	}
}
