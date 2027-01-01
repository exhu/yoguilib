package yoguilib

// The Alt+key shortcuts of controls and their underlined letters while Alt is
// held.
//
// - Runs before all other systems, so it wins over commands and controllers.
// - One match focuses the target and, for `.Activate`, presses it until the
//   key goes up. The focus moves first, so that an edited text field commits
//   before the event of the button.
// - Several matches focus the next one after the focused, in tree order.
// - Targets which are hidden, disabled or outside the scope do not count.
// - The key down is consumed, and so are its repeats and the text it types.
// - Does nothing while a popup menu is open or a viewport is captured. Alt
//   itself is never consumed.

import sdl "vendor:sdl3"

Access_Key_System :: struct {
	using system: Widget_System,
	// Exactly Alt is held.
	alt_held:     bool,
	// The access key still held after it did something; `UNKNOWN` for none.
	held_key:     sdl.Scancode,
	// Widgets with a shown letter.
	shown:        [dynamic]Widget_Handle,
}

ui_require_access_key_system :: proc(ui: ^Ui, loc := #caller_location) {
	if ui_find_system(ui, &ACCESS_PROCS) != nil {
		return
	}
	ui_require_focus_system(ui, loc)
	ui_require_key_activation_system(ui, loc)
	s := new(Access_Key_System, ui.allocator, loc)
	s.allocator = ui.allocator
	s.shown.allocator = ui.allocator
	s.procs = &ACCESS_PROCS
	s.data = s
	// after the systems which show, add or enable widgets
	s.priority = 10
	s.capture_priority = -300
	s.phases = {.Capture, .Pre_Layout}
	ui_register_system(ui, s, loc)
}

// An ASCII letter or digit.
is_access_key :: proc(r: rune) -> bool {
	switch r {
	case 'a' ..= 'z', 'A' ..= 'Z', '0' ..= '9':
		return true
	}
	return false
}

// AltGr, which has the scancode of the right Alt, is not Alt.
@(private = "file")
own_mod :: proc(k: Key_Data) -> sdl.Keymod {
	if k.key == sdl.K_MODE {
		return {.MODE}
	}
	return mod_bit_from_key(k.key, k.scancode)
}

// Lock keys are ignored.
@(private = "file")
is_only_alt :: proc(mods: sdl.Keymod) -> bool {
	others := sdl.KMOD_CTRL | sdl.KMOD_SHIFT | sdl.KMOD_GUI | {.MODE}
	return mods & sdl.KMOD_ALT != {} && mods & others == {}
}

@(private = "file")
track_alt :: proc(s: ^Access_Key_System, mods: sdl.Keymod) -> bool {
	held := is_only_alt(mods)
	changed := held != s.alt_held
	s.alt_held = held
	return changed
}

// The control of the access key of `w` if it works now.
@(private = "file")
access_target :: proc(w, scope: ^Widget) -> ^Widget {
	a := w.access_key
	if a == nil {
		return nil
	}
	target := w
	if a.target != {} {
		target = ui_widget(w.ui, a.target)
	}
	if !widget_is_usable(target) ||
	   (target != scope && !widget_is_child_of(target, scope)) {
		return nil
	}
	return target
}

@(private = "file")
Access_Match :: struct {
	target: ^Widget,
	action: Access_Key_Action,
}

// The targets of `key` in the subtree of `w`, each once. Hidden widgets are
// searched too: a checkbox without a caption has its key on a hidden label.
@(private = "file")
collect_matches :: proc(
	w, scope: ^Widget,
	key: u8,
	out: ^[dynamic]Access_Match,
) {
	if w.access_key != nil && w.access_key.key == key {
		if target := access_target(w, scope); target != nil {
			found := false
			for m in out {
				found |= m.target == target
			}
			if !found {
				append(out, Access_Match{target, w.access_key.action})
			}
		}
	}
	for child in w.children {
		collect_matches(child, scope, key, out)
	}
}

