package controls

// A list of many items with rows only for the visible ones, see
// `yg.Virt_List`, and scrollbars along and across it:
//
//	root [row [viewport, bar], row [bar, corner]]
//
// or, without a cross scrollbar, `[viewport, bar]`. The items come from the
// provider of the desc. Report changes of the items in the model, which every
// list of it applies; without that, commit the model after a change of the
// count and everything is bound again.

import "base:runtime"
import "core:math"

import yg ".."
import "../render"

// Changes which a list may be behind and still apply one by one.
VIRT_LIST_KEPT_CHANGES :: 256

Virt_List_Model :: struct {
	using model:   yg.Model,
	// Written by the list after layout.
	first_visible: int,
	visible_count: int,
	offset:        f64,
	cross_offset:  f32,
	// The last scroll request; `requests` counts them.
	scroll_index:  int,
	requests:      u64,
	// The last changes, a ring; `change_count` counts all of them.
	changes:       [VIRT_LIST_KEPT_CHANGES]yg.Virt_List_Change,
	change_count:  u64,
}

// The following are called between `model_edit` and `model_commit`, after the
// items of the provider changed.

virt_list_model_insert :: proc(m: ^Virt_List_Model, index, count: int) {
	model_record(m, {.Insert, index, count})
}

virt_list_model_remove :: proc(m: ^Virt_List_Model, index, count: int) {
	model_record(m, {.Remove, index, count})
}

// The items changed in place.
virt_list_model_update :: proc(m: ^Virt_List_Model, index, count: int) {
	model_record(m, {.Update, index, count})
}

// Puts item `index` at the viewport start; call it between `model_edit` and
// `model_commit`.
virt_list_model_scroll_to :: proc(m: ^Virt_List_Model, index: int) {
	m.scroll_index = index
	m.requests += 1
}

@(private = "file")
model_record :: proc(m: ^Virt_List_Model, change: yg.Virt_List_Change) {
	if change.count > 0 && change.index >= 0 {
		m.changes[m.change_count % VIRT_LIST_KEPT_CHANGES] = change
		m.change_count += 1
	}
}

Virt_List_Events :: struct {
	// Internal: the viewport and the scrollbars.
	metrics, main_bar, cross_bar: yg.Event_Id,
	// The first visible item or the number of visible ones changed; the
	// payload is a `Scroll_Pos` with the first item. Unless
	// `Virt_List_Desc.event` is set.
	changed:                      yg.View_Event(Scroll_Pos),
}

Virt_List_Style :: struct {
	scrollbar_thickness: f32,
	scrollbar_gap:       f32,
	item_gap:            f32,
	corner_radius:       f32,
	viewport_padding:    yg.Insets,
	viewport_bg:         yg.Theme_Color,
	viewport_border:     yg.Theme_Color,
	corner_bg:           yg.Theme_Color,
	corner_border:       yg.Theme_Color,
	border_width:        f32,
	// Of the cross scrollbar.
	cross_step:          f32,
	scrollbar:           Maybe(Scrollbar_Style),
}

virt_list_style_default :: proc() -> Virt_List_Style {
	role :: yg.Color_Role
	return {
		scrollbar_thickness = 18,
		scrollbar_gap = 4,
		item_gap = 4,
		corner_radius = 6,
		viewport_padding = {4, 4, 4, 4},
		viewport_bg = role.Surface,
		viewport_border = role.Border,
		corner_bg = role.Surface_Sunken,
		corner_border = role.Border_Muted,
		border_width = 1,
		cross_step = 24,
	}
}

