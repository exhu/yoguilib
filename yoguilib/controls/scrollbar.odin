package controls

// A scrollbar is `[dec, track [thumb], inc]` in a row or column. The arrows
// step by `step_size`; a press on the free track pages or jumps; the thumb is
// dragged. A scrollbar without a range is disabled, or hidden with
// `auto_hide`.

import "base:runtime"
import "core:math"

import yg ".."
import "../render"

Scroll_Pos :: struct {
	offset: i64,
}

// Payload of a scrollbar's `drag_event`.
Drag_State :: struct {
	active: bool,
}

Scrollbar_Events :: struct {
	// Internal: the arrows, the track and the thumb.
	dec, inc:                          yg.Event_Id,
	track_down, track_drag, track_up:  yg.Event_Id,
	track_changed:                     yg.Event_Id,
	thumb_down, thumb_drag, thumb_up:  yg.Event_Id,
	// The user moved the position, unless `Scrollbar_Desc.event` is set.
	changed:                           yg.View_Event(Scroll_Pos),
}

// What a press on the free track does.
Track_Click :: enum u8 {
	// Moves by `visible_size` towards the pointer.
	Page,
	// Centers the thumb on the pointer and drags it.
	Jump,
}

Scrollbar_Model :: struct {
	using model:       yg.Model,
	// Inclusive.
	min, max:          i64,
	value:             i64,
	// Page step and thumb size, in value units; at least 1.
	visible_size:      i64,
	// Of the arrows; at least 1.
	step_size:         i64,
	// A drag sends the position only when the button is released.
	report_on_release: bool,
	track_click:       Track_Click,
}

// The values of a model which a scrollbar creates: 0 to 100.
scrollbar_model_init :: proc(m: ^Scrollbar_Model) {
	m.min, m.max, m.value = 0, 100, 0
	m.visible_size, m.step_size = 20, 5
}

// `max`, but at least `min`.
scrollbar_model_max :: proc(m: ^Scrollbar_Model) -> i64 {
	return max(m.min, m.max)
}

scrollbar_model_range :: proc(m: ^Scrollbar_Model) -> i64 {
	return scrollbar_model_max(m) - m.min
}

scrollbar_model_clamp :: proc(m: ^Scrollbar_Model, v: i64) -> i64 {
	return clamp(v, m.min, scrollbar_model_max(m))
}

// Sets everything, normalized; commits and returns true if it changed.
scrollbar_model_set :: proc(
	m: ^Scrollbar_Model,
	min_value, max_value, visible_size, step_size, value: i64,
) -> bool {
	top := max(min_value, max_value)
	visible := max(1, visible_size)
	step := max(1, step_size)
	v := clamp(value, min_value, top)
	if m.min == min_value &&
	   m.max == top &&
	   m.visible_size == visible &&
	   m.step_size == step &&
	   m.value == v {
		return false
	}
	yg.model_edit(m)
	m.min, m.max, m.value = min_value, top, v
	m.visible_size, m.step_size = visible, step
	yg.model_commit(m)
	return true
}

Scrollbar_Style :: struct {
	thickness:          f32,
	arrow_button_size:  f32,
	gap:                f32,
	track_padding:      f32,
	min_thumb_size:     f32,
	corner_radius:      f32,
	thumb_radius:       f32,
	// Shrunk to fit a thin bar.
	arrow_icon:         yg.Icon_Style,
	// The vertical part gives the icon sink room to move.
	arrow_padding:      yg.Insets,
	arrow_sink_px:      f32,
	arrow_border_width: f32,
	track_border_width: f32,
	thumb_border_width: f32,
	track_bg:           yg.Theme_Color,
	track_border:       yg.Theme_Color,
	arrow:              yg.Widget_Colors,
	thumb:              yg.Widget_Colors,
	thumb_drag:         yg.Widget_Colors,
	disabled:           yg.Widget_Colors,
	// Of the held arrows.
	arrow_repeat:       yg.Press_Repeat,
}

