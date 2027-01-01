package yoguilib

// Read only wrapped multiline text with a selection. Rows are ranges of the
// text, so that selected text has no line breaks added by wrapping.
// `text_view_system.odin` selects in it.

import "core:math"
import "core:strings"

import "render"

Text_View :: struct {
	// Set by the caller. Owned by the widget: change it with
	// `widget_set_view_text`.
	text:         string,
	// Nil is `Color_Role.Text` and `Color_Role.Selection_Bg`.
	color:        Theme_Color,
	selection_bg: Theme_Color,
	// Points; 0 is the default size.
	font_size:    f32,
	// Registered font name, borrowed; empty is the default font.
	font:         string,
	alignment:    Text_Alignment,
	// Breaks rows only at line breaks.
	no_wrap:      bool,
	// An auto width is that of the widest row, at most `max_width`, which
	// also is the wrap width.
	fit_content:  bool,
	// The hittable widget whose presses select in this text; zero is the
	// widget of this component.
	press_target: Widget_Handle,
	// Of a box, which is its `press_target`: the keys of the system also
	// work while the box is focused, or, unclaimed, for the box pressed
	// last, else the topmost one.
	box_keys:     bool,
	// Of the scroll keys; 0 is the row step. A page is then the whole
	// viewport.
	line_step:    f32,
	// Measures instead of the renderer with the font, for tests.
	measure:      Text_Measure,
	// Of rows with `measure`; 0 is 20.
	row_height:   f32,

	// Byte offsets of the fixed and the moving end of the selection.
	anchor:   int,
	cursor:   int,
	rows:     [dynamic]Text_Range,
	// Length of the text `rows` is for, and their layout.
	rows_len: int,
	rows_key: Rows_Key,
	// So that the painter and layout link nothing unused.
	ops:      ^Text_View_Ops,
}

Rows_Key :: struct {
	width:   f32,
	font:    u64,
	size:    f32,
	no_wrap: bool,
}

Text_View_Ops :: struct {
	paint:        proc(
		w: ^Widget,
		r: ^render.Renderer,
		kind: Theme_Kind,
		abs, shown: render.Rect,
	),
	content_size: proc(
		w: ^Widget,
		r: ^render.Renderer,
		available: f32,
		fit: bool,
	) -> render.Point,
	destroy:      proc(w: ^Widget),
}

@(private = "file")
SELECTED_BREAK_WIDTH :: 4

// Without a `press_target` `w` takes pointer input. Make it focusable for
// the keys. Only the fields set by the caller are read from `value`.
widget_add_text_view :: proc(
	w: ^Widget,
	value: Text_View,
	loc := #caller_location,
) -> ^Text_View {
	ui_require_text_view_system(w.ui, loc)
	v := value
	v.text = strings.clone(value.text, w.ui.allocator, loc)
	v.anchor, v.cursor = 0, 0
	v.rows = nil
	v.rows_len = 0
	v.rows_key = {}
	v.ops = &TEXT_VIEW_OPS
	if w.text_view != nil {
		text_view_destroy(w)
	}
	if v.press_target == {} {
		w.handle_input = true
	}
	out := component_set(w, &w.text_view, v, loc)
	out.rows.allocator = w.ui.allocator
	widget_update(w, .Content)
	return out
}

// Keeps the selection when `text` only appends, else clears it. Returns
// whether the text changed; does not mark the widget.
widget_set_view_text :: proc(
	w: ^Widget,
	text: string,
	loc := #caller_location,
) -> bool {
	v := w.text_view
	assert(v != nil, "widget has no text view", loc)
	if text == v.text {
		return false
	}
	if !strings.has_prefix(text, v.text) {
		v.anchor, v.cursor = 0, 0
		clear(&v.rows)
		v.rows_len = 0
	}
	// cloned first: `text` may be part of the old one
	copied := strings.clone(text, w.ui.allocator, loc)
	delete(v.text, w.ui.allocator)
	v.text = copied
	return true
}

text_view_has_selection :: proc(v: ^Text_View) -> bool {
	return v.anchor != v.cursor
}

// Both ends are clamped to the text. True if the selection changed.
text_view_select :: proc(v: ^Text_View, anchor, cursor: int) -> bool {
	a := clamp(anchor, 0, len(v.text))
	c := clamp(cursor, 0, len(v.text))
	if a == v.anchor && c == v.cursor {
		return false
	}
	v.anchor, v.cursor = a, c
	return true
}

