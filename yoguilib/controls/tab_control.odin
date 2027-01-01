package controls

// A strip of tab buttons with scroll arrows for tabs which do not fit:
//
//	root [baseline, prev, viewport [strip [tab [close]...]], next]
//
// (the baseline only with a joined style). The tabs and the active one are in
// a `Tabs_Model`; a linked `yg.Switcher_Model` follows the active tab. With
// `ctrl_tab`, Ctrl+Tab and Ctrl+Shift+Tab step over the enabled tabs.
//
// Tabs are not removed by the control: a close button only sends
// `close_requested`.

import "base:runtime"
import "core:math"
import "core:strings"
import sdl "vendor:sdl3"

import yg ".."
import "../render"

Tab :: struct {
	label:    string,
	disabled: bool,
	// Has a close button.
	closable: bool,
}

Tabs_Model :: struct {
	using model: yg.Model,
	// Borrowed until the next commit.
	tabs:        []Tab,
	// Out of range is none.
	active:      int,
}

Tab_Index :: struct {
	index: int,
}

Tab_Control_Events :: struct {
	// Internal: the tab and close buttons, the arrows, the viewport and the
	// keys.
	press, close:       yg.Event_Id,
	prev, next, scroll: yg.Event_Id,
	next_tab, prev_tab: yg.Event_Id,
	// The user chose a tab, unless `Tab_Control_Desc.event` is set.
	switched:           yg.View_Event(Tab_Index),
	// The close button of a tab was pressed, unless
	// `Tab_Control_Desc.close_event` is set.
	close_requested:    yg.View_Event(Tab_Index),
}

Tab_Control_Style :: struct {
	// Of a tab button.
	width, height:  f32,
	// Horizontal strips size tabs to their captions, at least `min_width`.
	auto_width:     bool,
	min_width:      f32,
	corner_radius:  f32,
	font_size:      f32,
	padding:        yg.Insets,
	// Of tab and arrow buttons.
	border_width:   f32,
	active:         yg.Widget_Colors,
	inactive:       yg.Widget_Colors,
	disabled:       yg.Widget_Colors,
	// Between tabs.
	gap:            f32,
	arrow_size:     f32,
	arrow_gap:      f32,
	arrow_icon:     yg.Icon_Style,
	arrow_padding:  yg.Insets,
	arrow_repeat:   yg.Press_Repeat,
	close_size:     f32,
	// Notebook look, for a strip touching the panel of its pages: the tabs
	// are open towards the panel, and only the active one covers the
	// baseline.
	joined:         bool,
	// Line between the strip and the panel, `border_width` thick; only with
	// `joined`.
	baseline:       yg.Theme_Color,
	// How much shorter than the active tab the inactive ones are on the side
	// away from the panel; only with `joined`.
	inactive_inset: f32,
}

tab_control_style_default :: proc() -> Tab_Control_Style {
	role :: yg.Color_Role
	return {
		width = 138,
		height = 30,
		corner_radius = 4,
		font_size = 13,
		padding = {5, 8, 5, 8},
		border_width = 1,
		active = {role.Accent, role.Accent_Border, role.On_Accent},
		inactive = {role.Control_Bg, role.Control_Border, role.Text},
		disabled = {
			role.Control_Disabled_Bg,
			role.Control_Disabled_Border,
			role.Text_Disabled,
		},
		gap = 10,
		arrow_size = 26,
		arrow_gap = 6,
		arrow_padding = {2, 4, 2, 4},
		arrow_repeat = {true, 400, 50},
		close_size = 14,
		baseline = role.Border,
		inactive_inset = 2,
	}
}

Tab_Control_Desc :: struct {
	using control: Control_Options,
	// The length is that of `rect` (else the content), the other side that of
	// the tab buttons.
	using sizing:  Size_Options,
	// Nil creates one with `tabs` and `active`.
	model:         ^Tabs_Model,
	// Cloned; only without a `model`.
	tabs:          []Tab,
	active:        int,
	// Kept on the active tab.
	switcher:      ^yg.Switcher_Model,
	// Tabs from top to bottom.
	vertical:      bool,
	ctrl_tab:      bool,
	// Widget holding the keys: they work while the focus is inside it. Nil is
	// the control.
	key_scope:     ^yg.Widget,
	style:         Maybe(Tab_Control_Style),
	// Sent with a `Tab_Index` instead of `Tab_Control_Events.switched`.
	event:         yg.Event_Id,
	// The same for `close_requested`.
	close_event:   yg.Event_Id,
}

