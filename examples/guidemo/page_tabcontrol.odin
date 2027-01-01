package main

// Reusable tab controls: a tabbed panel, mutable tabs and vertical tabs.

import "core:fmt"

import yg "../../yoguilib"
import "../../yoguilib/controls"
import "../../yoguilib/render"

Tabcontrol_Model :: struct {
	using model:      yg.Model,
	sub_tab:          int,
	vertical_tab:     int,
	dynamic_tab:      int,
	dynamic_count:    int,
	viewport_width:   f32,
	// A name of the event registry or a literal.
	last_event:       string,
	last_event_index: int,
}

// Registered with the prefix "guidemo.tabControl".
Tabcontrol_Events :: struct {
	page_tab, dynamic_tab, vertical_tab: yg.View_Event(controls.Tab_Index),
	add_tab, remove_tab, reset_tabs:     yg.Event_Id,
	narrow, widen:                       yg.Event_Id,
}

MAX_DYNAMIC_TABS :: 10
DEFAULT_DYNAMIC_TABS :: 6
MIN_VIEWPORT_WIDTH :: 300
MAX_VIEWPORT_WIDTH :: 580
VIEWPORT_WIDTH_STEP :: 70

@(private = "file", rodata)
CLIP_NAMES := [MAX_DYNAMIC_TABS]string {
	"Clip 1",
	"Clip 2",
	"Clip 3",
	"Clip 4",
	"Clip 5",
	"Clip 6",
	"Clip 7",
	"Clip 8",
	"Clip 9",
	"Clip 10",
}

Tabcontrol_Page :: struct {
	using base:     Page_Base,
	events:         Tabcontrol_Events,
	model:          yg.Model_Handle(Tabcontrol_Model),
	reader:         yg.Model_Reader(Tabcontrol_Model),
	dynamic_tabs:   yg.Model_Handle(controls.Tabs_Model),
	dynamic_reader: yg.Model_Reader(controls.Tabs_Model),
	// Borrowed by the dynamic tabs model.
	clips:          [MAX_DYNAMIC_TABS]controls.Tab,
	clip_bar:       ^yg.Widget,
	event_log:      ^yg.Widget,
	dynamic_status: ^yg.Widget,
	track_title:    ^yg.Widget,
	track_detail:   ^yg.Widget,
	track_index:    ^yg.Widget,
}

tabcontrol_page_build :: proc(
	demo: ^Demo,
	index: int,
	root: ^yg.Widget,
) -> rawptr {
	p := page_new(Tabcontrol_Page, demo, index)
	ui := demo.ui
	yg.event_set_register(ui, &p.events, "guidemo.tabControl")
	p.model = yg.model_create_shared(&ui.models, Tabcontrol_Model)
	m := p.model.model
	m.dynamic_count = DEFAULT_DYNAMIC_TABS
	m.viewport_width = MAX_VIEWPORT_WIDTH
	m.last_event = "none"
	p.reader = yg.handle_reader(p.model)
	for name, i in CLIP_NAMES {
		p.clips[i].label = name
	}
	p.dynamic_tabs = yg.model_create_shared(&ui.models, controls.Tabs_Model)
	p.dynamic_tabs.model.tabs = p.clips[:DEFAULT_DYNAMIC_TABS]
	p.dynamic_reader = yg.handle_reader(p.dynamic_tabs)

	build_panel(p, root)
	build_dynamic(p, root)
	build_vertical(p, root)
	build_architecture(root)

	slot, tabs_slot := m.slot, p.dynamic_tabs.model.slot
	page_watch(demo, root, tabcontrol_update, p, slot, tabs_slot)
	page_push(p, &TABCONTROL_PROCS, slot, tabs_slot)
	tabcontrol_status(p)
	return p
}

tabcontrol_page_destroy :: page_free

@(private = "file")
tabcontrol_status :: proc(p: ^Tabcontrol_Page) {
	m := yg.handle_get(p.model)
	demo_page_status(
		p.demo,
		p.index,
		fmt.tprintf(
			"SubTab: %d | VertTab: %d | DynTabs: %d | LastEv: %s(%d)",
			m.sub_tab,
			m.vertical_tab,
			m.dynamic_count,
			m.last_event,
			m.last_event_index,
		),
	)
}

