package yoguilib

// Keyboard focus. The focus tree comes from the widget tree: `Focus` marks
// focusable widgets, `focus_root` starts a group and the last shown and
// enabled `modal_root` sets the scope.
//
// - Tab and Shift+Tab (repeats too) cycle inside the focused group.
// - F6 and Shift+F6 move to the next or previous group with members and
//   restore its last focused one.
// - These keys are handled before the controllers, unless the focus is
//   inside a `Key_Events` which captures `any_key`.
// - A button press focuses the nearest focusable widget at or above the hit
//   one (not consumed).
// - In captured viewport mode only Esc (leaves it) and F6 are handled.

import sdl "vendor:sdl3"

@(private)
Focus_Group :: struct {
	root:  ^Widget,
	// Tab stops.
	count: int,
}

@(private)
Focus_Member :: struct {
	widget: ^Widget,
	group:  int,
}

@(private)
Group_Memory :: struct {
	root, member: Widget_Handle,
}

Focus_System :: struct {
	using system: Widget_System,
	// Rebuilt before each use; pointers do not outlive the event.
	groups:       [dynamic]Focus_Group,
	members:      [dynamic]Focus_Member,
	memory:       [dynamic]Group_Memory,
	// Focus before captured mode.
	pre_capture:  Widget_Handle,
	// Input context pushed by captured mode; borrowed.
	capture_ctx:  string,
}

ui_require_focus_system :: proc(
	ui: ^Ui,
	loc := #caller_location,
) -> ^Focus_System {
	if s := ui_find_system(ui, &FOCUS_PROCS); s != nil {
		return (^Focus_System)(s.data)
	}
	s := new(Focus_System, ui.allocator, loc)
	s.allocator = ui.allocator
	s.groups.allocator = ui.allocator
	s.members.allocator = ui.allocator
	s.memory.allocator = ui.allocator
	s.procs = &FOCUS_PROCS
	s.data = s
	s.priority = -100
	s.phases = {.Capture, .Event, .Pre_Layout}
	ui_register_system(ui, s, loc)
	ui_require_focus_ring(ui, loc)
	return s
}

// The focused widget, or nil.
ui_focused_widget :: proc(ui: ^Ui) -> ^Widget {
	return ui_widget(ui, ui.focused)
}

// Focuses `w`, showing the focus unless `visible` is unset; does nothing if
// it cannot be focused in the current scope.
ui_focus_widget :: proc(
	ui: ^Ui,
	w: ^Widget,
	visible := true,
	loc := #caller_location,
) {
	s := ui_require_focus_system(ui, loc)
	focus_rebuild(s, w)
	if i := focus_member_index(s, w); i >= 0 {
		focus_member(s, i, visible)
	}
}

// Focuses the remembered or first member of the group named `name`. False if
// the scope has no such group with members.
ui_focus_group :: proc(ui: ^Ui, name: string) -> bool {
	s := ui_require_focus_system(ui)
	focus_rebuild(s, ui_focused_widget(ui))
	if name == "" {
		return false
	}
	for g, i in s.groups {
		if g.root.focus != nil && g.root.focus.group_name == name {
			if g.count == 0 {
				return false
			}
			focus_member(s, focus_remembered_or_first(s, i), true)
			return true
		}
	}
	return false
}

ui_clear_focus :: proc(ui: ^Ui) {
	s := ui_require_focus_system(ui)
	focus_change(s, nil, nil, false)
}

// The focus scope: the last shown and enabled `modal_root` in pre-order,
// else `root`.
focus_scope_root :: proc(root: ^Widget) -> ^Widget {
	find :: proc(w: ^Widget, found: ^^Widget) {
		if w.releasing || w.hidden || w.input_disabled {
			return
		}
		if w.focus != nil && w.focus.modal_root {
			found^ = w
		}
		for child in w.children {
			find(child, found)
		}
	}
	found := root
	if root != nil {
		find(root, &found)
	}
	return found
}

@(private = "file")
focus_visit :: proc(
	s: ^Focus_System,
	w: ^Widget,
	group: int,
	group_start: bool,
) {
	if w.releasing || w.hidden || w.input_disabled {
		return
	}
	f := w.focus
	g := group
	if group_start || (f != nil && f.focus_root) {
		append(&s.groups, Focus_Group{root = w})
		g = len(s.groups) - 1
	}
	if f != nil && !f.skip {
		append(&s.members, Focus_Member{w, g})
		if !f.no_tab_stop {
			s.groups[g].count += 1
		}
	}
	for child in w.children {
		focus_visit(s, child, g, false)
	}
}

// Collects the groups and members of the scope of the tree; of the tree of
// `w` if there is no root.
@(private = "file")
focus_rebuild :: proc(s: ^Focus_System, w: ^Widget) {
	clear(&s.groups)
	clear(&s.members)
	root := ui_root(s.ui)
	if root == nil && w != nil {
		root = w
		for root.parent != nil {
			root = root.parent
		}
	}
	if scope := focus_scope_root(root); scope != nil {
		focus_visit(s, scope, 0, true)
	}
}

