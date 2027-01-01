// Popup menus and the controls which open them or show text: real input
// through the loop on an offscreen window.
package gl_tests

import "core:mem"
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
	layers:           controls.Ui_Layers,
	seen:             [dynamic]Seen,
	// Keys which reached the controller.
	keys:             int,
	now:              i64,
}

@(private = "file", rodata)
FX_PROCS := yg.Controller_Procs {
	handle_event = proc(c: ^yg.Controller, ev: yg.App_Event) -> bool {
		f := (^Fx)(c.data)
		#partial switch v in ev.data {
		case yg.View_Data:
			append(
				&f.seen,
				Seen{v.id, v.widget, v.view_widget, v.payload},
			)
			return true
		case yg.Key_Data:
			f.keys += int(v.down)
		}
		return false
	},
}

@(private = "file")
fx_init :: proc(f: ^Fx, t: ^testing.T) -> bool {
	yg.ui_init_headless(&f.host)
	if !gl_test_window_init(t, &f.host.window, "menus") {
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
	f.layers = controls.ui_layers(
		&f.host,
		{width = TEST_WIDTH, height = TEST_HEIGHT},
	)
	yg.ui_set_root(&f.host, f.layers.root)
	return true
}

@(private = "file")
fx_destroy :: proc(f: ^Fx) {
	yg.window_destroy(&f.host.window)
	yg.ui_destroy(&f.host)
	delete(f.seen)
}

// One frame: updates, layout and paint.
@(private = "file")
frame :: proc(f: ^Fx) {
	f.now += 16_000_000
	yg.ui_request_system_update(&f.host)
	yg.ui_run_queued_events(&f.host)
	yg.pipeline_render_frame(&f.host)
	yg.ui_run_queued_events(&f.host)
}

// Frames until reports and watches have run.
@(private = "file")
settle :: proc(f: ^Fx) {
	for _ in 0 ..< 4 {
		frame(f)
	}
}

@(private = "file")
send :: proc(f: ^Fx, data: yg.Event_Data) {
	yg.ui_send_event(&f.host, {data = data})
	yg.ui_run_queued_events(&f.host)
	yg.ui_run_queued_events(&f.host)
}

@(private = "file")
move :: proc(f: ^Fx, x, y: f32) {
	send(f, yg.Mouse_Motion_Data{x = x, y = y})
}

@(private = "file")
mouse :: proc(f: ^Fx, x, y: f32, down: bool, button: u8 = 1) {
	send(
		f,
		yg.Mouse_Button_Data {
			x = x,
			y = y,
			button = button,
			down = down,
			clicks = 1,
		},
	)
}

@(private = "file")
click :: proc(f: ^Fx, x, y: f32, button: u8 = 1) {
	move(f, x, y)
	mouse(f, x, y, true, button)
	settle(f)
	mouse(f, x, y, false, button)
	settle(f)
}

@(private = "file")
center :: proc(w: ^yg.Widget) -> (x, y: f32) {
	r := yg.widget_window_rect(w)
	return r.x + r.width / 2, r.y + r.height / 2
}

@(private = "file")
click_on :: proc(f: ^Fx, w: ^yg.Widget, button: u8 = 1) {
	x, y := center(w)
	click(f, x, y, button)
}

@(private = "file")
tap :: proc(
	f: ^Fx,
	code: sdl.Keycode,
	scancode: sdl.Scancode,
	mod: sdl.Keymod = {},
) {
	for down in ([2]bool{true, false}) {
		send(
			f,
			yg.Key_Data {
				key = code,
				scancode = scancode,
				down = down,
				mod = mod,
			},
		)
	}
	settle(f)
}

@(private = "file")
take :: proc(f: ^Fx) -> []Seen {
	out := make([]Seen, len(f.seen), context.temp_allocator)
	copy(out, f.seen[:])
	clear(&f.seen)
	return out
}

@(private = "file")
menu :: proc(f: ^Fx) -> ^yg.Widget {
	return controls.popup_menu_current(&f.host)
}

@(private = "file")
items := [?]controls.Menu_Item {
	{label = "Open", shortcut = "Ctrl+O"},
	{separator = true},
	{label = "Off", disabled = true},
	{label = "Loop", checkable = true, checked = true},
	{label = "Quit"},
}

@(private = "file")
open_at :: proc(f: ^Fx, x, y: f32) -> ^yg.Widget {
	w := controls.popup_menu_open(&f.host, {x, y}, {items = items[:]})
	settle(f)
	return w
}

@(private = "file")
row :: proc(panel: ^yg.Widget, i: int) -> ^yg.Widget {
	return panel.children[i]
}

@(test)
test_menu_keys :: proc(t: ^testing.T) {
	f: Fx
	if !fx_init(&f, t) {
		return
	}
	defer fx_destroy(&f)
	settle(&f)
	events := controls.popup_menu_events(&f.host)
	m := open_at(&f, 20, 20)
	layer := f.layers.popup_menu
	testing.expect(t, m != nil && m.parent == layer && !layer.hidden)
	testing.expect_value(t, len(m.children), len(items))
	testing.expect_value(t, m.rect.x, 21)
	testing.expect_value(t, m.rect.y, 21)
	testing.expect(t, m.rect.width >= 160)
	testing.expect_value(t, row(m, 0).rect.height, 26)
	testing.expect_value(t, row(m, 1).rect.height, 9)
	testing.expect_value(t, len(row(m, 0).children), 2)
	testing.expect_value(t, len(row(m, 4).children), 1)
	// the check column widens all labels, the mark only where checked
	label := row(m, 3).children[0]
	testing.expect_value(t, label.size.padding.left, 20)
	testing.expect_value(t, len(label.children), 1)
	testing.expect_value(t, len(row(m, 4).children[0].children), 0)
	testing.expect_value(t, label.children[0].rect.width, 14)
	testing.expect_value(t, controls.popup_menu_highlighted(m), -1)

	highlighted :: proc(m: ^yg.Widget) -> int {
		return controls.popup_menu_highlighted(m)
	}
	tap(&f, sdl.K_DOWN, .DOWN)
	testing.expect_value(t, highlighted(m), 0)
	c, _ := row(m, 0).background.color.(yg.Color_Role)
	testing.expect_value(t, c, yg.Color_Role.Accent)
	tap(&f, sdl.K_DOWN, .DOWN)
	testing.expect_value(t, highlighted(m), 3)
	testing.expect(t, row(m, 0).background.color == nil)
	tap(&f, sdl.K_END, .END)
	testing.expect_value(t, highlighted(m), 4)
	tap(&f, sdl.K_DOWN, .DOWN)
	testing.expect_value(t, highlighted(m), 0)
	tap(&f, sdl.K_UP, .UP)
	testing.expect_value(t, highlighted(m), 4)
	tap(&f, sdl.K_HOME, .HOME)
	testing.expect_value(t, highlighted(m), 0)
	tap(&f, sdl.K_L, .L)
	testing.expect_value(t, highlighted(m), 3)
	// disabled items have no letter
	tap(&f, sdl.K_O, .O)
	testing.expect_value(t, highlighted(m), 0)
	tap(&f, sdl.K_Q, .Q)
	testing.expect_value(t, highlighted(m), 4)
	tap(&f, sdl.K_TAB, .TAB)
	testing.expect_value(t, f.keys, 0)
	testing.expect_value(t, len(take(&f)), 0)

	tap(&f, sdl.K_RETURN, .RETURN)
	seen := take(&f)
	testing.expect(t, menu(&f) == nil && layer.hidden)
	testing.expect_value(t, len(seen), 2)
	testing.expect_value(t, seen[0].id, events.action.id)
	pick, _ := yg.payload_get(seen[0].payload, controls.Menu_Action)
	testing.expect_value(t, pick.index, 4)
	testing.expect_value(t, seen[1].id, events.closed)

	m = open_at(&f, 20, 20)
	tap(&f, sdl.K_ESCAPE, .ESCAPE)
	seen = take(&f)
	testing.expect(t, menu(&f) == nil)
	testing.expect_value(t, len(seen), 1)
	testing.expect_value(t, seen[0].id, events.closed)
	// keys reach the controller again
	tap(&f, sdl.K_DOWN, .DOWN)
	testing.expect_value(t, f.keys, 1)

	// nothing to activate
	off := [?]controls.Menu_Item{{label = "a", disabled = true}}
	m = controls.popup_menu_open(&f.host, {0, 0}, {items = off[:]})
	settle(&f)
	tap(&f, sdl.K_DOWN, .DOWN)
	tap(&f, sdl.K_RETURN, .RETURN)
	testing.expect(t, menu(&f) == m && highlighted(m) == -1)
}

@(test)
test_menu_pointer :: proc(t: ^testing.T) {
	f: Fx
	if !fx_init(&f, t) {
		return
	}
	defer fx_destroy(&f)
	under := controls.button(
		&f.host,
		f.layers.content,
		{
			rect = {250, 200, 60, 30},
			action = yg.event_register(&f.host.events, "under"),
		},
	)
	settle(&f)
	events := controls.popup_menu_events(&f.host)
	m := open_at(&f, 20, 20)
	take(&f)

	x, y := center(row(m, 4))
	move(&f, x, y)
	settle(&f)
	testing.expect_value(t, controls.popup_menu_highlighted(m), 4)
	// the release of the click which opened the menu
	mouse(&f, x, y, false)
	testing.expect(t, menu(&f) == m)
	// the middle button, disabled items and the padding do nothing
	click(&f, x, y, 2)
	click_on(&f, row(m, 2))
	testing.expect_value(t, controls.popup_menu_highlighted(m), -1)
	r := yg.widget_window_rect(m)
	click(&f, r.x + 2, r.y + 2)
	testing.expect(t, menu(&f) == m)
	take(&f)

	click_on(&f, row(m, 0), 3)
	seen := take(&f)
	testing.expect(t, menu(&f) == nil)
	testing.expect_value(t, len(seen), 2)
	testing.expect_value(t, seen[0].id, events.action.id)
	testing.expect_value(t, seen[1].id, events.closed)

	// an outside press closes and is swallowed
	m = open_at(&f, 20, 20)
	click_on(&f, under)
	seen = take(&f)
	testing.expect(t, menu(&f) == nil)
	// the backdrop event is consumed by the menu
	testing.expect_value(t, len(seen), 1)
	testing.expect_value(t, seen[0].id, events.closed)
	click_on(&f, under)
	testing.expect_value(t, len(take(&f)), 1)
}

@(test)
test_menu_open_close :: proc(t: ^testing.T) {
	f: Fx
	if !fx_init(&f, t) {
		return
	}
	defer fx_destroy(&f)
	settle(&f)
	events := controls.popup_menu_events(&f.host)
	// near the corner it is flipped
	m := open_at(&f, 300, 230)
	testing.expect_value(t, m.rect.x, 300 - 1 - m.rect.width)
	testing.expect_value(t, m.rect.y, 230 - 1 - m.rect.height)
	// one menu at a time
	n := controls.popup_menu_open(
		&f.host,
		{10, 10},
		{name = "other", items = items[:]},
	)
	settle(&f)
	seen := take(&f)
	testing.expect_value(t, len(seen), 1)
	testing.expect_value(t, seen[0].id, events.closed)
	testing.expect(t, menu(&f) == n && !n.hidden)
	testing.expect_value(t, len(f.layers.popup_menu.children), 1)

	owner := yg.widget_make(&f.host, f.layers.content, {name = "owner"})
	controls.popup_menu_open(
		&f.host,
		{10, 10},
		{items = items[:], owner = owner},
	)
	settle(&f)
	testing.expect(t, controls.popup_menu_owner(&f.host) == owner)
	take(&f)
	yg.ui_release_widget(&f.host, owner)
	settle(&f)
	testing.expect(t, menu(&f) == nil && f.layers.popup_menu.hidden)
	testing.expect_value(t, len(take(&f)), 0)

	m = open_at(&f, 10, 10)
	yg.ui_release_widget(&f.host, m)
	settle(&f)
	testing.expect(t, menu(&f) == nil && f.layers.popup_menu.hidden)
	tap(&f, sdl.K_DOWN, .DOWN)
	testing.expect_value(t, f.keys, 1)
	open_at(&f, 10, 10)
	yg.ui_release_widget(&f.host, f.layers.popup_menu)
	settle(&f)
	testing.expect(t, menu(&f) == nil)
}

@(test)
test_menu_memory :: proc(t: ^testing.T) {
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	context.allocator = mem.tracking_allocator(&track)
	{
		f: Fx
		if !fx_init(&f, t) {
			return
		}
		defer fx_destroy(&f)
		cycle :: proc(f: ^Fx) {
			open_at(f, 20, 20)
			tap(f, sdl.K_DOWN, .DOWN)
			tap(f, sdl.K_RETURN, .RETURN)
			clear(&f.seen)
			free_all(context.temp_allocator)
		}
		for _ in 0 ..< 10 {
			cycle(&f)
		}
		used := track.current_memory_allocated
		for _ in 0 ..< 30 {
			cycle(&f)
		}
		testing.expect_value(t, track.current_memory_allocated, used)
	}
	testing.expect_value(t, len(track.allocation_map), 0)
	testing.expect_value(t, len(track.bad_free_array), 0)
}

@(test)
test_menu_commands_and_focus :: proc(t: ^testing.T) {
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
		"test.menu",
		{
			{field = "play", label = "Play"},
			{field = "loop", label = "Loop", checkable = true},
		},
	)
	commands.bind(
		r,
		{trigger = yg.Key_Chord{sdl.K_K, .K, {}}, command = cmds.play.id},
	)
	commands.set_enabled(r, cmds.play.id, false)
	commands.set_checked(r, cmds.loop.id, true)

	model: yg.Text_Edit_Model
	model.text = "abc"
	input := controls.text_input(
		&f.host,
		f.layers.content,
		{rect = {10, 150, 100, 30}, model = &model},
	)
	controls.button(
		&f.host,
		f.layers.content,
		{
			rect = {200, 150, 60, 30},
			action = yg.event_register(&f.host.events, "keyed"),
			access_key = 'p',
		},
	)
	yg.ui_focus_widget(&f.host, input)
	settle(&f)
	list := [?]controls.Menu_Item {
		{command = cmds.play.id},
		{command = cmds.loop.id},
	}
	m := controls.popup_menu_open(&f.host, {10, 10}, {items = list[:]})
	settle(&f)
	got := controls.popup_menu_items(m)
	testing.expect_value(t, got[0].label, "Play")
	testing.expect_value(t, got[0].shortcut, "K")
	testing.expect(t, got[0].disabled && !got[0].checkable)
	testing.expect(t, got[1].checkable && got[1].checked)
	// the menu does not take the focus and keeps typed text out
	send(&f, yg.Text_Input_Data{text = "x"})
	testing.expect(t, yg.ui_focused_widget(&f.host) == input)
	testing.expect(t, input.text_edit.editing)
	testing.expect_value(t, yg.text_edit_display_text(input.text_edit), "abc")
	take(&f)
	// access keys stand down
	tap(&f, sdl.K_P, .P, sdl.KMOD_LALT)
	testing.expect(t, menu(&f) == m)
	testing.expect_value(t, len(take(&f)), 0)

	click_on(&f, row(m, 1))
	seen := take(&f)
	testing.expect(t, menu(&f) == nil)
	testing.expect(t, len(seen) >= 1 && seen[0].id == cmds.loop.id)
	payload, _ := yg.payload_get(seen[0].payload, commands.Command_Payload)
	testing.expect_value(t, payload.source, commands.Source.Menu)
	testing.expect(t, yg.ui_focused_widget(&f.host) == input)
}