@(private = "file")
Tabs_View :: struct {
	allocator:          runtime.Allocator,
	events:             Tab_Control_Events,
	root, prev, next:   ^yg.Widget,
	viewport, strip:    ^yg.Widget,
	// May be released before the control.
	key_scope:          yg.Widget_Handle,
	model:              yg.Model_Reader(Tabs_Model),
	// For the switcher, which is not set in a view callback.
	source:             yg.Model_Reader(Tabs_Model),
	switcher:           ^yg.Switcher_Model,
	// Of an own model.
	owned:              []Tab,
	style:              Tab_Control_Style,
	vertical:           bool,
	event, close_event: yg.Event_Id,
	// As last shown.
	active, count:      int,
	// Scroll the active tab into view with the next report.
	reveal:             bool,
	// Viewport length of the last report.
	last_length:        f32,
}

@(private = "file")
Tabs_System :: struct {
	using system: yg.Widget_System,
	events:       Tab_Control_Events,
	// The controls with a switcher.
	linked:       [dynamic]yg.Widget_Handle,
}

tab_control :: proc(
	ui: ^yg.Ui,
	parent: ^yg.Widget,
	desc: Tab_Control_Desc,
	loc := #caller_location,
) -> ^yg.Widget {
	system := tabs_require_system(ui, loc)
	events := system.events
	style := desc.style.? or_else tab_control_style_default()
	vertical := desc.vertical

	default_size := yg.Size {
		width  = fixed_or_auto(desc.rect.width),
		height = {style.height, .Fixed},
	}
	if vertical {
		default_size = {
			width  = {style.width, .Fixed},
			height = fixed_or_auto(desc.rect.height),
		}
	}
	size := size_resolve(desc.sizing, default_size)
	root := control_root(
		ui,
		parent,
		desc.control,
		desc.sizing,
		size,
		"tab_control",
		loc,
	)
	direction: yg.Flex_Direction = .Column if vertical else .Row
	yg.widget_add_flex(
		root,
		{direction = direction, gap = style.arrow_gap, align = .Center},
		loc,
	)
	if tooltip := desc.tooltip.? or_else ""; tooltip != "" {
		yg.widget_add_tooltip(root, tooltip, loc = loc)
	}

	v := new(Tabs_View, ui.allocator, loc)
	v^ = {
		allocator   = ui.allocator,
		events      = events,
		root        = root,
		style       = style,
		vertical    = vertical,
		event       = desc.event if desc.event != 0 else events.switched.id,
		close_event = desc.close_event,
		reveal      = true,
	}
	if v.close_event == 0 {
		v.close_event = events.close_requested.id
	}
	// before the tabs, so that their events name the control as view
	yg.widget_add_view(root, &TABS_VIEW, v, loc)

	// the arrows of a joined strip stay clear of the baseline
	inset: f32
	if style.joined {
		inset = 2 * (style.inactive_inset + style.border_width)
		line := part(root, "baseline", loc)
		yg.widget_add_background(
			line,
			{color = style.baseline, style = .Rect},
			loc,
		)
		line_size: yg.Size
		anchor := yg.Anchor{right = 0, bottom = 0}
		if vertical {
			line_size.width = {style.border_width, .Fixed}
			anchor.top = 0
		} else {
			line_size.height = {style.border_width, .Fixed}
			anchor.left = 0
		}
		yg.widget_add_size(line, line_size, loc)
		yg.widget_add_anchor(line, anchor, loc)
	}

	arrow := yg.button_style_default()
	arrow.normal = style.inactive
	arrow.disabled = style.disabled
	arrow_desc := Button_Desc {
		name = "prev",
		not_focusable = true,
		hidden = true,
		disabled = true,
		rect = {0, 0, style.arrow_size, style.height - inset},
		style = arrow,
		shape = Button_Shape {
			corner_radius = style.corner_radius,
			border_width = style.border_width,
			padding = style.arrow_padding,
		},
		icon_style = style.arrow_icon,
		trigger = .Press,
		repeat = style.arrow_repeat,
		action = events.prev,
		icon = yg.Vector_Icon {
			fill = "M6 16L12 8L18 16Z" if vertical else "M16 6L8 12L16 18Z",
		},
	}
	if vertical {
		arrow_desc.rect = {0, 0, style.width - inset, style.arrow_size}
	}
	v.prev = button(ui, root, arrow_desc, loc)

	viewport := part(root, "viewport", loc)
	viewport.rect = desc.rect
	view_size := yg.size_fraction(0 if vertical else 1, 1 if vertical else 0)
	view_size.min_width, view_size.min_height = 1, 1
	if vertical {
		view_size.width = {style.width, .Fixed}
	} else {
		view_size.height = {style.height, .Fixed}
	}
	yg.widget_add_size(viewport, view_size, loc)
	yg.widget_add_scroll(viewport, {scroll_changed_event = events.scroll}, loc)
	v.viewport = viewport

	v.strip = part(viewport, "strip", loc)
	yg.widget_add_size(v.strip, {min_width = 1, min_height = 1}, loc)
	yg.widget_add_flex(
		v.strip,
		{direction = direction, gap = style.gap, align = .Center},
		loc,
	)

	arrow_desc.name = "next"
	arrow_desc.action = events.next
	arrow_desc.icon = yg.Vector_Icon {
		fill = "M6 8L12 16L18 8Z" if vertical else "M8 6L16 12L8 18Z",
	}
	v.next = button(ui, root, arrow_desc, loc)

	model := desc.model
	if model == nil {
		model = yg.model_create_for_widget(
			&ui.models,
			root.handle,
			Tabs_Model,
			loc = loc,
		).model
		v.owned = tabs_clone(desc.tabs, ui.allocator, loc)
		model.tabs = v.owned
		model.active = desc.active
	} else {
		yg.model_ensure_for_widget(
			&ui.models,
			root.handle,
			model,
			yg.model_destroy_none,
			loc = loc,
		)
	}
	v.model = yg.model_reader(model)
	v.source = yg.model_reader(model)
	yg.widget_view_watch(root, model.slot)

	if desc.ctrl_tab {
		scope := desc.key_scope if desc.key_scope != nil else root
		add_tab_keys(scope, root, events, loc)
		v.key_scope = scope.handle
	}

	if desc.switcher != nil {
		v.switcher = desc.switcher
		yg.model_ensure_for_widget(
			&ui.models,
			root.handle,
			desc.switcher,
			yg.model_destroy_none,
			loc = loc,
		)
		yg.model_watch_system(&ui.models, model.slot, system, loc)
		append(&system.linked, root.handle, loc)
		sync_switcher(v)
	}

	yg.reader_changed(&v.model)
	yg.reader_changed(&v.source)
	tabs_sync(v)
	return root
}

