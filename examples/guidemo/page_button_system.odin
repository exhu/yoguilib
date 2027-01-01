package main

// Hover colors of `controls.button` and the custom `Shimmer_System`.

import yg "../../yoguilib"
import "../../yoguilib/render"

button_system_page_build :: proc(
	demo: ^Demo,
	index: int,
	root: ^yg.Widget,
) -> rawptr {
	p := clicks_page_new(demo, index, "guidemo.buttonSystem")
	build_fading(p, root)
	build_gradient(p, root)
	build_counter(p, root)
	build_architecture(p, root)
	clicks_page_push(p, root)
	return p
}

button_system_page_destroy :: page_free

// A button with a fixed size, hover colors and a caption tooltip. The colors
// are those of the dark theme.
@(private = "file")
Colored :: struct {
	name, caption:              string,
	width, height, radius:      f32,
	border_width:               f32,
	bg, line:                   render.Color,
	hover, hover_line, pressed: render.Color,
	action:                     yg.Event_Id,
}

@(private = "file")
colored_button :: proc(row: ^yg.Widget, c: Colored) -> ^yg.Widget {
	return tint_button(
		row,
		{
			name = c.name,
			caption = c.caption,
			width = c.width,
			height = c.height,
			radius = c.radius,
			border_width = c.border_width,
			bg = tint_bg(c.bg),
			border = tint_line(c.line),
			hover_bg = tint_hover(c.hover),
			hover_border = tint_line(c.hover_line),
			press_bg = tint_press(c.pressed),
			press_border = tint_line(c.hover_line),
			action = c.action,
			tooltip = true,
		},
	)
}

// Adds the wave from the hover color to `accent`.
@(private = "file")
wave :: proc(p: ^Clicks_Page, w: ^yg.Widget, accent: render.Color) {
	shimmer_attach(
		p.demo.shimmer,
		w,
		w.state_look.style.hovered.bg,
		tint_hover(accent),
	)
}

@(private = "file")
build_fading :: proc(p: ^Clicks_Page, root: ^yg.Widget) {
	card := section_card(
		root,
		"sysFadingCard",
		"sysFadingCardTitle",
		{20, 68, 605, 280},
		"1. System-Driven Smooth Color Fading (Hover & Press Transition)",
	)
	card_text(
		card,
		"sysFadingDescLabel",
		{16, 36, 570, 36},
		"Button_Desc.hover makes a button fade while hovered. No button " +
		"registration or wrapper view required.",
	)
	row := control_row(card, "sysFadeBtnRow", {16, 80, 570, 50})
	tint_button(
		row,
		{
			name = "sysFadeSlateBtn",
			caption = "Slate Button",
			width = 140,
			height = 38,
			action = p.events.count,
			tooltip = true,
		},
	)
	colored_button(
		row,
		{
			name = "sysFadeEmeraldBtn",
			caption = "Emerald Confirm Action With Long Truncated Caption " +
			"For Tooltip",
			width = 150,
			height = 38,
			bg = {0.12, 0.24, 0.18, 1},
			line = {0.2, 0.45, 0.3, 1},
			hover = {0.18, 0.55, 0.35, 1},
			hover_line = {0.35, 0.85, 0.55, 1},
			pressed = {0.08, 0.35, 0.2, 1},
			action = p.events.count,
		},
	)
	colored_button(
		row,
		{
			name = "sysFadeCrimsonBtn",
			caption = "Crimson Delete",
			width = 140,
			height = 38,
			bg = {0.26, 0.12, 0.14, 1},
			line = {0.48, 0.2, 0.24, 1},
			hover = {0.65, 0.2, 0.25, 1},
			hover_line = {0.95, 0.4, 0.45, 1},
			pressed = {0.4, 0.1, 0.15, 1},
			action = p.events.count,
		},
	)
	note(
		card,
		{
			name = "sysFadingNoteBox",
			title_name = "sysFadingNoteTitle",
			body_name = "sysFadingNoteBody",
			rect = {16, 148, 570, 110},
			title = "Widget System Advantages:",
			body = "- Single widget built from generic components\n" +
			"- The state look system pulls hover and press state\n" +
			"- Display-rate transitions, 0% CPU when animations settle",
		},
	)
}

