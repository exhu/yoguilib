package main

// Alignment, ellipsis, wrapping and an interactive text label.

import "core:fmt"
import sdl "vendor:sdl3"

import yg "../../yoguilib"
import "../../yoguilib/render"

Textlabel_Model :: struct {
	using model: yg.Model,
	multiline:   bool,
	ellipsis:    bool,
	alignment:   yg.Text_Alignment,
	sample:      int,
}

@(private = "file", rodata)
INTERACTIVE_SAMPLES := [?]string {
	"Interactive TextLabel showcasing multiline wrapping, overflow " +
	"ellipsis, and dynamic alignment.\nLines wrap cleanly to content area.",
	"Short text snippet demonstrating horizontal alignment within bounds.",
	"Multiline paragraph with explicit line breaks:\n" +
	"• Line 1: Demonstrates line spacing & font metrics\n" +
	"• Line 2: Testing text scissoring & ellipsis\n" +
	"• Line 3: Supercalifragilisticexpialidocious extra line\n" +
	"• Line 4: Additional content exceeding height boundary",
	"Characters from system fonts: clip 日本語 한국어 العربية हिन्दी " +
	"😀☂.mp4\nThey share one baseline: Ag日Ag한Ag",
}

Textlabel_Page :: struct {
	using base:  Page_Base,
	model:       yg.Model_Handle(Textlabel_Model),
	reader:      yg.Model_Reader(Textlabel_Model),
	interactive: ^yg.Widget,
	status:      ^yg.Widget,
}

textlabel_page_build :: proc(
	demo: ^Demo,
	index: int,
	root: ^yg.Widget,
) -> rawptr {
	p := page_new(Textlabel_Page, demo, index)
	p.model = yg.model_create_shared(&demo.ui.models, Textlabel_Model)
	m := p.model.model
	m.multiline = true
	m.ellipsis = true
	p.reader = yg.handle_reader(p.model)

	build_alignment(root)
	build_ellipsis(root)
	build_multiline(root)
	build_interactive(p, root)
	page_watch(demo, root, textlabel_update, p, m.slot)
	page_push(p, &TEXTLABEL_PROCS, m.slot)
	textlabel_status(p)
	return p
}

textlabel_page_destroy :: page_free

@(private = "file")
textlabel_details :: proc(m: ^Textlabel_Model) -> string {
	names := [yg.Text_Alignment]string {
		.Left   = "left",
		.Center = "center",
		.Right  = "right",
	}
	return fmt.tprintf(
		"[M] Multiline: %s | [E] Ellipsis: %s | [L] Align: %s | " +
		"[T] Sample: %d/%d",
		"ON" if m.multiline else "OFF",
		"ON" if m.ellipsis else "OFF",
		names[m.alignment],
		m.sample + 1,
		len(INTERACTIVE_SAMPLES),
	)
}

@(private = "file")
textlabel_status :: proc(p: ^Textlabel_Page) {
	demo_page_status(
		p.demo,
		p.index,
		textlabel_details(yg.handle_get(p.model)),
	)
}

@(private = "file")
textlabel_update :: proc(data: rawptr) {
	p := (^Textlabel_Page)(data)
	if !yg.reader_changed(&p.reader) {
		return
	}
	m := yg.reader_get(p.reader)
	w := p.interactive
	t := w.text
	changed := yg.assign_if_changed(&t.multiline, m.multiline)
	changed |= yg.assign_if_changed(&t.no_ellipsis, !m.ellipsis)
	changed |= yg.assign_if_changed(&t.alignment, m.alignment)
	changed |= yg.widget_set_caption(w, INTERACTIVE_SAMPLES[m.sample])
	if changed {
		yg.widget_update(w, .Content)
	}
	yg.widget_update_caption(p.status, textlabel_details(m))
}

@(private = "file")
textlabel_key :: proc(p: ^Textlabel_Page, ev: yg.App_Event) -> bool {
	m := yg.handle_get(p.model)
	next := m^
	switch {
	case is_key(ev, sdl.K_M, .M):
		next.multiline = !m.multiline
	case is_key(ev, sdl.K_E, .E):
		next.ellipsis = !m.ellipsis
	case is_key(ev, sdl.K_L, .L):
		n := (int(m.alignment) + 1) % len(yg.Text_Alignment)
		next.alignment = yg.Text_Alignment(n)
	case is_key(ev, sdl.K_T, .T):
		next.sample = (m.sample + 1) % len(INTERACTIVE_SAMPLES)
	case:
		return false
	}
	yg.model_edit(m)
	next.model = m.model
	m^ = next
	yg.model_commit(m)
	return true
}

@(private = "file", rodata)
TEXTLABEL_PROCS := yg.Controller_Procs {
	handle_event = proc(c: ^yg.Controller, ev: yg.App_Event) -> bool {
		p := (^Textlabel_Page)(c.data)
		return page_is_active(p) && textlabel_key(p, ev)
	},
	on_models_changed = proc(c: ^yg.Controller) {
		textlabel_status((^Textlabel_Page)(c.data))
	},
}

