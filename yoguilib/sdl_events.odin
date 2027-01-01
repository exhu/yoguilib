package yoguilib

// Conversion of SDL events to application events.

import sdl "vendor:sdl3"

@(private = "file")
MAX_GAMEPADS :: 16

// What converting needs to remember between events. Main thread only.
Sdl_Input :: struct {
	gamepads:    [MAX_GAMEPADS]^sdl.Gamepad,
	gamepad_ids: [MAX_GAMEPADS]sdl.JoystickID,
	// Scale of the running platform pinch.
	pinch_total: f32,
	touch:       Touch_Pinch,
}

// Closes the gamepads.
sdl_input_destroy :: proc(input: ^Sdl_Input) {
	for gamepad in input.gamepads {
		if gamepad != nil {
			sdl.CloseGamepad(gamepad)
		}
	}
	input^ = {}
}

// Turns the scale since the pinch began into the ratio since the previous
// update. `previous` holds the last total; 0 when the pinch begins.
pinch_ratio :: proc(previous: ^f32, total: f32) -> f32 {
	if !(total > 0) {
		return 1
	}
	ratio := total / (previous^ if previous^ > 0 else 1)
	previous^ = total
	return ratio
}

// The application event of `ev`; false for events which have none. Text is
// copied with `allocator`. Positions stay in window coordinates.
sdl_event_convert :: proc(
	input: ^Sdl_Input,
	ev: ^sdl.Event,
	allocator := context.allocator,
	loc := #caller_location,
) -> (
	out: App_Event,
	ok: bool,
) {
	#partial switch ev.type {
	case .QUIT:
		out.data = Quit_Data{}
	case .WINDOW_CLOSE_REQUESTED:
		out.data = sdl_window_data(.Close, ev)
	case .WINDOW_MOUSE_ENTER:
		out.data = sdl_window_data(.Mouse_Enter, ev)
	case .WINDOW_MOUSE_LEAVE:
		out.data = sdl_window_data(.Mouse_Leave, ev)
	case .WINDOW_FOCUS_LOST:
		out.data = sdl_window_data(.Focus_Lost, ev)
	case .WINDOW_EXPOSED:
		out.data = sdl_sized_window_data(.Exposed, ev, 0, 0)
	case .WINDOW_RESIZED, .WINDOW_PIXEL_SIZE_CHANGED:
		out.data = sdl_sized_window_data(
			.Resized,
			ev,
			ev.window.data1,
			ev.window.data2,
		)
	case .WINDOW_DISPLAY_SCALE_CHANGED:
		out.data = sdl_sized_window_data(.Display_Scale_Changed, ev, 0, 0)
	case .WINDOW_ENTER_FULLSCREEN:
		out.data = sdl_sized_window_data(.Enter_Fullscreen, ev, 0, 0)
	case .WINDOW_LEAVE_FULLSCREEN:
		out.data = sdl_sized_window_data(.Leave_Fullscreen, ev, 0, 0)
	case .MOUSE_MOTION:
		m := ev.motion
		out.data = Mouse_Motion_Data {
			u32(m.windowID),
			m.x,
			m.y,
			m.state,
			m.xrel,
			m.yrel,
		}
	case .MOUSE_BUTTON_DOWN, .MOUSE_BUTTON_UP:
		b := ev.button
		out.data = Mouse_Button_Data {
			u32(b.windowID),
			b.x,
			b.y,
			b.button,
			ev.type == .MOUSE_BUTTON_DOWN,
			b.clicks,
		}
	case .MOUSE_WHEEL:
		w := ev.wheel
		out.data = Mouse_Wheel_Data {
			u32(w.windowID),
			w.x,
			w.y,
			w.mouse_x,
			w.mouse_y,
			w.direction,
			w.integer_x,
			w.integer_y,
		}
	case .KEY_DOWN, .KEY_UP:
		k := ev.key
		out.data = Key_Data {
			window_id = u32(k.windowID),
			key       = k.key,
			scancode  = k.scancode,
			mod       = k.mod,
			down      = ev.type == .KEY_DOWN,
			repeat    = k.repeat,
			typed_key = sdl.GetKeyFromScancode(k.scancode, k.mod, false),
		}
	case .TEXT_EDITING:
		e := ev.edit
		out = event_text_editing(
			u32(e.windowID),
			string(e.text),
			int(e.start),
			int(e.length),
			allocator,
			loc,
		)
	case .TEXT_INPUT:
		text := string(ev.text.text)
		out = event_text_input(u32(ev.text.windowID), text, allocator, loc)
	case .GAMEPAD_ADDED, .GAMEPAD_REMOVED:
		added := ev.type == .GAMEPAD_ADDED
		if added {
			sdl_open_gamepad(input, ev.gdevice.which)
		} else {
			sdl_close_gamepad(input, ev.gdevice.which)
		}
		out.data = Gamepad_Device_Data{u32(ev.gdevice.which), added}
	case .GAMEPAD_BUTTON_DOWN, .GAMEPAD_BUTTON_UP:
		b := ev.gbutton
		out.data = Gamepad_Button_Data {
			u32(b.which),
			sdl.GamepadButton(b.button),
			ev.type == .GAMEPAD_BUTTON_DOWN,
		}
	case .GAMEPAD_AXIS_MOTION:
		a := ev.gaxis
		axis := sdl.GamepadAxis(a.axis)
		if int(a.axis) >= GAMEPAD_AXES {
			axis = .INVALID
		}
		out.data = Gamepad_Axis_Data {
			u32(a.which),
			axis,
			a.value,
			normalize_gamepad_axis(a.value),
		}
	case .PINCH_BEGIN:
		input.pinch_total = 1
		return
	case .PINCH_UPDATE:
		scale := ev.pinch.scale
		if sdl_pinch_scale_is_total() {
			scale = pinch_ratio(&input.pinch_total, scale)
		}
		// SDL gives no position for a platform pinch.
		out.data = Pinch_Data {
			window_id = u32(ev.pinch.windowID),
			scale     = scale,
		}
	case .FINGER_DOWN, .FINGER_MOTION, .FINGER_UP, .FINGER_CANCELED:
		finger := sdl_finger_input(ev) or_return
		out.data = touch_pinch_feed(&input.touch, finger) or_return
	case:
		return
	}
	return out, true
}

