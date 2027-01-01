package main

// Color wave over a hovered widget.
//
// A showcase of extending the library from an application with a widget
// system, using its public API only:
//
// - Widgets are attached with `shimmer_attach`, next to the built-in
//   components of a normal button; the system keeps their data.
// - It requests display frames only while one of them is hovered.
// - It moves the hover color of the built-in `State_Look` and leaves
//   painting, fades and presses to it, so the two never write the same
//   colors.

import "core:math"

import yg "../../yoguilib"

SHIMMER_WAVE_SEC :: 1.8

Shimmer :: struct {
	widget:   yg.Widget_Handle,
	base:     yg.Theme_Color,
	accent:   yg.Theme_Color,
	timer:    yg.Animation_Timer,
	// Pointer position across the widget, 0..1.
	cursor_x: f32,
	active:   bool,
}

Shimmer_System :: struct {
	using system: yg.Widget_System,
	items:        [dynamic]Shimmer,
}

// The `Ui` owns the system; register one only.
shimmer_system_register :: proc(ui: ^yg.Ui) -> ^Shimmer_System {
	s := new(Shimmer_System, ui.allocator)
	s.allocator = ui.allocator
	s.items.allocator = ui.allocator
	s.procs = &SHIMMER_PROCS
	s.data = s
	s.phases = {.Event, .Update, .Pre_Layout}
	yg.ui_register_system(ui, s)
	return s
}

// `w` needs a `State_Look` and a `Hover_State`.
shimmer_attach :: proc(
	s: ^Shimmer_System,
	w: ^yg.Widget,
	base, accent: yg.Theme_Color,
) {
	item := Shimmer {
		widget   = w.handle,
		base     = base,
		accent   = accent,
		cursor_x = 0.5,
	}
	yg.animation_start(&item.timer, SHIMMER_WAVE_SEC, .Loop)
	item.timer.running = true
	append(&s.items, item)
}

shimmer_is_running :: proc(s: ^Shimmer_System) -> bool {
	for item in s.items {
		if item.active {
			return true
		}
	}
	return false
}

// Advances the wave by `dt` seconds and returns its color.
shimmer_step :: proc(item: ^Shimmer, dt: f32) -> yg.Theme_Color {
	yg.animation_update(&item.timer, dt)
	phase := yg.animation_map(item.timer, 0, 2 * math.PI)
	wave := (math.sin(phase + item.cursor_x * math.PI) + 1) * 0.5
	return lerp_theme_color(item.base, item.accent, wave)
}

@(private = "file")
hover_is_shown :: proc(w: ^yg.Widget) -> bool {
	return(
		yg.widget_is_usable(w) &&
		w.state_look != nil &&
		w.hover_state != nil &&
		(w.hover_state.is_hovered || w.state_look.hover_progress > 0) \
	)
}

// Marks the hovered widgets and asks for a frame while there is one.
@(private = "file")
activate :: proc(s: ^Shimmer_System) {
	for &item in s.items {
		if !item.active {
			w := yg.ui_widget(s.ui, item.widget)
			item.active = w != nil && hover_is_shown(w)
		}
	}
	if shimmer_is_running(s) {
		yg.system_request_frame(s)
	}
}

@(private = "file", rodata)
SHIMMER_PROCS := yg.Widget_System_Procs {
	handle_event = proc(
		sys: ^yg.Widget_System,
		ev: yg.App_Event,
		ctx: ^yg.System_Context,
	) -> (
		result: yg.System_Event_Result,
	) {
		motion, ok := ev.data.(yg.Mouse_Motion_Data)
		if !ok {
			return
		}
		s := (^Shimmer_System)(sys.data)
		p := [2]f32{motion.x, motion.y}
		for v in ctx.visible {
			for &item in s.items {
				if item.widget != v.widget.handle ||
				   !yg.visible_widget_contains(v, p) ||
				   v.abs_rect.width <= 0 {
					continue
				}
				item.cursor_x = clamp(
					(p.x - v.abs_rect.x) / v.abs_rect.width,
					0,
					1,
				)
			}
		}
		return
	},
	update = proc(sys: ^yg.Widget_System, ctx: ^yg.System_Context) {
		activate((^Shimmer_System)(sys.data))
	},
	pre_layout = proc(sys: ^yg.Widget_System, ctx: ^yg.System_Context) {
		activate((^Shimmer_System)(sys.data))
	},
	on_frame = proc(
		sys: ^yg.Widget_System,
		ctx: ^yg.System_Context,
		time: yg.Frame_Time,
	) {
		s := (^Shimmer_System)(sys.data)
		for &item in s.items {
			if !item.active {
				continue
			}
			w := yg.ui_widget(ctx.ui, item.widget)
			if w == nil || !hover_is_shown(w) {
				item.active = false
				continue
			}
			yg.widget_set_hover_bg(w, shimmer_step(&item, time.dt_sec))
		}
		if shimmer_is_running(s) {
			yg.system_request_frame(s)
		}
	},
	on_widget_released = proc(sys: ^yg.Widget_System, w: ^yg.Widget) {
		s := (^Shimmer_System)(sys.data)
		#reverse for item, i in s.items {
			if item.widget == w.handle {
				unordered_remove(&s.items, i)
			}
		}
	},
	destroy = proc(sys: ^yg.Widget_System) {
		s := (^Shimmer_System)(sys.data)
		delete(s.items)
		free(s, s.allocator)
	},
}
