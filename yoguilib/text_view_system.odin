package yoguilib

// Selects in `Text_View`s with the primary button: drag by characters, double
// click by words, triple click by lines; Shift extends. A drag above or below
// an enclosing scroll area scrolls it.
//
// While the focused widget has the text view: Ctrl+A selects all and Ctrl+C
// or Ctrl+Insert copy a selection, before the controllers; j, k, Up, Down,
// PageUp, PageDown, Ctrl+Home and Ctrl+End scroll the enclosing scroll area.
//
// A view with `box_keys` gets all of them before the controllers while the
// focus is on or inside its `press_target`, unless a text edit is focused.
// Without a focused view they go to such a box after the controllers: the one
// pressed last, else the topmost one.

import sdl "vendor:sdl3"

import "render"

@(private = "file")
SCROLL_INTERVAL_MS :: 30
// Part of the distance outside scrolled per timer tick.
@(private = "file")
SCROLL_GAIN :: 0.5

@(private = "file")
Text_View_System :: struct {
	using system: Widget_System,
	dragged:      Widget_Handle,
	// Selected by the press; a drag never shrinks below it.
	origin:       Text_Range,
	// Of the press: 1 characters, 2 words, 3 lines.
	clicks:       u8,
	pointer:      render.Point,
	// Of the last key event: mouse events carry none.
	key_mods:     sdl.Keymod,
	timer:        Timer_Id,
	// The box view pressed last.
	preferred:    Widget_Handle,
}

ui_require_text_view_system :: proc(ui: ^Ui, loc := #caller_location) {
	if ui_find_system(ui, &TEXT_VIEW_PROCS) != nil {
		return
	}
	s := new(Text_View_System, ui.allocator, loc)
	s.allocator = ui.allocator
	s.procs = &TEXT_VIEW_PROCS
	s.data = s
	s.phases = {.Capture, .Event}
	ui_register_system(ui, s, loc)
}

// The box view of `target`, or nil.
@(private = "file")
box_view_of :: proc(visible: []Visible_Widget, target: ^Widget) -> ^Widget {
	for v in visible {
		view := v.widget.text_view
		if view != nil &&
		   view.box_keys &&
		   view.press_target == target.handle &&
		   widget_is_enabled(v.widget) {
			return v.widget
		}
	}
	return nil
}

// The view which the focus selects, or nil; `boxed` if through a box.
@(private = "file")
focused_view :: proc(
	ui: ^Ui,
	visible: []Visible_Widget,
) -> (
	view: ^Widget,
	boxed: bool,
) {
	w := ui_focused_widget(ui)
	if w == nil {
		return
	}
	if w.text_view != nil && widget_is_enabled(w) {
		return w, false
	}
	// a text edit inside a box keeps its keys
	if w.text_edit != nil {
		return
	}
	for p := w; p != nil; p = p.parent {
		if v := box_view_of(visible, p); v != nil {
			return v, true
		}
	}
	return
}

// The box which gets the keys which nothing else claimed, or nil.
@(private = "file")
unfocused_view :: proc(s: ^Text_View_System, ctx: ^System_Context) -> ^Widget {
	scope := focus_scope_root(ctx.root)
	topmost: ^Widget
	#reverse for v in ctx.visible {
		view := v.widget.text_view
		if view == nil || !view.box_keys || !widget_is_enabled(v.widget) {
			continue
		}
		target := ui_widget(s.ui, view.press_target)
		if target == nil ||
		   (scope != nil &&
				   target != scope &&
				   !widget_is_child_of(target, scope)) {
			continue
		}
		if v.widget.handle == s.preferred {
			return v.widget
		}
		if topmost == nil {
			topmost = v.widget
		}
	}
	return topmost
}

// The text view which a press at `p` selects in, or nil.
@(private = "file")
view_at :: proc(
	ui: ^Ui,
	visible: []Visible_Widget,
	p: render.Point,
) -> ^Widget {
	i := visible_widgets_hit_test(visible, p)
	if i < 0 {
		return nil
	}
	hit := visible[i].widget
	#reverse for v in visible {
		view := v.widget.text_view
		if view == nil || !widget_is_enabled(v.widget) {
			continue
		}
		target := v.widget
		if view.press_target != {} {
			target = ui_widget(ui, view.press_target)
		}
		if target == hit {
			return v.widget
		}
	}
	return nil
}

@(private = "file")
index_at :: proc(s: ^Text_View_System, w: ^Widget) -> int {
	area := widget_content_area(w)
	abs := widget_window_rect(w)
	origin := render.Point {
		abs.x + area.x + w.content_offset.x,
		abs.y + area.y + w.content_offset.y,
	}
	return text_view_index_at(
		w.text_view,
		s.ui.window.renderer,
		s.pointer - origin,
		area.width,
	)
}

