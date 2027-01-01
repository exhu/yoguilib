package main

// The controller of the input modes page and the system which captures the
// input of a rebinding.

import "core:fmt"
import sdl "vendor:sdl3"

import yg "../../yoguilib"
import "../../yoguilib/commands"

PLAYER_SPEED :: 210
PAD_AIM_SPEED :: 280
STICK_DEADZONE :: 0.15
ARENA_MARGIN :: 20

// While listening, takes the next key, mouse button or gamepad button.
Rebind_Capture :: struct {
	using system:  yg.Widget_System,
	captured:      yg.View_Event(commands.Trigger),
	cancelled:     yg.Event_Id,
	listening:     bool,
}

@(private = "file")
is_modifier :: proc(sc: sdl.Scancode) -> bool {
	#partial switch sc {
	case .LCTRL, .RCTRL, .LSHIFT, .RSHIFT, .LALT, .RALT, .LGUI, .RGUI:
		return true
	}
	return false
}

@(private = "file", rodata)
REBIND_PROCS := yg.Widget_System_Procs {
	handle_capture_event = proc(
		sys: ^yg.Widget_System,
		ev: yg.App_Event,
		ctx: ^yg.System_Context,
	) -> (
		result: yg.System_Event_Result,
	) {
		s := (^Rebind_Capture)(sys.data)
		if !s.listening {
			return
		}
		trigger: commands.Trigger
		#partial switch k in ev.data {
		case yg.Key_Data:
			if !k.down {
				return
			}
			if k.repeat || is_modifier(k.scancode) {
				return {true, false}
			}
			if k.key == sdl.K_ESCAPE || k.scancode == .ESCAPE {
				s.listening = false
				yg.ui_send_event(
					ctx.ui,
					{data = yg.View_Data{id = s.cancelled}},
				)
				return {true, false}
			}
			kept := sdl.KMOD_CTRL + sdl.KMOD_ALT + sdl.KMOD_SHIFT
			kept += sdl.KMOD_GUI
			trigger = yg.Key_Chord{k.key, k.scancode, k.mod & kept}
		case yg.Mouse_Button_Data:
			if !k.down || k.button == 0 || k.button > u8(max(yg.Mouse_Button)) {
				return
			}
			trigger = yg.Mouse_Chord{yg.Mouse_Button(k.button), {}}
		case yg.Gamepad_Button_Data:
			if !k.down || k.button == .INVALID {
				return
			}
			trigger = k.button
		case:
			return
		}
		s.listening = false
		yg.ui_send_event(
			ctx.ui,
			yg.view_event_make(s.captured, {}, trigger),
		)
		return {true, false}
	},
}

input_modes_push :: proc(p: ^Input_Modes_Page, root: ^yg.Widget) {
	demo := p.demo
	ui := demo.ui
	s := &p.capture
	s.procs = &REBIND_PROCS
	s.data = s
	s.allocator = demo.allocator
	s.phases = {.Capture}
	// before the command registry
	s.capture_priority = -150
	s.captured = p.events.rebind_captured
	s.cancelled = p.events.rebind_cancelled
	yg.ui_register_system(ui, s)
	slots := [3]yg.Model_Slot_Id {
		p.model.model.slot,
		ui.input_state.slot,
		commands.registry_of(ui).changes.slot,
	}
	page_watch(demo, root, input_modes_update, p, ..slots[:])
	page_push(p, &INPUT_MODES_PROCS, ..slots[:])
	input_modes_status(p)
}

@(private = "file")
input_modes_update :: proc(data: rawptr) {
	input_modes_sync((^Input_Modes_Page)(data))
}

@(private = "file")
input_modes_status :: proc(p: ^Input_Modes_Page) {
	set := p.demo.ui
	demo_page_status(
		p.demo,
		p.index,
		fmt.tprintf(
			"Mode: %s | Contexts: %s | Last: %s",
			input_mode_name(set),
			context_chain(set),
			yg.handle_get(p.model).last_command,
		),
	)
}

// Commits the change of the model made between `yg.handle_edit` and this.
@(private = "file")
commit :: proc(p: ^Input_Modes_Page) {
	yg.handle_commit(p.model)
}

