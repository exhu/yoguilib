package controls

// A popup menu on the popup menu layer (see `ui_layers`), at most one per
// `Ui`. `popup_menu_open` clones the items and builds the panel, which is
// released when the menu closes.
//
// While it is open every key, text, wheel and pinch event goes to the menu:
// Up, Down, Home, End and the first letter of a label move the highlight,
// Enter activates, Esc closes. A press outside the panel closes it and is
// swallowed by the layer. It never takes the focus, so that a text edit keeps
// its session.

import "base:runtime"
import "core:strings"
import "core:unicode"
import "core:unicode/utf8"
import sdl "vendor:sdl3"

import yg ".."
import "../commands"
import "../render"

Menu_Item :: struct {
	label:     string,
	// Hint in the right column.
	shortcut:  string,
	disabled:  bool,
	// A line; the other fields are ignored.
	separator: bool,
	checkable: bool,
	checked:   bool,
	// Not 0: label, shortcut and states are those of the command when the
	// menu opens, and activating fires it instead of the action event.
	command:   yg.Event_Id,
}

// Payload of the action event.
Menu_Action :: struct {
	index: int,
}

Popup_Menu_Events :: struct {
	// Internal: the rows.
	item_enter, item_leave: yg.Event_Id,
	item_down, item_up:     yg.Event_Id,
	// An item was activated, unless `Popup_Menu_Desc.action` is set.
	action:                 yg.View_Event(Menu_Action),
	// The menu closed, unless `Popup_Menu_Desc.closed` is set.
	closed:                 yg.Event_Id,
}

Popup_Menu_Style :: struct {
	bg:                  yg.Theme_Color,
	border:              yg.Theme_Color,
	text:                yg.Theme_Color,
	disabled_text:       yg.Theme_Color,
	shortcut_text:       yg.Theme_Color,
	highlight_bg:        yg.Theme_Color,
	highlight_text:      yg.Theme_Color,
	separator:           yg.Theme_Color,
	font_size:           f32,
	row_height:          f32,
	panel_padding:       yg.Insets,
	row_padding:         yg.Insets,
	// Smallest distance between label and shortcut.
	shortcut_gap:        f32,
	check_column_width:  f32,
	// Between the check column and the label.
	check_gap:           f32,
	separator_height:    f32,
	separator_thickness: f32,
	min_width:           f32,
	corner_radius:       f32,
	highlight_radius:    f32,
	border_width:        f32,
	// Smallest distance of the panel from the window edges.
	edge_margin:         f32,
	// Of the panel from the point it opens at.
	cursor_offset:       render.Point,
	shadow:              yg.Box_Shadow,
}

popup_menu_style_default :: proc() -> Popup_Menu_Style {
	role :: yg.Color_Role
	return {
		bg = role.Surface_Raised,
		border = role.Border,
		text = role.Text,
		disabled_text = role.Text_Disabled,
		shortcut_text = role.Text_Muted,
		highlight_bg = role.Accent,
		highlight_text = role.On_Accent,
		separator = role.Border_Muted,
		font_size = 13,
		row_height = 26,
		panel_padding = {4, 4, 4, 4},
		row_padding = {0, 10, 0, 10},
		shortcut_gap = 24,
		check_column_width = 14,
		check_gap = 6,
		separator_height = 9,
		separator_thickness = 1,
		min_width = 160,
		corner_radius = 6,
		highlight_radius = 4,
		border_width = 1,
		edge_margin = 4,
		cursor_offset = {1, 1},
		shadow = {{3, 4}, 8, role.Shadow},
	}
}

Popup_Menu_Desc :: struct {
	// Of the panel; borrowed. Empty is "popup_menu".
	name:            string,
	// Cloned.
	items:           []Menu_Item,
	style:           Maybe(Popup_Menu_Style),
	// The widget the menu is for, nil for none: the events have it as their
	// widget and view widget, and its release closes the menu.
	owner:           ^yg.Widget,
	// Sent with a `Menu_Action`; 0 is `Popup_Menu_Events.action`.
	action:          yg.Event_Id,
	// 0 is `Popup_Menu_Events.closed`.
	closed:          yg.Event_Id,
	no_closed_event: bool,
	// Wins over a smaller `Popup_Menu_Style.min_width`.
	min_width:       f32,
}

