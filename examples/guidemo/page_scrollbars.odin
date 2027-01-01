package main

// Horizontal and vertical scrollbars: a 2D viewport, report modes and a
// playground with a mutable model.

import "core:fmt"

import yg "../../yoguilib"
import "../../yoguilib/controls"
import "../../yoguilib/render"

// A reported scrollbar: its last value and the number of reports.
Reported :: struct {
	value: i64,
	count: int,
}

Scrollbars_Model :: struct {
	using model:      yg.Model,
	h_scroll:         i64,
	v_scroll:         i64,
	live:             Reported,
	release:          Reported,
	jump:             Reported,
	playground_value: i64,
	playground_width: f32,
}

// Registered with the prefix "guidemo.scrollbars".
Scrollbars_Events :: struct {
	horiz, vert, live, release:   yg.View_Event(controls.Scroll_Pos),
	jump, playground:             yg.View_Event(controls.Scroll_Pos),
	vis_dec, vis_inc, range:      yg.Event_Id,
	narrow, widen, reset:         yg.Event_Id,
}

PLAYGROUND_DEFAULT_WIDTH :: 570
PLAYGROUND_MIN_WIDTH :: 260
PLAYGROUND_WIDTH_STEP :: 75

Scrollbars_Page :: struct {
	using base:        Page_Base,
	events:            Scrollbars_Events,
	model:             yg.Model_Handle(Scrollbars_Model),
	reader:            yg.Model_Reader(Scrollbars_Model),
	playground:        yg.Model_Handle(controls.Scrollbar_Model),
	playground_reader: yg.Model_Reader(controls.Scrollbar_Model),
	viewport:          ^yg.Widget,
	viewport_status:   ^yg.Widget,
	live_status:       ^yg.Widget,
	release_status:    ^yg.Widget,
	jump_status:       ^yg.Widget,
	playground_bar:    ^yg.Widget,
	playground_status: ^yg.Widget,
}

@(private = "file")
bar_model :: proc(
	demo: ^Demo,
	most, visible, step: i64,
	value: i64 = 0,
) -> yg.Model_Handle(controls.Scrollbar_Model) {
	h := yg.model_create_shared(&demo.ui.models, controls.Scrollbar_Model)
	controls.scrollbar_model_set(h.model, 0, most, visible, step, value)
	return h
}

scrollbars_page_build :: proc(
	demo: ^Demo,
	index: int,
	root: ^yg.Widget,
) -> rawptr {
	p := page_new(Scrollbars_Page, demo, index)
	yg.event_set_register(demo.ui, &p.events, "guidemo.scrollbars")
	p.model = yg.model_create_shared(&demo.ui.models, Scrollbars_Model)
	m := p.model.model
	m.live.value = 250
	m.release.value = 250
	m.jump.value = 250
	m.playground_value = 200
	m.playground_width = PLAYGROUND_DEFAULT_WIDTH
	p.reader = yg.handle_reader(p.model)
	p.playground = bar_model(demo, 1000, 200, 50, 200)
	p.playground_reader = yg.handle_reader(p.playground)

	build_viewport(p, root)
	build_reporting(p, root)
	build_playground(p, root)
	build_architecture(root)

	slot, bar_slot := m.slot, p.playground.model.slot
	page_watch(demo, root, scrollbars_update, p, slot, bar_slot)
	page_push(p, &SCROLLBARS_PROCS, slot, bar_slot)
	scrollbars_status(p)
	return p
}

scrollbars_page_destroy :: page_free

@(private = "file")
scrollbars_status :: proc(p: ^Scrollbars_Page) {
	m := yg.handle_get(p.model)
	demo_page_status(
		p.demo,
		p.index,
		fmt.tprintf(
			"Viewport: (%d,%d) | Live: %d (%d) | Rel: %d (%d)",
			m.h_scroll,
			m.v_scroll,
			m.live.value,
			m.live.count,
			m.release.value,
			m.release.count,
		),
	)
}

@(private = "file")
viewport_text :: proc(m: ^Scrollbars_Model) -> string {
	return fmt.tprintf(
		"Offset: (%d, %d) | Content: 1080x540 | Viewport: 538x176",
		m.h_scroll,
		m.v_scroll,
	)
}

@(private = "file")
reported_text :: proc(mode: string, r: Reported) -> string {
	return fmt.tprintf("%s | Value: %d | Events: %d", mode, r.value, r.count)
}