@(private = "file")
dynamic_status_text :: proc(
	tabs: ^controls.Tabs_Model,
	width: f32,
) -> string {
	n := len(tabs.tabs)
	return fmt.tprintf(
		"Model Tabs: %d / %d | Width: %.0fpx | Active: %d (%s)",
		n,
		MAX_DYNAMIC_TABS,
		width,
		tabs.active,
		tabs.tabs[tabs.active].label if tabs.active < n else "none",
	)
}

@(private = "file", rodata)
TRACK_TITLES := [4]string {
	"Track 0: Video Stream (H.264 / 60 FPS)",
	"Track 1: Stereo Audio (AAC 48 kHz)",
	"Track 2: Subtitle Overlay (UTF-8 ASS)",
	"Track 3: GOP Chapter Markers",
}

@(private = "file", rodata)
TRACK_DETAILS := [4]string {
	"Resolution: 1920x1080 | Keyframe interval: 2.0s\n" +
	"Smart cut re-encodes only boundary GOP segments.",
	"Channels: 2.0 L/R | Bitrate: 192 kbps\n" +
	"Frame-aligned audio stream copy without re-encoding.",
	"Format: SubStation Alpha | Active cues: 42\n" +
	"Timestamps shifted automatically to trim in/out points.",
	"Markers: 6 chapters defined\n" +
	"Click vertical tabs on the left to inspect each track.",
}

@(private = "file")
tabcontrol_update :: proc(data: rawptr) {
	p := (^Tabcontrol_Page)(data)
	page_changed := yg.reader_changed(&p.reader)
	tabs_changed := yg.reader_changed(&p.dynamic_reader)
	if !page_changed && !tabs_changed {
		return
	}
	m := yg.reader_get(p.reader)
	yg.widget_update_caption(
		p.event_log,
		fmt.tprintf(
			"Last Event: \"%s\" | Tab_Index.index = %d",
			m.last_event,
			m.last_event_index,
		),
	)
	w := p.clip_bar
	if w.rect.width != m.viewport_width {
		w.size.width = {m.viewport_width, .Fixed}
		w.rect.width = m.viewport_width
		yg.widget_update(w, .Layout)
	}
	yg.widget_update_caption(
		p.dynamic_status,
		dynamic_status_text(
			yg.reader_get(p.dynamic_reader),
			m.viewport_width,
		),
	)
	track := m.vertical_tab if m.vertical_tab < len(TRACK_TITLES) else 0
	yg.widget_update_caption(p.track_title, TRACK_TITLES[track])
	yg.widget_update_caption(p.track_detail, TRACK_DETAILS[track])
	yg.widget_update_caption(
		p.track_index,
		fmt.tprintf("Selected Vertical Tab Index: %d", track),
	)
}

// Sets the count and the active tab of the dynamic tabs and copies both into
// the page model.
@(private = "file")
set_dynamic_tabs :: proc(p: ^Tabcontrol_Page, count, active: int) {
	tabs := yg.handle_edit(p.dynamic_tabs)
	tabs.tabs = p.clips[:count]
	tabs.active = active
	yg.handle_commit(p.dynamic_tabs)
	m := yg.handle_edit(p.model)
	m.dynamic_count = count
	m.dynamic_tab = active
	yg.handle_commit(p.model)
}

@(private = "file")
set_viewport_width :: proc(p: ^Tabcontrol_Page, width: f32) {
	m := yg.handle_edit(p.model)
	m.viewport_width = clamp(width, MIN_VIEWPORT_WIDTH, MAX_VIEWPORT_WIDTH)
	yg.handle_commit(p.model)
}

