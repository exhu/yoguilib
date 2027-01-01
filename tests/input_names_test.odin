package tests

import "core:testing"
import sdl "vendor:sdl3"

import yg "../yoguilib"

@(private = "file")
key_event :: proc(
	key: sdl.Keycode,
	scancode: sdl.Scancode,
	mod: sdl.Keymod = {},
	down := true,
	repeat := false,
) -> yg.App_Event {
	return {
		data = yg.Key_Data {
			window_id = 1,
			key = key,
			scancode = scancode,
			mod = mod,
			down = down,
			repeat = repeat,
		},
	}
}

@(test)
test_key_chord_matches_key_down :: proc(t: ^testing.T) {
	f12 := yg.Key_Chord{sdl.K_F12, .F12, {}}
	alt_f12 := yg.Key_Chord{sdl.K_F12, .F12, sdl.KMOD_LALT}
	matches :: yg.key_chord_matches_key_down

	testing.expect(t, matches(f12, key_event(sdl.K_F12, .F12)))
	testing.expect(t, matches(f12, key_event(sdl.K_F12, .A)))
	testing.expect(t, matches(f12, key_event(sdl.K_A, .F12)))
	testing.expect(t, !matches(f12, key_event(sdl.K_A, .A)))
	testing.expect(t, !matches(f12, key_event(sdl.K_F12, .F12, repeat = true)))
	testing.expect(t, !matches(f12, key_event(sdl.K_F12, .F12, down = false)))
	testing.expect(t, !matches(f12, {data = yg.Quit_Data{}}))
	testing.expect(
		t,
		!matches(f12, key_event(sdl.K_F12, .F12, sdl.KMOD_LALT)),
	)
	testing.expect(t, !matches(alt_f12, key_event(sdl.K_F12, .F12)))
	testing.expect(
		t,
		!matches(
			alt_f12,
			key_event(sdl.K_F12, .F12, sdl.KMOD_LALT | sdl.KMOD_LCTRL),
		),
	)
	locks: sdl.Keymod = {.NUM, .CAPS, .SCROLL, .MODE}
	for mod in ([]sdl.Keymod{sdl.KMOD_RALT, sdl.KMOD_ALT}) {
		testing.expect(t, matches(alt_f12, key_event(sdl.K_F12, .F12, mod)))
	}
	testing.expect(
		t,
		matches(alt_f12, key_event(sdl.K_F12, .F12, sdl.KMOD_LALT | locks)),
	)
	testing.expect(t, matches(f12, key_event(sdl.K_F12, .F12, locks)))

	ctrl_shift_s := yg.Key_Chord {
		sdl.K_S,
		.S,
		sdl.KMOD_CTRL | sdl.KMOD_SHIFT,
	}
	both := sdl.KMOD_LCTRL | sdl.KMOD_RSHIFT
	testing.expect(t, matches(ctrl_shift_s, key_event(sdl.K_S, .S, both)))
	testing.expect(
		t,
		!matches(ctrl_shift_s, key_event(sdl.K_S, .S, sdl.KMOD_LCTRL)),
	)

	chords := []yg.Key_Chord{f12, ctrl_shift_s}
	any :: yg.key_chords_match_key_down
	testing.expect(t, any(chords, key_event(sdl.K_S, .S, both)))
	testing.expect(t, any(chords, key_event(sdl.K_F12, .F12)))
	testing.expect(t, !any(chords, key_event(sdl.K_Q, .Q)))
	testing.expect(t, !any(nil, key_event(sdl.K_F12, .F12)))
}

