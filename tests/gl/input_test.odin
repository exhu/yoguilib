// Pointer input, looks, scrolling, attaching, arrays, captured mode and the
// whole loop with SDL events, on an offscreen window.
package gl_tests

import "core:os"
import "core:strings"
import "core:testing"
import sdl "vendor:sdl3"

import yg "../../yoguilib"
import "../../yoguilib/utils"

@(private = "file")
Seen :: struct {
	id:     yg.Event_Id,
	widget: yg.Widget_Handle,
	view:   yg.Widget_Handle,
	value:  yg.Mouse_Event_Value,
}

@(private = "file")
Fx :: struct {
	using controller: yg.Controller,
	host:             yg.Ui,
	root:             ^yg.Widget,
	seen:             [dynamic]Seen,
	now:              i64,
	// Registered ids in the order of `Mouse_Event` fields.
	ev:               yg.Mouse_Event,
}

@(private = "file", rodata)
FX_PROCS := yg.Controller_Procs {
	handle_event = proc(c: ^yg.Controller, ev: yg.App_Event) -> bool {
		f := (^Fx)(c.data)
		v, ok := ev.data.(yg.View_Data)
		if ok {
			value, _ := yg.payload_get(v.payload, yg.Mouse_Event_Value)
			append(&f.seen, Seen{v.id, v.widget, v.view_widget, value})
		}
		return ok
	},
}

@(private = "file")
fx_init :: proc(f: ^Fx, t: ^testing.T) -> bool {
	yg.ui_init_headless(&f.host)
	if !gl_test_window_init(t, &f.host.window, "input") {
		yg.ui_destroy(&f.host)
		return false
	}
	f.now = 1_000_000_000
	yg.ui_set_clock(&f.host, {proc(data: rawptr) -> i64 {
			return (^i64)(data)^
		}, &f.now})
	f.procs = &FX_PROCS
	f.data = f
	yg.ui_push_controller(&f.host, f)
	f.root = yg.widget_make(&f.host, nil, {name = "root"})
	yg.ui_set_root(&f.host, f.root)
	id :: proc(f: ^Fx, name: string) -> yg.Event_Id {
		return yg.event_register(&f.host.events, name)
	}
	f.ev = {
		mouse_down  = id(f, "down"),
		mouse_up    = id(f, "up"),
		click       = id(f, "click"),
		mouse_enter = id(f, "enter"),
		mouse_leave = id(f, "leave"),
		mouse_move  = id(f, "move"),
		mouse_drag  = id(f, "drag"),
		mouse_wheel = id(f, "wheel"),
		pinch       = id(f, "pinch"),
	}
	return true
}

@(private = "file")
fx_destroy :: proc(f: ^Fx) {
	yg.window_destroy(&f.host.window)
	yg.ui_destroy(&f.host)
	delete(f.seen)
}

@(private = "file")
box :: proc(f: ^Fx, parent: ^yg.Widget, x, y, w, h: f32) -> ^yg.Widget {
	return yg.widget_make(&f.host, parent, {rect = {x, y, w, h}})
}

// Lays out and paints.
@(private = "file")
frame :: proc(f: ^Fx) {
	yg.ui_request_system_update(&f.host)
	yg.ui_run_queued_events(&f.host)
	yg.pipeline_render_frame(&f.host)
}

@(private = "file")
send :: proc(f: ^Fx, data: yg.Event_Data) {
	yg.ui_send_event(&f.host, {data = data})
	yg.ui_run_queued_events(&f.host)
}

@(private = "file")
move :: proc(f: ^Fx, x, y: f32, xrel: f32 = 0) {
	send(f, yg.Mouse_Motion_Data{x = x, y = y, xrel = xrel})
}

@(private = "file")
button :: proc(f: ^Fx, x, y: f32, down: bool, clicks: u8 = 1) {
	send(
		f,
		yg.Mouse_Button_Data {
			x = x,
			y = y,
			button = 1,
			down = down,
			clicks = clicks,
		},
	)
}

// The names of the events seen since the last call.
@(private = "file")
expect_events :: proc(
	t: ^testing.T,
	f: ^Fx,
	want: []yg.Event_Id,
	loc := #caller_location,
) {
	got := make([dynamic]yg.Event_Id, context.temp_allocator)
	for s in f.seen {
		append(&got, s.id)
	}
	same := len(got) == len(want)
	for id, i in got {
		same = same && id == want[i]
	}
	testing.expectf(t, same, "events %v, not %v", got, want, loc = loc)
	clear(&f.seen)
}

