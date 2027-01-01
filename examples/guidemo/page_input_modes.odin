package main

// A game-like arena: a captured viewport, input contexts, command bindings
// from keys, mouse and gamepad, and their rebinding. The controller is in
// `page_input_modes_controller.odin`.

import "core:math"
import "core:strings"
import sdl "vendor:sdl3"

import yg "../../yoguilib"
import "../../yoguilib/commands"
import "../../yoguilib/controls"
import "../../yoguilib/render"

INVENTORY_CONTEXT :: "inventory"
SPELLS_CONTEXT :: "spells"
REBIND_CONTEXT :: "rebind"
SPELL_COUNT :: 4
REBINDABLE_COUNT :: 6
SPELL_PAGE_COUNT :: 3
ARENA_WIDTH :: 708
ARENA_HEIGHT :: 344

Arena_Overlay :: enum u8 {
	None,
	Inventory,
	Spells,
}

// Registered with the prefix "guidemo.arena". The first six are rebindable.
Arena_Commands :: struct {
	spell1, spell2, spell3, spell4:         commands.Command,
	primary_fire, secondary_fire:           commands.Command,
	move_up, move_down:                     commands.Command,
	move_left, move_right:                  commands.Command,
	toggle_inventory, toggle_spells:        commands.Command,
	close_inventory, use_item:              commands.Command,
	close_spells:                           commands.Command,
	next_spell_page, prev_spell_page:       commands.Command,
}

arena_rebindable :: proc(c: ^Arena_Commands, index: int) -> commands.Command {
	assert(index >= 0 && index < REBINDABLE_COUNT)
	return ([^]commands.Command)(&c.spell1)[index]
}

// Registered with the prefix "guidemo.inputmodes".
Input_Modes_Events :: struct {
	viewport_enter, viewport_leave:       yg.Event_Id,
	viewport_move:                        yg.Event_Id,
	enter_capture:                        yg.Event_Id,
	open_inventory, open_spells:          yg.Event_Id,
	close_inventory, use_item:            yg.Event_Id,
	close_spells:                         yg.Event_Id,
	prev_spell_page, next_spell_page:     yg.Event_Id,
	rebind0, rebind1, rebind2:            yg.Event_Id,
	rebind3, rebind4, rebind5:            yg.Event_Id,
	rebind_captured:                      yg.View_Event(commands.Trigger),
	rebind_cancelled:                     yg.Event_Id,
	reset_defaults, export_json:          yg.Event_Id,
	import_json:                          yg.Event_Id,
}

rebind_event :: proc(e: ^Input_Modes_Events, index: int) -> yg.Event_Id {
	assert(index >= 0 && index < REBINDABLE_COUNT)
	return ([^]yg.Event_Id)(&e.rebind0)[index]
}

Input_Modes_Model :: struct {
	using model:            yg.Model,
	player, aim:            render.Point,
	// Up, down, left, right.
	moving:                 [4]bool,
	pad_left, pad_right:    render.Point,
	cooldowns:              [SPELL_COUNT]f32,
	spell_flash:            [SPELL_COUNT]f32,
	primary_flash:          f32,
	secondary_flash:        f32,
	captured:               bool,
	overlay:                Arena_Overlay,
	potions:                int,
	spell_page:             int,
	// Literals.
	last_command:           string,
	last_source:            string,
	last_phase:             string,
	// -1 while not listening.
	rebind_target:          int,
	// Borrowed from the page.
	rebind_status:          string,
	json_status:            string,
	exported_json:          string,
}

Input_Modes_Page :: struct {
	using base:       Page_Base,
	events:           Input_Modes_Events,
	commands:         Arena_Commands,
	model:            yg.Model_Handle(Input_Modes_Model),
	capture:          Rebind_Capture,
	arena, badge:     ^yg.Widget,
	mode_label:       ^yg.Widget,
	command_label:    ^yg.Widget,
	gamepad_label:    ^yg.Widget,
	shortcuts:        [REBINDABLE_COUNT]^yg.Widget,
	rebind_buttons:   [REBINDABLE_COUNT]^yg.Widget,
	rebind_label:     ^yg.Widget,
	json_label:       ^yg.Widget,
	idle_label:       ^yg.Widget,
	inventory_panel:  ^yg.Widget,
	inventory_label:  ^yg.Widget,
	spells_panel:     ^yg.Widget,
	spells_label:     ^yg.Widget,
	anim_timer:       yg.Timer_Id,
	// Owned.
	rebind_status:    string,
	json_status:      string,
	exported_json:    string,
}

