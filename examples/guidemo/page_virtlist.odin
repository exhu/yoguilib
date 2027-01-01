package main

// Two virtual lists of many items of different kinds and sizes: a vertical
// media browser and a horizontal filmstrip.

import "core:fmt"

import yg "../../yoguilib"
import "../../yoguilib/controls"
import "../../yoguilib/render"

Vertical_Kind :: enum u8 {
	Header,
	Video,
	Image,
	File,
}

Vertical_Item :: struct {
	kind:     Vertical_Kind,
	expanded: bool,
	id:       int,
}

Horizontal_Kind :: enum u8 {
	Keyframe,
	Segment,
	Marker,
}

Horizontal_Item :: struct {
	kind:    Horizontal_Kind,
	resized: bool,
	id:      int,
}

V_LIST_COUNT :: 10000
V_LIST_SMALL_COUNT :: 50
H_LIST_COUNT :: 1200
H_VIEWPORT_WIDTH :: 583
H_VIEWPORT_MIN_WIDTH :: 300
H_VIEWPORT_WIDTH_STEP :: 70

// What the status texts show.
Virtlist_Telemetry :: struct {
	v_items, v_first, v_visible, v_active, v_pooled: int,
	h_items, h_first, h_visible, h_active, h_pooled: int,
	videos, stops:                                   int,
}

Virtlist_Model :: struct {
	using model: yg.Model,
	using shown: Virtlist_Telemetry,
	h_width:     f32,
}

// Registered with the prefix "guidemo.virtList".
Virtlist_Events :: struct {
	vert_changed, horiz_changed:               yg.Event_Id,
	expand_row, insert_above, insert_here:     yg.Event_Id,
	remove_here, toggle_count, jump_5000:      yg.Event_Id,
	horiz_resize, horiz_insert, horiz_remove:  yg.Event_Id,
	horiz_narrow, horiz_widen, horiz_reset:    yg.Event_Id,
}

// A row showing a playing video.
Video_Anim :: struct {
	row:         yg.Widget_Handle,
	phase:       f32,
	track_width: f32,
}

Virtlist_Page :: struct {
	using base:     Page_Base,
	events:         Virtlist_Events,
	model:          yg.Model_Handle(Virtlist_Model),
	reader:         yg.Model_Reader(Virtlist_Model),
	v_list, h_list: yg.Model_Handle(controls.Virt_List_Model),
	v_items:        [dynamic]Vertical_Item,
	h_items:        [dynamic]Horizontal_Item,
	v_next_id:      int,
	h_next_id:      int,
	videos:         [dynamic]Video_Anim,
	stops:          int,
	v_root, h_root: ^yg.Widget,
	v_telemetry:    ^yg.Widget,
	h_telemetry:    ^yg.Widget,
	anim_timer:     yg.Timer_Id,
}

vertical_items_reset :: proc(p: ^Virtlist_Page, count: int) {
	resize(&p.v_items, count)
	for &item, i in p.v_items {
		kind := Vertical_Kind.File
		switch {
		case i % 12 == 0:
			kind = .Header
		case i % 4 == 1:
			kind = .Video
		case i % 4 == 2:
			kind = .Image
		}
		item = {kind, false, i}
	}
	p.v_next_id = count
	clear(&p.videos)
}

horizontal_items_reset :: proc(p: ^Virtlist_Page, count: int) {
	resize(&p.h_items, count)
	for &item, i in p.h_items {
		kind := Horizontal_Kind.Keyframe
		if i % 5 == 0 {
			kind = .Marker
		} else if i % 3 == 1 {
			kind = .Segment
		}
		item = {kind, false, i}
	}
	p.h_next_id = count
}

