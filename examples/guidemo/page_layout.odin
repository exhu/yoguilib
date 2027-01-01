package main

// Painter styles and the layout system.

import "core:fmt"
import sdl "vendor:sdl3"

import yg "../../yoguilib"
import "../../yoguilib/render"

Layout_Model :: struct {
	using model:    yg.Model,
	justify:        yg.Justify_Content,
	align:          yg.Align_Items,
	direction:      yg.Flex_Direction,
	wrap:           bool,
	gap:            f32,
	child2_visible: bool,
	text_sample:    int,
	alpha:          f32,
}

@(private = "file", rodata)
TEXT_SAMPLES := [?]string {
	"Compact Auto Text",
	"Medium Length Text Demonstrating Auto Size",
	"Long Text Expanding Container Bounds Horizontally And Vertically",
}

// The alpha pulse never ends, so it does not redraw at the display rate.
@(private = "file")
PULSE_FPS :: 30

Layout_Page :: struct {
	using base:  Page_Base,
	model:       yg.Model_Handle(Layout_Model),
	reader:      yg.Model_Reader(Layout_Model),
	alpha_chip:  ^yg.Widget,
	auto_label:  ^yg.Widget,
	playground:  ^yg.Widget,
	child2:      ^yg.Widget,
	alpha_timer: yg.Animation_Timer,
}

@(private = "file")
alpha_color :: proc(alpha: f32) -> yg.Theme_Color {
	return yg.theme_color_with_alpha(
		tint_press({0.8, 0.25, 0.25, 1}),
		alpha,
	)
}

layout_page_build :: proc(
	demo: ^Demo,
	index: int,
	root: ^yg.Widget,
) -> rawptr {
	p := page_new(Layout_Page, demo, index)
	ui := demo.ui
	p.model = yg.model_create_shared(&ui.models, Layout_Model)
	m := p.model.model
	m.align = .Stretch
	m.gap = 8
	m.child2_visible = true
	m.alpha = 0.2
	p.reader = yg.handle_reader(p.model)

	build_painter(p, root)
	build_sizing(p, root)
	build_anchors(root)
	build_playground(p, root)
	page_watch(demo, root, layout_update, p, m.slot)

	page_push(p, &LAYOUT_PROCS, m.slot)
	yg.animation_start(&p.alpha_timer, 1.2, .Ping_Pong)
	sync_pulse(p)
	layout_status(p)
	return p
}

layout_page_destroy :: page_free

@(private = "file")
layout_update :: proc(data: rawptr) {
	p := (^Layout_Page)(data)
	if !yg.reader_changed(&p.reader) {
		return
	}
	m := yg.reader_get(p.reader)
	// a repaint without a layout
	bg := p.alpha_chip.background
	if yg.assign_if_changed(&bg.color, alpha_color(m.alpha)) {
		yg.widget_update(p.alpha_chip, .Visuals)
	}
	yg.widget_update_caption(
		p.auto_label,
		TEXT_SAMPLES[m.text_sample % len(TEXT_SAMPLES)],
	)
	flex := p.playground.flex
	next := flex^
	next.direction = m.direction
	next.wrap = m.wrap
	next.justify = m.justify
	next.align = m.align
	next.gap = m.gap
	if yg.assign_if_changed(flex, next) {
		yg.widget_update(p.playground, .Layout)
	}
	yg.widget_update_visibility(p.child2, m.child2_visible)
}

@(private = "file")
layout_status :: proc(p: ^Layout_Page) {
	m := yg.handle_get(p.model)
	justify := [yg.Justify_Content]string {
		.Start         = "start",
		.End           = "end",
		.Center        = "center",
		.Space_Between = "spaceBetween",
	}
	align := [yg.Align_Items]string {
		.Stretch = "stretch",
		.Start   = "start",
		.End     = "end",
		.Center  = "center",
	}
	demo_page_status(
		p.demo,
		p.index,
		fmt.tprintf(
			"[D] Dir: %s | [W] Wrap: %s | [J] Justify: %s | " +
			"[A] Align: %s | [G] Gap: %.0f | [V] Box B: %s | [T] Text: %d",
			"row" if m.direction == .Row else "col",
			"wrap" if m.wrap else "nowrap",
			justify[m.justify],
			align[m.align],
			m.gap,
			"visible" if m.child2_visible else "hidden",
			m.text_sample + 1,
		),
	)
}

