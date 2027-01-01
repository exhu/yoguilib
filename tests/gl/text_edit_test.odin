// The text edit and text view systems on an offscreen window.
package gl_tests

import "core:strings"
import "core:testing"
import "core:unicode/utf8"
import sdl "vendor:sdl3"

import yg "../../yoguilib"

@(private = "file")
Fx :: struct {
	using controller: yg.Controller,
	host:             yg.Ui,
	root, edit:       ^yg.Widget,
	model:            yg.Text_Edit_Model,
	now:              i64,
	edited_id:        yg.Event_Id,
	selection_id:     yg.Event_Id,
	// Of the events seen.
	edited:           int,
	payload:          yg.Text_Edit_Payload,
	text:             string,
	selections:       [dynamic]yg.Text_Selection,
	// Events of the other ids, and unconsumed key downs.
	others:           [dynamic]yg.Event_Id,
	keys:             int,
}

@(private = "file", rodata)
FX_PROCS := yg.Controller_Procs {
	handle_event = proc(c: ^yg.Controller, ev: yg.App_Event) -> bool {
		f := (^Fx)(c.data)
		#partial switch v in ev.data {
		case yg.Key_Data:
			if v.down {
				f.keys += 1
			}
		case yg.View_Data:
			switch v.id {
			case f.edited_id:
				p, _ := yg.payload_get(v.payload, yg.Text_Edit_Payload)
				f.edited += 1
				delete(f.text)
				f.text = strings.clone(p.text)
				f.payload = p
			case f.selection_id:
				p, _ := yg.payload_get(v.payload, yg.Text_Selection)
				append(&f.selections, p)
			case:
				append(&f.others, v.id)
			}
		}
		return false
	},
}

// 10 logic units per code point.
@(private = "file")
mono :: proc(data: rawptr, text: string) -> f32 {
	return 10 * f32(utf8.rune_count_in_string(text))
}

@(private = "file")
set_model :: proc(f: ^Fx, text: string, cursor, start, end: int) {
	yg.model_edit(&f.model)
	f.model.text = text
	f.model.cursor = cursor
	f.model.sel_start = start
	f.model.sel_end = end
	yg.model_commit(&f.model)
}

