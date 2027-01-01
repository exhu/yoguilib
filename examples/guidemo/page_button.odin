package main

// Hover buttons animated by one controller, see hover_button.odin.

import "core:fmt"

import yg "../../yoguilib"
import "../../yoguilib/render"

Clicks_Model :: struct {
	using model: yg.Model,
	clicks:      int,
}

Click_Events :: struct {
	count, reset: yg.Event_Id,
}

// The state of both hover button pages: a click counter.
Clicks_Page :: struct {
	using base: Page_Base,
	events:     Click_Events,
	model:      yg.Model_Handle(Clicks_Model),
	reader:     yg.Model_Reader(Clicks_Model),
	counter:    ^yg.Widget,
}

// Registers the events with `prefix` and makes the model of a new page.
clicks_page_new :: proc(
	demo: ^Demo,
	index: int,
	prefix: string,
) -> ^Clicks_Page {
	p := page_new(Clicks_Page, demo, index)
	yg.event_set_register(demo.ui, &p.events, prefix)
	p.model = yg.model_create_shared(&demo.ui.models, Clicks_Model)
	p.reader = yg.handle_reader(p.model)
	return p
}

// Call once the page is built.
clicks_page_push :: proc(p: ^Clicks_Page, root: ^yg.Widget) {
	slot := p.model.model.slot
	page_watch(p.demo, root, clicks_update, p, slot)
	page_push(p, &CLICKS_PROCS, slot)
	clicks_status(p)
}

// The box with the counter of the page.
clicks_hud :: proc(
	p: ^Clicks_Page,
	card: ^yg.Widget,
	name, counter_name, hint_name, hint: string,
) {
	size := yg.size_fixed(570, 110)
	size.padding = yg.insets_vh(12, 16)
	hud := yg.widget_make(
		card.ui,
		card,
		{
			name = name,
			rect = {16, 148, 570, 110},
			size = size,
			background = round_bg(NOTE_BG, 6),
			border = edge(FRAME_BORDER, 1.5),
		},
	)
	p.counter = label(
		hud,
		counter_name,
		{16, 14, 538, 28},
		"Button Action Invocations: 0 clicks",
		POSITIVE_TEXT,
		16,
	)
	label(
		hud,
		hint_name,
		{16, 50, 538, 44},
		hint,
		HINT_TEXT,
		12,
		multiline = true,
	)
}

// A description above the buttons of a card.
card_text :: proc(
	card: ^yg.Widget,
	name: string,
	rect: render.Rect,
	caption: string,
	size: f32 = 13,
) {
	label(card, name, rect, caption, HINT_TEXT, size, multiline = true)
}

@(private = "file")
clicks_status :: proc(p: ^Clicks_Page) {
	demo_page_status(
		p.demo,
		p.index,
		fmt.tprintf("Clicks: %d", yg.handle_get(p.model).clicks),
	)
}

@(private = "file")
clicks_update :: proc(data: rawptr) {
	p := (^Clicks_Page)(data)
	if !yg.reader_changed(&p.reader) {
		return
	}
	yg.widget_update_caption(
		p.counter,
		fmt.tprintf(
			"Button Action Invocations: %d clicks",
			yg.reader_get(p.reader).clicks,
		),
	)
}

@(private = "file", rodata)
CLICKS_PROCS := yg.Controller_Procs {
	handle_event = proc(c: ^yg.Controller, ev: yg.App_Event) -> bool {
		p := (^Clicks_Page)(c.data)
		data, ok := ev.data.(yg.View_Data)
		if !ok ||
		   (data.id != p.events.count && data.id != p.events.reset) {
			return false
		}
		m := yg.handle_edit(p.model)
		m.clicks = m.clicks + 1 if data.id == p.events.count else 0
		yg.handle_commit(p.model)
		return true
	},
	on_models_changed = proc(c: ^yg.Controller) {
		clicks_status((^Clicks_Page)(c.data))
	},
}

button_page_build :: proc(
	demo: ^Demo,
	index: int,
	root: ^yg.Widget,
) -> rawptr {
	p := clicks_page_new(demo, index, "guidemo.button")
	build_fading(p, root)
	build_gradient(p, root)
	build_counter(p, root)
	build_architecture(p, root)
	clicks_page_push(p, root)
	return p
}

button_page_destroy :: page_free