@(test)
test_input_press_drag_hover :: proc(t: ^testing.T) {
	f: Fx
	if !fx_init(&f, t) {
		return
	}
	defer fx_destroy(&f)
	a := box(&f, f.root, 10, 10, 50, 40)
	yg.widget_add_mouse_event(a, f.ev)
	hover := yg.widget_add_hover_state(a)
	press := yg.widget_add_press_state(a)
	frame(&f)
	e := f.ev

	move(&f, 20, 20)
	expect_events(t, &f, {e.mouse_enter, e.mouse_move})
	testing.expect(t, hover.is_hovered)
	button(&f, 20, 20, true, 2)
	testing.expect(t, press.by_mouse)
	testing.expect_value(t, f.seen[0].value.local, [2]f32{10, 10})
	testing.expect_value(t, f.seen[0].value.clicks, u8(2))
	expect_events(t, &f, {e.mouse_down})
	move(&f, 100, 100, 5)
	testing.expect(t, !press.by_mouse && !hover.is_hovered)
	testing.expect(t, !f.seen[1].value.inside)
	testing.expect_value(t, f.seen[1].value.rel.x, 5)
	expect_events(t, &f, {e.mouse_leave, e.mouse_drag})
	button(&f, 100, 100, false)
	expect_events(t, &f, {e.mouse_up})
	move(&f, 20, 20)
	button(&f, 20, 20, true)
	button(&f, 20, 20, false)
	expect_events(
		t,
		&f,
		{e.mouse_enter, e.mouse_move, e.mouse_down, e.mouse_up, e.click},
	)
	send(&f, yg.Window_Data{kind = .Mouse_Leave})
	expect_events(t, &f, {e.mouse_leave})

	// a disabled widget swallows the press of the one behind it
	move(&f, 20, 20)
	clear(&f.seen)
	cover := box(&f, f.root, 0, 0, 100, 100)
	cover.handle_input = true
	cover.input_disabled = true
	yg.widget_update(cover, .Layout)
	frame(&f)
	expect_events(t, &f, {e.mouse_leave})
	button(&f, 20, 20, true)
	button(&f, 20, 20, false)
	expect_events(t, &f, {})
}

@(test)
test_input_wheel_views_and_lock :: proc(t: ^testing.T) {
	f: Fx
	if !fx_init(&f, t) {
		return
	}
	defer fx_destroy(&f)
	outer := box(&f, f.root, 0, 0, 200, 200)
	yg.widget_add_mouse_event(
		outer,
		{mouse_wheel = f.ev.mouse_wheel, pinch = f.ev.pinch},
	)
	view := box(&f, outer, 10, 10, 100, 100)
	yg.widget_add_view(view)
	inner := box(&f, view, 0, 0, 50, 50)
	yg.widget_add_mouse_event(
		inner,
		{
			mouse_down = f.ev.mouse_down,
			mouse_drag = f.ev.mouse_drag,
			mouse_up = f.ev.mouse_up,
			cursor_capture = .Lock,
		},
	)
	renamed := yg.event_register(&f.host.events, "renamed")
	yg.widget_view_rename(view, f.ev.mouse_down, renamed)
	yg.widget_view_rename(view, f.ev.mouse_up, 0)
	frame(&f)

	// the wheel bubbles up to a handler
	send(&f, yg.Mouse_Wheel_Data{y = 1, mouse_x = 20, mouse_y = 20})
	testing.expect_value(t, f.seen[0].value.rel, [2]f32{0, 1})
	expect_events(t, &f, {f.ev.mouse_wheel})
	send(&f, yg.Pinch_Data{scale = 2, x = 20, y = 20, has_position = true})
	testing.expect_value(t, f.seen[0].value.pinch_scale, 2)
	expect_events(t, &f, {f.ev.pinch})

	button(&f, 20, 20, true)
	testing.expect(t, f.seen[0].view == view.handle)
	testing.expect(t, yg.ui_is_cursor_locked(&f.host))
	expect_events(t, &f, {renamed})
	// locked: the position stays, only deltas count
	move(&f, 90, 90, 3)
	testing.expect_value(t, f.seen[0].value.window, [2]f32{20, 20})
	testing.expect_value(t, f.seen[0].value.rel.x, 3)
	expect_events(t, &f, {f.ev.mouse_drag})
	// the renamed to 0 event is dropped
	button(&f, 90, 90, false)
	testing.expect(t, !yg.ui_is_cursor_locked(&f.host))
	expect_events(t, &f, {})

	// a released widget ends its lock
	button(&f, 20, 20, true)
	yg.ui_release_widget(&f.host, inner)
	testing.expect(t, !yg.ui_is_cursor_captured(&f.host))
}

