// Editing state, word ranges and caret positions of a text edit.
package tests

import "core:testing"
import "core:unicode/utf8"

import yg "../yoguilib"

// Graphemes of several code points.
@(private = "file")
ACCENT_E :: "e\u0301" // 3 bytes
@(private = "file")
FAMILY :: "\U0001F469\u200D\U0001F469\u200D\U0001F467" // 18, ZWJ
@(private = "file")
THUMB :: "\U0001F44D\U0001F3FD" // 8, skin tone
@(private = "file")
FLAG_DE :: "\U0001F1E9\U0001F1EA" // 8, two regional indicators
@(private = "file")
FLAG_FR :: "\U0001F1EB\U0001F1F7" // 8

@(private = "file")
reset :: proc(
	st: ^yg.Text_Edit_State,
	text: string,
	cursor := 0,
	anchor := 0,
) {
	st.buf.allocator = context.allocator
	yg.text_edit_state_reset(st, text, cursor, anchor)
}

@(private = "file")
expect_state :: proc(
	t: ^testing.T,
	st: ^yg.Text_Edit_State,
	text: string,
	cursor, anchor: int,
	loc := #caller_location,
) {
	testing.expect_value(t, string(st.buf[:]), text, loc = loc)
	testing.expect_value(t, st.cursor, cursor, loc = loc)
	testing.expect_value(t, st.anchor, anchor, loc = loc)
}

@(test)
test_text_edit_state_insert_and_delete :: proc(t: ^testing.T) {
	st: yg.Text_Edit_State
	defer yg.text_edit_state_destroy(&st)
	st.buf.allocator = context.allocator
	yg.text_edit_state_insert(&st, "hello")
	expect_state(t, &st, "hello", 5, 5)
	yg.text_edit_state_move_to(&st, 2, false)
	yg.text_edit_state_insert(&st, "XY")
	expect_state(t, &st, "heXYllo", 4, 4)
	yg.text_edit_state_move_to(&st, 1, false)
	yg.text_edit_state_move_to(&st, 4, true)
	yg.text_edit_state_insert(&st, "_")
	expect_state(t, &st, "h_llo", 2, 2)

	// line breaks become spaces
	reset(&st, "")
	yg.text_edit_state_insert(&st, "a\r\nb\nc\rd")
	expect_state(t, &st, "a b c d", 7, 7)

	reset(&st, "abc")
	yg.text_edit_state_delete_backward(&st)
	expect_state(t, &st, "abc", 0, 0)
	yg.text_edit_state_delete_forward(&st)
	expect_state(t, &st, "bc", 0, 0)
	yg.text_edit_state_move_end(&st, false)
	yg.text_edit_state_delete_forward(&st)
	expect_state(t, &st, "bc", 2, 2)
	yg.text_edit_state_delete_backward(&st)
	expect_state(t, &st, "b", 1, 1)

	// with a selection only it is removed
	reset(&st, "foo bar baz", 4, 7)
	yg.text_edit_state_delete_word_backward(&st)
	expect_state(t, &st, "foo  baz", 4, 4)
	reset(&st, "foo bar baz", 7, 4)
	yg.text_edit_state_delete_forward(&st)
	expect_state(t, &st, "foo  baz", 4, 4)
}

@(test)
test_text_edit_state_multibyte :: proc(t: ^testing.T) {
	// 1, 2, 3, 4 and 1 bytes
	S :: "aé€😀b"
	st: yg.Text_Edit_State
	defer yg.text_edit_state_destroy(&st)
	reset(&st, S)
	for want in ([]int{1, 3, 6, 10, 11, 11}) {
		yg.text_edit_state_move_right(&st, false)
		testing.expect_value(t, st.cursor, want)
	}
	for want in ([]int{10, 6, 3, 1, 0, 0}) {
		yg.text_edit_state_move_left(&st, false)
		testing.expect_value(t, st.cursor, want)
	}
	yg.text_edit_state_move_to(&st, 10, false)
	yg.text_edit_state_delete_backward(&st)
	expect_state(t, &st, "aé€b", 6, 6)
	yg.text_edit_state_move_to(&st, 1, false)
	yg.text_edit_state_delete_forward(&st)
	expect_state(t, &st, "a€b", 1, 1)

	reset(&st, S)
	yg.text_edit_state_move_to(&st, 8, false)
	testing.expect_value(t, st.cursor, 6)
	yg.text_edit_state_move_to(&st, 100, false)
	testing.expect_value(t, st.cursor, 11)
}

