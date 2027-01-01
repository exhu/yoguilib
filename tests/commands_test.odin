// Command registry, key system, JSON bindings and the tool controllers.
package tests

import "core:strings"
import "core:testing"
import sdl "vendor:sdl3"

import yg "../yoguilib"
import "../yoguilib/commands"
import "../yoguilib/utils"

@(private = "file")
Set :: struct {
	play, loop: commands.Command,
}

@(private = "file")
Fx :: struct {
	using controller: yg.Controller,
	host:             yg.Ui,
	reg:              ^commands.Registry,
	set:              Set,
	ids:              [dynamic]yg.Event_Id,
	payloads:         [dynamic]commands.Command_Payload,
}

@(private = "file", rodata)
FX_PROCS := yg.Controller_Procs {
	handle_event = proc(c: ^yg.Controller, ev: yg.App_Event) -> bool {
		f := (^Fx)(c.data)
		v, ok := ev.data.(yg.View_Data)
		if ok {
			append(&f.ids, v.id)
			p, _ := yg.payload_get(v.payload, commands.Command_Payload)
			append(&f.payloads, p)
		}
		return ok
	},
}

@(private = "file")
fx_init :: proc(f: ^Fx) {
	yg.ui_init_headless(&f.host)
	f.procs = &FX_PROCS
	f.data = f
	yg.ui_push_controller(&f.host, f)
	f.reg = commands.registry_of(&f.host)
	commands.register_set(
		f.reg,
		&f.set,
		"app",
		{
			{field = "play", label = "Play"},
			{field = "loop", label = "Loop", checkable = true},
		},
	)
}

@(private = "file")
fx_destroy :: proc(f: ^Fx) {
	yg.ui_destroy(&f.host)
	delete(f.ids)
	delete(f.payloads)
}

@(private = "file")
send :: proc(f: ^Fx, data: yg.Event_Data) {
	yg.ui_send_event(&f.host, {data = data})
	yg.ui_run_queued_events(&f.host)
}

@(private = "file")
key :: proc(
	f: ^Fx,
	code: sdl.Keycode,
	down: bool,
	mod := sdl.Keymod{},
	repeat := false,
) {
	send(
		f,
		yg.Key_Data {
			key = code,
			scancode = sdl.GetScancodeFromKey(code, nil),
			mod = mod,
			down = down,
			repeat = repeat,
		},
	)
}

@(test)
test_command_inputs :: proc(t: ^testing.T) {
	f: Fx
	fx_init(&f)
	defer fx_destroy(&f)
	play := f.set.play.id
	commands.bind(
		f.reg,
		{trigger = yg.Key_Chord{key = sdl.K_SPACE}, command = play},
	)
	commands.bind(
		f.reg,
		{trigger = yg.Mouse_Chord{.Right, sdl.KMOD_CTRL}, command = play},
	)
	commands.bind(
		f.reg,
		{trigger = sdl.GamepadButton.SOUTH, command = play, release = true},
	)
	testing.expect_value(
		t,
		commands.shortcut_text(f.reg, play, context.temp_allocator),
		"Space / Ctrl+RMB / Pad A",
	)

	key(&f, sdl.K_SPACE, true)
	testing.expect_value(t, len(f.ids), 1)
	testing.expect_value(t, f.payloads[0].source, commands.Source.Key)
	// a repeat is consumed without `repeat`
	key(&f, sdl.K_SPACE, true, repeat = true)
	key(&f, sdl.K_SPACE, false)
	testing.expect_value(t, len(f.ids), 1)

	key(&f, sdl.K_LCTRL, true)
	send(&f, yg.Mouse_Button_Data{button = 3, down = true})
	testing.expect_value(t, len(f.ids), 2)
	testing.expect_value(t, f.payloads[1].source, commands.Source.Mouse)

	// release bindings fire on letting go, even if disabled meanwhile
	send(&f, yg.Gamepad_Button_Data{7, .SOUTH, true})
	testing.expect_value(t, len(f.ids), 2)
	commands.set_enabled(f.reg, play, false)
	send(&f, yg.Gamepad_Button_Data{7, .SOUTH, false})
	testing.expect_value(t, len(f.ids), 3)
	testing.expect_value(t, f.payloads[2].phase, commands.Phase.Release)
	// a disabled command does not consume or fire
	key(&f, sdl.K_SPACE, true)
	testing.expect_value(t, len(f.ids), 3)
	commands.set_enabled(f.reg, play, true)

	// held bindings are released by focus loss and a blocking context
	send(&f, yg.Gamepad_Button_Data{7, .SOUTH, true})
	send(&f, yg.Window_Data{kind = .Focus_Lost})
	testing.expect_value(t, len(f.ids), 4)
	send(&f, yg.Gamepad_Button_Data{7, .SOUTH, true})
	yg.ui_push_input_context(&f.host, "modal", true)
	yg.ui_run_queued_events(&f.host)
	testing.expect_value(t, len(f.ids), 5)
	key(&f, sdl.K_SPACE, true)
	testing.expect_value(t, len(f.ids), 5)
	testing.expect(t, yg.ui_pop_input_context(&f.host, "modal"))
	testing.expect(t, !yg.ui_pop_input_context(&f.host, yg.MAIN_INPUT_CONTEXT))
}