@(test)
test_combobox :: proc(t: ^testing.T) {
	f: Fx
	if !fx_init(&f, t) {
		return
	}
	defer fx_destroy(&f)
	names := [?]string{".mp4", ".webm"}
	model: controls.Combobox_Model
	model.items = names[:]
	box := controls.combobox(
		&f.host,
		f.layers.content,
		{rect = {10, 10, 90, 30}, model = &model},
	)
	settle(&f)
	testing.expect_value(t, box.name, "combobox")
	testing.expect_value(t, box.text.caption, ".mp4")
	testing.expect(t, box.press_action.yields_enter)
	chevron := box.children[0]
	cr := chevron.rect
	testing.expect(t, cr.width == 9 && cr.x + cr.width < box.rect.width)

	// a press on the chevron sinks both and the release opens the menu
	x := box.rect.x + cr.x + cr.width / 2
	move(&f, x, 25)
	mouse(&f, x, 25, true)
	for _ in 0 ..< 30 {
		frame(&f)
	}
	testing.expect(t, box.content_offset.y > 0)
	testing.expect_value(t, chevron.content_offset.y, box.content_offset.y)
	testing.expect(t, menu(&f) == nil)
	mouse(&f, x, 25, false)
	settle(&f)
	m := menu(&f)
	testing.expect(t, m != nil && controls.popup_menu_owner(&f.host) == box)
	testing.expect_value(t, controls.popup_menu_highlighted(m), 0)
	testing.expect_value(t, m.rect.x, 10)
	testing.expect_value(t, m.rect.y, 40)
	testing.expect(t, m.rect.width >= 90)
	take(&f)

	tap(&f, sdl.K_DOWN, .DOWN)
	tap(&f, sdl.K_RETURN, .RETURN)
	seen := take(&f)
	testing.expect_value(t, model.selected, 1)
	testing.expect_value(t, box.text.caption, ".webm")
	testing.expect_value(t, len(seen), 1)
	pick, _ := yg.payload_get(seen[0].payload, controls.Combobox_Selection)
	testing.expect_value(t, pick.index, 1)
	testing.expect(t, seen[0].view == box.handle)

	// the same item and Esc send nothing
	yg.ui_focus_widget(&f.host, box)
	tap(&f, sdl.K_SPACE, .SPACE)
	tap(&f, sdl.K_RETURN, .RETURN)
	tap(&f, sdl.K_SPACE, .SPACE)
	testing.expect(t, menu(&f) != nil)
	tap(&f, sdl.K_ESCAPE, .ESCAPE)
	testing.expect_value(t, len(take(&f)), 0)

	// model changes reach the caption and an open menu
	tap(&f, sdl.K_SPACE, .SPACE)
	more := [?]string{"a", "b", "c"}
	yg.model_edit(&model)
	model.items, model.selected = more[:], 2
	yg.model_commit(&model)
	settle(&f)
	testing.expect_value(t, box.text.caption, "c")
	testing.expect_value(t, len(menu(&f).children), 3)
	controls.combobox_close_menu(box)
	settle(&f)
	testing.expect(t, menu(&f) == nil)

	box.input_disabled = true
	yg.widget_update(box, .Visuals)
	click_on(&f, box)
	testing.expect(t, menu(&f) == nil)
	box.input_disabled = false
	yg.widget_update(box, .Visuals)
	click_on(&f, box)
	testing.expect(t, menu(&f) != nil)
	yg.ui_release_widget(&f.host, box)
	settle(&f)
	testing.expect(t, menu(&f) == nil)

	// an auto width fits the widest item
	wide := [?]string{"x", "a much longer item than the rect"}
	other: controls.Combobox_Model
	other.items = wide[:]
	auto := controls.combobox(
		&f.host,
		f.layers.content,
		{rect = {10, 100, 60, 30}, width = yg.Dimension{}, model = &other},
	)
	settle(&f)
	width := auto.rect.width
	testing.expect(t, width > 60)
	yg.model_edit(&other)
	other.selected = 1
	yg.model_commit(&other)
	settle(&f)
	testing.expect_value(t, auto.rect.width, width)
}

