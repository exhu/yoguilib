package main

import "core:strings"
import "core:testing"
import sdl "vendor:sdl3"

import yg "../../yoguilib"
import "../../yoguilib/controls"

@(private = "file")
Fixture :: struct {
	ui:   yg.Ui,
	demo: Demo,
}

// Builds the demo headless on page `name`; free with `teardown`.
@(private = "file")
setup :: proc(f: ^Fixture, name := "layout") {
	yg.ui_init_headless(&f.ui)
	index, _ := page_find(name)
	demo_init(&f.demo, &f.ui, index)
	step(f)
}

@(private = "file")
teardown :: proc(f: ^Fixture) {
	yg.ui_destroy(&f.ui)
	demo_destroy(&f.demo)
}

@(private = "file")
step :: proc(f: ^Fixture) {
	// a commit of a step may wake further controllers
	for _ in 0 ..< 4 {
		yg.ui_run_queued_events(&f.ui)
	}
}

@(private = "file")
press :: proc(
	f: ^Fixture,
	key: sdl.Keycode,
	scancode: sdl.Scancode,
	mod := sdl.Keymod{},
) {
	yg.ui_send_event(
		&f.ui,
		{
			data = yg.Key_Data {
				key = key,
				scancode = scancode,
				mod = mod,
				down = true,
			},
		},
	)
	step(f)
}

@(private = "file")
send :: proc(f: ^Fixture, id: yg.Event_Id) {
	yg.ui_send_event(&f.ui, {data = yg.View_Data{id = id}})
	step(f)
}

@(private = "file")
send_value :: proc(f: ^Fixture, def: yg.View_Event($T), value: T) {
	yg.ui_send_event(&f.ui, yg.view_event_make(def, {}, value))
	step(f)
}

@(private = "file")
state :: proc(f: ^Fixture, $T: typeid, name: string) -> ^T {
	index, _ := page_find(name)
	return (^T)(f.demo.page_states[index])
}

@(private = "file")
status_has :: proc(f: ^Fixture, part: string) -> bool {
	return strings.contains(demo_status(yg.handle_get(f.demo.model)), part)
}

@(private = "file")
page :: proc(f: ^Fixture) -> int {
	return yg.handle_get(f.demo.model).page
}

@(test)
test_shell :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f)
	defer teardown(&f)

	testing.expect(t, yg.ui_root(&f.ui) == f.demo.root)
	testing.expect_value(t, len(f.demo.pages.children), PAGE_COUNT)
	for root, i in f.demo.page_roots {
		testing.expect_value(t, root.name, PAGES[i].root_name)
		testing.expect(t, len(root.children) > 0)
		testing.expect_value(t, root.hidden, i != 0)
	}
	testing.expect_value(t, f.demo.header.name, "header")
	testing.expect_value(t, f.demo.tab_items[0].label, "[1] Layout & Paint")
	testing.expect(t, status_has(&f, "Page 1: Layout | [D] Dir: row"))
	testing.expect_value(
		t,
		f.demo.status_label.text.caption,
		demo_status(yg.handle_get(f.demo.model)),
	)
	testing.expect(
		t,
		strings.contains(f.demo.hint_label.text.caption, "Debug draw: off"),
	)
}

@(test)
test_page_switching :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f)
	defer teardown(&f)

	press(&f, sdl.K_3, ._3)
	testing.expect_value(t, page(&f), 2)
	testing.expect(t, !f.demo.page_roots[2].hidden)
	testing.expect(t, f.demo.page_roots[0].hidden)
	testing.expect_value(t, yg.handle_get(f.demo.tabs).active, 2)
	testing.expect(t, status_has(&f, "Page 3: Hover Buttons | Clicks: 0"))

	send_value(&f, f.demo.events.header_tab, controls.Tab_Index{6})
	testing.expect_value(t, page(&f), 6)

	// without a window no widget is visible, so the keys of the header tabs
	// need the focus inside them
	focus_header :: proc(f: ^Fixture) {
		tabs := f.demo.tab_control
		yg.ui_focus_widget(&f.ui, controls.tab_control_tab(tabs, page(f)))
		step(f)
	}
	focus_header(&f)
	press(&f, sdl.K_TAB, .TAB, sdl.KMOD_LCTRL)
	testing.expect_value(t, page(&f), 7)
	press(&f, sdl.K_TAB, .TAB, sdl.KMOD_LCTRL + sdl.KMOD_LSHIFT)
	testing.expect_value(t, page(&f), 6)

	demo_select_page(&f.demo, PAGE_COUNT - 1)
	step(&f)
	focus_header(&f)
	press(&f, sdl.K_TAB, .TAB, sdl.KMOD_LCTRL)
	testing.expect_value(t, page(&f), 0)
	// there is no tenth page yet
	press(&f, sdl.K_0, ._0)
	testing.expect_value(t, page(&f), 0)
}