@(test)
test_command_rebind_and_json :: proc(t: ^testing.T) {
	f: Fx
	fx_init(&f)
	defer fx_destroy(&f)
	play, loop := f.set.play.id, f.set.loop.id
	result := commands.bind_defaults(
		f.reg,
		`{"version": 2, "bindings": {
		  "app.play": ["Space"],
		  "app.loop": [{"key": "L", "hold": true}],
		  "app.none": ["X"]}}`,
	)
	testing.expect_value(t, result.applied, 2)
	testing.expect_value(t, result.skipped, 1)
	testing.expect_value(t, len(commands.bindings(f.reg, loop)), 2)
	testing.expect(t, !commands.has_custom_bindings(f.reg, play))

	// swapping
	l, _ := yg.key_chord_from_name("L")
	space, _ := yg.key_chord_from_name("Space")
	r := commands.rebind(f.reg, {trigger = l, command = play}, swap = true)
	testing.expect(t, r.applied && r.displaced == loop)
	testing.expect(t, commands.has_custom_bindings(f.reg, loop))
	text := commands.export_overrides(f.reg, context.temp_allocator)
	testing.expect(t, strings.contains(text, `"app.play"`))

	commands.reset_all_bindings(f.reg)
	testing.expect(t, !commands.has_custom_bindings(f.reg, play))
	imported := commands.import_overrides(f.reg, text)
	testing.expect_value(t, imported.applied, 2)
	testing.expect_value(t, imported.skipped, 0)
	again := commands.export_overrides(f.reg, context.temp_allocator)
	testing.expect_value(t, again, text)

	testing.expect(t, commands.unbind_in_context(f.reg, play, ""))
	testing.expect(t, !commands.unbind_in_context(f.reg, play, ""))
	commands.reset_bindings(f.reg, play)
	testing.expect_value(t, len(commands.bindings(f.reg, play)), 1)
	commands.replace_in_context(f.reg, loop, "", {{trigger = space}})
	testing.expect_value(t, len(commands.bindings(f.reg, play)), 0)

	for bad in ([]string{"{", "[]", `{"version": 1}`, "{}"}) {
		bad_result := commands.import_overrides(f.reg, bad)
		testing.expect_value(t, bad_result.skipped, 1)
	}
	entries := commands.import_overrides(
		f.reg,
		`{"bindings": {"app.play": [1, {"key": "nope"},
		  {"key": "A", "hold": true, "release": true},
		  {"key": "A", "extra": 1}]}}`,
	)
	testing.expect_value(t, entries.skipped, 4)
	testing.expect_value(t, entries.applied, 0)
}

@(test)
test_command_press_action_mirrors_state :: proc(t: ^testing.T) {
	f: Fx
	fx_init(&f)
	defer fx_destroy(&f)
	w := yg.widget_create(&f.host)
	yg.ui_set_root(&f.host, w)
	commands.set_enabled(f.reg, f.set.loop.id, false)
	yg.widget_add_press_action(w, {})
	yg.widget_add_focus(w)
	commands.press_action_bind(f.reg, w, f.set.loop.id)
	commands.set_checked(f.reg, f.set.loop.id, true)
	yg.ui_run_queued_events(&f.host)
	commands.set_enabled(f.reg, f.set.loop.id, true)
	yg.ui_run_queued_events(&f.host)
	yg.ui_focus_widget(&f.host, w)
	key(&f, sdl.K_RETURN, true)
	key(&f, sdl.K_RETURN, false)
	testing.expect_value(t, len(f.ids), 1)
	testing.expect_value(t, f.payloads[0].source, commands.Source.Button)
}

@(test)
test_ui_scale_and_debug_draw :: proc(t: ^testing.T) {
	testing.expect_value(t, utils.ui_scale_step(100, 1), 110)
	testing.expect_value(t, utils.ui_scale_step(105, -1), 100)
	testing.expect_value(t, utils.ui_scale_step(400, 1), 400)
	testing.expect_value(t, utils.ui_scale_step(50, -1), 50)

	f: Fx
	fx_init(&f)
	defer fx_destroy(&f)
	root := yg.widget_create(&f.host)
	yg.ui_set_root(&f.host, root)
	scale := utils.ui_scale_controller_push(&f.host)
	debug := utils.debug_draw_controller_push(&f.host)
	key(&f, sdl.K_EQUALS, true, sdl.KMOD_LCTRL)
	testing.expect_value(t, scale.percent, 110)
	testing.expect_value(t, f.host.units_scaling, 1.1)
	key(&f, sdl.K_0, true, sdl.KMOD_LCTRL)
	testing.expect_value(t, scale.percent, 100)

	key(&f, sdl.K_F12, true, sdl.KMOD_LALT)
	testing.expect(t, root.debug_draw != nil)
	testing.expect_value(t, utils.debug_draw_state(debug).name, "all")
	key(&f, sdl.K_F12, true, sdl.KMOD_LALT)
	testing.expect(t, root.debug_draw.draw_hidden)
	key(&f, sdl.K_F12, true, sdl.KMOD_LALT)
	testing.expect(t, root.debug_draw == nil)

	path := utils.screenshot_path(
		"dir",
		"shot",
		{year = 2027, month = 1, day = 2, hour = 3, minute = 4, second = 5},
	)
	testing.expect_value(t, path, "dir/shot-20270102-030405.png")
}
