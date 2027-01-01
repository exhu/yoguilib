package yoguilib

// Controllers react to events and time, and write models.

// The callbacks of a controller; any of them may be nil.
Controller_Procs :: struct {
	// True consumes the event: older controllers and the bubble pass of the
	// widget systems do not get it.
	handle_event:       proc(c: ^Controller, ev: App_Event) -> bool,
	// Watched models committed. May commit derived models, which triggers
	// another convergence pass in the same step.
	on_models_changed:  proc(c: ^Controller),
	// A timer of this controller is due.
	on_timer:           proc(c: ^Controller, id: Timer_Id, dt: f32),
	// A frame requested with `controller_request_frame`.
	on_frame:           proc(c: ^Controller, time: Frame_Time),
	on_push:            proc(c: ^Controller),
	on_pop:             proc(c: ^Controller),
	// To drop references to the widget.
	on_widget_released: proc(c: ^Controller, widget: ^Widget),
	// Frees the controller; run after its removal, once no callback is
	// running.
	destroy:            proc(c: ^Controller),
}

// Embed it in the controller's struct and point `data` at that.
Controller :: struct {
	procs: ^Controller_Procs,
	data:  rawptr,
	// Set when pushed.
	ui:    ^Ui,
}

controller_start_timer :: proc(
	c: ^Controller,
	interval_ms: int,
	mode: Timer_Mode,
	loc := #caller_location,
) -> Timer_Id {
	assert(c.ui != nil, "controller was never pushed", loc)
	// a removed controller may be destroyed any time
	if !ui_has_controller(c.ui, c) {
		return INVALID_TIMER_ID
	}
	return timer_start(&c.ui.timers, c, interval_ms, mode, loc)
}

// Stops the timer and resets `id`.
controller_stop_timer :: proc(c: ^Controller, id: ^Timer_Id) {
	if c.ui != nil {
		timer_stop(&c.ui.timers, id^)
	}
	id^ = INVALID_TIMER_ID
}

// Requests one `on_frame` call, at most `max_fps` per second.
controller_request_frame :: proc(
	c: ^Controller,
	max_fps := DISPLAY_FPS,
	loc := #caller_location,
) {
	assert(c.ui != nil, "controller was never pushed", loc)
	if ui_has_controller(c.ui, c) {
		ui_request_frame(c.ui, c, max_fps, loc)
	}
}
