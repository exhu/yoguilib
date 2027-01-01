package controls

// A box of wrapping, selectable text with a vertical scrollbar:
// `[area [text view], scrollbar]`. The text view system scrolls it by keys
// and copies from it while the box is focused, or, if nothing else claims
// the key, the box pressed last.
//
// Every way to scroll sets the offset of the area; its layout report then
// updates the scrollbar and the model and sends the scrolled event.
//
// `scrollable_textbox_add_menu` adds the right click Copy and Select all
// menu; boxes without it link no menu code.

import "base:runtime"
import "core:math"
import "core:strings"

import yg ".."

Scroll_Request :: enum u8 {
	None,
	Top,
	Bottom,
	Offset,
}

Scrollable_Textbox_Model :: struct {
	using model:     yg.Model,
	// Borrowed until the next commit.
	text:            string,
	// Written by the box after layout.
	scroll_offset:   f32,
	content_height:  f32,
	viewport_height: f32,
	// The last request; `requests` counts them, so that each is applied
	// once and it is not cleared.
	request:         Scroll_Request,
	request_offset:  f32,
	requests:        u64,
}

// Asks the box to scroll; call it between `model_edit` and `model_commit`.
// `offset` is for `.Offset`.
scrollable_textbox_model_request :: proc(
	m: ^Scrollable_Textbox_Model,
	request: Scroll_Request,
	offset: f32 = 0,
) {
	m.request, m.request_offset = request, offset
	m.requests += 1
}

Scrollable_Textbox_Events :: struct {
	// Internal: the area, the scrollbar, the wheel and the context menu.
	area, bar, wheel:      yg.Event_Id,
	menu_press, menu_pick: yg.Event_Id,
	// The offset changed, unless `Scrollable_Textbox_Desc.event` is set.
	scrolled:              yg.View_Event(Scroll_Pos),
}

Scrollable_Textbox_Style :: struct {
	// Nil is `Color_Role.Selection_Bg`.
	selection_bg:        yg.Theme_Color,
	scrollbar_thickness: f32,
	scrollbar_gap:       f32,
	// Of the keys and the scrollbar arrows.
	line_step:           f32,
	wheel_step:          f32,
	corner_radius:       f32,
	border_width:        f32,
	font_size:           f32,
	viewport_padding:    yg.Insets,
	viewport_bg:         yg.Theme_Color,
	viewport_border:     yg.Theme_Color,
	text_color:          yg.Theme_Color,
	text_align:          yg.Text_Alignment,
	scrollbar:           Maybe(Scrollbar_Style),
}

scrollable_textbox_style_default :: proc() -> Scrollable_Textbox_Style {
	role :: yg.Color_Role
	return {
		scrollbar_thickness = 18,
		scrollbar_gap = 6,
		line_step = 24,
		wheel_step = 40,
		corner_radius = 6,
		border_width = 1,
		font_size = 13,
		viewport_padding = {10, 10, 10, 10},
		viewport_bg = role.Surface,
		viewport_border = role.Border,
		text_color = role.Text,
	}
}

Scrollable_Textbox_Desc :: struct {
	using control: Control_Options,
	// The default size is that of `rect`.
	using sizing:  Size_Options,
	// Nil creates one showing `text`.
	model:         ^Scrollable_Textbox_Model,
	// Cloned; only without a `model`.
	text:          string,
	style:         Maybe(Scrollable_Textbox_Style),
	// Sent with a `Scroll_Pos`; 0 is `Scrollable_Textbox_Events.scrolled`.
	event:         yg.Event_Id,
	no_keys:       bool,
	// Keeps the end in view while text is appended to a box showing it, and
	// shows the end of replaced text.
	follow_tail:   bool,
}

@(private = "file")
Textbox_View :: struct {
	allocator:   runtime.Allocator,
	root:        ^yg.Widget,
	area, text:  ^yg.Widget,
	model:       yg.Model_Reader(Scrollable_Textbox_Model),
	bar:         ^Scrollbar_Model,
	// Owned text of an own model.
	initial:     string,
	line_step:   f32,
	wheel_step:  f32,
	event:       yg.Event_Id,
	follow_tail: bool,
	// Scroll to the end once the sizes are known.
	to_bottom:   bool,
	// `requests` of the model which were applied.
	applied:     u64,
}