@(private = "file")
run_matches :: proc(ui: ^Ui, matches: []Access_Match, scancode: sdl.Scancode) {
	if len(matches) > 1 {
		// focus the one after the focused, skipping unfocusable ones
		next := 0
		for m, i in matches {
			if m.target.handle == ui.focused {
				next = i + 1
			}
		}
		for i in 0 ..< len(matches) {
			target := matches[(next + i) % len(matches)].target
			ui_focus_widget(ui, target)
			if ui.focused == target.handle {
				return
			}
		}
		return
	}
	target := matches[0].target
	if target.focus != nil {
		ui_focus_widget(ui, target)
	}
	if matches[0].action == .Activate {
		ui_press_by_key(ui, target, scancode)
	}
}

// The popup menu layer is shown only while a menu is open.
@(private = "file")
menu_is_open :: proc(ui: ^Ui) -> bool {
	layer := ui_layer(ui, .Popup_Menu)
	return layer != nil && !layer.hidden
}

@(private = "file")
access_key_down :: proc(
	s: ^Access_Key_System,
	k: Key_Data,
	ctx: ^System_Context,
) -> bool {
	if k.repeat && k.scancode == s.held_key && s.held_key != .UNKNOWN {
		return true
	}
	if !k.repeat && mod_bit_from_key(k.key, k.scancode) == {} {
		// text which follows belongs to the newer key
		s.held_key = .UNKNOWN
	}
	ui := ctx.ui
	if !s.alt_held ||
	   !is_access_key(rune(k.key)) ||
	   ui_widget(ui, ui.captured) != nil ||
	   menu_is_open(ui) {
		return false
	}
	scope := focus_scope_root(ctx.root)
	if scope == nil {
		return false
	}
	matches := make([dynamic]Access_Match, context.temp_allocator)
	collect_matches(scope, scope, u8(k.key), &matches)
	if len(matches) == 0 {
		return false
	}
	if !k.repeat {
		s.held_key = k.scancode
		run_matches(ui, matches[:], k.scancode)
	}
	return true
}

@(private = "file")
set_shown :: proc(w: ^Widget, shown: bool) {
	if w.access_key != nil && assign_if_changed(&w.access_key.shown, shown) {
		widget_update(w, .Visuals)
	}
}

@(private = "file", rodata)
ACCESS_PROCS := Widget_System_Procs {
	handle_capture_event = proc(
		sys: ^Widget_System,
		ev: App_Event,
		ctx: ^System_Context,
	) -> (
		result: System_Event_Result,
	) {
		s := (^Access_Key_System)(sys.data)
		#partial switch v in ev.data {
		case Key_Data:
			if v.down {
				changed := track_alt(s, v.mod | own_mod(v))
				result.consumed = access_key_down(s, v, ctx)
				result.request_pipeline_pass = changed || result.consumed
			} else {
				if v.scancode == s.held_key {
					s.held_key = .UNKNOWN
				}
				result.request_pipeline_pass = track_alt(s, v.mod - own_mod(v))
			}
		case Text_Input_Data:
			result.consumed = s.held_key != .UNKNOWN
		case Window_Data:
			if v.kind == .Focus_Lost {
				s.held_key = .UNKNOWN
				result.request_pipeline_pass = track_alt(s, {})
			}
		}
		return
	},
	pre_layout = proc(sys: ^Widget_System, ctx: ^System_Context) {
		s := (^Access_Key_System)(sys.data)
		ui := ctx.ui
		scope: ^Widget
		if s.alt_held &&
		   ui_widget(ui, ui.captured) == nil &&
		   !menu_is_open(ui) {
			scope = focus_scope_root(ctx.root)
		}
		#reverse for h, i in s.shown {
			w := ui_widget(ui, h)
			if w != nil && scope != nil && access_target(w, scope) != nil {
				continue
			}
			if w != nil {
				set_shown(w, false)
			}
			unordered_remove(&s.shown, i)
		}
		if scope == nil {
			return
		}
		for v in ctx.unclipped {
			if access_target(v.widget, scope) != nil &&
			   v.widget.access_key != nil &&
			   !v.widget.access_key.shown {
				set_shown(v.widget, true)
				append(&s.shown, v.widget.handle)
			}
		}
	},
	destroy = proc(sys: ^Widget_System) {
		s := (^Access_Key_System)(sys.data)
		delete(s.shown)
		system_free(s)
	},
}