Virt_List_Desc :: struct {
	using control: Control_Options,
	// The default size is that of `rect`.
	using sizing:  Size_Options,
	provider:      yg.Virt_List_Provider,
	// Nil creates one.
	model:         ^Virt_List_Model,
	horizontal:    bool,
	// Estimated main axis size of unmeasured items and the step of the wheel
	// and the arrows; 0 is `yg.DEFAULT_VIRT_LIST_ITEM_SIZE`.
	item_size:     f32,
	// Rows without a fixed cross size fill the viewport across.
	stretch:       bool,
	// No cross scrollbar, for rows which fit across.
	no_cross_bar:  bool,
	style:         Maybe(Virt_List_Style),
	// Sent instead of `Virt_List_Events.changed`.
	event:         yg.Event_Id,
}

@(private = "file")
List_View :: struct {
	allocator:      runtime.Allocator,
	root, viewport: ^yg.Widget,
	model:          yg.Model_Reader(Virt_List_Model),
	// `cross` is nil without a cross scrollbar.
	main, cross:    ^Scrollbar_Model,
	event:          yg.Event_Id,
	applied:        u64,
	applied_scroll: u64,
}

@(private = "file")
List_System :: struct {
	using system: yg.Widget_System,
	events:       Virt_List_Events,
}

virt_list :: proc(
	ui: ^yg.Ui,
	parent: ^yg.Widget,
	desc: Virt_List_Desc,
	loc := #caller_location,
) -> ^yg.Widget {
	events := list_require_system(ui, loc).events
	style := desc.style.? or_else virt_list_style_default()
	size := size_resolve(
		desc.sizing,
		{
			width = fixed_or_auto(desc.rect.width),
			height = fixed_or_auto(desc.rect.height),
		},
	)
	root := control_root(
		ui,
		parent,
		desc.control,
		desc.sizing,
		size,
		"virt_list",
		loc,
	)
	if tooltip := desc.tooltip.? or_else ""; tooltip != "" {
		yg.widget_add_tooltip(root, tooltip, loc = loc)
	}

	h := desc.horizontal
	cross_bar := !desc.no_cross_bar
	thickness := max(4, style.scrollbar_thickness)
	gap := max(0, style.scrollbar_gap)
	// of the viewport
	width := desc.rect.width
	height := desc.rect.height
	if cross_bar || !h {
		width = max(1, width - thickness - gap)
	}
	if cross_bar || h {
		height = max(1, height - thickness - gap)
	}

	top := root
	if cross_bar {
		yg.widget_add_flex(root, {direction = .Column, gap = gap}, loc)
		top = part(root, "row", loc)
		yg.widget_add_size(top, fill_size(), loc)
		yg.widget_add_flex(top, {direction = .Row, gap = gap}, loc)
	} else {
		yg.widget_add_flex(
			root,
			{direction = .Column if h else .Row, gap = gap},
			loc,
		)
	}

	viewport := part(top, "viewport", loc)
	viewport.rect = {0, 0, width, height}
	viewport_size := fill_size()
	viewport_size.padding = style.viewport_padding
	yg.widget_add_size(viewport, viewport_size, loc)
	add_face(
		viewport,
		style.viewport_bg,
		nil,
		0,
		style.corner_radius,
		yg.RELIEF_SUNKEN,
		loc = loc,
	)
	// the border stays square cornered
	yg.widget_add_border(
		viewport,
		{color = style.viewport_border, width = style.border_width},
		loc,
	)
	item_size := desc.item_size
	if item_size <= 0 {
		item_size = yg.DEFAULT_VIRT_LIST_ITEM_SIZE
	}
	yg.widget_add_virt_list(
		viewport,
		{
			provider = desc.provider,
			horizontal = h,
			gap = style.item_gap,
			item_size = item_size,
			stretch = desc.stretch,
			metrics_event = events.metrics,
		},
		loc,
	)

	bar_model :: proc(root: ^yg.Widget, step: f32) -> ^Scrollbar_Model {
		m := yg.model_create_for_widget(
			&root.ui.models,
			root.handle,
			Scrollbar_Model,
		).model
		m.visible_size = 1
		m.step_size = i64(max(1, math.round(step)))
		return m
	}
	// a bar beside (`down`) or below the viewport
	add_bar :: proc(
		parent: ^yg.Widget,
		down: bool,
		model: ^Scrollbar_Model,
		event: yg.Event_Id,
		length, thickness: f32,
		style: Maybe(Scrollbar_Style),
		loc: runtime.Source_Code_Location,
	) {
		rect := render.Rect{0, 0, length, thickness}
		if down {
			rect = {0, 0, thickness, length}
		}
		scrollbar_attached(
			parent.ui,
			parent,
			{
				name = "vscroll" if down else "hscroll",
				direction = .Column if down else .Row,
				thickness = thickness,
				rect = rect,
				model = model,
				style = style,
				event = event,
			},
			loc,
		)
	}

	main := bar_model(root, item_size)
	cross: ^Scrollbar_Model
	if cross_bar {
		cross = bar_model(root, style.cross_step)
		add_bar(
			top,
			true,
			cross if h else main,
			events.cross_bar if h else events.main_bar,
			height,
			thickness,
			style.scrollbar,
			loc,
		)
		bottom := part(root, "row", loc)
		bottom.rect = {0, 0, desc.rect.width, thickness}
		yg.widget_add_size(
			bottom,
			{width = {1, .Fraction}, height = {thickness, .Fixed}},
			loc,
		)
		yg.widget_add_flex(bottom, {direction = .Row, gap = gap}, loc)
		add_bar(
			bottom,
			false,
			main if h else cross,
			events.main_bar if h else events.cross_bar,
			width,
			thickness,
			style.scrollbar,
			loc,
		)
		corner := part(bottom, "corner", loc)
		corner.rect = {0, 0, thickness, thickness}
		yg.widget_add_size(corner, yg.size_fixed(thickness, thickness), loc)
		add_face(
			corner,
			style.corner_bg,
			nil,
			0,
			style.corner_radius,
			loc = loc,
		)
		yg.widget_add_border(
			corner,
			{color = style.corner_border, width = style.border_width},
			loc,
		)
	} else {
		add_bar(
			root,
			!h,
			main,
			events.main_bar,
			width if h else height,
			thickness,
			style.scrollbar,
			loc,
		)
	}

	model := desc.model
	if model == nil {
		model = yg.model_create_for_widget(
			&ui.models,
			root.handle,
			Virt_List_Model,
			loc = loc,
		).model
	} else {
		yg.model_ensure_for_widget(
			&ui.models,
			root.handle,
			model,
			yg.model_destroy_none,
			loc = loc,
		)
	}
	v := new(List_View, ui.allocator, loc)
	v^ = {
		allocator = ui.allocator,
		root      = root,
		viewport  = viewport,
		model     = yg.model_reader(model),
		main      = main,
		cross     = cross,
		event     = desc.event if desc.event != 0 else events.changed.id,
		// the items already include the changes; a request still applies
		applied   = model.change_count,
	}
	yg.widget_add_view(root, &VIRT_LIST_VIEW, v, loc)
	yg.widget_view_watch(root, model.slot)
	yg.reader_changed(&v.model)
	list_sync(v)
	return root
}

