package main

// Message boxes of every kind, built from the chosen options.

import "core:fmt"

import yg "../../yoguilib"
import "../../yoguilib/controls"

Messagebox_Model :: struct {
	using model:    yg.Model,
	buttons:        controls.Message_Box_Buttons,
	icon:           controls.Message_Box_Icon,
	// 1 to 4.
	default_button: int,
	help:           bool,
	long_message:   bool,
	// Of the last box; a literal.
	last_result:    string,
}

// Registered with the prefix "guidemo.messagebox".
Messagebox_Events :: struct {
	show:                          yg.Event_Id,
	buttons_changed, icon_changed: yg.Event_Id,
	default_changed:               yg.Event_Id,
	help_toggle, long_toggle:      yg.Event_Id,
}

Messagebox_Page :: struct {
	using base: Page_Base,
	events:     Messagebox_Events,
	result:     yg.Event_Id,
	model:      yg.Model_Handle(Messagebox_Model),
	help, long: yg.Model_Handle(controls.Checkbox_Model),
	picks:      [3]yg.Model_Handle(controls.Combobox_Model),
	log_label:  ^yg.Widget,
	// The last box shown.
	box:        yg.Widget_Handle,
}

MESSAGE_SHORT :: "Save the changes to clip-001.mp4?"

MESSAGE_LONG ::
	"The export of clip-001.mp4 stopped before it was complete.\n\n" +
	"The destination drive reported that it has no space left. The part " +
	"written so far is kept, but most players cannot open it because the " +
	"index at the end of the file is missing.\n\n" +
	"You can:\n" +
	"  - free some space and export again,\n" +
	"  - choose another folder, for example on an external drive,\n" +
	"  - shorten the selection between the in and out marks.\n\n" +
	"Select any part of this text with the mouse and press Ctrl+C to copy " +
	"it, or press Ctrl+C with nothing selected to copy the whole box."

@(private = "file")
BUTTON_SETS := [7]string {
	"OK",
	"OK / Cancel",
	"Abort / Retry / Ignore",
	"Yes / No / Cancel",
	"Yes / No",
	"Retry / Cancel",
	"Cancel / Try Again / Continue",
}

@(private = "file")
ICON_NAMES := [5]string{"None", "Error", "Question", "Warning", "Information"}

@(private = "file")
DEFAULT_NAMES := [4]string{"Button 1", "Button 2", "Button 3", "Button 4"}

@(private = "file", rodata)
RESULT_NAMES := [controls.Message_Box_Result]string {
	.Ok        = "ok",
	.Cancel    = "cancel",
	.Abort     = "abort",
	.Retry     = "retry",
	.Ignore    = "ignore",
	.Yes       = "yes",
	.No        = "no",
	.Try_Again = "tryAgain",
	.Continue  = "proceed",
	.Help      = "help",
}

messagebox_page_build :: proc(
	demo: ^Demo,
	index: int,
	root: ^yg.Widget,
) -> rawptr {
	p := page_new(Messagebox_Page, demo, index)
	ui := demo.ui
	yg.event_set_register(ui, &p.events, "guidemo.messagebox")
	p.result = controls.message_box_events(ui).result.id
	p.model = yg.model_create_shared(&ui.models, Messagebox_Model)
	m := p.model.model
	m.buttons = .Yes_No_Cancel
	m.icon = .Question
	m.default_button = 1
	m.last_result = "none"
	p.help = yg.model_create_shared(&ui.models, controls.Checkbox_Model)
	p.long = yg.model_create_shared(&ui.models, controls.Checkbox_Model)

	card := section_card(
		root,
		"messageBoxOptionsCard",
		"messageBoxOptionsCardTitle",
		{20, 68, 605, 300},
		"1. Message box options",
	)
	build_pick(
		p,
		card,
		0,
		"messageBoxButtonsPick",
		"messageBoxButtonsPickLabel",
		"Buttons",
		40,
		BUTTON_SETS[:],
		int(m.buttons),
		p.events.buttons_changed,
	)
	build_pick(
		p,
		card,
		1,
		"messageBoxIconPick",
		"messageBoxIconPickLabel",
		"Icon",
		80,
		ICON_NAMES[:],
		int(m.icon),
		p.events.icon_changed,
	)
	build_pick(
		p,
		card,
		2,
		"messageBoxDefaultPick",
		"messageBoxDefaultPickLabel",
		"Default button",
		120,
		DEFAULT_NAMES[:],
		m.default_button - 1,
		p.events.default_changed,
	)
	controls.checkbox(
		ui,
		card,
		{
			name = "messageBoxHelpCb",
			text = "Help button",
			model = p.help.model,
			action = p.events.help_toggle,
			rect = {16, 166, 150, 28},
		},
	)
	controls.checkbox(
		ui,
		card,
		{
			name = "messageBoxLongCb",
			text = "Long message",
			model = p.long.model,
			action = p.events.long_toggle,
			rect = {180, 166, 170, 28},
		},
	)
	action_button(
		card,
		"messageBoxShowBtn",
		"Show",
		{16, 212, 190, 34},
		p.events.show,
	)

	log := section_card(
		root,
		"messageBoxLogCard",
		"messageBoxLogCardTitle",
		{655, 68, 605, 300},
		"Events",
	)
	p.log_label = info_label(
		log,
		"messageBoxLogLabel",
		{16, 40, 570, 20},
		fmt.tprintf("Last result: %s", m.last_result),
		BODY_TEXT,
	)
	info_label(
		log,
		"messageBoxHint",
		{16, 74, 570, 210},
		"- Letter keys press the buttons: Y, N, A, R, I, T, C, H.\n" +
		"- Enter presses the default button unless another one has the\n" +
		"  focus; Tab / Shift+Tab move the focus.\n" +
		"- Esc and Close choose Cancel (OK in an OK-only box); without\n" +
		"  either there is no Close button and Esc does nothing.\n" +
		"- Help reports its result and leaves the box open.\n" +
		"- The message text is selectable; Ctrl+C copies the selection,\n" +
		"  or else the title, message and button captions.",
	)

	page_watch(demo, root, messagebox_update, p, m.slot)
	page_push(p, &MESSAGEBOX_PROCS, m.slot)
	messagebox_status(p)
	return p
}

