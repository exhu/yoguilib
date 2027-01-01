package yoguilib

// Outlines the focused widget after keyboard or API focus. Drawn over the
// painted widgets, installed with the focus system.

import "render"

Focus_Ring_Style :: struct {
	// Nil is `Color_Role.Focus_Ring`.
	color:         Theme_Color,
	// Grows inwards from the ring rect.
	line_width:    f32,
	// From the widget edge to the ring; positive is inside the widget, so
	// that ancestor clipping does not cut it.
	inset:         f32,
	// 0 draws a square outline.
	corner_radius: f32,
}

Focus_Ring_System :: struct {
	using system: Widget_System,
	style:        Focus_Ring_Style,
}

ui_require_focus_ring :: proc(
	ui: ^Ui,
	loc := #caller_location,
) -> ^Focus_Ring_System {
	if s := ui_find_system(ui, &RING_PROCS); s != nil {
		return (^Focus_Ring_System)(s.data)
	}
	s := new(Focus_Ring_System, ui.allocator, loc)
	s.allocator = ui.allocator
	s.procs = &RING_PROCS
	s.data = s
	s.priority = 50
	s.phases = {.Render}
	s.style = {
		line_width    = 2,
		inset         = 1,
		corner_radius = 3,
	}
	ui_register_system(ui, s, loc)
	return s
}

// The widget to outline; nil while the focus does not show or the focused
// widget is not visible.
focus_ring_target :: proc(ui: ^Ui) -> ^Visible_Widget {
	if !ui.focus_visible {
		return nil
	}
	for &v in ui.visible {
		if v.widget.handle == ui.focused {
			return &v
		}
	}
	return nil
}

@(private = "file", rodata)
RING_PROCS := Widget_System_Procs {
	render = proc(s: ^Widget_System, ctx: ^System_Context) {
		style := (^Focus_Ring_System)(s.data).style
		r := ctx.renderer
		v := focus_ring_target(ctx.ui)
		if r == nil || v == nil {
			return
		}
		ring := render.Rect {
			v.abs_rect.x + style.inset,
			v.abs_rect.y + style.inset,
			v.abs_rect.width - 2 * style.inset,
			v.abs_rect.height - 2 * style.inset,
		}
		if ring.width <= 0 || ring.height <= 0 || style.line_width <= 0 {
			return
		}
		color := theme_color_resolve(
			style.color,
			ctx.ui.theme.kind,
			Color_Role.Focus_Ring,
		)
		if v.has_clip {
			render.renderer_push_clip(r, v.clip_rect)
		}
		if style.corner_radius > 0 {
			render.renderer_draw_round_rect(
				r,
				ring,
				style.corner_radius,
				style.line_width,
				color,
			)
		} else {
			render.renderer_draw_rect(r, ring, color, style.line_width)
		}
		if v.has_clip {
			render.renderer_pop_clip(r)
		}
	},
	destroy = system_free,
}