// Collapses the first expanded item of the visible ones, else expands the
// first video, else toggles the first; -1 without items.
vertical_toggle_expand :: proc(
	items: []Vertical_Item,
	first, visible: int,
) -> int {
	if len(items) == 0 {
		return -1
	}
	start := min(first, len(items) - 1)
	end := min(start + visible, len(items))
	for i in start ..< end {
		if items[i].expanded {
			items[i].expanded = false
			return i
		}
	}
	for i in start ..< end {
		if items[i].kind == .Video {
			items[i].expanded = true
			return i
		}
	}
	items[start].expanded = !items[start].expanded
	return start
}

// As `vertical_toggle_expand`, preferring segments.
horizontal_toggle_resize :: proc(
	items: []Horizontal_Item,
	first, visible: int,
) -> int {
	if len(items) == 0 {
		return -1
	}
	start := min(first, len(items) - 1)
	end := min(start + visible, len(items))
	for i in start ..< end {
		if items[i].resized {
			items[i].resized = false
			return i
		}
	}
	for i in start ..< end {
		if items[i].kind == .Segment {
			items[i].resized = true
			return i
		}
	}
	items[start].resized = !items[start].resized
	return start
}

virtlist_page_build :: proc(
	demo: ^Demo,
	index: int,
	root: ^yg.Widget,
) -> rawptr {
	p := page_new(Virtlist_Page, demo, index)
	ui := demo.ui
	p.v_items.allocator = demo.allocator
	p.h_items.allocator = demo.allocator
	p.videos.allocator = demo.allocator
	vertical_items_reset(p, V_LIST_COUNT)
	horizontal_items_reset(p, H_LIST_COUNT)
	yg.event_set_register(ui, &p.events, "guidemo.virtList")
	p.model = yg.model_create_shared(&ui.models, Virtlist_Model)
	p.model.model.h_width = H_VIEWPORT_WIDTH
	p.reader = yg.handle_reader(p.model)
	p.v_list = yg.model_create_shared(&ui.models, controls.Virt_List_Model)
	p.h_list = yg.model_create_shared(&ui.models, controls.Virt_List_Model)

	build_vertical_section(p, root)
	build_horizontal_section(p, root)

	slot := p.model.model.slot
	page_watch(demo, root, virtlist_update, p, slot)
	page_push(
		p,
		&VIRTLIST_PROCS,
		slot,
		p.v_list.model.slot,
		p.h_list.model.slot,
	)
	virtlist_sync_telemetry(p)
	virtlist_sync_timer(p)
	virtlist_status(p)
	return p
}

virtlist_page_destroy :: proc(demo: ^Demo, state: rawptr) {
	p := (^Virtlist_Page)(state)
	delete(p.v_items)
	delete(p.h_items)
	delete(p.videos)
	free(p, demo.allocator)
}

// A push button of the list toolbars; the colors are those of the dark
// theme.
@(private = "file")
list_button :: proc(
	row: ^yg.Widget,
	name, caption: string,
	width: f32,
	bg, hover: render.Color,
	action: yg.Event_Id,
) {
	press := render.Color {
		hover.r * 0.6,
		hover.g * 0.6,
		hover.b * 0.6,
		1,
	}
	border := tint_line(
		{hover.r + 0.18, hover.g + 0.18, hover.b + 0.18, 1},
	)
	tint_button(
		row,
		{
			name = name,
			caption = caption,
			width = width,
			height = 32,
			bg = tint_bg(bg),
			border = border,
			hover_bg = tint_hover(hover),
			hover_border = border,
			press_bg = tint_press(press),
			press_border = border,
			action = action,
		},
	)
}

@(private = "file")
telemetry_box :: proc(
	card: ^yg.Widget,
	name, label_name: string,
	rect: render.Rect,
	color: yg.Theme_Color,
) -> ^yg.Widget {
	box := note_box(card, name, rect)
	return label(
		box,
		label_name,
		{10, 6, rect.width - 20, 38},
		"",
		color,
		12,
		multiline = true,
	)
}

