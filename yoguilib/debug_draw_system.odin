package yoguilib

// Debug builds: outlines and names of widgets over the painted tree, hidden,
// off screen and clipped ones too. Release builds draw nothing.

import "core:strconv"
import "core:strings"

import "render"

// used in debug builds only
_ :: strconv
_ :: strings
_ :: render

// The component of `widget_set_debug_draw`.
Debug_Draw :: struct {
	// Draw the descendants too.
	recursive:   bool,
	// Draw hidden widgets too, dashed.
	draw_hidden: bool,
}

// Puts the overlay on `w`, or removes it when `value` is nil.
widget_set_debug_draw :: proc(
	w: ^Widget,
	value: Maybe(Debug_Draw),
	loc := #caller_location,
) {
	if v, ok := value.?; ok {
		ui_require_debug_draw_system(w.ui, loc)
		component_set(w, &w.debug_draw, v, loc)
	} else if w.debug_draw != nil {
		free(w.debug_draw, w.ui.allocator)
		w.debug_draw = nil
	} else {
		return
	}
	widget_update(w, .Visuals)
}

ui_require_debug_draw_system :: proc(ui: ^Ui, loc := #caller_location) {
	if ui_find_system(ui, &DEBUG_DRAW_PROCS) != nil {
		return
	}
	s := new(Widget_System, ui.allocator, loc)
	s.allocator = ui.allocator
	s.procs = &DEBUG_DRAW_PROCS
	s.data = s
	s.priority = 100
	s.phases = {.Render}
	ui_register_system(ui, s, loc)
}

@(private = "file", rodata)
DEBUG_DRAW_PROCS := Widget_System_Procs {
	render = proc(s: ^Widget_System, ctx: ^System_Context) {
		when ODIN_DEBUG {
			r := ctx.renderer
			if r == nil || ctx.root == nil {
				return
			}
			// taken before the outlines, which are draw calls too
			render.renderer_flush(r)
			stats := render.frame_stats
			if draw_tree(r, ctx.root, {}, nil) {
				draw_stats(r, stats)
			}
		}
	},
	destroy = system_free,
}

when ODIN_DEBUG {

	@(private = "file")
	draw_label :: proc(
		r: ^render.Renderer,
		text: string,
		pos: render.Point,
		color, background: render.Color,
	) {
		size := render.renderer_measure_text(r, text)
		render.renderer_fill_rect(
			r,
			{pos.x, pos.y, size.x, size.y},
			background,
		)
		render.renderer_draw_text(r, text, pos, color)
	}

	// True if anything was drawn.
	@(private = "file")
	draw_tree :: proc(
		r: ^render.Renderer,
		w: ^Widget,
		origin: render.Point,
		inherited: ^Debug_Draw,
	) -> (
		active: bool,
	) {
		abs := render.Rect {
			origin.x + w.rect.x,
			origin.y + w.rect.y,
			w.rect.width,
			w.rect.height,
		}
		next := inherited
		comp := inherited
		if w.debug_draw != nil {
			comp = w.debug_draw
			next = comp if comp.recursive else nil
		}
		if comp != nil {
			active = true
			if !w.hidden || comp.draw_hidden {
				color := render.Color{0, 1, 0, 1}
				if w.hidden {
					color = {1, 0.5, 0, 1}
					render.renderer_draw_rect_dashed(r, abs, 1, {4, 3}, color)
				} else {
					render.renderer_draw_rect(r, abs, color, 1)
				}
				name := w.name
				if w.hidden {
					name = strings.concatenate(
						{w.name, " [hidden]"},
						context.temp_allocator,
					)
				}
				if name != "" {
					draw_label(r, name, {abs.x, abs.y}, color, {0, 0, 0, 0.6})
				}
			}
		}
		for child in w.children {
			active |= draw_tree(r, child, {abs.x, abs.y}, next)
		}
		return
	}

	// The counters of this frame in the top right corner.
	@(private = "file")
	draw_stats :: proc(r: ^render.Renderer, stats: render.Frame_Stats) {
		buf: [128]u8
		b := strings.builder_from_bytes(buf[:])
		number :: proc(b: ^strings.Builder, label: string, n: int) {
			digits: [24]u8
			strings.write_string(b, label)
			strings.write_string(b, strconv.write_int(digits[:], i64(n), 10))
		}
		number(&b, "draws ", stats.draw_calls)
		number(&b, " text ", stats.text_draw_calls)
		number(&b, " glyphs ", stats.glyph_quads)
		number(&b, " clips ", stats.clip_changes)
		text := strings.to_string(b)
		size := render.renderer_measure_text(r, text)
		pos := render.Point{render.renderer_logic_size(r).x - size.x, 0}
		draw_label(r, text, pos, {1, 1, 0, 1}, {0, 0, 0, 0.8})
	}
}
