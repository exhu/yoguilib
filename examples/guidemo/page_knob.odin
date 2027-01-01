package main

// A drag value box with a locked cursor.

import "core:fmt"

import yg "../../yoguilib"

Knob_Model :: struct {
	using model: yg.Model,
	value:       f32,
	dragging:    bool,
}

// Registered with the prefix "guidemo.knob".
Knob_Events :: struct {
	down, drag, up: yg.Event_Id,
}

// Value change per pixel of horizontal relative drag motion.
KNOB_SENSITIVITY :: 0.01

Knob_Page :: struct {
	using base: Page_Base,
	events:     Knob_Events,
	model:      yg.Model_Handle(Knob_Model),
	reader:     yg.Model_Reader(Knob_Model),
	value_box:  ^yg.Widget,
	value:      ^yg.Widget,
}

knob_page_build :: proc(
	demo: ^Demo,
	index: int,
	root: ^yg.Widget,
) -> rawptr {
	p := page_new(Knob_Page, demo, index)
	yg.event_set_register(demo.ui, &p.events, "guidemo.knob")
	p.model = yg.model_create_shared(&demo.ui.models, Knob_Model)
	p.reader = yg.handle_reader(p.model)

	card := section_card(
		root,
		"knobCard",
		"knobCardTitle",
		{20, 68, 605, 280},
		"1. Drag Value Box (cursor_capture = .Lock)",
	)
	p.value_box = yg.widget_make(
		card.ui,
		card,
		{
			name = "knobValueBox",
			rect = {16, 44, 240, 48},
			background = round_bg(tint_bg({0.1, 0.16, 0.24, 1}), 6),
			border = edge(tint_line({0.35, 0.6, 0.95, 1})),
			mouse = {
				mouse_down = p.events.down,
				mouse_drag = p.events.drag,
				mouse_up = p.events.up,
				cursor_capture = .Lock,
			},
		},
	)
	p.value = yg.widget_make(
		card.ui,
		p.value_box,
		{
			name = "knobValueLabel",
			rect = {0, 14, 240, 20},
			text = txt(
				knob_text(p.model.model),
				HIGHLIGHT_TEXT,
				16,
				alignment = .Center,
			),
		},
	)
	label(
		card,
		"knobHelpLabel",
		{16, 108, 570, 150},
		"- Press and drag horizontally on the box to change the value\n" +
		"  (0.01 per pixel of relative motion).\n" +
		"- The cursor is hidden while dragging; motion is unbounded\n" +
		"  (window and screen edges do not stop it).\n" +
		"- On release the cursor returns to the press point.\n" +
		"- Vertical drag is ignored.",
		HINT_TEXT,
		13,
		multiline = true,
	)

	slot := p.model.model.slot
	page_watch(demo, root, knob_update, p, slot)
	page_push(p, &KNOB_PROCS, slot)
	knob_status(p)
	return p
}

knob_page_destroy :: page_free

@(private = "file")
knob_text :: proc(m: ^Knob_Model) -> string {
	return fmt.tprintf(
		"%.2f%s",
		m.value,
		"  (dragging)" if m.dragging else "",
	)
}

@(private = "file")
knob_update :: proc(data: rawptr) {
	p := (^Knob_Page)(data)
	if yg.reader_changed(&p.reader) {
		yg.widget_update_caption(
			p.value,
			knob_text(yg.reader_get(p.reader)),
		)
	}
}

@(private = "file")
knob_status :: proc(p: ^Knob_Page) {
	demo_page_status(
		p.demo,
		p.index,
		fmt.tprintf("Value: %.2f", yg.handle_get(p.model).value),
	)
}

@(private = "file", rodata)
KNOB_PROCS := yg.Controller_Procs {
	handle_event = proc(c: ^yg.Controller, ev: yg.App_Event) -> bool {
		p := (^Knob_Page)(c.data)
		data, ok := ev.data.(yg.View_Data)
		if !ok {
			return false
		}
		e := p.events
		current := yg.handle_get(p.model)
		value, dragging := current.value, current.dragging
		switch data.id {
		case e.down:
			dragging = true
		case e.up:
			dragging = false
		case e.drag:
			mouse, has := yg.payload_get(
				data.payload,
				yg.Mouse_Event_Value,
			)
			if !has || mouse.rel.x == 0 {
				return true
			}
			value += mouse.rel.x * KNOB_SENSITIVITY
		case:
			return false
		}
		m := yg.handle_edit(p.model)
		m.value, m.dragging = value, dragging
		yg.handle_commit(p.model)
		return true
	},
	on_models_changed = proc(c: ^yg.Controller) {
		knob_status((^Knob_Page)(c.data))
	},
}