@(private = "file")
unit_at :: proc(
	s: ^Text_View_System,
	v: ^Text_View,
	index: int,
) -> Text_Range {
	switch {
	case s.clicks >= 3:
		return text_view_line_range(v, index)
	case s.clicks == 2:
		return text_view_word_range(v, index)
	}
	return {index, index}
}

// Selects from the pressed unit to the one under the pointer.
@(private = "file")
extend_to_pointer :: proc(s: ^Text_View_System, w: ^Widget) {
	v := w.text_view
	unit := unit_at(s, v, index_at(s, w))
	changed: bool
	if unit.start < s.origin.start {
		changed = text_view_select(v, s.origin.end, unit.start)
	} else {
		changed = text_view_select(v, s.origin.start, unit.end)
	}
	if changed {
		widget_update(w, .Visuals)
	}
}

// The closest ancestor of `w` which scrolls, or nil.
@(private = "file")
scroller_of :: proc(w: ^Widget) -> ^Widget {
	p := w.parent
	for p != nil && p.scroll == nil {
		p = p.parent
	}
	return p
}

// Scrolls `area` to `y`, clamped, moving `w` at once; layout settles it.
@(private = "file")
scroll_to :: proc(area, w: ^Widget, y: f32) -> bool {
	sa := area.scroll
	most := max(0, sa.content_size.y - sa.viewport_size.y)
	to := clamp(y, 0, most)
	if to == sa.offset.y {
		return false
	}
	w.rect.y -= to - sa.offset.y
	sa.offset.y = to
	widget_update(area, .Layout)
	return true
}

// Signed distance of the pointer above or below the view `area`.
@(private = "file")
overshoot :: proc(s: ^Text_View_System, area: ^Widget) -> f32 {
	abs := widget_window_rect(area)
	content := widget_content_area(area)
	top := abs.y + content.y
	if s.pointer.y < top {
		return s.pointer.y - top
	}
	return max(0, s.pointer.y - (top + content.height))
}

@(private = "file")
end_drag :: proc(s: ^Text_View_System) {
	system_stop_timer(s, &s.timer)
	s.dragged = {}
}

@(private = "file")
press :: proc(
	s: ^Text_View_System,
	m: Mouse_Button_Data,
	visible: []Visible_Widget,
) -> bool {
	s.pointer = {m.x, m.y}
	w := view_at(s.ui, visible, s.pointer)
	if w == nil {
		return false
	}
	if w.text_view.box_keys {
		s.preferred = w.handle
	}
	if m.button != 1 {
		return false
	}
	v := w.text_view
	index := index_at(s, w)
	s.dragged = w.handle
	s.clicks = m.clicks
	if s.key_mods & sdl.KMOD_SHIFT != {} && m.clicks < 2 {
		s.origin = {v.anchor, v.anchor}
	} else {
		s.origin = unit_at(s, v, index)
	}
	extend_to_pointer(s, w)
	return true
}

@(private = "file")
drag :: proc(s: ^Text_View_System, m: Mouse_Motion_Data) -> bool {
	if s.dragged == {} {
		return false
	}
	w := ui_widget(s.ui, s.dragged)
	if w == nil || w.text_view == nil || .LEFT not_in m.state {
		// the release was missed
		end_drag(s)
		return false
	}
	s.pointer = {m.x, m.y}
	extend_to_pointer(s, w)
	area := scroller_of(w)
	if area == nil || overshoot(s, area) == 0 {
		system_stop_timer(s, &s.timer)
	} else if s.timer == INVALID_TIMER_ID {
		s.timer = system_start_timer(s, SCROLL_INTERVAL_MS, .Repeat)
	}
	return true
}

// True if consumed.
@(private = "file")
scroll_key :: proc(s: ^Text_View_System, w: ^Widget, k: Key_Data) -> bool {
	if k.mod & (sdl.KMOD_SHIFT | sdl.KMOD_ALT | sdl.KMOD_GUI) != {} {
		return false
	}
	area := scroller_of(w)
	if area == nil {
		return false
	}
	sa := area.scroll
	step := w.text_view.line_step
	page: f32
	if step > 0 {
		page = max(step, sa.viewport_size.y)
	} else {
		step = text_view_row_step(w.text_view, s.ui.window.renderer)
		page = max(step, sa.viewport_size.y - step)
	}
	to := sa.offset.y
	if k.mod & sdl.KMOD_CTRL != {} {
		switch {
		case k.key == sdl.K_HOME || k.scancode == .HOME:
			to = 0
		case k.key == sdl.K_END || k.scancode == .END:
			to = sa.content_size.y
		case:
			return false
		}
	} else {
		switch {
		case k.key == sdl.K_J || k.key == sdl.K_DOWN || k.scancode == .DOWN:
			to += step
		case k.key == sdl.K_K || k.key == sdl.K_UP || k.scancode == .UP:
			to -= step
		case k.key == sdl.K_PAGEDOWN || k.scancode == .PAGEDOWN:
			to += page
		case k.key == sdl.K_PAGEUP || k.scancode == .PAGEUP:
			to -= page
		case:
			return false
		}
	}
	scroll_to(area, w, to)
	return true
}

