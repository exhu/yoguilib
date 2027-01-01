package tests

// The event loop of a headless `Ui`.

import "core:testing"

import yg "../yoguilib"

Log :: [dynamic]string

// A controller recording its calls; `on` is run after recording.
Probe :: struct {
	using controller: yg.Controller,
	name:             string,
	log:              ^Log,
	events:           [dynamic]yg.Event_Data,
	consume:          bool,
	models_calls:     int,
	timer_calls:      int,
	frame_calls:      int,
	destroyed:        int,
	released:         int,
	on:               proc(p: ^Probe, what: Hook),
	data_ptr:         rawptr,
}

Hook :: enum {
	Event,
	Models,
	Timer,
	Frame,
	Push,
	Pop,
}

@(private = "file")
probe_hook :: proc(c: ^yg.Controller, what: Hook) -> ^Probe {
	p := (^Probe)(c.data)
	if p.on != nil {
		p.on(p, what)
	}
	return p
}

@(private = "file", rodata)
PROBE_PROCS := yg.Controller_Procs {
	handle_event = proc(c: ^yg.Controller, ev: yg.App_Event) -> bool {
		p := (^Probe)(c.data)
		append(&p.events, ev.data)
		if p.log != nil {
			append(p.log, p.name)
		}
		probe_hook(c, .Event)
		return p.consume
	},
	on_models_changed = proc(c: ^yg.Controller) {
		p := (^Probe)(c.data)
		p.models_calls += 1
		if p.log != nil {
			append(p.log, p.name)
		}
		probe_hook(c, .Models)
	},
	on_timer = proc(c: ^yg.Controller, id: yg.Timer_Id, dt: f32) {
		(^Probe)(c.data).timer_calls += 1
		probe_hook(c, .Timer)
	},
	on_frame = proc(c: ^yg.Controller, time: yg.Frame_Time) {
		(^Probe)(c.data).frame_calls += 1
		probe_hook(c, .Frame)
	},
	on_push = proc(c: ^yg.Controller) {
		probe_hook(c, .Push)
	},
	on_pop = proc(c: ^yg.Controller) {
		p := (^Probe)(c.data)
		if p.log != nil {
			append(p.log, p.name)
		}
		probe_hook(c, .Pop)
	},
	on_widget_released = proc(c: ^yg.Controller, w: ^yg.Widget) {
		p := (^Probe)(c.data)
		p.released += 1
		if p.log != nil {
			append(p.log, w.name)
		}
	},
	destroy = proc(c: ^yg.Controller) {
		(^Probe)(c.data).destroyed += 1
	},
}

probe_init :: proc(p: ^Probe, name := "", log: ^Log = nil) {
	p^ = {
		procs = &PROBE_PROCS,
		name  = name,
		log   = log,
	}
	p.data = p
}

@(private = "file")
Spy :: struct {
	using system:   yg.Widget_System,
	name:           string,
	log:            ^Log,
	consume:        bool,
	pass:           bool,
	updates:        int,
	models_calls:   int,
	timer_calls:    int,
	frame_calls:    int,
	unregistered:   int,
	destroyed:      int,
	received:       [dynamic]yg.System_Data,
	unregister_self: bool,
}

@(private = "file")
spy_log :: proc(s: ^yg.Widget_System, what: string) -> ^Spy {
	spy := (^Spy)(s.data)
	if spy.log != nil {
		append(spy.log, what)
	}
	return spy
}

@(private = "file", rodata)
SPY_PROCS := yg.Widget_System_Procs {
	handle_capture_event = proc(
		s: ^yg.Widget_System,
		ev: yg.App_Event,
		ctx: ^yg.System_Context,
	) -> yg.System_Event_Result {
		spy := spy_log(s, (^Spy)(s.data).name)
		return {spy.consume, spy.pass}
	},
	handle_event = proc(
		s: ^yg.Widget_System,
		ev: yg.App_Event,
		ctx: ^yg.System_Context,
	) -> yg.System_Event_Result {
		spy := spy_log(s, (^Spy)(s.data).name)
		return {spy.consume, spy.pass}
	},
	handle_system_event = proc(
		s: ^yg.Widget_System,
		data: yg.System_Data,
		ctx: ^yg.System_Context,
	) -> yg.System_Event_Result {
		append(&(^Spy)(s.data).received, data)
		return {consumed = true}
	},
	update = proc(s: ^yg.Widget_System, ctx: ^yg.System_Context) {
		(^Spy)(s.data).updates += 1
	},
	on_models_changed = proc(
		s: ^yg.Widget_System,
		ctx: ^yg.System_Context,
	) -> bool {
		spy := (^Spy)(s.data)
		spy.models_calls += 1
		return spy.pass
	},
	on_timer = proc(
		s: ^yg.Widget_System,
		ctx: ^yg.System_Context,
		id: yg.Timer_Id,
		dt: f32,
	) {
		spy := (^Spy)(s.data)
		spy.timer_calls += 1
		if spy.unregister_self {
			yg.ui_unregister_system(ctx.ui, s)
		}
	},
	on_frame = proc(
		s: ^yg.Widget_System,
		ctx: ^yg.System_Context,
		time: yg.Frame_Time,
	) {
		(^Spy)(s.data).frame_calls += 1
	},
	on_unregister = proc(s: ^yg.Widget_System) {
		(^Spy)(s.data).unregistered += 1
	},
	destroy = proc(s: ^yg.Widget_System) {
		(^Spy)(s.data).destroyed += 1
	},
}