messagebox_page_destroy :: page_free

@(private = "file")
build_pick :: proc(
	p: ^Messagebox_Page,
	card: ^yg.Widget,
	i: int,
	name, label_name, caption: string,
	top: f32,
	items: []string,
	selected: int,
	changed: yg.Event_Id,
) {
	ui := p.demo.ui
	info_label(card, label_name, {16, top + 5, 120, 20}, caption, BODY_TEXT)
	p.picks[i] = yg.model_create_shared(&ui.models, controls.Combobox_Model)
	p.picks[i].model.items = items
	p.picks[i].model.selected = selected
	controls.combobox(
		ui,
		card,
		{
			name = name,
			model = p.picks[i].model,
			event = changed,
			rect = {150, top, 260, 30},
		},
	)
}

@(private = "file")
messagebox_update :: proc(data: rawptr) {
	p := (^Messagebox_Page)(data)
	set_caption(
		p.log_label,
		"Last result: %s",
		yg.handle_get(p.model).last_result,
	)
}

@(private = "file")
messagebox_status :: proc(p: ^Messagebox_Page) {
	demo_page_status(
		p.demo,
		p.index,
		fmt.tprintf("Last result: %s", yg.handle_get(p.model).last_result),
	)
}

// Replaces the last box by one with the current options.
@(private = "file")
rebuild_box :: proc(p: ^Messagebox_Page) -> ^yg.Widget {
	ui := p.demo.ui
	if old := yg.ui_widget(ui, p.box); old != nil {
		yg.ui_release_widget(ui, old)
	}
	m := yg.handle_get(p.model)
	box := controls.message_box(
		ui,
		yg.ui_layer(ui, .Dialog),
		{
			name = "demoMessageBox",
			title = "Export failed" if m.long_message else "guidemo",
			message = MESSAGE_LONG if m.long_message else MESSAGE_SHORT,
			buttons = m.buttons,
			icon = m.icon,
			default_button = m.default_button,
			help = m.help,
		},
	)
	p.box = box.handle
	return box
}

@(private = "file", rodata)
MESSAGEBOX_PROCS := yg.Controller_Procs {
	handle_event = proc(c: ^yg.Controller, ev: yg.App_Event) -> bool {
		p := (^Messagebox_Page)(c.data)
		data, ok := ev.data.(yg.View_Data)
		if !ok {
			return false
		}
		e := p.events
		switch data.id {
		case e.show:
			controls.dialog_show(p.demo.ui, rebuild_box(p))
		case e.buttons_changed, e.icon_changed, e.default_changed:
			pick, has := yg.payload_get(
				data.payload,
				controls.Combobox_Selection,
			)
			assert(has)
			m := yg.handle_edit(p.model)
			switch data.id {
			case e.buttons_changed:
				m.buttons = controls.Message_Box_Buttons(pick.index)
			case e.icon_changed:
				m.icon = controls.Message_Box_Icon(pick.index)
			case:
				m.default_button = pick.index + 1
			}
			yg.handle_commit(p.model)
		case e.help_toggle, e.long_toggle:
			m := yg.handle_edit(p.model)
			if data.id == e.help_toggle {
				m.help = !m.help
			} else {
				m.long_message = !m.long_message
			}
			yg.handle_commit(p.model)
		case p.result:
			if data.widget != p.box {
				return false
			}
			result, has := yg.payload_get(
				data.payload,
				controls.Message_Box_Result,
			)
			assert(has)
			m := yg.handle_get(p.model)
			if m.last_result != RESULT_NAMES[result] {
				yg.model_edit(m)
				m.last_result = RESULT_NAMES[result]
				yg.model_commit(m)
			}
		case:
			return false
		}
		return true
	},
	on_models_changed = proc(c: ^yg.Controller) {
		p := (^Messagebox_Page)(c.data)
		m := yg.handle_get(p.model)
		controls.checkbox_model_set_checked(p.help.model, m.help)
		controls.checkbox_model_set_checked(p.long.model, m.long_message)
		if box := yg.ui_widget(p.demo.ui, p.box);
		   box != nil && !page_is_active(p) {
			controls.dialog_close(p.demo.ui, box)
		}
		messagebox_status(p)
	},
}