@(private = "file")
build_vertical_section :: proc(p: ^Virtlist_Page, root: ^yg.Widget) {
	card := section_card(
		root,
		"vListCard",
		"vListCardTitle",
		{20, 68, 605, 576},
		"1. Vertical Media & File Browser (10,000 Heterogeneous Items)",
	)
	label(
		card,
		"vListDesc",
		{16, 34, 573, 18},
		"Single template switching 4 subtrees; oversized rows & live pulse.",
		HINT_TEXT,
		12,
	)
	row := control_row(card, "vListBtnRow", {16, 58, 573, 36}, 6)
	e := p.events
	list_button(
		row,
		"vExpandRowBtn",
		"Expand Row",
		92,
		{0.16, 0.22, 0.30, 1},
		{0.28, 0.48, 0.78, 1},
		e.expand_row,
	)
	list_button(
		row,
		"vInsertAboveBtn",
		"+ Ins Above",
		94,
		{0.12, 0.24, 0.18, 1},
		{0.20, 0.56, 0.36, 1},
		e.insert_above,
	)
	list_button(
		row,
		"vInsertHereBtn",
		"+ Ins Here",
		88,
		{0.14, 0.24, 0.22, 1},
		{0.22, 0.58, 0.50, 1},
		e.insert_here,
	)
	list_button(
		row,
		"vRemoveHereBtn",
		"- Rem Here",
		90,
		{0.26, 0.13, 0.15, 1},
		{0.66, 0.22, 0.26, 1},
		e.remove_here,
	)
	list_button(
		row,
		"vToggleCountBtn",
		"10K / 50",
		78,
		{0.22, 0.18, 0.12, 1},
		{0.58, 0.42, 0.18, 1},
		e.toggle_count,
	)
	list_button(
		row,
		"vJump5000Btn",
		"Jump 5000",
		96,
		{0.20, 0.16, 0.28, 1},
		{0.40, 0.32, 0.68, 1},
		e.jump_5000,
	)
	p.v_root = controls.virt_list(
		p.demo.ui,
		card,
		{
			name = "verticalMediaVirtList",
			rect = {16, 100, 573, 404},
			model = p.v_list.model,
			provider = vertical_provider(p),
			event = p.events.vert_changed,
			item_size = 56,
			style = virtlist_style(6),
		},
	)
	p.v_telemetry = telemetry_box(
		card,
		"vTelemetryBox",
		"vTelemetryLabel",
		{16, 512, 573, 50},
		POSITIVE_TEXT,
	)
}

@(private = "file")
virtlist_style :: proc(item_gap: f32) -> controls.Virt_List_Style {
	style := controls.virt_list_style_default()
	style.item_gap = item_gap
	return style
}

