package yoguilib

// Editing state of a single line text field, and a cache of its caret
// positions.
//
// `core:text/edit` is not used: its word moves step by code points and word
// selection prefers a word to the run at the index, it does not keep the
// caret on a grapheme boundary when an edit joins two graphemes, nor accept
// malformed UTF-8.

import "core:unicode"
import "core:unicode/utf8"

// `cursor` and `anchor` are byte offsets on grapheme boundaries, equal when
// nothing is selected. Change them through the procs, which keep that. Set
// `buf.allocator` before the first change of a zeroed state.
Text_Edit_State :: struct {
	buf:      [dynamic]u8,
	cursor:   int,
	anchor:   int,
	// Counts the changes of the text.
	revision: u64,
}

text_edit_state_destroy :: proc(st: ^Text_Edit_State) {
	delete(st.buf)
	st^ = {}
}

// Borrowed until the next change.
text_edit_state_text :: proc(st: ^Text_Edit_State) -> string {
	return string(st.buf[:])
}

// The selected range, `start <= end`.
text_edit_state_selection :: proc(st: ^Text_Edit_State) -> (start, end: int) {
	return min(st.cursor, st.anchor), max(st.cursor, st.anchor)
}

text_edit_state_has_selection :: proc(st: ^Text_Edit_State) -> bool {
	return st.cursor != st.anchor
}

// Replaces the text, which may not be part of the old one. `cursor` and
// `anchor` are clamped and snapped back to a grapheme boundary.
text_edit_state_reset :: proc(
	st: ^Text_Edit_State,
	text: string,
	cursor, anchor: int,
	loc := #caller_location,
) {
	if text != string(st.buf[:]) {
		clear(&st.buf)
		append_string(&st.buf, text, loc = loc)
		st.revision += 1
	}
	st.cursor = grapheme_boundary(text, cursor)
	st.anchor = grapheme_boundary(text, anchor)
}

// Replaces the selection with `s`, which may not be part of the text, and
// puts the cursor after it. Line breaks become spaces.
text_edit_state_insert :: proc(
	st: ^Text_Edit_State,
	s: string,
	loc := #caller_location,
) {
	start, end := text_edit_state_selection(st)
	remove_range(&st.buf, start, end)
	line := text_single_line(s)
	inject_at(&st.buf, start, line, loc)
	st.revision += 1
	at := grapheme_next_boundary(string(st.buf[:]), start + len(line))
	st.cursor, st.anchor = at, at
}

@(private = "file")
remove_text :: proc(st: ^Text_Edit_State, start, end: int) {
	if start < end {
		remove_range(&st.buf, start, end)
		st.revision += 1
	}
	// the joined parts can form one grapheme, e.g. two flag halves
	at := grapheme_next_boundary(string(st.buf[:]), start)
	st.cursor, st.anchor = at, at
}

// True if there was a selection to delete.
@(private = "file")
remove_selection :: proc(st: ^Text_Edit_State) -> bool {
	if st.cursor == st.anchor {
		return false
	}
	remove_text(st, text_edit_state_selection(st))
	return true
}

// Deletes the selection, or the grapheme before the cursor.
text_edit_state_delete_backward :: proc(st: ^Text_Edit_State) {
	if !remove_selection(st) && st.cursor > 0 {
		start := grapheme_start_before(string(st.buf[:]), st.cursor)
		remove_text(st, start, st.cursor)
	}
}

// Deletes the selection, or the grapheme after the cursor.
text_edit_state_delete_forward :: proc(st: ^Text_Edit_State) {
	if !remove_selection(st) && st.cursor < len(st.buf) {
		end := grapheme_end(string(st.buf[:]), st.cursor)
		remove_text(st, st.cursor, end)
	}
}

text_edit_state_delete_word_backward :: proc(st: ^Text_Edit_State) {
	if !remove_selection(st) {
		start := word_left(string(st.buf[:]), st.cursor)
		remove_text(st, start, st.cursor)
	}
}

text_edit_state_delete_word_forward :: proc(st: ^Text_Edit_State) {
	if !remove_selection(st) {
		end := word_right(string(st.buf[:]), st.cursor)
		remove_text(st, st.cursor, end)
	}
}

@(private = "file")
place_cursor :: proc(st: ^Text_Edit_State, target: int, extend: bool) {
	st.cursor = target
	if !extend {
		st.anchor = target
	}
}

// One grapheme left; without `extend` a selection collapses to its start.
text_edit_state_move_left :: proc(st: ^Text_Edit_State, extend: bool) {
	if !extend && st.cursor != st.anchor {
		place_cursor(st, min(st.cursor, st.anchor), false)
		return
	}
	target := 0
	if st.cursor > 0 {
		target = grapheme_start_before(string(st.buf[:]), st.cursor)
	}
	place_cursor(st, target, extend)
}

// One grapheme right; without `extend` a selection collapses to its end.
text_edit_state_move_right :: proc(st: ^Text_Edit_State, extend: bool) {
	if !extend && st.cursor != st.anchor {
		place_cursor(st, max(st.cursor, st.anchor), false)
		return
	}
	target := len(st.buf)
	if st.cursor < target {
		target = grapheme_end(string(st.buf[:]), st.cursor)
	}
	place_cursor(st, target, extend)
}

// To the previous word start: over blanks, then one run of a class.
text_edit_state_move_word_left :: proc(st: ^Text_Edit_State, extend: bool) {
	place_cursor(st, word_left(string(st.buf[:]), st.cursor), extend)
}