@(private = "file")
needs_animation :: proc(m: ^Input_Modes_Model) -> bool {
	if m.moving != {} || m.pad_left != {} || m.pad_right != {} {
		return true
	}
	for i in 0 ..< SPELL_COUNT {
		if m.cooldowns[i] > 0 || m.spell_flash[i] > 0 {
			return true
		}
	}
	return m.primary_flash > 0 || m.secondary_flash > 0
}

// Runs the animation timer only while something moves.
@(private = "file")
sync_timer :: proc(p: ^Input_Modes_Page) {
	if !needs_animation(yg.handle_get(p.model)) {
		yg.controller_stop_timer(p, &p.anim_timer)
	} else if p.anim_timer == yg.INVALID_TIMER_ID {
		p.anim_timer = yg.controller_start_timer(p, 16, .Repeat)
	}
}

@(private = "file")
log_command :: proc(
	m: ^Input_Modes_Model,
	name: string,
	payload: commands.Command_Payload,
) {
	m.last_command = name
	sources := [commands.Source]string {
		.Key     = "key",
		.Mouse   = "mouse",
		.Gamepad = "gamepad",
		.Button  = "button",
		.Menu    = "menu",
		.Api     = "api",
	}
	m.last_source = sources[payload.source]
	m.last_phase = "press" if payload.phase == .Press else "release"
}

@(private = "file")
close_overlay :: proc(p: ^Input_Modes_Page, overlay: Arena_Overlay) {
	name := INVENTORY_CONTEXT if overlay == .Inventory else SPELLS_CONTEXT
	yg.ui_pop_input_context(p.demo.ui, name)
	if yg.handle_get(p.model).overlay == overlay {
		yg.handle_edit(p.model).overlay = .None
		commit(p)
	}
}

@(private = "file")
close_active_overlay :: proc(p: ^Input_Modes_Page) {
	if overlay := yg.handle_get(p.model).overlay; overlay != .None {
		close_overlay(p, overlay)
	}
}

@(private = "file")
toggle_overlay :: proc(p: ^Input_Modes_Page, overlay: Arena_Overlay) {
	if yg.handle_get(p.model).overlay == overlay {
		close_overlay(p, overlay)
		return
	}
	close_active_overlay(p)
	ui := p.demo.ui
	yg.ui_leave_captured_mode(ui)
	name := INVENTORY_CONTEXT if overlay == .Inventory else SPELLS_CONTEXT
	yg.ui_push_input_context(ui, name, true)
	yg.handle_edit(p.model).overlay = overlay
	commit(p)
}

@(private = "file")
use_item :: proc(
	p: ^Input_Modes_Page,
	name: string,
	payload: commands.Command_Payload,
) {
	m := yg.handle_edit(p.model)
	m.potions = max(m.potions - 1, 0)
	log_command(m, name, payload)
	commit(p)
}

@(private = "file")
step_spell_page :: proc(
	p: ^Input_Modes_Page,
	delta: int,
	name: string,
	source: commands.Source,
) {
	m := yg.handle_edit(p.model)
	m.spell_page =
		(m.spell_page + SPELL_PAGE_COUNT + delta) % SPELL_PAGE_COUNT
	log_command(m, name, {source = source})
	commit(p)
}

@(private = "file")
set_rebind_status :: proc(p: ^Input_Modes_Page, status: string) {
	owned_set(&p.rebind_status, status, p.demo.allocator)
	yg.handle_get(p.model).rebind_status = p.rebind_status
}

@(private = "file")
set_json_status :: proc(p: ^Input_Modes_Page, status: string) {
	owned_set(&p.json_status, status, p.demo.allocator)
	m := yg.handle_edit(p.model)
	m.json_status = p.json_status
	commit(p)
}

@(private = "file")
stop_listening :: proc(p: ^Input_Modes_Page) {
	p.capture.listening = false
	yg.ui_pop_input_context(p.demo.ui, REBIND_CONTEXT)
}

@(private = "file")
cancel_rebind :: proc(p: ^Input_Modes_Page, report: bool) {
	stop_listening(p)
	if yg.handle_get(p.model).rebind_target >= 0 || report {
		m := yg.handle_edit(p.model)
		m.rebind_target = -1
		if report {
			set_rebind_status(p, "Rebind cancelled.")
		}
		commit(p)
	}
}