@(private = "file")
spy_init :: proc(
	s: ^Spy,
	name := "",
	log: ^Log = nil,
	phases: yg.System_Phases = {},
	priority := 0,
) {
	s^ = {
		procs = &SPY_PROCS,
		name = name,
		log = log,
		phases = phases,
		priority = priority,
	}
	s.data = s
}

@(private = "file")
Number :: struct {
	using model: yg.Model,
	value:       int,
}

@(private = "file")
set :: proc(h: yg.Model_Handle(Number), value: int) {
	yg.handle_edit(h).value = value
	yg.handle_commit(h)
}

@(private = "file")
count_calls :: proc(count: ^int) -> yg.View_Callback {
	return {
		procedure = proc(data: rawptr) {(^int)(data)^ += 1},
		data = count,
	}
}

@(private = "file")
user_event :: proc(id := 1) -> yg.App_Event {
	return {data = yg.User_Data{id = yg.Event_Id(id)}}
}

@(private = "file")
expect_log :: proc(
	t: ^testing.T,
	log: ^Log,
	want: []string,
	loc := #caller_location,
) {
	same := len(log) == len(want)
	if same {
		for entry, i in log {
			same &&= entry == want[i]
		}
	}
	testing.expectf(t, same, "log %v, want %v", log^, want, loc = loc)
	clear(log)
}

// capture -> controllers newest first -> bubble
@(test)
test_dispatch_order :: proc(t: ^testing.T) {
	ui: yg.Ui
	yg.ui_init_headless(&ui)
	defer yg.ui_destroy(&ui)
	log: Log
	defer delete(log)
	capture, bubble, late_capture: Spy
	spy_init(&capture, "capture", &log, {.Capture})
	spy_init(&bubble, "bubble", &log, {.Event})
	// registered with a lower priority but captured last
	spy_init(&late_capture, "late", &log, {.Capture}, -5)
	late_capture.capture_priority = 5
	yg.ui_register_system(&ui, &capture)
	yg.ui_register_system(&ui, &bubble)
	yg.ui_register_system(&ui, &late_capture)
	yg.ui_register_system(&ui, &late_capture)
	// after the three built in systems
	testing.expect_value(t, len(ui.systems), 6)
	older, newer: Probe
	probe_init(&older, "older", &log)
	probe_init(&newer, "newer", &log)
	defer delete(older.events)
	defer delete(newer.events)
	yg.ui_push_controller(&ui, &older)
	yg.ui_push_controller(&ui, &newer)

	yg.ui_dispatch_event(&ui, user_event())
	expect_log(
		t,
		&log,
		{"capture", "late", "newer", "older", "bubble"},
	)
	newer.consume = true
	yg.ui_dispatch_event(&ui, user_event())
	expect_log(t, &log, {"capture", "late", "newer"})
	capture.consume = true
	yg.ui_dispatch_event(&ui, user_event())
	expect_log(t, &log, {"capture"})
	clear(&ui.controllers)
}

@(test)
test_dispatch_blocked_input :: proc(t: ^testing.T) {
	ui: yg.Ui
	yg.ui_init_headless(&ui)
	defer yg.ui_destroy(&ui)
	c: Probe
	probe_init(&c)
	defer delete(c.events)
	yg.ui_push_controller(&ui, &c)
	ui.input_blocked = true

	yg.ui_dispatch_event(&ui, {data = yg.Key_Data{down = true}})
	yg.ui_dispatch_event(&ui, {data = yg.Mouse_Motion_Data{}})
	yg.ui_dispatch_event(&ui, {data = yg.Gamepad_Button_Data{}})
	testing.expect_value(t, len(c.events), 0)
	yg.ui_dispatch_event(&ui, {data = yg.View_Data{}})
	yg.ui_dispatch_event(&ui, user_event())
	yg.ui_dispatch_event(&ui, {data = yg.Window_Data{kind = .Redraw}})
	testing.expect_value(t, len(c.events), 3)
	yg.ui_remove_controller(&ui, &c)
}

