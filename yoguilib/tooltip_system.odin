package yoguilib

// Delayed, fading hints for widgets with a `Tooltip`, shown in the tooltip
// layer. Installed by `widget_add_tooltip` and `widget_add_tooltip_layer`.

import "core:strings"

import "render"

Tooltip :: struct {
	// Owned; empty shows the caption of the widget.
	text:                string,
	// Shown only while the caption is cut.
	only_when_truncated: bool,
}

Tooltip_Style :: struct {
	colors:        Widget_Colors,
	corner_radius: f32,
	border_width:  f32,
	// Points.
	font_size:     f32,
	padding:       Insets,
	max_width:     f32,
	// Nil is unconstrained.
	max_height:    Maybe(f32),
	// Kept from the layer edges.
	edge_margin:   f32,
	// Above the pointer when there is no room below.
	flip_gap:      f32,
	cursor_offset: render.Point,
	// At full opacity; it fades with the popup.
	shadow:        Box_Shadow,
}

tooltip_style_default :: proc() -> Tooltip_Style {
	return {
		colors = {
			Color_Role.Surface_Raised,
			Color_Role.Border,
			Color_Role.Text,
		},
		corner_radius = 5,
		border_width = 1,
		font_size = 12,
		padding = {6, 10, 6, 10},
		max_width = 360,
		edge_margin = 8,
		flip_gap = 8,
		cursor_offset = {12, 18},
		shadow = {{2, 3}, 6, Color_Role.Shadow},
	}
}

Tooltip_Timing :: struct {
	// Rest of the pointer before the popup shows.
	show_delay_ms:        int,
	// Seconds; 0 is at once.
	fade_in, fade_out:    f32,
	// Pointer movement which restarts the delay.
	move_reset_threshold: f32,
}

tooltip_timing_default :: proc() -> Tooltip_Timing {
	return {450, 0.12, 0.22, 3}
}

// The component of the tooltip layer widget.
Tooltip_Layer :: struct {
	// Child of the layer.
	popup:  Widget_Handle,
	style:  Tooltip_Style,
	timing: Tooltip_Timing,
}

Tooltip_State :: enum u8 {
	Idle,
	Waiting,
	Showing,
	Visible,
	Hiding,
}

Tooltip_System :: struct {
	using system: Widget_System,
	state:        Tooltip_State,
	alpha:        f32,
	target:       Widget_Handle,
	// Shown next, once the popup faded out.
	pending:      Widget_Handle,
	cursor:       render.Point,
	dwell:        render.Point,
	anchor_pos:   render.Point,
	pending_pos:  render.Point,
	has_cursor:   bool,
	timer:        Timer_Id,
}

// The text is cloned.
widget_add_tooltip :: proc(
	w: ^Widget,
	text := "",
	only_when_truncated := false,
	loc := #caller_location,
) -> ^Tooltip {
	ui_require_tooltip_system(w.ui, loc)
	copied := strings.clone(text, w.ui.allocator, loc)
	if w.tooltip != nil {
		delete(w.tooltip.text, w.ui.allocator)
	}
	return component_set(
		w,
		&w.tooltip,
		Tooltip{copied, only_when_truncated},
		loc,
	)
}

widget_add_tooltip_layer :: proc(
	w: ^Widget,
	value: Tooltip_Layer,
	loc := #caller_location,
) -> ^Tooltip_Layer {
	ui_require_tooltip_system(w.ui, loc)
	return component_set(w, &w.tooltip_layer, value, loc)
}

// The text which the tooltip of `w` shows now; empty for none.
widget_tooltip_text :: proc(w: ^Widget) -> string {
	t := w.tooltip
	if t == nil {
		return ""
	}
	if t.only_when_truncated &&
	   (w.text == nil || !w.text.layout_cache.truncated) {
		return ""
	}
	if t.text != "" {
		return t.text
	}
	return w.text.caption if w.text != nil else ""
}