@(private = "file")
Textbox_System :: struct {
	using system: yg.Widget_System,
	events:       Scrollable_Textbox_Events,
}

scrollable_textbox :: proc(
	ui: ^yg.Ui,
	parent: ^yg.Widget,
	desc: Scrollable_Textbox_Desc,
	loc := #caller_location,
) -> ^yg.Widget {
	events := textbox_require_system(ui, loc).events
	style := desc.style.? or_else scrollable_textbox_style_default()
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
		"scrollable_textbox",
		loc,
	)
	thickness := max(4, style.scrollbar_thickness)
	gap := max(0, style.scrollbar_gap)
	yg.widget_add_flex(root, {direction = .Row, gap = gap}, loc)
	if tooltip := desc.tooltip.? or_else ""; tooltip != "" {
		yg.widget_add_tooltip(root, tooltip, loc = loc)
	}
	yg.widget_add_mouse_event(root, {mouse_wheel = events.wheel}, loc)
	if !desc.not_focusable {
		yg.widget_add_focus(root, loc = loc)
	}

	model := desc.model
	initial: string
	if model == nil {
		model = yg.model_create_for_widget(
			&ui.models,
			root.handle,
			Scrollable_Textbox_Model,
			loc = loc,
		).model
		initial = strings.clone(desc.text, ui.allocator, loc)
		model.text = initial
	} else {
		yg.model_ensure_for_widget(
			&ui.models,
			root.handle,
			model,
			yg.model_destroy_none,
			loc = loc,
		)
	}

	area := part(root, "area", loc)
	view_w := max(1, desc.rect.width - thickness - gap)
	area.rect = {0, 0, view_w, max(1, desc.rect.height)}
	area_size := yg.size_fraction(1, 1)
	area_size.min_width, area_size.min_height = 1, 1
	area_size.padding = style.viewport_padding
	yg.widget_add_size(area, area_size, loc)
	yg.widget_add_scroll(area, {scroll_changed_event = events.area}, loc)
	add_face(
		area,
		style.viewport_bg,
		style.viewport_border,
		style.border_width,
		style.corner_radius,
		yg.RELIEF_SUNKEN,
		loc = loc,
	)

	// the width follows the viewport, see the report of the area
	pad := style.viewport_padding
	wrap := max(1, view_w - pad.left - pad.right - style.border_width * 2)
	text := part(area, "text", loc)
	text.rect = {0, 0, wrap, 100}
	yg.widget_add_size(text, {width = {wrap, .Fixed}}, loc)
	yg.widget_add_text_view(
		text,
		{
			text = model.text,
			color = style.text_color,
			selection_bg = style.selection_bg,
			font_size = style.font_size,
			alignment = style.text_align,
			press_target = root.handle,
			box_keys = !desc.no_keys,
			line_step = style.line_step,
		},
		loc,
	)

	bar := yg.model_create_for_widget(
		&ui.models,
		root.handle,
		Scrollbar_Model,
		loc = loc,
	).model
	bar.visible_size = 1
	bar.step_size = i64(max(1, math.round(style.line_step)))
	scrollbar_attached(
		ui,
		root,
		{
			name = "scrollbar",
			direction = .Column,
			thickness = thickness,
			rect = {0, 0, thickness, max(1, desc.rect.height)},
			model = bar,
			style = style.scrollbar,
			event = events.bar,
		},
		loc,
	)

	v := new(Textbox_View, ui.allocator, loc)
	v^ = {
		allocator   = ui.allocator,
		root        = root,
		area        = area,
		text        = text,
		model       = yg.model_reader(model),
		bar         = bar,
		initial     = initial,
		line_step   = style.line_step,
		wheel_step  = max(1, style.wheel_step),
		event       = desc.event if desc.event != 0 else events.scrolled.id,
		follow_tail = desc.follow_tail,
	}
	yg.widget_add_view(root, &TEXTBOX_VIEW, v, loc)
	yg.widget_view_watch(root, model.slot)
	yg.reader_changed(&v.model)
	textbox_sync(v)
	return root
}

// The selected text of the box `w`, borrowed until the text changes.
scrollable_textbox_selected_text :: proc(w: ^yg.Widget) -> string {
	v := (^Textbox_View)(view_data(w, &TEXTBOX_VIEW))
	return yg.text_view_selected_text(v.text.text_view) if v != nil else ""
}

