package controls

// A tab control and the pages it switches between:
//
//	root [tab control, content]
//
// The pages are the children of the content, added by the application in the
// order of the tabs. With a frame and no gap the active tab is joined to the
// panel.

import yg ".."

Tabbed_Panel_Style :: struct {
	tabs:                 Tab_Control_Style,
	// Between tabs.
	tab_gap:              f32,
	content_bg:           yg.Theme_Color,
	content_border:       yg.Theme_Color,
	// Of the panel background; the border is square.
	content_radius:       f32,
	content_border_width: f32,
	content_padding:      yg.Insets,
	// Caption of the active joined tab; the rest of its colors are those of
	// the panel.
	joined_active_text:   yg.Theme_Color,
	// Of the inactive joined tabs.
	joined_inactive:      yg.Widget_Colors,
}

tabbed_panel_style_default :: proc() -> Tabbed_Panel_Style {
	role :: yg.Color_Role
	return {
		tabs = tab_control_style_default(),
		tab_gap = 4,
		content_bg = role.Surface,
		content_border = role.Border,
		content_border_width = 1,
		content_padding = {12, 12, 12, 12},
		joined_active_text = role.Text,
		// differs from the panel and from a dialog card
		joined_inactive = {
			yg.theme_color_pair(
				{0.17, 0.19, 0.24, 1},
				{0.89, 0.905, 0.93, 1},
			),
			role.Border,
			role.Text_Muted,
		},
	}
}

Tabbed_Panel_Desc :: struct {
	using control:   Control_Options,
	// Sized to content by default.
	using sizing:    Size_Options,
	// As for `Tab_Control_Desc`.
	model:           ^Tabs_Model,
	tabs:            []Tab,
	active:          int,
	// Tabs on the left instead of on top.
	vertical:        bool,
	// The keys work while the focus is inside the panel.
	ctrl_tab:        bool,
	// No background, border and padding around the pages.
	unframed:        bool,
	// Between the tabs and the pages.
	panel_gap:       f32,
	// The content keeps the size of its largest page.
	size_to_largest: bool,
	style:           Maybe(Tabbed_Panel_Style),
	event:           yg.Event_Id,
	close_event:     yg.Event_Id,
}

tabbed_panel :: proc(
	ui: ^yg.Ui,
	parent: ^yg.Widget,
	desc: Tabbed_Panel_Desc,
	loc := #caller_location,
) -> ^yg.Widget {
	style := desc.style.? or_else tabbed_panel_style_default()
	vertical := desc.vertical
	size := size_resolve(desc.sizing, {})
	root := control_root(
		ui,
		parent,
		desc.control,
		desc.sizing,
		size,
		"tabbed_panel",
		loc,
	)
	yg.widget_add_flex(
		root,
		{direction = .Row if vertical else .Column, gap = desc.panel_gap},
		loc,
	)
	if tooltip := desc.tooltip.? or_else ""; tooltip != "" {
		yg.widget_add_tooltip(root, tooltip, loc = loc)
	}
	joined :=
		!desc.unframed &&
		desc.panel_gap == 0 &&
		style.content_border_width > 0

	content := yg.widget_create(ui, "content", loc)
	content_size: yg.Size
	// layout measures auto heights again, which stretching would not survive
	if size.height.mode != .Auto {
		content_size.height = {1, .Fraction}
	}
	if !desc.unframed {
		content_size.padding = style.content_padding
	}
	yg.widget_add_size(content, content_size, loc)
	yg.widget_add_flex(content, {direction = .Column}, loc)
	switcher := yg.widget_add_switcher(
		content,
		size_to_largest = desc.size_to_largest,
		loc = loc,
	)
	if !desc.unframed {
		add_face(
			content,
			style.content_bg,
			nil,
			0,
			style.content_radius,
			loc = loc,
		)
		// the border stays square cornered
		if style.content_border_width > 0 {
			border := yg.widget_add_border(
				content,
				{
					color = style.content_border,
					width = style.content_border_width,
					style = .Rect,
				},
				loc,
			)
			if joined {
				// the strip draws the line on this side
				side: yg.Open_Side = .Left if vertical else .Top
				border.open_side = side
				content.background.open_side = side
			}
		}
	}

	tabs_style := style.tabs
	tabs_style.gap = style.tab_gap
	if joined {
		tabs_style.joined = true
		tabs_style.baseline = style.content_border
		tabs_style.border_width = style.content_border_width
		tabs_style.active = {
			style.content_bg,
			style.content_border,
			style.joined_active_text,
		}
		tabs_style.inactive = style.joined_inactive
	}
	tab_control(
		ui,
		root,
		{
			name = "tabs",
			model = desc.model,
			tabs = desc.tabs,
			active = desc.active,
			switcher = switcher.model,
			vertical = vertical,
			ctrl_tab = desc.ctrl_tab,
			key_scope = root,
			style = tabs_style,
			event = desc.event,
			close_event = desc.close_event,
		},
		loc,
	)
	yg.widget_add_child(root, content, loc)
	return root
}

// The tab control of the panel `w`.
tabbed_panel_tabs :: proc(w: ^yg.Widget) -> ^yg.Widget {
	return w.children[0]
}

// The parent of the pages of the panel `w`.
tabbed_panel_content :: proc(w: ^yg.Widget) -> ^yg.Widget {
	return w.children[1]
}

// Makes tab `index` active and shows its page at once. False if out of range
// or active already. Not in a view callback.
tabbed_panel_select :: proc(w: ^yg.Widget, index: int) -> bool {
	changed := tab_control_select(tabbed_panel_tabs(w), index)
	if changed {
		yg.widget_switcher_sync(tabbed_panel_content(w))
	}
	return changed
}