@(test)
test_quit_events :: proc(t: ^testing.T) {
	ui: yg.Ui
	yg.ui_init_headless(&ui)
	defer yg.ui_destroy(&ui)
	c: Probe
	probe_init(&c)
	defer delete(c.events)
	yg.ui_push_controller(&ui, &c)
	quits := []yg.Event_Data {
		yg.Window_Data{kind = .Close},
		yg.Quit_Data{},
	}
	for data in quits {
		c.consume = true
		yg.ui_dispatch_event(&ui, {data = data})
		testing.expect(t, !ui.quit_requested)
		c.consume = false
		yg.ui_dispatch_event(&ui, {data = data})
		testing.expect(t, ui.quit_requested)
		ui.quit_requested = false
	}
	// the rest of the queue stays
	yg.ui_send_event(&ui, {data = yg.Quit_Data{}})
	yg.ui_send_event(&ui, user_event())
	clear(&c.events)
	testing.expect(t, !yg.ui_run_queued_events(&ui))
	testing.expect_value(t, len(c.events), 1)
	testing.expect(t, !yg.ui_step(&ui))
	ui.quit_requested = false
	yg.ui_remove_controller(&ui, &c)
}

// `ui_request_quit` skips everything after the running callback.
@(test)
test_quit_from_callbacks :: proc(t: ^testing.T) {
	for value in ([]Hook{.Event, .Models, .Timer, .Frame}) {
		stop := value
		ui: yg.Ui
		yg.ui_init_headless(&ui)
		clock := Fake_Clock{1_000_000_000}
		yg.ui_set_clock(&ui, fake_clock(&clock))
		older, quitter: Probe
		probe_init(&older)
		probe_init(&quitter)
		quitter.data_ptr = &stop
		quitter.on = proc(p: ^Probe, what: Hook) {
			if what == (^Hook)(p.data_ptr)^ {
				yg.ui_request_quit(p.ui)
			}
		}
		yg.ui_push_controller(&ui, &older)
		yg.ui_push_controller(&ui, &quitter)
		model := yg.model_create_shared(&ui.models, Number)
		views := 0
		yg.model_watch_controller(&ui.models, model.slot, &older)
		yg.model_watch_controller(&ui.models, model.slot, &quitter)
		yg.model_watch_system_view(
			&ui.models,
			model.slot,
			count_calls(&views),
		)
		if stop == .Event {
			yg.ui_send_event(&ui, user_event())
		}
		if stop == .Models {
			set(model, 1)
		}
		yg.controller_start_timer(&quitter, 10, .One_Shot)
		yg.controller_start_timer(&quitter, 10, .One_Shot)
		yg.controller_request_frame(&older)
		yg.controller_request_frame(&quitter)
		clock.now += 20_000_000

		testing.expect(t, !yg.ui_step(&ui))
		testing.expect_value(t, len(older.events), 0)
		testing.expect_value(t, older.models_calls, 0)
		testing.expect_value(t, views, 0)
		#partial switch stop {
		case .Event, .Models:
			testing.expect_value(t, quitter.timer_calls, 0)
			testing.expect_value(t, older.frame_calls, 0)
		case .Timer:
			testing.expect_value(t, quitter.timer_calls, 1)
			testing.expect_value(t, older.frame_calls, 0)
		case .Frame:
			testing.expect_value(t, older.frame_calls, 1)
			testing.expect_value(t, quitter.frame_calls, 1)
		}
		delete(quitter.events)
		delete(older.events)
		yg.ui_destroy(&ui)
	}
}