@(private = "file")
Menu_View :: struct {
	allocator:    runtime.Allocator,
	panel:        ^yg.Widget,
	// Owned, as are their strings.
	items:        []Menu_Item,
	style:        Popup_Menu_Style,
	// The window position the menu was opened at.
	pos:          render.Point,
	owner:        yg.Widget_Handle,
	// 0 for `closed` is none.
	action:       yg.Event_Id,
	closed:       yg.Event_Id,
	// Item indices, -1 for none.
	highlighted:  int,
	hovered:      int,
	// A button went down on a row, so that its release activates.
	press_inside: bool,
}

@(private = "file")
Menu_System :: struct {
	using system: yg.Widget_System,
	events:       Popup_Menu_Events,
	// The panel of the open menu, and its owner.
	open, owner:  yg.Widget_Handle,
}

// The events, registered on the first call.
popup_menu_events :: proc(ui: ^yg.Ui) -> Popup_Menu_Events {
	return menu_require_system(ui).events
}

// Opens a menu at the window position `pos`, closing an open one. Returns its
// panel, which is valid while the menu is open.
popup_menu_open :: proc(
	ui: ^yg.Ui,
	pos: render.Point,
	desc: Popup_Menu_Desc,
	loc := #caller_location,
) -> ^yg.Widget {
	layer := yg.ui_layer(ui, .Popup_Menu)
	assert(layer != nil, "build the popup menu layer before menus", loc)
	s := menu_require_system(ui, loc)
	menu_close(s, true)
	style := desc.style.? or_else popup_menu_style_default()

	panel := part(layer, desc.name if desc.name != "" else "popup_menu", loc)
	panel.handle_input = true
	yg.widget_add_size(
		panel,
		{
			min_width = max(style.min_width, desc.min_width),
			padding = style.panel_padding,
		},
		loc,
	)
	yg.widget_add_flex(panel, {direction = .Column}, loc)
	add_face(
		panel,
		style.bg,
		style.border,
		style.border_width,
		style.corner_radius,
		yg.RELIEF_RAISED,
		.None,
		loc,
	)
	panel.background.shadow = style.shadow

	v := new(Menu_View, ui.allocator, loc)
	v^ = {
		allocator   = ui.allocator,
		panel       = panel,
		style       = style,
		pos         = pos,
		action      = desc.action,
		closed      = desc.closed,
		highlighted = -1,
		hovered     = -1,
	}
	if v.action == 0 {
		v.action = s.events.action.id
	}
	if desc.no_closed_event {
		v.closed = 0
	} else if v.closed == 0 {
		v.closed = s.events.closed
	}
	if desc.owner != nil {
		v.owner = desc.owner.handle
	}
	yg.widget_add_view(panel, &MENU_VIEW, v, loc)
	menu_set_items(s, v, desc.items, loc)

	// a first guess: the layout system flips and clamps the measured panel
	origin := yg.widget_window_rect(layer)
	at := pos - {origin.x, origin.y} + style.cursor_offset
	panel.rect.x, panel.rect.y = max(0, at.x), max(0, at.y)
	s.open, s.owner = panel.handle, v.owner
	yg.widget_switcher_select(layer, panel)
	yg.widget_update(layer, .Layout)
	return panel
}

// Closes the open menu, if any, and sends its closed event.
popup_menu_close :: proc(ui: ^yg.Ui) {
	if s := yg.ui_find_system(ui, &MENU_PROCS); s != nil {
		menu_close((^Menu_System)(s.data), true)
	}
}

// The panel of the open menu, or nil.
popup_menu_current :: proc(ui: ^yg.Ui) -> ^yg.Widget {
	s := yg.ui_find_system(ui, &MENU_PROCS)
	if s == nil {
		return nil
	}
	return yg.ui_widget(ui, (^Menu_System)(s.data).open)
}

// The owner of the open menu, or nil.
popup_menu_owner :: proc(ui: ^yg.Ui) -> ^yg.Widget {
	s := yg.ui_find_system(ui, &MENU_PROCS)
	if s == nil || popup_menu_current(ui) == nil {
		return nil
	}
	return yg.ui_widget(ui, (^Menu_System)(s.data).owner)
}

// The items of an open menu; do not change them.
popup_menu_items :: proc(panel: ^yg.Widget) -> []Menu_Item {
	v := (^Menu_View)(view_data(panel, &MENU_VIEW))
	return v.items if v != nil else nil
}

