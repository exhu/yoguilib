package controls

// A push button showing the selected item, which opens a popup menu below
// it. It has a chevron in its right padding. Needs the popup menu layer.

import "base:runtime"

import yg ".."

Combobox_Model :: struct {
	using model: yg.Model,
	// Borrowed, as are the strings.
	items:       []string,
	// Ignored if out of range.
	selected:    int,
}

// Payload of the changed event.
Combobox_Selection :: struct {
	index: int,
}

Combobox_Events :: struct {
	// Internal: the button and its menu.
	press, menu_pick: yg.Event_Id,
	// The user selected another item, unless `Combobox_Desc.event` is set.
	changed:          yg.View_Event(Combobox_Selection),
}

Combobox_Style :: struct {
	// Zero is `yg.button_style_default`.
	button:       yg.Button_Style,
	menu:         Popup_Menu_Style,
	// Side of the square of the chevron.
	arrow_size:   f32,
	arrow_stroke: f32,
	// Between caption and chevron.
	arrow_gap:    f32,
}

combobox_style_default :: proc() -> Combobox_Style {
	return {
		button = yg.button_style_default(),
		menu = popup_menu_style_default(),
		arrow_size = 9,
		arrow_stroke = 1.5,
		arrow_gap = 8,
	}
}

Combobox_Desc :: struct {
	using control: Control_Options,
	// The default size is that of `rect`; an auto width fits the widest
	// item, with the width of `rect` as the minimum unless one is set.
	using sizing:  Size_Options,
	model:         ^Combobox_Model,
	style:         Maybe(Combobox_Style),
	// Sent with a `Combobox_Selection`; 0 is `Combobox_Events.changed`.
	event:         yg.Event_Id,
}

@(private = "file")
Combobox_View :: struct {
	allocator: runtime.Allocator,
	root:      ^yg.Widget,
	model:     yg.Model_Reader(Combobox_Model),
	menu:      Popup_Menu_Style,
	event:     yg.Event_Id,
}

@(private = "file")
Combobox_System :: struct {
	using system: yg.Widget_System,
	events:       Combobox_Events,
}