@(private = "file")
focus_member_index :: proc(s: ^Focus_System, w: ^Widget) -> int {
	for m, i in s.members {
		if m.widget == w {
			return i
		}
	}
	return -1
}

@(private = "file")
is_tab_stop :: proc(w: ^Widget) -> bool {
	return !w.focus.no_tab_stop
}

@(private = "file")
focus_first_in_group :: proc(s: ^Focus_System, group: int) -> int {
	for m, i in s.members {
		if m.group == group && is_tab_stop(m.widget) {
			return i
		}
	}
	return -1
}

// The next or previous group with tab stops, wrapping; -1 for `group` starts
// from the first or last. -1 when all are empty.
@(private = "file")
focus_group_step :: proc(s: ^Focus_System, group: int, forward: bool) -> int {
	n := len(s.groups)
	i := group if group >= 0 else (-1 if forward else n)
	for _ in 0 ..< n {
		i = (i + 1) %% n if forward else (i - 1) %% n
		if s.groups[i].count > 0 {
			return i
		}
	}
	return -1
}

@(private = "file")
focus_remembered_or_first :: proc(s: ^Focus_System, group: int) -> int {
	root := s.groups[group].root.handle
	for m in s.memory {
		if m.root != root {
			continue
		}
		if w := ui_widget(s.ui, m.member); w != nil {
			i := focus_member_index(s, w)
			if i >= 0 && s.members[i].group == group {
				return i
			}
		}
	}
	return focus_first_in_group(s, group)
}

@(private = "file")
focus_member :: proc(s: ^Focus_System, i: int, visible: bool) -> bool {
	if i < 0 {
		return false
	}
	m := s.members[i]
	return focus_change(s, m.widget, s.groups[m.group].root, visible)
}

@(private = "file")
focus_mark :: proc(s: ^Focus_System, w: ^Widget) {
	if !w.releasing {
		widget_update(w, .Visuals)
	}
	// a ring of a widget which left the tree must still be erased
	root := ui_root(s.ui)
	if root != nil &&
	   root != w &&
	   (w.releasing || !widget_is_child_of(w, root)) {
		widget_update(root, .Visuals)
	}
}

@(private = "file")
focus_show_visible :: proc(s: ^Focus_System, w: ^Widget) {
	if w.focus != nil {
		w.focus.focus_visible = w.handle == s.ui.focused && s.ui.focus_visible
	}
}

@(private = "file")
focus_notify :: proc(s: ^Focus_System, w: ^Widget, focus_in: bool) {
	f := w.focus
	if w.releasing || f == nil {
		return
	}
	f.focused = focus_in
	id := f.focus_in if focus_in else f.focus_out
	if id != 0 {
		ui_pass_view_event(s.ui, w, id)
	}
}

// Moves the focus to `w` (nil clears it), remembered for `group_root`. True
// if the focus or its visibility changed.
@(private = "file")
focus_change :: proc(
	s: ^Focus_System,
	w, group_root: ^Widget,
	visible: bool,
) -> bool {
	ui := s.ui
	shown := w != nil && visible
	handle := w.handle if w != nil else Widget_Handle{}
	if handle == ui.focused {
		if shown == ui.focus_visible {
			return false
		}
		ui.focus_visible = shown
		if w != nil {
			focus_show_visible(s, w)
			focus_mark(s, w)
		}
		return true
	}
	old := ui_widget(ui, ui.focused)
	ui.focused = handle
	ui.focus_visible = shown
	if old != nil {
		focus_notify(s, old, false)
		focus_show_visible(s, old)
		focus_mark(s, old)
	}
	if w != nil {
		if w.focus == nil || !w.focus.no_tab_stop {
			focus_remember(s, group_root.handle, handle)
		}
		focus_notify(s, w, true)
		focus_show_visible(s, w)
		focus_mark(s, w)
	}
	ui_sync_input_state(ui)
	return true
}

@(private = "file")
focus_remember :: proc(s: ^Focus_System, root, member: Widget_Handle) {
	for &m in s.memory {
		if m.root == root {
			m.member = member
			return
		}
	}
	append(&s.memory, Group_Memory{root, member})
}

// Clears the focus of a widget which stopped being focusable or left the
// scope.
@(private = "file")
focus_drop_invalid :: proc(s: ^Focus_System) -> bool {
	w := ui_focused_widget(s.ui)
	focus_rebuild(s, w)
	if w == nil || focus_member_index(s, w) >= 0 {
		return false
	}
	return focus_change(s, nil, nil, false)
}

@(private = "file")
Focus_Key :: enum u8 {
	None,
	Next_Member,
	Previous_Member,
	Next_Group,
	Previous_Group,
}