@(test)
test_press_action_repeat :: proc(t: ^testing.T) {
	f: Fx
	if !fx_init(&f, t) {
		return
	}
	defer fx_destroy(&f)
	step := yg.event_register(&f.host.events, "step")
	w := box(&f, f.root, 0, 0, 50, 50)
	yg.widget_add_press_action(
		w,
		{event = step, trigger = .Press, repeat = {enabled = true}},
	)
	yg.widget_add_press_state(w)
	frame(&f)
	advance :: proc(f: ^Fx, ms: i64) {
		f.now += ms * 1_000_000
		yg.ui_run_queued_events(&f.host)
	}
	button(&f, 10, 10, true)
	expect_events(t, &f, {step})
	advance(&f, 399)
	expect_events(t, &f, {})
	advance(&f, 2)
	expect_events(t, &f, {step})
	advance(&f, 81)
	expect_events(t, &f, {step})
	// paused while dragged off
	move(&f, 100, 100)
	advance(&f, 81)
	expect_events(t, &f, {})
	move(&f, 10, 10)
	advance(&f, 81)
	expect_events(t, &f, {step})
	button(&f, 10, 10, false)
	advance(&f, 500)
	expect_events(t, &f, {})
}

@(test)
test_state_look :: proc(t: ^testing.T) {
	f: Fx
	if !fx_init(&f, t) {
		return
	}
	defer fx_destroy(&f)
	w := yg.widget_make(
		&f.host,
		f.root,
		{
			rect = {0, 0, 50, 50},
			background = yg.Background{},
			size = yg.Size {
				width = {50, .Fixed},
				height = {50, .Fixed},
				padding = yg.insets_all(4),
			},
		},
	)
	w.handle_input = true
	yg.widget_add_hover_state(w)
	yg.widget_add_press_state(w)
	yg.widget_add_press_action(w, {})
	look := yg.widget_add_state_look(w)
	style := yg.button_style_default()
	testing.expect(t, w.background.color == style.normal.bg)
	frame(&f)
	run :: proc(f: ^Fx) {
		for _ in 0 ..< 60 {
			f.now += 16_000_000
			yg.ui_run_queued_events(&f.host)
		}
	}
	move(&f, 10, 10)
	testing.expect(t, yg.ui_is_state_look_animating(&f.host))
	run(&f)
	testing.expect_value(t, look.hover_progress, 1)
	testing.expect(t, w.background.color == style.hovered.bg)
	testing.expect(t, !yg.ui_is_state_look_animating(&f.host))
	button(&f, 10, 10, true)
	run(&f)
	testing.expect_value(t, look.press_progress, 1)
	testing.expect(t, w.background.color == style.pressed.bg)
	testing.expect_value(t, w.content_offset.y, 2)
	button(&f, 10, 10, false)
	move(&f, 100, 100)
	run(&f)
	testing.expect(t, w.background.color == style.normal.bg)
	testing.expect_value(t, w.content_offset.y, 0)

	look.is_checked = true
	frame(&f)
	testing.expect(t, w.background.color == style.checked.bg)
	yg.widget_update_input_enabled(w, false)
	frame(&f)
	testing.expect(t, w.background.color == style.disabled.bg)
}