@(test)
test_text_edit_state_words :: proc(t: ^testing.T) {
	S :: "foo bar.baz  qux"
	st: yg.Text_Edit_State
	defer yg.text_edit_state_destroy(&st)
	reset(&st, S)
	for want in ([]int{3, 7, 8, 11, 16, 16, 16}) {
		yg.text_edit_state_move_word_right(&st, false)
		testing.expect_value(t, st.cursor, want)
	}
	for want in ([]int{13, 8, 7, 4, 0, 0, 0}) {
		yg.text_edit_state_move_word_left(&st, false)
		testing.expect_value(t, st.cursor, want)
	}

	reset(&st, S, len(S), len(S))
	yg.text_edit_state_delete_word_backward(&st)
	expect_state(t, &st, "foo bar.baz  ", 13, 13)
	yg.text_edit_state_delete_word_backward(&st)
	expect_state(t, &st, "foo bar.", 8, 8)
	yg.text_edit_state_delete_word_backward(&st)
	expect_state(t, &st, "foo bar", 7, 7)
	reset(&st, S)
	yg.text_edit_state_delete_word_forward(&st)
	expect_state(t, &st, " bar.baz  qux", 0, 0)
	yg.text_edit_state_delete_word_forward(&st)
	expect_state(t, &st, ".baz  qux", 0, 0)
	yg.text_edit_state_move_to(&st, 4, false)
	yg.text_edit_state_delete_word_forward(&st)
	expect_state(t, &st, ".baz", 4, 4)

	words := [][3]int {
		{5, 4, 7},
		{7, 7, 8},
		{12, 11, 13},
		{len(S), 13, 16},
		{1000, 13, 16},
	}
	for w in words {
		testing.expect_value(
			t,
			yg.text_word_range(S, w[0]),
			yg.Text_Range{w[1], w[2]},
		)
	}
	testing.expect_value(t, yg.text_word_range("", 3), yg.Text_Range{})
	reset(&st, "aé€", 50, 4)
	expect_state(t, &st, "aé€", 6, 3)
	reset(&st, "aé€", 2, 0)
	expect_state(t, &st, "aé€", 1, 0)
}

@(test)
test_text_edit_state_selection :: proc(t: ^testing.T) {
	st: yg.Text_Edit_State
	defer yg.text_edit_state_destroy(&st)
	reset(&st, "hello world", 2, 2)
	yg.text_edit_state_move_right(&st, true)
	yg.text_edit_state_move_right(&st, true)
	expect_state(t, &st, "hello world", 4, 2)
	yg.text_edit_state_move_left(&st, false)
	expect_state(t, &st, "hello world", 2, 2)
	yg.text_edit_state_move_word_right(&st, true)
	expect_state(t, &st, "hello world", 5, 2)
	yg.text_edit_state_move_right(&st, false)
	expect_state(t, &st, "hello world", 5, 5)
	yg.text_edit_state_move_left(&st, true)
	yg.text_edit_state_move_left(&st, true)
	expect_state(t, &st, "hello world", 3, 5)
	yg.text_edit_state_move_right(&st, false)
	expect_state(t, &st, "hello world", 5, 5)
	yg.text_edit_state_move_home(&st, true)
	expect_state(t, &st, "hello world", 0, 5)
	yg.text_edit_state_move_end(&st, true)
	expect_state(t, &st, "hello world", 11, 5)
	yg.text_edit_state_move_home(&st, false)
	expect_state(t, &st, "hello world", 0, 0)
	yg.text_edit_state_select_all(&st)
	expect_state(t, &st, "hello world", 11, 0)
}

@(test)
test_text_edit_state_graphemes :: proc(t: ^testing.T) {
	S :: "a" + ACCENT_E + FAMILY + THUMB + FLAG_DE + FLAG_FR + "b"
	bounds := []int{0, 1, 4, 22, 30, 38, 46, 47}
	st: yg.Text_Edit_State
	defer yg.text_edit_state_destroy(&st)
	reset(&st, S)
	for b in bounds[1:] {
		yg.text_edit_state_move_right(&st, false)
		testing.expect_value(t, st.cursor, b)
	}
	#reverse for b in bounds[:len(bounds) - 1] {
		yg.text_edit_state_move_left(&st, false)
		testing.expect_value(t, st.cursor, b)
	}
	expected := 0
	for i in 0 ..= len(S) {
		if expected + 1 < len(bounds) && bounds[expected + 1] == i {
			expected += 1
		}
		yg.text_edit_state_move_to(&st, i, false)
		testing.expect_value(t, st.cursor, bounds[expected])
	}

	reset(&st, "a" + FAMILY + FLAG_DE + FLAG_FR, 100, 100)
	yg.text_edit_state_delete_backward(&st)
	testing.expect_value(t, string(st.buf[:]), "a" + FAMILY + FLAG_DE)
	yg.text_edit_state_delete_backward(&st)
	testing.expect_value(t, string(st.buf[:]), "a" + FAMILY)
	yg.text_edit_state_delete_backward(&st)
	expect_state(t, &st, "a", 1, 1)
	reset(&st, ACCENT_E + THUMB + "b")
	yg.text_edit_state_delete_forward(&st)
	expect_state(t, &st, THUMB + "b", 0, 0)
	yg.text_edit_state_delete_forward(&st)
	expect_state(t, &st, "b", 0, 0)

	// the cursor stays on a boundary when an edit joins its neighbours
	first, second := FLAG_DE[:4], FLAG_DE[4:]
	reset(&st, second)
	yg.text_edit_state_insert(&st, first)
	expect_state(t, &st, FLAG_DE, 8, 8)
	joined := [9]u8{}
	copy(joined[:4], first)
	joined[4] = 'x'
	copy(joined[5:], second)
	reset(&st, string(joined[:]), 5, 5)
	yg.text_edit_state_delete_backward(&st)
	expect_state(t, &st, FLAG_DE, 8, 8)
	reset(&st, "e", 1, 1)
	yg.text_edit_state_insert(&st, "\u0301")
	testing.expect_value(t, st.cursor, 3)
	yg.text_edit_state_move_left(&st, false)
	testing.expect_value(t, st.cursor, 0)

	// a combining mark does not end a word
	reset(&st, "caf" + ACCENT_E + "s ok")
	yg.text_edit_state_move_word_right(&st, false)
	testing.expect_value(t, st.cursor, 7)
	yg.text_edit_state_move_word_left(&st, false)
	testing.expect_value(t, st.cursor, 0)
	yg.text_edit_state_select_word(&st, 4)
	expect_state(t, &st, "caf" + ACCENT_E + "s ok", 7, 0)
	yg.text_edit_state_delete_word_forward(&st)
	expect_state(t, &st, " ok", 0, 0)
}

