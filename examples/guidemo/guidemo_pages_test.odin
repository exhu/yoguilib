package main

// The pages which open dialogs, menus and message boxes, the lists and the
// text edits.

import "core:os"
import "core:strings"
import "core:testing"
import "core:time"

import yg "../../yoguilib"
import "../../yoguilib/controls"

// Presses the button `name` below `parent`.
@(private = "file")
click :: proc(
	t: ^testing.T,
	f: ^Fixture,
	parent: ^yg.Widget,
	name: string,
	loc := #caller_location,
) {
	w := yg.widget_find(parent, name)
	if !testing.expect(t, w != nil, name, loc = loc) {
		return
	}
	testing.expect(t, w.press_action != nil, name, loc = loc)
	yg.ui_pass_view_event(&f.ui, w, w.press_action.event)
	step(f)
}

@(private = "file")
dialog_layer :: proc(f: ^Fixture) -> ^yg.Widget {
	return yg.ui_layer(&f.ui, .Dialog)
}

@(test)
test_virtlist :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "virtlist")
	defer teardown(&f)
	p := state(&f, Virtlist_Page, "virtlist")
	e := &p.events

	testing.expect_value(t, len(p.v_items), V_LIST_COUNT)
	testing.expect_value(t, len(p.h_items), H_LIST_COUNT)
	send(&f, e.insert_above)
	send(&f, e.insert_here)
	testing.expect_value(t, len(p.v_items), V_LIST_COUNT + 2)
	send(&f, e.remove_here)
	testing.expect_value(t, len(p.v_items), V_LIST_COUNT + 1)
	send(&f, e.expand_row)
	send(&f, e.horiz_insert)
	testing.expect_value(t, len(p.h_items), H_LIST_COUNT + 1)
	send(&f, e.horiz_resize)
	send(&f, e.horiz_remove)
	testing.expect_value(t, len(p.h_items), H_LIST_COUNT)
	send(&f, e.horiz_narrow)
	testing.expect_value(t, yg.handle_get(p.model).h_width, 513)
	testing.expect_value(t, p.h_root.rect.width, 513)
	send(&f, e.horiz_widen)
	send(&f, e.horiz_reset)
	testing.expect_value(t, p.h_root.rect.width, H_VIEWPORT_WIDTH)
	send(&f, e.toggle_count)
	testing.expect(t, len(p.v_items) != V_LIST_COUNT + 1)
	send(&f, e.toggle_count)
	send(&f, e.jump_5000)

	// the animation stops with the page
	demo_select_page(&f.demo, 0)
	step(&f)
	testing.expect_value(t, p.anim_timer, yg.INVALID_TIMER_ID)
}

@(test)
test_textedit :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "textedit")
	defer teardown(&f)
	p := state(&f, Textedit_Page, "textedit")
	e := &p.events
	m := yg.handle_get(p.model)
	edit :: proc(
		f: ^Fixture,
		def: yg.View_Event(yg.Text_Edit_Payload),
		text: string,
		cursor: int,
	) {
		send_value(
			f,
			def,
			yg.Text_Edit_Payload{text, cursor, cursor, cursor},
		)
	}
	text :: proc(p: ^Textedit_Page, field: Textedit_Field) -> string {
		return yg.handle_get(p.texts[field]).text
	}

	edit(&f, e.any_edited, "abc", 2)
	testing.expect_value(t, text(p, .Any), "abc")
	testing.expect_value(t, m.accepted, 1)
	edit(&f, e.timecode_edited, "01:02.5", 7)
	edit(&f, e.timecode_edited, "01:x2", 3)
	testing.expect_value(t, text(p, .Timecode), "01:02.5")
	testing.expect_value(t, m.rejected, 1)
	testing.expect_value(t, m.accepted, 2)
	testing.expect_value(t, m.last_event, `timecode: rejected "01:x2"`)
	edit(&f, e.file_name_edited, "a/b:c*.mp4", 6)
	testing.expect_value(t, text(p, .File_Name), "abc.mp4")
	testing.expect_value(t, yg.handle_get(p.texts[.File_Name]).cursor, 3)
	testing.expect_value(
		t,
		m.last_event,
		`file name: stripped to "abc.mp4"`,
	)
	edit(&f, e.file_name_edited, "ok.txt", 2)
	testing.expect_value(t, m.last_event, `file name: accepted "ok.txt"`)
	edit(&f, e.clipboard_edited, "pasted", 6)
	testing.expect_value(t, text(p, .Clipboard), "pasted")
	testing.expect_value(t, m.accepted, 5)

	send_value(&f, e.any_selection, yg.Text_Selection{1, 1, 3})
	testing.expect_value(
		t,
		p.values[.Any].text.caption,
		"Model text: \"abc\"\ncursor 1 | sel 1..3",
	)
	testing.expect(t, status_has(&f, "Accepted: 5 | Rejected: 1"))
}