// True if the selection changed.
scrollable_textbox_select_all :: proc(w: ^yg.Widget) -> bool {
	v := (^Textbox_View)(view_data(w, &TEXTBOX_VIEW))
	if v == nil || !yg.text_view_select_all(v.text.text_view) {
		return false
	}
	yg.widget_update(v.text, .Visuals)
	return true
}

@(private = "file")
scroll_max :: proc(v: ^Textbox_View) -> f32 {
	sa := v.area.scroll
	return max(0, sa.content_size.y - sa.viewport_size.y)
}

// Clamped to the sizes of the last layout.
@(private = "file")
textbox_scroll_to :: proc(v: ^Textbox_View, y: f32) {
	sa := v.area.scroll
	to := clamp(y, 0, scroll_max(v))
	if to != sa.offset.y {
		sa.offset.y = to
		yg.widget_update(v.area, .Layout)
	}
}

// Shows the text, then applies a new scroll request, which so overrides
// `follow_tail`. Only reads the model. The layout clamps the offset; the
// report is asked for even if nothing it holds changes, so that a pending
// scroll to the end does not stay behind.
@(private = "file")
textbox_sync :: proc(v: ^Textbox_View) {
	m := yg.reader_get(v.model)
	sa := v.area.scroll
	old := v.text.text_view.text
	follow :=
		v.follow_tail &&
		(!strings.has_prefix(m.text, old) || sa.offset.y >= scroll_max(v) - 1)
	changed := yg.widget_set_view_text(v.text, m.text)
	if changed {
		v.to_bottom |= follow
		yg.widget_update(v.text, .Content)
	}
	if m.requests != v.applied {
		v.applied = m.requests
		v.to_bottom = false
		switch m.request {
		case .None:
		case .Top:
			sa.offset.y = 0
		case .Bottom:
			v.to_bottom = true
		case .Offset:
			sa.offset.y = max(0, m.request_offset)
		}
		changed = true
	}
	if changed {
		sa.is_sent = false
		yg.widget_update(v.area, .Layout)
	}
}

// The layout report of the area: fits the text to the viewport, resolves a
// pending scroll to the end, updates the scrollbar and the model.
@(private = "file")
textbox_report :: proc(v: ^Textbox_View, value: yg.Scroll_Value) {
	width := max(1, value.viewport_size.x)
	if value.viewport_size.x > 0 &&
	   yg.assign_if_changed(
		   &v.text.size.width,
		   yg.Dimension{width, .Fixed},
	   ) {
		v.text.rect.width = width
		yg.widget_update(v.text, .Layout)
	}
	offset := value.offset.y
	if v.to_bottom && (value.viewport_size.y > 0 || value.content_size.y > 0) {
		v.to_bottom = false
		offset = max(0, value.content_size.y - value.viewport_size.y)
		textbox_scroll_to(v, offset)
	}

	content, view := value.content_size.y, value.viewport_size.y
	most := max(0, i64(math.ceil(content - view)))
	scrollbar_model_set(
		v.bar,
		0,
		most,
		i64(math.round(view)),
		v.bar.step_size,
		i64(math.round(offset)),
	)

	m := yg.reader_get(v.model)
	moved := m.scroll_offset != offset
	if moved || m.content_height != content || m.viewport_height != view {
		yg.model_edit(m)
		m.scroll_offset = offset
		m.content_height = content
		m.viewport_height = view
		yg.model_commit(m)
	}
	if moved {
		emit(v.root, v.event, Scroll_Pos{i64(math.round(offset))})
	}
}

@(private = "file")
textbox_require_system :: proc(
	ui: ^yg.Ui,
	loc := #caller_location,
) -> ^Textbox_System {
	if s := yg.ui_find_system(ui, &TEXTBOX_PROCS); s != nil {
		return (^Textbox_System)(s.data)
	}
	s := new(Textbox_System, ui.allocator, loc)
	s.allocator = ui.allocator
	s.procs = &TEXTBOX_PROCS
	s.data = s
	s.phases = {.Capture}
	yg.event_set_register(
		ui,
		&s.events,
		"yoguilib.scrollable_textbox",
		loc,
	)
	yg.ui_register_system(ui, s, loc)
	return s
}