// Replaces the items of an open menu with a copy of `items`.
popup_menu_set_items :: proc(
	panel: ^yg.Widget,
	items: []Menu_Item,
	loc := #caller_location,
) {
	v := (^Menu_View)(view_data(panel, &MENU_VIEW))
	if v != nil {
		menu_set_items(menu_require_system(panel.ui), v, items, loc)
	}
}

// The highlighted item, -1 for none.
popup_menu_highlighted :: proc(panel: ^yg.Widget) -> int {
	v := (^Menu_View)(view_data(panel, &MENU_VIEW))
	return v.highlighted if v != nil else -1
}

// Highlights item `index`; one which cannot be activated clears it.
popup_menu_set_highlighted :: proc(panel: ^yg.Widget, index: int) {
	if v := (^Menu_View)(view_data(panel, &MENU_VIEW)); v != nil {
		menu_highlight(v, index)
	}
}

// The top left corner, in layer coordinates, of a panel of `size` opened at
// `at`: offset by the cursor offset, flipped left or up of `at` if it would
// overflow and the flipped side fits, then clamped into `layer`.
popup_menu_place :: proc(
	at, size, layer: render.Point,
	style: Popup_Menu_Style,
) -> (
	pos: render.Point,
) {
	margin := style.edge_margin
	for i in 0 ..< 2 {
		offset := style.cursor_offset[i]
		p := at[i] + offset
		flipped := at[i] - offset - size[i]
		if p + size[i] > layer[i] - margin && flipped >= margin {
			p = flipped
		}
		pos[i] = clamp(p, margin, max(margin, layer[i] - margin - size[i]))
	}
	return
}

@(private = "file")
items_destroy :: proc(v: ^Menu_View) {
	for item in v.items {
		delete(item.label, v.allocator)
		delete(item.shortcut, v.allocator)
	}
	delete(v.items, v.allocator)
	v.items = nil
}

@(private = "file")
can_activate :: proc(v: ^Menu_View, i: int) -> bool {
	return(
		i >= 0 &&
		i < len(v.items) &&
		!v.items[i].disabled &&
		!v.items[i].separator \
	)
}

// The row of item `i`; released rows of replaced items are skipped.
@(private = "file")
row_at :: proc(v: ^Menu_View, i: int) -> ^yg.Widget {
	n := 0
	for child in v.panel.children {
		if child.releasing {
			continue
		}
		if n == i {
			return child
		}
		n += 1
	}
	return nil
}

@(private = "file")
row_index :: proc(v: ^Menu_View, row: ^yg.Widget) -> int {
	n := 0
	for child in v.panel.children {
		if child.releasing {
			continue
		}
		if child == row {
			return n
		}
		n += 1
	}
	return -1
}

@(private = "file")
menu_set_items :: proc(
	s: ^Menu_System,
	v: ^Menu_View,
	items: []Menu_Item,
	loc: runtime.Source_Code_Location,
) {
	ui := s.ui
	#reverse for row in v.panel.children {
		yg.ui_release_widget(ui, row)
	}
	items_destroy(v)
	v.items = make([]Menu_Item, len(items), v.allocator, loc)
	column := false
	for source, i in items {
		item := source
		if item.command != 0 && !item.separator {
			r := commands.registry_of(ui, loc)
			id := item.command
			item.label = commands.label(r, id, loc)
			item.shortcut = commands.shortcut_text(
				r,
				id,
				context.temp_allocator,
			)
			item.disabled = !commands.get_enabled(r, id, loc)
			item.checked = commands.get_checked(r, id, loc)
			// `checked` is only ever set for checkable commands
			item.checkable = commands.is_checkable(r, id, loc)
		}
		item.label = strings.clone(item.label, v.allocator, loc)
		item.shortcut = strings.clone(item.shortcut, v.allocator, loc)
		v.items[i] = item
		column |= item.checkable && !item.separator
	}
	v.highlighted, v.hovered = -1, -1
	v.press_inside = false
	for _, i in v.items {
		menu_add_row(s, v, i, column, loc)
	}
	yg.widget_update(v.panel, .Layout)
}

