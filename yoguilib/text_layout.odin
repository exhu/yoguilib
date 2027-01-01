package yoguilib

// Wrapping, ellipsis and alignment of label text, and its caches.

import "core:hash"
import "core:strings"
import "core:unicode"
import "core:unicode/utf8"

import "render"

Text_Alignment :: enum u8 {
	Left,
	Center,
	Right,
}

// One laid out line.
Text_Line :: struct {
	text:     string,
	width:    f32,
	x_offset: f32,
}

Text_Layout_Params :: struct {
	caption:     string,
	multiline:   bool,
	no_ellipsis: bool,
	alignment:   Text_Alignment,
	// 0 is unconstrained.
	available:   render.Point,
}

// Byte range `[start, end)` of one wrapped row in its source text.
Text_Range :: struct {
	start, end: int,
}

// The width of a piece of text.
Text_Measure :: struct {
	procedure: proc(data: rawptr, text: string) -> f32,
	data:      rawptr,
}

// Place of an access key in laid out text: bytes `[start, end)` of a line.
// There is none when `start == end`.
Access_Key_Place :: struct {
	line, start, end: int,
}

@(private = "file")
Font_Measure :: struct {
	r:    ^render.Renderer,
	font: ^render.Font,
}

@(private = "file")
font_measure_proc :: proc(data: rawptr, text: string) -> f32 {
	m := (^Font_Measure)(data)
	return render.renderer_measure_text(m.r, text, m.font).x
}

// Newlines as spaces, in the temporary allocator if there is any.
text_single_line :: proc(text: string) -> string {
	if strings.index_any(text, "\r\n") < 0 {
		return text
	}
	b := strings.builder_make(context.temp_allocator)
	for i := 0; i < len(text); i += 1 {
		switch text[i] {
		case '\r':
			if i + 1 < len(text) && text[i + 1] == '\n' {
				i += 1
			}
			strings.write_byte(&b, ' ')
		case '\n':
			strings.write_byte(&b, ' ')
		case:
			strings.write_byte(&b, text[i])
		}
	}
	return strings.to_string(b)
}

// Lines as split at line breaks; a final break adds no empty line.
@(private = "file")
split_paragraphs :: proc(text: string) -> [dynamic]string {
	out := make([dynamic]string, context.temp_allocator)
	start, i := 0, 0
	for i < len(text) {
		c, n := utf8.decode_rune_in_string(text[i:])
		switch c {
		case '\r', '\n', '\v', '\f', '\u0085', '\u2028', '\u2029':
			append(&out, text[start:i])
			if c == '\r' && i + 1 < len(text) && text[i + 1] == '\n' {
				n += 1
			}
			start = i + n
		}
		i += n
	}
	if start < len(text) {
		append(&out, text[start:])
	}
	if len(out) == 0 {
		append(&out, "")
	}
	return out
}

// End of the longest prefix of `text` for which `fits` is true, found by
// bisection, or 0. Only whole graphemes are tried.
@(private = "file")
longest_fit :: proc(
	text: string,
	data: rawptr,
	fits: proc(data: rawptr, text: string, end: int) -> bool,
) -> int {
	low, high := 0, len(text) // always grapheme boundaries
	for low < high {
		mid := grapheme_boundary(text, low + (high - low + 1) / 2)
		if mid == low {
			mid = grapheme_end(text, low)
		}
		if fits(data, text, mid) {
			low = mid
		} else {
			high = grapheme_boundary(text, mid - 1)
		}
	}
	return low
}

