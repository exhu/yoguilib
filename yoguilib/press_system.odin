package yoguilib

// Fires the `Press_Action` of widgets pressed by the primary button or an
// activation key. The input and key systems report presses as they happen,
// so a press and release within one loop step is not lost.
//
// A command is fired globally; an event goes through the parent views.
// Auto-repeat follows the newest press, pauses while the pointer is dragged
// off, and stops on release, disable, hide and widget release.

// What holds a press.
Press_Source :: enum u8 {
	Mouse,
	Key,
}

// How the input and key systems reach the press system.
Press_Hooks :: struct {
	// `source` starts to press `w`, which is enabled.
	begin: proc(ui: ^Ui, w: ^Widget, source: Press_Source),
	// `activated` if it was released properly: over `w`, or with `w` still
	// focused.
	end:   proc(ui: ^Ui, w: ^Widget, source: Press_Source, activated: bool),
}

Press_System :: struct {
	using system: Widget_System,
	hooks:        Press_Hooks,
	// Widget whose action repeats.
	repeating:    Widget_Handle,
	source:       Press_Source,
	timer:        Timer_Id,
	// True until the first repeat.
	in_delay:     bool,
}

ui_require_press_system :: proc(
	ui: ^Ui,
	loc := #caller_location,
) -> ^Press_System {
	if s := ui_find_system(ui, &PRESS_PROCS); s != nil {
		return (^Press_System)(s.data)
	}
	s := new(Press_System, ui.allocator, loc)
	s.allocator = ui.allocator
	s.procs = &PRESS_PROCS
	s.data = s
	s.phases = {.Pre_Layout, .Post_Layout}
	s.hooks = {press_begin, press_end}
	ui.press = &s.hooks
	ui_register_system(ui, s, loc)
	return s
}

// The nearest widget at or above `w` with a `Press_State`.
press_state_owner :: proc(w: ^Widget) -> ^Widget {
	w := w
	for w != nil && w.press_state == nil {
		w = w.parent
	}
	return w
}

// Moves the one mark of `Press_State.by_mouse` or `by_key` to `next`.
press_mark_move :: proc(
	ui: ^Ui,
	mark: ^Widget_Handle,
	next: ^Widget,
	by_key: bool,
) {
	handle := next.handle if next != nil else Widget_Handle{}
	if handle == mark^ {
		return
	}
	set :: proc(w: ^Widget, by_key, value: bool) {
		if w == nil || w.press_state == nil {
			return
		}
		if by_key {
			w.press_state.by_key = value
		} else {
			w.press_state.by_mouse = value
		}
	}
	set(ui_widget(ui, mark^), by_key, false)
	mark^ = handle
	set(next, by_key, true)
	ui_request_system_update(ui)
}

@(private = "file", rodata)
PRESS_PROCS := Widget_System_Procs {
	on_unregister = proc(s: ^Widget_System) {
		press_stop_repeat((^Press_System)(s.data))
		s.ui.press = nil
	},
	on_timer = proc(
		s: ^Widget_System,
		ctx: ^System_Context,
		id: Timer_Id,
		dt: f32,
	) {
		p := (^Press_System)(s.data)
		if id != p.timer {
			return
		}
		w := press_repeating(p)
		if w == nil {
			return
		}
		action := w.press_action
		if p.in_delay {
			p.in_delay = false
			interval := action.repeat.interval_ms
			p.timer = system_start_timer(
				p,
				int(interval if interval > 0 else 80),
				.Repeat,
			)
		}
		// a widget without a `Press_State` is pressed until released
		state := press_state_owner(w)
		if state != nil {
			s := state.press_state
			if !(s.by_mouse if p.source == .Mouse else s.by_key) {
				return
			}
		}
		press_fire(ctx.ui, w, true)
	},
	on_models_changed = proc(s: ^Widget_System, ctx: ^System_Context) -> bool {
		press_repeating((^Press_System)(s.data))
		press_sync_commands(ctx.unclipped)
		return true
	},
	pre_layout = proc(s: ^Widget_System, ctx: ^System_Context) {
		press_repeating((^Press_System)(s.data))
		press_sync_commands(ctx.unclipped)
	},
	post_layout = proc(s: ^Widget_System, ctx: ^System_Context) {
		press_repeating((^Press_System)(s.data))
		press_sync_commands(ctx.visible)
	},
	on_widget_released = proc(s: ^Widget_System, w: ^Widget) {
		p := (^Press_System)(s.data)
		if p.repeating == w.handle {
			press_stop_repeat(p)
		}
	},
	destroy = system_free,
}

// The repeating widget; stops a repeat which can no longer go on.
@(private = "file")
press_repeating :: proc(p: ^Press_System) -> ^Widget {
	if p.repeating == {} {
		return nil
	}
	w := ui_widget(p.ui, p.repeating)
	if w == nil || w.press_action == nil || !widget_is_usable(w) {
		press_stop_repeat(p)
		return nil
	}
	return w
}

@(private = "file")
press_stop_repeat :: proc(p: ^Press_System) {
	system_stop_timer(p, &p.timer)
	p.repeating = {}
	p.in_delay = false
}

@(private = "file")
press_begin :: proc(ui: ^Ui, w: ^Widget, source: Press_Source) {
	p := ui_require_press_system(ui)
	press_stop_repeat(p)
	action := w.press_action
	if action == nil || action.trigger != .Press {
		return
	}
	press_fire(ui, w, false)
	if action.repeat.enabled {
		p.repeating = w.handle
		p.source = source
		p.in_delay = true
		delay := action.repeat.delay_ms
		p.timer = system_start_timer(
			p,
			int(delay if delay > 0 else 400),
			.One_Shot,
		)
	}
}

@(private = "file")
press_end :: proc(ui: ^Ui, w: ^Widget, source: Press_Source, activated: bool) {
	p := ui_require_press_system(ui)
	if p.repeating == w.handle && p.source == source {
		press_stop_repeat(p)
	}
	action := w.press_action
	if activated && action != nil && action.trigger == .Release {
		press_fire(ui, w, false)
	}
}

@(private = "file")
press_fire :: proc(ui: ^Ui, w: ^Widget, repeat: bool) {
	action := w.press_action
	assert(
		action.command == 0 || action.event == 0,
		"a Press_Action has either a command or an event",
	)
	if action.command != 0 {
		action.binding.fire(action.binding.data, action.command, repeat)
	} else if action.event != 0 {
		ui_pass_view_event(ui, w, action.event)
	}
}

// Copies the enabled state of commands to `input_disabled`, and the checked
// state of checkable ones to `State_Look.is_checked`.
@(private = "file")
press_sync_commands :: proc(visible: []Visible_Widget) {
	for v in visible {
		w := v.widget
		a := w.press_action
		if a == nil || a.command == 0 {
			continue
		}
		version := a.binding.version(a.binding.data)
		if version == a.seen {
			continue
		}
		a.seen = version
		enabled, checked, checkable := a.binding.state(
			a.binding.data,
			a.command,
		)
		widget_update_input_enabled(w, enabled)
		if checkable && w.state_look != nil {
			w.state_look.is_checked = checked
		}
	}
}