// Timers fire in the loop; models they commit converge in the same step.
@(test)
test_timers_and_frames_converge :: proc(t: ^testing.T) {
	ui: yg.Ui
	yg.ui_init_headless(&ui)
	defer yg.ui_destroy(&ui)
	clock := Fake_Clock{1_000_000_000}
	yg.ui_set_clock(&ui, fake_clock(&clock))
	model := yg.model_create_shared(&ui.models, Number)
	producer, observer: Probe
	probe_init(&producer)
	probe_init(&observer)
	producer.data_ptr = &model
	producer.on = proc(p: ^Probe, what: Hook) {
		if what == .Timer || what == .Frame {
			h := (^yg.Model_Handle(Number))(p.data_ptr)^
			set(h, h.model.value + 1)
		}
	}
	system: Spy
	spy_init(&system)
	yg.ui_push_controller(&ui, &producer)
	yg.ui_push_controller(&ui, &observer)
	yg.ui_register_system(&ui, &system)
	views := 0
	yg.model_watch_controller(&ui.models, model.slot, &observer)
	yg.model_watch_system(&ui.models, model.slot, &system)
	yg.model_watch_system_view(&ui.models, model.slot, count_calls(&views))

	testing.expect_value(t, yg.ui_next_wait_ms(&ui), -1)
	yg.controller_start_timer(&producer, 16, .One_Shot)
	yg.system_start_timer(&system, 16, .One_Shot)
	testing.expect_value(t, yg.ui_next_wait_ms(&ui), 16)
	clock.now += 16_000_000
	testing.expect(t, yg.ui_step(&ui))
	testing.expect_value(t, producer.timer_calls, 1)
	testing.expect_value(t, system.timer_calls, 1)
	testing.expect_value(t, observer.models_calls, 1)
	testing.expect_value(t, system.models_calls, 1)
	testing.expect_value(t, views, 1)

	yg.controller_request_frame(&producer)
	yg.system_request_frame(&system)
	testing.expect_value(t, yg.ui_next_wait_ms(&ui), 0)
	clock.now += 16_000_000
	testing.expect(t, yg.ui_step(&ui))
	testing.expect_value(t, producer.frame_calls, 1)
	testing.expect_value(t, system.frame_calls, 1)
	testing.expect_value(t, observer.models_calls, 2)
	testing.expect_value(t, views, 2)
	testing.expect_value(t, yg.ui_next_wait_ms(&ui), -1)
	yg.ui_pop_all_controllers(&ui)
}

// A due timer ends the draining of a long queue; a step takes at most 256.
@(test)
test_event_limits :: proc(t: ^testing.T) {
	ui: yg.Ui
	yg.ui_init_headless(&ui)
	defer yg.ui_destroy(&ui)
	clock := Fake_Clock{1_000_000_000}
	yg.ui_set_clock(&ui, fake_clock(&clock))
	c: Probe
	probe_init(&c)
	defer delete(c.events)
	yg.ui_push_controller(&ui, &c)
	for i in 0 ..< 300 {
		yg.ui_send_event(&ui, {data = yg.Mouse_Motion_Data{x = f32(i)}})
	}
	testing.expect(t, yg.ui_step(&ui))
	testing.expect_value(t, len(c.events), 256)
	yg.controller_start_timer(&c, 1, .One_Shot)
	clock.now += 2_000_000
	testing.expect(t, yg.ui_step(&ui))
	testing.expect_value(t, len(c.events), 257)
	testing.expect_value(t, c.timer_calls, 1)
	testing.expect(t, yg.ui_run_queued_events(&ui))
	testing.expect_value(t, len(c.events), 300)
	testing.expect(t, !yg.ui_has_pending_work(&ui))
	yg.ui_pop_all_controllers(&ui)
}

@(test)
test_system_update_and_idle :: proc(t: ^testing.T) {
	ui: yg.Ui
	yg.ui_init_headless(&ui)
	defer yg.ui_destroy(&ui)
	system: Spy
	spy_init(&system, phases = {.Update})
	yg.ui_register_system(&ui, &system)
	c: Probe
	probe_init(&c)
	yg.ui_push_controller(&ui, &c)

	testing.expect_value(t, yg.ui_next_wait_ms(&ui), -1)
	yg.ui_request_system_update(&ui)
	testing.expect_value(t, yg.ui_next_wait_ms(&ui), 0)
	testing.expect(t, yg.ui_has_pending_work(&ui))
	testing.expect(t, yg.ui_step(&ui))
	testing.expect(t, system.updates == 1 && c.models_calls == 0)
	testing.expect_value(t, yg.ui_next_wait_ms(&ui), -1)

	model := yg.model_create_shared(&ui.models, Number)
	set(model, 1)
	testing.expect_value(t, yg.ui_next_wait_ms(&ui), 0)
	testing.expect(t, yg.ui_step(&ui))
	testing.expect_value(t, yg.ui_next_wait_ms(&ui), -1)
	yg.ui_pop_all_controllers(&ui)
}

