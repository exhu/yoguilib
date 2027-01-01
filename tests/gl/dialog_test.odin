// Dialogs and message boxes.
package gl_tests

import "core:testing"
import gl "vendor:OpenGL"
import sdl "vendor:sdl3"

import yg "../../yoguilib"
import "../../yoguilib/controls"
import "../../yoguilib/render"

@(private = "file")
Card :: struct {
	card, button: ^yg.Widget,
}

@(private = "file")
make_card :: proc(f: ^Dlg_Fx, action: yg.Event_Id) -> (c: Card) {
	c.card = controls.dialog_card(
		&f.host,
		f.layers.dialog,
		{width = 160, height = 100},
	)
	c.button = controls.button(
		&f.host,
		c.card,
		{rect = {0, 0, 80, 28}, action = action},
	)
	return
}

@(private = "file")
id :: proc(f: ^Dlg_Fx, name: string) -> yg.Event_Id {
	return yg.event_register(&f.host.events, name)
}

@(private = "file")
in_dialog_context :: proc(f: ^Dlg_Fx) -> bool {
	return yg.input_contexts_has(
		&f.host.input_contexts,
		yg.DIALOG_INPUT_CONTEXT,
	)
}

@(private = "file")
expect_open :: proc(
	t: ^testing.T,
	f: ^Dlg_Fx,
	top: ^yg.Widget,
	loc := #caller_location,
) {
	testing.expect(t, controls.dialog_active(&f.host) == top, loc = loc)
	testing.expect_value(t, f.layers.dialog.hidden, top == nil, loc = loc)
	testing.expect_value(t, in_dialog_context(f), top != nil, loc = loc)
	testing.expect_value(t, f.host.input_blocked, top != nil, loc = loc)
	for child in f.layers.dialog.children {
		testing.expect_value(t, child.hidden, child != top, loc = loc)
	}
}

@(test)
test_dialog_stack_and_focus :: proc(t: ^testing.T) {
	f: Dlg_Fx
	if !dlg_init(&f, t) {
		return
	}
	defer dlg_destroy(&f)
	under := controls.button(
		&f.host,
		f.layers.content,
		{rect = {0, 0, 60, 30}, action = id(&f, "under")},
	)
	a, b := make_card(&f, id(&f, "a")), make_card(&f, id(&f, "b"))
	dlg_settle(&f)
	yg.ui_focus_widget(&f.host, under)
	testing.expect(t, yg.ui_focused_widget(&f.host) == under)

	items := []controls.Menu_Item{{label = "Item"}}
	controls.popup_menu_open(&f.host, {5, 40}, {items = items})
	dlg_settle(&f)
	testing.expect(t, controls.popup_menu_current(&f.host) != nil)

	controls.dialog_show(&f.host, a.card)
	dlg_settle(&f)
	testing.expect(t, controls.popup_menu_current(&f.host) == nil)
	expect_open(t, &f, a.card)
	// the focus stays inside the dialog
	yg.ui_focus_widget(&f.host, under)
	testing.expect(t, yg.ui_focused_widget(&f.host) != under)
	yg.ui_focus_widget(&f.host, a.button)

	controls.dialog_show(&f.host, b.card)
	dlg_settle(&f)
	expect_open(t, &f, b.card)
	testing.expect(t, controls.dialog_is_open(&f.host, a.card))
	yg.ui_focus_widget(&f.host, b.button)

	controls.dialog_close(&f.host, b.card)
	dlg_settle(&f)
	expect_open(t, &f, a.card)
	testing.expect(t, yg.ui_focused_widget(&f.host) == a.button)

	// showing an open one again moves it to the top
	controls.dialog_show(&f.host, b.card)
	controls.dialog_show(&f.host, a.card)
	dlg_settle(&f)
	expect_open(t, &f, a.card)
	controls.dialog_close(&f.host, b.card)
	expect_open(t, &f, a.card)
	controls.dialog_close(&f.host, a.card)
	dlg_settle(&f)
	expect_open(t, &f, nil)
	testing.expect(t, yg.ui_focused_widget(&f.host) == under)

	controls.dialog_show(&f.host, a.card)
	controls.dialog_show(&f.host, b.card)
	controls.dialog_close_all(&f.host)
	dlg_settle(&f)
	expect_open(t, &f, nil)
	testing.expect(t, !controls.dialog_is_open(&f.host, a.card))
	testing.expect(t, yg.ui_focused_widget(&f.host) == under)

	// released dialogs leave the stack
	c := make_card(&f, id(&f, "c"))
	controls.dialog_show(&f.host, a.card)
	controls.dialog_show(&f.host, b.card)
	controls.dialog_show(&f.host, c.card)
	yg.ui_release_widget(&f.host, b.card)
	dlg_settle(&f)
	expect_open(t, &f, c.card)
	yg.ui_release_widget(&f.host, c.card)
	dlg_settle(&f)
	expect_open(t, &f, a.card)
	d := make_card(&f, id(&f, "d"))
	controls.dialog_show(&f.host, d.card)
	// one before the shown one: its position among the cards changes
	e := make_card(&f, id(&f, "e"))
	yg.ui_release_widget(&f.host, e.card)
	dlg_settle(&f)
	expect_open(t, &f, d.card)
	yg.ui_release_widget(&f.host, a.card)
	dlg_settle(&f)
	expect_open(t, &f, d.card)
	yg.ui_release_widget(&f.host, d.card)
	dlg_settle(&f)
	expect_open(t, &f, nil)
	testing.expect(t, yg.ui_focused_widget(&f.host) == under)
}