@(private = "file")
build_horizontal_section :: proc(p: ^Virtlist_Page, root: ^yg.Widget) {
	card := section_card(
		root,
		"hListCard",
		"hListCardTitle",
		{645, 68, 615, 576},
		"2. Horizontal Filmstrip & Timeline (1,200 Variable Clips)",
	)
	label(
		card,
		"hListDesc",
		{16, 34, 583, 18},
		"Single template switching keyframe, GOP segment & marker cards.",
		HINT_TEXT,
		12,
	)
	row := control_row(card, "hListBtnRow", {16, 58, 583, 36}, 6)
	e := p.events
	list_button(
		row,
		"hResizeItemBtn",
		"Resize Item",
		98,
		{0.16, 0.22, 0.30, 1},
		{0.28, 0.48, 0.78, 1},
		e.horiz_resize,
	)
	list_button(
		row,
		"hInsertClipBtn",
		"+ Ins Clip",
		86,
		{0.12, 0.24, 0.18, 1},
		{0.20, 0.56, 0.36, 1},
		e.horiz_insert,
	)
	list_button(
		row,
		"hRemoveClipBtn",
		"- Rem Clip",
		88,
		{0.26, 0.13, 0.15, 1},
		{0.66, 0.22, 0.26, 1},
		e.horiz_remove,
	)
	list_button(
		row,
		"hNarrowBtn",
		"- Narrow",
		84,
		{0.24, 0.18, 0.10, 1},
		{0.55, 0.40, 0.18, 1},
		e.horiz_narrow,
	)
	list_button(
		row,
		"hWidenBtn",
		"+ Widen",
		84,
		{0.18, 0.14, 0.26, 1},
		{0.35, 0.30, 0.55, 1},
		e.horiz_widen,
	)
	list_button(
		row,
		"hResetBtn",
		"Reset",
		72,
		{0.18, 0.20, 0.25, 1},
		{0.34, 0.40, 0.52, 1},
		e.horiz_reset,
	)
	p.h_root = controls.virt_list(
		p.demo.ui,
		card,
		{
			name = "horizontalStripVirtList",
			rect = {16, 100, H_VIEWPORT_WIDTH, 244},
			model = p.h_list.model,
			provider = horizontal_provider(p),
			event = p.events.horiz_changed,
			horizontal = true,
			item_size = 140,
			style = virtlist_style(8),
		},
	)
	p.h_telemetry = telemetry_box(
		card,
		"hTelemetryBox",
		"hTelemetryLabel",
		{16, 352, 583, 50},
		HIGHLIGHT_TEXT,
	)
	notes := note_box(card, "virtListNotesBox", {16, 412, 583, 150})
	label(
		notes,
		"virtListNotesTitle",
		{12, 10, 559, 20},
		"VirtList Recycling, Subtree Switching & Oversized Item Flow:",
		tint_text({0.45, 0.80, 1, 1}),
		13,
	)
	label(
		notes,
		"virtListNotesBody",
		{12, 34, 559, 108},
		"- Single reusable widget template per provider; bind_row()\n" +
		"  toggles child subtree visibility (header / video / image / " +
		"file).\n" +
		"- unbind_row() stops video pulses & increments AnimsStopped.\n" +
		"- + Ins Above shifts anchor index so visible rows stay locked in " +
		"place.\n" +
		"- Oversized items (> viewport width & height) drive both " +
		"scrollbars.",
		HINT_TEXT,
		12,
		multiline = true,
	)
}

@(private = "file")
virtlist_update :: proc(data: rawptr) {
	p := (^Virtlist_Page)(data)
	if !yg.reader_changed(&p.reader) {
		return
	}
	m := yg.reader_get(p.reader)
	if w := p.h_root; w.rect.width != m.h_width {
		w.size.width = {m.h_width, .Fixed}
		w.rect.width = m.h_width
		yg.widget_update(w, .Layout)
	}
	set_caption(
		p.v_telemetry,
		"Items: %d | FirstVis: %d | VisCount: %d | Active: %d | " +
		"Pooled: %d\n" +
		"ActiveVideos: %d | AnimsStopped: %d | Expand Row -> 700x400px",
		m.v_items,
		m.v_first,
		m.v_visible,
		m.v_active,
		m.v_pooled,
		m.videos,
		m.stops,
	)
	set_caption(
		p.h_telemetry,
		"Items: %d | FirstVis: %d | VisCount: %d | Active: %d | " +
		"Pooled: %d\n" +
		"ViewportWidth: %.0fpx | Resize Item / - Narrow tests overflow",
		m.h_items,
		m.h_first,
		m.h_visible,
		m.h_active,
		m.h_pooled,
		m.h_width,
	)
}

