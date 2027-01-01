package tests

import "core:mem"
import "core:testing"

import yg "../yoguilib"
import "../yoguilib/controls"

// Runs the systems of one frame without a window.
headless_frame :: proc(ui: ^yg.Ui, root: ^yg.Widget) {
	yg.ui_run_queued_events(ui)
	list := make([dynamic]yg.Visible_Widget, context.temp_allocator)
	ctx := yg.system_context(ui)
	ctx.root = root
	collect :: proc(
		ctx: ^yg.System_Context,
		list: ^[dynamic]yg.Visible_Widget,
	) {
		yg.widgets_collect_visible(ctx.root, {}, true, list)
		ctx.unclipped = list[:]
		ctx.visible = list[:]
	}
	collect(&ctx, &list)
	for s in yg.pipeline_systems(ui, .Pre_Layout) {
		if s.procs.pre_layout != nil {
			s.procs.pre_layout(s, &ctx)
		}
	}
	collect(&ctx, &list)
	for s in yg.pipeline_systems(ui, .Layout) {
		s.procs.layout(s, &ctx)
	}
	yg.widget_clear_layout_dirty(root)
	collect(&ctx, &list)
	for s in yg.pipeline_systems(ui, .Post_Layout) {
		if s.procs.post_layout != nil {
			s.procs.post_layout(s, &ctx)
		}
	}
	yg.ui_run_queued_events(ui)
}

@(private = "file")
Rows :: struct {
	ui:                      ^yg.Ui,
	count:                   int,
	creates, binds, unbinds: int,
	// Sizes of the rows by index; 40 and 100 without.
	main, cross:             []f32,
	// Of `item_size`.
	given:                   f32,
	keys:                    []u64,
	horizontal:              bool,
}

@(private = "file")
rows_provider :: proc(r: ^Rows) -> yg.Virt_List_Provider {
	return {
		count = proc(data: rawptr) -> int {
			return (^Rows)(data).count
		},
		create_row = proc(data: rawptr, list: ^yg.Widget) -> ^yg.Widget {
			r := (^Rows)(data)
			r.creates += 1
			w := yg.widget_create(r.ui, "row")
			yg.widget_add_size(w, yg.size_fixed(100, 40))
			yg.widget_add_child(list, w)
			return w
		},
		bind_row = proc(data: rawptr, w: ^yg.Widget, index: int) {
			r := (^Rows)(data)
			r.binds += 1
			main := r.main[index] if index < len(r.main) else 40
			cross := r.cross[index] if index < len(r.cross) else 100
			size := yg.size_fixed(cross, main)
			if r.horizontal {
				size = yg.size_fixed(main, cross)
			}
			w.size^ = size
		},
		unbind_row = proc(data: rawptr, w: ^yg.Widget) {
			(^Rows)(data).unbinds += 1
		},
		data = r,
	}
}

@(private = "file")
make_list :: proc(
	ui: ^yg.Ui,
	parent: ^yg.Widget,
	rect: [4]f32,
	options: yg.Virt_List_Options,
) -> ^yg.Widget {
	w := yg.widget_create(ui, "list")
	w.rect = {rect.x, rect.y, rect.z, rect.w}
	yg.widget_add_virt_list(w, options)
	if parent != nil {
		yg.widget_add_child(parent, w)
	}
	return w
}

@(private = "file")
shown :: proc(list: ^yg.Widget) -> int {
	return len(list.virt_list.rows)
}

@(private = "file")
pooled :: proc(list: ^yg.Widget) -> int {
	return len(list.virt_list.pool)
}

@(private = "file")
row_widget :: proc(list: ^yg.Widget, i: int) -> ^yg.Widget {
	return yg.ui_widget(list.ui, list.virt_list.rows[i].widget)
}