@(test)
test_dialog_esc_enter_and_blocking :: proc(t: ^testing.T) {
	f: Dlg_Fx
	if !dlg_init(&f, t) {
		return
	}
	defer dlg_destroy(&f)
	events := controls.dialog_events(&f.host)
	ok := id(&f, "ok")
	a := make_card(&f, ok)
	b := controls.dialog_card(
		&f.host,
		f.layers.dialog,
		{width = 240, height = 120},
	)
	def := controls.button(
		&f.host,
		b,
		{rect = {0, 0, 80, 28}, action = ok, default_button = true},
	)
	model := yg.model_create_for_widget(
		&f.host.models,
		b.handle,
		yg.Text_Edit_Model,
	).model
	edited := id(&f, "edited")
	field := controls.text_input(
		&f.host,
		b,
		{rect = {0, 0, 100, 28}, model = model, edited = edited},
	)
	dlg_settle(&f)
	dlg_tap(&f, sdl.K_A, .A)
	testing.expect_value(t, f.keys, 1)
	dlg_tap(&f, sdl.K_ESCAPE, .ESCAPE)
	testing.expect_value(t, f.keys, 2)

	controls.dialog_show(&f.host, a.card)
	controls.dialog_show(&f.host, b)
	dlg_settle(&f)
	dlg_take(&f)
	dlg_tap(&f, sdl.K_A, .A)
	dlg_tap(&f, sdl.K_ESCAPE, .ESCAPE, sdl.KMOD_LSHIFT)
	testing.expect_value(t, len(dlg_take(&f)), 0)
	dlg_send(
		&f,
		yg.Key_Data {
			key = sdl.K_ESCAPE,
			scancode = .ESCAPE,
			down = true,
			repeat = true,
		},
	)
	testing.expect_value(t, len(dlg_take(&f)), 0)
	dlg_tap(&f, sdl.K_ESCAPE, .ESCAPE)
	seen := dlg_take(&f)
	testing.expect_value(t, len(seen), 1)
	testing.expect_value(t, seen[0].id, events.cancel)
	testing.expect_value(t, seen[0].widget, b.handle)
	// the dialog stays open, and no key reached the controller
	expect_open(t, &f, b)
	testing.expect_value(t, f.keys, 2)

	// Enter presses the default button of the top dialog only
	dlg_tap(&f, sdl.K_RETURN, .RETURN)
	seen = dlg_take(&f)
	testing.expect(t, len(seen) == 1 && seen[0].id == ok)

	// Esc reverts an edit first, the next one cancels
	yg.ui_focus_widget(&f.host, field)
	dlg_type(&f, "x")
	dlg_take(&f)
	dlg_tap(&f, sdl.K_ESCAPE, .ESCAPE)
	for s in dlg_take(&f) {
		testing.expect(t, s.id != events.cancel)
	}
	dlg_tap(&f, sdl.K_ESCAPE, .ESCAPE)
	seen = dlg_take(&f)
	testing.expect(t, len(seen) == 1 && seen[0].id == events.cancel)

	// Enter in a text field commits, then presses the default button
	yg.ui_focus_widget(&f.host, field)
	dlg_type(&f, "y")
	dlg_take(&f)
	dlg_tap(&f, sdl.K_RETURN, .RETURN)
	seen = dlg_take(&f)
	testing.expect_value(t, len(seen), 2)
	if len(seen) == 2 {
		testing.expect(t, seen[0].id == edited && seen[1].id == ok)
	}
	def.input_disabled = true
	yg.widget_update(def, .Visuals)
	dlg_type(&f, "z")
	dlg_take(&f)
	dlg_tap(&f, sdl.K_RETURN, .RETURN)
	seen = dlg_take(&f)
	testing.expect(t, len(seen) == 1 && seen[0].id == edited)
}