@(test)
test_key_chord_matches :: proc(t: ^testing.T) {
	kd :: proc(
		key: sdl.Keycode,
		scancode: sdl.Scancode,
		mod: sdl.Keymod = {},
	) -> yg.Key_Data {
		return {key = key, scancode = scancode, mod = mod, down = true}
	}
	m :: yg.key_chord_matches

	key_only := yg.Key_Chord{key = sdl.K_K}
	testing.expect(t, m(key_only, kd(sdl.K_K, .A)))
	testing.expect(t, !m(key_only, kd(sdl.K_J, .K)))
	scan_only := yg.Key_Chord{scancode = .K}
	testing.expect(t, m(scan_only, kd(sdl.K_J, .K)))
	testing.expect(t, !m(scan_only, kd(0, .UNKNOWN)))
	testing.expect(t, !m(key_only, kd(0, .UNKNOWN)))
	testing.expect(t, !m(key_only, kd(sdl.K_K, .K, sdl.KMOD_LSHIFT)))
	testing.expect(t, m(key_only, kd(sdl.K_K, .K, {.NUM, .CAPS})))

	question := yg.Key_Chord{key = sdl.K_QUESTION}
	slash := yg.Key_Chord{scancode = .SLASH, mods = sdl.KMOD_SHIFT}
	typed := kd(sdl.K_QUESTION, .SLASH, sdl.KMOD_LSHIFT)
	testing.expect(t, m(question, kd(sdl.K_QUESTION, .SLASH)))
	testing.expect(t, !m(question, typed))
	testing.expect(t, m(slash, typed))
	testing.expect(t, !m(slash, kd(sdl.K_SLASH, .SLASH)))
}

@(test)
test_key_chord_names :: proc(t: ^testing.T) {
	name :: proc(
		key: sdl.Keycode,
		scancode: sdl.Scancode,
		mods: sdl.Keymod = {},
	) -> string {
		return yg.key_chord_name(
			{key, scancode, mods},
			context.temp_allocator,
		)
	}
	testing.expect_value(t, name(sdl.K_SPACE, .SPACE), "Space")
	testing.expect_value(
		t,
		name(sdl.K_LEFT, .LEFT, sdl.KMOD_LSHIFT),
		"Shift+Left",
	)
	testing.expect_value(t, name(sdl.K_QUESTION, .UNKNOWN), "?")
	testing.expect_value(t, name(0, .SLASH, sdl.KMOD_SHIFT), "Shift+/")
	testing.expect_value(
		t,
		name(sdl.K_S, .S, sdl.KMOD_CTRL | sdl.KMOD_SHIFT | sdl.KMOD_ALT),
		"Ctrl+Alt+Shift+S",
	)
	testing.expect_value(t, name(0, .J), "J")
	testing.expect_value(t, name(sdl.K_KP_ENTER, .KP_ENTER), "Keypad Enter")

	names := []string {
		"A",
		"5",
		"F12",
		"[",
		"Return",
		"Escape",
		"Keypad Enter",
		"Ctrl+,",
		"Shift+/",
		"Ctrl+Alt+I",
		"Ctrl++",
		"PageUp",
		"?",
	}
	for n in names {
		c, ok := yg.key_chord_from_name(n)
		testing.expect(t, ok, n)
		testing.expect_value(
			t,
			yg.key_chord_name(c, context.temp_allocator),
			n,
		)
	}
	q, _ := yg.key_chord_from_name("ctrl+q")
	testing.expect_value(t, q, yg.Key_Chord{sdl.K_Q, .Q, sdl.KMOD_CTRL})
	question, _ := yg.key_chord_from_name("?")
	testing.expect(
		t,
		question.key == sdl.K_QUESTION && question.scancode == .UNKNOWN,
	)
	for n in ([]string{"", "Ctrl+", "NoSuchKey"}) {
		_, ok := yg.key_chord_from_name(n)
		testing.expect(t, !ok, n)
	}
}

@(test)
test_mod_helpers :: proc(t: ^testing.T) {
	testing.expect(
		t,
		yg.mod_groups_equal(sdl.KMOD_LCTRL, sdl.KMOD_RCTRL | {.NUM}),
	)
	testing.expect(t, !yg.mod_groups_equal(sdl.KMOD_LCTRL, {}))
	testing.expect_value(
		t,
		yg.mod_bit_from_key(sdl.K_RSHIFT, .UNKNOWN),
		sdl.KMOD_RSHIFT,
	)
	testing.expect_value(t, yg.mod_bit_from_key(0, .LGUI), sdl.KMOD_LGUI)
	testing.expect_value(
		t,
		yg.mod_bit_from_key(sdl.K_A, .A),
		sdl.Keymod{},
	)
}