@(test)
test_text_input :: proc(t: ^testing.T) {
	f: Fx
	if !fx_init(&f, t) {
		return
	}
	defer fx_destroy(&f)
	events: controls.Text_Input_Events
	yg.event_set_register(&f.host, &events, "yoguilib.text_input")
	model: yg.Text_Edit_Model
	model.text = "abcdef"
	w := controls.text_input(
		&f.host,
		f.layers.content,
		{
			rect = {10, 10, 200, 30},
			model = &model,
			placeholder = "name",
			select_on_focus = true,
		},
	)
	controls.text_input_add_menu(w)
	settle(&f)
	testing.expect_value(t, w.name, "text_input")
	testing.expect(t, w.background != nil && w.border != nil)
	testing.expect(t, w.focus != nil && w.handle_input)
	testing.expect_value(t, w.text_edit.placeholder, "name")

	// the press which focuses selects all
	x, y := center(w)
	click(&f, x, y)
	testing.expect_value(t, yg.text_edit_selected_text(w), "abcdef")
	click(&f, x, y)
	testing.expect_value(t, yg.text_edit_selected_text(w), "")
	take(&f)

	// without a selection and a clipboard all are disabled
	click(&f, x, y, 3)
	m := menu(&f)
	testing.expect(t, m != nil && controls.popup_menu_owner(&f.host) == w)
	for item in controls.popup_menu_items(m) {
		testing.expect(t, item.disabled)
	}
	tap(&f, sdl.K_ESCAPE, .ESCAPE)
	testing.expect_value(t, len(take(&f)), 0)

	pick :: proc(f: ^Fx, w: ^yg.Widget, i: int) {
		x, y := center(w)
		click(f, x, y, 3)
		click_on(f, row(menu(f), i))
	}
	tap(&f, sdl.K_END, .END)
	tap(&f, sdl.K_LEFT, .LEFT, sdl.KMOD_LSHIFT)
	tap(&f, sdl.K_LEFT, .LEFT, sdl.KMOD_LSHIFT)
	take(&f)
	pick(&f, w, 1)
	testing.expect_value(t, yg.ui_clipboard(&f.host), "ef")
	pick(&f, w, 0)
	testing.expect_value(t, yg.text_edit_display_text(w.text_edit), "abcd")
	pick(&f, w, 2)
	testing.expect_value(t, yg.text_edit_display_text(w.text_edit), "abcdef")
	testing.expect(t, yg.ui_focused_widget(&f.host) == w)
	take(&f)

	// the controller validates: an unwritten text is shown as before
	send(&f, yg.Text_Input_Data{text = "!"})
	tap(&f, sdl.K_RETURN, .RETURN)
	seen := take(&f)
	testing.expect(t, len(seen) > 0)
	testing.expect_value(t, seen[len(seen) - 1].id, events.edited.id)
	testing.expect_value(t, yg.text_edit_display_text(w.text_edit), "abcdef")

	click(&f, x, y, 3)
	testing.expect(t, menu(&f) != nil)
	yg.ui_release_widget(&f.host, w)
	settle(&f)
	testing.expect(t, menu(&f) == nil)

	plain := controls.text_input(&f.host, f.layers.content, {})
	testing.expect(t, plain.mouse_event.mouse_down == 0)
}