// The names of the input contexts, bottom to top; `!` marks a blocking one.
context_chain :: proc(ui: ^yg.Ui) -> string {
	b := strings.builder_make(context.temp_allocator)
	contexts := &ui.input_contexts
	strings.write_byte(&b, '[')
	for e, i in contexts.entries[:contexts.count] {
		if i > 0 {
			strings.write_string(&b, " > ")
		}
		strings.write_string(&b, e.name)
		if e.blocks_lower {
			strings.write_byte(&b, '!')
		}
	}
	strings.write_byte(&b, ']')
	return strings.to_string(b)
}

input_mode_name :: proc(ui: ^yg.Ui) -> string {
	switch ui.input_state.state.mode {
	case .Normal:
		return "normal"
	case .Widget_Focus:
		return "widgetFocus"
	case .Modal_Dialog:
		return "modalDialog"
	case .Captured_Viewport:
		return "capturedViewport"
	}
	return ""
}

input_modes_page_build :: proc(
	demo: ^Demo,
	index: int,
	root: ^yg.Widget,
) -> rawptr {
	p := page_new(Input_Modes_Page, demo, index)
	ui := demo.ui
	register_arena_commands(p)
	yg.event_set_register(ui, &p.events, "guidemo.inputmodes")
	p.model = yg.model_create_shared(&ui.models, Input_Modes_Model)
	m := p.model.model
	m.player = {ARENA_WIDTH * 0.5, ARENA_HEIGHT * 0.5}
	m.aim = {ARENA_WIDTH * 0.5 + 90, ARENA_HEIGHT * 0.5}
	m.potions = 5
	m.last_command, m.last_source, m.last_phase = "none", "-", "-"
	m.rebind_target = -1
	m.rebind_status =
	"Click Rebind, then press a key, mouse, or gamepad button (Esc " +
	"cancels)."
	m.json_status = "Overrides JSON: not exported yet"

	build_arena_card(p, root)
	build_hud_card(p, root)
	build_rebind_card(p, root)
	build_overlay_card(p, root)
	input_modes_sync(p)
	input_modes_push(p, root)
	return p
}

input_modes_page_destroy :: proc(demo: ^Demo, state: rawptr) {
	p := (^Input_Modes_Page)(state)
	delete(p.rebind_status, demo.allocator)
	delete(p.json_status, demo.allocator)
	delete(p.exported_json, demo.allocator)
	free(p, demo.allocator)
}

@(private = "file")
register_arena_commands :: proc(p: ^Input_Modes_Page) {
	r := commands.registry_of(p.demo.ui)
	commands.register_set(
		r,
		&p.commands,
		"guidemo.arena",
		{
			{field = "spell1", label = "Spell 1 (Fireball)"},
			{field = "spell2", label = "Spell 2 (Frost Nova)"},
			{field = "spell3", label = "Spell 3 (Arcane Dash)"},
			{field = "spell4", label = "Spell 4 (Meteor)"},
			{field = "primary_fire", label = "Primary Fire"},
			{field = "secondary_fire", label = "Secondary Fire"},
			{field = "move_up", label = "Move Up"},
			{field = "move_down", label = "Move Down"},
			{field = "move_left", label = "Move Left"},
			{field = "move_right", label = "Move Right"},
			{field = "toggle_inventory", label = "Toggle Inventory"},
			{field = "toggle_spells", label = "Toggle Spellbook"},
			{field = "close_inventory", label = "Close Inventory"},
			{field = "use_item", label = "Use Item"},
			{field = "close_spells", label = "Close Spellbook"},
			{field = "next_spell_page", label = "Next Spell Page"},
			{field = "prev_spell_page", label = "Prev Spell Page"},
		},
	)
	bind_arena_commands(r, &p.commands)
}