// Each page: shown and left. The teardown quits with a page shown; leaks and
// bad frees fail the test.
@(test)
test_every_page :: proc(t: ^testing.T) {
	for p, i in PAGES {
		f: Fixture
		setup(&f)
		demo_select_page(&f.demo, i)
		step(&f)
		testing.expect_value(t, page(&f), i)
		testing.expect(t, !f.demo.page_roots[i].hidden, p.name)
		testing.expect(t, status_has(&f, p.title), p.name)
		demo_select_page(&f.demo, (i + 1) % PAGE_COUNT)
		step(&f)
		testing.expect(t, f.demo.page_roots[i].hidden, p.name)
		demo_select_page(&f.demo, i)
		step(&f)
		teardown(&f)
	}
}

@(test)
test_global_keys :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f)
	defer teardown(&f)

	theme := &f.ui.theme
	yg.theme_set_kind(theme, .Dark)
	kinds := [?]yg.Theme_Kind{.Light, .Light_Contrast, .Dark}
	for kind in kinds {
		press(&f, sdl.K_T, .T, sdl.KMOD_LCTRL)
		testing.expect_value(t, theme.kind, kind)
	}
	press(&f, sdl.K_T, .T, sdl.KMOD_LCTRL + sdl.KMOD_LSHIFT)
	testing.expect_value(t, theme.look, yg.Control_Look.Flat)

	press(&f, sdl.K_Q, .Q)
	testing.expect(t, yg.handle_get(f.demo.model).quit)
}

@(test)
test_layout_keys :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f)
	defer teardown(&f)
	p := state(&f, Layout_Page, "layout")

	press(&f, sdl.K_D, .D)
	testing.expect_value(
		t,
		p.playground.flex.direction,
		yg.Flex_Direction.Column,
	)
	press(&f, sdl.K_W, .W)
	testing.expect(t, p.playground.flex.wrap)
	press(&f, sdl.K_J, .J)
	testing.expect_value(
		t,
		p.playground.flex.justify,
		yg.Justify_Content.End,
	)
	for gap in ([?]f32{16, 24, 0, 8}) {
		press(&f, sdl.K_G, .G)
		testing.expect_value(t, p.playground.flex.gap, gap)
	}
	press(&f, sdl.K_V, .V)
	testing.expect(t, p.child2.hidden)
	press(&f, sdl.K_T, .T)
	testing.expect(
		t,
		strings.has_prefix(p.auto_label.text.caption, "Medium"),
	)
	testing.expect(t, status_has(&f, "[V] Box B: hidden | [T] Text: 2"))
	testing.expect(t, p.alpha_timer.running)

	// keys and the pulse belong to the shown page
	press(&f, sdl.K_2, ._2)
	testing.expect(t, !p.alpha_timer.running)
	press(&f, sdl.K_D, .D)
	testing.expect_value(
		t,
		yg.handle_get(p.model).direction,
		yg.Flex_Direction.Column,
	)
}

@(test)
test_textlabel_keys :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "textlabel")
	defer teardown(&f)
	p := state(&f, Textlabel_Page, "textlabel")

	press(&f, sdl.K_M, .M)
	press(&f, sdl.K_E, .E)
	press(&f, sdl.K_L, .L)
	press(&f, sdl.K_T, .T)
	text := p.interactive.text
	testing.expect(t, !text.multiline)
	testing.expect(t, text.no_ellipsis)
	testing.expect_value(t, text.alignment, yg.Text_Alignment.Center)
	testing.expect(t, strings.has_prefix(text.caption, "Short text"))
	testing.expect(t, status_has(&f, "Multiline: OFF | [E] Ellipsis: OFF"))
	testing.expect(t, status_has(&f, "Sample: 2/4"))
}

