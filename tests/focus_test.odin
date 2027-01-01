// Keyboard: focus, activation, key events and access keys, headless.
package tests

import "core:testing"
import sdl "vendor:sdl3"

import yg "../yoguilib"

@(private = "file")
Fx :: struct {
	using controller: yg.Controller,
	host:             yg.Ui,
	root:             ^yg.Widget,
	// View events in order, and their widgets and payloads.
	ids:              [dynamic]yg.Event_Id,
	widgets:          [dynamic]yg.Widget_Handle,
	payload:          yg.Payload,
}

@(private = "file", rodata)
FX_PROCS := yg.Controller_Procs {
	handle_event = proc(c: ^yg.Controller, ev: yg.App_Event) -> bool {
		f := (^Fx)(c.data)
		v, ok := ev.data.(yg.View_Data)
		if ok {
			append(&f.ids, v.id)
			append(&f.widgets, v.widget)
			f.payload = v.payload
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
	f.root = yg.widget_create(&f.host, "root")
	yg.ui_set_root(&f.host, f.root)
}

@(private = "file")
fx_destroy :: proc(f: ^Fx) {
	yg.ui_destroy(&f.host)
	delete(f.ids)
	delete(f.widgets)
}

@(private = "file")
add :: proc(
	f: ^Fx,
	parent: ^yg.Widget,
	focus: yg.Focus = {},
	name := "",
) -> ^yg.Widget {
	w := yg.widget_create(&f.host, name)
	yg.widget_add_child(parent, w)
	yg.widget_add_focus(w, focus)
	return w
}

@(private = "file")
key :: proc(
	f: ^Fx,
	code: sdl.Keycode,
	down := true,
	mod := sdl.Keymod{},
	repeat := false,
) {
	yg.ui_send_event(
		&f.host,
		{
			data = yg.Key_Data {
				key = code,
				mod = mod,
				down = down,
				repeat = repeat,
			},
		},
	)
	yg.ui_run_queued_events(&f.host)
}

@(private = "file")
tap :: proc(f: ^Fx, code: sdl.Keycode, mod := sdl.Keymod{}) {
	key(f, code, true, mod)
	key(f, code, false, mod)
}

@(private = "file")
focused :: proc(f: ^Fx) -> ^yg.Widget {
	return yg.ui_focused_widget(&f.host)
}

@(test)
test_focus_tab_groups_and_scope :: proc(t: ^testing.T) {
	f: Fx
	fx_init(&f)
	defer fx_destroy(&f)
	g1 := yg.widget_create(&f.host)
	yg.widget_add_child(f.root, g1)
	yg.widget_add_focus(g1, {focus_root = true, skip = true})
	g2 := yg.widget_create(&f.host)
	yg.widget_add_child(f.root, g2)
	yg.widget_add_focus(
		g2,
		{focus_root = true, skip = true, group_name = "two"},
	)
	a := add(&f, g1)
	b := add(&f, g1)
	skipped := add(&f, g1, {skip = true})
	quiet := add(&f, g1, {no_tab_stop = true})
	c := add(&f, g2)
	d := add(&f, g2)

	tap(&f, sdl.K_TAB)
	testing.expect(t, focused(&f) == a && f.host.focus_visible)
	testing.expect(t, a.focus.focused && a.focus.focus_visible)
	tap(&f, sdl.K_TAB)
	testing.expect(t, focused(&f) == b && !a.focus.focused)
	tap(&f, sdl.K_TAB)
	testing.expect(t, focused(&f) == a)
	tap(&f, sdl.K_TAB, sdl.KMOD_LSHIFT)
	testing.expect(t, focused(&f) == b)
	// repeats cycle too
	key(&f, sdl.K_TAB, repeat = true)
	testing.expect(t, focused(&f) == a)

	tap(&f, sdl.K_F6)
	testing.expect(t, focused(&f) == c)
	tap(&f, sdl.K_TAB)
	tap(&f, sdl.K_F6)
	testing.expect(t, focused(&f) == a)
	// the group remembers its member
	tap(&f, sdl.K_F6, sdl.KMOD_LSHIFT)
	testing.expect(t, focused(&f) == d)

	yg.ui_focus_widget(&f.host, skipped)
	testing.expect(t, focused(&f) == d)
	yg.ui_focus_widget(&f.host, quiet)
	testing.expect(t, focused(&f) == quiet)
	testing.expect(t, yg.ui_focus_group(&f.host, "two"))
	testing.expect(t, focused(&f) == d)
	testing.expect(t, !yg.ui_focus_group(&f.host, "none"))

	// a modal root limits the scope
	dialog := add(&f, f.root, {modal_root = true, skip = true})
	ok := add(&f, dialog)
	tap(&f, sdl.K_TAB)
	testing.expect(t, focused(&f) == ok)
	tap(&f, sdl.K_TAB)
	testing.expect(t, focused(&f) == ok)
	yg.widget_update_input_enabled(dialog, false)
	tap(&f, sdl.K_TAB)
	testing.expect(t, focused(&f) != nil && focused(&f) != ok)

	// releasing the focused widget clears the focus
	yg.ui_release_widget(&f.host, focused(&f))
	testing.expect(t, focused(&f) == nil && !f.host.focus_visible)
	yg.ui_clear_focus(&f.host)
}

@(test)
test_focus_events :: proc(t: ^testing.T) {
	f: Fx
	fx_init(&f)
	defer fx_destroy(&f)
	gained := yg.event_register(&f.host.events, "in")
	lost := yg.event_register(&f.host.events, "out")
	a := add(&f, f.root, {focus_in = gained, focus_out = lost})
	b := add(&f, f.root, {focus_in = gained})
	// marked before any focus exists
	b.focus.focused = true
	tap(&f, sdl.K_TAB)
	testing.expect(t, focused(&f) == b)
	tap(&f, sdl.K_TAB)
	testing.expect_value(t, len(f.ids), 2)
	testing.expect(t, f.ids[1] == gained && f.widgets[1] == a.handle)
	tap(&f, sdl.K_TAB)
	testing.expect_value(t, len(f.ids), 4)
	testing.expect(t, f.ids[2] == lost && f.ids[3] == gained)
	testing.expect_value(t, f.host.input_state.state.mode, .Widget_Focus)
}

@(test)
test_key_activation :: proc(t: ^testing.T) {
	f: Fx
	fx_init(&f)
	defer fx_destroy(&f)
	activate := yg.event_register(&f.host.events, "activate")
	press := yg.event_register(&f.host.events, "press")
	ok := yg.event_register(&f.host.events, "ok")
	a := add(&f, f.root)
	yg.widget_add_keyboard_event(a, {activate})
	state := yg.widget_add_press_state(a)
	b := add(&f, f.root)
	yg.widget_add_press_action(b, {event = press})
	tap(&f, sdl.K_TAB)

	key(&f, sdl.K_RETURN)
	testing.expect(t, state.by_key && len(f.ids) == 0)
	key(&f, sdl.K_RETURN, repeat = true)
	key(&f, sdl.K_RETURN, false)
	testing.expect(t, !state.by_key)
	testing.expect_value(t, len(f.ids), 1)
	tap(&f, sdl.K_SPACE)
	testing.expect_value(t, len(f.ids), 2)
	tap(&f, sdl.K_RETURN, sdl.KMOD_LCTRL)
	testing.expect_value(t, len(f.ids), 2)

	// the focus moved while held: nothing is sent
	key(&f, sdl.K_RETURN)
	tap(&f, sdl.K_TAB)
	key(&f, sdl.K_RETURN, false)
	testing.expect_value(t, len(f.ids), 2)
	tap(&f, sdl.K_RETURN)
	testing.expect(t, len(f.ids) == 3 && f.ids[2] == press)

	// the default button of a dialog takes Enter
	dialog := add(&f, f.root, {modal_root = true, skip = true})
	field := add(&f, dialog)
	yg.widget_add_keyboard_event(field, {activate})
	button := yg.widget_create(&f.host)
	yg.widget_add_child(dialog, button)
	yg.widget_add_press_action(button, {event = ok})
	yg.widget_add_default_button(button)
	yg.ui_focus_widget(&f.host, field)
	testing.expect(t, yg.ui_default_button(&f.host) == button)
	tap(&f, sdl.K_RETURN)
	testing.expect(t, f.ids[len(f.ids) - 1] == ok)
	tap(&f, sdl.K_SPACE)
	testing.expect(t, f.ids[len(f.ids) - 1] == activate)
	yg.widget_update_input_enabled(button, false)
	tap(&f, sdl.K_RETURN)
	testing.expect(t, f.ids[len(f.ids) - 1] == activate)
}

@(test)
test_key_events :: proc(t: ^testing.T) {
	f: Fx
	fx_init(&f)
	defer fx_destroy(&f)
	left := yg.event_register(&f.host.events, "left")
	typed := yg.event_register(&f.host.events, "typed")
	any_key := yg.event_register(&f.host.events, "any")
	other := yg.event_register(&f.host.events, "other")
	a := add(&f, f.root)
	keys := yg.widget_add_key_events(
		a,
		{
			bindings = {{chord = {key = sdl.K_LEFT}, event = left}},
			typed = typed,
		},
	)
	unfocused := yg.widget_create(&f.host)
	yg.widget_add_child(f.root, unfocused)
	yg.widget_add_key_events(
		unfocused,
		{bindings = {{chord = {key = sdl.K_UP}, event = other}}},
	)
	tap(&f, sdl.K_LEFT)
	testing.expect_value(t, len(f.ids), 0)
	tap(&f, sdl.K_TAB)
	tap(&f, sdl.K_LEFT)
	testing.expect(t, len(f.ids) == 1 && f.ids[0] == left)
	key(&f, sdl.K_LEFT, repeat = true)
	testing.expect_value(t, len(f.ids), 1)
	tap(&f, sdl.K_A)
	testing.expect(t, len(f.ids) == 2 && f.ids[1] == typed)
	code, ok := yg.payload_get(f.payload, sdl.Keycode)
	testing.expect(t, ok && code == sdl.K_A)
	tap(&f, sdl.K_F1)
	testing.expect_value(t, len(f.ids), 2)
	keys.any_key = any_key
	tap(&f, sdl.K_F1)
	testing.expect(t, f.ids[len(f.ids) - 1] == any_key)
	tap(&f, sdl.K_LSHIFT)
	testing.expect_value(t, len(f.ids), 3)
	keys.inactive = true
	tap(&f, sdl.K_LEFT)
	testing.expect_value(t, len(f.ids), 3)
	keys.inactive = false
	// `any_key` with `captures_focused` takes Tab too
	b := add(&f, f.root)
	keys.captures_focused = true
	tap(&f, sdl.K_TAB)
	testing.expect(t, focused(&f) == a && f.ids[len(f.ids) - 1] == any_key)
	keys.captures_focused = false
	tap(&f, sdl.K_TAB)
	testing.expect(t, focused(&f) == b)
}

@(test)
test_access_keys :: proc(t: ^testing.T) {
	f: Fx
	fx_init(&f)
	defer fx_destroy(&f)
	save := yg.event_register(&f.host.events, "save")
	field := add(&f, f.root)
	button := add(&f, f.root)
	yg.widget_add_press_action(button, {event = save})
	yg.widget_add_access_key(button, {key = 'S'})
	label := yg.widget_create(&f.host)
	yg.widget_add_child(f.root, label)
	yg.widget_add_access_key(
		label,
		{key = 'n', action = .Focus, target = field.handle},
	)

	alt := sdl.KMOD_LALT
	key(&f, sdl.K_LALT, mod = alt)
	key(&f, sdl.K_N, mod = alt)
	testing.expect(t, focused(&f) == field)
	// its text does not reach anything
	yg.ui_send_event(&f.host, yg.event_text_input(0, "n"))
	yg.ui_run_queued_events(&f.host)
	key(&f, sdl.K_N, false, alt)
	key(&f, sdl.K_S, mod = alt)
	testing.expect(t, focused(&f) == button)
	testing.expect_value(t, len(f.ids), 0)
	key(&f, sdl.K_S, false, alt)
	testing.expect(t, len(f.ids) == 1 && f.ids[0] == save)

	// a shared key moves the focus and activates nothing
	twin := add(&f, f.root)
	yg.widget_add_access_key(twin, {key = 's'})
	key(&f, sdl.K_S, mod = alt)
	testing.expect(t, focused(&f) == twin)
	key(&f, sdl.K_S, false, alt)
	key(&f, sdl.K_S, mod = alt)
	testing.expect(t, focused(&f) == button)
	key(&f, sdl.K_S, false, alt)
	testing.expect_value(t, len(f.ids), 1)
	// AltGr is not Alt
	key(&f, sdl.K_N, mod = {.RALT, .MODE})
	testing.expect(t, focused(&f) == button)
}