scrollbar_style_default :: proc() -> Scrollbar_Style {
	role :: yg.Color_Role
	return {
		thickness = 22,
		arrow_button_size = 22,
		gap = 2,
		track_padding = 2,
		min_thumb_size = 20,
		corner_radius = 4,
		thumb_radius = 3,
		arrow_padding = {1, 0, 1, 0},
		arrow_sink_px = 1,
		arrow_border_width = 1,
		track_border_width = 1,
		thumb_border_width = 1,
		track_bg = role.Surface_Sunken,
		track_border = role.Border_Muted,
		arrow = {role.Control_Bg, role.Control_Border, role.Text},
		thumb = {role.Thumb, role.Thumb_Border, role.Text},
		thumb_drag = {role.Thumb_Active, role.Thumb_Active_Border, role.Text},
		disabled = {
			role.Control_Disabled_Bg,
			role.Control_Disabled_Border,
			role.Text_Disabled,
		},
		arrow_repeat = {true, 400, 50},
	}
}

Scrollbar_Desc :: struct {
	using control: Control_Options,
	// The length is that of `rect` (else the content), the other side the
	// thickness.
	using sizing:  Size_Options,
	model:         ^Scrollbar_Model,
	direction:     yg.Flex_Direction,
	// 0 takes that of the style.
	thickness:     f32,
	style:         Maybe(Scrollbar_Style),
	// Sent with a `Scroll_Pos`; 0 is `Scrollbar_Events.changed`.
	event:         yg.Event_Id,
	// Sent with a `Drag_State` when a thumb drag starts and ends (release,
	// no range or widget release); 0 is none.
	drag_event:    yg.Event_Id,
	// Hidden while there is no range.
	auto_hide:     bool,
}

@(private = "file")
Scrollbar_View :: struct {
	allocator:         runtime.Allocator,
	root:              ^yg.Widget,
	dec, track:        ^yg.Widget,
	thumb, inc:        ^yg.Widget,
	model:             yg.Model_Reader(Scrollbar_Model),
	style:             Scrollbar_Style,
	row:               bool,
	event, drag_event: yg.Event_Id,
	auto_hide:         bool,
	// `dragging` as last sent.
	reported_dragging: bool,
	dragging:          bool,
	// Of the last `track_changed`.
	track_viewport:    render.Point,
	thumb_len:         f32,
	thumb_offset:      f32,
	drag_start_pos:    f32,
	drag_start_offset: f32,
	pending:           i64,
}

@(private = "file")
Scrollbar_System :: struct {
	using system: yg.Widget_System,
	events:       Scrollbar_Events,
}