@(private = "file")
begin_rebind :: proc(p: ^Input_Modes_Page, index: int) {
	ui := p.demo.ui
	cancel_rebind(p, false)
	close_active_overlay(p)
	yg.ui_leave_captured_mode(ui)
	yg.ui_push_input_context(ui, REBIND_CONTEXT, true)
	p.capture.listening = true
	r := commands.registry_of(ui)
	name := commands.label(r, arena_rebindable(&p.commands, index).id)
	m := yg.handle_edit(p.model)
	m.rebind_target = index
	set_rebind_status(
		p,
		fmt.tprintf(
			"Listening for '%s': press key, mouse, or pad button (Esc " +
			"cancels)...",
			name,
		),
	)
	commit(p)
}

@(private = "file")
apply_rebind :: proc(p: ^Input_Modes_Page, trigger: commands.Trigger) {
	index := yg.handle_get(p.model).rebind_target
	r := commands.registry_of(p.demo.ui)
	id := arena_rebindable(&p.commands, index).id
	result := commands.rebind(
		r,
		{
			trigger = trigger,
			command = id,
			context_name = yg.CAPTURED_INPUT_CONTEXT,
		},
		swap = true,
	)
	stop_listening(p)
	shown := commands.trigger_name(trigger, context.temp_allocator)
	status := fmt.tprintf(
		"Rebound '%s' to %s.",
		commands.label(r, id),
		shown,
	)
	if result.displaced != 0 {
		status = fmt.tprintf(
			"Rebound '%s' to %s (swapped with '%s').",
			commands.label(r, id),
			shown,
			commands.label(r, result.displaced),
		)
	}
	m := yg.handle_edit(p.model)
	m.rebind_target = -1
	set_rebind_status(p, status)
	commit(p)
}

@(private = "file")
export_overrides :: proc(p: ^Input_Modes_Page) {
	allocator := p.demo.allocator
	delete(p.exported_json, allocator)
	p.exported_json = commands.export_overrides(
		commands.registry_of(p.demo.ui),
		allocator,
	)
	yg.handle_get(p.model).exported_json = p.exported_json
	set_json_status(
		p,
		fmt.tprintf(
			"Exported %d bytes of override JSON.",
			len(p.exported_json),
		),
	)
}

@(private = "file")
import_overrides :: proc(p: ^Input_Modes_Page) {
	json := p.exported_json
	if json == "" {
		set_json_status(
			p,
			"Nothing exported yet: click Export JSON first.",
		)
		return
	}
	result := commands.import_overrides(
		commands.registry_of(p.demo.ui),
		json,
	)
	set_json_status(
		p,
		fmt.tprintf(
			"Re-imported JSON (%d bytes): %d applied, %d skipped.",
			len(json),
			result.applied,
			result.skipped,
		),
	)
}

@(private = "file")
cleanup_modes :: proc(p: ^Input_Modes_Page) {
	ui := p.demo.ui
	yg.controller_stop_timer(p, &p.anim_timer)
	p.capture.listening = false
	if yg.ui_captured_widget(ui) == p.arena {
		yg.ui_leave_captured_mode(ui)
	}
	yg.ui_pop_input_context(ui, INVENTORY_CONTEXT)
	yg.ui_pop_input_context(ui, SPELLS_CONTEXT)
	yg.ui_pop_input_context(ui, REBIND_CONTEXT)
	m := yg.handle_get(p.model)
	if m.captured ||
	   m.overlay != .None ||
	   m.rebind_target >= 0 ||
	   m.moving != {} {
		yg.model_edit(m)
		m.captured = false
		m.overlay = .None
		m.rebind_target = -1
		m.moving = {}
		yg.model_commit(m)
	}
}

@(private = "file")
clamp_to_arena :: proc(v: [2]f32) -> [2]f32 {
	return {
		clamp(v.x, ARENA_MARGIN, ARENA_WIDTH - ARENA_MARGIN),
		clamp(v.y, ARENA_MARGIN, ARENA_HEIGHT - ARENA_MARGIN),
	}
}