LIVE_MODE :: "Live (report_on_release=false)"
RELEASE_MODE :: "On-Release (report_on_release=true)"
JUMP_MODE :: "Jump (track_click=Jump)"

@(private = "file")
playground_text :: proc(
	bar: ^controls.Scrollbar_Model,
	value: i64,
	width: f32,
) -> string {
	ratio := f64(bar.visible_size) / f64(bar.max - bar.min + bar.visible_size)
	return fmt.tprintf(
		"Value: %d | Range: [%d..%d] | VisibleSize: %d\n" +
		"Container Width: %.0fpx | Thumb Ratio: %.1f%% (min 20px)",
		value,
		bar.min,
		bar.max,
		bar.visible_size,
		width,
		ratio * 100,
	)
}

@(private = "file")
scrollbars_update :: proc(data: rawptr) {
	p := (^Scrollbars_Page)(data)
	page_changed := yg.reader_changed(&p.reader)
	bar_changed := yg.reader_changed(&p.playground_reader)
	if !page_changed && !bar_changed {
		return
	}
	m := yg.reader_get(p.reader)
	offset := render.Point{f32(m.h_scroll), f32(m.v_scroll)}
	if p.viewport.scroll.offset != offset {
		p.viewport.scroll.offset = offset
		yg.widget_update(p.viewport, .Layout)
	}
	yg.widget_update_caption(p.viewport_status, viewport_text(m))
	yg.widget_update_caption(
		p.live_status,
		reported_text(LIVE_MODE, m.live),
	)
	yg.widget_update_caption(
		p.release_status,
		reported_text(RELEASE_MODE, m.release),
	)
	yg.widget_update_caption(
		p.jump_status,
		reported_text(JUMP_MODE, m.jump),
	)
	w := p.playground_bar
	if w.rect.width != m.playground_width {
		w.size.width = {m.playground_width, .Fixed}
		w.rect.width = m.playground_width
		yg.widget_update(w, .Layout)
	}
	yg.widget_update_caption(
		p.playground_status,
		playground_text(
			yg.reader_get(p.playground_reader),
			m.playground_value,
			m.playground_width,
		),
	)
}

// Applies a button of the playground to its model and width.
@(private = "file")
playground_mutate :: proc(p: ^Scrollbars_Page, id: yg.Event_Id) -> bool {
	e := &p.events
	width := yg.handle_get(p.model).playground_width
	switch id {
	case e.reset:
		// commits by itself
		controls.scrollbar_model_set(
			yg.handle_get(p.playground),
			0,
			1000,
			200,
			50,
			200,
		)
		m := yg.handle_edit(p.model)
		m.playground_value = 200
		m.playground_width = PLAYGROUND_DEFAULT_WIDTH
		yg.handle_commit(p.model)
	case e.vis_dec, e.vis_inc, e.range:
		bar := yg.handle_edit(p.playground)
		visible := bar.visible_size
		switch {
		case id == e.vis_dec && visible > 20:
			visible = visible / 2 if visible > 100 else 20
		case id == e.vis_inc && visible < 1000:
			visible = visible * 2 if visible < 500 else 1000
		}
		bar.visible_size = visible
		if id == e.range {
			bar.max = 10000 if bar.max <= 1000 else 1000
			bar.value = min(bar.value, bar.max)
		}
		value := bar.value
		yg.handle_commit(p.playground)
		if id == e.range {
			m := yg.handle_edit(p.model)
			m.playground_value = value
			yg.handle_commit(p.model)
		}
	case e.narrow, e.widen:
		step: f32 = PLAYGROUND_WIDTH_STEP
		m := yg.handle_edit(p.model)
		m.playground_width = clamp(
			width + (step if id == e.widen else -step),
			PLAYGROUND_MIN_WIDTH,
			PLAYGROUND_DEFAULT_WIDTH,
		)
		yg.handle_commit(p.model)
	case:
		return false
	}
	return true
}