@(test)
test_popupmenu :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "popupmenu")
	defer teardown(&f)
	p := state(&f, Popupmenu_Page, "popupmenu")
	e := &p.events
	m := yg.handle_get(p.model)
	open :: proc(f: ^Fixture, id: yg.Event_Id) {
		send_value(
			f,
			yg.View_Event(yg.Mouse_Event_Value){id = id},
			yg.Mouse_Event_Value{button = 3, window = {100, 100}},
		)
	}

	for area in ([?]yg.Event_Id{e.edit_area_down, e.file_area_down}) {
		open(&f, area)
		menu := controls.popup_menu_current(&f.ui)
		testing.expect(t, menu != nil)
		testing.expect(t, len(controls.popup_menu_items(menu)) > 0)
		controls.popup_menu_close(&f.ui)
		step(&f)
		testing.expect(t, controls.popup_menu_current(&f.ui) == nil)
	}
	testing.expect(t, status_has(&f, "closed"))

	open(&f, e.edit_area_down)
	send_value(&f, e.edit_action, controls.Menu_Action{1})
	testing.expect(t, status_has(&f, "copy"))
	testing.expect_value(t, m.activations, 1)

	send(&f, p.commands.word_wrap.id)
	testing.expect(t, m.word_wrap)
	send(&f, e.clipboard_toggle)
	testing.expect(t, !m.clipboard_has_text)

	// leaving the page closes its menu
	open(&f, e.file_area_down)
	demo_select_page(&f.demo, 0)
	step(&f)
	testing.expect(t, controls.popup_menu_current(&f.ui) == nil)
}

@(test)
test_dialogs :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "dialogs")
	defer teardown(&f)
	p := state(&f, Dialogs_Page, "dialogs")
	e := &p.events
	m := yg.handle_get(p.model)
	top :: proc(f: ^Fixture) -> ^yg.Widget {
		return controls.dialog_active(&f.ui)
	}
	escape :: proc(f: ^Fixture, p: ^Dialogs_Page) {
		yg.ui_pass_view_event(&f.ui, top(f), p.cancel)
		step(f)
	}

	testing.expect(t, top(&f) == nil)
	send(&f, e.open_export)
	testing.expect(t, top(&f) == p.export_card)
	testing.expect_value(t, m.last_event, "A: opened")
	click(t, &f, p.export_card, "dialogsChooseFileBtn")
	testing.expect(t, top(&f) == p.file_card)
	click(t, &f, p.file_card, "dialogsUseFileBtn")
	testing.expect(t, top(&f) == p.export_card)
	testing.expect_value(t, m.file_name, DIALOGS_FILE_NAME)
	send(&f, e.close)
	testing.expect(t, top(&f) == nil)

	// Esc closes the top dialog only
	send(&f, e.open_export)
	send(&f, e.open_file)
	escape(&f, p)
	testing.expect(t, top(&f) == p.export_card)
	escape(&f, p)
	testing.expect(t, top(&f) == nil)
	testing.expect(t, !yg.handle_get(f.demo.model).quit)

	send(&f, e.open_export)
	send(&f, e.backdrop_toggle)
	send(&f, p.backdrop_down)
	testing.expect(t, top(&f) == p.export_card)
	send(&f, e.backdrop_toggle)
	send(&f, p.backdrop_down)
	testing.expect(t, top(&f) == nil)

	send(&f, e.keep_toggle)
	testing.expect(t, m.keep_subtitles)
	send_value(&f, e.title_edited, yg.Text_Edit_Payload{"Title", 5, 5, 5})
	testing.expect_value(t, m.title, "Title")

	// leaving the page closes its dialogs
	send(&f, e.open_export)
	send(&f, e.open_file)
	demo_select_page(&f.demo, 0)
	step(&f)
	testing.expect(t, top(&f) == nil)
}

