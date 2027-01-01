// Controls, UI layers, the switcher and tooltip systems: real input through
// the loop on an offscreen window.
package gl_tests

import "core:testing"
import sdl "vendor:sdl3"

import yg "../../yoguilib"
import "../../yoguilib/commands"
import "../../yoguilib/controls"

@(private = "file")
Seen :: struct {
	id:           yg.Event_Id,
	widget, view: yg.Widget_Handle,
	payload:      yg.Payload,
}

@(private = "file")
Fx :: struct {
	using controller: yg.Controller,
	host:             yg.Ui,
	root:             ^yg.Widget,
	seen:             [dynamic]Seen,
	now:              i64,
	// Released by the controller when it gets any event.
	doomed:           ^yg.Widget,
}

@(private = "file", rodata)
FX_PROCS := yg.Controller_Procs {
	handle_event = proc(c: ^yg.Controller, ev: yg.App_Event) -> bool {
		f := (^Fx)(c.data)
		v, ok := ev.data.(yg.View_Data)
		if ok {
			append(
				&f.seen,
				Seen{v.id, v.widget, v.view_widget, v.payload},
			)
			if f.doomed != nil {
				yg.ui_release_widget(&f.host, f.doomed)
				f.doomed = nil
			}
		}
		return ok
	},
}