@(private = "file", rodata)
SCROLLBARS_PROCS := yg.Controller_Procs {
	handle_event = proc(c: ^yg.Controller, ev: yg.App_Event) -> bool {
		p := (^Scrollbars_Page)(c.data)
		data, ok := ev.data.(yg.View_Data)
		if !ok {
			return false
		}
		e := &p.events
		switch data.id {
		case e.horiz.id,
		     e.vert.id,
		     e.live.id,
		     e.release.id,
		     e.jump.id,
		     e.playground.id:
			scroll, _ := yg.payload_get(data.payload, controls.Scroll_Pos)
			offset := scroll.offset
			m := yg.handle_edit(p.model)
			report :: proc(r: ^Reported, value: i64) {
				r.value = value
				r.count += 1
			}
			switch data.id {
			case e.horiz.id:
				m.h_scroll = offset
			case e.vert.id:
				m.v_scroll = offset
			case e.live.id:
				report(&m.live, offset)
			case e.release.id:
				report(&m.release, offset)
			case e.jump.id:
				report(&m.jump, offset)
			case:
				m.playground_value = offset
			}
			yg.handle_commit(p.model)
			return true
		}
		return playground_mutate(p, data.id)
	},
	on_models_changed = proc(c: ^yg.Controller) {
		scrollbars_status((^Scrollbars_Page)(c.data))
	},
}

@(private = "file")
build_viewport :: proc(p: ^Scrollbars_Page, root: ^yg.Widget) {
	card := section_card(
		root,
		"sbViewportCard",
		"sbViewportCardTitle",
		{20, 68, 605, 280},
		"1. 2D Scrollable Viewport (Horizontal + Vertical Scrollbars)",
	)
	p.viewport = yg.widget_make(
		card.ui,
		card,
		{
			name = "sbViewportArea",
			rect = {16, 40, 540, 178},
			background = round_bg(NOTE_BG, 6),
			border = edge(FRAME_BORDER),
		},
	)
	yg.widget_add_scroll(p.viewport)
	build_grid(p.viewport)

	controls.scrollbar(
		card.ui,
		card,
		{
			name = "sbViewportVBar",
			model = bar_model(p.demo, 364, 176, 24).model,
			event = p.events.vert.id,
			direction = .Column,
			rect = {564, 40, 22, 178},
		},
	)
	controls.scrollbar(
		card.ui,
		card,
		{
			name = "sbViewportHBar",
			model = bar_model(p.demo, 542, 538, 36).model,
			event = p.events.horiz.id,
			direction = .Row,
			rect = {16, 224, 540, 22},
		},
	)
	p.viewport_status = label(
		card,
		"sbViewportStatusLabel",
		{16, 252, 570, 20},
		viewport_text(p.model.model),
		HIGHLIGHT_TEXT,
		12,
	)
}

// The names of the grid rows and cells, which widgets borrow.
@(private = "file", rodata)
ROW_NAMES := [5]string {
	"sbGridRow0",
	"sbGridRow1",
	"sbGridRow2",
	"sbGridRow3",
	"sbGridRow4",
}

@(private = "file")
build_grid :: proc(parent: ^yg.Widget) {
	size := yg.size_fixed(1080, 540)
	size.padding = yg.insets_all(12)
	content := yg.widget_make(
		parent.ui,
		parent,
		{
			name = "sbGridContent",
			rect = {0, 0, 1080, 540},
			size = size,
			flex = yg.Flex_Container{direction = .Column, gap = 10},
		},
	)
	row_colors := [5]render.Color {
		{0.16, 0.28, 0.48, 1},
		{0.14, 0.38, 0.32, 1},
		{0.36, 0.24, 0.44, 1},
		{0.42, 0.28, 0.16, 1},
		{0.22, 0.3, 0.4, 1},
	}
	for color, r in row_colors {
		row := yg.widget_make(
			content.ui,
			content,
			{
				name = ROW_NAMES[r],
				rect = {0, 0, 1056, 94},
				size = yg.size_fixed(1056, 94),
				flex = yg.Flex_Container{gap = 10},
			},
		)
		for c in 0 ..< 6 {
			yg.widget_make(
				row.ui,
				row,
				{
					name = "sbGridCell",
					rect = {0, 0, 166, 94},
					size = yg.size_fixed(166, 94),
					background = round_bg(tint_bg(color), 6),
					border = edge(tint_line({0.42, 0.5, 0.64, 1})),
					// copied by the widget
					text = txt(
						fmt.tprintf("Track %d\nSeg %d", r + 1, c + 1),
						BODY_TEXT,
						13,
						multiline = true,
						alignment = .Center,
					),
				},
			)
		}
	}
}