@(test)
test_selectable_text :: proc(t: ^testing.T) {
	f: Fx
	if !fx_init(&f, t) {
		return
	}
	defer fx_destroy(&f)
	w := controls.selectable_text(
		&f.host,
		f.layers.content,
		{text = "a\r\nb\nc\rd"},
	)
	testing.expect_value(t, w.name, "selectable_text")
	testing.expect(t, w.handle_input && w.focus.no_tab_stop)
	testing.expect(t, w.size.width.mode == .Auto)
	testing.expect(t, w.size.height.mode == .Auto)
	testing.expect_value(t, w.text_view.text, "a\r\nb\nc\rd")
	line := controls.selectable_text(
		&f.host,
		f.layers.content,
		{
			name = "line",
			text = "a\r\nb\nc\rd",
			single_line = true,
			no_wrap = true,
			font_size = 18,
			rect = {0, 100, 0, 30},
			max_width = 120,
		},
	)
	testing.expect_value(t, line.text_view.text, "a b c d")
	testing.expect(t, line.text_view.no_wrap)
	testing.expect(t, line.size.height.mode == .Fixed)
	settle(&f)
	click_on(&f, line)
	testing.expect(t, yg.ui_focused_widget(&f.host) == line)
	tap(&f, sdl.K_A, .A, sdl.KMOD_LCTRL)
	tap(&f, sdl.K_C, .C, sdl.KMOD_LCTRL)
	testing.expect_value(t, yg.ui_clipboard(&f.host), "a b c d")
}

