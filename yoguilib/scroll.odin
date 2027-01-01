package yoguilib

// Scrolls the first in-flow child of a widget inside its clipped content
// area. Installed by `widget_add_scroll`.

import "core:math"

import "render"

Scrollable_Area :: struct {
	// Logic units; the child is at the content origin minus this.
	offset:               render.Point,
	// Keeps the offset as set instead of clamping it to the content.
	no_clamp:             bool,
	// View event with a `Scroll_Value`, sent after layout when the sizes or
	// the offset changed; 0 is none.
	scroll_changed_event: Event_Id,
	// Of the first child and of the content area, written by layout.
	content_size:         render.Point,
	viewport_size:        render.Point,
	// What the last event reported.
	sent:                 Scroll_Value,
	is_sent:              bool,
}

// The payload of `scroll_changed_event`.
Scroll_Value :: struct {
	content_size, viewport_size, offset: render.Point,
}

widget_add_scroll :: proc(
	w: ^Widget,
	value := Scrollable_Area{},
	loc := #caller_location,
) -> ^Scrollable_Area {
	ui_require_scroll_system(w.ui, loc)
	return component_set(w, &w.scroll, value, loc)
}

ui_require_scroll_system :: proc(ui: ^Ui, loc := #caller_location) {
	if ui_find_system(ui, &SCROLL_PROCS) != nil {
		return
	}
	s := new(Widget_System, ui.allocator, loc)
	s.allocator = ui.allocator
	s.procs = &SCROLL_PROCS
	s.data = s
	s.priority = 10
	s.phases = {.Layout, .Post_Layout}
	ui_register_system(ui, s, loc)
}

@(private = "file")
scroll_layout :: proc(w: ^Widget) {
	sa := w.scroll
	w.clip_children = true
	content := widget_content_area(w)
	sa.viewport_size = {content.width, content.height}
	child: ^Widget
	for c in w.children {
		if !c.hidden && !widget_is_out_of_flow(c) {
			child = c
			break
		}
	}
	if child == nil {
		sa.content_size = {}
		if !sa.no_clamp {
			sa.offset = {}
		}
		return
	}
	sa.content_size = {child.rect.width, child.rect.height}
	for i in 0 ..< 2 {
		if math.is_nan(sa.offset[i]) || math.is_inf(sa.offset[i]) {
			sa.offset[i] = 0
		}
		if !sa.no_clamp {
			most := max(0, sa.content_size[i] - sa.viewport_size[i])
			sa.offset[i] = clamp(sa.offset[i], 0, most)
		}
	}
	child.rect.x = content.x - sa.offset.x
	child.rect.y = content.y - sa.offset.y
}

@(private = "file", rodata)
SCROLL_PROCS := Widget_System_Procs {
	layout = proc(s: ^Widget_System, ctx: ^System_Context) {
		if ctx.root == nil || ctx.root.hidden {
			return
		}
		for v in ctx.unclipped {
			if v.widget.scroll != nil {
				scroll_layout(v.widget)
			}
		}
	},
	post_layout = proc(s: ^Widget_System, ctx: ^System_Context) {
		if ctx.root == nil || ctx.root.hidden {
			return
		}
		for v in ctx.unclipped {
			sa := v.widget.scroll
			if sa == nil {
				continue
			}
			now := Scroll_Value{sa.content_size, sa.viewport_size, sa.offset}
			if sa.is_sent && sa.sent == now {
				continue
			}
			sa.sent = now
			sa.is_sent = true
			if sa.scroll_changed_event != 0 {
				ui_pass_view_event(
					ctx.ui,
					v.widget,
					sa.scroll_changed_event,
					payload_make(now),
				)
			}
		}
	},
	destroy = system_free,
}