scrollbar :: proc(
	ui: ^yg.Ui,
	parent: ^yg.Widget,
	desc: Scrollbar_Desc,
	loc := #caller_location,
) -> ^yg.Widget {
	events := scrollbar_require_system(ui, loc).events
	style := desc.style.? or_else scrollbar_style_default()
	row := desc.direction == .Row
	thickness := desc.thickness if desc.thickness > 0 else style.thickness

	main := fixed_or_auto(desc.rect.width if row else desc.rect.height)
	cross := fixed_or_auto(thickness)
	if thickness <= 0 {
		cross = fixed_or_auto(desc.rect.height if row else desc.rect.width)
	}
	default_size := yg.Size {
		width  = main if row else cross,
		height = cross if row else main,
	}
	size := size_resolve(desc.sizing, default_size)
	root := control_root(
		ui,
		parent,
		desc.control,
		desc.sizing,
		size,
		"scrollbar",
		loc,
	)
	yg.widget_add_flex(
		root,
		{direction = desc.direction, gap = style.gap},
		loc,
	)
	if tooltip := desc.tooltip.? or_else ""; tooltip != "" {
		yg.widget_add_tooltip(root, tooltip, loc = loc)
	}

	arrow := yg.button_style_default()
	arrow.normal = style.arrow
	arrow.disabled = style.disabled
	arrow.sink_px = style.arrow_sink_px
	arrow_w := style.arrow_button_size if row else thickness
	arrow_h := thickness if row else style.arrow_button_size
	arrow_desc := Button_Desc {
		name          = "dec",
		not_focusable = true,
		rect          = {0, 0, arrow_w, arrow_h},
		style         = arrow,
		shape         = Button_Shape {
			corner_radius = style.corner_radius,
			border_width = style.arrow_border_width,
			padding = style.arrow_padding,
		},
		icon_style    = style.arrow_icon,
		trigger       = .Press,
		repeat        = style.arrow_repeat,
		action        = events.dec,
		icon          = yg.Vector_Icon {
			fill = "M16 6L8 12L16 18Z" if row else "M6 16L12 8L18 16Z",
		},
	}
	dec := button(ui, root, arrow_desc, loc)

	length := desc.rect.width if row else desc.rect.height
	arrow_len := arrow_w if row else arrow_h
	est := max(1, length - 2 * (arrow_len + style.gap))
	fill: render.Relief_Fill = .Vertical if row else .Horizontal

	track := part(root, "track", loc)
	track.rect = {0, 0, est, thickness} if row else {0, 0, thickness, est}
	track_size := yg.size_fraction(1 if row else 0, 0 if row else 1)
	track_size.min_width, track_size.min_height = 1, 1
	track_size.padding = yg.insets_all(style.track_padding)
	yg.widget_add_size(track, track_size, loc)
	// lit across its length; the border stays square cornered
	add_face(
		track,
		style.track_bg,
		nil,
		0,
		style.corner_radius,
		yg.RELIEF_SUNKEN,
		fill,
		loc,
	)
	yg.widget_add_border(
		track,
		{color = style.track_border, width = style.track_border_width},
		loc,
	)
	yg.widget_add_scroll(
		track,
		{no_clamp = true, scroll_changed_event = events.track_changed},
		loc,
	)
	yg.widget_add_mouse_event(
		track,
		{
			mouse_down = events.track_down,
			mouse_drag = events.track_drag,
			mouse_up = events.track_up,
			cursor_capture = .Capture,
		},
		loc,
	)

	thumb := part(track, "thumb", loc)
	low := style.min_thumb_size
	across := max(1, thickness - 2)
	thumb.rect = {0, 0, low, across} if row else {0, 0, across, low}
	add_face(
		thumb,
		style.thumb.bg,
		nil,
		0,
		style.thumb_radius,
		yg.RELIEF_RAISED,
		fill,
		loc,
	)
	yg.widget_add_border(
		thumb,
		{color = style.thumb.border, width = style.thumb_border_width},
		loc,
	)
	yg.widget_add_mouse_event(
		thumb,
		{
			mouse_down = events.thumb_down,
			mouse_drag = events.thumb_drag,
			mouse_up = events.thumb_up,
			cursor_capture = .Capture,
		},
		loc,
	)
	thumb_size: yg.Size
	anchor := yg.Anchor{left = 0, top = 0}
	if row {
		thumb_size.width = {low, .Fixed}
		anchor.bottom = 0
	} else {
		thumb_size.height = {low, .Fixed}
		anchor.right = 0
	}
	yg.widget_add_size(thumb, thumb_size, loc)
	yg.widget_add_anchor(thumb, anchor, loc)

	arrow_desc.name = "inc"
	arrow_desc.action = events.inc
	arrow_desc.icon = yg.Vector_Icon {
		fill = "M8 6L16 12L8 18Z" if row else "M6 8L12 16L18 8Z",
	}
	inc := button(ui, root, arrow_desc, loc)

	model := desc.model
	if model == nil {
		model = yg.model_create_for_widget(
			&ui.models,
			root.handle,
			Scrollbar_Model,
			loc = loc,
		).model
		scrollbar_model_init(model)
	} else {
		yg.model_ensure_for_widget(
			&ui.models,
			root.handle,
			model,
			yg.model_destroy_none,
			loc = loc,
		)
	}
	v := new(Scrollbar_View, ui.allocator, loc)
	v^ = {
		allocator  = ui.allocator,
		root       = root,
		dec        = dec,
		track      = track,
		thumb      = thumb,
		inc        = inc,
		model      = yg.model_reader(model),
		style      = style,
		row        = row,
		event      = desc.event,
		drag_event = desc.drag_event,
		auto_hide  = desc.auto_hide,
	}
	yg.widget_add_view(root, &SCROLLBAR_VIEW, v, loc)
	yg.widget_view_watch(root, model.slot)
	yg.reader_changed(&v.model)
	scrollbar_sync(v)
	return root
}