// The widget with the `yg.Virt_List` of the list `w`, or nil.
virt_list_viewport :: proc(w: ^yg.Widget) -> ^yg.Widget {
	v := (^List_View)(view_data(w, &VIRT_LIST_VIEW))
	return v.viewport if v != nil else nil
}

@(private = "file")
fill_size :: proc() -> yg.Size {
	s := yg.size_fraction(1, 1)
	s.min_width, s.min_height = 1, 1
	return s
}

// Passes what is new in the model to the list.
@(private = "file")
list_sync :: proc(v: ^List_View) {
	m := yg.reader_get(v.model)
	w := v.viewport
	if m.change_count - v.applied > VIRT_LIST_KEPT_CHANGES {
		yg.virt_list_reset(w)
	} else {
		for i in v.applied ..< m.change_count {
			yg.virt_list_change(w, m.changes[i % VIRT_LIST_KEPT_CHANGES])
		}
	}
	v.applied = m.change_count
	if m.requests != v.applied_scroll {
		v.applied_scroll = m.requests
		yg.virt_list_scroll_to_index(w, m.scroll_index)
	}
	list := w.virt_list
	if list.provider.count(list.provider.data) != list.count {
		yg.widget_update(w, .Layout)
	}
}

// Updates the scrollbars and the model after a layout of the list.
@(private = "file")
list_report :: proc(v: ^List_View, metrics: yg.Virt_List_Metrics) {
	set :: proc(
		bar: ^Scrollbar_Model,
		content: f64,
		view: f32,
		offset: f64,
	) {
		most := max(0, i64(math.round(content - f64(view))))
		scrollbar_model_set(
			bar,
			0,
			most,
			i64(math.round(view)),
			bar.step_size,
			i64(math.round(offset)),
		)
	}
	set(v.main, metrics.total_size, metrics.viewport_size, metrics.offset)
	if v.cross != nil {
		set(
			v.cross,
			f64(metrics.max_cross_size),
			metrics.viewport_cross_size,
			f64(metrics.cross_offset),
		)
	}

	m := yg.reader_get(v.model)
	first := int(metrics.first_visible)
	count := int(metrics.visible_count)
	visible_changed := m.first_visible != first || m.visible_count != count
	if visible_changed ||
	   m.offset != metrics.offset ||
	   m.cross_offset != metrics.cross_offset {
		yg.model_edit(m)
		m.first_visible, m.visible_count = first, count
		m.offset = metrics.offset
		m.cross_offset = metrics.cross_offset
		yg.model_commit(m)
	}
	if visible_changed {
		emit(v.root, v.event, Scroll_Pos{i64(first)})
	}
}