@(test)
test_text_edit_state_malformed :: proc(t: ^testing.T) {
	// a lone continuation run, a cut off sequence and a stray lead byte
	S :: "a\x80\x80b\xe2\x82 \xff"
	st: yg.Text_Edit_State
	defer yg.text_edit_state_destroy(&st)
	reset(&st, S)
	steps := 0
	for st.cursor < len(S) {
		before := st.cursor
		yg.text_edit_state_move_right(&st, false)
		testing.expect(t, st.cursor > before)
		steps += 1
	}
	testing.expect(t, steps >= 5)
	for st.cursor > 0 {
		before := st.cursor
		yg.text_edit_state_move_left(&st, false)
		testing.expect(t, st.cursor < before)
		steps -= 1
	}
	testing.expect_value(t, steps, 0)
	for i in 0 ..= len(S) {
		yg.text_edit_state_select_word(&st, i)
		yg.text_edit_state_move_word_right(&st, false)
		yg.text_edit_state_move_word_left(&st, false)
	}
	for len(st.buf) > 0 {
		yg.text_edit_state_move_end(&st, false)
		yg.text_edit_state_delete_backward(&st)
	}
}

@(private = "file")
rune_width :: proc(data: rawptr, text: string) -> f32 {
	return 10 * f32(utf8.rune_count_in_string(text))
}

@(private = "file")
byte_width :: proc(data: rawptr, text: string) -> f32 {
	return f32(len(text))
}

@(test)
test_text_edit_caret_offsets :: proc(t: ^testing.T) {
	S :: "aé€😀b"
	co: yg.Caret_Offsets
	defer yg.caret_offsets_destroy(&co)
	testing.expect_value(t, yg.caret_offsets_width(&co), 0)
	testing.expect_value(t, yg.caret_offsets_index(&co, 5), 0)
	yg.caret_offsets_rebuild(&co, S, {rune_width, nil})
	testing.expect_value(t, yg.caret_offsets_width(&co), 50)
	stops := [][2]int {
		{0, 0},
		{1, 10},
		{3, 20},
		{6, 30},
		{10, 40},
		{11, 50},
		{8, 30},
		{99, 50},
	}
	for c in stops {
		testing.expect_value(t, yg.caret_offsets_x(&co, c[0]), f32(c[1]))
	}
	Hit :: struct {
		x:     f32,
		index: int,
	}
	hits := []Hit {
		{-20, 0},
		{4.9, 0},
		{5, 1},
		{14, 1},
		{16, 3},
		{30, 6},
		{44, 10},
		{46, 11},
		{500, 11},
	}
	for h in hits {
		testing.expect_value(t, yg.caret_offsets_index(&co, h.x), h.index)
	}
	yg.caret_offsets_rebuild(&co, "", {rune_width, nil})
	testing.expect_value(t, yg.caret_offsets_width(&co), 0)
	testing.expect_value(t, yg.caret_offsets_index(&co, 30), 0)
	testing.expect_value(t, yg.caret_offsets_x(&co, 3), 0)

	// stops only between graphemes
	yg.caret_offsets_rebuild(&co, "a" + FAMILY + "b", {byte_width, nil})
	testing.expect_value(t, yg.caret_offsets_index(&co, 9), 1)
	testing.expect_value(t, yg.caret_offsets_index(&co, 11), 19)
	testing.expect_value(t, yg.caret_offsets_x(&co, 8), 1)
	testing.expect_value(t, yg.caret_offsets_x(&co, 19), 19)
}