combobox :: proc(
	ui: ^yg.Ui,
	parent: ^yg.Widget,
	desc: Combobox_Desc,
	loc := #caller_location,
) -> ^yg.Widget {
	events := combobox_require_system(ui, loc).events
	style := desc.style.? or_else combobox_style_default()
	if style.button == {} {
		style.button = yg.button_style_default()
	}

	sizing := desc.sizing
	width, has_width := sizing.width.?
	if sizing.size == nil &&
	   sizing.min_width == 0 &&
	   has_width &&
	   width.mode == .Auto {
		sizing.min_width = sizing.rect.width
	}
	control := desc.control
	if control.name == "" {
		control.name = "combobox"
	}
	root := button(
		ui,
		parent,
		{
			control = control,
			sizing = sizing,
			style = style.button,
			action = events.press,
		},
		loc,
	)
	root.press_action.yields_enter = true

	model := desc.model
	if model == nil {
		model = yg.model_create_for_widget(
			&ui.models,
			root.handle,
			Combobox_Model,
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
	add_chevron(root, style, loc)

	v := new(Combobox_View, ui.allocator, loc)
	v^ = {
		allocator = ui.allocator,
		root      = root,
		model     = yg.model_reader(model),
		menu      = style.menu,
		event     = desc.event if desc.event != 0 else events.changed.id,
	}
	v.menu.cursor_offset = {}
	yg.widget_add_view(root, &COMBOBOX_VIEW, v, loc)
	yg.widget_view_watch(root, model.slot)
	yg.reader_changed(&v.model)
	combobox_sync(v)
	return root
}

// Closes the menu of the combobox `w`, if it is open.
combobox_close_menu :: proc(w: ^yg.Widget) {
	if w != nil && popup_menu_owner(w.ui) == w {
		popup_menu_close(w.ui)
	}
}

// Its own `State_Look` with the button style shows the disabled color and
// sinks it with the caption: its vertical padding, which it takes out of the
// padding of `root`, is the room of the sink.
@(private = "file")
add_chevron :: proc(
	root: ^yg.Widget,
	style: Combobox_Style,
	loc: runtime.Source_Code_Location,
) {
	side := style.arrow_size
	extent := style.arrow_gap + side
	sink := max(0, min(style.button.sink_px, root.size.padding.bottom))
	root.size.padding.right += extent

	chevron := part(root, "arrow", loc)
	yg.widget_add_size(
		chevron,
		{width = {side, .Fixed}, padding = {sink, 0, sink, 0}},
		loc,
	)
	yg.widget_add_anchor(
		chevron,
		{right = -extent, top = -sink, bottom = -sink},
		loc,
	)
	yg.widget_add_text(chevron, {color = style.button.normal.text}, loc)
	yg.widget_add_icon(
		chevron,
		{stroke = "M0.75 3L4.5 6L8.25 3", view_box = 9},
		{side, style.arrow_stroke},
		loc,
	)
	yg.widget_add_state_look(chevron, style.button, loc = loc)
}

@(private = "file")
combobox_caption :: proc(m: ^Combobox_Model) -> string {
	if m.selected < 0 || m.selected >= len(m.items) {
		return ""
	}
	return m.items[m.selected]
}

@(private = "file")
combobox_sync :: proc(v: ^Combobox_View) {
	m := yg.reader_get(v.model)
	changed := yg.widget_set_size_captions(v.root, m.items)
	changed |= yg.widget_set_caption(v.root, combobox_caption(m))
	if changed {
		yg.widget_update(v.root, .Content)
	}
}

// In the temporary allocator.
@(private = "file")
combobox_items :: proc(m: ^Combobox_Model) -> []Menu_Item {
	items := make([]Menu_Item, len(m.items), context.temp_allocator)
	for label, i in m.items {
		items[i].label = label
	}
	return items
}

@(private = "file")
combobox_handle :: proc(
	s: ^Combobox_System,
	v: ^Combobox_View,
	data: yg.View_Data,
) -> bool {
	root := v.root
	m := yg.reader_get(v.model)
	switch data.id {
	case s.events.press:
		if !yg.widget_is_enabled(root) || len(m.items) == 0 {
			return true
		}
		r := yg.widget_window_rect(root)
		panel := popup_menu_open(
			root.ui,
			{r.x, r.y + r.height},
			{
				name = "combobox_menu",
				items = combobox_items(m),
				style = v.menu,
				owner = root,
				action = s.events.menu_pick,
				no_closed_event = true,
				// at least as wide as the button
				min_width = r.width,
			},
		)
		popup_menu_set_highlighted(panel, m.selected)
	case s.events.menu_pick:
		pick, ok := yg.payload_get(data.payload, Menu_Action)
		if !ok ||
		   !yg.widget_is_enabled(root) ||
		   pick.index < 0 ||
		   pick.index >= len(m.items) ||
		   pick.index == m.selected {
			return true
		}
		yg.model_edit(m)
		m.selected = pick.index
		yg.model_commit(m)
		combobox_sync(v)
		emit(root, v.event, Combobox_Selection{pick.index})
	case:
		return false
	}
	return true
}

@(private = "file")
combobox_require_system :: proc(
	ui: ^yg.Ui,
	loc := #caller_location,
) -> ^Combobox_System {
	if s := yg.ui_find_system(ui, &COMBOBOX_PROCS); s != nil {
		return (^Combobox_System)(s.data)
	}
	s := new(Combobox_System, ui.allocator, loc)
	s.allocator = ui.allocator
	s.procs = &COMBOBOX_PROCS
	s.data = s
	s.phases = {.Capture}
	yg.event_set_register(ui, &s.events, "yoguilib.combobox", loc)
	yg.ui_register_system(ui, s, loc)
	return s
}

@(private = "file", rodata)
COMBOBOX_VIEW := yg.Widget_View_Procs {
	update = proc(data: rawptr, w: ^yg.Widget) {
		v := (^Combobox_View)(data)
		if !yg.reader_changed(&v.model) {
			return
		}
		combobox_sync(v)
		if popup_menu_owner(w.ui) == w {
			items := combobox_items(yg.reader_get(v.model))
			popup_menu_set_items(popup_menu_current(w.ui), items)
		}
	},
	destroy = proc(data: rawptr) {
		v := (^Combobox_View)(data)
		free(v, v.allocator)
	},
}

@(private = "file", rodata)
COMBOBOX_PROCS := yg.Widget_System_Procs {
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
		root := yg.ui_widget(ctx.ui, data.widget)
		v := (^Combobox_View)(view_data(root, &COMBOBOX_VIEW))
		if v != nil {
			s := (^Combobox_System)(sys.data)
			result.consumed = combobox_handle(s, v, data)
		}
		return
	},
	destroy = yg.system_free,
}