@(private = "file")
virtlist_sync_telemetry :: proc(p: ^Virtlist_Page) {
	v := yg.handle_get(p.v_list)
	h := yg.handle_get(p.h_list)
	now := Virtlist_Telemetry {
		v_items   = len(p.v_items),
		v_first   = v.first_visible,
		v_visible = v.visible_count,
		h_items   = len(p.h_items),
		h_first   = h.first_visible,
		h_visible = h.visible_count,
		videos    = len(p.videos),
		stops     = p.stops,
	}
	if list := controls.virt_list_viewport(p.v_root).virt_list; list != nil {
		now.v_active, now.v_pooled = len(list.rows), len(list.pool)
	}
	if list := controls.virt_list_viewport(p.h_root).virt_list; list != nil {
		now.h_active, now.h_pooled = len(list.rows), len(list.pool)
	}
	m := yg.handle_get(p.model)
	if m.shown == now {
		return
	}
	yg.model_edit(m)
	m.shown = now
	yg.model_commit(m)
}

@(private = "file")
virtlist_status :: proc(p: ^Virtlist_Page) {
	m := yg.handle_get(p.model)
	demo_page_status(
		p.demo,
		p.index,
		fmt.tprintf(
			"Vert: %d (vis %d) | Horiz: %d (vis %d) | Videos: %d | " +
			"Stops: %d",
			m.v_items,
			m.v_first,
			m.h_items,
			m.h_first,
			m.videos,
			m.stops,
		),
	)
}

// The pulses run only while the page is shown and has videos.
@(private = "file")
virtlist_sync_timer :: proc(p: ^Virtlist_Page) {
	if page_is_active(p) && len(p.videos) > 0 {
		if p.anim_timer == yg.INVALID_TIMER_ID {
			p.anim_timer = yg.controller_start_timer(p, 33, .Repeat)
		}
	} else {
		yg.controller_stop_timer(p, &p.anim_timer)
	}
}

@(private = "file")
commit_h_width :: proc(p: ^Virtlist_Page, width: f32) {
	m := yg.handle_get(p.model)
	if m.h_width != width {
		yg.model_edit(m)
		m.h_width = width
		yg.model_commit(m)
	}
}

@(private = "file")
insert_vertical :: proc(p: ^Virtlist_Page, index: int) {
	at := clamp(index, 0, len(p.v_items))
	inject_at(&p.v_items, at, Vertical_Item{.Video, false, p.v_next_id})
	p.v_next_id += 1
	m := yg.handle_edit(p.v_list)
	controls.virt_list_model_insert(m, at, 1)
	yg.handle_commit(p.v_list)
}

@(private = "file")
vertical_action :: proc(p: ^Virtlist_Page, id: yg.Event_Id) -> bool {
	e := p.events
	v := yg.handle_get(p.v_list)
	first, visible := v.first_visible, v.visible_count
	count := len(p.v_items)
	switch id {
	case e.expand_row:
		i := vertical_toggle_expand(p.v_items[:], first, visible)
		if i >= 0 {
			m := yg.handle_edit(p.v_list)
			controls.virt_list_model_update(m, i, 1)
			yg.handle_commit(p.v_list)
		}
	case e.insert_above:
		insert_vertical(p, 0)
	case e.insert_here:
		insert_vertical(p, first)
	case e.remove_here:
		if count == 0 {
			return true
		}
		i := min(first, count - 1)
		ordered_remove(&p.v_items, i)
		m := yg.handle_edit(p.v_list)
		controls.virt_list_model_remove(m, i, 1)
		yg.handle_commit(p.v_list)
	case e.toggle_count:
		vertical_items_reset(
			p,
			V_LIST_SMALL_COUNT if count > V_LIST_SMALL_COUNT else V_LIST_COUNT,
		)
		m := yg.handle_edit(p.v_list)
		controls.virt_list_model_scroll_to(m, 0)
		yg.handle_commit(p.v_list)
	case e.jump_5000:
		if count == 0 {
			return true
		}
		m := yg.handle_edit(p.v_list)
		controls.virt_list_model_scroll_to(
			m,
			5000 if count > 5000 else count / 2,
		)
		yg.handle_commit(p.v_list)
	case:
		return false
	}
	return true
}