@(private = "file")
bind_arena_commands :: proc(r: ^commands.Registry, c: ^Arena_Commands) {
	key :: proc(
		r: ^commands.Registry,
		context_name: string,
		command: commands.Command,
		key: sdl.Keycode,
		scancode: sdl.Scancode,
		release := false,
	) {
		commands.bind(
			r,
			{
				trigger = yg.Key_Chord{key, scancode, {}},
				command = command.id,
				context_name = context_name,
				release = release,
			},
		)
	}
	captured :: yg.CAPTURED_INPUT_CONTEXT
	hold :: proc(
		r: ^commands.Registry,
		command: commands.Command,
		k: sdl.Keycode,
		sc: sdl.Scancode,
	) {
		key(r, captured, command, k, sc)
		key(r, captured, command, k, sc, true)
	}
	pad :: proc(
		r: ^commands.Registry,
		command: commands.Command,
		button: sdl.GamepadButton,
	) {
		commands.bind(
			r,
			{
				trigger = button,
				command = command.id,
				context_name = captured,
			},
		)
	}
	mouse :: proc(
		r: ^commands.Registry,
		command: commands.Command,
		button: yg.Mouse_Button,
	) {
		commands.bind(
			r,
			{
				trigger = yg.Mouse_Chord{button, {}},
				command = command.id,
				context_name = captured,
			},
		)
	}
	hold(r, c.move_up, sdl.K_W, .W)
	hold(r, c.move_down, sdl.K_S, .S)
	hold(r, c.move_left, sdl.K_A, .A)
	hold(r, c.move_right, sdl.K_D, .D)
	key(r, captured, c.spell1, sdl.K_1, ._1)
	key(r, captured, c.spell2, sdl.K_2, ._2)
	key(r, captured, c.spell3, sdl.K_3, ._3)
	key(r, captured, c.spell4, sdl.K_4, ._4)
	pad(r, c.spell1, .SOUTH)
	pad(r, c.spell2, .EAST)
	pad(r, c.spell3, .WEST)
	pad(r, c.spell4, .NORTH)
	mouse(r, c.primary_fire, .Left)
	pad(r, c.primary_fire, .RIGHT_SHOULDER)
	mouse(r, c.secondary_fire, .Right)
	pad(r, c.secondary_fire, .LEFT_SHOULDER)
	key(r, captured, c.toggle_inventory, sdl.K_I, .I)
	key(r, captured, c.toggle_spells, sdl.K_K, .K)
	key(r, INVENTORY_CONTEXT, c.close_inventory, sdl.K_I, .I)
	key(r, INVENTORY_CONTEXT, c.close_inventory, sdl.K_ESCAPE, .ESCAPE)
	key(r, INVENTORY_CONTEXT, c.use_item, sdl.K_RETURN, .RETURN)
	key(r, INVENTORY_CONTEXT, c.use_item, sdl.K_SPACE, .SPACE)
	key(r, SPELLS_CONTEXT, c.close_spells, sdl.K_K, .K)
	key(r, SPELLS_CONTEXT, c.close_spells, sdl.K_ESCAPE, .ESCAPE)
	key(r, SPELLS_CONTEXT, c.next_spell_page, sdl.K_TAB, .TAB)
	key(r, SPELLS_CONTEXT, c.next_spell_page, sdl.K_RIGHT, .RIGHT)
	key(r, SPELLS_CONTEXT, c.prev_spell_page, sdl.K_LEFT, .LEFT)
}

// A small button of the arena cards.
@(private = "file")
small_button :: proc(
	parent: ^yg.Widget,
	name, caption: string,
	action: yg.Event_Id,
	width: f32,
	height: f32 = 28,
) -> ^yg.Widget {
	shape := controls.button_shape_default()
	shape.font_size = 12
	return controls.button(
		parent.ui,
		parent,
		{
			name = name,
			text = caption,
			rect = {0, 0, width, height},
			size = yg.size_fixed(width, height),
			shape = shape,
			action = action,
		},
	)
}