// A scrollbar filling the main axis of a flex parent, as used by scrollable
// controls.
scrollbar_attached :: proc(
	ui: ^yg.Ui,
	parent: ^yg.Widget,
	desc: Scrollbar_Desc,
	loc := #caller_location,
) -> ^yg.Widget {
	d := desc
	if d.direction == .Row {
		d.width = yg.Dimension{1, .Fraction}
		d.min_width = max(1, d.min_width)
	} else {
		d.height = yg.Dimension{1, .Fraction}
		d.min_height = max(1, d.min_height)
	}
	return scrollbar(ui, parent, d, loc)
}

@(private = "file")
along :: proc(v: ^Scrollbar_View, p: render.Point) -> f32 {
	return p.x if v.row else p.y
}

@(private = "file")
track_length :: proc(v: ^Scrollbar_View) -> f32 {
	if n := along(v, v.track_viewport); n > 0 {
		return n
	}
	area := yg.widget_content_area(v.track)
	if n := area.width if v.row else area.height; n > 0 {
		return n
	}
	return max(0, v.track.rect.width if v.row else v.track.rect.height)
}

// The thumb length and how far it can move.
@(private = "file")
thumb_metrics :: proc(v: ^Scrollbar_View) -> (length, travel: f32) {
	m := yg.reader_get(v.model)
	track := track_length(v)
	if track <= 0 {
		return
	}
	length = track
	if range := scrollbar_model_range(m); range > 0 {
		visible := f64(max(1, m.visible_size))
		length = f32(f64(track) * visible / (f64(range) + visible))
		low := min(track, max(1, v.style.min_thumb_size))
		length = clamp(length, low, track)
	}
	travel = max(0, track - length)
	return
}

// Outside of a drag the thumb is at whole logic units, so that slow movement
// needs a layout only once per unit; the end stays exact, so that the thumb
// touches it. The exact offset is kept: a drag starts from it.
@(private = "file")
thumb_place :: proc(v: ^Scrollbar_View, length, travel, exact: f32) {
	v.thumb_len = length
	v.thumb_offset = exact
	offset := exact
	if !v.dragging {
		offset = travel if exact >= travel else min(math.round(exact), travel)
	}
	thumb := v.thumb
	area := yg.widget_content_area(v.track)
	rect := thumb.rect
	changed := false
	if v.row {
		changed |= yg.assign_if_changed(
			&thumb.size.width,
			yg.Dimension{length, .Fixed},
		)
		changed |= yg.assign_if_changed(&thumb.anchor.left, offset)
		rect.x, rect.y, rect.width = area.x + offset, area.y, length
		if area.height > 0 {
			rect.height = area.height
		}
	} else {
		changed |= yg.assign_if_changed(
			&thumb.size.height,
			yg.Dimension{length, .Fixed},
		)
		changed |= yg.assign_if_changed(&thumb.anchor.top, offset)
		rect.x, rect.y, rect.height = area.x, area.y + offset, length
		if area.width > 0 {
			rect.width = area.width
		}
	}
	changed |= yg.assign_if_changed(&thumb.rect, rect)
	if changed {
		yg.widget_update(thumb, .Layout)
	}
}