@(test)
test_virt_list_reuse :: proc(t: ^testing.T) {
	ui: yg.Ui
	yg.ui_init_headless(&ui)
	defer yg.ui_destroy(&ui)
	rows := Rows{ui = &ui, count = 1000}
	list := make_list(
		&ui,
		nil,
		{0, 0, 120, 100},
		{provider = rows_provider(&rows), gap = 4},
	)
	headless_frame(&ui, list)
	testing.expect(t, list.clip_children)
	testing.expect_value(t, rows.creates, 3)
	testing.expect_value(t, shown(list), 3)
	testing.expect_value(t, pooled(list), 0)
	testing.expect_value(t, list.virt_list.anchor_index, 0)
	testing.expect_value(t, list.virt_list.metrics.visible_count, 3)
	testing.expect_value(t, list.virt_list.metrics.first_visible, 0)

	yg.virt_list_scroll_to(list, 100)
	headless_frame(&ui, list)
	testing.expect_value(t, rows.unbinds, 2)
	testing.expect_value(t, list.virt_list.anchor_index, 2)
	testing.expect_value(t, shown(list), 3)
	testing.expect(t, rows.creates <= 4)
	index, ok := yg.virt_list_row_index(row_widget(list, 1))
	testing.expect(t, ok && index == 3)

	yg.ui_release_widget(&ui, list)
	testing.expect_value(t, yg.ui_widget_count(&ui), 0)
}

@(test)
test_virt_list_variable_rows :: proc(t: ^testing.T) {
	ui: yg.Ui
	yg.ui_init_headless(&ui)
	defer yg.ui_destroy(&ui)
	Hetero :: struct {
		ui:      ^yg.Ui,
		types:   [4]int,
		heights: [4]f32,
		count:   int,
		creates: int,
	}
	h := Hetero{&ui, {0, 1, 0, 0}, {30, 220, 30, 30}, 3, 0}
	provider := yg.Virt_List_Provider {
		count = proc(data: rawptr) -> int {
			return (^Hetero)(data).count
		},
		create_row = proc(data: rawptr, list: ^yg.Widget) -> ^yg.Widget {
			h := (^Hetero)(data)
			h.creates += 1
			row := yg.widget_create(h.ui, "row")
			yg.widget_add_size(row, {})
			yg.widget_add_flex(row, {direction = .Column, align = .Start})
			yg.widget_add_child(list, row)
			for size in ([2][2]f32{{120, 30}, {320, 90}}) {
				c := yg.widget_create(h.ui, "variant")
				yg.widget_add_size(c, yg.size_fixed(size.x, size.y))
				yg.widget_add_child(row, c)
			}
			return row
		},
		bind_row = proc(data: rawptr, w: ^yg.Widget, index: int) {
			h := (^Hetero)(data)
			type := h.types[index]
			for c, i in w.children {
				yg.widget_update_visibility(c, i == type)
			}
			w.children[type].size.height = {h.heights[index], .Fixed}
			yg.widget_update(w.children[type], .Layout)
		},
		data = &h,
	}
	list := make_list(
		&ui,
		nil,
		{0, 0, 150, 100},
		{provider = provider, gap = 4},
	)
	v := list.virt_list
	headless_frame(&ui, list)
	testing.expect_value(t, h.creates, 2)
	testing.expect_value(t, shown(list), 2)
	testing.expect_value(t, v.metrics.max_cross_size, 320)

	// into the oversized item, panning across
	yg.virt_list_scroll_by(list, 60)
	yg.virt_list_scroll_cross_to(list, 90)
	headless_frame(&ui, list)
	testing.expect_value(t, v.anchor_index, 1)
	testing.expect_value(t, v.anchor_offset, -26)
	testing.expect_value(t, v.metrics.cross_offset, 90)
	testing.expect_value(t, shown(list), 1)
	testing.expect_value(t, row_widget(list, 0).rect.x, -90)
	testing.expect_value(t, row_widget(list, 0).rect.y, -26)

	yg.virt_list_scroll_by(list, 120)
	headless_frame(&ui, list)
	testing.expect_value(t, v.anchor_index, 1)
	testing.expect_value(t, v.anchor_offset, -146)
	testing.expect_value(t, shown(list), 2)
}

@(test)
test_virt_list_update_rows :: proc(t: ^testing.T) {
	ui: yg.Ui
	yg.ui_init_headless(&ui)
	defer yg.ui_destroy(&ui)
	main := [4]f32{30, 30, 30, 30}
	rows := Rows{ui = &ui, count = 4, main = main[:]}
	list := make_list(
		&ui,
		nil,
		{0, 0, 200, 100},
		{provider = rows_provider(&rows), gap = 2},
	)
	headless_frame(&ui, list)
	testing.expect_value(t, shown(list), 4)

	main[1] = 50
	yg.virt_list_update(list, 1, 1)
	headless_frame(&ui, list)
	testing.expect_value(t, shown(list), 3)
	testing.expect_value(t, pooled(list), 1)

	// a row which changed by itself is measured again
	row := row_widget(list, 0)
	row.size.height = {50, .Fixed}
	yg.widget_update(row, .Layout)
	headless_frame(&ui, list)
	testing.expect_value(t, shown(list), 2)
	testing.expect_value(t, pooled(list), 2)
}