// The button of tab `index` of the control `w`, or nil.
tab_control_tab :: proc(w: ^yg.Widget, index: int) -> ^yg.Widget {
	v := (^Tabs_View)(view_data(w, &TABS_VIEW))
	if v == nil || index < 0 || index >= v.count {
		return nil
	}
	return v.strip.children[index]
}

// Makes tab `index` active and selects it in the switcher at once. False if
// out of range or active already. Not in a view callback.
tab_control_select :: proc(w: ^yg.Widget, index: int) -> bool {
	v := (^Tabs_View)(view_data(w, &TABS_VIEW))
	return v != nil && select_tab(v, index)
}

@(private = "file")
tabs_clone :: proc(
	tabs: []Tab,
	allocator: runtime.Allocator,
	loc: runtime.Source_Code_Location,
) -> []Tab {
	out := make([]Tab, len(tabs), allocator, loc)
	for tab, i in tabs {
		out[i] = tab
		out[i].label = strings.clone(tab.label, allocator, loc)
	}
	return out
}

@(private = "file")
add_tab_keys :: proc(
	scope, root: ^yg.Widget,
	events: Tab_Control_Events,
	loc: runtime.Source_Code_Location,
) {
	target := yg.Widget_Handle{} if scope == root else root.handle
	// a released target leaves dead bindings, e.g. of a rebuilt control
	if keys := scope.key_events; keys != nil {
		assert(
			keys.target != {} && yg.ui_widget(scope.ui, keys.target) == nil,
			"the key scope has key events already",
			loc,
		)
	}
	chord := yg.Key_Chord{sdl.K_TAB, .TAB, sdl.KMOD_CTRL}
	back := chord
	back.mods += sdl.KMOD_SHIFT
	bindings := [?]yg.Key_Event_Binding {
		{chord, events.next_tab, false},
		{back, events.prev_tab, false},
	}
	yg.widget_add_key_events(
		scope,
		{bindings = bindings[:], works_unfocused = true, target = target},
		loc,
	)
}

