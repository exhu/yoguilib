package controls

// A corner handle which resizes its target, typically a dialog card. It is
// anchored to the bottom right of its parent and captures the mouse while
// dragged. An axis on which the target is centred moves twice as far, so
// that the grip stays under the pointer.

import "base:runtime"

import yg ".."
import "../render"

// The target's new size.
Resize_Grip_Size :: struct {
	width, height: f32,
}

Resize_Grip_Events :: struct {
	// Internal: the mouse on the grip.
	mouse_down, mouse_drag, mouse_up: yg.Event_Id,
	mouse_enter, mouse_leave:         yg.Event_Id,
	// Sent from the grip when the target was resized.
	resized:                          yg.View_Event(Resize_Grip_Size),
}

// Of a target without minimum sizes, and kept from the parent edges.
MIN_RESIZE_WIDTH :: 240
MIN_RESIZE_HEIGHT :: 160
RESIZE_MARGIN :: 8

Resize_Grip_Style :: struct {
	// Side of the hit box, and of the icon in it.
	size, icon_size:   f32,
	icon_stroke_width: f32,
	// From the inner border edge of the parent.
	corner_inset:      f32,
	color:             yg.Theme_Color,
	hover_color:       yg.Theme_Color,
	active_color:      yg.Theme_Color,
}

resize_grip_style_default :: proc() -> Resize_Grip_Style {
	return {
		size = 14,
		icon_size = 12,
		icon_stroke_width = 1.5,
		corner_inset = 3,
		color = yg.Color_Role.Text_Muted,
		hover_color = yg.Color_Role.Text,
		active_color = yg.Color_Role.Accent,
	}
}

Resize_Grip_Desc :: struct {
	using control:    Control_Options,
	// Nil is the parent.
	target:           ^yg.Widget,
	style:            Maybe(Resize_Grip_Style),
	// 0 leaves an axis to the target's `Size`, or the default minimum.
	min_size:         render.Point,
	// 0 leaves an axis to the target's `Size` and the parent.
	max_size:         render.Point,
	// The laid out size at the first drag is the minimum, for auto sized
	// targets.
	min_from_initial: bool,
	// Their height becomes a fraction at the first drag, so that the body of
	// an auto sized dialog stretches.
	stretch_height:   []^yg.Widget,
	// 0 is `Resize_Grip_Events.resized`.
	event:            yg.Event_Id,
	no_event:         bool,
}

@(private = "file")
Grip :: struct {
	allocator:      runtime.Allocator,
	widget:         ^yg.Widget,
	target:         yg.Widget_Handle,
	min_size:       render.Point,
	max_size:       render.Point,
	from_initial:   bool,
	latched:        render.Point,
	has_latched:    bool,
	resized:        bool,
	stretched:      bool,
	stretch_height: []yg.Widget_Handle,
	start_pos:      render.Point,
	start_size:     render.Point,
	event:          yg.Event_Id,
}

@(private = "file")
Grip_System :: struct {
	using system: yg.Widget_System,
	events:       Resize_Grip_Events,
	grips:        [dynamic]yg.Widget_Handle,
	hovered:      yg.Widget_Handle,
	dragging:     yg.Widget_Handle,
	// The resize cursor is set.
	cursor:       bool,
}

// Add it after the other children of `parent`, so that it stays on top.
resize_grip :: proc(
	ui: ^yg.Ui,
	parent: ^yg.Widget,
	desc: Resize_Grip_Desc,
	loc := #caller_location,
) -> ^yg.Widget {
	assert(parent != nil, "a resize grip needs a parent", loc)
	s := grip_require_system(ui, loc)
	style := desc.style.? or_else resize_grip_style_default()
	target := desc.target if desc.target != nil else parent

	pad: yg.Insets
	if parent.size != nil {
		pad = parent.size.padding
	}
	o := desc.control
	o.anchor = yg.Anchor {
		right  = style.corner_inset - pad.right,
		bottom = style.corner_inset - pad.bottom,
	}
	w := control_root(
		ui,
		parent,
		o,
		{rect = {0, 0, style.size, style.size}},
		yg.size_fixed(style.size, style.size),
		"resize_grip",
		loc,
	)
	yg.widget_add_text(w, {color = style.color}, loc)
	yg.widget_add_icon(
		w,
		{stroke = "M19 7L7 19M19 13L13 19M19 18L18 19"},
		{style.icon_size, style.icon_stroke_width},
		loc,
	)
	if tooltip := desc.tooltip.? or_else ""; tooltip != "" {
		yg.widget_add_tooltip(w, tooltip, loc = loc)
	}
	yg.widget_add_hover_state(w, loc)
	yg.widget_add_press_state(w, loc)
	yg.widget_add_mouse_event(
		w,
		{
			mouse_down = s.events.mouse_down,
			mouse_drag = s.events.mouse_drag,
			mouse_up = s.events.mouse_up,
			mouse_enter = s.events.mouse_enter,
			mouse_leave = s.events.mouse_leave,
			cursor_capture = .Capture,
		},
		loc,
	)

	look := yg.button_style_default()
	look.normal = {text = style.color}
	look.hovered = {text = style.hover_color}
	look.pressed = {text = style.active_color}
	look.checked = {text = style.active_color}
	look.disabled = {text = yg.Color_Role.Text_Disabled}
	look.relief, look.pressed_relief = 0, 0
	look.checked_relief, look.disabled_relief = 0, 0
	look.sink_px = 0
	look.press_in, look.press_out = 0.05, 0.12
	look.hover_in, look.hover_out = 0.12, 0.18
	yg.widget_add_state_look(w, look, loc = loc)

	g := new(Grip, ui.allocator, loc)
	g^ = {
		allocator    = ui.allocator,
		widget       = w,
		target       = target.handle,
		min_size     = desc.min_size,
		max_size     = desc.max_size,
		from_initial = desc.min_from_initial,
	}
	if !desc.no_event {
		g.event = desc.event if desc.event != 0 else s.events.resized.id
	}
	g.stretch_height = make(
		[]yg.Widget_Handle,
		len(desc.stretch_height),
		ui.allocator,
		loc,
	)
	for child, i in desc.stretch_height {
		g.stretch_height[i] = child.handle
	}
	yg.widget_add_view(w, &GRIP_VIEW, g, loc)
	append(&s.grips, w.handle, loc)
	return w
}