@(private = "file", rodata)
TABCONTROL_PROCS := yg.Controller_Procs {
	handle_event = proc(c: ^yg.Controller, ev: yg.App_Event) -> bool {
		p := (^Tabcontrol_Page)(c.data)
		data, ok := ev.data.(yg.View_Data)
		if !ok {
			return false
		}
		e := &p.events
		tabs := yg.handle_get(p.dynamic_tabs)
		count := len(tabs.tabs)
		width := yg.handle_get(p.model).viewport_width
		switch data.id {
		case e.page_tab.id, e.dynamic_tab.id, e.vertical_tab.id:
			tab, _ := yg.payload_get(data.payload, controls.Tab_Index)
			index := tab.index
			m := yg.handle_edit(p.model)
			m.last_event = yg.event_name(&c.ui.events, data.id)
			m.last_event_index = index
			switch data.id {
			case e.page_tab.id:
				m.sub_tab = index
			case e.dynamic_tab.id:
				m.dynamic_tab = index
			case:
				m.vertical_tab = index
			}
			yg.handle_commit(p.model)
		case e.add_tab:
			if count < MAX_DYNAMIC_TABS {
				set_dynamic_tabs(p, count + 1, count)
			}
		case e.remove_tab:
			if count > 1 {
				set_dynamic_tabs(p, count - 1, min(tabs.active, count - 2))
			}
		case e.reset_tabs:
			set_dynamic_tabs(p, DEFAULT_DYNAMIC_TABS, 0)
		case e.narrow:
			set_viewport_width(p, width - VIEWPORT_WIDTH_STEP)
		case e.widen:
			set_viewport_width(p, width + VIEWPORT_WIDTH_STEP)
		case:
			return false
		}
		return true
	},
	on_models_changed = proc(c: ^yg.Controller) {
		tabcontrol_status((^Tabcontrol_Page)(c.data))
	},
}

@(private = "file")
description :: proc(card: ^yg.Widget, name, caption: string, width: f32) {
	label(card, name, {16, 36, width, 20}, caption, HINT_TEXT, 12)
}

@(private = "file")
sub_panel :: proc(
	content: ^yg.Widget,
	name, title_name, body_name: string,
	bg, line: render.Color,
	title, body: string,
) {
	size := yg.size_fixed(547, 116)
	size.padding = yg.insets_vh(10, 12)
	box := yg.widget_make(
		content.ui,
		content,
		{
			name = name,
			rect = {0, 0, 547, 116},
			size = size,
			background = round_bg(tint_bg(bg), 6),
			border = edge(tint_line(line)),
		},
	)
	label(box, title_name, {14, 10, 518, 22}, title, BODY_TEXT, 14)
	label(
		box,
		body_name,
		{14, 38, 518, 66},
		body,
		HINT_TEXT,
		12,
		multiline = true,
	)
}

@(private = "file")
build_panel :: proc(p: ^Tabcontrol_Page, root: ^yg.Widget) {
	card := section_card(
		root,
		"subTabCard",
		"subTabCardTitle",
		{20, 68, 605, 280},
		"1. Interactive Sub-Panel Switcher (Event: \"page_tab\")",
	)
	description(
		card,
		"subTabDescLabel",
		"Clicking a tab sends \"page_tab\" with the tab index as payload.",
		570,
	)
	style := controls.tabbed_panel_style_default()
	style.tabs.width = 160
	style.tabs.height = 30
	style.tab_gap = 10
	panel := controls.tabbed_panel(
		card.ui,
		card,
		{
			name = "subTabs",
			tabs = {
				{label = "Overview"},
				{label = "Telemetry"},
				{label = "Settings"},
			},
			event = p.events.page_tab.id,
			style = style,
			rect = {16, 62, 573, 172},
		},
	)
	content := controls.tabbed_panel_content(panel)
	sub_panel(
		content,
		"subPanelOverview",
		"subPanelOverviewTitle",
		"subPanelOverviewBody",
		{0.1, 0.14, 0.2, 1},
		{0.28, 0.45, 0.75, 1},
		"Overview Panel (Tab Index 0)",
		"The tab control keeps its buttons in step with a Tabs_Model.\n" +
		"It handles their presses and sends one public event with\n" +
		"a Tab_Index payload.",
	)
	sub_panel(
		content,
		"subPanelTelemetry",
		"subPanelTelemetryTitle",
		"subPanelTelemetryBody",
		{0.1, 0.18, 0.16, 1},
		{0.25, 0.65, 0.5, 1},
		"Telemetry Panel (Tab Index 1)",
		"No heap allocations during event translation:\n" +
		"- The view of the control renames the event ids\n" +
		"- The tab index is stored inline in the payload.",
	)
	sub_panel(
		content,
		"subPanelSettings",
		"subPanelSettingsTitle",
		"subPanelSettingsBody",
		{0.18, 0.13, 0.2, 1},
		{0.6, 0.38, 0.78, 1},
		"Settings Panel (Tab Index 2)",
		"The panel updates the Tabs_Model and the switcher model of\n" +
		"its content, then sends the public event, so application\n" +
		"controllers can safely consume it.",
	)
	p.event_log = label(
		card,
		"subTabEventLogLabel",
		{16, 246, 570, 22},
		"Last Event: \"none\" | Tab_Index.index = 0",
		HIGHLIGHT_TEXT,
		13,
	)
}