@(private = "file")
build_arena_card :: proc(p: ^Input_Modes_Page, root: ^yg.Widget) {
	card := section_card(
		root,
		"arenaCard",
		"arenaCardTitle",
		{20, 68, 740, 440},
		"1. Tactical Arena (Click/Enter: Capture | Esc/F6: Release)",
	)
	e := p.events
	p.arena = yg.widget_make(
		card.ui,
		card,
		{
			name = "arenaViewport",
			rect = {16, 40, ARENA_WIDTH, ARENA_HEIGHT},
			background = round_bg(NOTE_BG, 6),
			border = edge(FRAME_BORDER, 2),
			mouse = {mouse_move = e.viewport_move},
		},
	)
	p.arena.clip_children = true
	yg.widget_add_focus(p.arena)
	yg.widget_add_viewport_capture(
		p.arena,
		{
			capture_on_click = true,
			capture_entered = e.viewport_enter,
			capture_left = e.viewport_leave,
		},
	)
	yg.widget_add_custom_draw(p.arena, {procedure = draw_arena, data = p})
	p.badge = label(
		p.arena,
		"arenaBadge",
		{10, 8, 380, 20},
		"CLICK OR PRESS ENTER TO CAPTURE",
		HINT_TEXT,
		12,
	)
	bar := control_row(
		card,
		"arenaActionBar",
		{16, 392, ARENA_WIDTH, 36},
		8,
	)
	small_button(
		bar,
		"arenaCaptureBtn",
		"Enter Capture",
		e.enter_capture,
		130,
	)
	small_button(bar, "arenaInvBtn", "Inventory [I]", e.open_inventory, 124)
	small_button(bar, "arenaSpellsBtn", "Spellbook [K]", e.open_spells, 128)
	yg.widget_make(
		bar.ui,
		bar,
		{
			name = "arenaControlsHint",
			size = yg.Size{},
			text = txt(
				"WASD/PadL: Move | Mouse/PadR: Aim | 1-4/ABXY: Spells | " +
				"LMB/RMB",
				HINT_TEXT,
				11,
			),
		},
	)
}

@(private = "file")
build_hud_card :: proc(p: ^Input_Modes_Page, root: ^yg.Widget) {
	card := section_card(
		root,
		"hudCard",
		"hudCardTitle",
		{20, 516, 740, 128},
		"2. Live InputMode & InputContextStack HUD",
	)
	p.mode_label = label(
		card,
		"hudModeLabel",
		{14, 38, 712, 22},
		"",
		POSITIVE_TEXT,
		13,
	)
	p.command_label = label(
		card,
		"hudLastCmdLabel",
		{14, 66, 712, 22},
		"",
		HIGHLIGHT_TEXT,
		13,
	)
	p.gamepad_label = label(
		card,
		"hudGamepadLabel",
		{14, 94, 712, 22},
		"",
		HINT_TEXT,
		12,
	)
}

@(private = "file")
build_rebind_card :: proc(p: ^Input_Modes_Page, root: ^yg.Widget) {
	card := section_card(
		root,
		"rebindCard",
		"rebindCardTitle",
		{776, 68, 484, 344},
		"3. Interactive Key Rebinding (Live Sync + JSON)",
	)
	list := yg.widget_make(
		card.ui,
		card,
		{
			name = "rebindList",
			rect = {14, 38, 456, 198},
			flex = yg.Flex_Container{direction = .Column, gap = 6},
		},
	)
	for i in 0 ..< REBINDABLE_COUNT {
		build_rebind_row(p, list, i)
	}
	m := p.model.model
	p.rebind_label = label(
		card,
		"rebindStatusLabel",
		{14, 240, 456, 20},
		m.rebind_status,
		HIGHLIGHT_TEXT,
		11.5,
	)
	row := control_row(card, "rebindJsonRow", {14, 266, 456, 34}, 8)
	e := p.events
	small_button(
		row,
		"resetDefaultsBtn",
		"Reset Defaults",
		e.reset_defaults,
		134,
	)
	small_button(row, "exportJsonBtn", "Export JSON", e.export_json, 120)
	small_button(row, "importJsonBtn", "Re-import JSON", e.import_json, 136)
	p.json_label = label(
		card,
		"jsonStatusLabel",
		{14, 308, 456, 22},
		m.json_status,
		HINT_TEXT,
		11.5,
	)
}