// An edit of 112 x 28 at (20, 30): the content starts at (27, 35).
@(private = "file")
fx_init :: proc(f: ^Fx, t: ^testing.T, text: string) -> bool {
	yg.ui_init_headless(&f.host)
	if !gl_test_window_init(t, &f.host.window, "text_edit") {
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
	f.edited_id = yg.event_register(&f.host.events, "edited")
	f.selection_id = yg.event_register(&f.host.events, "selection")
	f.model = {
		text      = text,
		cursor    = len(text),
		sel_start = len(text),
		sel_end   = len(text),
	}
	yg.model_register_for_controller(
		&f.host.models,
		f,
		&f.model,
		yg.model_destroy_none,
	)
	f.root = yg.widget_make(&f.host, nil, {name = "root"})
	yg.ui_set_root(&f.host, f.root)
	size := yg.size_fixed(112, 28)
	size.padding = yg.insets_vh(4, 6)
	f.edit = yg.widget_make(
		&f.host,
		f.root,
		{rect = {20, 30, 112, 28}, size = size, border = yg.Border{width = 1}},
	)
	yg.widget_add_text_edit(
		f.edit,
		{
			model = yg.model_handle(&f.model),
			edited_event = f.edited_id,
			selection_event = f.selection_id,
			measure = {mono, nil},
		},
	)
	run(f)
	return true
}

@(private = "file")
fx_destroy :: proc(f: ^Fx) {
	yg.window_destroy(&f.host.window)
	yg.ui_destroy(&f.host)
	delete(f.text)
	delete(f.selections)
	delete(f.others)
}

@(private = "file")
run :: proc(f: ^Fx) {
	yg.ui_run_queued_events(&f.host)
}

@(private = "file")
send :: proc(f: ^Fx, data: yg.Event_Data) {
	yg.ui_send_event(&f.host, {data = data})
	run(f)
}

@(private = "file")
key :: proc(
	f: ^Fx,
	code: sdl.Keycode,
	mod: sdl.Keymod = sdl.KMOD_NONE,
	repeat := false,
) {
	send(f, yg.Key_Data{key = code, mod = mod, down = true, repeat = repeat})
}

// True if no system consumed the key.
@(private = "file")
passes :: proc(
	f: ^Fx,
	code: sdl.Keycode,
	mod: sdl.Keymod = sdl.KMOD_NONE,
) -> bool {
	before := f.keys
	key(f, code, mod)
	return f.keys > before
}

@(private = "file")
type_text :: proc(f: ^Fx, text: string) {
	yg.ui_send_event(&f.host, yg.event_text_input(0, text))
	run(f)
}

@(private = "file")
compose :: proc(f: ^Fx, text: string) {
	yg.ui_send_event(&f.host, yg.event_text_editing(0, text, len(text), 0))
	run(f)
}

@(private = "file")
focus :: proc(f: ^Fx) {
	yg.ui_focus_widget(&f.host, f.edit)
	run(f)
}

@(private = "file")
blur :: proc(f: ^Fx) {
	yg.ui_clear_focus(&f.host)
	run(f)
}

@(private = "file")
press :: proc(f: ^Fx, x, y: f32, clicks: u8 = 1, button: u8 = 1) {
	send(
		f,
		yg.Mouse_Button_Data {
			x = x,
			y = y,
			button = button,
			down = true,
			clicks = clicks,
		},
	)
}

@(private = "file")
release :: proc(f: ^Fx, x, y: f32) {
	send(f, yg.Mouse_Button_Data{x = x, y = y, button = 1, clicks = 1})
}

@(private = "file")
motion :: proc(f: ^Fx, x, y: f32, held := true) {
	state: sdl.MouseButtonFlags
	if held {
		state = {.LEFT}
	}
	send(f, yg.Mouse_Motion_Data{x = x, y = y, state = state})
}

// The window x of the text position after `n` characters.
@(private = "file")
x_at :: proc(n: f32) -> f32 {
	return 27 + 10 * n
}

@(private = "file")
shown :: proc(
	t: ^testing.T,
	f: ^Fx,
	text: string,
	cursor, anchor: int,
	loc := #caller_location,
) {
	te := f.edit.text_edit
	testing.expect_value(t, yg.text_edit_display_text(te), text, loc = loc)
	testing.expect_value(t, te.draft.cursor, cursor, loc = loc)
	testing.expect_value(t, te.draft.anchor, anchor, loc = loc)
}

// The only selection event since the last call.
@(private = "file")
selected :: proc(
	t: ^testing.T,
	f: ^Fx,
	cursor, start, end: int,
	loc := #caller_location,
) {
	testing.expect_value(t, len(f.selections), 1, loc = loc)
	if len(f.selections) == 1 {
		testing.expect_value(
			t,
			f.selections[0],
			yg.Text_Selection{cursor, start, end},
			loc = loc,
		)
	}
	clear(&f.selections)
}

@(test)
test_text_edit_session :: proc(t: ^testing.T) {
	f: Fx
	if !fx_init(&f, t, "hello") {
		return
	}
	defer fx_destroy(&f)
	te := f.edit.text_edit
	window := f.host.window.handle

	// nothing focused: text and keys pass
	type_text(&f, "x")
	testing.expect(t, passes(&f, sdl.K_LEFT))
	shown(t, &f, "hello", 5, 5)
	testing.expect(t, !sdl.TextInputActive(window))

	focus(&f)
	testing.expect(t, te.editing && te.has_focus && te.caret_on)
	testing.expect(t, sdl.TextInputActive(window))
	type_text(&f, " world")
	shown(t, &f, "hello world", 11, 11)
	testing.expect_value(t, f.edited, 0)
	testing.expect_value(t, f.model.text, "hello")
	testing.expect_value(t, f.model.cursor, 11)

	// the caret blinks by a timer
	for on in ([]bool{false, true}) {
		f.now += 530_000_000
		run(&f)
		testing.expect_value(t, te.caret_on, on)
	}

	// Return commits and keeps the focus; the rejected text is dropped
	testing.expect(t, !passes(&f, sdl.K_RETURN))
	testing.expect_value(t, f.edited, 1)
	testing.expect_value(t, f.text, "hello world")
	testing.expect_value(t, f.payload.cursor, 11)
	testing.expect_value(t, f.payload.sel_start, 11)
	testing.expect_value(t, f.payload.sel_end, 11)
	testing.expect(t, !te.editing && !te.caret_on && te.has_focus)
	testing.expect_value(t, yg.text_edit_display_text(te), "hello")

	// outside a session Enter and Esc pass, printable keys do not
	testing.expect(t, passes(&f, sdl.K_RETURN))
	testing.expect(t, passes(&f, sdl.K_KP_ENTER))
	testing.expect(t, passes(&f, sdl.K_ESCAPE))
	testing.expect(t, !passes(&f, sdl.K_Q))
	testing.expect(t, !passes(&f, sdl.K_M, sdl.KMOD_LSHIFT))
	testing.expect(t, !te.editing)
	testing.expect(t, passes(&f, sdl.K_F5))
	testing.expect(t, passes(&f, sdl.K_F13))
	testing.expect(t, passes(&f, sdl.K_Q, sdl.KMOD_LCTRL))
	testing.expect(t, passes(&f, sdl.K_Q, sdl.KMOD_LALT))
	testing.expect_value(t, f.edited, 1)

	// typing starts over from the model
	type_text(&f, "!")
	shown(t, &f, "hello!", 6, 6)
	testing.expect(t, !passes(&f, sdl.K_KP_ENTER))
	testing.expect_value(t, f.text, "hello!")
	set_model(&f, "hello!", 6, 6, 6)
	run(&f)
	shown(t, &f, "hello!", 6, 6)
	testing.expect(t, !te.editing)
}

@(test)
test_text_edit_keys :: proc(t: ^testing.T) {
	CTRL :: sdl.KMOD_LCTRL
	SHIFT :: sdl.KMOD_LSHIFT
	f: Fx
	if !fx_init(&f, t, "foo bar") {
		return
	}
	defer fx_destroy(&f)
	te := f.edit.text_edit
	focus(&f)
	type_text(&f, "X")
	testing.expect(t, !passes(&f, sdl.K_ESCAPE))
	testing.expect_value(t, f.edited, 0)
	testing.expect(t, !te.editing)
	testing.expect_value(t, yg.text_edit_display_text(te), "foo bar")

	key(&f, sdl.K_LEFT, CTRL)
	testing.expect(t, te.editing)
	shown(t, &f, "foo bar", 4, 4)
	key(&f, sdl.K_RIGHT, SHIFT)
	shown(t, &f, "foo bar", 5, 4)
	key(&f, sdl.K_RIGHT, CTRL | SHIFT)
	shown(t, &f, "foo bar", 7, 4)
	key(&f, sdl.K_HOME)
	shown(t, &f, "foo bar", 0, 0)
	key(&f, sdl.K_END, SHIFT)
	shown(t, &f, "foo bar", 7, 0)
	key(&f, sdl.K_LEFT)
	shown(t, &f, "foo bar", 0, 0)

	key(&f, sdl.K_RIGHT, CTRL | SHIFT)
	type_text(&f, "baz")
	shown(t, &f, "baz bar", 3, 3)
	key(&f, sdl.K_END)
	key(&f, sdl.K_BACKSPACE, CTRL)
	shown(t, &f, "baz ", 4, 4)
	key(&f, sdl.K_BACKSPACE)
	shown(t, &f, "baz", 3, 3)
	key(&f, sdl.K_HOME)
	key(&f, sdl.K_DELETE)
	shown(t, &f, "az", 0, 0)
	type_text(&f, "b. c")
	key(&f, sdl.K_HOME)
	key(&f, sdl.K_DELETE, CTRL)
	shown(t, &f, ". caz", 0, 0)
	key(&f, sdl.K_A, CTRL)
	shown(t, &f, ". caz", 5, 0)
	testing.expect(t, !passes(&f, sdl.K_A))
	shown(t, &f, ". caz", 5, 0)

	key(&f, sdl.K_LEFT)
	key(&f, sdl.K_RIGHT, SHIFT)
	key(&f, sdl.K_RETURN)
	testing.expect_value(t, f.text, ". caz")
	testing.expect_value(t, f.payload.sel_start, 0)
	testing.expect_value(t, f.payload.sel_end, 1)
	testing.expect_value(t, f.payload.cursor, 1)

	// a model selection seeds the next session, cursor at its start
	set_model(&f, "abcdef", 1, 1, 4)
	run(&f)
	key(&f, sdl.K_RIGHT, SHIFT)
	shown(t, &f, "abcdef", 2, 4)

	// what passes a session
	testing.expect(t, passes(&f, sdl.K_S, CTRL))
	testing.expect(t, passes(&f, sdl.K_LEFT, sdl.KMOD_LALT))
	testing.expect(t, passes(&f, sdl.K_A, sdl.KMOD_LGUI))
	testing.expect(t, passes(&f, sdl.K_RETURN, CTRL))
	testing.expect(t, passes(&f, sdl.K_ESCAPE, CTRL))
	testing.expect(t, te.editing)
}

@(test)
test_text_edit_focus_model_and_ime :: proc(t: ^testing.T) {
	f: Fx
	if !fx_init(&f, t, "abc") {
		return
	}
	defer fx_destroy(&f)
	te := f.edit.text_edit
	window := f.host.window.handle

	// focus loss commits
	focus(&f)
	type_text(&f, "d")
	blur(&f)
	testing.expect_value(t, f.text, "abcd")
	testing.expect(t, !te.editing && !te.has_focus)
	testing.expect_value(t, yg.text_edit_display_text(te), "abc")
	testing.expect(t, !sdl.TextInputActive(window))

	// focus loss without a session sends nothing
	focus(&f)
	key(&f, sdl.K_RETURN)
	f.edited = 0
	blur(&f)
	testing.expect_value(t, f.edited, 0)

	// disabling, also of an ancestor, is a focus loss
	for w, i in ([]^yg.Widget{f.edit, f.root}) {
		f.edited = 0
		focus(&f)
		type_text(&f, "e")
		w.input_disabled = true
		yg.widget_update(w, .Layout)
		type_text(&f, "f")
		testing.expectf(t, f.edited == 1, "%v: %v", i, f.edited)
		testing.expect_value(t, f.text, "abce")
		testing.expect(t, !te.editing)
		press(&f, 30, 40)
		testing.expect(t, !te.has_focus)
		w.input_disabled = false
		yg.widget_update(w, .Layout)
		run(&f)
	}

	// an outside text change replaces the draft of a running session
	focus(&f)
	type_text(&f, "zz")
	set_model(&f, "new", 1, 1, 1)
	run(&f)
	testing.expect(t, te.editing)
	shown(t, &f, "new", 1, 1)

	// composition is kept apart from the text until committed
	compose(&f, "ka")
	testing.expect_value(t, string(te.preedit[:]), "ka")
	shown(t, &f, "new", 1, 1)
	type_text(&f, "K")
	testing.expect_value(t, len(te.preedit), 0)
	shown(t, &f, "nKew", 2, 2)

	// a change of the selection alone keeps the typed draft
	key(&f, sdl.K_LEFT, sdl.KMOD_LSHIFT)
	set_model(&f, "new", 1, 1, 2)
	run(&f)
	shown(t, &f, "nKew", 1, 2)

	// releasing the widget ends the session without an event
	f.edited = 0
	yg.ui_release_widget(&f.host, f.edit)
	run(&f)
	testing.expect_value(t, f.edited, 0)
	testing.expect(t, !sdl.TextInputActive(window))
	f.now += 2_000_000_000
	run(&f)
	set_model(&f, "gone", 0, 0, 0)
	run(&f)
}

@(private = "file")
push :: proc(f: ^Fx, ev: sdl.Event) {
	ev := ev
	_ = sdl.PushEvent(&ev)
	yg.ui_run_step(&f.host)
}

@(test)
test_text_edit_sdl_ime_events :: proc(t: ^testing.T) {
	f: Fx
	if !fx_init(&f, t, "a") {
		return
	}
	defer fx_destroy(&f)
	te := f.edit.text_edit
	focus(&f)
	// the IME window is kept off the content, at the caret
	area: sdl.Rect
	cursor: i32
	testing.expect(
		t,
		sdl.GetTextInputArea(f.host.window.handle, &area, &cursor),
	)
	testing.expect_value(t, area, sdl.Rect{27, 35, 98, 18})
	testing.expect_value(t, cursor, 10)
	ev: sdl.Event
	ev.edit.type = .TEXT_EDITING
	ev.edit.text = "かな"
	ev.edit.start = 2
	push(&f, ev)
	testing.expect_value(t, string(te.preedit[:]), "かな")
	shown(t, &f, "a", 1, 1)
	ev = {}
	ev.text.type = .TEXT_INPUT
	ev.text.text = "仮名 👍🏽"
	push(&f, ev)
	testing.expect_value(t, len(te.preedit), 0)
	shown(t, &f, "a仮名 👍🏽", 16, 16)
	key(&f, sdl.K_BACKSPACE)
	shown(t, &f, "a仮名 ", 8, 8)
}

@(test)
test_text_edit_scroll :: proc(t: ^testing.T) {
	f: Fx
	if !fx_init(&f, t, "") {
		return
	}
	defer fx_destroy(&f)
	te := f.edit.text_edit
	testing.expect_value(t, yg.widget_content_area(f.edit).width, 98)
	focus(&f)
	type_text(&f, "0123456789abcdef")
	// caret at 160, view 98, caret width 1
	testing.expect_value(t, te.scroll_x, 63)
	testing.expect_value(t, yg.text_edit_caret_x(te, nil), 97)
	key(&f, sdl.K_HOME)
	testing.expect_value(t, te.scroll_x, 0)
	key(&f, sdl.K_END)
	testing.expect_value(t, te.scroll_x, 63)
	key(&f, sdl.K_BACKSPACE, sdl.KMOD_LCTRL)
	testing.expect_value(t, te.scroll_x, 0)
}

@(test)
test_text_edit_mouse :: proc(t: ^testing.T) {
	f: Fx
	if !fx_init(&f, t, "hello world") {
		return
	}
	defer fx_destroy(&f)
	te := f.edit.text_edit
	// the caret at the start, so that nothing is scrolled
	set_model(&f, "hello world", 0, 0, 0)
	run(&f)

	press(&f, 10, 40)
	press(&f, x_at(3), 10)
	testing.expect(t, !te.editing)

	press(&f, x_at(3) + 2, 40)
	testing.expect(t, te.editing)
	shown(t, &f, "hello world", 3, 3)
	testing.expect_value(t, f.model.cursor, 3)
	release(&f, x_at(3), 40)
	press(&f, x_at(3) - 4, 40)
	release(&f, x_at(3), 40)
	testing.expect_value(t, len(f.selections), 0)

	// Shift is known from the last key event
	key(&f, sdl.K_LSHIFT, sdl.KMOD_LSHIFT)
	press(&f, x_at(8), 40)
	shown(t, &f, "hello world", 8, 3)
	selected(t, &f, 8, 3, 8)
	release(&f, x_at(8), 40)
	send(&f, yg.Key_Data{key = sdl.K_LSHIFT})
	press(&f, x_at(1), 40)
	selected(t, &f, 1, 1, 1)

	motion(&f, x_at(4), 40)
	selected(t, &f, 4, 1, 4)
	motion(&f, x_at(4) + 1, 50)
	testing.expect_value(t, len(f.selections), 0)
	motion(&f, x_at(2), 40)
	selected(t, &f, 2, 1, 2)
	// past the edges the hidden text scrolls into view
	motion(&f, 200, 40)
	selected(t, &f, 11, 1, 11)
	testing.expect_value(t, te.scroll_x, 13)
	motion(&f, x_at(0) - 15, 40)
	selected(t, &f, 0, 0, 1)
	testing.expect_value(t, te.scroll_x, 0)
	release(&f, 0, 40)
	motion(&f, x_at(5), 40, false)
	shown(t, &f, "hello world", 0, 1)

	// a missed release ends the drag
	press(&f, x_at(2), 40)
	clear(&f.selections)
	motion(&f, x_at(6), 40, false)
	motion(&f, x_at(6), 40)
	shown(t, &f, "hello world", 2, 2)
	testing.expect_value(t, len(f.selections), 0)
	press(&f, x_at(5), 40, button = 3)
	shown(t, &f, "hello world", 2, 2)
}

@(test)
test_text_edit_words_and_events :: proc(t: ^testing.T) {
	SHIFT :: sdl.KMOD_LSHIFT
	f: Fx
	if !fx_init(&f, t, "foo bar baz") {
		return
	}
	defer fx_destroy(&f)
	te := f.edit.text_edit
	set_model(&f, "foo bar baz", 0, 0, 0)
	run(&f)
	focus(&f)
	press(&f, x_at(5), 40)
	clear(&f.selections)
	press(&f, x_at(5), 40, 2)
	shown(t, &f, "foo bar baz", 7, 4)
	selected(t, &f, 7, 4, 7)
	motion(&f, x_at(9), 40)
	selected(t, &f, 11, 4, 11)
	motion(&f, x_at(1), 40)
	selected(t, &f, 0, 0, 7)
	motion(&f, x_at(5) + 1, 40)
	selected(t, &f, 7, 4, 7)
	release(&f, x_at(5), 40)
	press(&f, x_at(5), 40, 3)
	selected(t, &f, 11, 0, 11)
	motion(&f, x_at(1), 40)
	testing.expect_value(t, len(f.selections), 0)
	release(&f, x_at(1), 40)

	key(&f, sdl.K_HOME)
	selected(t, &f, 0, 0, 0)
	key(&f, sdl.K_HOME)
	testing.expect_value(t, len(f.selections), 0)
	key(&f, sdl.K_RIGHT, SHIFT)
	selected(t, &f, 1, 0, 1)
	type_text(&f, "X")
	selected(t, &f, 1, 1, 1)
	key(&f, sdl.K_RIGHT)
	testing.expect_value(t, f.model.cursor, 2)
	type_text(&f, "Y")
	testing.expect_value(t, f.model.cursor, 3)
	testing.expect_value(t, len(f.selections), 0)
	testing.expect_value(t, yg.text_edit_display_text(te), "XoYo bar baz")
	key(&f, sdl.K_RIGHT, SHIFT)
	selected(t, &f, 4, 3, 4)
	key(&f, sdl.K_RIGHT, SHIFT)
	selected(t, &f, 5, 3, 5)
	key(&f, sdl.K_LEFT)
	selected(t, &f, 3, 3, 3)
	key(&f, sdl.K_RETURN)
	testing.expect_value(t, len(f.selections), 0)
	testing.expect_value(t, f.edited, 1)
}

@(test)
test_text_edit_clipboard :: proc(t: ^testing.T) {
	CTRL :: sdl.KMOD_LCTRL
	SHIFT :: sdl.KMOD_LSHIFT
	f: Fx
	if !fx_init(&f, t, "hello world") {
		return
	}
	defer fx_destroy(&f)
	te := f.edit.text_edit
	ui := &f.host
	select :: proc(f: ^Fx, cursor, anchor: int) {
		yg.text_edit_state_reset(
			&f.edit.text_edit.draft,
			"hello world",
			cursor,
			anchor,
		)
	}
	testing.expect(t, passes(&f, sdl.K_C, CTRL))
	focus(&f)
	select(&f, 11, 6)
	key(&f, sdl.K_C, CTRL)
	testing.expect_value(t, yg.ui_clipboard(ui), "world")
	testing.expect(t, passes(&f, sdl.K_C, CTRL | SHIFT))

	select(&f, 5, 0)
	key(&f, sdl.K_X, sdl.KMOD_RCTRL)
	testing.expect_value(t, yg.ui_clipboard(ui), "hello")
	shown(t, &f, " world", 0, 0)
	key(&f, sdl.K_V, CTRL | sdl.KMOD_CAPS)
	shown(t, &f, "hello world", 5, 5)
	testing.expect_value(t, f.model.cursor, 5)
	key(&f, sdl.K_V, CTRL, true)
	shown(t, &f, "hello world", 5, 5)
	select(&f, 11, 6)
	key(&f, sdl.K_INSERT, CTRL)
	testing.expect_value(t, yg.ui_clipboard(ui), "world")
	select(&f, 5, 0)
	key(&f, sdl.K_DELETE, SHIFT)
	testing.expect_value(t, yg.ui_clipboard(ui), "hello")
	key(&f, sdl.K_DELETE, SHIFT)
	shown(t, &f, " world", 0, 0)
	key(&f, sdl.K_INSERT, SHIFT)
	shown(t, &f, "hello world", 5, 5)
	yg.ui_set_clipboard(ui, "")
	key(&f, sdl.K_V, CTRL)
	shown(t, &f, "hello world", 5, 5)

	// outside the modal scope the shortcuts are left alone
	modal := yg.widget_make(ui, f.root, {rect = {200, 100, 20, 20}})
	yg.widget_add_focus(modal, {modal_root = true})
	select(&f, 5, 0)
	// the focus system drops the focus only at the next frame
	testing.expect(t, passes(&f, sdl.K_C, CTRL))
	testing.expect_value(t, yg.ui_clipboard(ui), "")
	yg.ui_release_widget(ui, modal)
	focus(&f)

	// the procs used by menus
	select(&f, 11, 6)
	testing.expect_value(t, yg.text_edit_selected_text(f.edit), "world")
	testing.expect(t, !yg.text_edit_apply_clipboard(f.edit, .Copy))
	testing.expect_value(t, yg.ui_clipboard(ui), "world")
	testing.expect(t, yg.text_edit_apply_clipboard(f.edit, .Cut))
	testing.expect_value(t, yg.text_edit_cut_selection(f.edit), "")
	testing.expect(t, yg.text_edit_apply_clipboard(f.edit, .Paste))
	testing.expect(t, !yg.text_edit_apply_clipboard(f.edit, .None))
	testing.expect(t, !yg.text_edit_apply_clipboard(nil, .Paste))
	yg.text_edit_paste(f.edit, "D\r\nlang")
	shown(t, &f, "hello worldD lang", 17, 17)
	testing.expect(t, te.scroll_x > 0)
	f.edit.input_disabled = true
	testing.expect(t, !yg.text_edit_apply_clipboard(f.edit, .Paste))
	testing.expect_value(t, yg.text_edit_selected_text(f.edit), "")
	f.edit.input_disabled = false

	// read only: selected and copied but never changed or committed
	blur(&f)
	f.edited = 0
	te.read_only = true
	focus(&f)
	key(&f, sdl.K_A, CTRL)
	key(&f, sdl.K_C, CTRL)
	testing.expect_value(t, yg.ui_clipboard(ui), "hello world")
	type_text(&f, "z")
	compose(&f, "ka")
	key(&f, sdl.K_BACKSPACE)
	key(&f, sdl.K_DELETE)
	key(&f, sdl.K_X, CTRL)
	yg.ui_set_clipboard(ui, "new")
	key(&f, sdl.K_V, CTRL)
	yg.text_edit_paste(f.edit, "new")
	testing.expect_value(t, yg.text_edit_display_text(te), "hello world")
	testing.expect_value(t, len(te.preedit), 0)
	key(&f, sdl.K_RETURN)
	blur(&f)
	testing.expect_value(t, f.edited, 0)
}

// Enter commits and then presses the default button of the dialog; Esc
// reverts the session and only the next one reaches further.
@(test)
test_text_edit_in_dialog :: proc(t: ^testing.T) {
	f: Fx
	if !fx_init(&f, t, "abc") {
		return
	}
	defer fx_destroy(&f)
	ui := &f.host
	yg.widget_add_focus(f.root, {modal_root = true, skip = true})
	ok_id := yg.event_register(&ui.events, "ok")
	ok := yg.widget_make(ui, f.root, {rect = {10, 80, 80, 28}})
	yg.widget_add_press_action(ok, {event = ok_id})
	press_state := yg.widget_add_press_state(ok)
	yg.widget_add_default_button(ok)
	focus(&f)

	type_text(&f, "q")
	key(&f, sdl.K_RETURN)
	testing.expect_value(t, f.edited, 1)
	testing.expect(t, press_state.by_key)
	testing.expect_value(t, len(f.others), 0)
	send(&f, yg.Key_Data{key = sdl.K_RETURN})
	testing.expect_value(t, len(f.others), 1)
	// no session: only the button
	key(&f, sdl.K_RETURN)
	send(&f, yg.Key_Data{key = sdl.K_RETURN})
	testing.expect_value(t, f.edited, 1)
	testing.expect_value(t, len(f.others), 2)

	type_text(&f, "q")
	testing.expect(t, !passes(&f, sdl.K_ESCAPE))
	testing.expect_value(t, yg.text_edit_display_text(f.edit.text_edit), "abc")
	testing.expect(t, passes(&f, sdl.K_ESCAPE))
}

@(test)
test_text_edit_paints :: proc(t: ^testing.T) {
	f: Fx
	if !fx_init(&f, t, "Hi") {
		return
	}
	defer fx_destroy(&f)
	te := f.edit.text_edit
	te.measure = {}
	te.style.caret = [4]f32{0, 1, 0, 1}
	te.style.selection_bg = [4]f32{0, 0, 1, 1}
	te.style.preedit_underline = [4]f32{1, 0, 0, 1}
	te.style.caret_width = 2
	focus(&f)
	compose(&f, "abc")
	key(&f, sdl.K_A, sdl.KMOD_LCTRL)
	te.caret_on = true
	yg.widget_update(f.edit, .Visuals)
	testing.expect(t, yg.pipeline_render_frame(&f.host))
	frame := grab_frame(context.temp_allocator)
	caret := colored(frame, {0, 255, 0})
	underline := colored(frame, {255, 0, 0})
	selection := colored(frame, {0, 0, 255})
	testing.expect(t, caret.count > 10 && caret.x0 > 27)
	testing.expect(t, underline.count > 10)
	testing.expect(t, selection.count > 10 && selection.x0 >= 27)
}

// The pixels of exactly `rgb` in a `grab_frame` buffer.
@(private = "file")
colored :: proc(frame: []u8, rgb: [3]int) -> Lit_Span {
	s := Lit_Span{0, max(int), -1}
	for y in 0 ..< TEST_HEIGHT {
		for x in 0 ..< TEST_WIDTH {
			if channel_at(frame, x, y, 0) == rgb.r &&
			   channel_at(frame, x, y, 1) == rgb.g &&
			   channel_at(frame, x, y, 2) == rgb.b {
				s.count += 1
				s.x0 = min(s.x0, x)
				s.x1 = max(s.x1, x)
			}
		}
	}
	return s
}

@(private = "file")
View_Fx :: struct {
	host:      yg.Ui,
	box, text: ^yg.Widget,
	now:       i64,
}

// A 100 x 40 scrolling box over 10 rows of 20, 10 logic units per byte.
@(private = "file")
view_init :: proc(f: ^View_Fx, t: ^testing.T, text: string) -> bool {
	yg.ui_init_headless(&f.host)
	if !gl_test_window_init(t, &f.host.window, "text_view") {
		yg.ui_destroy(&f.host)
		return false
	}
	f.now = 1_000_000_000
	yg.ui_set_clock(&f.host, {proc(data: rawptr) -> i64 {
			return (^i64)(data)^
		}, &f.now})
	root := yg.widget_make(&f.host, nil, {name = "root"})
	yg.ui_set_root(&f.host, root)
	f.box = yg.widget_make(
		&f.host,
		root,
		{rect = {0, 20, 100, 40}, size = yg.size_fixed(100, 40)},
	)
	f.box.handle_input = true
	yg.widget_add_scroll(f.box)
	column := yg.Flex_Container {
		direction = .Column,
	}
	content := yg.widget_make(
		&f.host,
		f.box,
		{size = yg.Size{width = {100, .Fixed}}, flex = column},
	)
	f.text = yg.widget_make(&f.host, content, {size = yg.Size{}})
	yg.widget_add_text_view(
		f.text,
		{
			text = text,
			press_target = f.box.handle,
			measure = {proc(data: rawptr, text: string) -> f32 {
					return 10 * f32(len(text))
				}, nil},
		},
	)
	yg.widget_add_focus(f.text)
	yg.ui_run_queued_events(&f.host)
	return true
}

@(private = "file")
view_destroy :: proc(f: ^View_Fx) {
	yg.window_destroy(&f.host.window)
	yg.ui_destroy(&f.host)
}

@(private = "file")
view_send :: proc(f: ^View_Fx, data: yg.Event_Data) {
	yg.ui_send_event(&f.host, {data = data})
	yg.ui_run_queued_events(&f.host)
}

@(private = "file")
view_press :: proc(f: ^View_Fx, x, y: f32, clicks: u8, down := true) {
	view_send(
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

@(private = "file")
view_drag :: proc(f: ^View_Fx, x, y: f32) {
	view_send(f, yg.Mouse_Motion_Data{x = x, y = y, state = {.LEFT}})
}

@(private = "file")
picked :: proc(
	t: ^testing.T,
	f: ^View_Fx,
	want: string,
	loc := #caller_location,
) {
	testing.expect_value(
		t,
		yg.text_view_selected_text(f.text.text_view),
		want,
		loc = loc,
	)
}

@(test)
test_text_view_mouse_and_keys :: proc(t: ^testing.T) {
	f: View_Fx
	if !view_init(&f, t, "ab cd\nef gh\nij\nk\nl\nm\nn\no\np\nq") {
		return
	}
	defer view_destroy(&f)
	sa := f.box.scroll
	testing.expect_value(t, f.text.rect.height, 200)
	testing.expect_value(t, sa.content_size.y, 200)

	view_press(&f, 10, 25, 1)
	view_drag(&f, 20, 45)
	picked(t, &f, "b cd\nef")
	view_drag(&f, 0, 25)
	picked(t, &f, "a")
	view_press(&f, 0, 25, 1, false)
	view_drag(&f, 50, 25)
	picked(t, &f, "a")
	view_press(&f, 35, 45, 2)
	picked(t, &f, "gh")
	view_drag(&f, 5, 45)
	picked(t, &f, "ef gh")
	view_press(&f, 5, 45, 1, false)
	view_press(&f, 10, 25, 3)
	picked(t, &f, "ab cd")
	view_press(&f, 10, 25, 1, false)

	// a drag below the box scrolls it by a timer
	view_press(&f, 0, 25, 1)
	view_drag(&f, 5, 80)
	testing.expect_value(t, sa.offset.y, 0)
	for _ in 0 ..< 3 {
		f.now += 30_000_000
		yg.ui_run_queued_events(&f.host)
	}
	testing.expect_value(t, sa.offset.y, 30)
	testing.expect_value(t, f.text.text_view.cursor, 18)
	view_press(&f, 5, 80, 1, false)
	f.now += 300_000_000
	yg.ui_run_queued_events(&f.host)
	testing.expect_value(t, sa.offset.y, 30)

	// the keys work while the text is focused
	key :: proc(
		f: ^View_Fx,
		code: sdl.Keycode,
		mod: sdl.Keymod = sdl.KMOD_NONE,
	) {
		view_send(f, yg.Key_Data{key = code, mod = mod, down = true})
	}
	yg.ui_clear_focus(&f.host)
	key(&f, sdl.K_DOWN)
	testing.expect_value(t, sa.offset.y, 30)
	yg.ui_focus_widget(&f.host, f.text)
	Step :: struct {
		code: sdl.Keycode,
		mod:  sdl.Keymod,
		y:    f32,
	}
	steps := []Step {
		{sdl.K_DOWN, {}, 50},
		{sdl.K_J, {}, 70},
		{sdl.K_UP, {}, 50},
		{sdl.K_K, {}, 30},
		{sdl.K_PAGEDOWN, {}, 50},
		{sdl.K_PAGEUP, {}, 30},
		{sdl.K_END, sdl.KMOD_LCTRL, 160},
		{sdl.K_HOME, sdl.KMOD_LCTRL, 0},
		{sdl.K_END, {}, 0},
		{sdl.K_DOWN, sdl.KMOD_LSHIFT, 0},
	}
	for s in steps {
		key(&f, s.code, s.mod)
		testing.expect_value(t, sa.offset.y, s.y)
	}
	key(&f, sdl.K_A, sdl.KMOD_LCTRL)
	key(&f, sdl.K_C, sdl.KMOD_LCTRL)
	testing.expect_value(t, yg.ui_clipboard(&f.host), f.text.text_view.text)
	// paints the selection of the scrolled text
	te := f.text.text_view
	te.selection_bg = [4]f32{0, 0, 1, 1}
	te.measure = {}
	yg.widget_update(f.text, .Content)
	key(&f, sdl.K_HOME, sdl.KMOD_LCTRL)
	yg.widget_update(f.text, .Visuals)
	testing.expect(t, yg.pipeline_render_frame(&f.host))
	frame := grab_frame(context.temp_allocator)
	blue := colored(frame, {0, 0, 255})
	testing.expect(t, blue.count > 100 && blue.x1 < 100)
	// clipped to the box
	for x in 0 ..< 100 {
		testing.expect(t, channel_at(frame, x, 10, 2) != 255)
		testing.expect(t, channel_at(frame, x, 70, 2) != 255)
	}
}