@(private = "file")
thumb_style :: proc(
	bg, line, drag_bg, drag_line: render.Color,
) -> controls.Scrollbar_Style {
	style := controls.scrollbar_style_default()
	style.thumb.bg = tint_hover(bg)
	style.thumb.border = tint_line(line)
	style.thumb_drag.bg = tint_press(drag_bg)
	style.thumb_drag.border = tint_line(drag_line)
	return style
}

@(private = "file")
build_reporting :: proc(p: ^Scrollbars_Page, root: ^yg.Widget) {
	card := section_card(
		root,
		"sbReportingCard",
		"sbReportingCardTitle",
		{645, 68, 615, 280},
		"2. Live, On-Release, Jump Reporting (Drag Outside Bounds)",
	)
	bar :: proc(
		card: ^yg.Widget,
		name: string,
		y: f32,
		model: ^controls.Scrollbar_Model,
		event: yg.Event_Id,
		style: Maybe(controls.Scrollbar_Style) = nil,
	) {
		controls.scrollbar(
			card.ui,
			card,
			{
				name = name,
				model = model,
				event = event,
				style = style,
				direction = .Row,
				rect = {16, y, 580, 24},
			},
		)
	}
	p.live_status = label(
		card,
		"sbLiveStatusLabel",
		{16, 36, 580, 20},
		reported_text(LIVE_MODE, p.model.model.live),
		POSITIVE_TEXT,
		13,
	)
	live := bar_model(p.demo, 1000, 150, 25, 250)
	bar(card, "sbLiveBar", 58, live.model, p.events.live.id)

	p.release_status = label(
		card,
		"sbReleaseStatusLabel",
		{16, 88, 580, 20},
		reported_text(RELEASE_MODE, p.model.model.release),
		HIGHLIGHT_TEXT,
		13,
	)
	release := bar_model(p.demo, 1000, 150, 25, 250)
	release.model.report_on_release = true
	amber := thumb_style(
		{0.66, 0.46, 0.18, 1},
		{0.92, 0.7, 0.32, 1},
		{0.84, 0.6, 0.24, 1},
		{1, 0.85, 0.45, 1},
	)
	bar(
		card,
		"sbReleaseBar",
		110,
		release.model,
		p.events.release.id,
		amber,
	)

	p.jump_status = label(
		card,
		"sbJumpStatusLabel",
		{16, 140, 580, 20},
		reported_text(JUMP_MODE, p.model.model.jump),
		tint_text({0.55, 0.8, 0.98, 1}),
		13,
	)
	jump := bar_model(p.demo, 1000, 150, 25, 250)
	jump.model.track_click = .Jump
	bar(card, "sbJumpBar", 162, jump.model, p.events.jump.id)

	info := note_box(card, "sbReportingInfoBox", {16, 196, 583, 76})
	label(
		info,
		"sbReportingInfoBody",
		{12, 6, 559, 66},
		"- Dragging the thumb captures the mouse cursor\n" +
		"- Live bar emits position events continuously while dragging\n" +
		"- On-Release bar moves the thumb, emitting once on release\n" +
		"- Jump bar centres the thumb on a track click, then scrubs",
		HINT_TEXT,
		12,
		multiline = true,
	)
}

// The colors are those of the dark theme.
@(private = "file")
playground_button :: proc(
	row: ^yg.Widget,
	name, caption: string,
	width: f32,
	action: yg.Event_Id,
	bg, hover, line: render.Color,
) {
	border := tint_line(line)
	press := render.Color{hover.r * 0.6, hover.g * 0.6, hover.b * 0.6, 1}
	tint_button(
		row,
		{
			name = name,
			caption = caption,
			width = width,
			height = 34,
			bg = tint_bg(bg),
			border = border,
			hover_bg = tint_hover(hover),
			hover_border = border,
			press_bg = tint_press(press),
			press_border = border,
			action = action,
		},
	)
}