@(private = "file")
thumb_colors :: proc(v: ^Scrollbar_View) {
	thumb := v.thumb
	disabled := scrollbar_model_range(yg.reader_get(v.model)) == 0
	yg.widget_update_input_enabled(thumb, !disabled)
	colors := v.style.thumb
	relief: f32 = yg.RELIEF_RAISED
	if disabled {
		colors = v.style.disabled
		relief = yg.button_style_default().disabled_relief
	} else if v.dragging {
		colors = v.style.thumb_drag
	}
	changed := yg.assign_if_changed(&thumb.background.color, colors.bg)
	changed |= yg.assign_if_changed(&thumb.background.relief, relief)
	changed |= yg.assign_if_changed(&thumb.border.color, colors.border)
	if changed {
		yg.widget_update(thumb, .Visuals)
	}
}

// Shows the model in the thumb and arrows.
@(private = "file")
scrollbar_sync :: proc(v: ^Scrollbar_View) {
	m := yg.reader_get(v.model)
	range := scrollbar_model_range(m)
	value := scrollbar_model_clamp(m, m.value)
	length, travel := thumb_metrics(v)
	if range == 0 {
		v.dragging = false
	}
	offset: f32
	if v.dragging && m.report_on_release {
		offset = clamp(v.thumb_offset, 0, travel)
	} else if range > 0 && travel > 0 {
		norm := f64(value - m.min) / f64(range)
		offset = clamp(f32(f64(travel) * norm), 0, travel)
	}
	thumb_place(v, length, travel, offset)
	thumb_colors(v)
	yg.widget_update_input_enabled(v.dec, range > 0 && value > m.min)
	yg.widget_update_input_enabled(
		v.inc,
		range > 0 && value < scrollbar_model_max(m),
	)
	if v.auto_hide {
		yg.widget_update_visibility(v.root, range > 0)
	}
}

// Sends `drag_event` if a drag started or ended since the last one.
@(private = "file")
report_drag :: proc(v: ^Scrollbar_View) {
	if v.drag_event != 0 && v.dragging != v.reported_dragging {
		v.reported_dragging = v.dragging
		emit(v.root, v.drag_event, Drag_State{v.dragging})
	}
}

// Commits `value`, clamped; false if unchanged. Shows it at once.
@(private = "file")
apply_value :: proc(v: ^Scrollbar_View, value: i64) -> bool {
	m := yg.reader_get(v.model)
	clamped := scrollbar_model_clamp(m, value)
	if clamped == m.value {
		return false
	}
	yg.model_edit(m)
	m.value = clamped
	yg.model_commit(m)
	scrollbar_sync(v)
	return true
}

@(private = "file")
start_drag :: proc(
	v: ^Scrollbar_View,
	window_pos: render.Point,
	offset: f32,
) {
	m := yg.reader_get(v.model)
	v.dragging = true
	v.drag_start_pos = along(v, window_pos)
	v.drag_start_offset = offset
	v.pending = scrollbar_model_clamp(m, m.value)
	thumb_colors(v)
}

// True if the value changed and is to be sent.
@(private = "file")
drag_to :: proc(v: ^Scrollbar_View, window_pos: render.Point) -> bool {
	if !v.dragging {
		return false
	}
	m := yg.reader_get(v.model)
	length, travel := thumb_metrics(v)
	moved := along(v, window_pos) - v.drag_start_pos
	offset := clamp(v.drag_start_offset + moved, 0, travel)
	value := m.min
	if range := scrollbar_model_range(m); range > 0 && travel > 0 {
		units := math.round(f64(offset) / f64(travel) * f64(range))
		value = scrollbar_model_clamp(m, m.min + i64(units))
	}
	v.pending = value
	if m.report_on_release {
		thumb_place(v, length, travel, offset)
		return false
	}
	return apply_value(v, value)
}

@(private = "file")
end_drag :: proc(v: ^Scrollbar_View) -> (changed: bool) {
	if !v.dragging {
		return false
	}
	v.dragging = false
	if yg.reader_get(v.model).report_on_release {
		changed = apply_value(v, v.pending)
	}
	scrollbar_sync(v)
	return
}

