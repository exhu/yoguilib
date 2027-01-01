// Text view rows and selection, and both text widgets without a window: keys
// and the in-process clipboard.
package tests

import "core:testing"
import sdl "vendor:sdl3"

import yg "../yoguilib"
import "../yoguilib/render"

// 10 logic units per byte.
@(private = "file")
byte_measure :: proc(data: rawptr, text: string) -> f32 {
	return 10 * f32(len(text))
}

@(private = "file")
make_view :: proc(ui: ^yg.Ui, text: string) -> ^yg.Widget {
	w := yg.widget_make(ui, nil, {})
	yg.widget_add_text_view(w, {text = text, measure = {byte_measure, nil}})
	return w
}

@(private = "file")
expect_rows :: proc(
	t: ^testing.T,
	w: ^yg.Widget,
	width: f32,
	want: []yg.Text_Range,
	loc := #caller_location,
) {
	rows := yg.text_view_rows(w.text_view, nil, width)
	testing.expectf(
		t,
		len(rows) == len(want),
		"rows %v, not %v",
		rows,
		want,
		loc = loc,
	)
	for row, i in rows[:min(len(rows), len(want))] {
		testing.expect_value(t, row, want[i], loc = loc)
	}
}

@(test)
test_text_view_rows_and_append :: proc(t: ^testing.T) {
	ui: yg.Ui
	yg.ui_init_headless(&ui)
	defer yg.ui_destroy(&ui)
	w := make_view(&ui, "ab cd\nef\n")
	v := w.text_view
	expect_rows(t, w, 30, {{0, 2}, {3, 5}, {6, 8}})

	// appending keeps the selection and the rows before the last line
	testing.expect(t, yg.text_view_select(v, 1, 7))
	testing.expect_value(t, yg.text_view_selected_text(v), "b cd\ne")
	testing.expect(t, yg.widget_set_view_text(w, "ab cd\nef\ngh"))
	testing.expect_value(t, yg.text_view_selected_text(v), "b cd\ne")
	expect_rows(t, w, 30, {{0, 2}, {3, 5}, {6, 8}, {9, 11}})

	// other text clears it
	testing.expect(t, yg.widget_set_view_text(w, "other"))
	testing.expect(t, !yg.text_view_has_selection(v))
	testing.expect(t, !yg.widget_set_view_text(w, "other"))
	testing.expect(t, yg.widget_set_view_text(w, ""))
	expect_rows(t, w, 30, {})

	// an append after "\r\n" adds no empty row
	yg.widget_set_view_text(w, "a\r\n")
	expect_rows(t, w, 30, {{0, 1}})
	yg.widget_set_view_text(w, "a\r\nb")
	expect_rows(t, w, 30, {{0, 1}, {3, 4}})
	yg.widget_set_view_text(w, "a\r")
	expect_rows(t, w, 30, {{0, 1}})
	yg.widget_set_view_text(w, "a\r\nc")
	expect_rows(t, w, 30, {{0, 1}, {3, 4}})
}

@(test)
test_text_view_wrap_and_hits :: proc(t: ^testing.T) {
	ui: yg.Ui
	yg.ui_init_headless(&ui)
	defer yg.ui_destroy(&ui)
	w := make_view(&ui, "ab cd\n\nef gh")
	v := w.text_view
	testing.expect_value(t, len(yg.text_view_rows(v, nil, 20)), 5)
	v.no_wrap = true
	expect_rows(t, w, 20, {{0, 5}, {6, 6}, {7, 12}})
	v.no_wrap = false
	testing.expect_value(t, len(yg.text_view_rows(v, nil, 20)), 5)

	yg.widget_set_view_text(w, "one two\nthree")
	at :: proc(v: ^yg.Text_View, x, y: f32) -> int {
		return yg.text_view_index_at(v, nil, render.Point{x, y}, 200)
	}
	testing.expect_value(t, at(v, 11, 5), 1)
	testing.expect_value(t, at(v, 500, 5), 7)
	testing.expect_value(t, at(v, 0, 25), 8)
	testing.expect_value(t, at(v, 0, -1), 0)
	testing.expect_value(t, at(v, 0, 99), 13)
	testing.expect_value(t, yg.text_view_word_range(v, 5), yg.Text_Range{4, 7})
	testing.expect_value(
		t,
		yg.text_view_word_range(v, 10),
		yg.Text_Range{8, 13},
	)
	testing.expect_value(t, yg.text_view_line_range(v, 2), yg.Text_Range{0, 7})
}

@(private = "file")
key :: proc(ui: ^yg.Ui, code: sdl.Keycode, mod: sdl.Keymod = sdl.KMOD_NONE) {
	yg.ui_send_event(
		ui,
		{data = yg.Key_Data{key = code, mod = mod, down = true}},
	)
	yg.ui_run_queued_events(ui)
}

@(test)
test_text_widgets_headless_clipboard :: proc(t: ^testing.T) {
	ui: yg.Ui
	yg.ui_init_headless(&ui)
	defer yg.ui_destroy(&ui)
	view := make_view(&ui, "ab cd")
	yg.widget_add_focus(view)
	model := yg.Text_Edit_Model {
		text = "hello",
	}
	edit := yg.widget_make(&ui, nil, {})
	yg.widget_add_text_edit(edit, {model = yg.model_handle(&model)})
	testing.expect_value(t, yg.ui_clipboard(&ui), "")

	yg.ui_focus_widget(&ui, view)
	// without a selection the copy passes
	key(&ui, sdl.K_C, sdl.KMOD_LCTRL)
	testing.expect_value(t, yg.ui_clipboard(&ui), "")
	key(&ui, sdl.K_A, sdl.KMOD_LCTRL)
	key(&ui, sdl.K_INSERT, sdl.KMOD_RCTRL)
	testing.expect_value(t, yg.ui_clipboard(&ui), "ab cd")

	yg.ui_focus_widget(&ui, edit)
	key(&ui, sdl.K_V, sdl.KMOD_LCTRL)
	te := edit.text_edit
	testing.expect_value(t, yg.text_edit_display_text(te), "ab cdhello")
	key(&ui, sdl.K_A, sdl.KMOD_LCTRL)
	key(&ui, sdl.K_X, sdl.KMOD_LCTRL)
	testing.expect_value(t, yg.text_edit_display_text(te), "")
	testing.expect_value(t, yg.ui_clipboard(&ui), "ab cdhello")
	yg.ui_set_clipboard(&ui, yg.ui_clipboard(&ui))
	testing.expect_value(t, yg.ui_clipboard(&ui), "ab cdhello")
}
