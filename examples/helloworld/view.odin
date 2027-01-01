package main

import yg "../../yoguilib"

// Registered with the prefix "helloworld".
Hello_Events :: struct {
	cycle_color: yg.Event_Id,
}

// The centered text and the color button.
Hello_View :: struct {
	ui:      ^yg.Ui,
	events:  Hello_Events,
	reader:  yg.Model_Reader(Hello_Model),
	root:    ^yg.Widget,
	content: ^yg.Widget,
	label:   ^yg.Widget,
	button:  ^yg.Widget,
}

// `v` must stay where it is while the widgets exist.
hello_view_init :: proc(
	v: ^Hello_View,
	ui: ^yg.Ui,
	reader: yg.Model_Reader(Hello_Model),
) {
	v.ui = ui
	v.reader = reader
	yg.event_set_register(ui, &v.events, "helloworld")
	build_tree(v)
	yg.model_watch_widget_view(
		&ui.models,
		reader.slot,
		v.root.handle,
		{hello_view_update, v},
	)
}

hello_view_update :: proc(data: rawptr) {
	v := (^Hello_View)(data)
	if !yg.reader_changed(&v.reader) {
		return
	}
	color := yg.Theme_Color(hello_current_color(yg.reader_get(v.reader)))
	if yg.assign_if_changed(&v.label.text.color, color) {
		yg.widget_update(v.label, .Visuals)
	}
}

@(private = "file")
build_tree :: proc(v: ^Hello_View) {
	v.root = yg.widget_make(
		v.ui,
		nil,
		{name = "helloRoot", rect = {0, 0, 640, 480}},
	)
	v.content = yg.widget_make(
		v.ui,
		v.root,
		{
			name = "helloContent",
			anchor = yg.Anchor{left = 0, top = 0, right = 0, bottom = 0},
			background = yg.Background {
				color = yg.Theme_Color(
					[4]f32{0.08, 0.09, 0.12, 1},
				),
			},
			flex = yg.Flex_Container {
				direction = .Column,
				justify = .Center,
				align = .Center,
				gap = 16,
			},
		},
	)
	v.label = yg.widget_make(
		v.ui,
		v.content,
		{
			name = "helloLabel",
			size = yg.Size{},
			text = yg.Text_Label {
				caption = "Hello, World!",
				color = hello_current_color(yg.reader_get(v.reader)),
				font_size = 32,
				alignment = .Center,
			},
		},
	)
	v.button = yg.widget_make(
		v.ui,
		v.content,
		{
			name = "cycleColorBtn",
			rect = {0, 0, 180, 40},
			size = yg.size_fixed(180, 40),
			background = yg.Background {
				color = yg.Theme_Color([4]f32{0.18, 0.24, 0.34, 1}),
				style = .Round,
				corner_radius = 6,
			},
			border = yg.Border {
				color = yg.Theme_Color([4]f32{0.35, 0.45, 0.62, 1}),
				style = .Round,
				corner_radius = 6,
				width = 1,
			},
			text = yg.Text_Label {
				caption = "Cycle Text Color",
				color = yg.Theme_Color([4]f32{0.95, 0.95, 0.95, 1}),
				font_size = 14,
				alignment = .Center,
			},
			mouse = {mouse_down = v.events.cycle_color},
		},
	)
}
