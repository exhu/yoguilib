package gl_tests

// The event loop with SDL events and an offscreen window.

import "core:testing"
import "core:thread"
import sdl "vendor:sdl3"

import yg "../../yoguilib"

@(private = "file")
Renders :: struct {
	using system: yg.Widget_System,
	renders:      int,
	layouts:      int,
	closed:       int,
	timers:       int,
	frames:       int,
}

@(private = "file", rodata)
RENDERS_PROCS := yg.Widget_System_Procs {
	layout = proc(s: ^yg.Widget_System, ctx: ^yg.System_Context) {
		(^Renders)(s.data).layouts += 1
	},
	render = proc(s: ^yg.Widget_System, ctx: ^yg.System_Context) {
		(^Renders)(s.data).renders += 1
	},
	on_window_closed = proc(s: ^yg.Widget_System, window: ^yg.Window) {
		(^Renders)(s.data).closed += 1
	},
}

// Drives the loop from its timers and frames.
@(private = "file")
Script :: struct {
	using controller: yg.Controller,
	t:                ^testing.T,
	system:           ^Renders,
	root:             ^yg.Widget,
	frames:           int,
	received:         int,
	popped:           int,
	sender:           ^thread.Thread,
	id:               yg.Timer_Id,
}

@(private = "file")
make_script :: proc(
	s: ^Script,
	procs: ^yg.Controller_Procs,
	t: ^testing.T,
	system: ^Renders,
) {
	s.procs = procs
	s.data = s
	s.t = t
	s.system = system
}

@(private = "file", rodata)
ANIMATE_PROCS := yg.Controller_Procs {
	on_push = proc(c: ^yg.Controller) {
		yg.controller_request_frame(c)
	},
	on_frame = proc(c: ^yg.Controller, time: yg.Frame_Time) {
		s := (^Script)(c.data)
		s.frames += 1
		// one render for each earlier frame, and the first one
		testing.expect_value(s.t, s.system.renders, s.frames)
		if s.frames == 5 {
			yg.ui_request_quit(c.ui)
			return
		}
		yg.widget_update(s.root, .Visuals)
		yg.controller_request_frame(c)
	},
	on_pop = proc(c: ^yg.Controller) {
		(^Script)(c.data).popped += 1
	},
}

@(test)
test_run_renders_frames :: proc(t: ^testing.T) {
	ui: yg.Ui
	yg.ui_init(&ui, "loop", 200, 100)
	defer yg.ui_destroy(&ui)
	system := Renders {
		procs = &RENDERS_PROCS,
		phases = {.Layout, .Render},
	}
	system.data = &system
	yg.ui_register_system(&ui, &system)
	root := yg.widget_create(&ui, "root")
	yg.ui_set_root(&ui, root)
	script: Script
	make_script(&script, &ANIMATE_PROCS, t, &system)
	script.root = root
	yg.ui_push_controller(&ui, &script)
	model := script_model(&ui)

	testing.expect(t, yg.ui_run(&ui))
	testing.expect_value(t, script.frames, 5)
	testing.expect_value(t, script.popped, 1)
	testing.expect(t, system.renders >= 5)
	testing.expect(t, system.layouts >= 1)
	testing.expect_value(t, system.closed, 1)
	testing.expect(t, ui.window.handle == nil)
	// the models die with the loop
	testing.expect(t, !yg.handle_is_alive(model))
}

@(private = "file")
Empty :: struct {
	using model: yg.Model,
}

@(private = "file")
script_model :: proc(ui: ^yg.Ui) -> yg.Model_Handle(Empty) {
	return yg.model_create_shared(&ui.models, Empty)
}