ui_require_tooltip_system :: proc(
	ui: ^Ui,
	loc := #caller_location,
) -> ^Tooltip_System {
	if s := ui_find_system(ui, &TOOLTIP_PROCS); s != nil {
		return (^Tooltip_System)(s.data)
	}
	s := new(Tooltip_System, ui.allocator, loc)
	s.allocator = ui.allocator
	s.procs = &TOOLTIP_PROCS
	s.data = s
	// after the layout and scroll systems
	s.priority = 20
	s.phases = {.Event, .Pre_Layout, .Layout, .Post_Layout}
	ui_register_system(ui, s, loc)
	return s
}

// The topmost widget under `p` which takes input or has a tooltip, if its
// tooltip shows text. The tooltip layer is transparent.
@(private = "file")
tooltip_hit :: proc(
	ui: ^Ui,
	visible: []Visible_Widget,
	p: render.Point,
) -> ^Widget {
	layer := ui_layer(ui, .Tooltip)
	#reverse for v in visible {
		w := v.widget
		if w.hidden || w.releasing {
			continue
		}
		if layer != nil && (w == layer || widget_is_child_of(w, layer)) {
			continue
		}
		if v.has_clip && !render.rect_contains(v.clip_rect, p) {
			continue
		}
		if !render.rect_contains(v.abs_rect, p) ||
		   (!w.handle_input && w.tooltip == nil) {
			continue
		}
		return w if widget_tooltip_text(w) != "" else nil
	}
	return nil
}

@(private = "file")
tooltip_parts :: proc(
	ui: ^Ui,
) -> (
	layer, popup: ^Widget,
	c: ^Tooltip_Layer,
) {
	layer = ui_layer(ui, .Tooltip)
	if layer == nil || layer.tooltip_layer == nil {
		return nil, nil, nil
	}
	c = layer.tooltip_layer
	popup = ui_widget(ui, c.popup)
	if popup == nil {
		return nil, nil, nil
	}
	return
}

// The popup and the shadow fade together.
@(private = "file")
tooltip_set_alpha :: proc(s: ^Tooltip_System, alpha: f32) {
	s.alpha = clamp(alpha, 0, 1)
	_, popup, c := tooltip_parts(s.ui)
	if popup == nil {
		return
	}
	fade :: theme_color_with_alpha
	changed := false
	if bg := popup.background; bg != nil {
		changed |= assign_if_changed(
			&bg.color,
			fade(c.style.colors.bg, s.alpha),
		)
		changed |= assign_if_changed(
			&bg.shadow.color,
			fade(c.style.shadow.color, s.alpha),
		)
	}
	if popup.border != nil {
		changed |= assign_if_changed(
			&popup.border.color,
			fade(c.style.colors.border, s.alpha),
		)
	}
	if popup.text != nil {
		changed |= assign_if_changed(
			&popup.text.color,
			fade(c.style.colors.text, s.alpha),
		)
	}
	if changed {
		widget_update(popup, .Visuals)
	}
}

@(private = "file")
tooltip_hide_popup :: proc(s: ^Tooltip_System) {
	if _, popup, _ := tooltip_parts(s.ui); popup != nil {
		widget_update_visibility(popup, false)
	}
}

@(private = "file")
tooltip_reset :: proc(s: ^Tooltip_System) {
	system_stop_timer(s, &s.timer)
	s.target = {}
	s.pending = {}
	s.alpha = 0
	s.state = .Idle
}

@(private = "file")
tooltip_restart_delay :: proc(s: ^Tooltip_System) {
	system_stop_timer(s, &s.timer)
	delay := tooltip_timing_default().show_delay_ms
	if _, popup, c := tooltip_parts(s.ui); popup != nil {
		delay = c.timing.show_delay_ms
	}
	s.timer = system_start_timer(s, delay, .One_Shot)
}

@(private = "file")
tooltip_wait :: proc(s: ^Tooltip_System, target: ^Widget, pos: render.Point) {
	s.target = target.handle
	s.dwell = pos
	s.state = .Waiting
	tooltip_restart_delay(s)
}

@(private = "file")
tooltip_finish_hiding :: proc(s: ^Tooltip_System) {
	tooltip_set_alpha(s, 0)
	tooltip_hide_popup(s)
	s.target = {}
	next := ui_widget(s.ui, s.pending)
	s.pending = {}
	if next != nil {
		tooltip_wait(s, next, s.pending_pos)
	} else {
		s.state = .Idle
	}
}