@(private = "file", rodata)
ROW_NAMES := [REBINDABLE_COUNT][4]string {
	{"rebindRow0", "rebindName0", "rebindShortcut0", "rebindBtn0"},
	{"rebindRow1", "rebindName1", "rebindShortcut1", "rebindBtn1"},
	{"rebindRow2", "rebindName2", "rebindShortcut2", "rebindBtn2"},
	{"rebindRow3", "rebindName3", "rebindShortcut3", "rebindBtn3"},
	{"rebindRow4", "rebindName4", "rebindShortcut4", "rebindBtn4"},
	{"rebindRow5", "rebindName5", "rebindShortcut5", "rebindBtn5"},
}

@(private = "file")
build_rebind_row :: proc(
	p: ^Input_Modes_Page,
	list: ^yg.Widget,
	i: int,
) {
	names := ROW_NAMES[i]
	command := arena_rebindable(&p.commands, i)
	row := yg.widget_make(
		list.ui,
		list,
		{
			name = names[0],
			size = yg.Size{height = {28, .Fixed}},
			flex = yg.Flex_Container{gap = 8, align = .Center},
		},
	)
	yg.widget_make(
		row.ui,
		row,
		{
			name = names[1],
			size = yg.size_fixed(166, 24),
			text = txt(
				commands.label(
					commands.registry_of(p.demo.ui),
					command.id,
				),
				BODY_TEXT,
				12.5,
			),
		},
	)
	p.shortcuts[i] = yg.widget_make(
		row.ui,
		row,
		{
			name = names[2],
			size = yg.Size {
				width = {1, .Fraction},
				height = {24, .Fixed},
			},
			background = round_bg(NOTE_BG, 4),
			border = edge(NOTE_BORDER),
			text = txt(
				"",
				tint_text({0.55, 0.90, 1, 1}),
				12,
				alignment = .Center,
			),
		},
	)
	p.rebind_buttons[i] = small_button(
		row,
		names[3],
		"Rebind",
		rebind_event(&p.events, i),
		78,
		26,
	)
}