@(private = "file")
active_index :: proc(m: ^Tabs_Model) -> (int, bool) {
	return m.active, m.active >= 0 && m.active < len(m.tabs)
}

@(private = "file")
sync_switcher :: proc(v: ^Tabs_View) {
	s := v.switcher
	if s == nil {
		return
	}
	index, ok := active_index(yg.reader_get(v.model))
	if s.active_name == "" &&
	   s.select_none == !ok &&
	   (!ok || s.active_index == index) {
		return
	}
	yg.model_edit(s)
	s.active_name = ""
	s.select_none = !ok
	s.active_index = index
	yg.model_commit(s)
}

@(private = "file")
select_tab :: proc(v: ^Tabs_View, index: int) -> bool {
	m := yg.reader_get(v.model)
	if index < 0 || index >= len(m.tabs) || m.active == index {
		return false
	}
	yg.model_edit(m)
	m.active = index
	yg.model_commit(m)
	sync_switcher(v)
	return true
}

// Steps to the next enabled tab, around the ends.
@(private = "file")
cycle_tab :: proc(v: ^Tabs_View, step: int) -> bool {
	m := yg.reader_get(v.model)
	n := len(m.tabs)
	if n == 0 {
		return false
	}
	from := clamp(m.active, 0, n - 1)
	for i in 1 ..< n {
		index := (from + step * i + n) % n
		if !m.tabs[index].disabled {
			return select_tab(v, index)
		}
	}
	return false
}

@(private = "file")
make_tab :: proc(v: ^Tabs_View) {
	s := &v.style
	style := yg.button_style_default()
	style.normal = s.inactive
	style.disabled = s.disabled
	auto := s.auto_width && !v.vertical
	desc := Button_Desc {
		name = "tab",
		rect = {0, 0, s.min_width if auto else s.width, s.height},
		style = style,
		shape = Button_Shape {
			s.corner_radius,
			s.border_width,
			s.font_size,
			s.padding,
		},
		trigger = .Press,
		action = v.events.press,
		// the caption, if cut
		tooltip = "",
	}
	if auto {
		desc.width = yg.Dimension{}
		desc.min_width = s.min_width
	}
	button(v.strip.ui, v.strip, desc)
}

@(private = "file")
close_button :: proc(v: ^Tabs_View, tab: ^yg.Widget) -> ^yg.Widget {
	if len(tab.children) > 0 {
		return tab.children[0]
	}
	s := &v.style
	style := yg.button_style_default()
	style.normal = {}
	style.pressed = {bg = yg.Color_Role.Control_Pressed_Bg}
	style.disabled = {}
	style.relief, style.pressed_relief, style.disabled_relief = 0, 0, 0
	style.sink_px = 0
	size := s.close_size
	inner := s.height - s.padding.top - s.padding.bottom - s.border_width * 2
	return button(
		tab.ui,
		tab,
		{
			name = "close",
			not_focusable = true,
			anchor = yg.Anchor {
				right = -(size + CLOSE_GAP),
				top = math.floor((inner - size) / 2),
			},
			rect = {0, 0, size, size},
			style = style,
			shape = Button_Shape{corner_radius = 3},
			icon = yg.Vector_Icon{stroke = "M7 7L17 17M17 7L7 17"},
			icon_style = {size = size},
			action = v.events.close,
		},
	)
}