@(private = "file")
tooltip_begin_hiding :: proc(s: ^Tooltip_System) {
	system_stop_timer(s, &s.timer)
	_, popup, c := tooltip_parts(s.ui)
	if popup == nil || c.timing.fade_out <= 0 {
		tooltip_finish_hiding(s)
		return
	}
	s.state = .Hiding
	system_request_frame(s)
}

// The target is gone, hidden or covered.
@(private = "file")
tooltip_cancel :: proc(s: ^Tooltip_System) {
	#partial switch s.state {
	case .Waiting:
		tooltip_reset(s)
	case .Showing, .Visible:
		s.pending = {}
		tooltip_begin_hiding(s)
	}
}

@(private = "file")
tooltip_motion :: proc(
	s: ^Tooltip_System,
	p: render.Point,
	visible: []Visible_Widget,
) {
	s.cursor = p
	s.has_cursor = true
	hit := tooltip_hit(s.ui, visible, p)
	handle := hit.handle if hit != nil else Widget_Handle{}
	switch s.state {
	case .Idle:
		if hit != nil {
			tooltip_wait(s, hit, p)
		}
	case .Waiting:
		if handle != s.target {
			if hit != nil {
				tooltip_wait(s, hit, p)
			} else {
				tooltip_reset(s)
			}
			return
		}
		d := p - s.dwell
		threshold := tooltip_timing_default().move_reset_threshold
		if _, popup, c := tooltip_parts(s.ui); popup != nil {
			threshold = c.timing.move_reset_threshold
		}
		if d.x * d.x + d.y * d.y > threshold * threshold {
			s.dwell = p
			tooltip_restart_delay(s)
		}
	case .Showing, .Visible:
		if handle != s.target {
			s.pending = handle
			s.pending_pos = p
			tooltip_begin_hiding(s)
		}
	case .Hiding:
		if hit != nil && handle == s.target {
			s.pending = {}
			s.state = .Showing
			system_request_frame(s)
		} else {
			s.pending = handle
			s.pending_pos = p
		}
	}
}

@(private = "file")
tooltip_show :: proc(s: ^Tooltip_System, ctx: ^System_Context) {
	s.timer = INVALID_TIMER_ID
	target := ui_widget(s.ui, s.target)
	_, popup, c := tooltip_parts(s.ui)
	valid := s.state == .Waiting && target != nil && popup != nil
	if valid && len(ctx.visible) > 0 && s.has_cursor {
		valid = tooltip_hit(s.ui, ctx.visible, s.cursor) == target
	} else if valid {
		valid = widget_is_shown(target)
	}
	text := widget_tooltip_text(target) if valid else ""
	if text == "" {
		tooltip_reset(s)
		return
	}
	s.anchor_pos = s.cursor
	widget_set_caption(popup, text)
	widget_update_visibility(popup, true)
	widget_update(popup, .Layout)
	instant := c.timing.fade_in <= 0
	tooltip_set_alpha(s, 1 if instant else 0)
	s.state = .Visible if instant else .Showing
	if !instant {
		system_request_frame(s)
	}
}