// Runs the alpha pulse only while the page is shown.
@(private = "file")
sync_pulse :: proc(p: ^Layout_Page) {
	p.alpha_timer.running = page_is_active(p)
	if p.alpha_timer.running {
		yg.controller_request_frame(p, PULSE_FPS)
	}
}

// True if `ev` was one of the page keys.
@(private = "file")
layout_key :: proc(p: ^Layout_Page, ev: yg.App_Event) -> bool {
	m := yg.handle_get(p.model)
	next := m^
	switch {
	case is_key(ev, sdl.K_T, .T):
		next.text_sample = (m.text_sample + 1) % len(TEXT_SAMPLES)
	case is_key(ev, sdl.K_D, .D):
		next.direction = .Column if m.direction == .Row else .Row
	case is_key(ev, sdl.K_W, .W):
		next.wrap = !m.wrap
	case is_key(ev, sdl.K_J, .J):
		n := (int(m.justify) + 1) % len(yg.Justify_Content)
		next.justify = yg.Justify_Content(n)
	case is_key(ev, sdl.K_A, .A):
		n := (int(m.align) + 1) % len(yg.Align_Items)
		next.align = yg.Align_Items(n)
	case is_key(ev, sdl.K_G, .G):
		next.gap = 0 if m.gap >= 24 else m.gap + 8
	case is_key(ev, sdl.K_V, .V):
		next.child2_visible = !m.child2_visible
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
LAYOUT_PROCS := yg.Controller_Procs {
	handle_event = proc(c: ^yg.Controller, ev: yg.App_Event) -> bool {
		p := (^Layout_Page)(c.data)
		return page_is_active(p) && layout_key(p, ev)
	},
	on_models_changed = proc(c: ^yg.Controller) {
		p := (^Layout_Page)(c.data)
		sync_pulse(p)
		layout_status(p)
	},
	on_frame = proc(c: ^yg.Controller, time: yg.Frame_Time) {
		p := (^Layout_Page)(c.data)
		sync_pulse(p)
		if !p.alpha_timer.running {
			return
		}
		yg.animation_update(&p.alpha_timer, time.dt_sec)
		alpha := yg.animation_map(p.alpha_timer, 0.2, 1)
		if yg.handle_get(p.model).alpha != alpha {
			m := yg.handle_edit(p.model)
			m.alpha = alpha
			yg.handle_commit(p.model)
		}
	},
}

// A padded box with a caption, by default a fixed `rect`.
@(private = "file")
Chip :: struct {
	name:    string,
	rect:    render.Rect,
	size:    Maybe(yg.Size),
	padding: yg.Insets,
	bg:      Maybe(yg.Background),
	border:  Maybe(yg.Border),
	caption: string,
	color:   yg.Theme_Color,
}

@(private = "file")
chip :: proc(parent: ^yg.Widget, c: Chip) -> ^yg.Widget {
	size := c.size.? or_else yg.size_fixed(c.rect.width, c.rect.height)
	size.padding = c.padding
	return yg.widget_make(
		parent.ui,
		parent,
		{
			name = c.name,
			rect = c.rect,
			size = size,
			background = c.bg,
			border = c.border,
			text = txt(c.caption, c.color),
		},
	)
}

@(private = "file")
build_painter :: proc(p: ^Layout_Page, root: ^yg.Widget) {
	card := section_card(
		root,
		"painterCard",
		"painterCardTitle",
		{20, 68, 605, 280},
		"1. Painter Styles (Background, Border, Alpha & Clipping)",
	)
	row := control_row(card, "chipsRow", {12, 36, 581, 60}, 8)
	pad := yg.Insets{6, 8, 6, 8}
	chip(
		row,
		{
			name = "rectStyleChip",
			// sized by its text, whatever `rect` says
			size = yg.Size{},
			rect = {0, 0, 108, 48},
			padding = pad,
			bg = flat_bg(tint_bg({0.18, 0.35, 0.6, 1})),
			border = edge(tint_line({0.4, 0.7, 1, 1}), 2),
			caption = "Rect Style",
		},
	)
	chip(
		row,
		{
			name = "roundStyleChip",
			// sized by its text, whatever `rect` says
			size = yg.Size{},
			rect = {0, 0, 108, 48},
			padding = pad,
			bg = round_bg(tint_bg({0.18, 0.5, 0.3, 1}), 10),
			border = round_edge(tint_line({0.4, 0.9, 0.5, 1}), 10),
			caption = "Round Style",
		},
	)
	chip(
		row,
		{
			name = "dashedRectChip",
			// sized by its text, whatever `rect` says
			size = yg.Size{},
			rect = {0, 0, 108, 48},
			padding = pad,
			bg = yg.Background{style = .None},
			border = dashed_edge(
				tint_line({0.9, 0.75, 0.2, 1}),
				2,
				6,
				3,
			),
			caption = "Dashed Rect",
			color = HIGHLIGHT_TEXT,
		},
	)
	round_dashed := round_edge(tint_line({0.85, 0.5, 0.95, 1}), 10)
	round_dashed.style = .Round_Dashed
	round_dashed.dash_len = 5
	round_dashed.gap = 3
	chip(
		row,
		{
			name = "roundDashedChip",
			// sized by its text, whatever `rect` says
			size = yg.Size{},
			rect = {0, 0, 114, 48},
			padding = pad,
			bg = round_bg(tint_bg({0.45, 0.2, 0.5, 1}), 10),
			border = round_dashed,
			caption = "Round Dashed",
		},
	)
	p.alpha_chip = chip(
		row,
		{
			name = "alphaPulseChip",
			// sized by its text, whatever `rect` says
			size = yg.Size{},
			rect = {0, 0, 114, 48},
			padding = pad,
			bg = round_bg(alpha_color(0.8), 8),
			border = edge(tint_line({1, 0.5, 0.5, 1}), 1.5),
			caption = "Alpha Pulse",
		},
	)

	label(
		card,
		"clippingLabel",
		{12, 106, 581, 16},
		"Clipping (clip_children and clipped contents):",
		HINT_TEXT,
	)
	clip := yg.widget_make(
		card.ui,
		card,
		{
			name = "clipParent",
			rect = {12, 128, 275, 136},
			background = round_bg(NOTE_BG, 6),
			border = dashed_edge(FRAME_BORDER),
		},
	)
	clip.clip_children = true
	label(
		clip,
		"clipParentTitle",
		{8, 6, 250, 16},
		"Parent [clip_children]",
		HINT_TEXT,
	)
	chip(
		clip,
		{
			name = "clipOverflowChild",
			// sized by its text, whatever `rect` says
			size = yg.Size{},
			rect = {35, 30, 310, 80},
			padding = pad,
			bg = round_bg(tint_bg({0.7, 0.25, 0.15, 0.85}), 8),
			border = edge(tint_line({1, 0.45, 0.3, 1}), 2),
			caption = "Overflowing Child (Clipped at boundary)",
		},
	)

	box := yg.widget_make(
		card.ui,
		card,
		{
			name = "contentClipBox",
			rect = {302, 128, 291, 136},
			background = round_bg(tint_bg({0.15, 0.18, 0.24, 1}), 6),
			border = edge(tint_line({0.4, 0.5, 0.65, 1}), 1.5),
		},
	)
	label(
		box,
		"contentClipTitle",
		{10, 12, 270, 18},
		"Widget [contents clipped]",
		BODY_TEXT,
	)
	label(
		box,
		"contentClipLine1",
		{10, 36, 270, 18},
		"Guarantees internal drawing calls",
		HINT_TEXT,
	)
	label(
		box,
		"contentClipLine2",
		{10, 58, 270, 18},
		"scissor precisely within rect bounds.",
		HINT_TEXT,
	)
}

@(private = "file")
build_sizing :: proc(p: ^Layout_Page, root: ^yg.Widget) {
	card := section_card(
		root,
		"sizingCard",
		"sizingCardTitle",
		{645, 68, 615, 280},
		"2. Layout Sizing Modes, Bounds & Insets",
	)
	row := control_row(card, "sizingRow", {12, 34, 591, 62}, 8)
	box_bg :: proc(color: render.Color) -> yg.Background {
		return round_bg(tint_bg(color), 15)
	}
	box_edge :: proc(color: render.Color) -> yg.Border {
		return edge(tint_line(color), 1.5)
	}
	pad := yg.Insets{6, 10, 6, 10}
	chip(
		row,
		{
			name = "fixedSizeBox",
			rect = {0, 0, 120, 48},
			padding = pad,
			bg = box_bg({0.2, 0.28, 0.4, 1}),
			border = box_edge({0.4, 0.6, 0.85, 1}),
			caption = "Fixed (120x48)",
		},
	)
	p.auto_label = chip(
		row,
		{
			name = "autoSizeLabel",
			rect = {0, 0, 10, 10},
			size = yg.Size{},
			padding = pad,
			bg = box_bg({0.18, 0.42, 0.32, 1}),
			border = box_edge({0.35, 0.85, 0.55, 1}),
			caption = TEXT_SAMPLES[0],
		},
	)

	label(
		card,
		"fractionDemoLabel",
		{12, 106, 591, 16},
		"Fraction sizing (1fr vs 2fr space share) & Bounds [min: 100]:",
		HINT_TEXT,
	)
	frac := yg.widget_make(
		card.ui,
		card,
		{
			name = "fractionContainer",
			rect = {12, 126, 591, 52},
			background = round_bg(NOTE_BG, 15),
			flex = yg.Flex_Container{gap = 8},
		},
	)
	chip(
		frac,
		{
			name = "fraction1frBox",
			rect = {0, 0, 10, 10},
			size = yg.Size{width = {1, .Fraction}, min_width = 100},
			padding = pad,
			bg = box_bg({0.3, 0.22, 0.45, 1}),
			border = box_edge({0.65, 0.45, 0.9, 1}),
			caption = "Fraction 1fr (min: 100)",
		},
	)
	chip(
		frac,
		{
			name = "fraction2frBox",
			rect = {0, 0, 10, 10},
			size = yg.Size{width = {2, .Fraction}, max_width = 420},
			padding = pad,
			bg = box_bg({0.2, 0.38, 0.48, 1}),
			border = box_edge({0.4, 0.75, 0.95, 1}),
			caption = "Fraction 2fr (max: 420)",
		},
	)

	insets := yg.widget_make(
		card.ui,
		card,
		{
			name = "insetsContainer",
			rect = {12, 190, 591, 74},
			// sized by the child
			size = yg.Size{padding = {6, 12, 6, 12}},
			background = round_bg(NOTE_BG, 15),
			border = dashed_edge(FRAME_BORDER),
			flex = yg.Flex_Container{gap = 10, align = .Center},
		},
	)
	chip(
		insets,
		{
			name = "insetsChildBox",
			rect = {0, 0, 10, 10},
			size = yg.Size{margin = {4, 14, 4, 14}},
			padding = pad,
			bg = box_bg({0.45, 0.32, 0.15, 1}),
			border = box_edge({0.95, 0.7, 0.3, 1}),
			caption = "Parent Insets (6,12) + Child Margins (4,14)",
			color = BODY_TEXT,
		},
	)
}

@(private = "file")
corner_badge :: proc(
	box: ^yg.Widget,
	name, caption: string,
	anchor: yg.Anchor,
	color: render.Color,
) {
	// sized by its text
	size := yg.Size{padding = {5, 8, 5, 8}}
	yg.widget_make(
		box.ui,
		box,
		{
			name = name,
			rect = {0, 0, 72, 28},
			size = size,
			anchor = anchor,
			background = round_bg(tint_hover(color), 15),
			text = txt(caption, BODY_TEXT),
		},
	)
}

@(private = "file")
build_anchors :: proc(root: ^yg.Widget) {
	card := section_card(
		root,
		"anchorCard",
		"anchorCardTitle",
		{20, 356, 605, 290},
		"3. Anchors & Out-of-Flow Positioning",
	)
	corners := yg.widget_make(
		card.ui,
		card,
		{
			name = "cornerAnchorBox",
			rect = {12, 34, 280, 244},
			background = round_bg(NOTE_BG, 15),
			border = edge(FRAME_BORDER, 1.5),
		},
	)
	label(
		corners,
		"cornerAnchorTitle",
		{10, 95, 260, 18},
		"Corner Anchors Demonstration:",
		HINT_TEXT,
	)
	label(
		corners,
		"cornerAnchorLine1",
		{10, 118, 260, 18},
		"Top-Left, Top-Right,",
		HINT_TEXT,
	)
	label(
		corners,
		"cornerAnchorLine2",
		{10, 138, 260, 18},
		"Bottom-Left, Bottom-Right",
		HINT_TEXT,
	)
	corner_badge(
		corners,
		"topLeftBadge",
		"Top-Left",
		{left = 6, top = 6},
		{0.8, 0.2, 0.2, 1},
	)
	corner_badge(
		corners,
		"topRightBadge",
		"Top-Right",
		{top = 6, right = 6},
		{0.2, 0.7, 0.3, 1},
	)
	corner_badge(
		corners,
		"bottomLeftBadge",
		"Bot-Left",
		{left = 6, bottom = 6},
		{0.2, 0.4, 0.8, 1},
	)
	corner_badge(
		corners,
		"bottomRightBadge",
		"Bot-Right",
		{right = 6, bottom = 6},
		{0.7, 0.5, 0.2, 1},
	)

	box := yg.widget_make(
		card.ui,
		card,
		{
			name = "flexBoxWithAnchor",
			rect = {302, 34, 291, 244},
			background = round_bg(NOTE_BG, 15),
			border = edge(FRAME_BORDER, 1.5),
			flex = yg.Flex_Container{direction = .Column, gap = 8},
		},
	)
	// an auto width, so that the column stretches these
	chip(
		box,
		{
			name = "flexAnchorTitle",
			rect = {0, 0, 10, 28},
			size = yg.Size{height = {28, .Fixed}},
			padding = {4, 8, 4, 8},
			caption = "Flex Flow + Pinned Badge",
			color = HINT_TEXT,
		},
	)
	child :: proc(
		box: ^yg.Widget,
		name, caption: string,
		color: render.Color,
	) {
		size := yg.Size {
			height = {50, .Fixed},
			margin = {0, 8, 0, 8},
		}
		chip(
			box,
			{
				name = name,
				rect = {0, 0, 10, 10},
				size = size,
				padding = {6, 8, 6, 8},
				bg = round_bg(tint_bg(color), 15),
				caption = caption,
			},
		)
	}
	child(
		box,
		"flexAnchorChild1",
		"Flex Child 1 (Main Axis Flow)",
		{0.16, 0.28, 0.42, 1},
	)
	child(
		box,
		"flexAnchorChild2",
		"Flex Child 2 (Main Axis Flow)",
		{0.22, 0.35, 0.28, 1},
	)
	badge := chip(
		box,
		{
			name = "outOfFlowBadge",
			// sized by its text, whatever `rect` says
			size = yg.Size{},
			rect = {0, 0, 108, 28},
			padding = {4, 6, 4, 6},
			bg = round_bg(tint_hover({0.85, 0.3, 0.1, 1}), 6),
			border = edge(tint_line({1, 0.65, 0.4, 1}), 1.5),
			caption = "OUT-OF-FLOW",
		},
	)
	yg.widget_add_anchor(badge, {top = 8, right = 8})
}

@(private = "file")
build_playground :: proc(p: ^Layout_Page, root: ^yg.Widget) {
	card := section_card(
		root,
		"flexPlaygroundCard",
		"flexPlaygroundCardTitle",
		{645, 356, 615, 290},
		"4. Interactive Flexbox Playground (Keys: [D] [W] [J] [A] [G] [V])",
	)
	p.playground = yg.widget_make(
		card.ui,
		card,
		{
			name = "playgroundContainer",
			rect = {12, 34, 591, 244},
			background = round_bg(NOTE_BG, 15),
			border = dashed_edge(FRAME_BORDER),
			flex = yg.Flex_Container{gap = 8},
		},
	)
	box :: proc(
		parent: ^yg.Widget,
		name, caption: string,
		width, height: f32,
		bg, line: render.Color,
	) -> ^yg.Widget {
		return chip(
			parent,
			{
				name = name,
				rect = {0, 0, width, height},
				padding = {6, 8, 6, 8},
				bg = round_bg(tint_bg(bg), 15),
				border = edge(tint_line(line), 2),
				caption = caption,
			},
		)
	}
	box(
		p.playground,
		"playgroundBoxA",
		"Box A (120x48)",
		120,
		48,
		{0.18, 0.35, 0.6, 1},
		{0.4, 0.7, 1, 1},
	)
	p.child2 = box(
		p.playground,
		"playgroundBoxB",
		"Box B [V to hide]",
		140,
		54,
		{0.6, 0.25, 0.35, 1},
		{0.95, 0.5, 0.65, 1},
	)
	box(
		p.playground,
		"playgroundBoxC",
		"Box C (110x44)",
		110,
		44,
		{0.2, 0.5, 0.3, 1},
		{0.45, 0.9, 0.55, 1},
	)
	box(
		p.playground,
		"playgroundBoxD",
		"Box D (130x40)",
		130,
		40,
		{0.45, 0.35, 0.16, 1},
		{0.9, 0.72, 0.35, 1},
	)
	box(
		p.playground,
		"playgroundBoxE",
		"Box E (150x46)",
		150,
		46,
		{0.4, 0.24, 0.55, 1},
		{0.76, 0.55, 0.95, 1},
	)
}