@(test)
test_text_dialog :: proc(t: ^testing.T) {
	f: Dlg_Fx
	if !dlg_init(&f, t, 800, 600) {
		return
	}
	defer dlg_destroy(&f)
	more := id(&f, "more")
	d := controls.text_dialog(
		&f.host,
		f.layers.dialog,
		{title = "About", text = "text", extra_text = "More", extra = more},
	)
	controls.dialog_show(&f.host, d.card)
	dlg_settle(&f)
	testing.expect_value(t, d.card.rect.width, controls.TEXT_DIALOG_WIDTH)
	testing.expect_value(t, d.card.rect.height, controls.TEXT_DIALOG_HEIGHT)
	testing.expect_value(t, d.header.rect.width, 606)
	testing.expect_value(t, d.textbox.rect.width, 606)
	testing.expect_value(t, d.textbox.rect.height, 406)
	testing.expect(t, yg.widget_find(d.card, "resize_grip") != nil)
	dlg_click(&f, yg.widget_find(d.card, "extra"))
	seen := dlg_take(&f)
	testing.expect(t, len(seen) == 1 && seen[0].id == more)
	dlg_click(&f, yg.widget_find(d.card, "close"))
	seen = dlg_take(&f)
	events := controls.dialog_events(&f.host)
	testing.expect(t, len(seen) == 1 && seen[0].id == events.close)
	expect_open(t, &f, d.card)
}

// Opens `box`, clicks the button `name` and returns the results.
@(private = "file")
results :: proc(
	f: ^Dlg_Fx,
	t: ^testing.T,
	loc := #caller_location,
) -> []controls.Message_Box_Result {
	result := controls.message_box_events(&f.host).result.id
	out := make([dynamic]controls.Message_Box_Result, context.temp_allocator)
	for s in dlg_take(f) {
		testing.expect_value(t, s.id, result, loc = loc)
		r, _ := yg.payload_get(s.payload, controls.Message_Box_Result)
		append(&out, r)
	}
	return out[:]
}

@(private = "file")
expect_result :: proc(
	f: ^Dlg_Fx,
	t: ^testing.T,
	want: controls.Message_Box_Result,
	loc := #caller_location,
) {
	got := results(f, t, loc)
	testing.expect_value(t, len(got), 1, loc = loc)
	if len(got) == 1 {
		testing.expect_value(t, got[0], want, loc = loc)
	}
}

@(private = "file")
show :: proc(f: ^Dlg_Fx, box: ^yg.Widget) {
	controls.dialog_show(&f.host, box)
	dlg_settle(f)
	dlg_take(f)
}

@(test)
test_message_box_buttons :: proc(t: ^testing.T) {
	f: Dlg_Fx
	if !dlg_init(&f, t, 640, 480) {
		return
	}
	defer dlg_destroy(&f)
	R :: controls.Message_Box_Result
	sets := [controls.Message_Box_Buttons][]R {
		.Ok                  = {.Ok},
		.Ok_Cancel           = {.Ok, .Cancel},
		.Abort_Retry_Ignore  = {.Abort, .Retry, .Ignore},
		.Yes_No_Cancel       = {.Yes, .No, .Cancel},
		.Yes_No              = {.Yes, .No},
		.Retry_Cancel        = {.Retry, .Cancel},
		.Cancel_Try_Continue = {.Cancel, .Try_Again, .Continue},
	}
	names := #partial [R]string {
		.Ok        = "ok",
		.Cancel    = "cancel",
		.Abort     = "abort",
		.Retry     = "retry",
		.Ignore    = "ignore",
		.Yes       = "yes",
		.No        = "no",
		.Try_Again = "try_again",
		.Continue  = "continue",
		.Help      = "help",
	}
	for set, buttons in sets {
		box := controls.message_box(
			&f.host,
			f.layers.dialog,
			{title = "T", message = "Done", buttons = buttons, help = true},
		)
		row := yg.widget_find(box, "buttons")
		testing.expect_value(t, len(row.children), len(set) + 1)
		for r in set {
			show(&f, box)
			dlg_click(&f, yg.widget_find(box, names[r]))
			expect_result(&f, t, r)
			testing.expect(t, !controls.dialog_is_open(&f.host, box))
		}
		show(&f, box)
		dlg_click(&f, yg.widget_find(box, "help"))
		expect_result(&f, t, .Help)
		testing.expect(t, controls.dialog_is_open(&f.host, box))
		yg.ui_release_widget(&f.host, box)
		dlg_settle(&f)
	}
}

