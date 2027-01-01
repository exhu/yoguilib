package tests

import "core:testing"
import sdl "vendor:sdl3"

import yg "../yoguilib"

@(private = "file")
convert :: proc(
	t: ^testing.T,
	input: ^yg.Sdl_Input,
	ev: sdl.Event,
) -> yg.App_Event {
	ev := ev
	out, ok := yg.sdl_event_convert(input, &ev, context.temp_allocator)
	testing.expect(t, ok)
	return out
}

@(test)
test_sdl_window_and_pointer_events :: proc(t: ^testing.T) {
	input: yg.Sdl_Input
	defer yg.sdl_input_destroy(&input)
	ev: sdl.Event

	// no such window: the event's own size and a scale of 1
	ev.window = {
		type     = .WINDOW_RESIZED,
		windowID = 4242,
		data1    = 640,
		data2    = 480,
	}
	w := convert(t, &input, ev).data.(yg.Window_Data)
	testing.expect_value(
		t,
		w,
		yg.Window_Data{.Resized, 4242, 640, 480, 1},
	)
	ev.window = {
		type     = .WINDOW_CLOSE_REQUESTED,
		windowID = 42,
	}
	w = convert(t, &input, ev).data.(yg.Window_Data)
	testing.expect_value(t, w, yg.Window_Data{kind = .Close, window_id = 42})

	ev = {}
	ev.motion = {
		type     = .MOUSE_MOTION,
		windowID = 42,
		x        = 123.5,
		y        = 234.5,
		state    = {.LEFT},
		xrel     = 10,
		yrel     = -5,
	}
	m := convert(t, &input, ev).data.(yg.Mouse_Motion_Data)
	testing.expect_value(
		t,
		m,
		yg.Mouse_Motion_Data{42, 123.5, 234.5, {.LEFT}, 10, -5},
	)

	ev = {}
	ev.button = {
		type     = .MOUSE_BUTTON_DOWN,
		windowID = 42,
		button   = 3,
		down     = true,
		clicks   = 2,
		x        = 100,
		y        = 200,
	}
	b := convert(t, &input, ev).data.(yg.Mouse_Button_Data)
	testing.expect_value(
		t,
		b,
		yg.Mouse_Button_Data{42, 100, 200, 3, true, 2},
	)

	ev = {}
	ev.wheel = {
		type      = .MOUSE_WHEEL,
		windowID  = 42,
		x         = 0.5,
		y         = -1,
		direction = .FLIPPED,
		mouse_x   = 150,
		mouse_y   = 250,
		integer_y = -1,
	}
	wheel := convert(t, &input, ev).data.(yg.Mouse_Wheel_Data)
	testing.expect_value(
		t,
		wheel,
		yg.Mouse_Wheel_Data{42, 0.5, -1, 150, 250, .FLIPPED, 0, -1},
	)

	ev = {}
	ev.type = .QUIT
	testing.expect(t, yg.event_is_quit(convert(t, &input, ev)))
	ev.type = .AUDIO_DEVICE_ADDED
	_, ok := yg.sdl_event_convert(&input, &ev)
	testing.expect(t, !ok)
}

@(test)
test_sdl_key_text_and_gamepad_events :: proc(t: ^testing.T) {
	input: yg.Sdl_Input
	defer yg.sdl_input_destroy(&input)
	ev: sdl.Event

	ev.key = {
		type     = .KEY_DOWN,
		windowID = 42,
		key      = sdl.K_RETURN,
		scancode = .RETURN,
		mod      = sdl.KMOD_LSHIFT,
		repeat   = true,
	}
	k := convert(t, &input, ev).data.(yg.Key_Data)
	testing.expect(t, k.down && k.repeat && k.key == sdl.K_RETURN)
	testing.expect(t, k.scancode == .RETURN && k.mod == sdl.KMOD_LSHIFT)

	ev = {}
	ev.text = {
		type     = .TEXT_INPUT,
		windowID = 42,
		text     = "abc",
	}
	text := convert(t, &input, ev)
	defer yg.event_destroy(&text)
	testing.expect_value(t, text.data.(yg.Text_Input_Data).text, "abc")

	ev = {}
	ev.edit = {
		type     = .TEXT_EDITING,
		windowID = 42,
		text     = "def",
		start    = 1,
		length   = 2,
	}
	edit := convert(t, &input, ev)
	defer yg.event_destroy(&edit)
	testing.expect_value(
		t,
		edit.data.(yg.Text_Editing_Data),
		yg.Text_Editing_Data{42, "def", 1, 2},
	)

	ev = {}
	ev.gbutton = {
		type   = .GAMEPAD_BUTTON_DOWN,
		which  = 3,
		button = u8(sdl.GamepadButton.EAST),
	}
	button := convert(t, &input, ev).data.(yg.Gamepad_Button_Data)
	testing.expect_value(
		t,
		button,
		yg.Gamepad_Button_Data{3, .EAST, true},
	)

	ev = {}
	ev.gaxis = {
		type  = .GAMEPAD_AXIS_MOTION,
		which = 3,
		axis  = 200,
		value = max(i16),
	}
	axis := convert(t, &input, ev).data.(yg.Gamepad_Axis_Data)
	testing.expect_value(
		t,
		axis,
		yg.Gamepad_Axis_Data{3, .INVALID, max(i16), 1},
	)
}