// Only watchers wake; a chain converges in one step with one view callback.
@(test)
test_convergence_chain :: proc(t: ^testing.T) {
	Forward :: struct {
		src, dst: yg.Model_Handle(Number),
	}
	ui: yg.Ui
	yg.ui_init_headless(&ui)
	defer yg.ui_destroy(&ui)
	s := &ui.models
	m1 := yg.model_create_shared(s, Number)
	m2 := yg.model_create_shared(s, Number)
	m3 := yg.model_create_shared(s, Number)
	forwards := [2]Forward{{m1, m2}, {m2, m3}}
	a, b, idle: Probe
	for p, i in ([]^Probe{&a, &b}) {
		probe_init(p)
		p.data_ptr = &forwards[i]
		p.on = proc(p: ^Probe, what: Hook) {
			if what == .Models {
				f := (^Forward)(p.data_ptr)
				set(f.dst, f.src.model.value + 1)
			}
		}
		yg.ui_push_controller(&ui, p)
	}
	probe_init(&idle)
	yg.ui_push_controller(&ui, &idle)
	yg.model_watch_controller(s, m1.slot, &a)
	yg.model_watch_controller(s, m2.slot, &b)
	views := 0
	callback := count_calls(&views)
	yg.model_watch_system_view(s, m1.slot, callback)
	yg.model_watch_system_view(s, m3.slot, callback)

	set(m1, 10)
	testing.expect(t, yg.ui_step(&ui))
	testing.expect_value(t, a.models_calls, 1)
	testing.expect_value(t, b.models_calls, 1)
	testing.expect_value(t, idle.models_calls, 0)
	testing.expect_value(t, m3.model.value, 12)
	testing.expect_value(t, views, 1)
	yg.ui_pop_all_controllers(&ui)
}

@(test)
test_models_before_the_loop :: proc(t: ^testing.T) {
	ui: yg.Ui
	yg.ui_init_headless(&ui)
	defer yg.ui_destroy(&ui)
	model := yg.model_create_shared(&ui.models, Number)
	views := 0
	yg.model_watch_system_view(&ui.models, model.slot, count_calls(&views))
	yg.ui_flush_initial_models(&ui)
	testing.expect_value(t, views, 0)
	set(model, 1)
	yg.ui_flush_initial_models(&ui)
	testing.expect_value(t, views, 1)
}

// Callbacks of owners which went away in the same step are skipped.
@(test)
test_stale_views :: proc(t: ^testing.T) {
	Targets :: struct {
		widget:     ^yg.Widget,
		controller: ^yg.Controller,
	}
	ui: yg.Ui
	yg.ui_init_headless(&ui)
	defer yg.ui_destroy(&ui)
	s := &ui.models
	m1 := yg.model_create_shared(s, Number)
	m2 := yg.model_create_shared(s, Number)
	owned, remover: Probe
	probe_init(&owned)
	probe_init(&remover)
	yg.ui_push_controller(&ui, &owned)
	yg.ui_push_controller(&ui, &remover)
	w := yg.widget_create(&ui)
	targets := Targets{w, &owned}
	remover.data_ptr = &targets
	remover.on = proc(p: ^Probe, what: Hook) {
		if what == .Models {
			targets := (^Targets)(p.data_ptr)
			yg.ui_release_widget(p.ui, targets.widget)
			yg.ui_remove_controller(p.ui, targets.controller)
		}
	}
	dedup, stale_widget, stale_controller := 0, 0, 0
	callback := count_calls(&dedup)
	yg.model_watch_system_view(s, m1.slot, callback)
	yg.model_watch_system_view(s, m2.slot, callback)
	yg.model_watch_widget_view(
		s,
		m1.slot,
		w.handle,
		count_calls(&stale_widget),
	)
	yg.model_watch_controller_view(
		s,
		m1.slot,
		&owned,
		count_calls(&stale_controller),
	)
	yg.model_watch_controller(s, m1.slot, &remover)
	set(m1, 1)
	set(m2, 2)
	testing.expect(t, yg.ui_step(&ui))
	testing.expect_value(t, dedup, 1)
	testing.expect_value(t, stale_widget, 0)
	testing.expect_value(t, stale_controller, 0)
	testing.expect_value(t, owned.destroyed, 1)
	yg.ui_pop_all_controllers(&ui)
}