// Between the caption and the close button.
@(private = "file")
CLOSE_GAP :: 4

// Puts tab `t` and the look of its state on the button `w`.
@(private = "file")
show_tab :: proc(v: ^Tabs_View, w: ^yg.Widget, t: Tab, active: bool) {
	s := &v.style
	yg.widget_update_caption(w, t.label)
	yg.widget_update_input_enabled(w, !t.disabled)
	colors := s.active if active else s.inactive
	look := w.state_look
	// focus shows on inactive tabs; the active one keeps its colors
	look.style.focused = nil
	if !active {
		look.style.focused = yg.Widget_Colors {
			yg.Color_Role.Control_Hover_Bg,
			yg.Color_Role.Control_Hover_Border,
			colors.text,
		}
	}

	padding := s.padding
	margin: yg.Insets
	height, width := s.height, s.width
	if s.joined {
		base := yg.button_style_default()
		look.style.pressed = colors if active else base.pressed
		look.style.relief = 0 if active else base.relief
		look.style.pressed_relief = 0 if active else base.pressed_relief
		look.style.disabled_relief = 0 if active else base.disabled_relief
		relief := look.style.relief
		if t.disabled {
			relief = look.style.disabled_relief
		}
		open: yg.Open_Side = .Right if v.vertical else .Bottom
		changed := yg.assign_if_changed(&w.background.relief, relief)
		changed |= yg.assign_if_changed(&w.background.open_side, open)
		if w.border != nil {
			changed |= yg.assign_if_changed(&w.border.open_side, open)
		}
		if changed {
			yg.widget_update(w, .Visuals)
		}
		if !active {
			outer, inner := s.inactive_inset, s.border_width
			if v.vertical {
				margin = {left = outer, right = inner}
				width -= outer + inner
			} else {
				margin = {top = outer, bottom = inner}
				height -= outer + inner
			}
			// the caption keeps its place and room
			padding = {
				max(0, padding.top - margin.top),
				max(0, padding.right - margin.right),
				max(0, padding.bottom - margin.bottom),
				max(0, padding.left - margin.left),
			}
		}
	}
	yg.widget_set_rest_colors(w, colors)

	close: ^yg.Widget
	if t.closable {
		close = close_button(v, w)
		padding.right += s.close_size + CLOSE_GAP
		yg.widget_update_visibility(close, true)
		yg.widget_set_rest_colors(close, {text = colors.text})
	} else if len(w.children) > 0 {
		yg.widget_update_visibility(w.children[0], false)
	}

	size := w.size^
	size.margin, size.padding = margin, padding
	size.height = {height, .Fixed}
	if !(s.auto_width && !v.vertical) {
		size.width = {width, .Fixed}
	}
	if yg.assign_if_changed(w.size, size) {
		yg.widget_update(w, .Layout)
	}
}

// Shows the model in the buttons.
@(private = "file")
tabs_sync :: proc(v: ^Tabs_View) {
	m := yg.reader_get(v.model)
	count := len(m.tabs)
	for len(v.strip.children) < count {
		make_tab(v)
	}
	for w, i in v.strip.children {
		yg.widget_update_visibility(w, i < count)
		if i < count {
			show_tab(v, w, m.tabs[i], i == m.active)
		}
	}
	if scope := yg.ui_widget(v.root.ui, v.key_scope); scope != nil {
		if keys := scope.key_events; keys != nil {
			keys.inactive = count <= 1
		}
	}
	if m.active != v.active || count != v.count {
		v.active, v.count = m.active, count
		v.reveal = true
	}
	// the report also comes if no size changed
	v.viewport.scroll.is_sent = false
	yg.widget_update(v.viewport, .Layout)
}

@(private = "file")
along :: proc(v: ^Tabs_View, p: render.Point) -> f32 {
	return p.y if v.vertical else p.x
}

// Position and length of the tab `w` in the strip.
@(private = "file")
tab_span :: proc(v: ^Tabs_View, w: ^yg.Widget) -> (pos, length: f32) {
	if v.vertical {
		return w.rect.y, w.rect.height
	}
	return w.rect.x, w.rect.width
}