@(private = "file", rodata)
TOOLTIP_PROCS := Widget_System_Procs {
	on_unregister = proc(sys: ^Widget_System) {
		s := (^Tooltip_System)(sys.data)
		tooltip_hide_popup(s)
		tooltip_reset(s)
	},
	handle_event = proc(
		sys: ^Widget_System,
		ev: App_Event,
		ctx: ^System_Context,
	) -> (
		result: System_Event_Result,
	) {
		s := (^Tooltip_System)(sys.data)
		dismiss := false
		#partial switch v in ev.data {
		case Mouse_Motion_Data:
			tooltip_motion(s, {v.x, v.y}, ctx.visible)
		case Mouse_Button_Data:
			dismiss = v.down
		case Window_Data:
			dismiss = v.kind == .Mouse_Leave
		}
		if dismiss {
			s.pending = {}
			tooltip_cancel(s)
		}
		return
	},
	on_timer = proc(
		sys: ^Widget_System,
		ctx: ^System_Context,
		id: Timer_Id,
		dt: f32,
	) {
		s := (^Tooltip_System)(sys.data)
		if id == s.timer {
			tooltip_show(s, ctx)
		}
	},
	on_frame = proc(
		sys: ^Widget_System,
		ctx: ^System_Context,
		time: Frame_Time,
	) {
		s := (^Tooltip_System)(sys.data)
		_, popup, c := tooltip_parts(s.ui)
		if popup == nil {
			tooltip_reset(s)
			return
		}
		#partial switch s.state {
		case .Showing:
			in_time := c.timing.fade_in
			alpha := s.alpha + time.dt_sec / in_time if in_time > 0 else 1
			tooltip_set_alpha(s, alpha)
			if s.alpha >= 1 {
				s.state = .Visible
			}
		case .Hiding:
			out_time := c.timing.fade_out
			alpha := s.alpha - time.dt_sec / out_time if out_time > 0 else 0
			if alpha <= 0 {
				tooltip_finish_hiding(s)
			} else {
				tooltip_set_alpha(s, alpha)
			}
		}
		if s.state == .Showing || s.state == .Hiding {
			system_request_frame(s)
		}
	},
	pre_layout = proc(sys: ^Widget_System, ctx: ^System_Context) {
		s := (^Tooltip_System)(sys.data)
		layer, popup, c := tooltip_parts(s.ui)
		if popup == nil || popup.hidden || popup.size == nil {
			return
		}
		area := layer.rect
		if (area.width <= 0 || area.height <= 0) && ctx.root != nil {
			area = ctx.root.rect
		}
		if area.width <= 0 || area.height <= 0 {
			return
		}
		margin := 2 * c.style.edge_margin
		popup.size.max_width = min(
			c.style.max_width,
			max(0, area.width - margin),
		)
		popup.size.max_height = min(
			c.style.max_height.? or_else max(f32),
			max(0, area.height - margin),
		)
	},
	layout = proc(sys: ^Widget_System, ctx: ^System_Context) {
		s := (^Tooltip_System)(sys.data)
		layer, popup, c := tooltip_parts(s.ui)
		if popup == nil || popup.hidden {
			return
		}
		origin := widget_window_rect(layer)
		area := layer.rect
		if (area.width <= 0 || area.height <= 0) && ctx.root != nil {
			area = ctx.root.rect
		}
		margin := c.style.edge_margin
		lx := s.anchor_pos.x - origin.x
		ly := s.anchor_pos.y - origin.y
		x := lx + c.style.cursor_offset.x
		y := ly + c.style.cursor_offset.y
		h := popup.rect.height
		if area.height > 0 && y + h > area.height - margin {
			y = ly - h - c.style.flip_gap
		}
		if area.width > 0 {
			most := area.width - margin - popup.rect.width
			x = clamp(x, margin, max(margin, most))
		}
		if area.height > 0 {
			y = clamp(y, margin, max(margin, area.height - margin - h))
		}
		popup.rect.x = x
		popup.rect.y = y
	},
	post_layout = proc(sys: ^Widget_System, ctx: ^System_Context) {
		s := (^Tooltip_System)(sys.data)
		if s.target == {} {
			return
		}
		target := ui_widget(s.ui, s.target)
		if target == nil || !widget_is_shown(target) {
			tooltip_cancel(s)
			return
		}
		if s.has_cursor &&
		   len(ctx.visible) > 0 &&
		   tooltip_hit(s.ui, ctx.visible, s.cursor) != target {
			tooltip_cancel(s)
		}
	},
	on_widget_released = proc(sys: ^Widget_System, w: ^Widget) {
		s := (^Tooltip_System)(sys.data)
		if s.pending == w.handle {
			s.pending = {}
		}
		if layer := s.ui.layers[.Tooltip]; layer != {} {
			if w.handle == layer ||
			   (w.parent != nil && w.parent.handle == layer) {
				tooltip_reset(s)
				return
			}
		}
		if s.target == w.handle {
			tooltip_hide_popup(s)
			tooltip_reset(s)
		}
	},
	destroy = system_free,
}