@(test)
test_message_box_keys :: proc(t: ^testing.T) {
	f: Dlg_Fx
	if !dlg_init(&f, t, 640, 480) {
		return
	}
	defer dlg_destroy(&f)
	box :: proc(
		f: ^Dlg_Fx,
		desc: controls.Message_Box_Desc,
	) -> ^yg.Widget {
		w := controls.message_box(&f.host, f.layers.dialog, desc)
		show(f, w)
		return w
	}
	// Esc and Close
	b := box(&f, {title = "T", message = "m"})
	dlg_tap(&f, sdl.K_ESCAPE, .ESCAPE)
	expect_result(&f, t, .Ok)
	testing.expect(t, !controls.dialog_is_open(&f.host, b))
	b = box(&f, {title = "T", message = "m", buttons = .Yes_No_Cancel})
	dlg_click(&f, yg.widget_find(b, "close"))
	expect_result(&f, t, .Cancel)
	b = box(&f, {title = "T", message = "m", buttons = .Yes_No})
	testing.expect(t, yg.widget_find(b, "close") == nil)
	dlg_tap(&f, sdl.K_ESCAPE, .ESCAPE)
	testing.expect_value(t, len(results(&f, t)), 0)

	// letters only of shown buttons, also with Alt
	dlg_tap(&f, sdl.K_R, .R)
	dlg_tap(&f, sdl.K_C, .C)
	testing.expect_value(t, len(results(&f, t)), 0)
	dlg_tap(&f, sdl.K_N, .N)
	expect_result(&f, t, .No)
	testing.expect(t, !controls.dialog_is_open(&f.host, b))
	b = box(&f, {title = "T", message = "m", buttons = .Yes_No})
	dlg_tap(&f, sdl.K_Y, .Y, sdl.KMOD_LALT)
	expect_result(&f, t, .Yes)

	// the default button, with nothing focused
	b = box(
		&f,
		{
			title = "T",
			message = "m",
			buttons = .Abort_Retry_Ignore,
			default_button = 2,
		},
	)
	testing.expect(t, yg.ui_focused_widget(&f.host) == nil)
	dlg_tap(&f, sdl.K_RETURN, .RETURN)
	expect_result(&f, t, .Retry)
	b = box(
		&f,
		{title = "T", message = "m", buttons = .Yes_No, default_button = 9},
	)
	dlg_tap(&f, sdl.K_RETURN, .RETURN)
	expect_result(&f, t, .Yes)

	// a second press queued behind the first sends nothing
	b = box(&f, {title = "T", message = "m"})
	events := controls.message_box_events(&f.host)
	button := yg.widget_find(b, "ok")
	for _ in 0 ..< 2 {
		yg.ui_pass_view_event(&f.host, button, events.press_ok)
	}
	dlg_settle(&f)
	expect_result(&f, t, .Ok)

	// copying
	b = box(
		&f,
		{
			title = "Title",
			message = "two\nlines",
			buttons = .Ok_Cancel,
			help = true,
		},
	)
	dlg_tap(&f, sdl.K_C, .C, sdl.KMOD_LCTRL)
	testing.expect_value(
		t,
		yg.ui_clipboard(&f.host),
		"Title\n\ntwo\nlines\n\nOK  Cancel  Help",
	)
	text := yg.widget_find(b, "text")
	yg.ui_focus_widget(&f.host, text)
	yg.text_view_select(text.text_view, 0, 3)
	dlg_tap(&f, sdl.K_INSERT, .INSERT, sdl.KMOD_LCTRL)
	testing.expect_value(t, yg.ui_clipboard(&f.host), "two")
	testing.expect_value(t, len(results(&f, t)), 0)
	dlg_tap(&f, sdl.K_ESCAPE, .ESCAPE)
	expect_result(&f, t, .Cancel)
	testing.expect(t, !yg.text_view_has_selection(text.text_view))

	// an own event, and none
	own := id(&f, "own")
	box(&f, {title = "T", message = "m", event = own})
	dlg_tap(&f, sdl.K_ESCAPE, .ESCAPE)
	seen := dlg_take(&f)
	testing.expect(t, len(seen) == 1 && seen[0].id == own)
	b = box(&f, {title = "T", message = "m", no_event = true})
	dlg_tap(&f, sdl.K_ESCAPE, .ESCAPE)
	testing.expect_value(t, len(dlg_take(&f)), 0)
	testing.expect(t, !controls.dialog_is_open(&f.host, b))
}