// 2 when the parent of `target` centres it on the axis.
@(private = "file")
axis_scale :: proc(target: ^yg.Widget, horizontal: bool) -> f32 {
	p := target.parent
	if p == nil || p.flex == nil {
		return 1
	}
	main := (p.flex.direction == .Row) == horizontal
	centred := p.flex.justify == .Center if main else p.flex.align == .Center
	return 2 if centred else 1
}

// `value` within the bounds of one axis.
@(private = "file")
bounded :: proc(
	value, grip_min, size_min, latched, fallback: f32,
	grip_max: f32,
	size_max: Maybe(f32),
	available: Maybe(f32),
) -> f32 {
	low := max(grip_min, size_min, latched)
	if low <= 0 {
		low = fallback
	}
	high := max(f32)
	if grip_max > 0 {
		high = grip_max
	}
	if v, ok := size_max.?; ok {
		high = min(high, v)
	}
	if v, ok := available.?; ok {
		high = min(high, v)
	}
	return clamp(value, min(low, high), high)
}

@(private = "file")
stretch :: proc(g: ^Grip) {
	if g.stretched {
		return
	}
	g.stretched = true
	for handle in g.stretch_height {
		w := yg.ui_widget(g.widget.ui, handle)
		if w == nil {
			continue
		}
		if w.size == nil {
			yg.widget_add_size(w, {})
		}
		w.size.height = {1, .Fraction}
		if w.size.min_height <= 0 {
			w.size.min_height = 1
		}
		yg.widget_update(w, .Layout)
	}
}

@(private = "file")
apply_size :: proc(g: ^Grip, target: ^yg.Widget, width, height: f32) {
	if target.size == nil {
		yg.widget_add_size(target, {})
	}
	size := target.size
	room_w, room_h: Maybe(f32)
	p := target.parent
	if p != nil && p.rect.width > 1 && p.rect.height > 1 {
		area := yg.widget_content_area(p)
		m := size.margin
		horizontal := m.left + m.right
		vertical := m.top + m.bottom
		if !(m.left > 0 || m.right > 0) {
			horizontal = 2 * RESIZE_MARGIN
		}
		if !(m.top > 0 || m.bottom > 0) {
			vertical = 2 * RESIZE_MARGIN
		}
		room_w = max(1, area.width - horizontal)
		room_h = max(1, area.height - vertical)
	}
	w := bounded(
		width,
		g.min_size.x,
		size.min_width,
		g.latched.x,
		MIN_RESIZE_WIDTH,
		g.max_size.x,
		size.max_width,
		room_w,
	)
	h := bounded(
		height,
		g.min_size.y,
		size.min_height,
		g.latched.y,
		MIN_RESIZE_HEIGHT,
		g.max_size.y,
		size.max_height,
		room_h,
	)
	changed := yg.assign_if_changed(&size.width, yg.Dimension{w, .Fixed})
	changed |= yg.assign_if_changed(&size.height, yg.Dimension{h, .Fixed})
	g.resized = true
	stretch(g)
	if changed {
		yg.widget_update(target, .Layout)
		if g.event != 0 {
			yg.ui_pass_view_event(
				target.ui,
				g.widget,
				g.event,
				yg.payload_make(Resize_Grip_Size{w, h}),
			)
		}
	}
}

@(private = "file")
grip_of :: proc(ui: ^yg.Ui, handle: yg.Widget_Handle) -> ^Grip {
	return (^Grip)(view_data(yg.ui_widget(ui, handle), &GRIP_VIEW))
}

