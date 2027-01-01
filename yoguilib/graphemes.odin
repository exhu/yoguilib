package yoguilib

// Grapheme boundaries in UTF-8 text. A grapheme is what a reader sees as one
// character; it can have several code points. Malformed UTF-8 (possible in
// file names) is accepted: each broken sequence counts as one grapheme.

import "core:unicode/utf8"

// End of the grapheme which starts at `index`, a boundary before the end.
grapheme_end :: proc(text: string, index: int) -> int {
	next := index + 1
	if text[index] < 0x80 &&
	   text[index] != '\r' &&
	   (next == len(text) || text[next] < 0x80) {
		return next // plain ASCII, the common case
	}
	// the valid UTF-8 from `index` on
	valid := index
	for valid < len(text) {
		c, n := utf8.decode_rune_in_string(text[valid:])
		if c == utf8.RUNE_ERROR && n == 1 {
			break
		}
		valid += n
	}
	if valid == index {
		end := next
		for end < len(text) && text[end] & 0xC0 == 0x80 {
			end += 1
		}
		return end
	}
	it := utf8.decode_grapheme_iterator_make(text[index:valid])
	first, _, _ := utf8.decode_grapheme_iterate(&it)
	return index + max(len(first), 1)
}

// Start of the grapheme containing the byte before `index`
// (`0 < index <= len(text)`). Graphemes can only be found going forward, so
// this scans from the closest earlier place which is always a boundary:
// between two ASCII characters.
grapheme_start_before :: proc(text: string, index: int) -> int {
	start := index - 1
	for start > 0 &&
	    (text[start] >= 0x80 ||
			    text[start - 1] >= 0x80 ||
			    text[start] == '\n') {
		start -= 1
	}
	for {
		end := grapheme_end(text, start)
		if end >= index {
			return start
		}
		start = end
	}
}

// Clamps `index` to `text` and snaps it back to a grapheme boundary.
grapheme_boundary :: proc(text: string, index: int) -> int {
	if index >= len(text) {
		return len(text)
	}
	return grapheme_start_before(text, max(index, 0) + 1)
}

// Clamps `index` to `text` and moves it on to a grapheme boundary unless it
// is on one already.
grapheme_next_boundary :: proc(text: string, index: int) -> int {
	start := grapheme_boundary(text, index)
	return start if start >= index else grapheme_end(text, start)
}