@(test)
test_hover_buttons :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "button")
	defer teardown(&f)
	p := state(&f, Clicks_Page, "button")
	h := &f.demo.hover
	testing.expect(t, len(h.entries) > 0)
	entry := &h.entries[0]
	visual := yg.ui_widget(&f.ui, entry.visual)
	testing.expect(t, visual.tooltip != nil)
	rest := visual.background.color

	pointer :: proc(f: ^Fixture, id: yg.Event_Id, view: yg.Widget_Handle) {
		yg.ui_send_event(
			&f.ui,
			{data = yg.View_Data{id = id, view_widget = view}},
		)
		step(f)
	}
	pointer(&f, h.events.enter, entry.view)
	testing.expect(t, hover_buttons_animating(h))
	hover_buttons_step(h, &f.ui, 1)
	testing.expect(t, visual.background.color != rest)
	testing.expect(t, !hover_buttons_animating(h))

	pointer(&f, h.events.down, entry.view)
	pointer(&f, h.events.up, entry.view)
	testing.expect_value(t, yg.handle_get(p.model).clicks, 1)
	testing.expect(t, status_has(&f, "Clicks: 1"))
	testing.expect_value(
		t,
		p.counter.text.caption,
		"Button Action Invocations: 1 clicks",
	)

	pointer(&f, h.events.leave, entry.view)
	hover_buttons_step(h, &f.ui, 1)
	testing.expect(t, visual.background.color == rest)
	send(&f, p.events.reset)
	testing.expect_value(t, yg.handle_get(p.model).clicks, 0)
}

@(test)
test_button_system :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "button_system")
	defer teardown(&f)
	p := state(&f, Clicks_Page, "button_system")

	buttons, waves: int
	count :: proc(w: ^yg.Widget, buttons: ^int) {
		if w.press_action != nil {
			buttons^ += 1
		}
		for child in w.children {
			count(child, buttons)
		}
	}
	count(f.demo.page_roots[p.index], &buttons)
	waves = len(f.demo.shimmer.items)
	testing.expect_value(t, buttons, 10)
	testing.expect_value(t, waves, 4)
	testing.expect(t, !shimmer_is_running(f.demo.shimmer))

	item := f.demo.shimmer.items[0]
	first := shimmer_step(&item, 0.1)
	second := shimmer_step(&item, 0.5)
	testing.expect(t, first != second)

	send(&f, p.events.count)
	testing.expect_value(t, yg.handle_get(p.model).clicks, 1)
}

@(test)
test_simple_buttons :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "simple_button")
	defer teardown(&f)
	p := state(&f, Simple_Button_Page, "simple_button")

	send(&f, p.events.primary)
	testing.expect(t, status_has(&f, "Clicks: 1 | Last: primary"))
	send(&f, p.events.toggle)
	testing.expect(t, p.target.input_disabled)
	testing.expect_value(
		t,
		p.state.text.caption,
		"Target button: disabled",
	)
	testing.expect(t, status_has(&f, "Last: disable | Target: disabled"))
	send(&f, p.events.toggle)
	testing.expect(t, !p.target.input_disabled)
}

@(test)
test_tabcontrol :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "tabcontrol")
	defer teardown(&f)
	p := state(&f, Tabcontrol_Page, "tabcontrol")
	m := yg.handle_get(p.model)
	tabs := yg.handle_get(p.dynamic_tabs)

	send_value(&f, p.events.page_tab, controls.Tab_Index{2})
	testing.expect_value(t, m.sub_tab, 2)
	testing.expect_value(t, m.last_event, "guidemo.tabControl.page_tab")
	send_value(&f, p.events.vertical_tab, controls.Tab_Index{3})
	testing.expect_value(t, m.vertical_tab, 3)
	testing.expect(
		t,
		strings.has_prefix(p.track_title.text.caption, "Track 3"),
	)

	for _ in 0 ..< MAX_DYNAMIC_TABS {
		send(&f, p.events.add_tab)
	}
	testing.expect_value(t, len(tabs.tabs), MAX_DYNAMIC_TABS)
	testing.expect_value(t, tabs.active, MAX_DYNAMIC_TABS - 1)
	send(&f, p.events.remove_tab)
	testing.expect_value(t, m.dynamic_count, MAX_DYNAMIC_TABS - 1)
	testing.expect_value(t, m.dynamic_tab, MAX_DYNAMIC_TABS - 2)
	send(&f, p.events.reset_tabs)
	testing.expect_value(t, m.dynamic_count, DEFAULT_DYNAMIC_TABS)
	testing.expect_value(t, m.dynamic_tab, 0)

	send(&f, p.events.narrow)
	testing.expect_value(t, m.viewport_width, 510)
	testing.expect_value(t, p.clip_bar.rect.width, 510)
	send(&f, p.events.widen)
	send(&f, p.events.widen)
	testing.expect_value(t, m.viewport_width, MAX_VIEWPORT_WIDTH)
	testing.expect(t, status_has(&f, "SubTab: 2 | VertTab: 3 | DynTabs: 6"))
}