@(test)
test_controller_removal :: proc(t: ^testing.T) {
	ui: yg.Ui
	yg.ui_init_headless(&ui)
	defer yg.ui_destroy(&ui)
	s := &ui.models
	log: Log
	defer delete(log)
	c1, c2, c3, absent: Probe
	probe_init(&c1, "c1", &log)
	probe_init(&c2, "c2", &log)
	probe_init(&c3, "c3", &log)
	probe_init(&absent, "absent", &log)
	yg.ui_push_controller(&ui, &c1)
	yg.ui_push_controller(&ui, &c2)
	yg.ui_push_controller(&ui, &c3)
	shared := yg.model_create_shared(s, Number)
	of1 := yg.model_create_for_controller(s, &c1, Number)
	of2 := yg.model_create_for_controller(s, &c2, Number)
	of3 := yg.model_create_for_controller(s, &c3, Number)
	for c in ([]^yg.Controller{&c1, &c2, &c3}) {
		yg.model_watch_controller(s, shared.slot, c)
	}
	timer := yg.controller_start_timer(&c2, 50, .Repeat)
	yg.controller_request_frame(&c2)

	testing.expect(t, !yg.ui_remove_controller(&ui, &absent))
	testing.expect_value(t, len(ui.controllers), 3)
	testing.expect(t, yg.ui_remove_controller(&ui, &c2))
	testing.expect(t, !yg.ui_has_controller(&ui, &c2))
	testing.expect(t, !yg.timer_is_active(&ui.timers, timer))
	testing.expect(t, !yg.frame_clock_is_requested(&ui.frames, &c2))
	testing.expect(t, !yg.handle_is_alive(of2))
	testing.expect(t, yg.handle_is_alive(of1) && yg.handle_is_alive(of3))
	testing.expect_value(t, c2.destroyed, 1)
	expect_log(t, &log, {"c2"})
	testing.expect(
		t,
		ui.controllers[0] == &c1 && ui.controllers[1] == &c3,
	)

	set(shared, 1)
	testing.expect(t, yg.ui_step(&ui))
	expect_log(t, &log, {"c3", "c1"})

	testing.expect(t, yg.ui_remove_controller(&ui, &c1))
	testing.expect(t, !yg.handle_is_alive(of1))
	yg.ui_pop_controller(&ui)
	yg.ui_pop_controller(&ui)
	testing.expect(t, !yg.handle_is_alive(of3))
	expect_log(t, &log, {"c1", "c3"})
}

// Removing itself, and releasing widgets, from inside callbacks: everything
// stays usable until the callback returns.
@(test)
test_removal_inside_callbacks :: proc(t: ^testing.T) {
	State :: struct {
		t:      ^testing.T,
		widget: ^yg.Widget,
		model:  yg.Model_Handle(Number),
	}
	ui: yg.Ui
	yg.ui_init_headless(&ui)
	defer yg.ui_destroy(&ui)
	log: Log
	defer delete(log)
	c: Probe
	probe_init(&c, "c", &log)
	defer delete(c.events)
	yg.ui_push_controller(&ui, &c)
	w := yg.widget_create(&ui, "parent")
	child := yg.widget_create(&ui, "child")
	yg.widget_add_child(w, child)
	state := State{t, w, yg.model_create_for_controller(&ui.models, &c, Number)}
	set(state.model, 7)
	c.data_ptr = &state
	c.on = proc(p: ^Probe, what: Hook) {
		if what != .Event {
			return
		}
		state := (^State)(p.data_ptr)
		t := state.t
		model := state.model.model
		handle := state.widget.handle
		yg.ui_release_widget(p.ui, state.widget)
		testing.expect(t, yg.ui_widget(p.ui, handle) == nil)
		testing.expect_value(t, state.widget.name, "parent")
		testing.expect_value(t, yg.ui_widget_count(p.ui), 2)
		testing.expect_value(t, p.released, 0)
		testing.expect(t, yg.ui_remove_controller(p.ui, p))
		testing.expect(t, !yg.handle_is_alive(state.model))
		testing.expect_value(t, model.value, 7)
		testing.expect_value(t, p.destroyed, 0)
	}
	yg.ui_send_event(&ui, user_event())
	testing.expect(t, yg.ui_step(&ui))
	testing.expect_value(t, c.destroyed, 1)
	testing.expect_value(t, yg.ui_widget_count(&ui), 0)
	// the removed controller is no longer told about the teardown
	testing.expect_value(t, c.released, 0)
}

@(test)
test_release_notifications :: proc(t: ^testing.T) {
	ui: yg.Ui
	yg.ui_init_headless(&ui)
	defer yg.ui_destroy(&ui)
	log: Log
	defer delete(log)
	c: Probe
	probe_init(&c, "c", &log)
	yg.ui_push_controller(&ui, &c)
	parent := yg.widget_create(&ui, "parent")
	child := yg.widget_create(&ui, "child")
	yg.widget_add_child(parent, child)
	// released twice: once only
	yg.ui_release_widget(&ui, parent)
	expect_log(t, &log, {"child", "parent"})
	yg.ui_pop_all_controllers(&ui)
}