@(test)
test_scrollable_textbox :: proc(t: ^testing.T) {
	f: Fx
	if !fx_init(&f, t) {
		return
	}
	defer fx_destroy(&f)
	events: controls.Scrollable_Textbox_Events
	yg.event_set_register(&f.host, &events, "yoguilib.scrollable_textbox")
	lines :: "l\nl\nl\nl\nl\nl\nl\nl\nl\nl\nl\nl\nl\nl\nl\nl\nl\nl\nl\nl\n"
	model: controls.Scrollable_Textbox_Model
	model.text = lines
	box := controls.scrollable_textbox(
		&f.host,
		f.layers.content,
		{rect = {0, 0, 200, 100}, model = &model},
	)
	controls.scrollable_textbox_add_menu(box)
	still := controls.scrollable_textbox(
		&f.host,
		f.layers.content,
		{rect = {0, 120, 200, 100}, text = lines, no_keys = true},
	)
	settle(&f)
	testing.expect_value(t, box.name, "scrollable_textbox")
	area, bar := box.children[0], box.children[1]
	text := area.children[0]
	testing.expect_value(t, bar.rect.width, 18)
	testing.expect_value(t, bar.rect.height, 100)
	testing.expect_value(t, text.rect.width, area.scroll.viewport_size.x)
	testing.expect(t, model.content_height > model.viewport_height)
	testing.expect(t, model.viewport_height > 0)
	take(&f)

	offset :: proc(w: ^yg.Widget) -> f32 {
		return w.children[0].scroll.offset.y
	}
	// unfocused and unclaimed: the topmost box with keys
	tap(&f, sdl.K_J, .J)
	testing.expect_value(t, offset(box), 24)
	testing.expect_value(t, offset(still), 0)
	testing.expect_value(t, model.scroll_offset, 24)
	// the controller saw it first
	testing.expect_value(t, f.keys, 1)
	seen := take(&f)
	testing.expect_value(t, len(seen), 1)
	testing.expect_value(t, seen[0].id, events.scrolled.id)
	pos, _ := yg.payload_get(seen[0].payload, controls.Scroll_Pos)
	testing.expect_value(t, pos.offset, 24)

	tap(&f, sdl.K_PAGEDOWN, .PAGEDOWN)
	testing.expect_value(t, offset(box), 24 + model.viewport_height)
	tap(&f, sdl.K_END, .END, sdl.KMOD_LCTRL)
	end := model.content_height - model.viewport_height
	testing.expect_value(t, offset(box), end)
	tap(&f, sdl.K_HOME, .HOME, sdl.KMOD_LCTRL)
	testing.expect_value(t, offset(box), 0)

	// focused, before the controllers
	yg.ui_focus_widget(&f.host, box)
	f.keys = 0
	tap(&f, sdl.K_DOWN, .DOWN)
	testing.expect_value(t, offset(box), 24)
	testing.expect_value(t, f.keys, 0)
	yg.ui_focus_widget(&f.host, still)
	// a box without keys claims none
	tap(&f, sdl.K_K, .K)
	testing.expect_value(t, offset(box), 0)
	testing.expect_value(t, offset(still), 0)

	// the wheel and the scrollbar arrow
	send(&f, yg.Mouse_Wheel_Data{mouse_x = 50, mouse_y = 50, y = -1})
	settle(&f)
	testing.expect_value(t, offset(box), 40)
	click_on(&f, bar.children[2])
	testing.expect_value(t, offset(box), 64)
	testing.expect_value(t, model.scroll_offset, 64)
	take(&f)

	// requests are applied once
	yg.model_edit(&model)
	controls.scrollable_textbox_model_request(&model, .Offset, 120)
	yg.model_commit(&model)
	settle(&f)
	testing.expect_value(t, offset(box), 120)
	testing.expect_value(t, model.scroll_offset, 120)
	testing.expect_value(t, len(take(&f)), 1)
	area.scroll.offset.y = 40
	yg.widget_update(area, .Layout)
	settle(&f)
	testing.expect_value(t, offset(box), 40)

	// select all and copy through the keys and the menu
	yg.ui_set_clipboard(&f.host, "kept")
	yg.ui_focus_widget(&f.host, box)
	tap(&f, sdl.K_C, .C, sdl.KMOD_LCTRL)
	testing.expect_value(t, yg.ui_clipboard(&f.host), "kept")
	click(&f, 30, 30, 3)
	testing.expect(t, controls.popup_menu_items(menu(&f))[0].disabled)
	click_on(&f, row(menu(&f), 1))
	testing.expect_value(
		t,
		controls.scrollable_textbox_selected_text(box),
		lines,
	)
	click(&f, 30, 30, 3)
	click_on(&f, row(menu(&f), 0))
	testing.expect_value(t, yg.ui_clipboard(&f.host), lines)

	// a focused text input inside the box keeps the keys that it binds
	edit := controls.text_input(&f.host, box, {rect = {0, 0, 80, 24}})
	yg.ui_focus_widget(&f.host, edit)
	settle(&f)
	kept := offset(box)
	tap(&f, sdl.K_DOWN, .DOWN)
	tap(&f, sdl.K_J, .J)
	testing.expect_value(t, offset(box), kept)
	yg.ui_release_widget(&f.host, edit)

	// a modal layer without a box takes the keys away
	yg.ui_clear_focus(&f.host)
	modal := yg.widget_make(&f.host, f.layers.content, {name = "modal"})
	yg.widget_add_focus(modal, {modal_root = true, skip = true})
	settle(&f)
	before := offset(box)
	tap(&f, sdl.K_J, .J)
	testing.expect_value(t, offset(box), before)
}