// A padded text box of a fixed size.
@(private = "file")
Text_Box :: struct {
	name:    string,
	rect:    render.Rect,
	padding: yg.Insets,
	border:  yg.Border,
	text:    yg.Text_Label,
}

@(private = "file")
text_box :: proc(card: ^yg.Widget, b: Text_Box) -> ^yg.Widget {
	size := yg.size_fixed(b.rect.width, b.rect.height)
	size.padding = b.padding
	if size.padding == {} {
		size.padding = {8, 12, 8, 12}
	}
	return yg.widget_make(
		card.ui,
		card,
		{
			name = b.name,
			rect = b.rect,
			size = size,
			background = round_bg(NOTE_BG, 15),
			border = b.border,
			text = b.text,
		},
	)
}

@(private = "file")
solid :: proc(color: render.Color) -> yg.Border {
	return edge(tint_line(color), 1.5)
}

@(private = "file")
build_alignment :: proc(root: ^yg.Widget) {
	card := section_card(
		root,
		"alignmentCard",
		"alignmentCardTitle",
		{20, 68, 605, 280},
		"1. Horizontal Alignment (Left, Center, Right)",
	)
	label(
		card,
		"singleLineAlignLabel",
		{12, 34, 581, 16},
		"Single-line alignment within fixed-width boxes:",
		HINT_TEXT,
	)
	align_box :: proc(
		card: ^yg.Widget,
		name: string,
		rect: render.Rect,
		caption: string,
		color: render.Color,
		alignment: yg.Text_Alignment,
		line: render.Color,
	) {
		text_box(
			card,
			{
				name = name,
				rect = rect,
				padding = {6, 10, 6, 10},
				border = dashed_edge(tint_line(line)),
				text = txt(
					caption,
					tint_text(color),
					14,
					alignment = alignment,
				),
			},
		)
	}
	align_box(
		card,
		"leftAlignBox",
		{12, 54, 185, 48},
		"Left Aligned",
		{0.4, 0.8, 1, 1},
		.Left,
		{0.3, 0.5, 0.75, 1},
	)
	align_box(
		card,
		"centerAlignBox",
		{205, 54, 185, 48},
		"Center Aligned",
		{0.45, 0.9, 0.6, 1},
		.Center,
		{0.35, 0.7, 0.5, 1},
	)
	align_box(
		card,
		"rightAlignBox",
		{398, 54, 195, 48},
		"Right Aligned",
		{1, 0.7, 0.4, 1},
		.Right,
		{0.85, 0.55, 0.3, 1},
	)

	label(
		card,
		"multilineAlignLabel",
		{12, 110, 581, 16},
		"Multiline alignment (each line aligned individually):",
		HINT_TEXT,
	)
	text_box(
		card,
		{
			name = "multiCenterBox",
			rect = {12, 130, 285, 138},
			border = solid({0.3, 0.55, 0.45, 1}),
			text = txt(
				"Centered Paragraph:\nEach wrapped line\n" +
				"is positioned at the\nexact horizontal center\n" +
				"of the content bounds.",
				HINT_TEXT,
				multiline = true,
				alignment = .Center,
			),
		},
	)
	text_box(
		card,
		{
			name = "multiRightBox",
			rect = {307, 130, 286, 138},
			border = solid({0.6, 0.45, 0.3, 1}),
			text = txt(
				"Right-Aligned Paragraph:\nEach wrapped line\n" +
				"is pushed against\nthe right boundary\n" +
				"of the container area.",
				HINT_TEXT,
				multiline = true,
				alignment = .Right,
			),
		},
	)
}

@(private = "file")
build_ellipsis :: proc(root: ^yg.Widget) {
	card := section_card(
		root,
		"ellipsisCard",
		"ellipsisCardTitle",
		{645, 68, 615, 280},
		"2. Overflow Ellipsis (Single-Line & Vertical Truncation)",
	)
	label(
		card,
		"singleLineEllipsisLabel",
		{12, 34, 591, 16},
		"Single-line overflow (with and without an ellipsis):",
		HINT_TEXT,
	)
	text_box(
		card,
		{
			name = "boxEllipsis",
			rect = {12, 54, 288, 48},
			padding = {6, 10, 6, 10},
			border = solid({0.3, 0.55, 0.75, 1}),
			text = txt(
				"ellipsis: Very long sentence truncated with ellipsis.",
				tint_text({0.6, 0.85, 1, 1}),
			),
		},
	)
	no_ellipsis := txt(
		"no_ellipsis: Long sentence scissored without ellipsis dots.",
		tint_text({1, 0.65, 0.7, 1}),
	)
	no_ellipsis.no_ellipsis = true
	text_box(
		card,
		{
			name = "boxNoEllipsis",
			rect = {308, 54, 295, 48},
			padding = {6, 10, 6, 10},
			border = solid({0.65, 0.35, 0.4, 1}),
			text = no_ellipsis,
		},
	)

	label(
		card,
		"multilineEllipsisLabel",
		{12, 110, 591, 16},
		"Multiline vertical overflow (last visible line truncated with " +
		"'...'):",
		HINT_TEXT,
	)
	LINES ::
		"Line 1: Primary line\nLine 2: Secondary line\n" +
		"Line 3: Content line\nLine 4: Approaching boundary\n" +
		"Line 5: Near container limit\n"
	TAIL ::
		"\nLine 7: Overflow line\nLine 8: Clipped line\n" +
		"Line 9: Invisible extra line"
	text_box(
		card,
		{
			name = "multiVertEllipsis",
			rect = {12, 130, 288, 138},
			border = solid({0.35, 0.65, 0.5, 1}),
			text = txt(
				LINES + "Line 6: Last visible truncated line" + TAIL,
				HINT_TEXT,
				multiline = true,
			),
		},
	)
	no_ellipsis = txt(
		LINES + "Line 6: Last visible line (no ellipsis)" + TAIL,
		tint_text({1, 0.85, 0.6, 1}),
		multiline = true,
	)
	no_ellipsis.no_ellipsis = true
	text_box(
		card,
		{
			name = "multiVertNoEllipsis",
			rect = {308, 130, 295, 138},
			border = solid({0.65, 0.5, 0.3, 1}),
			text = no_ellipsis,
		},
	)
}

