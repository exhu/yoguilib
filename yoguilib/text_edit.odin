package yoguilib

// The single line text edit component: what it shows and how it is painted.
// `text_edit_system.odin` edits it.

import "core:math"
import "core:strings"

import "render"

// Model of a text edit. The widget writes only `cursor`, on every caret move
// of a session; text and selection are the controller's. `text` is borrowed.
Text_Edit_Model :: struct {
	using model: Model,
	text:        string,
	// Byte offsets; `sel_start == sel_end` is no selection.
	cursor:      int,
	sel_start:   int,
	sel_end:     int,
}

// Payload of `edited_event`.
Text_Edit_Payload :: struct {
	// Valid until the dispatch of the event ends.
	text:      string,
	cursor:    int,
	sel_start: int,
	sel_end:   int,
}

// Payload of `selection_event`.
Text_Selection :: struct {
	cursor:    int,
	sel_start: int,
	sel_end:   int,
}

// Zero fields take the defaults.
Text_Edit_Style :: struct {
	text:                    Theme_Color,
	read_only_text:          Theme_Color,
	selection_bg:            Theme_Color,
	caret:                   Theme_Color,
	preedit_underline:       Theme_Color,
	// Nil is `Color_Role.Text_Muted`.
	placeholder_text:        Theme_Color,
	preedit_underline_width: f32,
	// Points.
	font_size:               f32,
	// Registered font name, borrowed; empty is the default font.
	font:                    string,
	caret_width:             f32,
	// Caret blink half period; 0 is 530.
	blink_ms:                u32,
}

Text_Edit :: struct {
	// Set by the caller.
	model:           Model_Handle(Text_Edit_Model),
	// View events, 0 is none: a `Text_Edit_Payload` on commit, and a
	// `Text_Selection` when a selection appears, moves or is cleared.
	edited_event:    Event_Id,
	selection_event: Event_Id,
	style:           Text_Edit_Style,
	// Measures instead of the renderer with the style font, for tests.
	measure:         Text_Measure,
	// Can be focused, selected and copied, but not changed.
	read_only:       bool,
	// Shown while there is no text. Owned by the widget.
	placeholder:     string,
	// A session started by focus selects all.
	select_on_focus: bool,

	// Written by the widget. `editing` is set during a session, while the
	// draft is not committed.
	editing:     bool,
	has_focus:   bool,
	// Caret blink phase.
	caret_on:    bool,
	// The shown text; that of the model outside sessions.
	draft:       Text_Edit_State,
	// IME composition shown at the caret.
	preedit:     [dynamic]u8,
	// Horizontal scroll of the text.
	scroll_x:    f32,
	offsets:     Caret_Offsets,
	// What `offsets` was measured for.
	offsets_key: Caret_Key,
	// Model text and version which the draft was last taken from.
	synced:      [dynamic]u8,
	seen:        u64,
	// So that the painter links nothing unused.
	ops:         ^Text_Edit_Ops,
}

Caret_Key :: struct {
	// `draft.revision` + 1.
	revision: u64,
	font:     u64,
	size:     f32,
}

Text_Edit_Ops :: struct {
	paint:   proc(
		te: ^Text_Edit,
		r: ^render.Renderer,
		kind: Theme_Kind,
		content: render.Rect,
	),
	destroy: proc(w: ^Widget),
}

// Also makes `w` focusable and take pointer input. Only the fields set by the
// caller are read from `value`.
widget_add_text_edit :: proc(
	w: ^Widget,
	value: Text_Edit,
	loc := #caller_location,
) -> ^Text_Edit {
	assert(value.model.model != nil, "text edit needs a model", loc)
	ui_require_text_edit_system(w.ui, loc)
	if w.focus == nil {
		widget_add_focus(w, loc = loc)
	}
	if w.text_edit != nil {
		text_edit_destroy(w)
	}
	w.handle_input = true
	te := component_set(
		w,
		&w.text_edit,
		Text_Edit {
			model = value.model,
			edited_event = value.edited_event,
			selection_event = value.selection_event,
			style = value.style,
			measure = value.measure,
			read_only = value.read_only,
			placeholder = strings.clone(value.placeholder, w.ui.allocator, loc),
			select_on_focus = value.select_on_focus,
			ops = &TEXT_EDIT_OPS,
		},
		loc,
	)
	te.draft.buf.allocator = w.ui.allocator
	te.preedit.allocator = w.ui.allocator
	te.offsets.stops.allocator = w.ui.allocator
	te.synced.allocator = w.ui.allocator
	text_edit_reset_draft(te)
	widget_update(w, .Visuals)
	return te
}

// Borrowed until the next change.
text_edit_display_text :: proc(te: ^Text_Edit) -> string {
	return text_edit_state_text(&te.draft)
}

// Takes the draft from the model; a model selection keeps the cursor at the
// edge equal to `cursor`, else at the end.
text_edit_reset_draft :: proc(te: ^Text_Edit) {
	if !handle_is_alive(te.model) {
		return
	}
	m := handle_get(te.model)
	te.seen = model_version(m)
	clear(&te.synced)
	append_string(&te.synced, m.text)
	cursor, anchor := m.cursor, m.cursor
	if m.sel_start != m.sel_end {
		if m.cursor == m.sel_start {
			anchor = m.sel_end
		} else {
			cursor, anchor = m.sel_end, m.sel_start
		}
	}
	text_edit_state_reset(&te.draft, string(te.synced[:]), cursor, anchor)
}