text_view_select_all :: proc(v: ^Text_View) -> bool {
	return text_view_select(v, 0, len(v.text))
}

text_view_selected_text :: proc(v: ^Text_View) -> string {
	return v.text[min(v.anchor, v.cursor):max(v.anchor, v.cursor)]
}

@(private = "file")
is_break :: proc(c: u8) -> bool {
	return c == '\n' || c == '\r'
}

// The unwrapped line holding `index`, without its line break.
text_view_line_range :: proc(v: ^Text_View, index: int) -> Text_Range {
	start := clamp(index, 0, len(v.text))
	end := start
	for start > 0 && !is_break(v.text[start - 1]) {
		start -= 1
	}
	for end < len(v.text) && !is_break(v.text[end]) {
		end += 1
	}
	return {start, end}
}

// The word (or run of blanks or punctuation) at `index`, within its line.
text_view_word_range :: proc(v: ^Text_View, index: int) -> Text_Range {
	line := text_view_line_range(v, index)
	r := text_word_range(v.text[line.start:line.end], index - line.start)
	return {line.start + r.start, line.start + r.end}
}

// The font of the text, nil without a renderer.
@(private = "file")
view_font :: proc(v: ^Text_View, r: ^render.Renderer) -> ^render.Font {
	return render.renderer_font(r, v.font_size, v.font) if r != nil else nil
}

@(private = "file")
Measured :: struct {
	v:    ^Text_View,
	r:    ^render.Renderer,
	font: ^render.Font,
}

@(private = "file")
view_measure :: proc(data: rawptr, text: string) -> f32 {
	m := (^Measured)(data)
	if len(text) == 0 {
		return 0
	}
	if m.v.measure.procedure != nil {
		return m.v.measure.procedure(m.v.measure.data, text)
	}
	if m.font == nil {
		return 0
	}
	return render.renderer_measure_text(m.r, text, m.font).x
}

@(private = "file")
view_width :: proc(v: ^Text_View, r: ^render.Renderer, text: string) -> f32 {
	m := Measured{v, r, view_font(v, r)}
	return view_measure(&m, text)
}

// The rows wrapped to `width`, rebuilt as needed (from the last line on when
// text was appended). None while nothing can measure (`r` may be nil).
text_view_rows :: proc(
	v: ^Text_View,
	r: ^render.Renderer,
	width: f32,
) -> []Text_Range {
	m := Measured{v, r, nil}
	key := Rows_Key {
		width   = width,
		no_wrap = v.no_wrap,
	}
	if v.measure.procedure == nil {
		m.font = view_font(v, r)
		if m.font == nil {
			return nil
		}
		key.font = m.font.id
		key.size = render.font_scaled_size(m.font)
	}
	same := key == v.rows_key
	if same && v.rows_len == len(v.text) {
		return v.rows[:]
	}
	from := 0
	if same && v.rows_len > 0 {
		from = v.rows_len - 1
		// to the start of the line, not between '\r' and '\n'
		for from > 0 &&
		    (!is_break(v.text[from - 1]) ||
				    (v.text[from - 1] == '\r' && v.text[from] == '\n')) {
			from -= 1
		}
		for len(v.rows) > 0 && v.rows[len(v.rows) - 1].start >= from {
			pop(&v.rows)
		}
	} else {
		clear(&v.rows)
	}
	// a width of 0 keeps each line in one row; a final line break adds none
	wrap_width := 0 if v.no_wrap else width
	for start := from; start < len(v.text); {
		end := start
		for end < len(v.text) && !is_break(v.text[end]) {
			end += 1
		}
		line := v.text[start:end]
		for row in text_wrap_ranges(line, wrap_width, {view_measure, &m}) {
			append(&v.rows, Text_Range{start + row.start, start + row.end})
		}
		cr_lf :=
			end + 1 < len(v.text) &&
			v.text[end] == '\r' &&
			v.text[end + 1] == '\n'
		start = end + (2 if cr_lf else 1)
	}
	v.rows_len = len(v.text)
	v.rows_key = key
	return v.rows[:]
}

// Distance between rows (`r` may be nil with a `measure`).
text_view_row_step :: proc(v: ^Text_View, r: ^render.Renderer) -> f32 {
	if v.measure.procedure != nil {
		return v.row_height if v.row_height > 0 else 20
	}
	return text_line_step(r, view_font(v, r))
}