@(test)
test_scroll_attach_and_array :: proc(t: ^testing.T) {
	f: Fx
	if !fx_init(&f, t) {
		return
	}
	defer fx_destroy(&f)
	changed := yg.event_register(&f.host.events, "scrolled")
	area := box(&f, f.root, 0, 0, 100, 100)
	scroll := yg.widget_add_scroll(
		area,
		{offset = {0, 500}, scroll_changed_event = changed},
	)
	content := box(&f, area, 0, 0, 100, 300)
	marker := box(&f, f.root, 0, 0, 10, 10)
	yg.widget_add_attached_to(
		marker,
		{target = "anchor", pivot = [2]f32{0, 0}, target_point = [2]f32{1, 1}},
	)
	frame(&f)
	testing.expect_value(t, scroll.offset.y, 200)
	testing.expect_value(t, content.rect.y, -200)
	testing.expect_value(t, scroll.content_size.y, 300)
	yg.ui_run_queued_events(&f.host)
	expect_events(t, &f, {changed})
	testing.expect(t, !marker.attached_to.is_resolved)

	target := box(&f, f.root, 120, 10, 20, 20)
	yg.widget_add_attach_id(target, {"anchor"})
	yg.widget_update(f.root, .All)
	frame(&f)
	testing.expect(t, marker.attached_to.is_resolved)
	testing.expect_value(t, marker.rect.x, 140)
	testing.expect_value(t, marker.rect.y, 30)

	Items :: struct {
		updates: int,
	}
	items: Items
	list := box(&f, f.root, 0, 120, 100, 100)
	yg.widget_add_array(
		list,
		{provider = {add_widget = proc(data: rawptr, parent: ^yg.Widget) {
					w := yg.widget_create(parent.ui)
					yg.widget_add_child(parent, w)
				}, update_widget_at = proc(
					data: rawptr,
					w: ^yg.Widget,
					index: int,
				) {
					(^Items)(data).updates += 1
				}, data = &items}},
	)
	yg.widget_set_items(list, 3)
	frame(&f)
	testing.expect_value(t, len(list.children), 3)
	testing.expect_value(t, items.updates, 3)
	yg.widget_set_items(list, 1)
	frame(&f)
	testing.expect_value(t, len(list.children), 3)
	testing.expect(t, list.children[1].hidden && !list.children[0].hidden)
}

@(test)
test_captured_mode_and_focus_pointer :: proc(t: ^testing.T) {
	f: Fx
	if !fx_init(&f, t) {
		return
	}
	defer fx_destroy(&f)
	entered := yg.event_register(&f.host.events, "entered")
	left := yg.event_register(&f.host.events, "left")
	field := box(&f, f.root, 0, 0, 50, 50)
	field.handle_input = true
	yg.widget_add_focus(field)
	view := box(&f, f.root, 60, 0, 50, 50)
	yg.widget_add_mouse_event(view, {mouse_move = f.ev.mouse_move})
	yg.widget_add_viewport_capture(
		view,
		{
			capture_on_click = true,
			capture_entered = entered,
			capture_left = left,
		},
	)
	frame(&f)
	button(&f, 10, 10, true)
	button(&f, 10, 10, false)
	testing.expect(t, f.host.focused == field.handle)
	testing.expect(t, !f.host.focus_visible && !field.focus.focus_visible)

	button(&f, 70, 10, true)
	testing.expect(t, yg.ui_captured_widget(&f.host) == view)
	testing.expect(t, yg.ui_focused_widget(&f.host) == nil)
	testing.expect_value(
		t,
		f.host.input_state.state.mode,
		yg.Input_Mode.Captured_Viewport,
	)
	expect_events(t, &f, {entered})
	move(&f, 5, 5, 4)
	expect_events(t, &f, {f.ev.mouse_move})
	send(&f, yg.Key_Data{key = sdl.K_ESCAPE, down = true})
	testing.expect(t, yg.ui_captured_widget(&f.host) == nil)
	testing.expect(t, !yg.ui_is_cursor_locked(&f.host))
	testing.expect(t, f.host.focused == field.handle)
	expect_events(t, &f, {left})

	// hiding the captured widget leaves the mode
	yg.ui_enter_captured_mode(&f.host, view)
	yg.widget_update_visibility(view, false)
	frame(&f)
	testing.expect(t, yg.ui_captured_widget(&f.host) == nil)
	testing.expect(
		t,
		!yg.input_contexts_has(
			&f.host.input_contexts,
			yg.CAPTURED_INPUT_CONTEXT,
		),
	)
	// as does releasing it
	yg.widget_update_visibility(view, true)
	frame(&f)
	yg.ui_enter_captured_mode(&f.host, view)
	yg.ui_release_widget(&f.host, view)
	testing.expect(t, f.host.captured == {})
	testing.expect(t, !yg.ui_is_cursor_locked(&f.host))
}