@(private = "file")
horizontal_action :: proc(p: ^Virtlist_Page, id: yg.Event_Id) -> bool {
	e := p.events
	h := yg.handle_get(p.h_list)
	first, visible := h.first_visible, h.visible_count
	width := yg.handle_get(p.model).h_width
	switch id {
	case e.horiz_resize:
		i := horizontal_toggle_resize(p.h_items[:], first, visible)
		if i >= 0 {
			m := yg.handle_edit(p.h_list)
			controls.virt_list_model_update(m, i, 1)
			yg.handle_commit(p.h_list)
		}
	case e.horiz_insert:
		at := clamp(first, 0, len(p.h_items))
		item := Horizontal_Item{.Segment, false, p.h_next_id}
		inject_at(&p.h_items, at, item)
		p.h_next_id += 1
		m := yg.handle_edit(p.h_list)
		controls.virt_list_model_insert(m, at, 1)
		yg.handle_commit(p.h_list)
	case e.horiz_remove:
		if len(p.h_items) == 0 {
			return true
		}
		i := min(first, len(p.h_items) - 1)
		ordered_remove(&p.h_items, i)
		m := yg.handle_edit(p.h_list)
		controls.virt_list_model_remove(m, i, 1)
		yg.handle_commit(p.h_list)
	case e.horiz_narrow:
		if width > H_VIEWPORT_MIN_WIDTH {
			narrower := width - H_VIEWPORT_WIDTH_STEP
			commit_h_width(p, max(narrower, H_VIEWPORT_MIN_WIDTH))
		}
	case e.horiz_widen:
		if width < H_VIEWPORT_WIDTH {
			wider := width + H_VIEWPORT_WIDTH_STEP
			commit_h_width(p, min(wider, H_VIEWPORT_WIDTH))
		}
	case e.horiz_reset:
		horizontal_items_reset(p, H_LIST_COUNT)
		m := yg.handle_edit(p.h_list)
		controls.virt_list_model_update(m, 0, H_LIST_COUNT)
		controls.virt_list_model_scroll_to(m, 0)
		yg.handle_commit(p.h_list)
		commit_h_width(p, H_VIEWPORT_WIDTH)
	case:
		return false
	}
	return true
}

@(private = "file")
virtlist_tick :: proc(p: ^Virtlist_Page, dt: f32) {
	if dt <= 0 {
		return
	}
	for &video in p.videos {
		row := yg.ui_widget(p.demo.ui, video.row)
		if row == nil {
			continue
		}
		video.phase += dt * 0.45
		video.phase -= f32(int(video.phase))
		vertical_row_animate(row, video)
	}
}

@(private = "file", rodata)
VIRTLIST_PROCS := yg.Controller_Procs {
	on_pop = proc(c: ^yg.Controller) {
		p := (^Virtlist_Page)(c.data)
		yg.controller_stop_timer(c, &p.anim_timer)
	},
	on_timer = proc(c: ^yg.Controller, id: yg.Timer_Id, dt: f32) {
		p := (^Virtlist_Page)(c.data)
		if id != p.anim_timer {
			return
		}
		virtlist_sync_telemetry(p)
		virtlist_sync_timer(p)
		if page_is_active(p) {
			virtlist_tick(p, dt)
		}
	},
	handle_event = proc(c: ^yg.Controller, ev: yg.App_Event) -> bool {
		p := (^Virtlist_Page)(c.data)
		data, ok := ev.data.(yg.View_Data)
		if !ok {
			return false
		}
		e := p.events
		if data.id == e.vert_changed || data.id == e.horiz_changed {
			virtlist_sync_telemetry(p)
			virtlist_sync_timer(p)
			return true
		}
		return vertical_action(p, data.id) || horizontal_action(p, data.id)
	},
	on_models_changed = proc(c: ^yg.Controller) {
		p := (^Virtlist_Page)(c.data)
		virtlist_sync_telemetry(p)
		virtlist_sync_timer(p)
		virtlist_status(p)
	},
}