@(private = "file")
build_fading :: proc(p: ^Clicks_Page, root: ^yg.Widget) {
	h := &p.demo.hover
	card := section_card(
		root,
		"buttonFadingCard",
		"buttonFadingCardTitle",
		{20, 68, 605, 280},
		"1. Smooth Color Fading Buttons (Hover & Press Transition)",
	)
	card_text(
		card,
		"fadingDescLabel",
		{16, 36, 570, 36},
		"Hovering transitions background color smoothly via lerp. " +
		"Pressing darkens/highlights to pressed state.",
	)
	row := control_row(card, "fadeBtnRow", {16, 80, 570, 50})
	hover_button_add(
		h,
		row,
		{
			name = "fadeSlateBtn",
			label_name = "fadeSlateBtnLabel",
			caption = "Slate Button",
			width = 140,
			height = 38,
			radius = 6,
		},
		{
			hover_bg = yg.Color_Role.Control_Hover_Bg,
			press_bg = yg.Color_Role.Control_Pressed_Bg,
			action = p.events.count,
		},
	)
	hover_button_add(
		h,
		row,
		{
			name = "fadeEmeraldBtn",
			label_name = "fadeEmeraldBtnLabel",
			caption = "Emerald Confirm Action With Long Truncated " +
			"Caption For Tooltip",
			width = 150,
			height = 38,
			radius = 6,
			bg = tint_bg({0.12, 0.24, 0.18, 1}),
			border = tint_line({0.2, 0.45, 0.3, 1}),
		},
		{
			hover_bg = tint_hover({0.18, 0.55, 0.35, 1}),
			press_bg = tint_press({0.08, 0.35, 0.2, 1}),
			hover_border = tint_line({0.35, 0.85, 0.55, 1}),
			action = p.events.count,
		},
	)
	hover_button_add(
		h,
		row,
		{
			name = "fadeCrimsonBtn",
			label_name = "fadeCrimsonBtnLabel",
			caption = "Crimson Delete",
			width = 140,
			height = 38,
			radius = 6,
			bg = tint_bg({0.26, 0.12, 0.14, 1}),
			border = tint_line({0.48, 0.2, 0.24, 1}),
		},
		{
			hover_bg = tint_hover({0.65, 0.2, 0.25, 1}),
			press_bg = tint_press({0.4, 0.1, 0.15, 1}),
			hover_border = tint_line({0.95, 0.4, 0.45, 1}),
			action = p.events.count,
		},
	)
	note(
		card,
		{
			name = "fadingNoteBox",
			title_name = "fadingNoteTitle",
			body_name = "fadingNoteBody",
			rect = {16, 148, 570, 110},
			title = "Fading Features:",
			body = "- Independent color lerping for background and border\n" +
			"- Dynamic hover progress tracking on enter/leave\n" +
			"- Immediate press feedback on mouse down / up",
		},
	)
}

@(private = "file")
build_gradient :: proc(p: ^Clicks_Page, root: ^yg.Widget) {
	card := section_card(
		root,
		"buttonGradientCard",
		"buttonGradientCardTitle",
		{645, 68, 615, 280},
		"2. Dynamic Gradient Play & Shimmer Wave",
	)
	card_text(
		card,
		"gradientDescLabel",
		{16, 36, 580, 36},
		"Hovering triggers dynamic gradient play with wave oscillation " +
		"sin(phase + cursorX * PI) while cursor is over the button.",
	)
	row := control_row(card, "gradientBtnRow", {16, 80, 580, 50})
	// the colors of the dark theme
	add :: proc(
		p: ^Clicks_Page,
		row: ^yg.Widget,
		name, label_name, caption: string,
		width: f32,
		bg, line, hover, accent, press, hover_line: render.Color,
	) {
		hover_button_add(
			&p.demo.hover,
			row,
			{
				name = name,
				label_name = label_name,
				caption = caption,
				width = width,
				height = 38,
				radius = 6,
				bg = tint_bg(bg),
				border = tint_line(line),
			},
			{
				style = .Gradient_Play,
				hover_bg = tint_hover(hover),
				accent_bg = tint_hover(accent),
				press_bg = tint_press(press),
				hover_border = tint_line(hover_line),
				action = p.events.count,
			},
		)
	}
	add(
		p,
		row,
		"gradCyanBtn",
		"gradCyanBtnLabel",
		"Cyan Wave",
		140,
		{0.1, 0.2, 0.28, 1},
		{0.2, 0.45, 0.65, 1},
		{0.12, 0.42, 0.78, 1},
		{0.15, 0.85, 0.9, 1},
		{0.06, 0.22, 0.42, 1},
		{0.4, 0.9, 1, 1},
	)
	add(
		p,
		row,
		"gradSunsetBtn",
		"gradSunsetBtnLabel",
		"Sunset Glow",
		145,
		{0.26, 0.2, 0.1, 1},
		{0.5, 0.38, 0.18, 1},
		{0.78, 0.35, 0.12, 1},
		{1, 0.82, 0.2, 1},
		{0.45, 0.18, 0.06, 1},
		{1, 0.88, 0.35, 1},
	)
	add(
		p,
		row,
		"gradAuroraBtn",
		"gradAuroraBtnLabel",
		"Purple Aurora",
		145,
		{0.22, 0.12, 0.28, 1},
		{0.42, 0.22, 0.55, 1},
		{0.45, 0.18, 0.75, 1},
		{0.92, 0.3, 0.75, 1},
		{0.28, 0.1, 0.42, 1},
		{0.9, 0.55, 1, 1},
	)
	note(
		card,
		{
			name = "gradientNoteBox",
			title_name = "gradientNoteTitle",
			body_name = "gradientNoteBody",
			rect = {16, 148, 580, 110},
			title = "Gradient Play Features:",
			body = "- Continuous wave oscillation at display rate while " +
			"hovered\n- Highlight position tracking the mouse cursor X " +
			"coordinate\n- Reverts cleanly to idle (0% CPU) when cursor " +
			"leaves",
		},
	)
}