@(private = "file")
step_arena :: proc(p: ^Input_Modes_Page, dt: f32) {
	m := yg.handle_edit(p.model)
	v := [2]f32 {
		f32(int(m.moving[3])) - f32(int(m.moving[2])),
		f32(int(m.moving[1])) - f32(int(m.moving[0])),
	}
	v += {m.pad_left.x, m.pad_left.y}
	player := [2]f32{m.player.x, m.player.y} + v * (PLAYER_SPEED * dt)
	player = clamp_to_arena(player)
	m.player = {player.x, player.y}
	if m.pad_right != {} {
		aim := [2]f32{m.aim.x, m.aim.y}
		aim += {m.pad_right.x, m.pad_right.y} * (PAD_AIM_SPEED * dt)
		aim = clamp_to_arena(aim)
		m.aim = {aim.x, aim.y}
	}
	for i in 0 ..< SPELL_COUNT {
		m.cooldowns[i] = max(0, m.cooldowns[i] - dt)
		m.spell_flash[i] = max(0, m.spell_flash[i] - dt)
	}
	m.primary_flash = max(0, m.primary_flash - dt)
	m.secondary_flash = max(0, m.secondary_flash - dt)
	commit(p)
}

// The command events of the arena.
@(private = "file")
arena_command :: proc(p: ^Input_Modes_Page, ev: yg.App_Event) -> bool {
	data := ev.data.(yg.View_Data)
	c := &p.commands
	payload, ok := yg.payload_get(data.payload, commands.Command_Payload)
	if !ok {
		return false
	}
	for i in 0 ..< SPELL_COUNT {
		if data.id == arena_rebindable(c, i).id {
			names := [SPELL_COUNT]string {
				"spell1",
				"spell2",
				"spell3",
				"spell4",
			}
			m := yg.handle_edit(p.model)
			m.cooldowns[i] = spell_cooldown(i)
			m.spell_flash[i] = 0.45
			log_command(m, names[i], payload)
			commit(p)
			sync_timer(p)
			return true
		}
	}
	move := -1
	switch data.id {
	case c.move_up.id:
		move = 0
	case c.move_down.id:
		move = 1
	case c.move_left.id:
		move = 2
	case c.move_right.id:
		move = 3
	case c.primary_fire.id, c.secondary_fire.id:
		m := yg.handle_edit(p.model)
		if data.id == c.primary_fire.id {
			m.primary_flash = 0.20
			log_command(m, "primaryFire", payload)
		} else {
			m.secondary_flash = 0.35
			log_command(m, "secondaryFire", payload)
		}
		commit(p)
		sync_timer(p)
	case c.toggle_inventory.id, c.toggle_spells.id:
		inventory := data.id == c.toggle_inventory.id
		m := yg.handle_edit(p.model)
		log_command(
			m,
			"toggleInventory" if inventory else "toggleSpells",
			payload,
		)
		commit(p)
		toggle_overlay(p, .Inventory if inventory else .Spells)
	case c.close_inventory.id, c.close_spells.id:
		inventory := data.id == c.close_inventory.id
		m := yg.handle_edit(p.model)
		log_command(
			m,
			"closeInventory" if inventory else "closeSpells",
			payload,
		)
		commit(p)
		close_overlay(p, .Inventory if inventory else .Spells)
	case c.use_item.id:
		use_item(p, "useItem", payload)
	case c.next_spell_page.id:
		step_spell_page(p, 1, "nextSpellPage", payload.source)
	case c.prev_spell_page.id:
		step_spell_page(p, -1, "prevSpellPage", payload.source)
	case:
		return false
	}
	if move >= 0 {
		m := yg.handle_edit(p.model)
		m.moving[move] = payload.phase == .Press
		names := [4]string{"moveUp", "moveDown", "moveLeft", "moveRight"}
		log_command(m, names[move], payload)
		commit(p)
		sync_timer(p)
	}
	return true
}

