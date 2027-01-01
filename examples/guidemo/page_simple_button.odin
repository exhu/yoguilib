package main

// The plain push button control: styles, disabled state and sizing.

import "core:fmt"

import yg "../../yoguilib"
import "../../yoguilib/controls"
import "../../yoguilib/render"

Simple_Button_Model :: struct {
	using model: yg.Model,
	clicks:      int,
	// A literal.
	last_action: string,
	// Of the target button.
	enabled:     bool,
}

// Registered with the prefix "guidemo.simpleButton".
Simple_Button_Events :: struct {
	primary, secondary, danger, target: yg.Event_Id,
	toggle, fixed, auto_size:           yg.Event_Id,
}

Simple_Button_Page :: struct {
	using base: Page_Base,
	events:     Simple_Button_Events,
	model:      yg.Model_Handle(Simple_Button_Model),
	reader:     yg.Model_Reader(Simple_Button_Model),
	stats:      ^yg.Widget,
	state:      ^yg.Widget,
	target:     ^yg.Widget,
}

simple_button_page_build :: proc(
	demo: ^Demo,
	index: int,
	root: ^yg.Widget,
) -> rawptr {
	p := page_new(Simple_Button_Page, demo, index)
	yg.event_set_register(demo.ui, &p.events, "guidemo.simpleButton")
	p.model = yg.model_create_shared(&demo.ui.models, Simple_Button_Model)
	p.model.model.last_action = "none"
	p.model.model.enabled = true
	p.reader = yg.handle_reader(p.model)

	build_styles(p, root)
	build_disabled(p, root)
	build_sizing(p, root)
	slot := p.model.model.slot
	page_watch(demo, root, simple_update, p, slot)
	page_push(p, &SIMPLE_PROCS, slot)
	simple_status(p)
	return p
}

simple_button_page_destroy :: page_free

@(private = "file")
stats_text :: proc(m: ^Simple_Button_Model) -> string {
	return fmt.tprintf(
		"Clicks: %d | Last action: %s",
		m.clicks,
		m.last_action,
	)
}

@(private = "file")
target_text :: proc(m: ^Simple_Button_Model) -> string {
	return(
		"Target button: enabled" if m.enabled else "Target button: disabled" \
	)
}

@(private = "file")
simple_update :: proc(data: rawptr) {
	p := (^Simple_Button_Page)(data)
	if !yg.reader_changed(&p.reader) {
		return
	}
	m := yg.reader_get(p.reader)
	yg.widget_update_caption(p.stats, stats_text(m))
	yg.widget_update_caption(p.state, target_text(m))
	yg.widget_update_input_enabled(p.target, m.enabled)
}

@(private = "file")
simple_status :: proc(p: ^Simple_Button_Page) {
	m := yg.handle_get(p.model)
	demo_page_status(
		p.demo,
		p.index,
		fmt.tprintf(
			"Clicks: %d | Last: %s | Target: %s",
			m.clicks,
			m.last_action,
			"enabled" if m.enabled else "disabled",
		),
	)
}

@(private = "file", rodata)
SIMPLE_PROCS := yg.Controller_Procs {
	handle_event = proc(c: ^yg.Controller, ev: yg.App_Event) -> bool {
		p := (^Simple_Button_Page)(c.data)
		data, ok := ev.data.(yg.View_Data)
		if !ok {
			return false
		}
		e := p.events
		action: string
		switch data.id {
		case e.primary:
			action = "primary"
		case e.secondary:
			action = "secondary"
		case e.danger:
			action = "danger"
		case e.target:
			action = "target"
		case e.toggle:
		case e.fixed:
			action = "fixed"
		case e.auto_size:
			action = "auto-sized"
		case:
			return false
		}
		m := yg.handle_edit(p.model)
		if data.id == e.toggle {
			m.enabled = !m.enabled
			action = "enable" if m.enabled else "disable"
		}
		m.clicks += 1
		m.last_action = action
		yg.handle_commit(p.model)
		return true
	},
	on_models_changed = proc(c: ^yg.Controller) {
		simple_status((^Simple_Button_Page)(c.data))
	},
}

@(private = "file")
accent_style :: proc(
	bg, border: yg.Color_Role,
	pressed_dark, pressed_light: render.Color,
) -> yg.Button_Style {
	s := yg.button_style_default()
	s.normal = {bg, border, yg.Color_Role.On_Accent}
	s.pressed = {
		yg.theme_color_pair(pressed_dark, pressed_light),
		border,
		yg.Color_Role.On_Accent,
	}
	return s
}