@(private = "file")
menu_add_row :: proc(
	s: ^Menu_System,
	v: ^Menu_View,
	i: int,
	column: bool,
	loc: runtime.Source_Code_Location,
) {
	item := v.items[i]
	style := &v.style
	row := part(v.panel, "row", loc)
	if item.separator {
		height := yg.Dimension{style.separator_height, .Fixed}
		yg.widget_add_size(
			row,
			{height = height, padding = style.row_padding},
			loc,
		)
		yg.widget_add_flex(
			row,
			{direction = .Row, align = .Center},
			loc,
		)
		line := part(row, "sep", loc)
		yg.widget_add_size(
			line,
			yg.Size {
				width = {1, .Fraction},
				height = {style.separator_thickness, .Fixed},
			},
			loc,
		)
		yg.widget_add_background(
			line,
			{color = style.separator, style = .Rect},
			loc,
		)
		return
	}
	yg.widget_add_size(
		row,
		{
			height = {style.row_height, .Fixed},
			padding = style.row_padding,
		},
		loc,
	)
	yg.widget_add_flex(
		row,
		{
			direction = .Row,
			gap = style.shortcut_gap,
			justify = .Space_Between,
			align = .Center,
		},
		loc,
	)
	yg.widget_add_background(
		row,
		{style = .Round, corner_radius = style.highlight_radius},
		loc,
	)
	yg.widget_add_mouse_event(
		row,
		{
			mouse_enter = s.events.item_enter,
			mouse_leave = s.events.item_leave,
			mouse_down = s.events.item_down,
			mouse_up = s.events.item_up,
		},
		loc,
	)
	color := style.disabled_text if item.disabled else style.text
	hint_color := style.disabled_text if item.disabled else style.shortcut_text
	label := part(row, "label", loc)
	size: yg.Size
	// the column is left padding, so that the auto size includes it
	if column {
		size.padding.left = style.check_column_width + style.check_gap
		size.min_height = style.check_column_width
	}
	yg.widget_add_size(label, size, loc)
	yg.widget_add_text(
		label,
		{
			caption = item.label,
			color = color,
			font_size = style.font_size,
			no_ellipsis = true,
		},
		loc,
	)
	if column && item.checkable && item.checked {
		menu_add_check(v, label, color, loc)
	}
	if item.shortcut != "" {
		hint := part(row, "shortcut", loc)
		yg.widget_add_size(hint, {}, loc)
		yg.widget_add_text(
			hint,
			{
				caption = item.shortcut,
				color = hint_color,
				font_size = style.font_size,
				no_ellipsis = true,
			},
			loc,
		)
	}
}

// The mark in the left padding of `label`, as tall as it, so that it is
// centered.
@(private = "file")
menu_add_check :: proc(
	v: ^Menu_View,
	label: ^yg.Widget,
	color: yg.Theme_Color,
	loc: runtime.Source_Code_Location,
) {
	side := v.style.check_column_width
	check := part(label, "check", loc)
	yg.widget_add_size(check, {width = {side, .Fixed}}, loc)
	yg.widget_add_anchor(
		check,
		{left = -(side + v.style.check_gap), top = 0, bottom = 0},
		loc,
	)
	yg.widget_add_text(check, {color = color}, loc)
	yg.widget_add_icon(
		check,
		{stroke = "M3.1 7.3L6 10.4L11.1 3.9", view_box = 14},
		{side, side * 0.13},
		loc,
	)
}

// The highlight and text colors of the row of item `i`.
@(private = "file")
menu_paint_row :: proc(v: ^Menu_View, i: int) {
	row := row_at(v, i)
	if row == nil || row.background == nil {
		return
	}
	style := &v.style
	item := v.items[i]
	lit := i == v.highlighted
	changed := yg.assign_if_changed(
		&row.background.color,
		style.highlight_bg if lit else nil,
	)
	color := style.highlight_text if lit else style.text
	hint := style.highlight_text if lit else style.shortcut_text
	if item.disabled {
		color, hint = style.disabled_text, style.disabled_text
	}
	for child, n in row.children {
		c := color if n == 0 else hint
		changed |= yg.assign_if_changed(&child.text.color, c)
		for mark in child.children {
			changed |= yg.assign_if_changed(&mark.text.color, c)
		}
	}
	if changed {
		yg.widget_update(row, .Visuals)
		for child in row.children {
			yg.widget_update(child, .Visuals)
			for mark in child.children {
				yg.widget_update(mark, .Visuals)
			}
		}
	}
}

@(private = "file")
menu_highlight :: proc(v: ^Menu_View, i: int) {
	next := i if can_activate(v, i) else -1
	old := v.highlighted
	if next == old {
		return
	}
	v.highlighted = next
	menu_paint_row(v, old)
	menu_paint_row(v, next)
}