@(private = "file")
fx_init :: proc(f: ^Fx, t: ^testing.T) -> bool {
	yg.ui_init_headless(&f.host)
	if !gl_test_window_init(t, &f.host.window, "controls") {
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
	return true
}

@(private = "file")
fx_destroy :: proc(f: ^Fx) {
	yg.window_destroy(&f.host.window)
	yg.ui_destroy(&f.host)
	delete(f.seen)
}

@(private = "file")
id_of :: proc(f: ^Fx, name: string) -> yg.Event_Id {
	return yg.event_register(&f.host.events, name)
}

// One frame of `ms`: updates, layout and paint.
@(private = "file")
frame :: proc(f: ^Fx, ms: int = 16) {
	f.now += i64(ms) * 1_000_000
	yg.ui_request_system_update(&f.host)
	yg.ui_run_queued_events(&f.host)
	yg.pipeline_render_frame(&f.host)
	yg.ui_run_queued_events(&f.host)
}

// Frames until the fades end.
@(private = "file")
settle :: proc(f: ^Fx) {
	for _ in 0 ..< 40 {
		frame(f)
	}
}

@(private = "file")
send :: proc(f: ^Fx, data: yg.Event_Data) {
	yg.ui_send_event(&f.host, {data = data})
	yg.ui_run_queued_events(&f.host)
}

@(private = "file")
move :: proc(f: ^Fx, x, y: f32) {
	send(f, yg.Mouse_Motion_Data{x = x, y = y})
}

@(private = "file")
mouse :: proc(f: ^Fx, x, y: f32, down: bool) {
	send(
		f,
		yg.Mouse_Button_Data {
			x = x,
			y = y,
			button = 1,
			down = down,
			clicks = 1,
		},
	)
	yg.ui_run_queued_events(&f.host)
}

@(private = "file")
click :: proc(f: ^Fx, x, y: f32) {
	move(f, x, y)
	mouse(f, x, y, true)
	mouse(f, x, y, false)
}

@(private = "file")
center :: proc(w: ^yg.Widget) -> (x, y: f32) {
	r := yg.widget_window_rect(w)
	return r.x + r.width / 2, r.y + r.height / 2
}

@(private = "file")
click_on :: proc(f: ^Fx, w: ^yg.Widget) {
	x, y := center(w)
	click(f, x, y)
}

@(private = "file")
key :: proc(
	f: ^Fx,
	code: sdl.Keycode,
	scancode: sdl.Scancode,
	down: bool,
	mod: sdl.Keymod = {},
) {
	send(
		f,
		yg.Key_Data {
			key = code,
			scancode = scancode,
			down = down,
			mod = mod,
		},
	)
	yg.ui_run_queued_events(&f.host)
}

@(private = "file")
tap :: proc(f: ^Fx, code: sdl.Keycode, scancode: sdl.Scancode) {
	key(f, code, scancode, true)
	key(f, code, scancode, false)
}

// The ids of the events since the last call.
@(private = "file")
take :: proc(f: ^Fx) -> []yg.Event_Id {
	ids := make([dynamic]yg.Event_Id, context.temp_allocator)
	for s in f.seen {
		append(&ids, s.id)
	}
	clear(&f.seen)
	return ids[:]
}

@(private = "file")
count :: proc(f: ^Fx) -> int {
	return len(take(f))
}

@(private = "file")
bg_is :: proc(w: ^yg.Widget, role: yg.Color_Role) -> bool {
	c, ok := w.background.color.(yg.Color_Role)
	return ok && c == role
}

@(test)
test_button :: proc(t: ^testing.T) {
	f: Fx
	if !fx_init(&f, t) {
		return
	}
	defer fx_destroy(&f)
	ok := id_of(&f, "ok")

	b := controls.button(
		&f.host,
		f.root,
		{rect = {10, 10, 0, 0}, text = "OK", action = ok},
	)
	off := controls.button(
		&f.host,
		f.root,
		{rect = {10, 60, 80, 30}, action = ok, disabled = true},
	)
	settle(&f)
	testing.expect(t, b.name == "button")
	testing.expect_value(t, b.rect.width, 100)
	testing.expect_value(t, b.rect.height, 36)
	testing.expect(t, b.focus != nil && b.handle_input)
	testing.expect(t, b.state_look.style.focused != nil)
	testing.expect(t, bg_is(off, .Control_Disabled_Bg))

	click_on(&f, b)
	testing.expect_value(t, len(f.seen), 1)
	testing.expect(t, f.seen[0].id == ok && f.seen[0].widget == b.handle)
	clear(&f.seen)
	click_on(&f, off)
	testing.expect_value(t, count(&f), 0)

	yg.ui_focus_widget(&f.host, b)
	tap(&f, sdl.K_RETURN, .RETURN)
	testing.expect_value(t, count(&f), 1)

	// own resting colors get no focus colors and no accent border
	own := yg.button_style_default()
	own.normal.bg = yg.Color_Role.Danger_Bg
	c := controls.button(
		&f.host,
		f.root,
		{style = own, default_button = true, shape = controls.Button_Shape{}},
	)
	testing.expect(t, c.state_look.style.focused == nil)
	testing.expect(t, c.border == nil && c.background.style == .Rect)
	d := controls.button(&f.host, f.root, {default_button = true})
	border, _ := d.border.color.(yg.Color_Role)
	testing.expect_value(t, border, yg.Color_Role.Accent_Border)
	icon := controls.button(
		&f.host,
		f.root,
		{text = "x", icon = yg.Vector_Icon{fill = "M4 4H20V20Z"}},
	)
	testing.expect(t, icon.icon != nil && icon.text.caption == "")
	testing.expect(t, icon.tooltip == nil)
}

@(test)
test_button_repeat_and_access_key :: proc(t: ^testing.T) {
	f: Fx
	if !fx_init(&f, t) {
		return
	}
	defer fx_destroy(&f)
	step := id_of(&f, "step")
	b := controls.button(
		&f.host,
		f.root,
		{
			rect = {10, 10, 80, 30},
			text = "Step",
			action = step,
			trigger = .Press,
			repeat = {true, 300, 50},
			access_key = 's',
		},
	)
	settle(&f)
	x, y := center(b)
	move(&f, x, y)
	mouse(&f, x, y, true)
	testing.expect_value(t, count(&f), 1)
	frame(&f, 310)
	frame(&f, 60)
	testing.expect(t, count(&f) >= 1)
	mouse(&f, x, y, false)
	frame(&f, 300)
	testing.expect_value(t, count(&f), 0)

	key(&f, sdl.K_LALT, .LALT, true, sdl.KMOD_LALT)
	key(&f, sdl.K_S, .S, true, sdl.KMOD_LALT)
	key(&f, sdl.K_S, .S, false, sdl.KMOD_LALT)
	testing.expect_value(t, count(&f), 1)
}

@(test)
test_button_command :: proc(t: ^testing.T) {
	f: Fx
	if !fx_init(&f, t) {
		return
	}
	defer fx_destroy(&f)
	Cmds :: struct {
		play, loop: commands.Command,
	}
	cmds: Cmds
	r := commands.registry_of(&f.host)
	commands.register_set(
		r,
		&cmds,
		"test.btn",
		{
			{field = "play", label = "Play"},
			{field = "loop", label = "Loop", checkable = true},
		},
	)
	chord := yg.Key_Chord{sdl.K_K, .K, {}}
	commands.bind(r, {trigger = chord, command = cmds.play.id})

	play := controls.button(
		&f.host,
		f.root,
		{rect = {10, 10, 80, 30}, command = cmds.play.id},
	)
	commands.set_checked(r, cmds.loop.id, true)
	loop := controls.button(
		&f.host,
		f.root,
		{rect = {100, 10, 80, 30}, command = cmds.loop.id},
	)
	own := controls.button(
		&f.host,
		f.root,
		{
			rect = {200, 10, 80, 30},
			command = cmds.play.id,
			tooltip = "Custom",
			disabled = true,
		},
	)
	testing.expect_value(t, play.tooltip.text, "Play (K)")
	testing.expect_value(t, loop.tooltip.text, "Loop")
	testing.expect_value(t, own.tooltip.text, "Custom")
	settle(&f)
	testing.expect(t, own.input_disabled)
	testing.expect(t, bg_is(loop, .Toggle_Bg))

	click_on(&f, play)
	testing.expect_value(t, len(f.seen), 1)
	p, _ := yg.payload_get(f.seen[0].payload, commands.Command_Payload)
	testing.expect(t, f.seen[0].id == cmds.play.id && p.source == .Button)
	clear(&f.seen)

	commands.set_enabled(r, cmds.play.id, false)
	commands.set_checked(r, cmds.loop.id, false)
	settle(&f)
	testing.expect(t, play.input_disabled)
	testing.expect(t, bg_is(loop, .Control_Bg))
	click_on(&f, play)
	testing.expect_value(t, count(&f), 0)
	commands.set_enabled(r, cmds.play.id, true)
	settle(&f)
	testing.expect(t, !play.input_disabled && !own.input_disabled)
}

@(test)
test_checkbox :: proc(t: ^testing.T) {
	f: Fx
	if !fx_init(&f, t) {
		return
	}
	defer fx_destroy(&f)
	user := id_of(&f, "user")
	m: controls.Checkbox_Model
	c := controls.checkbox(
		&f.host,
		f.root,
		{
			rect = {10, 10, 0, 0},
			text = "Caption",
			model = &m,
			action = user,
			tooltip = "Hint",
			access_key = 'c',
		},
	)
	plain := controls.checkbox(
		&f.host,
		f.root,
		{rect = {10, 60, 0, 0}, not_focusable = true, hidden = true},
	)
	wide := controls.checkbox(
		&f.host,
		f.root,
		{rect = {10, 100, 0, 0}, text = "x", width = yg.Dimension{200, .Fixed}},
	)
	settle(&f)
	box, label := c.children[0], c.children[1]
	testing.expect(t, c.name == "checkbox" && c.focus != nil)
	testing.expect_value(t, box.rect.width, 18)
	testing.expect_value(t, box.rect.x, 4)
	testing.expect_value(t, label.rect.x, 30)
	testing.expect_value(t, c.tooltip.text, "Hint")
	testing.expect(t, plain.focus == nil && plain.children[1].hidden)
	testing.expect(t, plain.tooltip == nil)
	testing.expect_value(t, wide.children[1].rect.width, 200 - 4 - 30)

	click_on(&f, c)
	testing.expect_value(t, len(f.seen), 1)
	testing.expect(t, f.seen[0].id == user && f.seen[0].widget == c.handle)
	clear(&f.seen)
	testing.expect(t, !m.checked)
	yg.ui_focus_widget(&f.host, c)
	tap(&f, sdl.K_RETURN, .RETURN)
	tap(&f, sdl.K_SPACE, .SPACE)
	testing.expect_value(t, count(&f), 2)
	key(&f, sdl.K_LALT, .LALT, true, sdl.KMOD_LALT)
	key(&f, sdl.K_C, .C, true, sdl.KMOD_LALT)
	key(&f, sdl.K_C, .C, false, sdl.KMOD_LALT)
	key(&f, sdl.K_LALT, .LALT, false)
	testing.expect_value(t, count(&f), 1)

	settle(&f)
	testing.expect(t, bg_is(box, .Field_Bg))
	testing.expect(t, !controls.checkbox_is_checked(c))
	controls.checkbox_model_set_checked(&m, true)
	settle(&f)
	testing.expect(t, controls.checkbox_is_checked(c))
	testing.expect(t, bg_is(box, .Toggle_Bg))

	controls.checkbox_model_set_enabled(&m, false)
	settle(&f)
	testing.expect(t, c.input_disabled)
	testing.expect(t, bg_is(box, .Control_Disabled_Bg))
	color, _ := label.text.color.(yg.Color_Role)
	testing.expect_value(t, color, yg.Color_Role.Text_Disabled)
	click_on(&f, c)
	testing.expect_value(t, count(&f), 0)
	controls.checkbox_model_set_enabled(&m, true)
	controls.checkbox_model_set_checked(&m, false)
	settle(&f)
	testing.expect(t, !c.input_disabled && bg_is(box, .Field_Bg))
	testing.expect(t, !controls.checkbox_is_checked(c))

	// without an action the default event is sent
	events: controls.Checkbox_Events
	yg.event_set_find(&f.host, &events)
	click_on(&f, wide)
	got := take(&f)
	testing.expect(t, len(got) == 1 && got[0] == events.toggled)

	yg.ui_release_widget(&f.host, c)
	testing.expect(t, !yg.model_is_registered(&m))
	controls.checkbox_model_set_checked(&m, true)
	frame(&f)
}

@(test)
test_checkbox_command :: proc(t: ^testing.T) {
	f: Fx
	if !fx_init(&f, t) {
		return
	}
	defer fx_destroy(&f)
	Cmds :: struct {
		keep: commands.Command,
	}
	cmds: Cmds
	r := commands.registry_of(&f.host)
	commands.register_set(
		r,
		&cmds,
		"test.cb",
		{{field = "keep", label = "Keep audio", checkable = true}},
	)
	chord := yg.Key_Chord{sdl.K_A, .A, {}}
	commands.bind(r, {trigger = chord, command = cmds.keep.id})
	commands.set_checked(r, cmds.keep.id, true)
	c := controls.checkbox(
		&f.host,
		f.root,
		{rect = {10, 10, 0, 0}, command = cmds.keep.id},
	)
	settle(&f)
	testing.expect_value(t, c.children[1].text.caption, "Keep audio")
	testing.expect_value(t, c.tooltip.text, "Keep audio (A)")
	testing.expect(t, controls.checkbox_is_checked(c))

	click_on(&f, c)
	testing.expect_value(t, len(f.seen), 1)
	testing.expect(t, f.seen[0].id == cmds.keep.id)
	clear(&f.seen)

	commands.set_checked(r, cmds.keep.id, false)
	settle(&f)
	testing.expect(t, !controls.checkbox_is_checked(c))
	commands.set_enabled(r, cmds.keep.id, false)
	settle(&f)
	testing.expect(t, c.input_disabled)
	click_on(&f, c)
	testing.expect_value(t, count(&f), 0)
}

// A 248 x 22 row bar: arrows of 22, gap 2 and a track of 200, whose border 1
// and padding 2 leave 194.
@(private = "file")
bar :: proc(
	f: ^Fx,
	m: ^controls.Scrollbar_Model,
	y: f32,
	drag: yg.Event_Id = 0,
) -> ^yg.Widget {
	return controls.scrollbar(
		&f.host,
		f.root,
		{
			rect = {10, y, 248, 22},
			direction = .Row,
			model = m,
			event = id_of(f, "pos"),
			drag_event = drag,
		},
	)
}

@(private = "file")
positions :: proc(f: ^Fx) -> []i64 {
	out := make([dynamic]i64, context.temp_allocator)
	pos := id_of(f, "pos")
	drag := id_of(f, "dragging")
	for s in f.seen {
		if s.id == pos {
			v, _ := yg.payload_get(s.payload, controls.Scroll_Pos)
			append(&out, v.offset)
		} else if s.id == drag {
			v, _ := yg.payload_get(s.payload, controls.Drag_State)
			append(&out, i64(-1) if v.active else i64(-2))
		}
	}
	clear(&f.seen)
	return out[:]
}

@(private = "file")
same :: proc(a: []i64, b: ..i64) -> bool {
	if len(a) != len(b) {
		return false
	}
	for v, i in a {
		if v != b[i] {
			return false
		}
	}
	return true
}

@(test)
test_scrollbar_model :: proc(t: ^testing.T) {
	m: controls.Scrollbar_Model
	controls.scrollbar_model_init(&m)
	testing.expect_value(t, controls.scrollbar_model_range(&m), 100)
	testing.expect_value(t, controls.scrollbar_model_clamp(&m, -5), 0)
	testing.expect_value(t, controls.scrollbar_model_clamp(&m, 250), 100)
	testing.expect(t, controls.scrollbar_model_set(&m, 10, 5, 0, 0, 99))
	testing.expect(t, m.min == 10 && m.max == 10 && m.value == 10)
	testing.expect(t, m.visible_size == 1 && m.step_size == 1)
	testing.expect_value(t, controls.scrollbar_model_range(&m), 0)
	testing.expect(t, !controls.scrollbar_model_set(&m, 10, 5, 0, 0, 99))
}

@(test)
test_scrollbar :: proc(t: ^testing.T) {
	f: Fx
	if !fx_init(&f, t) {
		return
	}
	defer fx_destroy(&f)
	drag := id_of(&f, "dragging")
	m: controls.Scrollbar_Model
	controls.scrollbar_model_set(&m, 0, 100, 25, 10, 0)
	sb := bar(&f, &m, 10, drag)
	settle(&f)
	dec, track, inc := sb.children[0], sb.children[1], sb.children[2]
	thumb := track.children[0]
	testing.expect_value(t, track.rect.width, 200)
	testing.expect(t, dec.input_disabled && !inc.input_disabled)
	testing.expect(t, dec.focus == nil && dec.press_action.repeat.enabled)
	// 194 * 25 / 125
	testing.expect(t, abs(thumb.rect.width - 38.8) < 0.01)
	testing.expect_value(t, thumb.rect.height, 16)

	click_on(&f, inc)
	settle(&f)
	testing.expect(t, same(positions(&f), 10))
	testing.expect(t, m.value == 10 && !dec.input_disabled)
	click_on(&f, dec)
	settle(&f)
	testing.expect(t, same(positions(&f), 0))

	// the track starts at x 34, its content at 37
	click(&f, 37 + 150, 21)
	settle(&f)
	testing.expect(t, same(positions(&f), 25))
	click(&f, 37 + 2, 21)
	settle(&f)
	testing.expect(t, same(positions(&f), 0))

	// live drag: 77.6 of the 155.2 the thumb travels is half the range
	x, y := center(thumb)
	move(&f, x, y)
	mouse(&f, x, y, true)
	frame(&f)
	testing.expect(t, same(positions(&f), -1))
	c, _ := thumb.background.color.(yg.Color_Role)
	testing.expect_value(t, c, yg.Color_Role.Thumb_Active)
	move(&f, x + 77.6, y)
	frame(&f)
	testing.expect(t, same(positions(&f), 50))
	mouse(&f, x + 77.6, y, false)
	frame(&f)
	testing.expect(t, same(positions(&f), -2))
	c, _ = thumb.background.color.(yg.Color_Role)
	testing.expect_value(t, c, yg.Color_Role.Thumb)

	// a drag ends when the range goes
	x, y = center(thumb)
	move(&f, x, y)
	mouse(&f, x, y, true)
	frame(&f)
	controls.scrollbar_model_set(&m, 0, 0, 25, 10, 0)
	frame(&f)
	testing.expect(t, same(positions(&f), -1, -2))
	testing.expect(t, thumb.input_disabled)
	testing.expect(t, dec.input_disabled && inc.input_disabled)
	testing.expect_value(t, thumb.rect.width, 194)
	mouse(&f, x, y, false)
	frame(&f)
	testing.expect(t, same(positions(&f)))

	// and when the widget is released
	controls.scrollbar_model_set(&m, 0, 100, 25, 10, 0)
	settle(&f)
	x, y = center(thumb)
	move(&f, x, y)
	mouse(&f, x, y, true)
	frame(&f)
	testing.expect(t, same(positions(&f), -1))
	yg.ui_release_widget(&f.host, sb)
	frame(&f)
	testing.expect(t, same(positions(&f), -2))
	testing.expect(t, !yg.model_is_registered(&m))
}

@(test)
test_scrollbar_jump_and_release_only :: proc(t: ^testing.T) {
	f: Fx
	if !fx_init(&f, t) {
		return
	}
	defer fx_destroy(&f)
	drag := id_of(&f, "dragging")
	m: controls.Scrollbar_Model
	controls.scrollbar_model_set(&m, 0, 100, 25, 10, 0)
	m.track_click = .Jump
	sb := bar(&f, &m, 10, drag)
	settle(&f)
	thumb := sb.children[1].children[0]

	// the center of the track content
	move(&f, 37 + 97, 21)
	mouse(&f, 37 + 97, 21, true)
	frame(&f)
	testing.expect(t, same(positions(&f), -1, 50))
	move(&f, 37 + 97 + 31.04, 21)
	frame(&f)
	testing.expect(t, same(positions(&f), 70))
	mouse(&f, 37 + 97 + 31.04, 21, false)
	frame(&f)
	testing.expect(t, same(positions(&f), -2))
	// a press on the thumb does not jump
	click_on(&f, thumb)
	frame(&f)
	testing.expect_value(t, m.value, 70)
	clear(&f.seen)

	m.report_on_release = true
	x, y := center(thumb)
	move(&f, x, y)
	mouse(&f, x, y, true)
	move(&f, x - 155.2, y)
	frame(&f)
	testing.expect_value(t, m.value, 70)
	testing.expect_value(t, thumb.rect.x, 3)
	testing.expect(t, same(positions(&f), -1))
	// a model change keeps the dragged thumb
	controls.scrollbar_model_set(&m, 0, 100, 25, 10, 40)
	frame(&f)
	testing.expect_value(t, thumb.rect.x, 3)
	mouse(&f, x - 155.2, y, false)
	frame(&f)
	testing.expect(t, same(positions(&f), 0, -2))
}

@(test)
test_scrollbar_geometry :: proc(t: ^testing.T) {
	f: Fx
	if !fx_init(&f, t) {
		return
	}
	defer fx_destroy(&f)
	huge: controls.Scrollbar_Model
	controls.scrollbar_model_set(&huge, 0, 100000, 10, 10, 0)
	sb := bar(&f, &huge, 10)
	column := controls.scrollbar(
		&f.host,
		f.root,
		{
			rect = {280, 10, 0, 200},
			direction = .Column,
			thickness = 14,
			auto_hide = true,
		},
	)
	settle(&f)
	thumb := sb.children[1].children[0]
	testing.expect_value(t, thumb.rect.width, 20)
	testing.expect_value(t, column.rect.width, 14)
	testing.expect_value(t, column.children[1].rect.height, 200 - 2 * 24)
	testing.expect(t, !column.hidden)

	// whole units until the end
	controls.scrollbar_model_set(&huge, 0, 100000, 10, 10, 50100)
	settle(&f)
	x := thumb.rect.x
	testing.expect_value(t, x, f32(int(x)))
	controls.scrollbar_model_set(&huge, 0, 100000, 10, 10, 50200)
	yg.ui_run_queued_events(&f.host)
	testing.expect(t, !yg.widget_is_tree_layout_dirty(sb))
	controls.scrollbar_model_set(&huge, 0, 100000, 10, 10, 100000)
	settle(&f)
	testing.expect_value(t, thumb.rect.x, 3 + 174)

	// the owned model of the column
	shared: controls.Scrollbar_Model
	attached := controls.scrollbar_attached(
		&f.host,
		f.root,
		{model = &shared, direction = .Column, auto_hide = true},
	)
	testing.expect(t, attached.hidden)
	testing.expect_value(t, attached.size.height.mode, yg.Sizing_Mode.Fraction)
	controls.scrollbar_model_set(&shared, 0, 10, 1, 1, 0)
	yg.ui_run_queued_events(&f.host)
	testing.expect(t, !attached.hidden)
}

@(test)
test_resize_grip :: proc(t: ^testing.T) {
	f: Fx
	if !fx_init(&f, t) {
		return
	}
	defer fx_destroy(&f)
	yg.widget_add_flex(
		f.root,
		{direction = .Column, justify = .Center, align = .Center},
	)
	card := yg.widget_make(
		&f.host,
		f.root,
		{name = "card", size = yg.size_fixed(100, 80)},
	)
	card.size.padding = yg.insets_all(16)
	body := yg.widget_make(&f.host, card, {size = yg.Size{}})
	grip := controls.resize_grip(
		&f.host,
		card,
		{min_size = {60, 40}, max_size = {200, 150}, stretch_height = {body}},
	)
	settle(&f)
	testing.expect_value(t, grip.anchor.right.?, -13)
	events: controls.Resize_Grip_Events
	yg.event_set_find(&f.host, &events)

	x, y := center(grip)
	move(&f, x, y)
	testing.expect_value(t, f.host.cursor, yg.System_Cursor.Nwse_Resize)
	move(&f, 1, 1)
	testing.expect_value(t, f.host.cursor, yg.System_Cursor.Default)
	move(&f, x, y)
	mouse(&f, x, y, true)
	testing.expect_value(t, body.size.height.mode, yg.Sizing_Mode.Auto)
	move(&f, x + 20, y + 10)
	testing.expect_value(t, card.size.width.value, 140)
	testing.expect_value(t, card.size.height.value, 100)
	testing.expect_value(t, body.size.height.mode, yg.Sizing_Mode.Fraction)
	yg.ui_run_queued_events(&f.host)
	testing.expect_value(t, len(f.seen), 1)
	v, _ := yg.payload_get(f.seen[0].payload, controls.Resize_Grip_Size)
	testing.expect(t, f.seen[0].id == events.resized.id)
	testing.expect(t, v.width == 140 && v.height == 100)
	clear(&f.seen)
	move(&f, x + 500, y + 500)
	testing.expect_value(t, card.size.width.value, 200)
	testing.expect_value(t, card.size.height.value, 150)
	move(&f, x - 500, y - 500)
	testing.expect_value(t, card.size.width.value, 60)
	testing.expect_value(t, card.size.height.value, 40)
	testing.expect_value(t, f.host.cursor, yg.System_Cursor.Nwse_Resize)
	mouse(&f, x - 500, y - 500, false)
	testing.expect_value(t, f.host.cursor, yg.System_Cursor.Default)

	// a smaller parent clamps it
	card.size.width.value = 200
	yg.widget_update(card, .Layout)
	yg.widget_add_size(f.root, yg.size_fixed(150, 240))
	yg.window_set_pixel_size(&f.host.window, 150, 240)
	send(&f, yg.Window_Data{kind = .Resized, width = 150, height = 240})
	settle(&f)
	testing.expect_value(t, card.size.width.value, 150 - 16)
	yg.window_set_pixel_size(&f.host.window, TEST_WIDTH, TEST_HEIGHT)
}

@(test)
test_resize_grip_from_initial :: proc(t: ^testing.T) {
	f: Fx
	if !fx_init(&f, t) {
		return
	}
	defer fx_destroy(&f)
	panel := yg.widget_make(
		&f.host,
		f.root,
		{rect = {10, 10, 0, 0}, size = yg.size_fixed(100, 80)},
	)
	grip := controls.resize_grip(
		&f.host,
		panel,
		{min_from_initial = true, no_event = true},
	)
	settle(&f)
	x, y := center(grip)
	move(&f, x, y)
	mouse(&f, x, y, true)
	move(&f, x - 50, y - 50)
	testing.expect_value(t, panel.size.width.value, 100)
	move(&f, x + 30, y + 20)
	testing.expect_value(t, panel.size.width.value, 130)
	testing.expect_value(t, panel.size.height.value, 100)
	testing.expect_value(t, count(&f), 0)
	yg.ui_release_widget(&f.host, grip)
	testing.expect_value(t, f.host.cursor, yg.System_Cursor.Default)
}

@(test)
test_tooltip :: proc(t: ^testing.T) {
	f: Fx
	if !fx_init(&f, t) {
		return
	}
	defer fx_destroy(&f)
	layer := controls.tooltip_layer(&f.host, f.root)
	testing.expect(t, yg.ui_layer(&f.host, .Tooltip) == layer)
	testing.expect(t, !layer.handle_input)
	popup := layer.children[0]
	controls.button(
		&f.host,
		f.root,
		{rect = {10, 10, 60, 30}, tooltip = "First"},
	)
	b := controls.button(
		&f.host,
		f.root,
		{rect = {100, 10, 60, 30}, text = "Second", tooltip = ""},
	)
	low := controls.button(
		&f.host,
		f.root,
		{rect = {250, 200, 60, 30}, tooltip = "Corner"},
	)
	settle(&f)

	move(&f, 20, 20)
	frame(&f, 100)
	testing.expect(t, popup.hidden)
	frame(&f, 400)
	testing.expect(t, !popup.hidden)
	testing.expect_value(t, popup.text.caption, "First")
	faded, is_faded := popup.background.color.(yg.Faded_Role)
	testing.expect(t, is_faded && faded.factor < 1)
	settle(&f)
	testing.expect(t, bg_is(popup, .Surface_Raised))
	testing.expect_value(t, popup.rect.x, 32)
	testing.expect_value(t, popup.rect.y, 38)

	// to another target: fade out, wait, show its caption
	move(&f, 110, 20)
	settle(&f)
	frame(&f, 500)
	settle(&f)
	testing.expect(t, !popup.hidden)
	testing.expect_value(t, popup.text.caption, b.text.caption)

	send(&f, yg.Window_Data{kind = .Mouse_Leave})
	settle(&f)
	testing.expect(t, popup.hidden)

	// kept inside the window, above the pointer
	x, y := center(low)
	move(&f, x, y)
	frame(&f, 500)
	settle(&f)
	testing.expect(t, popup.rect.x + popup.rect.width <= TEST_WIDTH - 8)
	testing.expect(t, popup.rect.y + popup.rect.height <= y)

	// hiding the target hides it
	yg.widget_update_visibility(low, false)
	settle(&f)
	testing.expect(t, popup.hidden)

	// covering stops the delay
	move(&f, 20, 20)
	frame(&f, 100)
	yg.widget_make(
		&f.host,
		f.root,
		{rect = {0, 0, 200, 100}, mouse = {mouse_down = id_of(&f, "x")}},
	)
	frame(&f, 500)
	settle(&f)
	testing.expect(t, popup.hidden)

	// releasing the target while shown
	x, y = center(low)
	yg.widget_update_visibility(low, true)
	frame(&f)
	move(&f, x, y)
	frame(&f, 500)
	settle(&f)
	testing.expect(t, !popup.hidden)
	yg.ui_release_widget(&f.host, low)
	testing.expect(t, popup.hidden)
	yg.ui_release_widget(&f.host, layer)
	testing.expect(t, yg.ui_layer(&f.host, .Tooltip) == nil)
	frame(&f)
}

@(test)
test_switcher :: proc(t: ^testing.T) {
	f: Fx
	if !fx_init(&f, t) {
		return
	}
	defer fx_destroy(&f)
	box := yg.widget_make(&f.host, f.root, {size = yg.Size{}})
	a := yg.widget_make(
		&f.host,
		box,
		{name = "alpha", size = yg.size_fixed(40, 50)},
	)
	b := yg.widget_make(
		&f.host,
		box,
		{name = "beta", size = yg.size_fixed(80, 20)},
	)
	m: yg.Switcher_Model
	yg.widget_add_switcher(box, &m, hide_when_empty = true)
	frame(&f)
	testing.expect(t, !box.hidden && !a.hidden && b.hidden)

	set :: proc(
		f: ^Fx,
		m: ^yg.Switcher_Model,
		index: int,
		name: string,
		none := false,
	) {
		yg.model_edit(m)
		m.active_index, m.active_name, m.select_none = index, name, none
		yg.model_commit(m)
		yg.ui_run_queued_events(&f.host)
	}
	set(&f, &m, 1, "")
	testing.expect(t, a.hidden && !b.hidden)
	set(&f, &m, 5, "")
	testing.expect(t, box.hidden && a.hidden && b.hidden)
	set(&f, &m, 0, "beta")
	testing.expect(t, !box.hidden && !b.hidden)
	set(&f, &m, 0, "missing")
	testing.expect(t, box.hidden)
	set(&f, &m, 0, "alpha", true)
	testing.expect(t, box.hidden)

	yg.widget_switcher_select(box, b)
	testing.expect(t, yg.widget_switcher_active(box) == b && !box.hidden)
	yg.ui_release_widget(&f.host, b)
	testing.expect(t, box.hidden && a.hidden)

	box.switcher.size_to_largest = true
	c := yg.widget_make(&f.host, box, {size = yg.size_fixed(90, 10)})
	yg.widget_switcher_select(box, a)
	frame(&f)
	testing.expect(t, c.hidden)
	testing.expect_value(t, box.rect.width, 90)
	testing.expect_value(t, box.rect.height, 50)
}

@(test)
test_ui_layers_and_default_button :: proc(t: ^testing.T) {
	f: Fx
	if !fx_init(&f, t) {
		return
	}
	defer fx_destroy(&f)
	l := controls.ui_layers(
		&f.host,
		{width = TEST_WIDTH, height = TEST_HEIGHT},
	)
	yg.ui_set_root(&f.host, l.root)
	testing.expect_value(t, len(l.root.children), 4)
	testing.expect(t, l.root.children[0] == l.content)
	testing.expect(t, yg.ui_layer(&f.host, .Dialog) == l.dialog)
	testing.expect(t, yg.ui_layer(&f.host, .Popup_Menu) == l.popup_menu)
	testing.expect(t, yg.ui_layer(&f.host, .Tooltip) == l.tooltip)
	testing.expect(t, l.dialog.focus.modal_root && l.dialog.handle_input)
	testing.expect(t, l.dialog.background != nil)
	testing.expect(t, l.popup_menu.background == nil)

	events: controls.Layer_Events
	yg.event_set_find(&f.host, &events)
	under := controls.button(
		&f.host,
		l.content,
		{rect = {0, 0, 60, 30}, action = id_of(&f, "under")},
	)
	card := yg.widget_make(
		&f.host,
		l.dialog,
		{name = "card", size = yg.size_fixed(160, 100)},
	)
	ok := id_of(&f, "ok")
	def := controls.button(
		&f.host,
		card,
		{rect = {10, 10, 80, 28}, action = ok, default_button = true},
	)
	settle(&f)
	testing.expect(t, l.dialog.hidden && l.popup_menu.hidden)
	testing.expect_value(t, l.content.rect.width, TEST_WIDTH)

	yg.widget_switcher_select(l.dialog, card)
	settle(&f)
	testing.expect(t, !l.dialog.hidden)
	testing.expect_value(t, card.rect.x, 80)
	tap(&f, sdl.K_RETURN, .RETURN)
	got := take(&f)
	testing.expect(t, len(got) == 1 && got[0] == ok)
	click_on(&f, under)
	got = take(&f)
	testing.expect(
		t,
		len(got) == 1 && got[0] == events.dialog_backdrop_down,
	)
	def.input_disabled = true
	yg.widget_update(def, .Visuals)
	tap(&f, sdl.K_RETURN, .RETURN)
	testing.expect_value(t, count(&f), 0)

	yg.ui_release_widget(&f.host, l.root)
	for kind in yg.Layer_Kind {
		testing.expect(t, yg.ui_layer(&f.host, kind) == nil)
	}
}

@(test)
test_release_in_own_event :: proc(t: ^testing.T) {
	f: Fx
	if !fx_init(&f, t) {
		return
	}
	defer fx_destroy(&f)
	controls.tooltip_layer(&f.host, f.root)
	go := id_of(&f, "go")
	drag := id_of(&f, "dragging")
	pos := id_of(&f, "pos")
	kill :: proc(t: ^testing.T, f: ^Fx, w, on: ^yg.Widget) {
		handle := w.handle
		settle(f)
		f.doomed = w
		x, y := center(on)
		move(f, x, y)
		mouse(f, x, y, true)
		mouse(f, x, y, false)
		settle(f)
		testing.expect(t, yg.ui_widget(&f.host, handle) == nil)
		clear(&f.seen)
	}
	b := controls.button(
		&f.host,
		f.root,
		{rect = {10, 10, 80, 30}, action = go, tooltip = "t"},
	)
	kill(t, &f, b, b)
	c := controls.checkbox(
		&f.host,
		f.root,
		{rect = {10, 10, 0, 0}, text = "c", action = go},
	)
	kill(t, &f, c, c)
	sb := controls.scrollbar(
		&f.host,
		f.root,
		{
			rect = {10, 10, 248, 22},
			direction = .Row,
			event = pos,
			drag_event = drag,
		},
	)
	kill(t, &f, sb, sb.children[2])
	sb = controls.scrollbar(
		&f.host,
		f.root,
		{rect = {10, 10, 248, 22}, direction = .Row, drag_event = drag},
	)
	settle(&f)
	kill(t, &f, sb, sb.children[1].children[0])

	panel := yg.widget_make(
		&f.host,
		f.root,
		{rect = {10, 10, 0, 0}, size = yg.size_fixed(100, 80)},
	)
	grip := controls.resize_grip(&f.host, panel, {})
	settle(&f)
	handle := grip.handle
	f.doomed = panel
	x, y := center(grip)
	move(&f, x, y)
	mouse(&f, x, y, true)
	move(&f, x + 200, y + 200)
	yg.ui_run_queued_events(&f.host)
	settle(&f)
	testing.expect(t, yg.ui_widget(&f.host, handle) == nil)
	mouse(&f, x, y, false)
	testing.expect_value(t, f.host.cursor, yg.System_Cursor.Default)
}

@(test)
test_controls_follow_the_theme :: proc(t: ^testing.T) {
	f: Fx
	if !fx_init(&f, t) {
		return
	}
	defer fx_destroy(&f)
	l := controls.ui_layers(&f.host)
	yg.ui_set_root(&f.host, l.root)
	controls.button(&f.host, l.content, {text = "b", tooltip = "t"})
	controls.button(&f.host, l.content, {disabled = true})
	controls.button(
		&f.host,
		l.content,
		{default_button = true, icon = yg.Vector_Icon{fill = "M4 4H20V20Z"}},
	)
	m: controls.Checkbox_Model
	controls.checkbox_model_set_checked(&m, true)
	controls.checkbox(&f.host, l.content, {text = "c", model = &m})
	controls.scrollbar(&f.host, l.content, {rect = {0, 100, 200, 22}})
	controls.resize_grip(&f.host, l.content, {})
	for kind in yg.Theme_Kind {
		yg.theme_set_kind(&f.host.theme, kind)
		move(&f, 20, 10)
		frame(&f, 500)
		settle(&f)
		found := yg.widgets_with_fixed_colors(
			l.root,
			context.temp_allocator,
		)
		testing.expect_value(t, len(found), 0)
		move(&f, 20, 110)
		mouse(&f, 20, 110, true)
		frame(&f)
		found = yg.widgets_with_fixed_colors(l.root, context.temp_allocator)
		testing.expect_value(t, len(found), 0)
		mouse(&f, 20, 110, false)
	}
}

@(test)
test_tabbed_panel_input :: proc(t: ^testing.T) {
	f: Fx
	if !fx_init(&f, t) {
		return
	}
	defer fx_destroy(&f)
	switched := id_of(&f, "switched")
	closed := id_of(&f, "closed")
	tabs := [3]controls.Tab{{label = "One"}, {"Two", true, false},
		{"Three", false, true}}
	p := controls.tabbed_panel(
		&f.host,
		f.root,
		{
			rect = {0, 0, 320, 200},
			size = yg.size_fixed(320, 200),
			tabs = tabs[:],
			style = small_tabs(),
			ctrl_tab = true,
			event = switched,
			close_event = closed,
		},
	)
	content := controls.tabbed_panel_content(p)
	pages: [3]^yg.Widget
	for &page in pages {
		page = yg.widget_create(&f.host, "page")
		yg.widget_add_size(page, yg.size_fixed(50, 50))
		yg.widget_add_child(content, page)
	}
	field := controls.button(&f.host, pages[0], {rect = {0, 0, 40, 30}})
	settle(&f)
	strip := controls.tabbed_panel_tabs(p)
	three := controls.tab_control_tab(strip, 2)
	clear(&f.seen)

	click_on(&f, controls.tab_control_tab(strip, 1))
	testing.expect_value(t, count(&f), 0)

	click_on(&f, three)
	frame(&f)
	testing.expect(t, pages[0].hidden && !pages[2].hidden)
	testing.expect_value(t, len(f.seen), 1)
	testing.expect(t, f.seen[0].id == switched)
	index, _ := yg.payload_get(f.seen[0].payload, controls.Tab_Index)
	testing.expect_value(t, index.index, 2)
	clear(&f.seen)

	// the close button asks, and does not select
	settle(&f)
	click_on(&f, yg.widget_find(three, "close"))
	testing.expect_value(t, len(f.seen), 1)
	testing.expect(t, f.seen[0].id == closed)
	testing.expect(t, f.seen[0].view == strip.handle)
	clear(&f.seen)

	// Ctrl+Tab from inside a page skips the disabled tab
	controls.tabbed_panel_select(p, 0)
	settle(&f)
	yg.ui_focus_widget(&f.host, field)
	clear(&f.seen)
	key(&f, sdl.K_TAB, .TAB, true, sdl.KMOD_LCTRL)
	frame(&f)
	testing.expect(t, !pages[2].hidden && pages[0].hidden)
	testing.expect_value(t, count(&f), 1)
	// a repeated key does not switch
	send(
		&f,
		yg.Key_Data {
			key = sdl.K_TAB,
			scancode = .TAB,
			down = true,
			repeat = true,
			mod = sdl.KMOD_LCTRL,
		},
	)
	testing.expect_value(t, count(&f), 0)
	// and back without a focus
	yg.ui_clear_focus(&f.host)
	settle(&f)
	clear(&f.seen)
	key(&f, sdl.K_TAB, .TAB, true, sdl.KMOD_LCTRL | sdl.KMOD_LSHIFT)
	frame(&f)
	testing.expect(t, !pages[0].hidden && pages[2].hidden)
}

@(private = "file")
small_tabs :: proc() -> controls.Tabbed_Panel_Style {
	s := controls.tabbed_panel_style_default()
	s.tabs.width = 70
	return s
}

// A model set by the application reaches the buttons and the switcher, and
// new tabs past the viewport are scrolled into view.
@(test)
test_tabs_model :: proc(t: ^testing.T) {
	f: Fx
	if !fx_init(&f, t) {
		return
	}
	defer fx_destroy(&f)
	names := [7]controls.Tab{{label = "A"}, {label = "B"}, {label = "C"},
		{label = "D"}, {label = "E"}, {label = "F"}, {label = "G"}}
	model := yg.model_create_shared(
		&f.host.models,
		controls.Tabs_Model,
	).model
	model.tabs, model.active = names[:2], 1
	switcher := yg.model_create_shared(&f.host.models, yg.Switcher_Model).model
	w := controls.tab_control(
		&f.host,
		f.root,
		{rect = {0, 0, 300, 0}, model = model, switcher = switcher},
	)
	settle(&f)
	testing.expect_value(t, switcher.active_index, 1)

	yg.model_edit(model)
	model.tabs, model.active = names[:], 6
	yg.model_commit(model)
	frame(&f)
	testing.expect_value(t, switcher.active_index, 6)
	settle(&f)
	viewport := yg.widget_find(w, "viewport")
	tab := controls.tab_control_tab(w, 6)
	testing.expect(t, viewport.scroll.offset.x > 0)
	testing.expect(
		t,
		tab.rect.x + tab.rect.width <=
		viewport.scroll.offset.x + viewport.rect.width + 0.5,
	)
}

@(private = "file")
List_Items :: struct {
	picked: yg.Event_Id,
}

@(test)
test_virt_list_input :: proc(t: ^testing.T) {
	f: Fx
	if !fx_init(&f, t) {
		return
	}
	defer fx_destroy(&f)
	items := List_Items{id_of(&f, "picked")}
	provider := yg.Virt_List_Provider {
		count = proc(data: rawptr) -> int {
			return 1000
		},
		create_row = proc(data: rawptr, list: ^yg.Widget) -> ^yg.Widget {
			return controls.button(
				list.ui,
				list,
				{
					action = (^List_Items)(data).picked,
					text = "row",
					width = yg.Dimension{},
				},
			)
		},
		bind_row = proc(data: rawptr, row: ^yg.Widget, index: int) {},
		data = &items,
	}
	w := controls.virt_list(
		&f.host,
		f.root,
		{rect = {0, 0, 200, 200}, provider = provider, stretch = true},
	)
	settle(&f)
	viewport := controls.virt_list_viewport(w)
	list := viewport.virt_list
	rows := len(list.rows)
	testing.expect(t, rows > 3 && rows < 8)
	first := yg.ui_widget(&f.host, list.rows[0].widget)
	testing.expect_value(
		t,
		first.rect.width,
		yg.widget_content_area(viewport).width,
	)
	clear(&f.seen)

	x, y := center(viewport)
	send(&f, yg.Mouse_Wheel_Data{y = -5, mouse_x = x, mouse_y = y})
	settle(&f)
	testing.expect(t, list.anchor_index > 2)
	bar := yg.widget_find(w, "vscroll")
	thumb := yg.widget_find(bar, "thumb")
	testing.expect(t, thumb.rect.height > 0)

	// a press in a row knows its item
	row := yg.ui_widget(&f.host, list.rows[1].widget)
	clear(&f.seen)
	click_on(&f, row)
	testing.expect_value(t, len(f.seen), 1)
	index, ok := yg.virt_list_row_index(row)
	testing.expect(t, ok && index == list.anchor_index + 1)
	clear(&f.seen)

	// dragging the thumb to the end shows the last item
	tx, ty := center(thumb)
	move(&f, tx, ty)
	mouse(&f, tx, ty, true)
	move(&f, tx, ty + 500)
	mouse(&f, tx, ty + 500, false)
	settle(&f)
	testing.expect_value(t, list.rows[len(list.rows) - 1].index, 999)
	testing.expect(t, len(list.rows) + len(list.pool) <= rows + 2)
}

@(test)
test_tab_auto_width_and_key_scope :: proc(t: ^testing.T) {
	f: Fx
	if !fx_init(&f, t) {
		return
	}
	defer fx_destroy(&f)
	style := controls.tab_control_style_default()
	style.auto_width = true
	style.min_width = 40
	tabs := [2]controls.Tab {
		{label = "A"},
		{label = "a much longer caption"},
	}
	scope := yg.widget_create(&f.host, "scope")
	scope.rect = {0, 0, 600, 200}
	yg.widget_add_child(f.root, scope)
	field := controls.button(&f.host, scope, {rect = {0, 100, 40, 30}})
	w := controls.tab_control(
		&f.host,
		scope,
		{
			rect = {0, 0, 600, 0},
			tabs = tabs[:],
			style = style,
			ctrl_tab = true,
			key_scope = scope,
		},
	)
	settle(&f)
	short := controls.tab_control_tab(w, 0)
	long := controls.tab_control_tab(w, 1)
	testing.expect_value(t, short.rect.width, 40)
	testing.expect(t, long.rect.width > 100)

	// from a sibling of the control, around both ends
	yg.ui_focus_widget(&f.host, field)
	for expected in ([2]bool{true, false}) {
		key(&f, sdl.K_TAB, .TAB, true, sdl.KMOD_LCTRL)
		frame(&f)
		key(&f, sdl.K_TAB, .TAB, false, sdl.KMOD_LCTRL)
		frame(&f)
		active := controls.tab_control_tab(w, 1).background.color
		testing.expect_value(
			t,
			active == yg.Color_Role.Accent,
			expected,
		)
	}

	// one tab leaves the keys alone
	one := controls.tab_control(
		&f.host,
		f.root,
		{rect = {0, 250, 300, 0}, tabs = tabs[:1], ctrl_tab = true},
	)
	settle(&f)
	testing.expect(t, one.key_events.inactive)
	testing.expect(t, !scope.key_events.inactive)
}