@(test)
test_push_pop_hooks :: proc(t: ^testing.T) {
	ui: yg.Ui
	yg.ui_init_headless(&ui)
	defer yg.ui_destroy(&ui)
	log: Log
	defer delete(log)
	c: Probe
	probe_init(&c, "c", &log)
	c.on = proc(p: ^Probe, what: Hook) {
		if what == .Push {
			append(p.log, "push")
		}
	}
	yg.ui_pop_controller(&ui)
	yg.ui_push_controller(&ui, &c)
	yg.ui_pop_controller(&ui)
	yg.ui_push_controller(&ui, &c)
	expect_log(t, &log, {"push", "c", "push"})
	// `ui_destroy` pops what is left
}

@(test)
test_system_events_and_removal :: proc(t: ^testing.T) {
	ui: yg.Ui
	yg.ui_init_headless(&ui)
	defer yg.ui_destroy(&ui)
	system: Spy
	spy_init(&system)
	defer delete(system.received)
	c: Probe
	probe_init(&c)
	c.consume = true
	defer delete(c.events)
	yg.ui_register_system(&ui, &system)
	yg.ui_push_controller(&ui, &c)
	w := yg.widget_create(&ui)

	yg.system_post_event(&system, w.handle, 5)
	yg.ui_send_event(&ui, user_event())
	yg.system_post_event(&system, {}, 6)
	testing.expect(t, yg.ui_step(&ui))
	testing.expect_value(t, len(system.received), 2)
	testing.expect(t, system.received[0].target == &system)
	testing.expect_value(t, system.received[0].widget, w.handle)
	testing.expect_value(t, system.received[0].code, 5)
	testing.expect_value(t, system.received[1].code, 6)
	testing.expect_value(t, len(c.events), 1)

	// a stale queued event is dropped, also after registering again
	yg.system_post_event(&system, w.handle, 7)
	model := yg.model_create_shared(&ui.models, Number)
	yg.model_watch_system(&ui.models, model.slot, &system)
	system.unregister_self = true
	timer := yg.system_start_timer(&system, 0, .One_Shot)
	other := yg.system_start_timer(&system, 1000, .Repeat)
	yg.system_request_frame(&system)
	testing.expect(t, yg.ui_step(&ui))
	testing.expect_value(t, system.timer_calls, 1)
	testing.expect_value(t, system.unregistered, 1)
	testing.expect_value(t, system.destroyed, 1)
	testing.expect_value(t, system.frame_calls, 0)
	testing.expect(t, !yg.timer_is_active(&ui.timers, timer))
	testing.expect(t, !yg.timer_is_active(&ui.timers, other))
	yg.system_post_event(&system, {}, 8)
	testing.expect(t, !yg.ui_has_pending_work(&ui))
	set(model, 1)
	yg.system_post_event(&system, {}, 9)
	yg.ui_register_system(&ui, &system)
	testing.expect(t, yg.ui_step(&ui))
	testing.expect_value(t, system.models_calls, 0)
	// 7 was handled before the unregistration, 8 and 9 were never queued
	testing.expect_value(t, len(system.received), 3)
	system.unregister_self = false

	yg.system_post_event(&system, {}, 10)
	yg.ui_unregister_system(&ui, &system)
	yg.ui_register_system(&ui, &system)
	testing.expect(t, yg.ui_step(&ui))
	testing.expect_value(t, len(system.received), 3)
	yg.ui_pop_all_controllers(&ui)
}

@(test)
test_headless_window_events :: proc(t: ^testing.T) {
	ui: yg.Ui
	yg.ui_init_headless(&ui)
	defer yg.ui_destroy(&ui)
	metrics := &ui.window_metrics
	testing.expect_value(
		t,
		yg.model_find_system(&ui.models, yg.Window_Metrics_Model),
		metrics.slot,
	)
	testing.expect(
		t,
		yg.model_find_system(&ui.models, yg.Ui_Settings_Model) != {},
	)
	views := 0
	yg.model_watch_system_view(&ui.models, metrics.slot, count_calls(&views))
	root := yg.widget_create(&ui)
	yg.ui_set_root(&ui, root)

	yg.ui_set_fullscreen(&ui, true)
	testing.expect(t, ui.fullscreen && metrics.metrics.fullscreen)
	testing.expect(t, yg.ui_step(&ui))
	yg.ui_send_event(
		&ui,
		{data = yg.Window_Data{kind = .Leave_Fullscreen}},
	)
	testing.expect(t, yg.ui_step(&ui))
	testing.expect(t, !ui.fullscreen && !metrics.metrics.fullscreen)
	testing.expect_value(t, views, 2)
	// nothing renders without a window
	testing.expect(t, !yg.pipeline_update_and_render(&ui))
}