// The next item which can be activated after `from` (-1 for none), wrapping;
// -1 if there is none.
@(private = "file")
menu_step :: proc(v: ^Menu_View, from: int, forward: bool) -> int {
	n := len(v.items)
	i := from if from >= 0 else (-1 if forward else n)
	for _ in 0 ..< n {
		i = (i + 1) %% n if forward else (i - 1) %% n
		if can_activate(v, i) {
			return i
		}
	}
	return -1
}

// The next item whose label starts with `r`, ignoring case.
@(private = "file")
menu_step_letter :: proc(v: ^Menu_View, r: rune) -> int {
	i := v.highlighted
	for _ in 0 ..< len(v.items) {
		i = menu_step(v, i, true)
		if i < 0 {
			break
		}
		first, _ := utf8.decode_rune_in_string(v.items[i].label)
		if unicode.to_lower(first) == unicode.to_lower(r) {
			return i
		}
	}
	return -1
}

@(private = "file")
menu_send :: proc(
	ui: ^yg.Ui,
	owner: yg.Widget_Handle,
	id: yg.Event_Id,
	payload := yg.Payload{},
) {
	yg.ui_send_event(ui, {data = yg.View_Data{id, owner, owner, payload}})
}

@(private = "file")
menu_close :: proc(s: ^Menu_System, send_closed: bool) {
	ui := s.ui
	panel := yg.ui_widget(ui, s.open)
	s.open, s.owner = {}, {}
	v := (^Menu_View)(view_data(panel, &MENU_VIEW))
	if v == nil {
		return
	}
	if layer := panel.parent; layer != nil && !layer.releasing {
		yg.widget_switcher_select(layer, nil)
	}
	owner, closed := v.owner, v.closed
	yg.ui_release_widget(ui, panel)
	if send_closed && closed != 0 {
		menu_send(ui, owner, closed)
	}
}

// Closes the menu, then fires the command or sends the action event, then
// the closed event.
@(private = "file")
menu_activate :: proc(s: ^Menu_System, v: ^Menu_View, i: int) {
	if !can_activate(v, i) {
		return
	}
	owner, action, closed := v.owner, v.action, v.closed
	command := v.items[i].command
	menu_close(s, false)
	if command != 0 {
		commands.fire(
			commands.registry_of(s.ui),
			command,
			{phase = .Press, source = .Menu},
		)
	} else {
		menu_send(s.ui, owner, action, yg.payload_make(Menu_Action{i}))
	}
	if closed != 0 {
		menu_send(s.ui, owner, closed)
	}
}

@(private = "file")
menu_key :: proc(s: ^Menu_System, v: ^Menu_View, k: yg.Key_Data) {
	switch {
	case k.key == sdl.K_DOWN || k.scancode == .DOWN:
		menu_highlight(v, menu_step(v, v.highlighted, true))
	case k.key == sdl.K_UP || k.scancode == .UP:
		menu_highlight(v, menu_step(v, v.highlighted, false))
	case k.key == sdl.K_HOME || k.scancode == .HOME:
		menu_highlight(v, menu_step(v, -1, true))
	case k.key == sdl.K_END || k.scancode == .END:
		menu_highlight(v, menu_step(v, -1, false))
	case yg.is_enter_key(k):
		menu_activate(s, v, v.highlighted)
	case k.key == sdl.K_ESCAPE || k.scancode == .ESCAPE:
		menu_close(s, true)
	case:
		if k.mod & (sdl.KMOD_CTRL | sdl.KMOD_ALT | sdl.KMOD_GUI) != {} {
			return
		}
		r := rune(k.typed_key if k.typed_key != 0 else k.key)
		// keys without a character have codes above the Unicode range
		if r > 0 && r <= unicode.MAX_RUNE && unicode.is_graphic(r) {
			if i := menu_step_letter(v, r); i >= 0 {
				menu_highlight(v, i)
			}
		}
	}
}