@(private = "file")
Origin :: enum {
	Next,
	Previous,
	Nearest,
}

// A tab start after, before or nearest to `offset`, within 0 and `most`.
@(private = "file")
find_origin :: proc(
	v: ^Tabs_View,
	offset, most: f32,
	which: Origin,
) -> f32 {
	best: f32 = most if which == .Next else 0
	nearest := math.inf_f32(1)
	found := false
	for w in v.strip.children {
		if w.hidden {
			continue
		}
		pos, _ := tab_span(v, w)
		switch which {
		case .Next:
			if pos > offset + 0.5 && (!found || pos < best) {
				best, found = pos, true
			}
		case .Previous:
			if pos < offset - 0.5 && (!found || pos > best) {
				best, found = pos, true
			}
		case .Nearest:
			if d := abs(pos - offset); d < nearest {
				nearest, best = d, pos
			}
		}
	}
	return clamp(best, 0, most)
}

@(private = "file")
max_scroll :: proc(v: ^Tabs_View) -> f32 {
	sa := v.viewport.scroll
	return max(0, along(v, sa.content_size) - along(v, sa.viewport_size))
}

@(private = "file")
arrow_states :: proc(v: ^Tabs_View) {
	offset := along(v, v.viewport.scroll.offset)
	yg.widget_update_input_enabled(v.prev, offset > 0.5)
	yg.widget_update_input_enabled(v.next, offset < max_scroll(v) - 0.5)
}

@(private = "file")
scroll_to :: proc(v: ^Tabs_View, offset: f32) {
	sa := v.viewport.scroll
	p := render.Point{0, offset} if v.vertical else render.Point{offset, 0}
	if sa.offset != p {
		sa.offset = p
		yg.widget_update(v.viewport, .Layout)
	}
}

// Scrolls as little as shows the active tab, keeping a tab start at the
// viewport start.
@(private = "file")
reveal_active :: proc(v: ^Tabs_View) {
	index, ok := active_index(yg.reader_get(v.model))
	if !ok || index >= len(v.strip.children) {
		v.reveal = false
		return
	}
	sa := v.viewport.scroll
	pos, length := tab_span(v, v.strip.children[index])
	view := along(v, sa.viewport_size)
	if length <= 0 || view <= 0 {
		return
	}
	v.reveal = false
	offset := along(v, sa.offset)
	most := max_scroll(v)
	if pos < offset - 0.5 {
		scroll_to(v, clamp(pos, 0, most))
	} else if pos + length > offset + view + 0.5 {
		start := find_origin(v, pos + length - view - 1, most, .Next)
		// a tab longer than the viewport shows its start
		scroll_to(v, clamp(min(start, pos), 0, most))
	}
	arrow_states(v)
}

// The layout report of the viewport: shows the arrows if the tabs overflow.
@(private = "file")
tabs_report :: proc(v: ^Tabs_View, value: yg.Scroll_Value) {
	content := along(v, value.content_size)
	view := along(v, value.viewport_size)
	area := yg.widget_content_area(v.root)
	full := area.height if v.vertical else area.width
	if full <= 0 {
		full = view
	}
	if content <= full + 0.5 {
		yg.widget_update_visibility(v.prev, false)
		yg.widget_update_visibility(v.next, false)
		scroll_to(v, 0)
		v.reveal = false
		v.last_length = view
		return
	}
	appeared := v.prev.hidden
	yg.widget_update_visibility(v.prev, true)
	yg.widget_update_visibility(v.next, true)
	// the arrows shrink the viewport: the next report has its size
	if appeared {
		v.reveal = true
		v.last_length = 0
		arrow_states(v)
		return
	}
	// a resize keeps a tab start at the viewport start
	if v.last_length > 0 && abs(view - v.last_length) > 0.5 {
		offset := along(v, v.viewport.scroll.offset)
		scroll_to(v, find_origin(v, offset, max_scroll(v), .Nearest))
	}
	v.last_length = view
	arrow_states(v)
	if v.reveal {
		reveal_active(v)
	}
}