@(test)
test_virt_list_anchor :: proc(t: ^testing.T) {
	ui: yg.Ui
	yg.ui_init_headless(&ui)
	defer yg.ui_destroy(&ui)
	rows := Rows{ui = &ui, count = 20}
	list := make_list(
		&ui,
		nil,
		{0, 0, 120, 100},
		{provider = rows_provider(&rows), gap = 4},
	)
	v := list.virt_list
	yg.virt_list_scroll_to_index(list, 5)
	yg.virt_list_scroll_by(list, 12)
	headless_frame(&ui, list)
	testing.expect_value(t, v.anchor_index, 5)
	testing.expect_value(t, v.anchor_offset, -12)

	check :: proc(
		t: ^testing.T,
		list: ^yg.Widget,
		index: int,
		offset: f32,
		loc := #caller_location,
	) {
		headless_frame(list.ui, list)
		v := list.virt_list
		testing.expect_value(t, v.anchor_index, index, loc = loc)
		testing.expect_value(t, v.anchor_offset, offset, loc = loc)
	}
	rows.count = 23
	yg.virt_list_insert(list, 2, 3)
	check(t, list, 8, -12)
	rows.count = 25
	yg.virt_list_insert(list, 10, 2)
	check(t, list, 8, -12)
	rows.count = 23
	yg.virt_list_remove(list, 1, 2)
	check(t, list, 6, -12)
	// the anchor itself
	rows.count = 21
	yg.virt_list_remove(list, 6, 2)
	check(t, list, 6, 0)
	// counts near the limit do not wrap
	rows.count = 6
	yg.virt_list_remove(list, 6, max(int))
	headless_frame(&ui, list)
	testing.expect(t, v.anchor_index < 6)
}

@(test)
test_virt_list_item_key :: proc(t: ^testing.T) {
	ui: yg.Ui
	yg.ui_init_headless(&ui)
	defer yg.ui_destroy(&ui)
	keys: [40]u64
	for &k, i in keys {
		k = u64(i)
	}
	rows := Rows{ui = &ui, count = 30, keys = keys[:]}
	provider := rows_provider(&rows)
	provider.item_key = proc(data: rawptr, index: int) -> u64 {
		return (^Rows)(data).keys[index]
	}
	list := make_list(&ui, nil, {0, 0, 120, 100}, {provider = provider})
	yg.virt_list_scroll_to_index(list, 10)
	headless_frame(&ui, list)
	testing.expect_value(t, list.virt_list.anchor_index, 10)

	// five items appear at the front without a report
	for &k, i in keys {
		k = u64(100 + i) if i < 5 else u64(i - 5)
	}
	rows.count = 35
	yg.widget_update(list, .Layout)
	headless_frame(&ui, list)
	testing.expect_value(t, list.virt_list.anchor_index, 15)
}

@(test)
test_virt_list_empty_and_shrink :: proc(t: ^testing.T) {
	ui: yg.Ui
	yg.ui_init_headless(&ui)
	defer yg.ui_destroy(&ui)
	rows := Rows{ui = &ui, count = 10}
	list := make_list(
		&ui,
		nil,
		{0, 0, 120, 100},
		{provider = rows_provider(&rows)},
	)
	v := list.virt_list
	headless_frame(&ui, list)
	testing.expect_value(t, len(v.sizes), 3)

	rows.count = 2
	yg.widget_update(list, .Layout)
	headless_frame(&ui, list)
	testing.expect_value(t, len(v.sizes), 2)

	rows.count = 0
	yg.widget_update(list, .Layout)
	headless_frame(&ui, list)
	testing.expect_value(t, len(v.sizes), 0)
	testing.expect_value(t, shown(list), 0)

	rows.count = 6
	yg.virt_list_insert(list, 0, 3)
	yg.virt_list_insert(list, 3, 3)
	headless_frame(&ui, list)
	testing.expect_value(t, v.anchor_index, 0)
	testing.expect_value(t, shown(list), 3)

	// a released row is forgotten and replaced
	yg.ui_release_widget(&ui, row_widget(list, 0))
	testing.expect_value(t, shown(list), 2)
	testing.expect(t, list.layout_dirty)
	headless_frame(&ui, list)
	testing.expect_value(t, shown(list), 3)
}