// To the next word end: over blanks, then one run of a class.
text_edit_state_move_word_right :: proc(st: ^Text_Edit_State, extend: bool) {
	place_cursor(st, word_right(string(st.buf[:]), st.cursor), extend)
}

text_edit_state_move_home :: proc(st: ^Text_Edit_State, extend: bool) {
	place_cursor(st, 0, extend)
}

text_edit_state_move_end :: proc(st: ^Text_Edit_State, extend: bool) {
	place_cursor(st, len(st.buf), extend)
}

text_edit_state_move_to :: proc(
	st: ^Text_Edit_State,
	index: int,
	extend: bool,
) {
	place_cursor(st, grapheme_boundary(string(st.buf[:]), index), extend)
}

// The cursor goes to the end.
text_edit_state_select_all :: proc(st: ^Text_Edit_State) {
	st.anchor, st.cursor = 0, len(st.buf)
}

// Selects the `text_word_range` at `index`, the cursor at its end.
text_edit_state_select_word :: proc(st: ^Text_Edit_State, index: int) {
	r := text_word_range(string(st.buf[:]), index)
	st.anchor, st.cursor = r.start, r.end
}

// The run of word characters, blanks or punctuation around `index`; at the
// end of the text the run before it.
text_word_range :: proc(text: string, index: int) -> Text_Range {
	i := grapheme_boundary(text, index)
	if len(text) == 0 {
		return {}
	}
	class := class_at(text, i) if i < len(text) else class_before(text, i)
	start := i
	for start > 0 && class_before(text, start) == class {
		start = grapheme_start_before(text, start)
	}
	end := i
	for end < len(text) && class_at(text, end) == class {
		end = grapheme_end(text, end)
	}
	return {start, end}
}

@(private = "file")
Char_Class :: enum u8 {
	Space,
	Word,
	Punctuation,
}

// Of the grapheme at `index`, by its first code point.
@(private = "file")
class_at :: proc(text: string, index: int) -> Char_Class {
	c, _ := utf8.decode_rune_in_string(text[index:])
	if unicode.is_space(c) {
		return .Space
	}
	if c == '_' || unicode.is_letter(c) || unicode.is_number(c) {
		return .Word
	}
	return .Punctuation
}

@(private = "file")
class_before :: proc(text: string, index: int) -> Char_Class {
	return class_at(text, grapheme_start_before(text, index))
}

@(private = "file")
word_left :: proc(text: string, index: int) -> int {
	i := index
	for i > 0 && class_before(text, i) == .Space {
		i = grapheme_start_before(text, i)
	}
	if i == 0 {
		return 0
	}
	class := class_before(text, i)
	for i > 0 && class_before(text, i) == class {
		i = grapheme_start_before(text, i)
	}
	return i
}

@(private = "file")
word_right :: proc(text: string, index: int) -> int {
	i := index
	for i < len(text) && class_at(text, i) == .Space {
		i = grapheme_end(text, i)
	}
	if i >= len(text) {
		return len(text)
	}
	class := class_at(text, i)
	for i < len(text) && class_at(text, i) == class {
		i = grapheme_end(text, i)
	}
	return i
}

Caret_Stop :: struct {
	index: int,
	x:     f32,
}

// The x position of every grapheme boundary of a text, so that drawing the
// caret and hit tests measure nothing.
Caret_Offsets :: struct {
	stops: [dynamic]Caret_Stop,
}

caret_offsets_destroy :: proc(c: ^Caret_Offsets) {
	delete(c.stops)
	c^ = {}
}

// Measures every prefix of `text` ending at a boundary.
caret_offsets_rebuild :: proc(
	c: ^Caret_Offsets,
	text: string,
	measure: Text_Measure,
	loc := #caller_location,
) {
	clear(&c.stops)
	append(&c.stops, Caret_Stop{}, loc)
	for i := 0; i < len(text); {
		i = grapheme_end(text, i)
		x := measure.procedure(measure.data, text[:i])
		append(&c.stops, Caret_Stop{i, x}, loc)
	}
}

// Of the boundary at `index`, or before it; 0 before the first rebuild.
caret_offsets_x :: proc(c: ^Caret_Offsets, index: int) -> f32 {
	lo, hi := 0, len(c.stops)
	if hi == 0 {
		return 0
	}
	for hi - lo > 1 {
		mid := (lo + hi) / 2
		if c.stops[mid].index <= index {
			lo = mid
		} else {
			hi = mid
		}
	}
	return c.stops[lo].x
}

// The boundary nearest to `x`; at the middle the right one.
caret_offsets_index :: proc(c: ^Caret_Offsets, x: f32) -> int {
	n := len(c.stops)
	lo, hi := 0, n
	for lo < hi {
		mid := (lo + hi) / 2
		if c.stops[mid].x < x {
			lo = mid + 1
		} else {
			hi = mid
		}
	}
	if n == 0 {
		return 0
	}
	if lo == 0 {
		return c.stops[0].index
	}
	if lo == n {
		return c.stops[n - 1].index
	}
	left, right := c.stops[lo - 1], c.stops[lo]
	return left.index if x < (left.x + right.x) * 0.5 else right.index
}

caret_offsets_width :: proc(c: ^Caret_Offsets) -> f32 {
	return c.stops[len(c.stops) - 1].x if len(c.stops) > 0 else 0
}