@(private = "file")
build_dynamic :: proc(p: ^Tabcontrol_Page, root: ^yg.Widget) {
	card := section_card(
		root,
		"dynamicTabCard",
		"dynamicTabCardTitle",
		{645, 68, 615, 280},
		"2. Dynamic Tabs_Model (Event: \"dynamic_tab\")",
	)
	description(
		card,
		"dynamicTabDescLabel",
		"Mutate the Tabs_Model at runtime: the control reuses its buttons.",
		580,
	)
	style := controls.tab_control_style_default()
	style.width = 108
	style.height = 30
	style.gap = 8
	p.clip_bar = controls.tab_control(
		card.ui,
		card,
		{
			name = "dynamicTabControl",
			model = p.dynamic_tabs.model,
			event = p.events.dynamic_tab.id,
			style = style,
			rect = {16, 62, 580, 32},
		},
	)

	row := control_row(card, "dynamicMutationBtnRow", {16, 108, 580, 42}, 10)
	e := &p.events
	mutation_button(
		row,
		"addTabBtn",
		"+ Add",
		85,
		e.add_tab,
		{0.12, 0.24, 0.18, 1},
		{0.18, 0.55, 0.35, 1},
		{0.08, 0.35, 0.2, 1},
		{0.35, 0.85, 0.55, 1},
	)
	mutation_button(
		row,
		"removeTabBtn",
		"- Rem",
		85,
		e.remove_tab,
		{0.26, 0.12, 0.14, 1},
		{0.65, 0.2, 0.25, 1},
		{0.4, 0.1, 0.15, 1},
		{0.95, 0.4, 0.45, 1},
	)
	tint_button(
		row,
		{
			name = "resetTabsBtn",
			caption = "Reset (6)",
			width = 100,
			height = 34,
			border = yg.Color_Role.Control_Hover_Border,
			action = e.reset_tabs,
			tooltip = true,
		},
	)
	mutation_button(
		row,
		"narrowViewportBtn",
		"- Narrow",
		115,
		e.narrow,
		{0.24, 0.18, 0.1, 1},
		{0.55, 0.4, 0.18, 1},
		{0.35, 0.25, 0.08, 1},
		{0.85, 0.65, 0.35, 1},
	)
	mutation_button(
		row,
		"widenViewportBtn",
		"+ Widen",
		115,
		e.widen,
		{0.18, 0.14, 0.26, 1},
		{0.35, 0.3, 0.55, 1},
		{0.2, 0.15, 0.35, 1},
		{0.65, 0.55, 0.9, 1},
	)

	size := yg.size_fixed(583, 102)
	size.padding = yg.insets_vh(10, 12)
	box := yg.widget_make(
		card.ui,
		card,
		{
			name = "dynamicInfoBox",
			rect = {16, 162, 583, 102},
			size = size,
			background = round_bg(NOTE_BG, 6),
			border = edge(NOTE_BORDER),
		},
	)
	p.dynamic_status = label(
		box,
		"dynamicStatusLabel",
		{12, 10, 555, 22},
		dynamic_status_text(p.dynamic_tabs.model, MAX_VIEWPORT_WIDTH),
		POSITIVE_TEXT,
		13,
	)
	label(
		box,
		"dynamicInfoBody",
		{12, 38, 555, 52},
		"- Tabs beyond the width show < and > scroll arrow buttons\n" +
		"- Pressing < and > jumps the scroll offset by tab origins\n" +
		"- Resizing the viewport (- Narrow / + Widen) snaps to a tab",
		HINT_TEXT,
		12,
		multiline = true,
	)
}