@(private = "file")
build_overlay_card :: proc(p: ^Input_Modes_Page, root: ^yg.Widget) {
	card := section_card(
		root,
		"overlayCard",
		"overlayCardTitle",
		{776, 420, 484, 224},
		"4. Context Panels (Inventory / Spellbook)",
	)
	p.idle_label = label(
		card,
		"overlayIdleLabel",
		{14, 42, 456, 160},
		"Press [I] while captured (or click Inventory) to push the\n" +
		"blocking 'inventory' context and free the cursor.\n\n" +
		"Press [K] while captured (or click Spellbook) to push the\n" +
		"blocking 'spells' context and browse pages with Tab/Arrows.",
		HINT_TEXT,
		12.5,
		multiline = true,
	)
	e := p.events

	p.inventory_panel = overlay_panel(
		card,
		"inventoryPanel",
		{0.11, 0.16, 0.14, 1},
		{0.32, 0.78, 0.56, 1},
	)
	label(
		p.inventory_panel,
		"inventoryTitle",
		{12, 10, 432, 22},
		"INVENTORY  [context: inventory (blocking)]",
		POSITIVE_TEXT,
		13.5,
	)
	p.inventory_label = label(
		p.inventory_panel,
		"inventoryItemLabel",
		{12, 42, 432, 68},
		"",
		BODY_TEXT,
		12.5,
		multiline = true,
	)
	row := control_row(
		p.inventory_panel,
		"inventoryBtnRow",
		{12, 122, 432, 36},
		10,
	)
	small_button(row, "useItemBtn", "Use Item [Enter]", e.use_item, 150)
	small_button(
		row,
		"closeInvBtn",
		"Close [I / Esc]",
		e.close_inventory,
		136,
	)

	p.spells_panel = overlay_panel(
		card,
		"spellsPanel",
		{0.12, 0.12, 0.20, 1},
		{0.55, 0.50, 0.95, 1},
	)
	label(
		p.spells_panel,
		"spellsTitle",
		{12, 10, 432, 22},
		"SPELLBOOK  [context: spells (blocking)]",
		HINT_TEXT,
		13.5,
	)
	p.spells_label = label(
		p.spells_panel,
		"spellsPageLabel",
		{12, 42, 432, 68},
		"",
		BODY_TEXT,
		12.5,
		multiline = true,
	)
	spells := control_row(
		p.spells_panel,
		"spellsBtnRow",
		{12, 122, 432, 36},
		8,
	)
	small_button(
		spells,
		"prevSpellPageBtn",
		"Prev [Left]",
		e.prev_spell_page,
		114,
	)
	small_button(
		spells,
		"nextSpellPageBtn",
		"Next [Tab/Right]",
		e.next_spell_page,
		146,
	)
	small_button(
		spells,
		"closeSpellsBtn",
		"Close [K / Esc]",
		e.close_spells,
		134,
	)
}

@(private = "file")
overlay_panel :: proc(
	card: ^yg.Widget,
	name: string,
	bg, border: render.Color,
) -> ^yg.Widget {
	panel := yg.widget_make(
		card.ui,
		card,
		{
			name = name,
			rect = {14, 38, 456, 172},
			background = round_bg(tint_bg(bg), 6),
			border = edge(tint_line(border), 1.5),
		},
	)
	panel.hidden = true
	return panel
}

// Shows the model, the input state and the bindings.
input_modes_sync :: proc(p: ^Input_Modes_Page) {
	ui := p.demo.ui
	m := yg.handle_get(p.model)
	yg.widget_update(p.arena, .Visuals)
	sync_overlay(p, m)
	r := commands.registry_of(ui)
	for i in 0 ..< REBINDABLE_COUNT {
		shortcut := commands.shortcut_text(
			r,
			arena_rebindable(&p.commands, i).id,
			context.temp_allocator,
		)
		yg.widget_update_caption(
			p.shortcuts[i],
			shortcut if shortcut != "" else "(unbound)",
		)
		yg.widget_update_caption(
			p.rebind_buttons[i],
			"Press..." if m.rebind_target == i else "Rebind",
		)
	}
	yg.widget_update_caption(p.rebind_label, m.rebind_status)
	yg.widget_update_caption(p.json_label, m.json_status)
	set_caption(
		p.mode_label,
		"InputMode: %s   |   Contexts: %s",
		input_mode_name(ui),
		context_chain(ui),
	)
	set_caption(
		p.command_label,
		"Last Command: %s   |   Source: %s   |   Phase: %s",
		m.last_command,
		m.last_source,
		m.last_phase,
	)
	set_caption(
		p.gamepad_label,
		"Gamepad L:(%.2f, %.2f)  R:(%.2f, %.2f)   |   Player:(%.0f, %.0f)",
		m.pad_left.x,
		m.pad_left.y,
		m.pad_right.x,
		m.pad_right.y,
		m.player.x,
		m.player.y,
	)
	yg.widget_update_caption(
		p.badge,
		"CAPTURED — Esc or F6 to release cursor" if m.captured \
		else "CLICK OR PRESS ENTER TO CAPTURE",
	)
	border: yg.Theme_Color = FRAME_BORDER
	if m.captured {
		border = tint_line({0.25, 0.90, 0.78, 1})
	}
	if yg.assign_if_changed(&p.arena.border.color, border) {
		yg.widget_update(p.arena, .Visuals)
	}
}

