// Graphemes, access keys and line breaking; no renderer needed.
package tests

import "core:slice"
import "core:testing"

import yg "../yoguilib"

@(test)
test_grapheme_boundaries :: proc(t: ^testing.T) {
	// "e" + combining acute (3 bytes), a flag (8 bytes), then ASCII
	s := "e\u0301\U0001F1E9\U0001F1EAb"
	testing.expect_value(t, len(s), 12)
	testing.expect_value(t, yg.grapheme_end(s, 0), 3)
	testing.expect_value(t, yg.grapheme_end(s, 3), 11)
	testing.expect_value(t, yg.grapheme_start_before(s, 12), 11)
	testing.expect_value(t, yg.grapheme_start_before(s, 11), 3)
	testing.expect_value(t, yg.grapheme_start_before(s, 3), 0)
	testing.expect_value(t, yg.grapheme_boundary(s, 7), 3)
	testing.expect_value(t, yg.grapheme_next_boundary(s, 7), 11)
	testing.expect_value(t, yg.grapheme_boundary(s, 99), 12)
	testing.expect_value(t, yg.grapheme_next_boundary(s, 3), 3)
	testing.expect_value(t, yg.grapheme_boundary("", 0), 0)
	// CR LF is one grapheme
	testing.expect_value(t, yg.grapheme_boundary("a\r\nb", 2), 1)
	testing.expect_value(t, yg.grapheme_start_before("a\r\nb", 3), 1)
}

@(test)
test_grapheme_malformed :: proc(t: ^testing.T) {
	broken := []string {
		"a\xFFb",
		"\x80\x80",
		"ab\xF0\x9F",
		"e\xCC",
		"\xFF\xFE",
	}
	for s in broken {
		for i := 0; i < len(s); {
			end := yg.grapheme_end(s, i)
			testing.expect(t, end > i && end <= len(s))
			testing.expect_value(
				t,
				yg.grapheme_start_before(s, end),
				i,
			)
			i = end
		}
	}
}

@(test)
test_single_line :: proc(t: ^testing.T) {
	for c in ([][2]string {
			{"Hello\r\nWorld", "Hello World"},
			{"Line1\nLine2\rLine3", "Line1 Line2 Line3"},
			{"SingleLine", "SingleLine"},
		}) {
		testing.expect_value(t, yg.text_single_line(c[0]), c[1])
	}
}

@(test)
test_wrap_ranges :: proc(t: ^testing.T) {
	mono := yg.Text_Measure {
		proc(data: rawptr, text: string) -> f32 {
			return f32(len(text)) * 10
		},
		nil,
	}
	expect :: proc(
		t: ^testing.T,
		got, want: []yg.Text_Range,
		loc := #caller_location,
	) {
		testing.expect(t, slice.equal(got, want), loc = loc)
	}
	// rows are ranges of the source: blanks inside a row are kept
	expect(
		t,
		yg.text_wrap_ranges("ab  cd ef", 60, mono),
		{{0, 6}, {7, 9}},
	)
	expect(
		t,
		yg.text_wrap_ranges("abcdefgh ij", 30, mono),
		{{0, 3}, {3, 6}, {6, 8}, {9, 11}},
	)
	expect(t, yg.text_wrap_ranges("", 30, mono), {{0, 0}})
	// indentation stays with the first word
	expect(
		t,
		yg.text_wrap_ranges("  hello world", 70, mono),
		{{0, 7}, {8, 13}},
	)
	expect(t, yg.text_wrap_ranges("    ", 10, mono), {{0, 4}})
}

@(test)
test_access_key_index :: proc(t: ^testing.T) {
	Case :: struct {
		text:  string,
		key:   u8,
		index: int,
	}
	for c in ([]Case {
			{"Copy", 'c', 0},
			{"Export button dumps", 'd', 14},
			{"Export", 'p', 2},
			{"Export", 'z', -1},
			{"", 'a', -1},
			{"Save (2)", '2', 6},
			{"Don't trim", 't', 6},
			{"\u00e9a a", 'a', 4},
			{"bad\xFF name", 'n', 5},
		}) {
		index, _ := yg.access_key_index(c.text, c.key)
		testing.expect_value(t, index, c.index)
	}
}

@(test)
test_access_key_place :: proc(t: ^testing.T) {
	place :: proc(
		texts: []string,
		caption: string,
		multiline: bool,
		key: u8,
	) -> yg.Access_Key_Place {
		lines := make(
			[]yg.Text_Line,
			len(texts),
			context.temp_allocator,
		)
		for text, i in texts {
			lines[i].text = text
		}
		return yg.access_key_place(lines, caption, multiline, key)
	}
	none :: proc(p: yg.Access_Key_Place) -> bool {
		return p.start == p.end
	}
	c := "Hidden dumps"
	testing.expect_value(
		t,
		place({c}, c, false, 'd'),
		yg.Access_Key_Place{0, 7, 8},
	)
	// cut off by the ellipsis: the other "d" is no hint
	testing.expect(t, none(place({"Hidd..."}, c, false, 'd')))
	testing.expect_value(
		t,
		place({"Hidd..."}, c, false, 'h'),
		yg.Access_Key_Place{0, 0, 1},
	)
	testing.expect(t, none(place({}, c, false, 'h')))
	testing.expect_value(
		t,
		place({"Hidden", "", "dumps"}, "Hidden\n\ndumps", true, 'd'),
		yg.Access_Key_Place{2, 0, 1},
	)
	testing.expect_value(
		t,
		place({"Hidden", "items"}, "Hidden\nitems", true, 'e'),
		yg.Access_Key_Place{0, 4, 5},
	)
}