@(test)
test_message_box_layout :: proc(t: ^testing.T) {
	f: Dlg_Fx
	if !dlg_init(&f, t, 800, 600) {
		return
	}
	defer dlg_destroy(&f)
	short := controls.message_box(
		&f.host,
		f.layers.dialog,
		{title = "T", message = "Done"},
	)
	show(&f, short)
	testing.expect_value(t, short.rect.width, 320)
	testing.expect(t, yg.widget_find(short, "icon") == nil)
	long := controls.message_box(
		&f.host,
		f.layers.dialog,
		{
			title = "T",
			message = "a long message which has to be wrapped onto " +
			"several lines because it is much wider than the limit of " +
			"the text of a message box",
			icon = .Warning,
		},
	)
	show(&f, long)
	text := yg.widget_find(long, "text")
	testing.expect(t, text.rect.width <= 420 && text.rect.height > 30)
	testing.expect_value(t, long.rect.width, text.rect.width + 40 + 14 + 34)
	icon := yg.widget_find(long, "icon")
	testing.expect_value(t, icon.rect.width, 40)
	testing.expect_value(t, icon.text.color, yg.Color_Role.Warning)

	// a resized box gives the space to the text
	grip := yg.widget_find(long, "resize_grip")
	x, y := dlg_center(grip)
	dlg_send(&f, yg.Mouse_Motion_Data{x = x, y = y})
	dlg_mouse(&f, x, y, true)
	dlg_send(&f, yg.Mouse_Motion_Data{x = x + 60, y = y + 40})
	dlg_mouse(&f, x + 60, y + 40, false)
	dlg_settle(&f)
	body := yg.widget_find(long, "body")
	testing.expect(t, long.rect.width > 500)
	testing.expect_value(t, text.rect.width, long.rect.width - 34 - 54)
	testing.expect(t, body.rect.height > text.rect.height)
}

// The cut-outs of the icons are open with the non-zero fill rule.
@(test)
test_message_box_icons :: proc(t: ^testing.T) {
	f: Dlg_Fx
	if !dlg_init(&f, t) {
		return
	}
	defer dlg_destroy(&f)
	icons := [?]struct {
		icon:        yg.Vector_Icon,
		solid, open: [][2]f32,
	} {
		{
			controls.MESSAGE_BOX_ERROR_ICON,
			{{12, 4}, {4, 12}},
			{{12, 12}, {9, 9}, {15, 15}},
		},
		{
			controls.MESSAGE_BOX_QUESTION_ICON,
			{{4, 12}, {12, 3}},
			{{12, 6.75}, {12, 13}, {12, 17.75}},
		},
		{
			controls.MESSAGE_BOX_WARNING_ICON,
			{{6, 18.5}, {18, 18.5}},
			{{12, 11}, {12, 18}},
		},
		{
			controls.MESSAGE_BOX_INFO_ICON,
			{{4, 12}, {18, 12}},
			{{12, 7}, {12, 15}},
		},
	}
	w := yg.widget_make(
		&f.host,
		f.layers.content,
		{name = "icon", size = yg.size_fixed(48, 48)},
	)
	yg.widget_add_text(w, {color = render.Color{1, 0, 0, 1}})
	yg.widget_add_icon(w, {}, {48, 1})
	for c in icons {
		yg.widget_set_icon(w, c.icon)
		yg.widget_update(w, .Visuals)
		dlg_settle(&f)
		r := yg.widget_window_rect(w)
		lit :: proc(r: [2]f32, p: [2]f32) -> bool {
			pixel := read_at(int(r.x + p.x * 2), int(r.y + p.y * 2))
			return pixel.r > 200 && pixel.g < 100
		}
		gl.BindFramebuffer(gl.FRAMEBUFFER, 0)
		for p in c.solid {
			testing.expect(t, lit({r.x, r.y}, p))
		}
		for p in c.open {
			testing.expect(t, !lit({r.x, r.y}, p))
		}
	}
}
