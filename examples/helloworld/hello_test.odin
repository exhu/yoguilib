package main

import "core:testing"

import yg "../../yoguilib"

@(test)
test_hello_view :: proc(t: ^testing.T) {
	ui: yg.Ui
	yg.ui_init_headless(&ui)
	defer yg.ui_destroy(&ui)
	model := yg.model_create_shared(&ui.models, Hello_Model)
	view: Hello_View
	hello_view_init(&view, &ui, yg.handle_reader(model))

	testing.expect_value(t, len(view.root.children), 1)
	testing.expect(t, view.root.children[0] == view.content)
	testing.expect_value(t, len(view.content.children), 2)
	all_named :: proc(t: ^testing.T, w: ^yg.Widget) {
		testing.expect(t, w.name != "")
		for child in w.children {
			all_named(t, child)
		}
	}
	all_named(t, view.root)

	flex := view.content.flex
	testing.expect(t, flex != nil)
	testing.expect_value(t, flex.direction, yg.Flex_Direction.Column)
	testing.expect_value(t, flex.justify, yg.Justify_Content.Center)
	testing.expect_value(t, flex.align, yg.Align_Items.Center)
	testing.expect_value(t, flex.gap, 16)

	label := view.label
	testing.expect_value(t, label.text.caption, "Hello, World!")
	testing.expect(t, label.text.color == HELLO_TEXT_PALETTE[0])
	testing.expect_value(t, label.size.width.mode, yg.Sizing_Mode.Auto)
	testing.expect_value(t, label.size.height.mode, yg.Sizing_Mode.Auto)

	button := view.button
	testing.expect_value(t, button.size.width.mode, yg.Sizing_Mode.Fixed)
	testing.expect_value(t, button.size.height.mode, yg.Sizing_Mode.Fixed)
	testing.expect(t, button.handle_input)
	testing.expect_value(
		t,
		button.mouse_event.mouse_down,
		view.events.cycle_color,
	)

	m := yg.handle_edit(model)
	m.color_index = 1
	yg.handle_commit(model)
	testing.expect(t, yg.ui_run_queued_events(&ui))
	testing.expect(t, label.text.color == HELLO_TEXT_PALETTE[1])
}

@(test)
test_hello_controller :: proc(t: ^testing.T) {
	ui: yg.Ui
	yg.ui_init_headless(&ui)
	defer yg.ui_destroy(&ui)
	model := yg.model_create_shared(&ui.models, Hello_Model)
	view: Hello_View
	hello_view_init(&view, &ui, yg.handle_reader(model))
	controller: Hello_Controller
	hello_controller_init(&controller, &view, model)
	yg.ui_push_controller(&ui, &controller)

	for i in 1 ..= len(HELLO_TEXT_PALETTE) {
		yg.ui_send_event(
			&ui,
			{data = yg.View_Data{id = view.events.cycle_color}},
		)
		testing.expect(t, yg.ui_run_queued_events(&ui))
		color := HELLO_TEXT_PALETTE[i % len(HELLO_TEXT_PALETTE)]
		testing.expect(t, view.label.text.color == color)
	}

	// not consumed: the default of the loop quits
	close := yg.App_Event{data = yg.Window_Data{kind = .Close}}
	testing.expect(t, !controller.procs.handle_event(&controller, close))
}