@(private = "file", rodata)
SPELL_PAGES := [SPELL_PAGE_COUNT]string {
	"Page 1/3 — Fire School: Fireball (1), Meteor (4)",
	"Page 2/3 — Frost School: Frost Nova (2), Ice Shield",
	"Page 3/3 — Arcane School: Arcane Dash (3), Blink",
}

@(private = "file")
sync_overlay :: proc(p: ^Input_Modes_Page, m: ^Input_Modes_Model) {
	yg.widget_update_visibility(p.idle_label, m.overlay == .None)
	yg.widget_update_visibility(p.inventory_panel, m.overlay == .Inventory)
	yg.widget_update_visibility(p.spells_panel, m.overlay == .Spells)
	switch m.overlay {
	case .None:
	case .Inventory:
		set_caption(
			p.inventory_label,
			"Health Potions remaining: %d\n" +
			"Press [Enter] or [Space] to consume one; [I] or [Esc] to close.",
			m.potions,
		)
	case .Spells:
		set_caption(
			p.spells_label,
			"%s\nPress [Tab]/[Right]/[Left] to flip pages; [K]/[Esc] to " +
			"close.",
			SPELL_PAGES[m.spell_page % SPELL_PAGE_COUNT],
		)
	}
}

@(private = "file")
draw_arena :: proc(r: ^render.Renderer, w: ^yg.Widget, data: rawptr) {
	p := (^Input_Modes_Page)(data)
	arena := Arena_Paint {
		c    = render.renderer_canvas(r),
		kind = w.ui.theme.kind,
	}
	render.path_init(&arena.path, context.temp_allocator)
	m := yg.handle_get(p.model)
	draw_grid(&arena)
	draw_effects(&arena, m)
	draw_player(&arena, m)
	draw_spell_slots(&arena, m)
}

@(private = "file")
Arena_Paint :: struct {
	c:    ^render.Canvas,
	kind: yg.Theme_Kind,
	// Reused between shapes.
	path: render.Path2d,
}

@(private = "file")
shown :: proc(a: ^Arena_Paint, color: yg.Theme_Color) -> render.Color {
	return yg.theme_color_resolve(color, a.kind)
}

@(private = "file")
spell_color :: proc(a: ^Arena_Paint, i: int) -> render.Color {
	colors := [SPELL_COUNT]render.Color {
		{1.00, 0.45, 0.18, 1},
		{0.30, 0.80, 1.00, 1},
		{0.75, 0.45, 1.00, 1},
		{1.00, 0.82, 0.25, 1},
	}
	return shown(a, tint_line(colors[i]))
}

@(private = "file")
stroke_circle :: proc(
	a: ^Arena_Paint,
	center: render.Point,
	radius, width: f32,
	color: render.Color,
) {
	render.path_clear(&a.path)
	render.path_arc(&a.path, center, radius, 0, 2 * math.PI)
	render.canvas_set_stroke_style(a.c, color)
	render.canvas_set_line_width(a.c, width)
	render.canvas_stroke(a.c, &a.path)
}

@(private = "file")
stroke_line :: proc(
	a: ^Arena_Paint,
	from, to: render.Point,
	width: f32,
	color: render.Color,
) {
	render.path_clear(&a.path)
	render.path_move_to(&a.path, from)
	render.path_line_to(&a.path, to)
	render.canvas_set_stroke_style(a.c, color)
	render.canvas_set_line_width(a.c, width)
	render.canvas_stroke(a.c, &a.path)
}

@(private = "file")
draw_grid :: proc(a: ^Arena_Paint) {
	render.path_clear(&a.path)
	for x: f32 = 40; x < ARENA_WIDTH; x += 40 {
		render.path_move_to(&a.path, {x, 0})
		render.path_line_to(&a.path, {x, ARENA_HEIGHT})
	}
	for y: f32 = 40; y < ARENA_HEIGHT; y += 40 {
		render.path_move_to(&a.path, {0, y})
		render.path_line_to(&a.path, {ARENA_WIDTH, y})
	}
	grid := yg.theme_color_pair(
		{0.13, 0.17, 0.24, 1},
		{0.84, 0.86, 0.90, 1},
	)
	render.canvas_set_stroke_style(a.c, shown(a, grid))
	render.canvas_set_line_width(a.c, 1)
	render.canvas_stroke(a.c, &a.path)
}