// Wraps the single line `line` to `width`: rows break at blanks (left out of
// both rows) or, in too long words, between graphemes. Indentation stays with
// the first word. At least one range, in the temporary allocator.
text_wrap_ranges :: proc(
	line: string,
	width: f32,
	measure: Text_Measure,
) -> []Text_Range {
	rows := make([dynamic]Text_Range, context.temp_allocator)
	whole := Text_Range{0, len(line)}
	if !(width > 0) ||
	   len(line) == 0 ||
	   measure.procedure(measure.data, line) <= width {
		append(&rows, whole)
		return rows[:]
	}

	// blank separated words; the first starts at 0
	words := make([dynamic]Text_Range, context.temp_allocator)
	start := 0
	in_word := false
	for i in 0 ..< len(line) {
		blank := line[i] == ' ' || line[i] == '\t'
		if blank && in_word {
			append(&words, Text_Range{start, i})
			in_word = false
		} else if !blank && !in_word {
			start = 0 if len(words) == 0 else i
			in_word = true
		}
	}
	if in_word {
		append(&words, Text_Range{start, len(line)})
	}
	if len(words) == 0 {
		append(&rows, whole)
		return rows[:]
	}

	Fit :: struct {
		measure: Text_Measure,
		width:   f32,
	}
	fit := Fit{measure, width}
	fits :: proc(data: rawptr, text: string, end: int) -> bool {
		f := (^Fit)(data)
		return f.measure.procedure(f.measure.data, text[:end]) <= f.width
	}

	current: Text_Range
	for word, n in words {
		if n > 0 &&
		   measure.procedure(measure.data, line[current.start:word.end]) <=
			   width {
			current.end = word.end
			continue
		}
		if n > 0 {
			append(&rows, current)
		}
		current = word
		for measure.procedure(
			    measure.data,
			    line[current.start:current.end],
		    ) >
		    width {
			rest := line[current.start:current.end]
			cut := longest_fit(rest, &fit, fits)
			if cut == 0 {
				cut = grapheme_end(rest, 0)
			}
			if cut == len(rest) {
				break
			}
			append(&rows, Text_Range{current.start, current.start + cut})
			current.start += cut
		}
	}
	append(&rows, current)
	return rows[:]
}

// `text` ending with "...", ".." or "." so that it fits `width`; unchanged if
// it fits as it is, unless `force`. May use the temporary allocator.
text_truncate :: proc(
	r: ^render.Renderer,
	font: ^render.Font,
	text: string,
	width: f32,
	force := false,
) -> string {
	if !(width > 0) || len(text) == 0 {
		return ""
	}
	if r == nil || font == nil {
		return text
	}
	m := Font_Measure{r, font}
	if !force && font_measure_proc(&m, text) <= width {
		return text
	}
	if font_measure_proc(&m, "...") > width {
		if font_measure_proc(&m, "..") <= width {
			return ".."
		}
		if font_measure_proc(&m, ".") <= width {
			return "."
		}
		return ""
	}
	Fit :: struct {
		m:     Font_Measure,
		width: f32,
	}
	fit := Fit{m, width}
	cut := longest_fit(
		text,
		&fit,
		proc(data: rawptr, text: string, end: int) -> bool {
			f := (^Fit)(data)
			s := strings.concatenate(
				{text[:end], "..."},
				context.temp_allocator,
			)
			return font_measure_proc(&f.m, s) <= f.width
		},
	)
	if cut == 0 {
		return "..."
	}
	return strings.concatenate(
		{strings.trim_right_space(text[:cut]), "..."},
		context.temp_allocator,
	)
}

// Vertical distance between lines in logic units.
text_line_step :: proc(r: ^render.Renderer, font: ^render.Font) -> f32 {
	if r == nil || font == nil {
		return 0
	}
	skip := render.font_line_skip(font)
	if skip <= 0 {
		skip = render.font_height(font)
	}
	step := render.renderer_logic_from_pixels_value(r, f32(skip))
	return step if step > 0 else font.size
}

@(private = "file")
first_line_height :: proc(
	r: ^render.Renderer,
	font: ^render.Font,
	step: f32,
) -> f32 {
	h := render.renderer_measure_text(r, "A", font).y
	return h if h > 0 else step
}