@(private = "file")
primary_style :: proc() -> yg.Button_Style {
	return accent_style(
		.Accent,
		.Accent_Border,
		{0.1, 0.22, 0.45, 1},
		{0.1, 0.29, 0.58, 1},
	)
}

@(private = "file")
button :: proc(
	row: ^yg.Widget,
	name, caption: string,
	width: f32,
	action: yg.Event_Id,
	style := yg.Button_Style{},
	height: f32 = 38,
) -> ^yg.Widget {
	return controls.button(
		row.ui,
		row,
		{
			name = name,
			text = caption,
			rect = {0, 0, width, height},
			size = yg.size_fixed(width, height),
			style = style,
			action = action,
		},
	)
}

@(private = "file")
card_of :: proc(
	root: ^yg.Widget,
	name, title_name: string,
	rect: render.Rect,
	title, group: string,
) -> ^yg.Widget {
	card := section_card(root, name, title_name, rect, title)
	focus_group(card, group)
	return card
}

@(private = "file")
info :: proc(
	card: ^yg.Widget,
	name: string,
	rect: render.Rect,
	caption: string,
) -> ^yg.Widget {
	return label(card, name, rect, caption, HINT_TEXT, 13, multiline = true)
}

@(private = "file")
build_styles :: proc(p: ^Simple_Button_Page, root: ^yg.Widget) {
	card := card_of(
		root,
		"simpleBtnStylesCard",
		"simpleBtnStylesCardTitle",
		{20, 68, 605, 280},
		"1. Styles",
		"buttonStyles",
	)
	row := control_row(card, "simpleBtnStylesRow", {16, 44, 570, 56})
	button(
		row,
		"simpleBtnPrimary",
		"Primary",
		130,
		p.events.primary,
		primary_style(),
	)
	button(row, "simpleBtnSecondary", "Secondary", 130, p.events.secondary)
	button(
		row,
		"simpleBtnDanger",
		"Danger",
		130,
		p.events.danger,
		accent_style(
			.Danger_Bg,
			.Danger_Border,
			{0.4, 0.08, 0.12, 1},
			{0.58, 0.12, 0.12, 1},
		),
	)
	p.stats = info(
		card,
		"simpleBtnStatsLabel",
		{16, 112, 570, 20},
		stats_text(p.model.model),
	)
}

@(private = "file")
build_disabled :: proc(p: ^Simple_Button_Page, root: ^yg.Widget) {
	card := card_of(
		root,
		"simpleBtnDisabledCard",
		"simpleBtnDisabledCardTitle",
		{655, 68, 605, 280},
		"2. Disabled state",
		"buttonDisabled",
	)
	row := control_row(card, "simpleBtnDisabledRow", {16, 44, 570, 56})
	p.target = button(
		row,
		"simpleBtnTarget",
		"Target",
		130,
		p.events.target,
		primary_style(),
	)
	button(
		row,
		"simpleBtnToggle",
		"Toggle enabled",
		150,
		p.events.toggle,
	)
	p.state = info(
		card,
		"simpleBtnStateLabel",
		{16, 112, 570, 20},
		target_text(p.model.model),
	)
	info(
		card,
		"simpleBtnDisabledHelp",
		{16, 144, 570, 60},
		"- A disabled button shows muted colours and ignores input.\n" +
		"- Disabling cancels a press in progress.",
	)
}

@(private = "file")
build_sizing :: proc(p: ^Simple_Button_Page, root: ^yg.Widget) {
	card := card_of(
		root,
		"simpleBtnSizingCard",
		"simpleBtnSizingCardTitle",
		{20, 362, 605, 280},
		"3. Sizing",
		"buttonSizing",
	)
	row := control_row(card, "simpleBtnSizingRow", {16, 44, 570, 56})
	button(
		row,
		"simpleBtnFixed",
		"Fixed 160 x 44",
		160,
		p.events.fixed,
		height = 44,
	)
	controls.button(
		row.ui,
		row,
		{
			name = "simpleBtnAuto",
			text = "Auto-sized caption follows its text",
			size = yg.Size{},
			style = primary_style(),
			tooltip = "",
			action = p.events.auto_size,
		},
	)
	info(
		card,
		"simpleBtnSizingHelp",
		{16, 112, 570, 140},
		"- Press: colours fade to the pressed palette and the caption\n" +
		"  sinks by a couple of pixels.\n" +
		"- Drag off while held: the button un-sinks and the click is\n" +
		"  cancelled; dragging back re-arms it.\n" +
		"- The action fires only when released inside the same button.\n" +
		"- No hover visuals; timers run only while animating.",
	)
}
