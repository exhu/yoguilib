package tests

import "core:testing"

import yg "../yoguilib"
import "../yoguilib/controls"

@(private = "file")
frames :: proc(ui: ^yg.Ui, root: ^yg.Widget) {
	for _ in 0 ..< 4 {
		headless_frame(ui, root)
	}
}

@(private = "file")
fixed_style :: proc(width, height, gap: f32) -> controls.Tab_Control_Style {
	s := controls.tab_control_style_default()
	s.width, s.height, s.gap = width, height, gap
	return s
}

@(private = "file")
five := [5]controls.Tab{{"A", false, false}, {"B", false, false},
	{"C", false, false}, {"D", false, false}, {"E", false, false}}

@(private = "file")
part_of :: proc(w: ^yg.Widget, name: string) -> ^yg.Widget {
	return yg.widget_find(w, name)
}

@(private = "file")
offset_of :: proc(w: ^yg.Widget) -> yg.Scroll_Value {
	sa := part_of(w, "viewport").scroll
	return {sa.content_size, sa.viewport_size, sa.offset}
}

// An arrow press, as its button sends it.
@(private = "file")
arrow :: proc(ui: ^yg.Ui, w: ^yg.Widget, name: string) {
	events: controls.Tab_Control_Events
	yg.event_set_register(ui, &events, "yoguilib.tab_control")
	yg.ui_pass_view_event(
		ui,
		part_of(w, name),
		events.next if name == "next" else events.prev,
	)
}

@(test)
test_tab_overflow :: proc(t: ^testing.T) {
	ui: yg.Ui
	yg.ui_init_headless(&ui)
	defer yg.ui_destroy(&ui)
	root := yg.widget_create(&ui, "root")
	root.rect = {0, 0, 800, 600}
	model := yg.model_create_shared(&ui.models, controls.Tabs_Model).model
	model.tabs = five[:3]
	w := controls.tab_control(
		&ui,
		root,
		{
			rect = {0, 0, 400, 0},
			model = model,
			style = fixed_style(120, 28, 8),
		},
	)
	set :: proc(m: ^controls.Tabs_Model, active: int, n := 5) {
		yg.model_edit(m)
		m.tabs, m.active = five[:n], active
		yg.model_commit(m)
	}
	frames(&ui, root)
	prev, next := part_of(w, "prev"), part_of(w, "next")
	// three tabs fit
	testing.expect(t, prev.hidden && next.hidden)
	testing.expect_value(t, w.rect.height, 28)
	testing.expect_value(t, offset_of(w).viewport_size.x, 400)

	set(model, 0)
	frames(&ui, root)
	testing.expect(t, !prev.hidden && !next.hidden)
	testing.expect_value(t, offset_of(w).content_size.x, 632)
	testing.expect_value(t, offset_of(w).viewport_size.x, 336)
	testing.expect(t, prev.input_disabled && !next.input_disabled)

	// partly hidden: on to the next tab start
	set(model, 2)
	frames(&ui, root)
	testing.expect_value(t, offset_of(w).offset.x, 128)
	testing.expect(t, !prev.input_disabled && !next.input_disabled)
	set(model, 1)
	frames(&ui, root)
	testing.expect_value(t, offset_of(w).offset.x, 128)
	set(model, 4)
	frames(&ui, root)
	testing.expect_value(t, offset_of(w).offset.x, 296)
	testing.expect(t, next.input_disabled)
	set(model, 0)
	frames(&ui, root)
	testing.expect_value(t, offset_of(w).offset.x, 0)
	testing.expect(t, prev.input_disabled)

	// the arrows step by tabs and stay where they put the strip
	arrow(&ui, w, "next")
	frames(&ui, root)
	testing.expect_value(t, offset_of(w).offset.x, 128)
	arrow(&ui, w, "next")
	frames(&ui, root)
	testing.expect_value(t, offset_of(w).offset.x, 256)
	arrow(&ui, w, "next")
	frames(&ui, root)
	testing.expect_value(t, offset_of(w).offset.x, 296)
	arrow(&ui, w, "prev")
	frames(&ui, root)
	testing.expect_value(t, offset_of(w).offset.x, 256)

	// a resize snaps to the nearest tab start
	part_of(w, "viewport").scroll.offset.x = 70
	yg.widget_update(part_of(w, "viewport"), .Layout)
	frames(&ui, root)
	w.size.width = {344, .Fixed}
	yg.widget_update(w, .Layout)
	frames(&ui, root)
	testing.expect_value(t, offset_of(w).offset.x, 128)

	// fitting again
	set(model, 0, 2)
	frames(&ui, root)
	testing.expect(t, prev.hidden && next.hidden)
	testing.expect_value(t, offset_of(w).offset.x, 0)

	// no tabs
	set(model, 0, 0)
	frames(&ui, root)
	testing.expect(t, controls.tab_control_tab(w, 0) == nil)
	testing.expect(t, !controls.tab_control_select(w, 0))

	yg.ui_release_widget(&ui, w)
	testing.expect_value(t, yg.ui_widget_count(&ui), 1)
}