@(private = "file")
view_event :: proc(p: ^Input_Modes_Page, ev: yg.App_Event) -> bool {
	data := ev.data.(yg.View_Data)
	ui := p.demo.ui
	e := &p.events
	switch data.id {
	case e.viewport_enter, e.viewport_leave:
		m := yg.handle_edit(p.model)
		m.captured = data.id == e.viewport_enter
		if !m.captured {
			m.moving = {}
		}
		commit(p)
		sync_timer(p)
	case e.viewport_move:
		mouse, ok := yg.payload_get(data.payload, yg.Mouse_Event_Value)
		// the pointer passing over does not aim
		if !ok || yg.ui_captured_widget(ui) != p.arena || mouse.rel == {} {
			return true
		}
		m := yg.handle_edit(p.model)
		aim := clamp_to_arena(
			{m.aim.x + mouse.rel.x, m.aim.y + mouse.rel.y},
		)
		m.aim = {aim.x, aim.y}
		commit(p)
	case e.enter_capture:
		close_active_overlay(p)
		yg.ui_enter_captured_mode(ui, p.arena)
	case e.open_inventory:
		toggle_overlay(p, .Inventory)
	case e.open_spells:
		toggle_overlay(p, .Spells)
	case e.close_inventory:
		close_overlay(p, .Inventory)
	case e.close_spells:
		close_overlay(p, .Spells)
	case e.use_item:
		use_item(p, "Use Item", {source = .Button})
	case e.prev_spell_page:
		step_spell_page(p, -1, "Prev Spell Page", .Button)
	case e.next_spell_page:
		step_spell_page(p, 1, "Next Spell Page", .Button)
	case e.rebind_captured.id:
		if yg.handle_get(p.model).rebind_target >= 0 {
			apply_rebind(p, yg.view_event_payload(e.rebind_captured, ev))
		}
	case e.rebind_cancelled:
		cancel_rebind(p, true)
	case e.reset_defaults:
		cancel_rebind(p, false)
		commands.reset_all_bindings(commands.registry_of(ui))
		yg.handle_edit(p.model)
		set_rebind_status(p, "All bindings reset to defaults.")
		commit(p)
	case e.export_json:
		export_overrides(p)
	case e.import_json:
		import_overrides(p)
	case:
		for i in 0 ..< REBINDABLE_COUNT {
			if data.id == rebind_event(e, i) {
				begin_rebind(p, i)
				return true
			}
		}
		return arena_command(p, ev)
	}
	return true
}

@(private = "file", rodata)
INPUT_MODES_PROCS := yg.Controller_Procs {
	on_pop = proc(c: ^yg.Controller) {
		p := (^Input_Modes_Page)(c.data)
		cleanup_modes(p)
		yg.ui_unregister_system(p.demo.ui, &p.capture)
	},
	on_models_changed = proc(c: ^yg.Controller) {
		p := (^Input_Modes_Page)(c.data)
		if !page_is_active(p) {
			cleanup_modes(p)
		}
		input_modes_status(p)
	},
	on_timer = proc(c: ^yg.Controller, id: yg.Timer_Id, dt: f32) {
		p := (^Input_Modes_Page)(c.data)
		if id != p.anim_timer {
			return
		}
		step_arena(p, clamp(dt, 0, 0.1))
		sync_timer(p)
	},
	handle_event = proc(c: ^yg.Controller, ev: yg.App_Event) -> bool {
		p := (^Input_Modes_Page)(c.data)
		if !page_is_active(p) {
			return false
		}
		ui := p.demo.ui
		#partial switch k in ev.data {
		case yg.Key_Data:
			// Enter on the focused viewport captures
			if k.down &&
			   !k.repeat &&
			   k.mod &
				   (sdl.KMOD_CTRL +
						   sdl.KMOD_SHIFT +
						   sdl.KMOD_ALT +
						   sdl.KMOD_GUI) ==
				   {} &&
			   (k.key == sdl.K_RETURN || k.scancode == .RETURN) &&
			   yg.ui_widget(ui, ui.focused) == p.arena &&
			   yg.ui_captured_widget(ui) == nil {
				yg.ui_enter_captured_mode(ui, p.arena)
				return true
			}
		case yg.Gamepad_Axis_Data:
			value := k.normalized
			if abs(value) < STICK_DEADZONE {
				value = 0
			}
			m := yg.handle_get(p.model)
			pad: ^f32
			#partial switch k.axis {
			case .LEFTX:
				pad = &m.pad_left.x
			case .LEFTY:
				pad = &m.pad_left.y
			case .RIGHTX:
				pad = &m.pad_right.x
			case .RIGHTY:
				pad = &m.pad_right.y
			case:
				return false
			}
			if pad^ != value {
				yg.model_edit(m)
				pad^ = value
				yg.model_commit(m)
				sync_timer(p)
			}
			return true
		case yg.View_Data:
			return view_event(p, ev)
		}
		return false
	},
}