@(private = "file")
build_gradient :: proc(p: ^Clicks_Page, root: ^yg.Widget) {
	card := section_card(
		root,
		"sysGradientCard",
		"sysGradientCardTitle",
		{645, 68, 615, 280},
		"2. System Dynamic Gradient Play & Shimmer Wave",
	)
	card_text(
		card,
		"sysGradientDescLabel",
		{16, 36, 580, 36},
		"The custom Shimmer_System of guidemo moves the hover color of " +
		"the state look, shifted by the cursor position.",
	)
	row := control_row(card, "sysGradientBtnRow", {16, 80, 580, 50})
	cyan := colored_button(
		row,
		{
			name = "sysGradCyanBtn",
			caption = "Cyan Wave",
			width = 140,
			height = 38,
			bg = {0.1, 0.2, 0.28, 1},
			line = {0.2, 0.45, 0.65, 1},
			hover = {0.12, 0.42, 0.78, 1},
			hover_line = {0.4, 0.9, 1, 1},
			pressed = {0.06, 0.22, 0.42, 1},
			action = p.events.count,
		},
	)
	wave(p, cyan, {0.15, 0.85, 0.9, 1})
	sunset := colored_button(
		row,
		{
			name = "sysGradSunsetBtn",
			caption = "Sunset Glow",
			width = 145,
			height = 38,
			bg = {0.26, 0.2, 0.1, 1},
			line = {0.5, 0.38, 0.18, 1},
			hover = {0.78, 0.35, 0.12, 1},
			hover_line = {1, 0.88, 0.35, 1},
			pressed = {0.45, 0.18, 0.06, 1},
			action = p.events.count,
		},
	)
	wave(p, sunset, {1, 0.82, 0.2, 1})
	aurora := colored_button(
		row,
		{
			name = "sysGradAuroraBtn",
			caption = "Purple Aurora",
			width = 145,
			height = 38,
			bg = {0.22, 0.12, 0.28, 1},
			line = {0.42, 0.22, 0.55, 1},
			hover = {0.45, 0.18, 0.75, 1},
			hover_line = {0.9, 0.55, 1, 1},
			pressed = {0.28, 0.1, 0.42, 1},
			action = p.events.count,
		},
	)
	wave(p, aurora, {0.92, 0.3, 0.75, 1})
	note(
		card,
		{
			name = "sysGradientNoteBox",
			title_name = "sysGradientNoteTitle",
			body_name = "sysGradientNoteBody",
			rect = {16, 148, 580, 110},
			title = "Gradient Wave Features:",
			body = "- Continuous wave oscillation at display rate while " +
			"hovered\n- The state look keeps painting, fading and " +
			"pressing the button\n- The timer stops when the cursor departs",
		},
	)
}

@(private = "file")
build_counter :: proc(p: ^Clicks_Page, root: ^yg.Widget) {
	card := section_card(
		root,
		"sysCounterCard",
		"sysCounterCardTitle",
		{20, 360, 605, 280},
		"3. Interactive Action Button & Click Counter",
	)
	card_text(
		card,
		"sysCounterDescLabel",
		{16, 36, 570, 36},
		"Clicking the action button sends an event through the Ui. The " +
		"page controller takes it and updates the model.",
	)
	row := control_row(card, "sysActionBtnRow", {16, 80, 570, 50})
	colored_button(
		row,
		{
			name = "sysIncrementBtn",
			caption = "+ Click Increment",
			width = 180,
			height = 42,
			radius = 8,
			border_width = 1.5,
			bg = {0.15, 0.3, 0.55, 1},
			line = {0.3, 0.55, 0.95, 1},
			hover = {0.25, 0.45, 0.8, 1},
			hover_line = {0.6, 0.85, 1, 1},
			pressed = {0.1, 0.22, 0.45, 1},
			action = p.events.count,
		},
	)
	tint_button(
		row,
		{
			name = "sysResetCounterBtn",
			caption = "Reset Counter",
			width = 140,
			height = 42,
			radius = 8,
			action = p.events.reset,
			tooltip = true,
		},
	)
	clicks_hud(
		p,
		card,
		"sysCounterHudBox",
		"sysCounterLabel",
		"sysCounterHintLabel",
		"The press action sends the event on button release or " +
		"Enter/Space; the page controller updates the model.",
	)
}

@(private = "file")
build_architecture :: proc(p: ^Clicks_Page, root: ^yg.Widget) {
	card := section_card(
		root,
		"sysArchCard",
		"sysArchCardTitle",
		{645, 360, 615, 280},
		"4. Architecture: Widget Systems & Components",
	)
	card_text(
		card,
		"sysArchDescLabel",
		{16, 36, 580, 50},
		"A button is a single widget with a press action, press state, " +
		"hover state and state look. Built-in systems handle them; an " +
		"application adds its own effects with a widget system.",
		12,
	)
	row := control_row(card, "sysPillBtnRow", {16, 92, 580, 48})
	colored_button(
		row,
		{
			name = "sysPillFadeBtn",
			caption = "Pill Button (r=18)",
			width = 170,
			height = 36,
			radius = 18,
			border_width = 1.5,
			bg = {0.22, 0.16, 0.32, 1},
			line = {0.45, 0.32, 0.65, 1},
			hover = {0.4, 0.28, 0.6, 1},
			hover_line = {0.75, 0.55, 1, 1},
			pressed = {0.18, 0.12, 0.26, 1},
			action = p.events.count,
		},
	)
	pill := colored_button(
		row,
		{
			name = "sysPillWaveBtn",
			caption = "Pill Wave (r=18)",
			width = 170,
			height = 36,
			radius = 18,
			border_width = 1.5,
			bg = {0.14, 0.26, 0.24, 1},
			line = {0.28, 0.55, 0.5, 1},
			hover = {0.15, 0.5, 0.35, 1},
			hover_line = {0.45, 0.98, 0.75, 1},
			pressed = {0.08, 0.3, 0.2, 1},
			action = p.events.count,
		},
	)
	wave(p, pill, {0.25, 0.92, 0.65, 1})
	note(
		card,
		{
			name = "sysArchBox",
			title_name = "sysArchTitle",
			body_name = "sysArchBody",
			rect = {16, 148, 580, 110},
			title = "Widget System Pipeline Flow:",
			title_height = 18,
			body = "1. Events: the input system sets hover and press state\n" +
			"2. Update: the state look system fades colors\n" +
			"3. Layout: geometry is recalculated if needed\n" +
			"4. Render: the painter draws widgets to the window",
			body_size = 11.5,
		},
	)
}
