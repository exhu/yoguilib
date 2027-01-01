package yoguilib

// Shows the state of widgets with a `State_Look` and animates their hover and
// press. `update` notices a hover or press (the input and key systems request
// a system update), `pre_layout` and `post_layout` the other changes. Frames
// are requested only while something animates.

import "core:math"

import "render"

@(private = "file")
HOVER_PULSE_PEAK :: 0.75

State_Look_System :: struct {
	using system: Widget_System,
	// Widgets with a running animation.
	anim:         [dynamic]Widget_Handle,
	// Widgets showing a hover or press, animating or not; reset when hidden.
	lit:          [dynamic]Widget_Handle,
}

ui_require_state_look_system :: proc(ui: ^Ui, loc := #caller_location) {
	if ui_find_system(ui, &STATE_LOOK_PROCS) != nil {
		return
	}
	s := new(State_Look_System, ui.allocator, loc)
	s.allocator = ui.allocator
	s.anim.allocator = ui.allocator
	s.lit.allocator = ui.allocator
	s.procs = &STATE_LOOK_PROCS
	s.data = s
	s.phases = {.Update, .Pre_Layout, .Post_Layout}
	ui_register_system(ui, s, loc)
}

// True while some hover or press fade is running.
ui_is_state_look_animating :: proc(ui: ^Ui) -> bool {
	s := ui_find_system(ui, &STATE_LOOK_PROCS)
	return s != nil && len((^State_Look_System)(s.data).anim) > 0
}

// Shows the resting colors of `w` for its current state at once, without a
// press, hover or focus.
state_look_reset :: proc(w: ^Widget) {
	look := w.state_look
	look.is_focused = false
	look.is_pressed = false
	look.is_hovered = false
	look.pulse_pending = false
	look.press_progress = 0
	look.hover_progress = 0
	apply_sink(w, 0)
	look.applied_off = !widget_is_enabled(w)
	look.applied_checked = look.is_checked
	apply_rest(w)
}

// Sets the normal colors of `w`, which has a `State_Look`, and shows them at
// once when it is enabled and neither pressed nor hovered.
widget_set_rest_colors :: proc(
	w: ^Widget,
	colors: Widget_Colors,
	loc := #caller_location,
) {
	assert(w.state_look != nil, "widget has no state look", loc)
	w.state_look.style.normal = colors
	show_rest_colors(w)
}

// Sets the hovered background of `w`, which has a `State_Look`, and shows it
// at once as far as `w` is hovered. For effects which animate the color.
widget_set_hover_bg :: proc(
	w: ^Widget,
	color: Theme_Color,
	loc := #caller_location,
) {
	assert(w.state_look != nil, "widget has no state look", loc)
	look := w.state_look
	look.style.hovered.bg = color
	if look.hover_progress > 0 && widget_is_enabled(w) {
		show_animated(w, w.ui.theme.kind)
	}
}

@(private = "file")
rest_colors :: proc(look: ^State_Look, enabled: bool) -> Widget_Colors {
	switch {
	case !enabled:
		return look.style.disabled
	case look.is_checked:
		return look.style.checked
	case look.is_focused:
		return look.style.focused.? or_else look.style.normal
	}
	return look.style.normal
}

@(private = "file")
rest_relief :: proc(look: ^State_Look, enabled: bool) -> f32 {
	if !enabled {
		return look.style.disabled_relief
	}
	return look.style.checked_relief if look.is_checked else look.style.relief
}

@(private = "file")
apply_colors :: proc(w: ^Widget, c: Widget_Colors) {
	changed := false
	if w.background != nil {
		changed |= assign_if_changed(&w.background.color, c.bg)
	}
	if w.border != nil {
		changed |= assign_if_changed(&w.border.color, c.border)
	}
	if w.text != nil {
		changed |= assign_if_changed(&w.text.color, c.text)
	}
	if changed {
		widget_update(w, .Visuals)
	}
}

@(private = "file")
apply_relief :: proc(w: ^Widget, relief: f32) {
	if w.background != nil && assign_if_changed(&w.background.relief, relief) {
		widget_update(w, .Visuals)
	}
}