// Widgets and controllers removed by their own view, timer, frame and model
// callbacks.
@(test)
test_self_removal :: proc(t: ^testing.T) {
	Own_View :: struct {
		ui:     ^yg.Ui,
		widget: yg.Widget_Handle,
		calls:  int,
	}
	ui: yg.Ui
	yg.ui_init_headless(&ui)
	defer yg.ui_destroy(&ui)
	clock := Fake_Clock{1_000_000_000}
	yg.ui_set_clock(&ui, fake_clock(&clock))
	model := yg.model_create_shared(&ui.models, Number)
	view := Own_View{&ui, yg.widget_create(&ui).handle, 0}
	yg.model_watch_widget_view(
		&ui.models,
		model.slot,
		view.widget,
		{procedure = proc(data: rawptr) {
				view := (^Own_View)(data)
				view.calls += 1
				w := yg.ui_widget(view.ui, view.widget)
				yg.ui_release_widget(view.ui, w)
				yg.ui_release_widget(view.ui, w)
			}, data = &view},
	)
	set(model, 1)
	testing.expect(t, yg.ui_step(&ui))
	testing.expect_value(t, view.calls, 1)
	testing.expect_value(t, yg.ui_widget_count(&ui), 0)

	for value in ([]Hook{.Models, .Timer, .Frame, .Push}) {
		hook := value
		c: Probe
		probe_init(&c)
		c.data_ptr = &hook
		c.on = proc(p: ^Probe, what: Hook) {
			if what != (^Hook)(p.data_ptr)^ {
				return
			}
			if what == .Push {
				// re-entrancy: removal is not allowed in `on_push`
				return
			}
			yg.ui_remove_controller(p.ui, p)
			id := yg.controller_start_timer(p, 1, .Repeat)
			assert(id == yg.INVALID_TIMER_ID)
			yg.controller_request_frame(p)
		}
		yg.ui_push_controller(&ui, &c)
		yg.model_watch_controller(&ui.models, model.slot, &c)
		yg.controller_start_timer(&c, 1, .Repeat)
		yg.controller_request_frame(&c)
		set(model, 2)
		clock.now += 20_000_000
		testing.expect(t, yg.ui_step(&ui))
		if hook == .Push {
			yg.ui_remove_controller(&ui, &c)
		}
		testing.expect_value(t, c.destroyed, 1)
		testing.expect_value(t, len(ui.controllers), 0)
		testing.expect_value(t, yg.timer_active_count(&ui.timers), 0)
		testing.expect_value(t, yg.ui_next_wait_ms(&ui), -1)
	}
}

// Programming errors which only debug builds report.
when ODIN_DEBUG && !testing.INLINE {
	@(test)
	test_commit_during_presentation :: proc(t: ^testing.T) {
		testing.expect_assert(t, "model committed during presentation")
		// the assertion skips every cleanup
		context.allocator = context.temp_allocator
		ui: yg.Ui
		yg.ui_init_headless(&ui)
		model := yg.model_create_shared(&ui.models, Number)
		yg.model_watch_system_view(
			&ui.models,
			model.slot,
			{
				procedure = proc(data: rawptr) {
					set((^yg.Model_Handle(Number))(data)^, 2)
				},
				data = &model,
			},
		)
		set(model, 1)
		yg.ui_step(&ui)
	}

	@(test)
	test_cyclic_model_update :: proc(t: ^testing.T) {
		testing.expect_assert(t, "cyclic model update: Number ")
		context.allocator = context.temp_allocator
		ui: yg.Ui
		yg.ui_init_headless(&ui)
		model := yg.model_create_shared(&ui.models, Number)
		c: Probe
		probe_init(&c)
		c.data_ptr = &model
		c.on = proc(p: ^Probe, what: Hook) {
			if what == .Models {
				set((^yg.Model_Handle(Number))(p.data_ptr)^, 2)
			}
		}
		yg.ui_push_controller(&ui, &c)
		yg.model_watch_controller(&ui.models, model.slot, &c)
		set(model, 1)
		yg.ui_step(&ui)
	}
}