@(private = "file")
build_playground :: proc(p: ^Scrollbars_Page, root: ^yg.Widget) {
	card := section_card(
		root,
		"sbPlaygroundCard",
		"sbPlaygroundCardTitle",
		{20, 360, 605, 284},
		"3. Resizable Geometry & Dynamic Scrollbar_Model Playground",
	)
	label(
		card,
		"sbPlaygroundDesc",
		{16, 36, 570, 20},
		"Resize container or mutate visible_size/max; thumb clamps >= 20px.",
		HINT_TEXT,
		12,
	)
	p.playground_bar = controls.scrollbar(
		card.ui,
		card,
		{
			name = "sbPlaygroundBar",
			model = p.playground.model,
			event = p.events.playground.id,
			direction = .Row,
			style = thumb_style(
				{0.18, 0.5, 0.36, 1},
				{0.35, 0.8, 0.58, 1},
				{0.26, 0.68, 0.48, 1},
				{0.5, 0.95, 0.72, 1},
			),
			rect = {16, 66, PLAYGROUND_DEFAULT_WIDTH, 24},
		},
	)

	row := control_row(card, "sbPlaygroundBtnRow", {16, 106, 573, 40}, 8)
	e := &p.events
	playground_button(
		row,
		"sbVisDecBtn",
		"- Vis",
		76,
		e.vis_dec,
		{0.24, 0.14, 0.16, 1},
		{0.65, 0.24, 0.28, 1},
		{0.95, 0.45, 0.5, 1},
	)
	playground_button(
		row,
		"sbVisIncBtn",
		"+ Vis",
		76,
		e.vis_inc,
		{0.14, 0.24, 0.18, 1},
		{0.22, 0.56, 0.36, 1},
		{0.4, 0.88, 0.6, 1},
	)
	playground_button(
		row,
		"sbRangeBtn",
		"Max 1K/10K",
		110,
		e.range,
		{0.16, 0.2, 0.28, 1},
		{0.28, 0.44, 0.75, 1},
		{0.5, 0.72, 1, 1},
	)
	playground_button(
		row,
		"sbNarrowBtn",
		"- Narrow",
		95,
		e.narrow,
		{0.24, 0.18, 0.1, 1},
		{0.55, 0.4, 0.18, 1},
		{0.85, 0.65, 0.35, 1},
	)
	playground_button(
		row,
		"sbWidenBtn",
		"+ Widen",
		95,
		e.widen,
		{0.18, 0.14, 0.26, 1},
		{0.35, 0.3, 0.55, 1},
		{0.65, 0.55, 0.9, 1},
	)
	playground_button(
		row,
		"sbResetBtn",
		"Reset",
		78,
		e.reset,
		{0.18, 0.2, 0.25, 1},
		{0.32, 0.38, 0.48, 1},
		{0.55, 0.65, 0.8, 1},
	)

	info := note_box(card, "sbPlaygroundInfoBox", {16, 160, 573, 108})
	p.playground_status = label(
		info,
		"sbPlaygroundStatusLabel",
		{12, 10, 549, 44},
		playground_text(p.playground.model, 200, PLAYGROUND_DEFAULT_WIDTH),
		POSITIVE_TEXT,
		13,
		multiline = true,
	)
	label(
		info,
		"sbPlaygroundHelp",
		{12, 58, 549, 42},
		"- Click the track on either side of the thumb to page by " +
		"visible_size\n- Click < or > to step +/- 50 (disabled at bounds)",
		HINT_TEXT,
		12,
		multiline = true,
	)
}

@(private = "file")
build_architecture :: proc(root: ^yg.Widget) {
	card := section_card(
		root,
		"sbArchCard",
		"sbArchCardTitle",
		{645, 360, 615, 284},
		"4. Scrollbar Architecture, Drag Capture & Event Pipeline",
	)
	box := note_box(card, "sbArchBox", {16, 40, 583, 224})
	label(
		box,
		"sbArchTitle",
		{14, 12, 555, 22},
		"Composite Tree, Drag Capture & Model Synchronization:",
		tint_text({0.45, 0.8, 1, 1}),
		13,
	)
	label(
		box,
		"sbArchBody",
		{14, 40, 555, 172},
		"1. Tree: flex root (view) with a dec button, the track and an\n" +
		"   inc button; the track holds the thumb (mouse drag).\n" +
		"2. Drag capture: the input system keeps the pressed widget and\n" +
		"   captures the cursor while cursor_capture is set.\n" +
		"3. Sizing: thumb ratio = visible_size / (max - min +\n" +
		"   visible_size), at least 20px, recalculated on resize.\n" +
		"4. Control: the scrollbar system turns clicks and drags into\n" +
		"   Scrollbar_Model updates and position events.",
		HINT_TEXT,
		12,
		multiline = true,
	)
}