// Width of `text`; 0 if nothing can measure (`r` may be nil).
text_edit_width :: proc(
	te: ^Text_Edit,
	r: ^render.Renderer,
	text: string,
) -> f32 {
	if len(text) == 0 {
		return 0
	}
	if te.measure.procedure != nil {
		return te.measure.procedure(te.measure.data, text)
	}
	if r == nil {
		return 0
	}
	font := render.renderer_font(r, te.style.font_size, te.style.font)
	return render.renderer_measure_text(r, text, font).x
}

text_edit_caret_width :: proc(te: ^Text_Edit) -> f32 {
	return te.style.caret_width if te.style.caret_width > 0 else 1
}

// Measures the caret positions if the text or font changed, then scrolls so
// that the caret is inside a view `view_w` wide (0 keeps the scroll).
text_edit_layout_caret :: proc(
	te: ^Text_Edit,
	r: ^render.Renderer,
	view_w: f32,
) {
	if te.measure.procedure == nil && r == nil {
		return
	}
	key := Caret_Key {
		revision = te.draft.revision + 1,
	}
	if te.measure.procedure == nil {
		font := render.renderer_font(r, te.style.font_size, te.style.font)
		if font == nil {
			return
		}
		key.font = font.id
		key.size = render.font_scaled_size(font)
	}
	if key != te.offsets_key {
		te.offsets_key = key
		Measured :: struct {
			te: ^Text_Edit,
			r:  ^render.Renderer,
		}
		m := Measured{te, r}
		caret_offsets_rebuild(
			&te.offsets,
			text_edit_state_text(&te.draft),
			{proc(data: rawptr, text: string) -> f32 {
					m := (^Measured)(data)
					return text_edit_width(m.te, m.r, text)
				}, &m},
		)
	}
	if !(view_w > 0) {
		return
	}
	pre := text_edit_width(te, r, string(te.preedit[:]))
	caret := caret_offsets_x(&te.offsets, te.draft.cursor) + pre
	total := caret_offsets_width(&te.offsets) + pre
	cw := text_edit_caret_width(te)
	s := max(te.scroll_x, caret - view_w + cw)
	s = min(s, caret, total + cw - view_w)
	te.scroll_x = max(s, 0)
}

// Caret x relative to the content origin, after the preedit and scrolled.
text_edit_caret_x :: proc(te: ^Text_Edit, r: ^render.Renderer) -> f32 {
	return(
		caret_offsets_x(&te.offsets, te.draft.cursor) +
		text_edit_width(te, r, string(te.preedit[:])) -
		te.scroll_x \
	)
}

@(private = "file")
text_edit_paint :: proc(
	te: ^Text_Edit,
	r: ^render.Renderer,
	kind: Theme_Kind,
	content: render.Rect,
) {
	if content.width <= 0 || content.height <= 0 {
		return
	}
	style := &te.style
	font := render.renderer_font(r, style.font_size, style.font)
	if font == nil {
		return
	}
	text_edit_layout_caret(te, r, content.width)
	text_h := render.renderer_logic_from_pixels_value(
		r,
		f32(render.font_height(font)),
	)
	y := math.floor(content.y + (content.height - text_h) * 0.5)
	x0 := content.x - te.scroll_x
	text := text_edit_state_text(&te.draft)

	if te.has_focus && text_edit_state_has_selection(&te.draft) {
		start, end := text_edit_state_selection(&te.draft)
		left := caret_offsets_x(&te.offsets, start)
		right := caret_offsets_x(&te.offsets, end)
		render.renderer_fill_rect(
			r,
			{x0 + left, y, right - left, text_h},
			theme_color_resolve(style.selection_bg, kind, .Selection_Bg),
		)
	}

	color: render.Color
	if te.read_only {
		color = theme_color_resolve(style.read_only_text, kind, .Text_Muted)
	} else {
		color = theme_color_resolve(style.text, kind, .Text)
	}
	if len(text) == 0 && len(te.preedit) == 0 && te.placeholder != "" {
		muted := theme_color_resolve(style.placeholder_text, kind, .Text_Muted)
		render.renderer_draw_text(r, te.placeholder, {x0, y}, muted, font)
	}
	if len(te.preedit) == 0 {
		render.renderer_draw_text(r, text, {x0, y}, color, font)
	} else {
		preedit := string(te.preedit[:])
		at := te.draft.cursor
		cx := x0 + caret_offsets_x(&te.offsets, at)
		pw := text_edit_width(te, r, preedit)
		render.renderer_draw_text(r, text[:at], {x0, y}, color, font)
		render.renderer_draw_text(r, preedit, {cx, y}, color, font)
		render.renderer_draw_text(r, text[at:], {cx + pw, y}, color, font)
		line := style.preedit_underline_width
		if !(line > 0) {
			line = 1
		}
		render.renderer_fill_rect(
			r,
			{cx, y + text_h - line, pw, line},
			theme_color_resolve(style.preedit_underline, kind, .Warning),
		)
	}

	if te.editing && te.caret_on {
		x := math.floor(content.x + text_edit_caret_x(te, r))
		render.renderer_fill_rect(
			r,
			{x, y, text_edit_caret_width(te), text_h},
			theme_color_resolve(style.caret, kind, .Text),
		)
	}
}

@(private = "file")
text_edit_destroy :: proc(w: ^Widget) {
	te := w.text_edit
	text_edit_state_destroy(&te.draft)
	caret_offsets_destroy(&te.offsets)
	delete(te.preedit)
	delete(te.synced)
	delete(te.placeholder, w.ui.allocator)
	free(te, w.ui.allocator)
	w.text_edit = nil
}

@(private = "file", rodata)
TEXT_EDIT_OPS := Text_Edit_Ops{text_edit_paint, text_edit_destroy}