@(test)
test_virt_list_horizontal_and_stretch :: proc(t: ^testing.T) {
	ui: yg.Ui
	yg.ui_init_headless(&ui)
	defer yg.ui_destroy(&ui)
	main := [5]f32{60, 60, 60, 60, 60}
	rows := Rows{ui = &ui, count = 5, main = main[:], horizontal = true}
	list := make_list(
		&ui,
		nil,
		{10, 20, 130, 80},
		{provider = rows_provider(&rows), horizontal = true, gap = 5},
	)
	headless_frame(&ui, list)
	testing.expect_value(t, shown(list), 2)
	testing.expect_value(t, row_widget(list, 1).rect.x, 65)

	Auto :: struct {
		ui: ^yg.Ui,
	}
	auto := Auto{&ui}
	provider := yg.Virt_List_Provider {
		count = proc(data: rawptr) -> int {
			return 10
		},
		create_row = proc(data: rawptr, list: ^yg.Widget) -> ^yg.Widget {
			ui := (^Auto)(data).ui
			row := yg.widget_create(ui, "row")
			yg.widget_add_size(row, {height = {30, .Fixed}})
			yg.widget_add_flex(row, {direction = .Row})
			yg.widget_add_child(list, row)
			cell := yg.widget_create(ui, "cell")
			yg.widget_add_size(cell, yg.size_fixed(50, 20))
			yg.widget_add_child(row, cell)
			return row
		},
		bind_row = proc(data: rawptr, w: ^yg.Widget, index: int) {},
		data = &auto,
	}
	other := make_list(
		&ui,
		nil,
		{0, 0, 180, 100},
		{provider = provider, gap = 4, stretch = true},
	)
	yg.virt_list_scroll_to_index(other, 9)
	// twice: the layout system must not undo the stretched width
	for _ in 0 ..< 2 {
		yg.widget_update(other, .Layout)
		headless_frame(&ui, other)
		// 30 * 3 + 4 * 2 < 100: filled from above
		testing.expect_value(t, shown(other), 4)
		testing.expect_value(t, other.virt_list.anchor_index, 6)
		bottom := row_widget(other, 3)
		testing.expect_value(t, bottom.rect.width, 180)
		testing.expect_value(t, bottom.rect.y + bottom.rect.height, 100)
	}
}

@(test)
test_virt_list_item_size :: proc(t: ^testing.T) {
	ui: yg.Ui
	yg.ui_init_headless(&ui)
	defer yg.ui_destroy(&ui)
	rows := Rows{ui = &ui, count = 100, given = 25}
	provider := rows_provider(&rows)
	provider.item_size = proc(data: rawptr, index: int) -> f32 {
		return (^Rows)(data).given
	}
	list := make_list(&ui, nil, {0, 0, 120, 100}, {provider = provider})
	headless_frame(&ui, list)
	testing.expect_value(t, shown(list), 4)
	testing.expect_value(t, row_widget(list, 1).rect.y, 25)
	testing.expect_value(t, list.virt_list.metrics.total_size, 2500)
}

@(test)
test_virt_list_wheel :: proc(t: ^testing.T) {
	ui: yg.Ui
	yg.ui_init_headless(&ui)
	defer yg.ui_destroy(&ui)
	root := yg.widget_create(&ui, "root")
	root.rect = {0, 0, 300, 300}
	rows := Rows{ui = &ui, count = 20}
	list := make_list(
		&ui,
		root,
		{0, 0, 120, 100},
		{provider = rows_provider(&rows), gap = 4},
	)
	headless_frame(&ui, root)

	wheel :: proc(root: ^yg.Widget) -> bool {
		visible := make([dynamic]yg.Visible_Widget, context.temp_allocator)
		yg.widgets_collect_visible(root, {300, 300}, false, &visible)
		ctx := yg.system_context(root.ui)
		ctx.visible = visible[:]
		ev := yg.App_Event {
			data = yg.Mouse_Wheel_Data{y = -1, mouse_x = 20, mouse_y = 20},
		}
		for s in yg.pipeline_systems(root.ui, .Event) {
			if s.procs.handle_event(s, ev, &ctx).consumed {
				return true
			}
		}
		return false
	}
	// a child of the list which takes input does not block
	row_widget(list, 0).handle_input = true
	testing.expect(t, wheel(root))
	headless_frame(&ui, root)
	offset := list.virt_list.metrics.offset
	testing.expect(t, offset > 0)

	list.input_disabled = true
	testing.expect(t, !wheel(root))
	list.input_disabled = false

	overlay := yg.widget_create(&ui, "overlay")
	overlay.rect = {0, 0, 120, 100}
	overlay.handle_input = true
	yg.widget_add_child(root, overlay)
	testing.expect(t, !wheel(root))
	headless_frame(&ui, root)
	testing.expect_value(t, list.virt_list.metrics.offset, offset)
	overlay.handle_input = false
	testing.expect(t, wheel(root))
}