// True if `data` is a row event or the backdrop event of the layer.
@(private = "file")
menu_view_event :: proc(s: ^Menu_System, data: yg.View_Data) -> bool {
	e := &s.events
	if data.id != e.item_enter &&
	   data.id != e.item_leave &&
	   data.id != e.item_down &&
	   data.id != e.item_up {
		layer := yg.ui_layer(s.ui, .Popup_Menu)
		if s.open == {} ||
		   layer == nil ||
		   layer.mouse_event == nil ||
		   data.widget != layer.handle ||
		   data.id != layer.mouse_event.mouse_down {
			return false
		}
		menu_close(s, true)
		return true
	}
	// events of a closed menu are consumed too
	panel := yg.ui_widget(s.ui, data.view_widget)
	v := (^Menu_View)(view_data(panel, &MENU_VIEW))
	row := yg.ui_widget(s.ui, data.widget)
	if v == nil || data.view_widget != s.open || row == nil {
		return true
	}
	i := row_index(v, row)
	if i < 0 {
		return true
	}
	mouse, _ := yg.payload_get(data.payload, yg.Mouse_Event_Value)
	// left and right
	activates := mouse.button == 1 || mouse.button == 3
	switch data.id {
	case e.item_enter:
		v.hovered = i
		menu_highlight(v, i)
	case e.item_leave:
		if v.hovered == i {
			v.hovered = -1
		}
		if v.highlighted == i {
			menu_highlight(v, -1)
		}
	case e.item_down:
		v.press_inside |= activates
	case e.item_up:
		// the release of the click which opened the menu never activates;
		// it goes to the pressed row, the hovered one decides
		started := v.press_inside
		v.press_inside = false
		if started && activates {
			menu_activate(s, v, v.hovered)
		}
	}
	return true
}

@(private = "file")
menu_require_system :: proc(
	ui: ^yg.Ui,
	loc := #caller_location,
) -> ^Menu_System {
	if s := yg.ui_find_system(ui, &MENU_PROCS); s != nil {
		return (^Menu_System)(s.data)
	}
	s := new(Menu_System, ui.allocator, loc)
	s.allocator = ui.allocator
	s.procs = &MENU_PROCS
	s.data = s
	// after the systems which size and scroll
	s.priority = 20
	// before the focus system and text edits
	s.capture_priority = -200
	s.phases = {.Capture, .Layout}
	yg.event_set_register(ui, &s.events, "yoguilib.popup_menu", loc)
	yg.ui_register_system(ui, s, loc)
	return s
}

@(private = "file", rodata)
MENU_VIEW := yg.Widget_View_Procs {
	destroy = proc(data: rawptr) {
		v := (^Menu_View)(data)
		items_destroy(v)
		free(v, v.allocator)
	},
}

@(private = "file", rodata)
MENU_PROCS := yg.Widget_System_Procs {
	handle_capture_event = proc(
		sys: ^yg.Widget_System,
		ev: yg.App_Event,
		ctx: ^yg.System_Context,
	) -> (
		result: yg.System_Event_Result,
	) {
		s := (^Menu_System)(sys.data)
		if data, ok := ev.data.(yg.View_Data); ok {
			result.consumed = menu_view_event(s, data)
			return
		}
		panel := yg.ui_widget(ctx.ui, s.open)
		v := (^Menu_View)(view_data(panel, &MENU_VIEW))
		if v == nil {
			return
		}
		#partial switch k in ev.data {
		case yg.Key_Data:
			if k.down {
				menu_key(s, v, k)
			}
		case yg.Text_Input_Data,
		     yg.Text_Editing_Data,
		     yg.Mouse_Wheel_Data,
		     yg.Pinch_Data:
		case:
			return
		}
		return {true, true}
	},
	layout = proc(sys: ^yg.Widget_System, ctx: ^yg.System_Context) {
		s := (^Menu_System)(sys.data)
		panel := yg.ui_widget(ctx.ui, s.open)
		v := (^Menu_View)(view_data(panel, &MENU_VIEW))
		if v == nil || panel.parent == nil {
			return
		}
		layer := yg.widget_window_rect(panel.parent)
		pos := popup_menu_place(
			v.pos - {layer.x, layer.y},
			{panel.rect.width, panel.rect.height},
			{layer.width, layer.height},
			v.style,
		)
		panel.rect.x, panel.rect.y = pos.x, pos.y
	},
	on_widget_released = proc(sys: ^yg.Widget_System, w: ^yg.Widget) {
		s := (^Menu_System)(sys.data)
		if w.handle == s.open {
			s.open, s.owner = {}, {}
		} else if s.open != {} && w.handle == s.owner {
			menu_close(s, false)
		}
	},
	destroy = yg.system_free,
}