@(private = "file")
apply_rest :: proc(w: ^Widget) {
	enabled := !w.state_look.applied_off
	apply_colors(w, rest_colors(w.state_look, enabled))
	apply_relief(w, rest_relief(w.state_look, enabled))
}

// During a press or hover the colors follow with the animation.
@(private = "file")
show_rest_colors :: proc(w: ^Widget) {
	if is_at_rest(w.state_look) && widget_is_enabled(w) {
		apply_rest(w)
	}
}

@(private = "file")
is_at_rest :: proc(look: ^State_Look) -> bool {
	return look.press_progress == 0 && look.hover_progress == 0
}

// Moves the contents down by whole pixels, at most by the bottom padding.
@(private = "file")
apply_sink :: proc(w: ^Widget, sink: f32) {
	room: f32 = 0 if w.size == nil else max(0, w.size.padding.bottom)
	offset := render.Point{0, min(sink, room)}
	if assign_if_changed(&w.content_offset, offset) {
		widget_update(w, .Visuals)
	}
}

// At both ends the color itself is returned, so that it follows a theme
// switch.
@(private = "file")
mix_colors :: proc(
	a, b: Theme_Color,
	t: f32,
	kind: Theme_Kind,
) -> Theme_Color {
	if t <= 0 {
		return a
	}
	if t >= 1 {
		return b
	}
	return render.color_lerp(
		theme_color_resolve(a, kind),
		theme_color_resolve(b, kind),
		t,
	)
}

@(private = "file")
show_animated :: proc(w: ^Widget, kind: Theme_Kind) {
	look := w.state_look
	rest := rest_colors(look, true)
	h, p := look.hover_progress, look.press_progress
	s := &look.style
	c := Widget_Colors {
		mix_colors(
			mix_colors(rest.bg, s.hovered.bg, h, kind),
			s.pressed.bg,
			p,
			kind,
		),
		mix_colors(
			mix_colors(rest.border, s.hovered.border, h, kind),
			s.pressed.border,
			p,
			kind,
		),
		mix_colors(
			mix_colors(rest.text, s.hovered.text, h, kind),
			s.pressed.text,
			p,
			kind,
		),
	}
	apply_colors(w, c)
	relief := rest_relief(look, true)
	apply_relief(w, relief + (s.pressed_relief - relief) * p)
}

@(private = "file")
move_towards :: proc(value: ^f32, forward: bool, dt, seconds: f32) {
	step := dt / seconds if seconds > 0 else 1
	value^ = clamp(value^ + (step if forward else -step), 0, 1)
}

@(private = "file")
is_animating :: proc(look: ^State_Look) -> bool {
	hover_in := look.is_hovered || look.pulse_pending
	return(
		look.pulse_pending ||
		look.press_progress != (1 if look.is_pressed else 0) ||
		look.hover_progress != (1 if hover_in else 0) \
	)
}

// Advances the animations by `dt` seconds; true while one still runs.
@(private = "file")
step_look :: proc(w: ^Widget, dt: f32, kind: Theme_Kind) -> bool {
	look := w.state_look
	if !is_animating(look) {
		return false
	}
	s := &look.style
	move_towards(
		&look.press_progress,
		look.is_pressed,
		dt,
		s.press_in if look.is_pressed else s.press_out,
	)
	hover_in := look.is_hovered || look.pulse_pending
	move_towards(
		&look.hover_progress,
		hover_in,
		dt,
		s.hover_in if hover_in else s.hover_out,
	)
	if look.hover_progress >= HOVER_PULSE_PEAK {
		look.pulse_pending = false
	}
	show_animated(w, kind)
	apply_sink(w, math.round(look.press_progress * s.sink_px))
	return is_animating(look)
}

// The visible focus of the `Focus` nearest at or above `w`.
@(private = "file")
has_visible_focus :: proc(w: ^Widget) -> bool {
	for p := w; p != nil; p = p.parent {
		if p.focus != nil {
			return p.focus.focus_visible
		}
	}
	return false
}

@(private = "file")
track :: proc(list: ^[dynamic]Widget_Handle, w: Widget_Handle) {
	for h in list {
		if h == w {
			return
		}
	}
	append(list, w)
}