// The texts of the lines before alignment, in the temporary allocator.
@(private = "file")
raw_lines :: proc(
	r: ^render.Renderer,
	font: ^render.Font,
	params: Text_Layout_Params,
) -> (
	lines: []string,
	truncated: bool,
) {
	width, height := params.available.x, params.available.y
	m := Font_Measure{r, font}
	out := make([dynamic]string, context.temp_allocator)
	if !params.multiline {
		single := text_single_line(params.caption)
		overflows := width > 0 && font_measure_proc(&m, single) > width
		if !params.no_ellipsis && width > 0 {
			single = text_truncate(r, font, single, width)
		}
		append(&out, single)
		return out[:], overflows
	}
	for para in split_paragraphs(params.caption) {
		if width > 0 {
			measure := Text_Measure{font_measure_proc, &m}
			for row in text_wrap_ranges(para, width, measure) {
				append(&out, para[row.start:row.end])
			}
		} else {
			append(&out, para)
		}
	}
	if !(height > 0) {
		return out[:], false
	}
	step := text_line_step(r, font)
	first := first_line_height(r, font, step)
	count := 0
	for i in 0 ..< len(out) {
		if f32(i) * step + first > height {
			break
		}
		count = i + 1
	}
	if count >= len(out) {
		return out[:], false
	}
	if count > 0 && !params.no_ellipsis {
		last := out[count - 1]
		dotted := strings.concatenate(
			{last, "..."},
			context.temp_allocator,
		)
		if !(width > 0) || font_measure_proc(&m, dotted) <= width {
			out[count - 1] = dotted
		} else {
			out[count - 1] = text_truncate(r, font, last, width, true)
		}
	}
	return out[:count], true
}

// Lays out the lines with wrapping, truncation and alignment offsets, in the
// temporary allocator (line texts may point into the caption).
text_layout :: proc(
	r: ^render.Renderer,
	font: ^render.Font,
	params: Text_Layout_Params,
) -> (
	lines: []Text_Line,
	truncated: bool,
) {
	if r == nil || font == nil || len(params.caption) == 0 {
		return
	}
	texts: []string
	texts, truncated = raw_lines(r, font, params)
	lines = make([]Text_Line, len(texts), context.temp_allocator)
	for text, i in texts {
		w := render.renderer_measure_text(r, text, font).x
		offset: f32
		if params.available.x > 0 {
			#partial switch params.alignment {
			case .Center:
				offset = (params.available.x - w) * 0.5
			case .Right:
				offset = params.available.x - w
			}
		}
		lines[i] = {text, w, offset}
	}
	return
}

// The size of the laid out text; the height is not truncated unless
// `params.available.y` is set.
text_measure_content :: proc(
	r: ^render.Renderer,
	font: ^render.Font,
	params: Text_Layout_Params,
) -> (
	size: render.Point,
) {
	if r == nil || font == nil || len(params.caption) == 0 {
		return
	}
	texts, _ := raw_lines(r, font, params)
	if len(texts) == 0 {
		return
	}
	for text in texts {
		size.x = max(size.x, render.renderer_measure_text(r, text, font).x)
	}
	step := text_line_step(r, font)
	size.y = first_line_height(r, font, step)
	size.y = max(0, size.y + f32(len(texts) - 1) * step)
	return
}

// What a cached result depends on.
Text_Key_State :: struct {
	available:     render.Point,
	caption_hash:  u64,
	caption_len:   int,
	font_id:       u64,
	scaled_size:   f32,
	multiline:     bool,
	no_ellipsis:   bool,
	alignment:     Text_Alignment,
}

Text_Layout_Cache :: struct {
	key:       Text_Key_State,
	valid:     bool,
	truncated: bool,
	// Their texts point into `buffer`.
	lines:     [dynamic]Text_Line,
	buffer:    [dynamic]u8,
}

Text_Size_Cache :: struct {
	key:   Text_Key_State,
	size:  render.Point,
	valid: bool,
}

text_layout_cache_destroy :: proc(c: ^Text_Layout_Cache) {
	delete(c.lines)
	delete(c.buffer)
	c^ = {}
}

@(private = "file")
text_key_state :: proc(
	font: ^render.Font,
	p: Text_Layout_Params,
) -> Text_Key_State {
	return {
		p.available,
		hash.fnv64a(transmute([]u8)p.caption),
		len(p.caption),
		font.id,
		render.font_scaled_size(font),
		p.multiline,
		p.no_ellipsis,
		p.alignment,
	}
}