@(private = "file")
list_require_system :: proc(
	ui: ^yg.Ui,
	loc := #caller_location,
) -> ^List_System {
	if s := yg.ui_find_system(ui, &VIRT_LIST_CONTROL_PROCS); s != nil {
		return (^List_System)(s.data)
	}
	s := new(List_System, ui.allocator, loc)
	s.allocator = ui.allocator
	s.procs = &VIRT_LIST_CONTROL_PROCS
	s.data = s
	s.phases = {.Capture}
	yg.event_set_register(ui, &s.events, "yoguilib.virt_list", loc)
	yg.ui_register_system(ui, s, loc)
	return s
}

@(private = "file", rodata)
VIRT_LIST_VIEW := yg.Widget_View_Procs {
	update = proc(data: rawptr, w: ^yg.Widget) {
		v := (^List_View)(data)
		if yg.reader_changed(&v.model) {
			list_sync(v)
		}
	},
	destroy = proc(data: rawptr) {
		v := (^List_View)(data)
		free(v, v.allocator)
	},
}

@(private = "file", rodata)
VIRT_LIST_CONTROL_PROCS := yg.Widget_System_Procs {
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
		e := &(^List_System)(sys.data).events
		if data.id != e.metrics &&
		   data.id != e.main_bar &&
		   data.id != e.cross_bar {
			return
		}
		v: ^List_View
		for w := yg.ui_widget(ctx.ui, data.widget);
		    w != nil && v == nil;
		    w = w.parent {
			v = (^List_View)(view_data(w, &VIRT_LIST_VIEW))
		}
		if v == nil {
			return
		}
		switch data.id {
		case e.metrics:
			value, has := yg.payload_get(data.payload, yg.Virt_List_Metrics)
			if has {
				list_report(v, value)
			}
		case e.main_bar:
			pos, _ := yg.payload_get(data.payload, Scroll_Pos)
			yg.virt_list_scroll_to(v.viewport, f64(pos.offset))
		case e.cross_bar:
			pos, _ := yg.payload_get(data.payload, Scroll_Pos)
			yg.virt_list_scroll_cross_to(v.viewport, f32(pos.offset))
		}
		return {true, true}
	},
	destroy = yg.system_free,
}