// Ctrl+A, and Ctrl+C or Ctrl+Insert with a selection.
@(private = "file")
select_key :: proc(
	s: ^Text_View_System,
	w: ^Widget,
	ev: App_Event,
) -> (
	result: System_Event_Result,
) {
	v := w.text_view
	all := Key_Chord {
		key      = sdl.K_A,
		scancode = .A,
		mods     = sdl.KMOD_CTRL,
	}
	copy_chord := Key_Chord {
		key      = sdl.K_C,
		scancode = .C,
		mods     = sdl.KMOD_CTRL,
	}
	insert := Key_Chord {
		key      = sdl.K_INSERT,
		scancode = .INSERT,
		mods     = sdl.KMOD_CTRL,
	}
	if key_chord_matches_key_down(all, ev) {
		changed := text_view_select_all(v)
		if changed {
			widget_update(w, .Visuals)
		}
		return {true, changed}
	}
	if text_view_has_selection(v) &&
	   (key_chord_matches_key_down(copy_chord, ev) ||
			   key_chord_matches_key_down(insert, ev)) {
		ui_set_clipboard(s.ui, text_view_selected_text(v))
		result.consumed = true
	}
	return
}

@(private = "file", rodata)
TEXT_VIEW_PROCS := Widget_System_Procs {
	handle_capture_event = proc(
		sys: ^Widget_System,
		ev: App_Event,
		ctx: ^System_Context,
	) -> (
		result: System_Event_Result,
	) {
		s := (^Text_View_System)(sys.data)
		k, ok := ev.data.(Key_Data)
		if !ok {
			return
		}
		s.key_mods = k.mod
		if !k.down || ui_widget(s.ui, s.ui.captured) != nil {
			return
		}
		w, boxed := focused_view(s.ui, ctx.visible)
		if w == nil {
			return
		}
		result = select_key(s, w, ev)
		if boxed && !result.consumed {
			result.consumed = scroll_key(s, w, k)
		}
		return
	},
	handle_event = proc(
		sys: ^Widget_System,
		ev: App_Event,
		ctx: ^System_Context,
	) -> (
		result: System_Event_Result,
	) {
		s := (^Text_View_System)(sys.data)
		#partial switch v in ev.data {
		case Mouse_Button_Data:
			// any press makes a box preferred
			if v.button != 1 && !v.down {
				return
			}
			if v.down {
				result.consumed = press(s, v, ctx.visible)
			} else if s.dragged != {} {
				end_drag(s)
				result.consumed = true
			}
		case Mouse_Motion_Data:
			result.consumed = drag(s, v)
		case Key_Data:
			if !v.down || ui_widget(s.ui, s.ui.captured) != nil {
				return
			}
			w, _ := focused_view(s.ui, ctx.visible)
			if w != nil {
				result.consumed = scroll_key(s, w, v)
			}
			if !result.consumed {
				if box := unfocused_view(s, ctx); box != nil {
					result = select_key(s, box, ev)
					if !result.consumed {
						result.consumed = scroll_key(s, box, v)
					}
				}
			}
		}
		return
	},
	on_timer = proc(
		sys: ^Widget_System,
		ctx: ^System_Context,
		id: Timer_Id,
		dt: f32,
	) {
		s := (^Text_View_System)(sys.data)
		w := ui_widget(s.ui, s.dragged)
		if id != s.timer || w == nil {
			return
		}
		area := scroller_of(w)
		if area == nil {
			return
		}
		// by a step growing with the distance
		to := area.scroll.offset.y + overshoot(s, area) * SCROLL_GAIN
		if scroll_to(area, w, to) {
			extend_to_pointer(s, w)
		}
	},
	on_widget_released = proc(sys: ^Widget_System, w: ^Widget) {
		s := (^Text_View_System)(sys.data)
		if s.dragged == w.handle {
			end_drag(s)
		}
	},
	on_unregister = proc(sys: ^Widget_System) {
		end_drag((^Text_View_System)(sys.data))
	},
	destroy = system_free,
}