@(private = "file")
scroll_step :: proc(v: ^Tabs_View, which: Origin) {
	offset := along(v, v.viewport.scroll.offset)
	scroll_to(v, find_origin(v, offset, max_scroll(v), which))
	arrow_states(v)
	// the user wins over a pending reveal
	v.reveal = false
}

// The index of the tab button `w`, or -1.
@(private = "file")
tab_index :: proc(v: ^Tabs_View, w: ^yg.Widget) -> int {
	for c, i in v.strip.children {
		if c == w {
			return i
		}
	}
	return -1
}

@(private = "file")
tabs_require_system :: proc(
	ui: ^yg.Ui,
	loc := #caller_location,
) -> ^Tabs_System {
	if s := yg.ui_find_system(ui, &TABS_PROCS); s != nil {
		return (^Tabs_System)(s.data)
	}
	s := new(Tabs_System, ui.allocator, loc)
	s.allocator = ui.allocator
	s.linked.allocator = ui.allocator
	s.procs = &TABS_PROCS
	s.data = s
	s.phases = {.Capture}
	yg.event_set_register(ui, &s.events, "yoguilib.tab_control", loc)
	yg.ui_register_system(ui, s, loc)
	return s
}

@(private = "file", rodata)
TABS_VIEW := yg.Widget_View_Procs {
	update = proc(data: rawptr, w: ^yg.Widget) {
		v := (^Tabs_View)(data)
		if yg.reader_changed(&v.model) {
			tabs_sync(v)
		}
	},
	destroy = proc(data: rawptr) {
		v := (^Tabs_View)(data)
		for tab in v.owned {
			delete(tab.label, v.allocator)
		}
		delete(v.owned, v.allocator)
		free(v, v.allocator)
	},
}

@(private = "file", rodata)
TABS_PROCS := yg.Widget_System_Procs {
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
		e := &(^Tabs_System)(sys.data).events
		// the keys send as by the control, its parts name it as their view
		handle := data.view_widget
		switch data.id {
		case e.next_tab, e.prev_tab:
			handle = data.widget
		case e.press, e.close, e.prev, e.next, e.scroll:
		case:
			return
		}
		root := yg.ui_widget(ctx.ui, handle)
		v := (^Tabs_View)(view_data(root, &TABS_VIEW))
		if v == nil {
			return
		}
		w := yg.ui_widget(ctx.ui, data.widget)
		switch data.id {
		case e.press:
			if index := tab_index(v, w); index >= 0 && index < v.count {
				select_tab(v, index)
				emit(root, v.event, Tab_Index{index})
			}
		case e.close:
			if w != nil {
				if index := tab_index(v, w.parent); index >= 0 {
					emit(root, v.close_event, Tab_Index{index})
				}
			}
		case e.prev:
			scroll_step(v, .Previous)
		case e.next:
			scroll_step(v, .Next)
		case e.scroll:
			value, has := yg.payload_get(data.payload, yg.Scroll_Value)
			if has {
				tabs_report(v, value)
			}
		case e.next_tab, e.prev_tab:
			if cycle_tab(v, 1 if data.id == e.next_tab else -1) {
				emit(root, v.event, Tab_Index{yg.reader_get(v.model).active})
			}
		}
		return {true, true}
	},
	// the switchers follow tabs set by the application
	on_models_changed = proc(
		sys: ^yg.Widget_System,
		ctx: ^yg.System_Context,
	) -> bool {
		for handle in (^Tabs_System)(sys.data).linked {
			root := yg.ui_widget(ctx.ui, handle)
			v := (^Tabs_View)(view_data(root, &TABS_VIEW))
			if v != nil && yg.reader_changed(&v.source) {
				sync_switcher(v)
			}
		}
		return false
	},
	on_widget_released = proc(sys: ^yg.Widget_System, w: ^yg.Widget) {
		s := (^Tabs_System)(sys.data)
		for handle, i in s.linked {
			if handle == w.handle {
				unordered_remove(&s.linked, i)
				break
			}
		}
	},
	destroy = proc(sys: ^yg.Widget_System) {
		s := (^Tabs_System)(sys.data)
		delete(s.linked)
		free(s, s.allocator)
	},
}
