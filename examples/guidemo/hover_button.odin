package main

// A reusable hover button built from a view and mouse events, and the one
// controller which animates all of them. It shows how to do with events what
// `controls.button` does with a `State_Look`.
//
//	root (view: renames the events of the visual)
//	  visual (background, border, caption, mouse events, tooltip)
//
// A mouse event of the visual passes the view of the root, which renames it
// and becomes its `view_widget`; the controller finds the button by that.
// Only theme colors are stored and mixed, so a theme switch needs nothing.
// Frames are requested only while a button animates.

import "core:math"

import yg "../../yoguilib"

// Registered with the prefix "guidemo.hoverBtn".
Hover_Events :: struct {
	raw_enter, raw_leave, raw_down, raw_up, raw_move: yg.Event_Id,
	enter, leave, down, up, move:                     yg.Event_Id,
}

Hover_Style :: enum {
	Fade,
	// A wave between `hover_bg` and `accent_bg`, shifted by the pointer.
	Gradient_Play,
}

Hover_Anim :: struct {
	style:        Hover_Style,
	hover_bg:     yg.Theme_Color,
	accent_bg:    yg.Theme_Color,
	press_bg:     yg.Theme_Color,
	// Nil is `Color_Role.Control_Hover_Border`.
	hover_border: yg.Theme_Color,
	// View event sent on a click; its widget is the button root.
	action:       yg.Event_Id,
}

Hover_Button :: struct {
	name, label_name, caption: string,
	width, height:             f32,
	radius:                    f32,
	// Nil takes the control colors.
	bg, border:                yg.Theme_Color,
	// 0 is 1.
	border_width:              f32,
}

HOVER_PULSE_PEAK :: 0.75
HOVER_FADE_SPEED :: 3.5

Hover_Entry :: struct {
	view, visual:             yg.Widget_Handle,
	anim:                     Hover_Anim,
	normal_bg, normal_border: yg.Theme_Color,
	hover_timer, press_timer: yg.Animation_Timer,
	grad_timer:               yg.Animation_Timer,
	hovered, pressed:         bool,
	// The hover must reach its peak before it may run back.
	pulse_pending:            bool,
	cursor_x:                 f32,
}

// Must not be moved once pushed.
Hover_Buttons :: struct {
	using controller: yg.Controller,
	events:           Hover_Events,
	entries:          [dynamic]Hover_Entry,
}

hover_buttons_push :: proc(h: ^Hover_Buttons, ui: ^yg.Ui) {
	yg.event_set_register(ui, &h.events, "guidemo.hoverBtn")
	h.entries.allocator = ui.allocator
	h.procs = &HOVER_PROCS
	h.data = h
	yg.ui_push_controller(ui, h)
}

// Call after the `Ui` is destroyed.
hover_buttons_destroy :: proc(h: ^Hover_Buttons) {
	delete(h.entries)
}

// Builds a button in `parent` and returns its root.
hover_button_add :: proc(
	h: ^Hover_Buttons,
	parent: ^yg.Widget,
	b: Hover_Button,
	anim: Hover_Anim,
) -> ^yg.Widget {
	ui := parent.ui
	e := &h.events
	bg, border := b.bg, b.border
	if bg == nil {
		bg = yg.Color_Role.Control_Bg
	}
	if border == nil {
		border = yg.Color_Role.Control_Border
	}
	border_width := b.border_width if b.border_width > 0 else 1
	root := yg.widget_make(
		ui,
		parent,
		{
			name = b.name,
			rect = {0, 0, b.width, b.height},
			size = yg.size_fixed(b.width, b.height),
		},
	)
	yg.widget_add_view(root)
	yg.widget_view_rename(root, e.raw_enter, e.enter)
	yg.widget_view_rename(root, e.raw_leave, e.leave)
	yg.widget_view_rename(root, e.raw_down, e.down)
	yg.widget_view_rename(root, e.raw_up, e.up)
	yg.widget_view_rename(root, e.raw_move, e.move)

	size := yg.size_fixed(b.width, b.height)
	size.padding = {6, 14, 6, 14}
	background := round_bg(bg, b.radius)
	background.relief = yg.RELIEF_RAISED
	background.relief_fill = .Vertical
	visual := yg.widget_make(
		ui,
		root,
		{
			name = b.label_name,
			rect = {0, 0, b.width, b.height},
			size = size,
			background = background,
			border = round_edge(border, b.radius, border_width),
			text = txt(b.caption, BODY_TEXT, 13, alignment = .Center),
			mouse = {
				mouse_enter = e.raw_enter,
				mouse_leave = e.raw_leave,
				mouse_down = e.raw_down,
				mouse_up = e.raw_up,
				mouse_move = e.raw_move,
			},
		},
	)
	// empty: the caption
	yg.widget_add_tooltip(visual)

	entry := Hover_Entry {
		view          = root.handle,
		visual        = visual.handle,
		anim          = anim,
		normal_bg     = bg,
		normal_border = border,
		cursor_x      = 0.5,
	}
	if entry.anim.hover_border == nil {
		entry.anim.hover_border = yg.Color_Role.Control_Hover_Border
	}
	speed: f32 = HOVER_FADE_SPEED
	yg.animation_start(&entry.hover_timer, 1 / speed, .Once)
	yg.animation_start(&entry.press_timer, 1 / (speed * 3), .Once)
	yg.animation_start(&entry.grad_timer, 2 * math.PI / 3.5, .Loop)
	entry.grad_timer.running = true
	append(&h.entries, entry)
	return root
}