// Drops the state of grips which are gone or hidden, and sets the cursor.
@(private = "file")
grip_prune :: proc(s: ^Grip_System) {
	inactive :: proc(ui: ^yg.Ui, handle: yg.Widget_Handle) -> bool {
		g := grip_of(ui, handle)
		return(
			g == nil ||
			yg.ui_widget(ui, g.target) == nil ||
			!yg.widget_is_shown(g.widget) \
		)
	}
	if s.dragging != {} && inactive(s.ui, s.dragging) {
		s.dragging = {}
	}
	if s.hovered != {} && inactive(s.ui, s.hovered) {
		s.hovered = {}
	}
	want := s.dragging != {} || s.hovered != {}
	if want {
		yg.ui_set_system_cursor(s.ui, .Nwse_Resize)
		s.cursor = true
	} else if s.cursor {
		yg.ui_set_system_cursor(s.ui, .Default)
		s.cursor = false
	}
}

// Keeps resized targets inside their parents.
@(private = "file")
grip_clamp_all :: proc(s: ^Grip_System) {
	for handle in s.grips {
		g := grip_of(s.ui, handle)
		if g == nil || !g.resized {
			continue
		}
		t := yg.ui_widget(s.ui, g.target)
		if t != nil &&
		   t.size != nil &&
		   t.size.width.mode == .Fixed &&
		   t.size.height.mode == .Fixed {
			apply_size(g, t, t.size.width.value, t.size.height.value)
		}
	}
}

// False if `ev` is not an internal event.
@(private = "file")
grip_handle :: proc(s: ^Grip_System, g: ^Grip, ev: yg.View_Data) -> bool {
	e := &s.events
	handle := g.widget.handle
	mouse, _ := yg.payload_get(ev.payload, yg.Mouse_Event_Value)
	target := yg.ui_widget(s.ui, g.target)
	switch ev.id {
	case e.mouse_enter:
		s.hovered = handle
	case e.mouse_leave:
		if s.hovered == handle {
			s.hovered = {}
		}
	case e.mouse_down:
		if mouse.button != 1 || target == nil {
			break
		}
		g.start_pos = mouse.window
		g.start_size = {target.rect.width, target.rect.height}
		if g.from_initial &&
		   !g.has_latched &&
		   g.start_size.x > 1 &&
		   g.start_size.y > 1 {
			g.latched = g.start_size
			g.has_latched = true
		}
		s.dragging = handle
	case e.mouse_drag:
		if s.dragging != handle || target == nil {
			break
		}
		d := mouse.window - g.start_pos
		apply_size(
			g,
			target,
			g.start_size.x + axis_scale(target, true) * d.x,
			g.start_size.y + axis_scale(target, false) * d.y,
		)
	case e.mouse_up:
		if s.dragging == handle {
			s.dragging = {}
		}
	case:
		return false
	}
	grip_prune(s)
	return true
}

@(private = "file")
grip_require_system :: proc(
	ui: ^yg.Ui,
	loc := #caller_location,
) -> ^Grip_System {
	if s := yg.ui_find_system(ui, &GRIP_PROCS); s != nil {
		return (^Grip_System)(s.data)
	}
	s := new(Grip_System, ui.allocator, loc)
	s.allocator = ui.allocator
	s.grips.allocator = ui.allocator
	s.procs = &GRIP_PROCS
	s.data = s
	s.phases = {.Capture, .Post_Layout}
	yg.event_set_register(ui, &s.events, "yoguilib.resize_grip", loc)
	yg.ui_register_system(ui, s, loc)
	yg.model_watch_system(&ui.models, ui.window_metrics.slot, s, loc)
	return s
}

@(private = "file", rodata)
GRIP_VIEW := yg.Widget_View_Procs {
	destroy = proc(data: rawptr) {
		g := (^Grip)(data)
		delete(g.stretch_height, g.allocator)
		free(g, g.allocator)
	},
}

@(private = "file", rodata)
GRIP_PROCS := yg.Widget_System_Procs {
	handle_capture_event = proc(
		sys: ^yg.Widget_System,
		ev: yg.App_Event,
		ctx: ^yg.System_Context,
	) -> (
		result: yg.System_Event_Result,
	) {
		data, ok := ev.data.(yg.View_Data)
		if !ok {
			return
		}
		s := (^Grip_System)(sys.data)
		if g := grip_of(ctx.ui, data.widget); g != nil {
			result.consumed = grip_handle(s, g, data)
		}
		return
	},
	on_models_changed = proc(
		sys: ^yg.Widget_System,
		ctx: ^yg.System_Context,
	) -> bool {
		s := (^Grip_System)(sys.data)
		grip_prune(s)
		grip_clamp_all(s)
		return false
	},
	post_layout = proc(sys: ^yg.Widget_System, ctx: ^yg.System_Context) {
		s := (^Grip_System)(sys.data)
		grip_prune(s)
		grip_clamp_all(s)
	},
	on_widget_released = proc(sys: ^yg.Widget_System, w: ^yg.Widget) {
		s := (^Grip_System)(sys.data)
		for handle, i in s.grips {
			if handle == w.handle {
				unordered_remove(&s.grips, i)
				grip_prune(s)
				break
			}
		}
	},
	destroy = proc(sys: ^yg.Widget_System) {
		s := (^Grip_System)(sys.data)
		delete(s.grips)
		yg.system_free(sys)
	},
}
