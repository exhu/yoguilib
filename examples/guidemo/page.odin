package main

import yg "../../yoguilib"

// A demo page. `build` fills the root widget of the page, pushes the page
// controller and returns the page state; `destroy` frees that state, after
// the `Ui` is destroyed.
Page :: struct {
	// Of `--page`.
	name:      string,
	// Of the root widget.
	root_name: string,
	// Tab caption and status bar title.
	tab:       string,
	title:     string,
	build:     proc(demo: ^Demo, index: int, root: ^yg.Widget) -> rawptr,
	destroy:   proc(demo: ^Demo, state: rawptr),
}

// In tab order.
@(rodata)
PAGES := [PAGE_COUNT]Page {
	{
		"layout",
		"layoutPainterPage",
		"Layout & Paint",
		"Layout",
		layout_page_build,
		layout_page_destroy,
	},
	{
		"textlabel",
		"textLabelPage",
		"TextLabel Demo",
		"TextLabel",
		textlabel_page_build,
		textlabel_page_destroy,
	},
	{
		"button",
		"buttonPage",
		"Hover (Ctrl)",
		"Hover Buttons",
		button_page_build,
		button_page_destroy,
	},
	{
		"button_system",
		"buttonSystemPage",
		"Hover (System)",
		"Hover System",
		button_system_page_build,
		button_system_page_destroy,
	},
	{
		"tabcontrol",
		"tabControlPage",
		"TabControl",
		"TabControl",
		tabcontrol_page_build,
		tabcontrol_page_destroy,
	},
	{
		"scrollbars",
		"scrollbarsPage",
		"Scrollbars",
		"Scrollbars",
		scrollbars_page_build,
		scrollbars_page_destroy,
	},
	{
		"virtlist",
		"virtListPage",
		"VirtList",
		"VirtList",
		virtlist_page_build,
		virtlist_page_destroy,
	},
	{
		"knob",
		"knobPage",
		"Knob (Lock)",
		"Knob",
		knob_page_build,
		knob_page_destroy,
	},
	{
		"simple_button",
		"simpleButtonPage",
		"Button",
		"Button",
		simple_button_page_build,
		simple_button_page_destroy,
	},
	{
		"canvas",
		"canvasPage",
		"Canvas",
		"Canvas",
		canvas_page_build,
		canvas_page_destroy,
	},
	{
		"gamepad",
		"gamepadPage",
		"Gamepad",
		"Gamepad",
		gamepad_page_build,
		gamepad_page_destroy,
	},
	{
		"video",
		"videoPage",
		"Video",
		"Video playback",
		video_page_build,
		video_page_destroy,
	},
	{
		"textedit",
		"textEditPage",
		"Text Edit",
		"Text Edit",
		textedit_page_build,
		textedit_page_destroy,
	},
	{
		"popupmenu",
		"popupMenuPage",
		"Popup Menu",
		"Popup Menu",
		popupmenu_page_build,
		popupmenu_page_destroy,
	},
	{
		"dialogs",
		"dialogsPage",
		"Dialogs",
		"Dialogs",
		dialogs_page_build,
		dialogs_page_destroy,
	},
	{
		"input_modes",
		"inputModesPage",
		"Input Modes",
		"Input Modes",
		input_modes_page_build,
		input_modes_page_destroy,
	},
	{
		"messagebox",
		"messageBoxPage",
		"Message Box",
		"Message Box",
		messagebox_page_build,
		messagebox_page_destroy,
	},
	{
		"filedialog",
		"fileDialogsPage",
		"File Dialogs",
		"File Dialogs",
		filedialog_page_build,
		filedialog_page_destroy,
	},
}

PAGE_COUNT :: 18

page_find :: proc(name: string) -> (index: int, ok: bool) {
	for page, i in PAGES {
		if page.name == name {
			return i, true
		}
	}
	return 0, false
}

// Embedded first in every page state, which so is a controller.
Page_Base :: struct {
	using controller: yg.Controller,
	demo:             ^Demo,
	index:            int,
}

// The state of a new page, freed with `page_free`.
page_new :: proc($T: typeid, demo: ^Demo, index: int) -> ^T {
	p := new(T, demo.allocator)
	p.data = p
	p.demo = demo
	p.index = index
	return p
}

// Pushes the page controller, waking it for commits of the shared demo model
// and of `slots`.
page_push :: proc(
	p: ^Page_Base,
	procs: ^yg.Controller_Procs,
	slots: ..yg.Model_Slot_Id,
) {
	p.procs = procs
	ui := p.demo.ui
	yg.ui_push_controller(ui, p)
	yg.model_watch_controller(&ui.models, p.demo.model.slot, p)
	for slot in slots {
		yg.model_watch_controller(&ui.models, slot, p)
	}
}

// Calls `update` after commits of the models of `slots`.
page_watch :: proc(
	demo: ^Demo,
	root: ^yg.Widget,
	update: proc(data: rawptr),
	data: rawptr,
	slots: ..yg.Model_Slot_Id,
) {
	for slot in slots {
		yg.model_watch_widget_view(
			&demo.ui.models,
			slot,
			root.handle,
			{update, data},
		)
	}
}

page_is_active :: proc(p: ^Page_Base) -> bool {
	return yg.handle_get(p.demo.model).page == p.index
}

page_free :: proc(demo: ^Demo, state: rawptr) {
	free(state, demo.allocator)
}