@(test)
test_tab_initial_reveal_and_vertical :: proc(t: ^testing.T) {
	ui: yg.Ui
	yg.ui_init_headless(&ui)
	defer yg.ui_destroy(&ui)
	root := yg.widget_create(&ui, "root")
	root.rect = {0, 0, 800, 600}
	w := controls.tab_control(
		&ui,
		root,
		{
			rect = {0, 0, 400, 0},
			tabs = five[:],
			active = 3,
			style = fixed_style(120, 28, 8),
		},
	)
	four := [4]controls.Tab{{label = "Top"}, {label = "Mid"},
		{label = "Bot"}, {label = "End"}}
	column := controls.tab_control(
		&ui,
		root,
		{
			rect = {0, 100, 0, 132},
			tabs = four[:],
			vertical = true,
			style = fixed_style(100, 30, 4),
		},
	)
	frames(&ui, root)
	testing.expect_value(t, offset_of(w).offset.x, 256)
	testing.expect_value(t, column.rect.width, 100)
	// the four tabs fit exactly
	testing.expect(t, part_of(column, "prev").hidden)
	column.size.height = {110, .Fixed}
	yg.widget_update(column, .Layout)
	frames(&ui, root)
	testing.expect(t, !part_of(column, "prev").hidden)
	arrow(&ui, column, "next")
	frames(&ui, root)
	testing.expect_value(t, offset_of(column).offset.y, 34)
}

@(test)
test_tab_states :: proc(t: ^testing.T) {
	ui: yg.Ui
	yg.ui_init_headless(&ui)
	defer yg.ui_destroy(&ui)
	root := yg.widget_create(&ui, "root")
	root.rect = {0, 0, 800, 600}
	tabs := [3]controls.Tab{{label = "One"}, {"Two", true, false},
		{"Three", false, true}}
	switcher := yg.model_create_shared(&ui.models, yg.Switcher_Model).model
	switcher.select_none = true
	w := controls.tab_control(
		&ui,
		root,
		{tabs = tabs[:], switcher = switcher, rect = {0, 0, 600, 0}},
	)
	// at once; the labels are cloned
	testing.expect(t, !switcher.select_none)
	testing.expect_value(t, switcher.active_index, 0)
	tabs[0].label = "changed"
	frames(&ui, root)
	one := controls.tab_control_tab(w, 0)
	two := controls.tab_control_tab(w, 1)
	three := controls.tab_control_tab(w, 2)
	testing.expect_value(t, one.text.caption, "One")
	testing.expect_value(t, one.rect.width, 138)
	testing.expect_value(t, one.rect.height, 30)
	testing.expect(t, one.focus != nil && one.tooltip != nil)
	testing.expect_value(t, one.press_action.trigger, yg.Press_Trigger.Press)
	testing.expect(t, two.input_disabled && !one.input_disabled)
	role :: yg.Color_Role
	testing.expect_value(t, one.background.color, role.Accent)
	testing.expect_value(t, three.background.color, role.Control_Bg)
	close := part_of(three, "close")
	testing.expect(t, close != nil && close.focus == nil)
	testing.expect(t, close.rect.x > three.rect.width / 2)
	testing.expect(t, close.rect.x + close.rect.width <= three.rect.width)
	testing.expect_value(t, len(one.children), 0)

	testing.expect(t, controls.tab_control_select(w, 2))
	testing.expect(t, !controls.tab_control_select(w, 2))
	testing.expect(t, !controls.tab_control_select(w, 3))
	testing.expect_value(t, switcher.active_index, 2)
	frames(&ui, root)
	testing.expect_value(t, three.background.color, role.Accent)
	testing.expect_value(t, one.background.color, role.Control_Bg)
	testing.expect_value(t, close.text.color, role.On_Accent)
}