@(test)
test_virt_list_million_rows :: proc(t: ^testing.T) {
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	ui: yg.Ui
	yg.ui_init_headless(&ui, mem.tracking_allocator(&track))
	defer yg.ui_destroy(&ui)
	rows := Rows{ui = &ui, count = 1_000_000}
	list := make_list(
		&ui,
		nil,
		{0, 0, 120, 400},
		{provider = rows_provider(&rows), gap = 2},
	)
	v := list.virt_list
	sweep :: proc(list: ^yg.Widget) {
		for _ in 0 ..< 200 {
			yg.virt_list_scroll_by(list, 170)
			headless_frame(list.ui, list)
		}
		for target in ([4]f64{1e6, 4.2e7, 100, 2e7}) {
			yg.virt_list_scroll_to(list, target)
			headless_frame(list.ui, list)
		}
	}
	headless_frame(&ui, list)
	sweep(list)
	widgets := yg.ui_widget_count(&ui)
	bytes := track.current_memory_allocated
	allocations := track.total_allocation_count
	sweep(list)
	sweep(list)
	testing.expect_value(t, yg.ui_widget_count(&ui), widgets)
	testing.expect(t, widgets <= 13)
	testing.expect_value(t, track.total_allocation_count, allocations)
	testing.expect_value(t, track.current_memory_allocated, bytes)
	testing.expect(t, len(v.sizes) <= yg.VIRT_LIST_SIZE_CACHE)

	yg.virt_list_scroll_to(list, v.metrics.total_size)
	headless_frame(&ui, list)
	testing.expect_value(
		t,
		v.rows[len(v.rows) - 1].index,
		rows.count - 1,
	)
}

@(private = "file")
Seen :: struct {
	using controller: yg.Controller,
	changed:          yg.Event_Id,
	firsts:           [dynamic]i64,
}

@(private = "file", rodata)
SEEN_PROCS := yg.Controller_Procs {
	handle_event = proc(c: ^yg.Controller, ev: yg.App_Event) -> bool {
		s := (^Seen)(c.data)
		v, ok := ev.data.(yg.View_Data)
		if !ok || v.id != s.changed {
			return false
		}
		pos, _ := yg.payload_get(v.payload, controls.Scroll_Pos)
		append(&s.firsts, pos.offset)
		return true
	},
}