@(private = "file", rodata)
TEXTBOX_VIEW := yg.Widget_View_Procs {
	update = proc(data: rawptr, w: ^yg.Widget) {
		v := (^Textbox_View)(data)
		if yg.reader_changed(&v.model) {
			textbox_sync(v)
		}
	},
	destroy = proc(data: rawptr) {
		v := (^Textbox_View)(data)
		delete(v.initial, v.allocator)
		free(v, v.allocator)
	},
}

@(private = "file", rodata)
TEXTBOX_PROCS := yg.Widget_System_Procs {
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
		e := &(^Textbox_System)(sys.data).events
		if data.id != e.area && data.id != e.bar && data.id != e.wheel {
			return
		}
		// the area and the scrollbar are children of the box
		root := yg.ui_widget(ctx.ui, data.widget)
		if data.id != e.wheel && root != nil {
			root = root.parent
		}
		v := (^Textbox_View)(view_data(root, &TEXTBOX_VIEW))
		if v == nil {
			return
		}
		switch data.id {
		case e.area:
			if value, has := yg.payload_get(data.payload, yg.Scroll_Value);
			   has {
				textbox_report(v, value)
			}
		case e.bar:
			pos, _ := yg.payload_get(data.payload, Scroll_Pos)
			v.to_bottom = false
			textbox_scroll_to(v, f32(pos.offset))
		case e.wheel:
			mouse, _ := yg.payload_get(data.payload, yg.Mouse_Event_Value)
			if mouse.rel.y == 0 {
				return
			}
			v.to_bottom = false
			textbox_scroll_to(
				v,
				v.area.scroll.offset.y - mouse.rel.y * v.wheel_step,
			)
		}
		return {true, true}
	},
	destroy = yg.system_free,
}

@(private = "file")
Textbox_Menu_System :: struct {
	using system: yg.Widget_System,
	events:       Scrollable_Textbox_Events,
}

// Adds the right click Copy and Select all menu to the box `w`. Needs the
// popup menu layer.
scrollable_textbox_add_menu :: proc(w: ^yg.Widget, loc := #caller_location) {
	assert(
		view_data(w, &TEXTBOX_VIEW) != nil,
		"not a scrollable textbox",
		loc,
	)
	s := textbox_menu_require_system(w.ui, loc)
	w.mouse_event.mouse_down = s.events.menu_press
}

@(private = "file")
textbox_menu_require_system :: proc(
	ui: ^yg.Ui,
	loc := #caller_location,
) -> ^Textbox_Menu_System {
	if s := yg.ui_find_system(ui, &TEXTBOX_MENU_PROCS); s != nil {
		return (^Textbox_Menu_System)(s.data)
	}
	s := new(Textbox_Menu_System, ui.allocator, loc)
	s.allocator = ui.allocator
	s.procs = &TEXTBOX_MENU_PROCS
	s.data = s
	s.phases = {.Capture}
	yg.event_set_register(
		ui,
		&s.events,
		"yoguilib.scrollable_textbox",
		loc,
	)
	yg.ui_register_system(ui, s, loc)
	return s
}

@(private = "file", rodata)
TEXTBOX_MENU_PROCS := yg.Widget_System_Procs {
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
		s := (^Textbox_Menu_System)(sys.data)
		press := data.id == s.events.menu_press
		if !press && data.id != s.events.menu_pick {
			return
		}
		result.consumed = true
		w := yg.ui_widget(ctx.ui, data.widget)
		if view_data(w, &TEXTBOX_VIEW) == nil || !yg.widget_is_enabled(w) {
			return
		}
		selected := scrollable_textbox_selected_text(w)
		if press {
			mouse, _ := yg.payload_get(data.payload, yg.Mouse_Event_Value)
			if mouse.button != 3 {
				return
			}
			items := [?]Menu_Item {
				{
					label = "Copy",
					shortcut = "Ctrl+C",
					disabled = selected == "",
				},
				{label = "Select all", shortcut = "Ctrl+A"},
			}
			popup_menu_open(
				ctx.ui,
				mouse.window,
				{
					name = "textbox_menu",
					items = items[:],
					owner = w,
					action = s.events.menu_pick,
					no_closed_event = true,
				},
			)
			return
		}
		pick, _ := yg.payload_get(data.payload, Menu_Action)
		if pick.index == 1 {
			result.request_pipeline_pass = scrollable_textbox_select_all(w)
		} else if selected != "" {
			// without a selection the clipboard is kept
			yg.ui_set_clipboard(ctx.ui, selected)
		}
		return
	},
	destroy = yg.system_free,
}