// The colors are those of the dark theme.
@(private = "file")
mutation_button :: proc(
	row: ^yg.Widget,
	name, caption: string,
	width: f32,
	action: yg.Event_Id,
	bg, hover, press, line: render.Color,
) {
	border := tint_line(line)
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
			tooltip = true,
		},
	)
}

@(private = "file")
build_vertical :: proc(p: ^Tabcontrol_Page, root: ^yg.Widget) {
	card := section_card(
		root,
		"verticalTabCard",
		"verticalTabCardTitle",
		{20, 360, 605, 284},
		"3. Vertical TabControl & Custom Style (Event: \"vertical_tab\")",
	)
	description(
		card,
		"verticalTabDescLabel",
		"A column tab control with custom emerald active styling.",
		570,
	)
	style := controls.tab_control_style_default()
	style.width = 155
	style.height = 34
	style.gap = 8
	style.active = {
		tint_hover({0.16, 0.52, 0.36, 1}),
		tint_line({0.35, 0.85, 0.6, 1}),
		BODY_TEXT,
	}
	controls.tab_control(
		card.ui,
		card,
		{
			name = "verticalTabControl",
			tabs = {
				{label = "Video Track"},
				{label = "Audio Track"},
				{label = "Subtitles"},
				{label = "Chapters"},
			},
			event = p.events.vertical_tab.id,
			vertical = true,
			style = style,
			rect = {16, 66, 165, 190},
		},
	)

	size := yg.size_fixed(396, 196)
	size.padding = yg.insets_vh(12, 14)
	box := yg.widget_make(
		card.ui,
		card,
		{
			name = "verticalInspectorBox",
			rect = {192, 66, 396, 196},
			size = size,
			background = round_bg(NOTE_BG, 6),
			border = edge(FRAME_BORDER),
		},
	)
	p.track_title = label(
		box,
		"verticalTitleLabel",
		{14, 14, 368, 24},
		TRACK_TITLES[0],
		POSITIVE_TEXT,
		14,
	)
	p.track_detail = label(
		box,
		"verticalDescLabel",
		{14, 48, 368, 90},
		TRACK_DETAILS[0],
		BODY_TEXT,
		12,
		multiline = true,
	)
	p.track_index = label(
		box,
		"verticalIndexLabel",
		{14, 156, 368, 22},
		"Selected Vertical Tab Index: 0",
		HIGHLIGHT_TEXT,
		12,
	)
}

@(private = "file")
build_architecture :: proc(root: ^yg.Widget) {
	card := section_card(
		root,
		"tabArchCard",
		"tabArchCardTitle",
		{645, 360, 615, 284},
		"4. TabControl View & Controller Architecture",
	)
	size := yg.size_fixed(583, 224)
	size.padding = yg.insets_vh(12, 14)
	box := yg.widget_make(
		card.ui,
		card,
		{
			name = "tabArchBox",
			rect = {16, 40, 583, 224},
			size = size,
			background = round_bg(NOTE_BG, 6),
			border = edge(NOTE_BORDER),
		},
	)
	label(
		box,
		"tabArchTitle",
		{14, 12, 555, 22},
		"End-to-End Event & Model Synchronization Pipeline:",
		tint_text({0.45, 0.8, 1, 1}),
		13,
	)
	label(
		box,
		"tabArchBody",
		{14, 40, 555, 172},
		"1. Setup: the first tab control registers its widget system\n" +
		"   in the Ui.\n" +
		"2. Construction: tab_control makes a root widget with a view\n" +
		"   and one button per tab, bound to a Tabs_Model.\n" +
		"3. Event translation: a pressed tab sends an internal event,\n" +
		"   which the view renames.\n" +
		"4. Update: the control sets the active tab of the model and\n" +
		"   the switcher, then sends the public event with Tab_Index.",
		HINT_TEXT,
		12,
		multiline = true,
	)
}