@(private = "file")
track_press :: proc(
	v: ^Scrollbar_View,
	value: yg.Mouse_Event_Value,
) -> bool {
	m := yg.reader_get(v.model)
	if scrollbar_model_range(m) <= 0 {
		return false
	}
	area := yg.widget_content_area(v.track)
	click := along(v, value.local) - along(v, {area.x, area.y})
	start := v.thumb_offset
	end := start + v.thumb_len
	if m.track_click == .Jump {
		if v.dragging || (click >= start && click <= end) {
			return false
		}
		length, travel := thumb_metrics(v)
		target := clamp(click - length / 2, 0, travel)
		start_drag(v, value.window, target)
		// no movement yet: the value of `target`
		return drag_to(v, value.window)
	}
	page := max(1, m.visible_size)
	if click < start {
		return apply_value(v, m.value - page)
	}
	if click > end {
		return apply_value(v, m.value + page)
	}
	return false
}

// False if `id` is not an internal event.
@(private = "file")
scrollbar_handle :: proc(
	s: ^Scrollbar_System,
	v: ^Scrollbar_View,
	ev: yg.View_Data,
) -> bool {
	e := &s.events
	mouse, _ := yg.payload_get(ev.payload, yg.Mouse_Event_Value)
	changed := false
	switch ev.id {
	case e.dec, e.inc:
		m := yg.reader_get(v.model)
		step := max(1, m.step_size)
		changed = apply_value(
			v,
			m.value + (step if ev.id == e.inc else -step),
		)
	case e.track_down:
		changed = track_press(v, mouse)
		// a jump is part of the drag it starts
		report_drag(v)
	case e.thumb_down:
		if scrollbar_model_range(yg.reader_get(v.model)) > 0 {
			start_drag(v, mouse.window, v.thumb_offset)
		}
	case e.thumb_drag, e.track_drag:
		changed = drag_to(v, mouse.window)
	case e.thumb_up, e.track_up:
		changed = end_drag(v)
	case e.track_changed:
		value, ok := yg.payload_get(ev.payload, yg.Scroll_Value)
		if ok {
			v.track_viewport = value.viewport_size
			scrollbar_sync(v)
		}
	case:
		return false
	}
	if changed {
		id := v.event if v.event != 0 else e.changed.id
		emit(v.root, id, Scroll_Pos{yg.reader_get(v.model).value})
	}
	report_drag(v)
	return true
}

@(private = "file")
scrollbar_require_system :: proc(
	ui: ^yg.Ui,
	loc := #caller_location,
) -> ^Scrollbar_System {
	if s := yg.ui_find_system(ui, &SCROLLBAR_PROCS); s != nil {
		return (^Scrollbar_System)(s.data)
	}
	s := new(Scrollbar_System, ui.allocator, loc)
	s.allocator = ui.allocator
	s.procs = &SCROLLBAR_PROCS
	s.data = s
	s.phases = {.Capture}
	yg.event_set_register(ui, &s.events, "yoguilib.scrollbar", loc)
	yg.ui_register_system(ui, s, loc)
	return s
}

@(private = "file", rodata)
SCROLLBAR_VIEW := yg.Widget_View_Procs {
	update = proc(data: rawptr, w: ^yg.Widget) {
		v := (^Scrollbar_View)(data)
		if yg.reader_changed(&v.model) {
			scrollbar_sync(v)
			report_drag(v)
		}
	},
	destroy = proc(data: rawptr) {
		v := (^Scrollbar_View)(data)
		free(v, v.allocator)
	},
}

@(private = "file", rodata)
SCROLLBAR_PROCS := yg.Widget_System_Procs {
	// before the controllers, whatever their order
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
		root := yg.ui_widget(ctx.ui, data.view_widget)
		v := (^Scrollbar_View)(view_data(root, &SCROLLBAR_VIEW))
		if v != nil {
			s := (^Scrollbar_System)(sys.data)
			result.consumed = scrollbar_handle(s, v, data)
		}
		return
	},
	on_widget_released = proc(sys: ^yg.Widget_System, w: ^yg.Widget) {
		v := (^Scrollbar_View)(view_data(w, &SCROLLBAR_VIEW))
		if v != nil {
			v.dragging = false
			report_drag(v)
		}
	},
	destroy = yg.system_free,
}