@(private = "file")
build_counter :: proc(p: ^Clicks_Page, root: ^yg.Widget) {
	h := &p.demo.hover
	card := section_card(
		root,
		"buttonCounterCard",
		"buttonCounterCardTitle",
		{20, 360, 605, 280},
		"3. Interactive Action Button & Click Counter",
	)
	card_text(
		card,
		"counterDescLabel",
		{16, 36, 570, 36},
		"Clicking the action button sends an event through the Ui. The " +
		"page controller takes it and updates the model.",
	)
	row := control_row(card, "actionBtnRow", {16, 80, 570, 50})
	hover_button_add(
		h,
		row,
		{
			name = "incrementBtn",
			label_name = "incrementBtnLabel",
			caption = "+ Click Increment",
			width = 180,
			height = 42,
			radius = 8,
			bg = tint_bg({0.15, 0.3, 0.55, 1}),
			border = tint_line({0.3, 0.55, 0.95, 1}),
			border_width = 1.5,
		},
		{
			hover_bg = tint_hover({0.25, 0.45, 0.8, 1}),
			press_bg = tint_press({0.1, 0.22, 0.45, 1}),
			hover_border = tint_line({0.6, 0.85, 1, 1}),
			action = p.events.count,
		},
	)
	hover_button_add(
		h,
		row,
		{
			name = "resetCounterBtn",
			label_name = "resetCounterBtnLabel",
			caption = "Reset Counter",
			width = 140,
			height = 42,
			radius = 8,
		},
		{
			hover_bg = yg.Color_Role.Control_Hover_Bg,
			press_bg = yg.Color_Role.Control_Pressed_Bg,
			action = p.events.reset,
		},
	)
	clicks_hud(
		p,
		card,
		"counterHudBox",
		"counterLabel",
		"counterHintLabel",
		"Each button press-release sequence sends a view action event " +
		"which the page controller applies to its model.",
	)
}

@(private = "file")
build_architecture :: proc(p: ^Clicks_Page, root: ^yg.Widget) {
	h := &p.demo.hover
	card := section_card(
		root,
		"buttonArchCard",
		"buttonArchCardTitle",
		{645, 360, 615, 280},
		"4. Architecture: View & Mouse Event Encapsulation",
	)
	card_text(
		card,
		"buttonArchDescLabel",
		{16, 36, 580, 50},
		"A button instance consists of an empty root widget with a view " +
		"and a visual child with mouse events. A single controller " +
		"services all buttons.",
		12,
	)
	row := control_row(card, "pillBtnRow", {16, 92, 580, 48})
	hover_button_add(
		h,
		row,
		{
			name = "pillFadeBtn",
			label_name = "pillFadeBtnLabel",
			caption = "Pill Button (r=18)",
			width = 170,
			height = 36,
			radius = 18,
			bg = tint_bg({0.22, 0.16, 0.32, 1}),
			border = tint_line({0.45, 0.32, 0.65, 1}),
			border_width = 1.5,
		},
		{
			hover_bg = tint_hover({0.4, 0.28, 0.6, 1}),
			press_bg = tint_press({0.18, 0.12, 0.26, 1}),
			hover_border = tint_line({0.75, 0.55, 1, 1}),
			action = p.events.count,
		},
	)
	hover_button_add(
		h,
		row,
		{
			name = "pillWaveBtn",
			label_name = "pillWaveBtnLabel",
			caption = "Pill Wave (r=18)",
			width = 170,
			height = 36,
			radius = 18,
			bg = tint_bg({0.14, 0.26, 0.24, 1}),
			border = tint_line({0.28, 0.55, 0.5, 1}),
			border_width = 1.5,
		},
		{
			style = .Gradient_Play,
			hover_bg = tint_hover({0.15, 0.5, 0.35, 1}),
			accent_bg = tint_hover({0.25, 0.92, 0.65, 1}),
			press_bg = tint_press({0.08, 0.3, 0.2, 1}),
			hover_border = tint_line({0.45, 0.98, 0.75, 1}),
			action = p.events.count,
		},
	)
	note(
		card,
		{
			name = "buttonArchBox",
			title_name = "buttonArchTitle",
			body_name = "buttonArchBody",
			rect = {16, 148, 580, 110},
			title = "Event Bubbling Chain:",
			title_height = 18,
			body = "1. Child mouse events: enter/leave/down/up\n" +
			"2. The input system passes each up to the nearest view\n" +
			"3. The view renames the id and becomes its view_widget\n" +
			"4. A non-modal controller animates the matching button",
			body_size = 11.5,
		},
	)
}