hover_buttons_animating :: proc(h: ^Hover_Buttons) -> bool {
	for &e in h.entries {
		if hover_entry_animating(&e) {
			return true
		}
	}
	return false
}

@(private = "file")
hover_entry_animating :: proc(e: ^Hover_Entry) -> bool {
	progress := yg.animation_progress(e.hover_timer)
	return(
		e.pulse_pending ||
		!yg.animation_is_at_target(e.hover_timer, e.hovered) ||
		!yg.animation_is_at_target(e.press_timer, e.pressed) ||
		(e.anim.style == .Gradient_Play && (e.hovered || progress > 0.001)) \
	)
}

// Advances the animations by `dt` seconds and shows the changed buttons.
hover_buttons_step :: proc(h: ^Hover_Buttons, ui: ^yg.Ui, dt: f32) {
	for &e in h.entries {
		if !hover_entry_animating(&e) {
			continue
		}
		forward := e.hovered || e.pulse_pending
		yg.animation_step_towards(&e.hover_timer, dt, forward)
		if yg.animation_progress(e.hover_timer) >= HOVER_PULSE_PEAK {
			e.pulse_pending = false
		}
		yg.animation_step_towards(&e.press_timer, dt, e.pressed)
		if e.anim.style == .Gradient_Play &&
		   (forward || yg.animation_progress(e.hover_timer) > 0.001) {
			yg.animation_update(&e.grad_timer, dt)
		}
		hover_entry_show(&e, ui)
	}
}

@(private = "file")
hover_entry_show :: proc(e: ^Hover_Entry, ui: ^yg.Ui) {
	w := yg.ui_widget(ui, e.visual)
	if w == nil {
		return
	}
	hover := yg.animation_progress(e.hover_timer)
	press := yg.animation_progress(e.press_timer)
	target := e.anim.hover_bg
	if e.anim.style == .Gradient_Play && hover > 0.01 {
		phase := yg.animation_map(e.grad_timer, 0, 2 * math.PI)
		wave := (math.sin(phase + e.cursor_x * math.PI) + 1) * 0.5
		target = lerp_theme_color(target, e.anim.accent_bg, wave)
	}
	bg := lerp_theme_color(e.normal_bg, target, hover)
	bg = lerp_theme_color(bg, e.anim.press_bg, press)
	border := lerp_theme_color(e.normal_border, e.anim.hover_border, hover)
	raised: f32 = yg.RELIEF_RAISED
	relief := raised + (yg.RELIEF_SUNKEN - raised) * press
	changed := yg.assign_if_changed(&w.background.color, bg)
	changed |= yg.assign_if_changed(&w.background.relief, relief)
	changed |= yg.assign_if_changed(&w.border.color, border)
	if changed {
		yg.widget_update(w, .Visuals)
	}
}

@(private = "file")
hover_cursor :: proc(e: ^Hover_Entry, ui: ^yg.Ui, ev: yg.View_Data) {
	value, ok := yg.payload_get(ev.payload, yg.Mouse_Event_Value)
	w := yg.ui_widget(ui, e.visual)
	if ok && w != nil && w.rect.width > 0 {
		e.cursor_x = clamp(value.local.x / w.rect.width, 0, 1)
	}
}

@(private = "file", rodata)
HOVER_PROCS := yg.Controller_Procs {
	handle_event = proc(c: ^yg.Controller, ev: yg.App_Event) -> bool {
		h := (^Hover_Buttons)(c.data)
		data, ok := ev.data.(yg.View_Data)
		if !ok || data.view_widget == {} {
			return false
		}
		entry: ^Hover_Entry
		for &e in h.entries {
			if e.view == data.view_widget {
				entry = &e
				break
			}
		}
		if entry == nil {
			return false
		}
		events := &h.events
		switch data.id {
		case events.enter:
			entry.hovered = true
			entry.pulse_pending = true
			hover_cursor(entry, c.ui, data)
		case events.leave:
			entry.hovered = false
			entry.pressed = false
		case events.down:
			entry.pressed = true
		case events.up:
			if entry.pressed {
				entry.pressed = false
				if entry.anim.action != 0 {
					yg.ui_send_event(
						c.ui,
						{
							data = yg.View_Data {
								id = entry.anim.action,
								widget = entry.view,
							},
						},
					)
				}
			}
		case events.move:
			hover_cursor(entry, c.ui, data)
			if entry.anim.style == .Gradient_Play {
				hover_entry_show(entry, c.ui)
			}
		case:
			return false
		}
		if hover_buttons_animating(h) {
			yg.controller_request_frame(c)
		}
		return true
	},
	on_frame = proc(c: ^yg.Controller, time: yg.Frame_Time) {
		h := (^Hover_Buttons)(c.data)
		hover_buttons_step(h, c.ui, time.dt_sec)
		if hover_buttons_animating(h) {
			yg.controller_request_frame(c)
		}
	},
	on_widget_released = proc(c: ^yg.Controller, w: ^yg.Widget) {
		h := (^Hover_Buttons)(c.data)
		#reverse for e, i in h.entries {
			if e.view == w.handle || e.visual == w.handle {
				ordered_remove(&h.entries, i)
			}
		}
	},
}