@(private = "file")
draw_effects :: proc(a: ^Arena_Paint, m: ^Input_Modes_Model) {
	for flash, i in m.spell_flash {
		if flash > 0 {
			t := flash / 0.45
			color := spell_color(a, i)
			color.a = t * 0.85
			stroke_circle(a, m.player, 24 + (1 - t) * 58, 3.5, color)
		}
	}
	if m.primary_flash > 0 {
		t := m.primary_flash / 0.20
		render.canvas_set_line_cap(a.c, .Round)
		beam := shown(a, tint_line({1, 0.92, 0.40, t}))
		stroke_line(a, m.player, m.aim, 4, beam)
	}
	if m.secondary_flash > 0 {
		t := m.secondary_flash / 0.35
		pulse := shown(a, tint_line({0.35, 0.85, 1, t}))
		stroke_circle(a, m.player, 20 + (1 - t) * 44, 3, pulse)
	}
}

@(private = "file")
draw_player :: proc(a: ^Arena_Paint, m: ^Input_Modes_Model) {
	aim_line := shown(a, tint_line({0.30, 0.85, 0.72, 0.45}))
	stroke_line(a, m.player, m.aim, 1.5, aim_line)
	body := render.Color{0.45, 0.62, 0.88, 1}
	if m.captured {
		body = {0.24, 0.88, 0.74, 1}
	}
	render.path_clear(&a.path)
	render.path_arc(&a.path, m.player, 14, 0, 2 * math.PI)
	render.canvas_set_fill_style(a.c, shown(a, tint_line(body)))
	render.canvas_fill(a.c, &a.path)

	at := m.aim
	render.path_clear(&a.path)
	render.path_arc(&a.path, at, 9, 0, 2 * math.PI)
	render.path_move_to(&a.path, {at.x - 14, at.y})
	render.path_line_to(&a.path, {at.x + 14, at.y})
	render.path_move_to(&a.path, {at.x, at.y - 14})
	render.path_line_to(&a.path, {at.x, at.y + 14})
	cross := shown(a, tint_line({1, 0.42, 0.42, 0.95}))
	render.canvas_set_stroke_style(a.c, cross)
	render.canvas_set_line_width(a.c, 1.8)
	render.canvas_stroke(a.c, &a.path)
}

@(private = "file")
draw_spell_slots :: proc(a: ^Arena_Paint, m: ^Input_Modes_Model) {
	slot_bg := shown(a, yg.Color_Role.Surface_Raised)
	slot_bg.a *= 0.9
	start := f32(ARENA_WIDTH * 0.5 - 118)
	y := f32(ARENA_HEIGHT - 44)
	for cooldown, i in m.cooldowns {
		x := start + f32(i) * 62
		render.path_clear(&a.path)
		render.path_rect(&a.path, {x, y, 52, 32})
		render.canvas_set_fill_style(a.c, slot_bg)
		render.canvas_fill(a.c, &a.path)
		if cooldown > 0 {
			h := 32 * min(cooldown / spell_cooldown(i), 1)
			color := spell_color(a, i)
			color.a = 0.55
			render.path_clear(&a.path)
			render.path_rect(&a.path, {x, y + 32 - h, 52, h})
			render.canvas_set_fill_style(a.c, color)
			render.canvas_fill(a.c, &a.path)
		}
		render.path_clear(&a.path)
		render.path_rect(&a.path, {x, y, 52, 32})
		render.canvas_set_stroke_style(a.c, spell_color(a, i))
		render.canvas_set_line_width(
			a.c,
			2.5 if m.spell_flash[i] > 0 else 1.2,
		)
		render.canvas_stroke(a.c, &a.path)
	}
}

spell_cooldown :: proc(i: int) -> f32 {
	return 1.5 + 0.5 * f32(i)
}