// `text_layout` kept in `cache` until the inputs change. The buffers of the
// cache use `allocator`.
text_layout_cached :: proc(
	cache: ^Text_Layout_Cache,
	r: ^render.Renderer,
	font: ^render.Font,
	params: Text_Layout_Params,
	allocator := context.allocator,
) -> []Text_Line {
	key := text_key_state(font, params)
	if cache.valid && cache.key == key {
		return cache.lines[:]
	}
	lines, truncated := text_layout(r, font, params)
	if cache.lines.allocator.procedure == nil {
		cache.lines.allocator = allocator
		cache.buffer.allocator = allocator
	}
	total := 0
	for line in lines {
		total += len(line.text)
	}
	resize(&cache.buffer, total)
	resize(&cache.lines, len(lines))
	at := 0
	for line, i in lines {
		n := copy(cache.buffer[at:], line.text)
		cache.lines[i] = line
		cache.lines[i].text = string(cache.buffer[at:at + n])
		at += n
	}
	cache.key = key
	cache.valid = true
	cache.truncated = truncated
	return cache.lines[:]
}

// True if the last painted layout of the label cut text off.
text_label_truncated :: proc(label: ^Text_Label) -> bool {
	return label.layout_cache.valid && label.layout_cache.truncated
}

// Cached content size of a label within `available` (0 = unconstrained).
// `label` and `r` may be nil.
text_label_content_size :: proc(
	label: ^Text_Label,
	r: ^render.Renderer,
	available: render.Point,
) -> render.Point {
	if label == nil || r == nil || len(label.caption) == 0 {
		return {}
	}
	font := render.renderer_font(r, label.font_size, label.font)
	if font == nil {
		return {}
	}
	params := Text_Layout_Params {
		caption     = label.caption,
		multiline   = label.multiline,
		no_ellipsis = label.no_ellipsis,
		available   = available,
	}
	key := text_key_state(font, params)
	cache := &label.size_cache
	if !cache.valid || cache.key != key {
		cache^ = {key, text_measure_content(r, font, params), true}
	}
	return cache.size
}

// Byte index of the first `key` (lower case ASCII) in `text` which starts a
// word, else of the first one, ignoring case; -1 when not there.
access_key_index :: proc(
	text: string,
	key: u8,
) -> (
	index: int,
	starts_word: bool,
) {
	index = -1
	in_word := false
	for c, i in text {
		lower := c + ('a' - 'A') if c >= 'A' && c <= 'Z' else c
		if lower == rune(key) && (!in_word || index < 0) {
			index, starts_word = i, !in_word
			if !in_word {
				return
			}
		}
		in_word =
			unicode.is_letter(c) ||
			unicode.is_number(c) ||
			is_mark(c) ||
			(in_word && (c == '\'' || c == '\u2019'))
	}
	return
}

@(private = "file")
is_mark :: proc(c: rune) -> bool {
	return(
		unicode.in_range(c, unicode.mn_ranges) ||
		unicode.in_range(c, unicode.mc_ranges) ||
		unicode.in_range(c, unicode.me_ranges) \
	)
}

// The letter to underline for `key` in `lines`, the layout of `caption`.
// There is none if the ellipsis has cut it off.
access_key_place :: proc(
	lines: []Text_Line,
	caption: string,
	multiline: bool,
	key: u8,
) -> Access_Key_Place {
	if !multiline {
		whole := text_single_line(caption)
		index, _ := access_key_index(whole, key)
		if len(lines) == 0 || index < 0 {
			return {}
		}
		// another occurrence is no substitute for the cut one
		shown := lines[0].text
		end := index + 1
		if len(shown) < end || shown[:end] != whole[:end] {
			return {}
		}
		return {0, index, grapheme_end(shown, index)}
	}
	first: Access_Key_Place
	for line, i in lines {
		index, starts_word := access_key_index(line.text, key)
		if index < 0 || (first.start != first.end && !starts_word) {
			continue
		}
		first = {i, index, grapheme_end(line.text, index)}
		if starts_word {
			break
		}
	}
	return first
}