@(test)
test_pinch_events :: proc(t: ^testing.T) {
	input: yg.Sdl_Input
	defer yg.sdl_input_destroy(&input)
	ev: sdl.Event
	ev.pinch = {
		type     = .PINCH_UPDATE,
		windowID = 5,
		scale    = 1.25,
	}
	// Not Wayland or X11 (video not initialized): already a ratio.
	p := convert(t, &input, ev).data.(yg.Pinch_Data)
	testing.expect_value(t, p, yg.Pinch_Data{window_id = 5, scale = 1.25})

	previous: f32
	testing.expect_value(t, yg.pinch_ratio(&previous, 1.5), 1.5)
	testing.expect_value(t, yg.pinch_ratio(&previous, 3), 2)
	testing.expect_value(t, yg.pinch_ratio(&previous, 0), 1)
	testing.expect_value(t, yg.pinch_ratio(&previous, 1.5), 0.5)
}

@(test)
test_touch_pinch :: proc(t: ^testing.T) {
	pinch: yg.Touch_Pinch
	feed :: proc(
		p: ^yg.Touch_Pinch,
		kind: yg.Finger_Kind,
		finger: u64,
		x, y: f32,
	) -> (
		yg.Pinch_Data,
		bool,
	) {
		return yg.touch_pinch_feed(p, {kind, 3, 7, finger, x, y})
	}
	_, ok := feed(&pinch, .Down, 1, 100, 100)
	testing.expect(t, !ok)
	_, ok = feed(&pinch, .Motion, 1, 110, 100)
	testing.expect(t, !ok)
	begin: yg.Pinch_Data
	begin, ok = feed(&pinch, .Down, 2, 210, 100)
	testing.expect(t, ok && begin.scale == 1 && begin.has_position)
	testing.expect(t, begin.x == 160 && begin.window_id == 3)

	step: yg.Pinch_Data
	step, ok = feed(&pinch, .Motion, 2, 310, 100)
	testing.expect(t, ok && step.scale == 2 && step.x == 210)
	testing.expect(t, step.dx == 50 && step.dy == 0)

	_, ok = feed(&pinch, .Down, 3, 0, 0)
	testing.expect(t, !ok)
	_, ok = feed(&pinch, .Motion, 3, 50, 0)
	testing.expect(t, !ok)
	_, ok = feed(&pinch, .Up, 1, 110, 100)
	testing.expect(t, !ok)
	_, ok = feed(&pinch, .Motion, 2, 320, 100)
	testing.expect(t, !ok)
}

@(test)
test_events_in_logic_units :: proc(t: ^testing.T) {
	motion := yg.App_Event {
		data = yg.Mouse_Motion_Data {
			x = 240,
			y = 100,
			xrel = 8,
			yrel = -4,
		},
	}
	yg.event_to_logic_units(&motion, 2)
	m := motion.data.(yg.Mouse_Motion_Data)
	testing.expect(t, m.x == 120 && m.y == 50 && m.xrel == 4 && m.yrel == -2)

	wheel := yg.App_Event {
		data = yg.Mouse_Wheel_Data{y = 1, mouse_x = 30, mouse_y = 60},
	}
	yg.event_to_logic_units(&wheel, 1.5)
	w := wheel.data.(yg.Mouse_Wheel_Data)
	testing.expect(t, w.mouse_x == 20 && w.mouse_y == 40 && w.y == 1)

	pinch := yg.App_Event {
		data = yg.Pinch_Data{scale = 1.25, x = 10, dy = 6},
	}
	yg.event_to_logic_units(&pinch, 2)
	p := pinch.data.(yg.Pinch_Data)
	testing.expect(t, p.x == 5 && p.dy == 3 && p.scale == 1.25)
}