@(private = "file")
focus_key :: proc(k: Key_Data) -> Focus_Key {
	if !k.down || k.mod & (sdl.KMOD_CTRL | sdl.KMOD_ALT | sdl.KMOD_GUI) != {} {
		return .None
	}
	shift := k.mod & sdl.KMOD_SHIFT != {}
	if k.key == sdl.K_TAB || k.scancode == .TAB {
		return .Previous_Member if shift else .Next_Member
	}
	if k.key == sdl.K_F6 || k.scancode == .F6 {
		return .Previous_Group if shift else .Next_Group
	}
	return .None
}

@(private = "file")
focus_run_key :: proc(s: ^Focus_System, action: Focus_Key) -> bool {
	w := ui_focused_widget(s.ui)
	cur := focus_member_index(s, w) if w != nil else -1
	#partial switch action {
	case .Next_Member, .Previous_Member:
		forward := action == .Next_Member
		next := -1
		if cur < 0 {
			// the one marked `focused`, else the first
			for m, i in s.members {
				if m.widget.focus.focused {
					next = i
					break
				}
			}
			if next < 0 {
				if g := focus_group_step(s, -1, true); g >= 0 {
					next = focus_first_in_group(s, g)
				}
			}
		} else {
			n := len(s.members)
			i := cur
			for _ in 0 ..< n {
				i = (i + 1) %% n if forward else (i - 1) %% n
				m := s.members[i]
				if m.group == s.members[cur].group && is_tab_stop(m.widget) {
					next = i
					break
				}
			}
		}
		return focus_member(s, next, true)
	case .Next_Group, .Previous_Group:
		group := s.members[cur].group if cur >= 0 else -1
		g := focus_group_step(s, group, action == .Next_Group)
		if g < 0 {
			return false
		}
		return focus_member(s, focus_remembered_or_first(s, g), true)
	}
	return false
}

@(private = "file", rodata)
FOCUS_PROCS := Widget_System_Procs {
	handle_capture_event = proc(
		sys: ^Widget_System,
		ev: App_Event,
		ctx: ^System_Context,
	) -> (
		result: System_Event_Result,
	) {
		s := (^Focus_System)(sys.data)
		k := ev.data.(Key_Data) or_else {}
		if !event_is_keyboard(ev) {
			return
		}
		ui := ctx.ui
		action := focus_key(k)
		if ui_widget(ui, ui.captured) != nil {
			if !k.down || k.repeat {
				return
			}
			if key_chord_matches({key = sdl.K_ESCAPE, scancode = .ESCAPE}, k) {
				ui_leave_captured_mode(ui)
				return {true, true}
			}
			if action == .Next_Group || action == .Previous_Group {
				ui_leave_captured_mode(ui)
				focus_drop_invalid(s)
				focus_run_key(s, action)
				return {true, true}
			}
			return
		}
		if ui_focused_widget(ui) == nil && action == .None {
			return
		}
		changed := focus_drop_invalid(s)
		w := ui_focused_widget(ui)
		captured :=
			w != nil && key_events_capture_any(w, focus_scope_root(ctx.root))
		if action != .None && !captured {
			changed |= focus_run_key(s, action)
			return {true, changed}
		}
		return {false, changed}
	},
	handle_event = proc(
		sys: ^Widget_System,
		ev: App_Event,
		ctx: ^System_Context,
	) -> (
		result: System_Event_Result,
	) {
		s := (^Focus_System)(sys.data)
		data, ok := ev.data.(Mouse_Button_Data)
		if !ok || !data.down || ui_widget(ctx.ui, ctx.ui.captured) != nil {
			return
		}
		changed := focus_drop_invalid(s)
		if i := visible_widgets_hit_test(ctx.visible, {data.x, data.y});
		   i >= 0 {
			for w := ctx.visible[i].widget; w != nil; w = w.parent {
				if m := focus_member_index(s, w); m >= 0 {
					changed |= focus_member(s, m, false)
					break
				}
			}
		}
		return {false, changed}
	},
	pre_layout = proc(s: ^Widget_System, ctx: ^System_Context) {
		if ui_focused_widget(ctx.ui) != nil {
			focus_drop_invalid((^Focus_System)(s.data))
		}
	},
	on_widget_released = proc(sys: ^Widget_System, w: ^Widget) {
		s := (^Focus_System)(sys.data)
		ui := s.ui
		clear(&s.groups)
		clear(&s.members)
		#reverse for m, i in s.memory {
			if m.root == w.handle || m.member == w.handle {
				unordered_remove(&s.memory, i)
			}
		}
		// no `focus_out` for a released widget
		if ui.focused == w.handle {
			ui.focused = {}
			ui.focus_visible = false
			if w.focus != nil {
				w.focus.focused = false
				w.focus.focus_visible = false
			}
			focus_mark(s, w)
			ui_sync_input_state(ui)
		}
		if ui.captured == w.handle {
			ui_leave_captured_mode(ui)
		}
	},
	on_unregister = proc(s: ^Widget_System) {
		s.ui.focused = {}
		s.ui.focus_visible = false
		s.ui.captured = {}
	},
	destroy = proc(sys: ^Widget_System) {
		s := (^Focus_System)(sys.data)
		delete(s.groups)
		delete(s.members)
		delete(s.memory)
		system_free(s)
	},
}