@(test)
test_messagebox :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "messagebox")
	defer teardown(&f)
	p := state(&f, Messagebox_Page, "messagebox")
	e := &p.events
	m := yg.handle_get(p.model)

	send_value(
		&f,
		yg.View_Event(controls.Combobox_Selection){id = e.buttons_changed},
		controls.Combobox_Selection {
			int(controls.Message_Box_Buttons.Ok_Cancel),
		},
	)
	send_value(
		&f,
		yg.View_Event(controls.Combobox_Selection){id = e.default_changed},
		controls.Combobox_Selection{1},
	)
	send(&f, e.help_toggle)
	send(&f, e.long_toggle)
	testing.expect_value(t, m.buttons, controls.Message_Box_Buttons.Ok_Cancel)
	testing.expect_value(t, m.default_button, 2)
	testing.expect(t, m.help && m.long_message)

	send(&f, e.show)
	box := controls.dialog_active(&f.ui)
	testing.expect(t, box != nil && box.name == "demoMessageBox")
	// help is logged and leaves the box open
	click(t, &f, box, "help")
	testing.expect_value(t, m.last_result, "help")
	testing.expect(t, controls.dialog_active(&f.ui) == box)
	click(t, &f, box, "cancel")
	testing.expect_value(t, m.last_result, "cancel")
	testing.expect(t, controls.dialog_active(&f.ui) == nil)
	testing.expect_value(
		t,
		p.log_label.text.caption,
		"Last result: cancel",
	)

	// every button set
	for set in controls.Message_Box_Buttons {
		yg.model_edit(m)
		m.buttons = set
		yg.model_commit(m)
		send(&f, e.show)
		testing.expect(t, controls.dialog_active(&f.ui) != nil)
		demo_select_page(&f.demo, 0)
		step(&f)
		testing.expect(t, controls.dialog_active(&f.ui) == nil)
		demo_select_page(&f.demo, p.index)
		step(&f)
	}
}

@(test)
test_filedialog :: proc(t: ^testing.T) {
	root, root_err := os.temp_directory(context.temp_allocator)
	testing.expect_value(t, root_err, nil)
	dir, err := os.make_directory_temp(
		root,
		"guidemo_filedialog_*",
		context.allocator,
	)
	if !testing.expect_value(t, err, nil) {
		return
	}
	// not in the temp allocator, which the steps empty
	defer delete(dir)
	defer os.remove_all(dir)

	f: Fixture
	setup(&f, "filedialog")
	defer teardown(&f)
	p := state(&f, Filedialog_Page, "filedialog")
	e := &p.events
	m := yg.handle_get(p.model)
	owned_set(&p.directory, dir, f.demo.allocator)
	m.directory = p.directory

	send(&f, e.new_folder_toggle)
	send(&f, e.preview_toggle)
	testing.expect(t, !m.new_folder && !m.preview)
	send(&f, e.open_file)
	box := controls.dialog_active(&f.ui)
	testing.expect(t, box != nil)
	testing.expect(
		t,
		yg.widget_find(box, "preview") == nil,
	)
	testing.expect(
		t,
		yg.widget_find(box, "new_folder") == nil,
	)
	click(t, &f, box, "cancel")
	testing.expect(t, controls.dialog_active(&f.ui) == nil)
	testing.expect_value(t, m.last_result, "Open file: cancelled")

	send(&f, e.save_file)
	click(t, &f, dialog_layer(&f), "cancel")
	testing.expect_value(t, m.last_result, "Save file: cancelled")

	send(&f, e.preview_toggle)
	send(&f, e.select_directory)
	box = controls.dialog_active(&f.ui)
	testing.expect(t, yg.widget_find(box, "preview") != nil)
	// accepts once the directory was read by its thread
	click(t, &f, box, "accept")
	start := time.tick_now()
	for controls.dialog_active(&f.ui) != nil &&
	    time.tick_since(start) < 10 * time.Second {
		time.sleep(time.Millisecond)
		step(&f)
	}
	testing.expect(t, controls.dialog_active(&f.ui) == nil)
	testing.expectf(
		t,
		m.last_result == filedialog_expected(dir),
		"%q in %q",
		m.last_result,
		dir,
	)

	// leaving the page closes the dialog
	send(&f, e.open_file)
	demo_select_page(&f.demo, 0)
	step(&f)
	testing.expect(t, controls.dialog_active(&f.ui) == nil)
}

@(private = "file")
filedialog_expected :: proc(dir: string) -> string {
	return strings.concatenate(
		{"Select directory: ", dir},
		context.temp_allocator,
	)
}