@(private = "file", rodata)
THREAD_PROCS := yg.Controller_Procs {
	on_push = proc(c: ^yg.Controller) {
		s := (^Script)(c.data)
		// long enough for the loop to be asleep when the sender sends
		s.id = yg.controller_start_timer(c, 5000, .One_Shot)
		s.sender = thread.create_and_start_with_poly_data(
			c.ui,
			proc(ui: ^yg.Ui) {
				sdl.Delay(50)
				yg.ui_send_event(ui, {data = yg.User_Data{id = 9}})
			},
		)
	},
	handle_event = proc(c: ^yg.Controller, ev: yg.App_Event) -> bool {
		s := (^Script)(c.data)
		if u, ok := ev.data.(yg.User_Data); ok && u.id == 9 {
			s.received += 1
			yg.ui_send_event(c.ui, {data = yg.Quit_Data{}})
		}
		return false
	},
	on_timer = proc(c: ^yg.Controller, id: yg.Timer_Id, dt: f32) {
		yg.ui_request_quit(c.ui)
	},
}

// A send from another thread wakes the waiting loop; an unconsumed quit ends
// it. Without a window, so no video is needed.
@(test)
test_run_wakes_for_other_threads :: proc(t: ^testing.T) {
	ui: yg.Ui
	yg.ui_init_headless(&ui)
	defer yg.ui_destroy(&ui)
	script: Script
	make_script(&script, &THREAD_PROCS, t, nil)
	yg.ui_push_controller(&ui, &script)

	start := sdl.GetTicks()
	testing.expect(t, yg.ui_run(&ui))
	testing.expect(t, sdl.GetTicks() - start < 4000)
	testing.expect_value(t, script.received, 1)
	thread.destroy(script.sender)
}

// Quit requested before the first step does not wait.
@(test)
test_run_quit_on_push :: proc(t: ^testing.T) {
	procs := yg.Controller_Procs {
		on_models_changed = proc(c: ^yg.Controller) {
			yg.ui_request_quit(c.ui)
		},
	}
	ui: yg.Ui
	yg.ui_init_headless(&ui)
	defer yg.ui_destroy(&ui)
	c := yg.Controller {
		procs = &procs,
	}
	yg.ui_push_controller(&ui, &c)
	model := script_model(&ui)
	yg.model_watch_controller(&ui.models, model.slot, &c)
	yg.model_edit(model.model)
	yg.model_commit(model.model)
	testing.expect(t, yg.ui_run(&ui))
	testing.expect_value(t, len(ui.controllers), 0)
}

@(test)
test_window_events_update_metrics :: proc(t: ^testing.T) {
	ui: yg.Ui
	yg.ui_init_headless(&ui)
	defer yg.ui_destroy(&ui)
	if !testing.expect(t, yg.window_init(&ui.window, "metrics", 200, 100)) {
		return
	}
	// `ui_destroy` does not own a window `ui_run` did not open
	defer yg.window_destroy(&ui.window)
	root := yg.widget_create(&ui)
	yg.ui_set_root(&ui, root)
	yg.widget_clear_layout_dirty(root)
	yg.widget_clear_dirty(root)
	yg.ui_sync_window_metrics(&ui)
	metrics := &ui.window_metrics
	testing.expect_value(t, metrics.metrics.width, 200)

	yg.ui_dispatch_event(
		&ui,
		{data = yg.Window_Data{.Resized, 0, 400, 300, 2}},
	)
	testing.expect_value(t, metrics.metrics.pixel_width, 400)
	testing.expect_value(t, metrics.metrics.display_scaling, 2)
	testing.expect_value(t, metrics.metrics.width, 200)
	testing.expect(t, yg.widget_is_tree_layout_dirty(root))

	// events of other windows are ignored
	version := yg.model_version(metrics)
	yg.ui_dispatch_event(
		&ui,
		{data = yg.Window_Data{.Resized, u32(ui.window.id) + 1, 8, 8, 1}},
	)
	testing.expect_value(t, yg.model_version(metrics), version)

	yg.ui_dispatch_event(
		&ui,
		{data = yg.Window_Data{.Display_Scale_Changed, 0, 0, 0, 1}},
	)
	testing.expect_value(t, metrics.metrics.width, 400)
	testing.expect(t, yg.window_points_per_unit(&ui.window) > 0)
}