@(test)
test_focus_ring_access_key_and_screenshot :: proc(t: ^testing.T) {
	f: Fx
	if !fx_init(&f, t) {
		return
	}
	defer fx_destroy(&f)
	w := yg.widget_make(
		&f.host,
		f.root,
		{rect = {10, 10, 60, 30}, text = yg.Text_Label{caption = "Save"}},
	)
	yg.widget_add_focus(w)
	yg.widget_add_access_key(w, {key = 's'})
	yg.widget_set_debug_draw(f.root, yg.Debug_Draw{recursive = true})
	frame(&f)
	testing.expect(t, yg.focus_ring_target(&f.host) == nil)
	send(&f, yg.Key_Data{key = sdl.K_TAB, down = true})
	frame(&f)
	testing.expect(t, yg.focus_ring_target(&f.host).widget == w)
	alt := yg.Key_Data {
		key  = sdl.K_LALT,
		mod  = sdl.KMOD_LALT,
		down = true,
	}
	send(&f, alt)
	frame(&f)
	testing.expect(t, w.access_key.shown)
	send(&f, yg.Window_Data{kind = .Focus_Lost})
	frame(&f)
	testing.expect(t, !w.access_key.shown)

	dir :: "build/test/shots"
	count :: proc(remove: bool) -> int {
		n: i32
		files := sdl.GlobDirectory(dir, "*.png", {}, &n)
		defer sdl.free(files)
		for i in 0 ..< int(n) {
			if remove {
				path := strings.concatenate(
					{dir, "/", string(cstring(files[i]))},
					context.temp_allocator,
				)
				os.remove(path)
			}
		}
		return int(n)
	}
	count(true)
	utils.screenshot_controller_push(&f.host, {directory = dir})
	send(&f, yg.Key_Data{key = sdl.K_F12, down = true})
	yg.ui_run_queued_events(&f.host)
	testing.expect(t, f.host.screenshot_path == "")
	testing.expect_value(t, count(true), 1)
}

// SDL events through the whole loop: press, hover and Tab.
@(test)
test_loop_sdl_input :: proc(t: ^testing.T) {
	gl_test_use_offscreen()
	Script :: struct {
		using controller: yg.Controller,
		clicks, enters:   int,
		click, enter:     yg.Event_Id,
		target:           ^yg.Widget,
		focused:          bool,
		step:             int,
	}
	procs := yg.Controller_Procs {
		on_push = proc(c: ^yg.Controller) {
			yg.controller_start_timer(c, 20, .Repeat)
		},
		handle_event = proc(c: ^yg.Controller, ev: yg.App_Event) -> bool {
			s := (^Script)(c.data)
			v, ok := ev.data.(yg.View_Data)
			if ok {
				s.clicks += int(v.id == s.click)
				s.enters += int(v.id == s.enter)
			}
			return ok
		},
		on_timer = proc(c: ^yg.Controller, id: yg.Timer_Id, dt: f32) {
			s := (^Script)(c.data)
			s.step += 1
			window := sdl.GetWindowID(c.ui.window.handle)
			k := yg.window_points_per_unit(&c.ui.window)
			push :: proc(ev: sdl.Event) {
				ev := ev
				_ = sdl.PushEvent(&ev)
			}
			ev: sdl.Event
			switch s.step {
			case 2:
				ev.motion = {
					type     = .MOUSE_MOTION,
					windowID = window,
					x        = 20 * k,
					y        = 20 * k,
				}
				push(ev)
				for down in ([]bool{true, false}) {
					type: sdl.EventType = .MOUSE_BUTTON_UP
					if down {
						type = .MOUSE_BUTTON_DOWN
					}
					ev = {}
					ev.button = {
						type     = type,
						windowID = window,
						button   = 1,
						down     = down,
						clicks   = 1,
						x        = 20 * k,
						y        = 20 * k,
					}
					push(ev)
				}
				ev = {}
				ev.key = {
					type     = .KEY_DOWN,
					windowID = window,
					key      = sdl.K_TAB,
					scancode = .TAB,
					down     = true,
				}
				push(ev)
			case 5:
				s.focused = c.ui.focused == s.target.handle
				yg.ui_request_quit(c.ui)
			case 200:
				yg.ui_request_quit(c.ui)
			}
		},
	}
	ui: yg.Ui
	yg.ui_init(&ui, "sdl input", 200, 100)
	defer yg.ui_destroy(&ui)
	s: Script
	s.procs = &procs
	s.data = &s
	s.click = yg.event_register(&ui.events, "click")
	s.enter = yg.event_register(&ui.events, "enter")
	root := yg.widget_create(&ui)
	s.target = yg.widget_make(
		&ui,
		root,
		{
			rect = {10, 10, 50, 40},
			mouse = {click = s.click, mouse_enter = s.enter},
		},
	)
	yg.widget_add_focus(s.target)
	yg.ui_set_root(&ui, root)
	yg.ui_push_controller(&ui, &s)
	testing.expect(t, yg.ui_run(&ui))
	testing.expect_value(t, s.clicks, 1)
	testing.expect(t, s.enters >= 1)
	testing.expect(t, s.focused)
}