@(private = "file")
row_offset :: proc(
	v: ^Text_View,
	r: ^render.Renderer,
	row: Text_Range,
	width: f32,
) -> f32 {
	if v.alignment == .Left {
		return 0
	}
	free_width := width - view_width(v, r, v.text[row.start:row.end])
	return free_width * 0.5 if v.alignment == .Center else free_width
}

// The text index nearest to `p`, relative to the content origin of a view
// `width` wide: above the text 0, below it the text length.
text_view_index_at :: proc(
	v: ^Text_View,
	r: ^render.Renderer,
	p: render.Point,
	width: f32,
) -> int {
	rows := text_view_rows(v, r, width)
	step := text_view_row_step(v, r)
	if len(rows) == 0 || !(step > 0) || p.y < 0 {
		return 0
	}
	i := p.y / step
	if !(i < f32(len(rows))) {
		return len(v.text)
	}
	row := rows[int(i)]
	m := Measured{v, r, view_font(v, r)}
	offsets: Caret_Offsets
	offsets.stops.allocator = context.temp_allocator
	text := v.text[row.start:row.end]
	caret_offsets_rebuild(&offsets, text, {view_measure, &m})
	x := p.x - row_offset(v, r, row, width)
	return row.start + caret_offsets_index(&offsets, x)
}

@(private = "file")
text_view_content_size :: proc(
	w: ^Widget,
	r: ^render.Renderer,
	available: f32,
	fit: bool,
) -> render.Point {
	v := w.text_view
	rows := text_view_rows(v, r, available)
	if len(rows) == 0 {
		return {}
	}
	width := available
	if fit {
		widest: f32
		for row in rows {
			text := v.text[row.start:row.end]
			widest = max(widest, view_width(v, r, text))
		}
		width = math.ceil(widest)
		if available > 0 {
			width = min(width, available)
		}
	}
	return {width, f32(len(rows)) * text_view_row_step(v, r)}
}

// Draws the selection and the rows which show in `shown`: long texts cost
// only their visible part.
@(private = "file")
text_view_paint :: proc(
	w: ^Widget,
	r: ^render.Renderer,
	kind: Theme_Kind,
	abs, shown: render.Rect,
) {
	v := w.text_view
	area := widget_content_area(w)
	x := abs.x + area.x + w.content_offset.x
	y := abs.y + area.y + w.content_offset.y
	rows := text_view_rows(v, r, area.width)
	step := text_view_row_step(v, r)
	font := view_font(v, r)
	if font == nil || len(rows) == 0 || !(step > 0) {
		return
	}
	// unwrapped rows may be wider than the view
	if v.no_wrap {
		render.renderer_push_clip(r, {x, y, area.width, area.height})
	}
	defer if v.no_wrap {
		render.renderer_pop_clip(r)
	}
	color := theme_color_resolve(v.color, kind, .Text)
	selected := theme_color_resolve(v.selection_bg, kind, .Selection_Bg)
	from, to := min(v.anchor, v.cursor), max(v.anchor, v.cursor)
	bottom := shown.y + shown.height
	first := int(max(0, shown.y - y) / step)
	for i := first; i < len(rows) && y + f32(i) * step < bottom; i += 1 {
		row := rows[i]
		row_x := x + row_offset(v, r, row, area.width)
		row_y := y + f32(i) * step
		if from < to && from <= row.end && to > row.start {
			a := clamp(from, row.start, row.end)
			b := clamp(to, row.start, row.end)
			left := view_width(v, r, v.text[row.start:a])
			right := view_width(v, r, v.text[row.start:b])
			// a selected line break shows as a short stub
			if to > row.end {
				right += SELECTED_BREAK_WIDTH
			}
			if right > left {
				render.renderer_fill_rect(
					r,
					{row_x + left, row_y, right - left, step},
					selected,
				)
			}
		}
		if row.end > row.start {
			render.renderer_draw_text(
				r,
				v.text[row.start:row.end],
				{row_x, row_y},
				color,
				font,
			)
		}
	}
}

@(private = "file")
text_view_destroy :: proc(w: ^Widget) {
	delete(w.text_view.text, w.ui.allocator)
	delete(w.text_view.rows)
	free(w.text_view, w.ui.allocator)
	w.text_view = nil
}

@(private = "file", rodata)
TEXT_VIEW_OPS := Text_View_Ops {
	text_view_paint,
	text_view_content_size,
	text_view_destroy,
}