@(private = "file")
build_multiline :: proc(root: ^yg.Widget) {
	card := section_card(
		root,
		"multilineCard",
		"multilineCardTitle",
		{20, 356, 605, 290},
		"3. Multiline & Word Wrapping (wrapping vs Single-Line)",
	)
	label(
		card,
		"wrappingLabel",
		{12, 34, 581, 16},
		"Automatic word wrapping & explicit newlines [multiline = true]:",
		HINT_TEXT,
	)
	text_box(
		card,
		{
			name = "wrapBox",
			rect = {12, 54, 285, 120},
			border = solid({0.35, 0.45, 0.65, 1}),
			text = txt(
				"Word wrapping algorithm wraps lines cleanly at space " +
				"delimiters when width is limited.",
				BODY_TEXT,
				multiline = true,
			),
		},
	)
	text_box(
		card,
		{
			name = "newlinesBox",
			rect = {307, 54, 286, 120},
			border = solid({0.4, 0.35, 0.55, 1}),
			text = txt(
				"Explicit newlines:\n• First item in list\n" +
				"• Second item with line break\n• Third item preserved",
				HINT_TEXT,
				multiline = true,
			),
		},
	)
	label(
		card,
		"sanitizedLabel",
		{12, 180, 581, 16},
		"Multiline disabled comparison [multiline = false]:",
		HINT_TEXT,
	)
	text_box(
		card,
		{
			name = "sanitizedBox",
			rect = {12, 200, 581, 74},
			border = dashed_edge(tint_line({0.65, 0.5, 0.25, 1})),
			text = txt(
				"Line 1\nLine 2\r\nLine 3 (newlines sanitized into single " +
				"spaces automatically when multiline=false, followed by " +
				"overflow ellipsis)",
				tint_text({1, 0.9, 0.6, 1}),
			),
		},
	)
}

@(private = "file")
build_interactive :: proc(p: ^Textlabel_Page, root: ^yg.Widget) {
	card := section_card(
		root,
		"labelPlaygroundCard",
		"labelPlaygroundCardTitle",
		{645, 356, 615, 290},
		"4. Interactive TextLabel Playground (Keys: [M] [E] [L] [T])",
	)
	status_size := yg.size_fixed(591, 30)
	status_size.padding = {4, 10, 4, 10}
	p.status = yg.widget_make(
		card.ui,
		card,
		{
			name = "interactiveStatusLabel",
			rect = {12, 34, 591, 30},
			size = status_size,
			background = round_bg(tint_bg({0.14, 0.17, 0.23, 1}), 4),
			border = edge(tint_line({0.35, 0.45, 0.65, 1})),
			text = txt(
				textlabel_details(yg.handle_get(p.model)),
				HIGHLIGHT_TEXT,
			),
		},
	)
	p.interactive = text_box(
		card,
		{
			name = "interactiveTextLabel",
			rect = {12, 70, 591, 148},
			padding = {10, 14, 10, 14},
			border = dashed_edge(tint_line({0.3, 0.75, 0.9, 1}), 2, 6, 3),
			text = txt(
				INTERACTIVE_SAMPLES[0],
				BODY_TEXT,
				15,
				multiline = true,
			),
		},
	)
	p.interactive.background.corner_radius = 6
	hint_size := yg.size_fixed(591, 52)
	hint_size.padding = {6, 10, 6, 10}
	yg.widget_make(
		card.ui,
		card,
		{
			name = "interactiveHintLabel",
			rect = {12, 226, 591, 52},
			size = hint_size,
			background = round_bg(NOTE_BG, 4),
			border = edge(FRAME_BORDER),
			text = txt(
				fmt.tprintf(
					"[M] Toggle multiline | [E] Toggle ellipsis | " +
					"[L] Cycle alignment\n[T] Cycle sample text | " +
					"[Ctrl+Tab] or [1-%d] Switch demo pages",
					PAGE_COUNT,
				),
				HINT_TEXT,
				12,
				multiline = true,
			),
		},
	)
}