@(test)
test_tabbed_panel :: proc(t: ^testing.T) {
	ui: yg.Ui
	yg.ui_init_headless(&ui)
	defer yg.ui_destroy(&ui)
	root := yg.widget_create(&ui, "root")
	root.rect = {0, 0, 600, 400}
	three := [3]controls.Tab{{label = "A"}, {label = "B"}, {label = "C"}}
	for vertical in ([2]bool{false, true}) {
		p := controls.tabbed_panel(
			&ui,
			root,
			{
				tabs = three[:],
				vertical = vertical,
				size = yg.size_fixed(560, 300),
			},
		)
		strip := controls.tabbed_panel_tabs(p)
		content := controls.tabbed_panel_content(p)
		pages: [3]^yg.Widget
		for &page in pages {
			page = yg.widget_create(&ui, "page")
			yg.widget_add_size(page, yg.size_fixed(50, 50))
			yg.widget_add_child(content, page)
		}

		// joined tabs: only the active one reaches the panel
		check :: proc(
			t: ^testing.T,
			p: ^yg.Widget,
			vertical: bool,
			active: int,
		) {
			strip := controls.tabbed_panel_tabs(p)
			content := controls.tabbed_panel_content(p)
			style := controls.tab_control_style_default()
			depth: f32 = style.width if vertical else style.height
			s, c := strip.rect, content.rect
			if vertical {
				testing.expect_value(t, s.width, depth)
				testing.expect_value(t, c.x, s.x + s.width)
				testing.expect_value(t, c.height, s.height)
			} else {
				testing.expect_value(t, s.height, depth)
				testing.expect_value(t, c.y, s.y + s.height)
				testing.expect_value(t, c.width, s.width)
			}
			line := strip.children[0]
			testing.expect_value(
				t,
				line.rect.x if vertical else line.rect.y,
				depth - 1,
			)
			caption: [2]f32
			for i in 0 ..< 3 {
				tab := controls.tab_control_tab(strip, i)
				r := tab.rect
				from := r.x if vertical else r.y
				to := from + (r.width if vertical else r.height)
				is_active := i == active
				testing.expect_value(t, from, 0 if is_active else 2)
				testing.expect_value(
					t,
					to,
					depth if is_active else depth - 1,
				)
				area := yg.widget_content_area(tab)
				at := [2]f32{area.width, area.height}
				if i == 0 {
					caption = at
				}
				testing.expect_value(t, at, caption)
				testing.expect_value(
					t,
					tab.border.open_side,
					yg.Open_Side.Right if vertical else .Bottom,
				)
				testing.expect_value(
					t,
					tab.state_look.style.relief == 0,
					is_active,
				)
				testing.expect_value(
					t,
					tab.background.color == content.background.color,
					is_active,
				)
			}
			testing.expect_value(
				t,
				content.border.open_side,
				yg.Open_Side.Left if vertical else .Top,
			)
		}
		frames(&ui, root)
		check(t, p, vertical, 0)
		testing.expect(t, !pages[0].hidden && pages[1].hidden)
		before := [2]yg.Widget{strip^, content^}

		testing.expect(t, controls.tabbed_panel_select(p, 2))
		testing.expect(t, pages[0].hidden && !pages[2].hidden)
		testing.expect(t, !controls.tabbed_panel_select(p, 2))
		testing.expect(t, !controls.tabbed_panel_select(p, 99))
		frames(&ui, root)
		check(t, p, vertical, 2)
		testing.expect_value(t, strip.rect, before[0].rect)
		testing.expect_value(t, content.rect, before[1].rect)
		yg.ui_release_widget(&ui, p)
	}

	for unframed in ([2]bool{false, true}) {
		p := controls.tabbed_panel(
			&ui,
			root,
			{
				tabs = three[:],
				unframed = unframed,
				panel_gap = 0 if unframed else 6,
				rect = {0, 0, 560, 300},
			},
		)
		frames(&ui, root)
		content := controls.tabbed_panel_content(p)
		tab := controls.tab_control_tab(controls.tabbed_panel_tabs(p), 0)
		testing.expect_value(t, tab.background.color, yg.Color_Role.Accent)
		testing.expect_value(t, tab.border.open_side, yg.Open_Side.None)
		testing.expect_value(t, content.background == nil, unframed)
		testing.expect_value(
			t,
			content.size.padding,
			yg.insets_all(0 if unframed else 12),
		)
		testing.expect_value(t, content.size.height.mode, yg.Sizing_Mode.Auto)
		yg.ui_release_widget(&ui, p)
	}
	stretched := controls.tabbed_panel(
		&ui,
		root,
		{
			width = yg.Dimension{1, .Fraction},
			height = yg.Dimension{300, .Fixed},
		},
	)
	testing.expect_value(
		t,
		controls.tabbed_panel_content(stretched).size.height.mode,
		yg.Sizing_Mode.Fraction,
	)
}