// Converts pointer positions and motion, which SDL reports in window
// coordinates, to logic units. Scroll deltas and the pinch scale are not
// positions and stay.
event_to_logic_units :: proc(ev: ^App_Event, points_per_unit: f32) {
	assert(points_per_unit > 0, "points_per_unit must be > 0")
	#partial switch &v in ev.data {
	case Mouse_Motion_Data:
		v.x /= points_per_unit
		v.y /= points_per_unit
		v.xrel /= points_per_unit
		v.yrel /= points_per_unit
	case Mouse_Button_Data:
		v.x /= points_per_unit
		v.y /= points_per_unit
	case Mouse_Wheel_Data:
		v.mouse_x /= points_per_unit
		v.mouse_y /= points_per_unit
	case Pinch_Data:
		v.x /= points_per_unit
		v.y /= points_per_unit
		v.dx /= points_per_unit
		v.dy /= points_per_unit
	}
}

@(private = "file")
sdl_window_data :: proc(
	kind: Window_Event_Kind,
	ev: ^sdl.Event,
) -> Window_Data {
	return {kind = kind, window_id = u32(ev.window.windowID)}
}

// With the pixel size and display scale of the window, if it still exists.
@(private = "file")
sdl_sized_window_data :: proc(
	kind: Window_Event_Kind,
	ev: ^sdl.Event,
	fallback_width, fallback_height: i32,
) -> Window_Data {
	width, height := fallback_width, fallback_height
	scale: f32 = 1
	if window := sdl.GetWindowFromID(ev.window.windowID); window != nil {
		sdl.GetWindowSizeInPixels(window, &width, &height)
		scale = sdl.GetWindowDisplayScale(window)
	}
	return {
		kind,
		u32(ev.window.windowID),
		int(width),
		int(height),
		scale,
	}
}

// SDL documents the pinch scale as the change since the last update, but its
// Wayland and X11 backends (3.4.10) pass on the platform's value, which is the
// change since the pinch began.
@(private = "file")
sdl_pinch_scale_is_total :: proc() -> bool {
	driver := string(sdl.GetCurrentVideoDriver())
	return driver == "wayland" || driver == "x11"
}

// Only direct touch devices: a touchpad's fingers are not positions in the
// window, and its gestures arrive as pinch events.
@(private = "file")
sdl_finger_input :: proc(
	ev: ^sdl.Event,
) -> (
	input: Finger_Input,
	ok: bool,
) {
	f := ev.tfinger
	if sdl.GetTouchDeviceType(f.touchID) != .DIRECT {
		return
	}
	window := sdl.GetWindowFromID(f.windowID)
	w, h: i32
	if window == nil || !sdl.GetWindowSize(window, &w, &h) {
		return
	}
	kind: Finger_Kind = .Up
	if ev.type == .FINGER_DOWN {
		kind = .Down
	} else if ev.type == .FINGER_MOTION {
		kind = .Motion
	}
	return {
			kind,
			u32(f.windowID),
			u64(f.touchID),
			u64(f.fingerID),
			f.x * f32(w),
			f.y * f32(h),
		},
		true
}

@(private = "file")
sdl_open_gamepad :: proc(input: ^Sdl_Input, id: sdl.JoystickID) {
	for &slot, i in input.gamepads {
		if slot != nil {
			continue
		}
		slot = sdl.OpenGamepad(id)
		if slot != nil {
			input.gamepad_ids[i] = id
		} else {
			sdl.Log("yoguilib: cannot open gamepad: %s", sdl.GetError())
		}
		return
	}
	sdl.Log("yoguilib: gamepad table full, ignoring a gamepad")
}

@(private = "file")
sdl_close_gamepad :: proc(input: ^Sdl_Input, id: sdl.JoystickID) {
	for &slot, i in input.gamepads {
		if slot != nil && input.gamepad_ids[i] == id {
			sdl.CloseGamepad(slot)
			slot = nil
			return
		}
	}
}