@(private = "file")
untrack :: proc(list: ^[dynamic]Widget_Handle, w: Widget_Handle) {
	for h, i in list {
		if h == w {
			unordered_remove(list, i)
			return
		}
	}
}

@(private = "file")
hover_owner :: proc(w: ^Widget) -> ^Widget {
	w := w
	for w != nil && w.hover_state == nil {
		w = w.parent
	}
	return w
}

@(private = "file")
sync_looks :: proc(s: ^State_Look_System, visible: []Visible_Widget) {
	for v in visible {
		if v.widget.state_look != nil {
			sync_look(s, v.widget)
		}
	}
	// only now: several looks can share one `Hover_State`
	for v in visible {
		if v.widget.state_look != nil {
			if owner := hover_owner(v.widget); owner != nil {
				owner.hover_state.was_entered = false
			}
		}
	}
}

@(private = "file")
sync_look :: proc(s: ^State_Look_System, w: ^Widget) {
	look := w.state_look
	if !widget_is_enabled(w) != look.applied_off {
		state_look_reset(w)
		untrack(&s.anim, w.handle)
		untrack(&s.lit, w.handle)
	}
	if look.is_checked != look.applied_checked {
		look.applied_checked = look.is_checked
		show_rest_colors(w)
	}
	enabled := !look.applied_off
	if focused := enabled && has_visible_focus(w); focused != look.is_focused {
		look.is_focused = focused
		show_rest_colors(w)
	}
	press := press_state_owner(w)
	pressed :=
		enabled && press != nil && press_state_is_pressed(press.press_state^)
	hover := hover_owner(w)
	can_hover := hover != nil && enabled && !look.is_checked
	hovered := can_hover && hover.hover_state.is_hovered
	entered := can_hover && hover.hover_state.was_entered
	if pressed != look.is_pressed || hovered != look.is_hovered || entered {
		look.is_pressed = pressed
		look.is_hovered = hovered
		look.pulse_pending |= entered
		track(&s.lit, w.handle)
		track(&s.anim, w.handle)
		system_request_frame(s)
	}
}

@(private = "file", rodata)
STATE_LOOK_PROCS := Widget_System_Procs {
	on_register = proc(s: ^Widget_System) {
		if len((^State_Look_System)(s.data).anim) > 0 {
			system_request_frame(s)
		}
	},
	update = proc(s: ^Widget_System, ctx: ^System_Context) {
		sync_looks((^State_Look_System)(s.data), ctx.visible)
	},
	pre_layout = proc(s: ^Widget_System, ctx: ^System_Context) {
		sync_looks((^State_Look_System)(s.data), ctx.unclipped)
	},
	post_layout = proc(s: ^Widget_System, ctx: ^System_Context) {
		self := (^State_Look_System)(s.data)
		sync_looks(self, ctx.visible)
		#reverse for h, i in self.anim {
			if !widget_is_shown(ui_widget(ctx.ui, h)) {
				unordered_remove(&self.anim, i)
			}
		}
		#reverse for h, i in self.lit {
			w := ui_widget(ctx.ui, h)
			if !widget_is_shown(w) {
				unordered_remove(&self.lit, i)
				if w != nil && w.state_look != nil {
					state_look_reset(w)
				}
			}
		}
	},
	on_frame = proc(
		s: ^Widget_System,
		ctx: ^System_Context,
		time: Frame_Time,
	) {
		self := (^State_Look_System)(s.data)
		#reverse for h, i in self.anim {
			w := ui_widget(ctx.ui, h)
			look: ^State_Look
			if w != nil {
				look = w.state_look
			}
			running :=
				look != nil &&
				widget_is_enabled(w) &&
				step_look(w, f32(time.dt_sec), ctx.ui.theme.kind)
			if !running && (look == nil || is_at_rest(look)) {
				untrack(&self.lit, h)
			}
			if !running {
				unordered_remove(&self.anim, i)
			}
		}
		if len(self.anim) > 0 {
			system_request_frame(self)
		}
	},
	destroy = proc(s: ^Widget_System) {
		self := (^State_Look_System)(s.data)
		delete(self.anim)
		delete(self.lit)
		system_free(s)
	},
}