@(test)
test_scrollbars :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "scrollbars")
	defer teardown(&f)
	p := state(&f, Scrollbars_Page, "scrollbars")
	m := yg.handle_get(p.model)
	bar := yg.handle_get(p.playground)
	e := &p.events

	send_value(&f, e.horiz, controls.Scroll_Pos{120})
	testing.expect_value(t, m.h_scroll, 120)
	testing.expect_value(t, p.viewport.scroll.offset.x, 120)
	send_value(&f, e.live, controls.Scroll_Pos{480})
	testing.expect_value(t, m.live, Reported{480, 1})
	send_value(&f, e.jump, controls.Scroll_Pos{610})
	testing.expect_value(t, m.jump, Reported{610, 1})

	send(&f, e.vis_dec)
	testing.expect_value(t, bar.visible_size, 100)
	send(&f, e.vis_inc)
	testing.expect_value(t, bar.visible_size, 200)
	send(&f, e.range)
	testing.expect_value(t, bar.max, 10000)
	send(&f, e.narrow)
	testing.expect_value(t, m.playground_width, 495)
	testing.expect_value(t, p.playground_bar.rect.width, 495)
	send(&f, e.reset)
	testing.expect_value(t, bar.max, 1000)
	testing.expect_value(t, bar.visible_size, 200)
	testing.expect_value(t, m.playground_width, PLAYGROUND_DEFAULT_WIDTH)
	testing.expect_value(t, m.playground_value, 200)
	testing.expect(t, status_has(&f, "Viewport: (120,0) | Live: 480 (1)"))
}

@(test)
test_knob :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "knob")
	defer teardown(&f)
	p := state(&f, Knob_Page, "knob")
	testing.expect_value(
		t,
		p.value_box.mouse_event.cursor_capture,
		yg.Cursor_Capture.Lock,
	)

	send(&f, p.events.down)
	yg.ui_send_event(
		&f.ui,
		{
			data = yg.View_Data {
				id = p.events.drag,
				payload = yg.payload_make(
					yg.Mouse_Event_Value{rel = {50, 7}},
				),
			},
		},
	)
	step(&f)
	testing.expect_value(t, p.value.text.caption, "0.50  (dragging)")
	send(&f, p.events.up)
	testing.expect_value(t, p.value.text.caption, "0.50")
	testing.expect(t, status_has(&f, "Value: 0.50"))
}

@(test)
test_canvas_keys :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "canvas")
	defer teardown(&f)
	p := state(&f, Canvas_Page, "canvas")
	m := yg.handle_get(p.model)

	testing.expect(t, p.timer != yg.INVALID_TIMER_ID)
	press(&f, sdl.K_SPACE, .SPACE)
	testing.expect(t, !m.animating)
	testing.expect_value(t, p.timer, yg.INVALID_TIMER_ID)
	testing.expect(t, status_has(&f, "[Space] Resume animation"))
	press(&f, sdl.K_SPACE, .SPACE)
	testing.expect(t, p.timer != yg.INVALID_TIMER_ID)

	press(&f, sdl.K_I, .I)
	testing.expect_value(t, m.slot7, Canvas_Slot.Offscreen)
	testing.expect_value(
		t,
		yg.handle_get(p.switcher).active_index,
		int(Canvas_Slot.Offscreen),
	)
	for blur in ([?]int{2, 4, 6, 8, 10, 12, 14, 16, 0}) {
		press(&f, sdl.K_S, .S)
		testing.expect_value(t, m.shadow_blur, blur)
	}
	press(&f, sdl.K_I, .I)
	press(&f, sdl.K_P, .P)
	testing.expect_value(t, m.slot7, Canvas_Slot.Offscreen)
	testing.expect_value(t, m.save_serial, 1)
	testing.expect(
		t,
		strings.contains(string(m.save_path[:m.save_len]), "offscreen-"),
	)

	press(&f, sdl.K_1, ._1)
	testing.expect_value(t, p.timer, yg.INVALID_TIMER_ID)
}

@(test)
test_tints :: proc(t: ^testing.T) {
	color := [4]f32{0.2, 0.4, 0.8, 0.5}
	pale := yg.theme_color_resolve(tint_bg(color), .Light)
	testing.expect(t, pale.b > pale.r && pale.r > 0.5 && pale.a == 0.5)
	testing.expect(
		t,
		yg.theme_color_resolve(tint_bg(color), .Dark) == color,
	)
	text := yg.theme_color_resolve(tint_text(color), .Light)
	testing.expect(t, text.b < 0.5)

	a := tint_bg(color)
	b: yg.Theme_Color = yg.Color_Role.Text
	testing.expect(t, lerp_theme_color(a, b, 0) == a)
	testing.expect(t, lerp_theme_color(a, b, 1) == b)
	mid := yg.theme_color_resolve(lerp_theme_color(a, b, 0.5), .Dark)
	testing.expect(t, mid != color)
}