@(test)
test_scrollable_textbox_follow_tail :: proc(t: ^testing.T) {
	f: Fx
	if !fx_init(&f, t) {
		return
	}
	defer fx_destroy(&f)
	model: controls.Scrollable_Textbox_Model
	model.text = "one"
	box := controls.scrollable_textbox(
		&f.host,
		f.layers.content,
		{rect = {0, 0, 200, 60}, model = &model, follow_tail = true},
	)
	settle(&f)
	set :: proc(
		f: ^Fx,
		m: ^controls.Scrollable_Textbox_Model,
		text: string,
		request := controls.Scroll_Request.None,
	) {
		yg.model_edit(m)
		m.text = text
		if request != .None {
			controls.scrollable_textbox_model_request(m, request)
		}
		yg.model_commit(m)
		settle(f)
	}
	area := box.children[0]
	end :: proc(m: ^controls.Scrollable_Textbox_Model) -> f32 {
		return max(0, m.content_height - m.viewport_height)
	}
	set(&f, &model, "one\n2\n3\n4\n5\n6")
	testing.expect(t, end(&model) > 0)
	testing.expect_value(t, area.scroll.offset.y, end(&model))
	// scrolled away: the position stays
	tap(&f, sdl.K_HOME, .HOME, sdl.KMOD_LCTRL)
	set(&f, &model, "one\n2\n3\n4\n5\n6\n7")
	testing.expect_value(t, area.scroll.offset.y, 0)
	// a request which comes with new text wins
	set(&f, &model, "one\n2\n3\n4\n5\n6\n7\n8", .Bottom)
	testing.expect_value(t, area.scroll.offset.y, end(&model))
	set(&f, &model, "one\n2\n3\n4\n5\n6\n7\n8\n9", .Top)
	testing.expect_value(t, area.scroll.offset.y, 0)
}