@(test)
test_virt_list_control :: proc(t: ^testing.T) {
	ui: yg.Ui
	yg.ui_init_headless(&ui)
	defer yg.ui_destroy(&ui)
	seen: Seen
	defer delete(seen.firsts)
	seen.procs = &SEEN_PROCS
	seen.data = &seen
	seen.changed = yg.event_register(&ui.events, "test.list")
	yg.ui_push_controller(&ui, &seen)

	root := yg.widget_create(&ui, "root")
	root.rect = {0, 0, 900, 300}
	rows := Rows{ui = &ui, count = 100}
	model := yg.model_create_shared(&ui.models, controls.Virt_List_Model).model
	lists: [3]^yg.Widget
	for &list, i in lists {
		list = controls.virt_list(
			&ui,
			root,
			{
				rect = {f32(i) * 300, 0, 300, 200},
				provider = rows_provider(&rows),
				model = model,
				event = seen.changed,
				horizontal = i == 1,
				no_cross_bar = i == 2,
			},
		)
	}
	frames :: proc(ui: ^yg.Ui, root: ^yg.Widget) {
		for _ in 0 ..< 3 {
			headless_frame(ui, root)
		}
	}
	frames(&ui, root)

	viewports: [3]^yg.Widget
	for list, i in lists {
		viewports[i] = controls.virt_list_viewport(list)
	}
	testing.expect_value(t, viewports[0].rect.width, 300 - 18 - 4)
	testing.expect_value(t, viewports[0].rect.height, 200 - 18 - 4)
	testing.expect_value(t, viewports[1].rect.width, 300 - 18 - 4)
	testing.expect_value(t, viewports[2].rect.width, 300 - 18 - 4)
	testing.expect_value(t, viewports[2].rect.height, 200)
	testing.expect_value(t, len(lists[2].children), 2)
	bar := yg.widget_find(lists[0], "vscroll")
	testing.expect(t, bar != nil && bar.rect.height > 0)
	testing.expect(t, len(seen.firsts) >= 3)

	// the arrow of the main scrollbar scrolls its list
	inc := yg.widget_find(bar, "inc")
	testing.expect(t, !inc.input_disabled)
	events: controls.Virt_List_Events
	yg.event_set_register(&ui, &events, "yoguilib.virt_list")
	yg.ui_send_event(
		&ui,
		{
			data = yg.View_Data {
				events.main_bar,
				bar.handle,
				bar.handle,
				yg.payload_make(controls.Scroll_Pos{400}),
			},
		},
	)
	clear(&seen.firsts)
	frames(&ui, root)
	testing.expect(t, viewports[0].virt_list.anchor_index > 5)
	testing.expect_value(t, viewports[1].virt_list.anchor_index, 0)
	testing.expect(t, len(seen.firsts) > 0)
	testing.expect_value(
		t,
		seen.firsts[len(seen.firsts) - 1],
		i64(viewports[0].virt_list.anchor_index),
	)

	// both lists apply a change and a request of the shared model
	rows.count = 104
	yg.model_edit(model)
	controls.virt_list_model_insert(model, 2, 4)
	controls.virt_list_model_scroll_to(model, 20)
	yg.model_commit(model)
	frames(&ui, root)
	for w in viewports {
		testing.expect_value(t, w.virt_list.count, 104)
		testing.expect_value(t, w.virt_list.anchor_index, 20)
	}

	// applied once
	yg.virt_list_scroll_to_index(viewports[0], 30)
	frames(&ui, root)
	testing.expect_value(t, viewports[0].virt_list.anchor_index, 30)

	// too far behind: everything is bound again
	rows.count += 2 * controls.VIRT_LIST_KEPT_CHANGES
	yg.model_edit(model)
	for _ in 0 ..< 2 * controls.VIRT_LIST_KEPT_CHANGES {
		controls.virt_list_model_insert(model, 0, 1)
	}
	yg.model_commit(model)
	frames(&ui, root)
	testing.expect_value(t, viewports[0].virt_list.count, rows.count)

	// an unreported count
	rows.count = 7
	yg.model_edit(model)
	yg.model_commit(model)
	frames(&ui, root)
	testing.expect_value(t, viewports[0].virt_list.count, 7)
}

@(test)
test_virt_list_non_finite :: proc(t: ^testing.T) {
	ui: yg.Ui
	yg.ui_init_headless(&ui)
	defer yg.ui_destroy(&ui)
	rows := Rows{ui = &ui, count = 20}
	list := make_list(
		&ui,
		nil,
		{0, 0, 120, 100},
		{provider = rows_provider(&rows)},
	)
	headless_frame(&ui, list)
	yg.virt_list_scroll_by(list, 50)
	headless_frame(&ui, list)
	offset := list.virt_list.metrics.offset
	nan: f32 = transmute(f32)u32(0x7fc00000)
	inf: f32 = transmute(f32)u32(0x7f800000)
	yg.virt_list_scroll_by(list, nan)
	yg.virt_list_scroll_by(list, inf)
	yg.virt_list_scroll_cross_to(list, nan)
	headless_frame(&ui, list)
	testing.expect_value(t, list.virt_list.metrics.offset, offset)
	testing.expect_value(t, list.virt_list.metrics.cross_offset, 0)
	yg.virt_list_scroll_to(list, f64(nan))
	headless_frame(&ui, list)
	testing.expect_value(t, list.virt_list.metrics.offset, 0)
}