@(test)
test_mouse_chords :: proc(t: ^testing.T) {
	for button in yg.Mouse_Button {
		if button != .None {
			name := yg.mouse_button_name(button)
			testing.expect_value(t, yg.mouse_button_from_name(name), button)
		}
	}
	testing.expect_value(t, yg.mouse_button_from_name("MOUSE4"), .X1)
	testing.expect_value(t, yg.mouse_button_from_name("Rmb"), .Right)
	testing.expect_value(t, yg.mouse_button_from_name("Unknown"), .None)
	testing.expect_value(t, yg.mouse_button_name(yg.Mouse_Button(99)), "")

	lmb := yg.Mouse_Chord{.Left, {}}
	ctrl_rmb := yg.Mouse_Chord{.Right, sdl.KMOD_CTRL}
	m :: yg.mouse_chord_matches
	testing.expect(t, m(lmb, 1, {}))
	testing.expect(t, m(lmb, 1, {.NUM, .CAPS}))
	testing.expect(t, !m(lmb, 3, {}) && !m(lmb, 1, sdl.KMOD_LCTRL))
	testing.expect(t, m(ctrl_rmb, 3, sdl.KMOD_RCTRL | {.CAPS}))
	testing.expect(
		t,
		!m(ctrl_rmb, 3, sdl.KMOD_LCTRL | sdl.KMOD_LSHIFT),
	)
	testing.expect(t, !m({}, 0, {}))

	name :: proc(c: yg.Mouse_Chord) -> string {
		return yg.mouse_chord_name(c, context.temp_allocator)
	}
	testing.expect_value(t, name(lmb), "LMB")
	testing.expect_value(t, name(ctrl_rmb), "Ctrl+RMB")
	testing.expect_value(
		t,
		name(
			{
				.X1,
				sdl.KMOD_LCTRL |
				sdl.KMOD_RALT |
				sdl.KMOD_LSHIFT |
				sdl.KMOD_LGUI,
			},
		),
		"Ctrl+Alt+Shift+Gui+Mouse4",
	)
	testing.expect_value(t, name({}), "")
	c, ok := yg.mouse_chord_from_name("ctrl+RMB")
	testing.expect(t, ok && c == ctrl_rmb)
	_, ok = yg.mouse_chord_from_name("Ctrl+Nope")
	testing.expect(t, !ok)
}

@(test)
test_gamepad_names :: proc(t: ^testing.T) {
	for i in 0 ..< yg.GAMEPAD_NAMED_BUTTONS {
		button := sdl.GamepadButton(i)
		name := yg.gamepad_button_name(button)
		testing.expect(t, name != "")
		testing.expect_value(t, yg.gamepad_button_from_name(name), button)
	}
	testing.expect_value(t, yg.gamepad_button_from_name("pad a"), .SOUTH)
	testing.expect_value(t, yg.gamepad_button_from_name("PAD D-UP"), .DPAD_UP)
	testing.expect_value(t, yg.gamepad_button_from_name(""), .INVALID)
	testing.expect_value(t, yg.gamepad_button_name(.INVALID), "")
	for i in 0 ..< yg.GAMEPAD_AXES {
		testing.expect(t, yg.gamepad_axis_name(sdl.GamepadAxis(i)) != "")
	}
	testing.expect_value(
		t,
		yg.gamepad_axis_name(.RIGHT_TRIGGER),
		"Pad RT",
	)
	testing.expect_value(t, yg.gamepad_axis_name(.INVALID), "")

	n :: yg.normalize_gamepad_axis
	testing.expect_value(t, n(0), 0)
	testing.expect_value(t, n(max(i16)), 1)
	testing.expect_value(t, n(min(i16)), -1)
	testing.expect(t, n(16384) > 0.49 && n(16384) < 0.51)
}
