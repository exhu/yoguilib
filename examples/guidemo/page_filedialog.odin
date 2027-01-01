package main

// File dialogs which open, save and select a directory. The page only logs
// the result.

import "core:fmt"
import "core:path/slashpath"
import "core:strings"

import yg "../../yoguilib"
import "../../yoguilib/controls"

Filedialog_Model :: struct {
	using model: yg.Model,
	new_folder:  bool,
	preview:     bool,
	// Borrowed from the page, as `directory`; safe to display.
	last_result: string,
	// Where the next dialog starts; empty is the home directory.
	directory:   string,
}

// Registered with the prefix "guidemo.filedialogs".
Filedialog_Events :: struct {
	open_file, save_file, select_directory: yg.Event_Id,
	new_folder_toggle, preview_toggle:      yg.Event_Id,
}

Filedialog_Page :: struct {
	using base:             Page_Base,
	events:                 Filedialog_Events,
	result:                 yg.Event_Id,
	model:                  yg.Model_Handle(Filedialog_Model),
	new_folder, preview:    yg.Model_Handle(controls.Checkbox_Model),
	log_label:              ^yg.Widget,
	// The dialog of the last button and its mode.
	dialog:                 yg.Widget_Handle,
	mode:                   controls.File_Dialog_Mode,
	pane:                   File_Preview_Pane,
	// Owned.
	last_result, directory: string,
}

@(private = "file")
ALL_PATTERNS := [1]string{"*"}
@(private = "file")
VIDEO_PATTERNS := [3]string{"*.mov", "*.webm", "*.mkv"}
@(private = "file")
VIDEO_SUFFIXES := [4]string{".mov", ".webm", ".mkv", ".mp4"}

// The file types of a dialog of `mode`, in the temporary allocator.
filedialog_filters :: proc(
	mode: controls.File_Dialog_Mode,
) -> []controls.File_Filter {
	all := controls.File_Filter{"All", ALL_PATTERNS[:]}
	video := controls.File_Filter{"Video containers", VIDEO_PATTERNS[:]}
	n := 0 if mode == .Select_Directory else 2
	filters := make([]controls.File_Filter, n, context.temp_allocator)
	if n > 0 {
		filters[0] = video if mode == .Save_File else all
		filters[1] = all if mode == .Save_File else video
	}
	return filters
}

// The status text of a result, in the temporary allocator.
filedialog_result_text :: proc(
	mode: controls.File_Dialog_Mode,
	result: controls.File_Dialog_Result,
) -> string {
	names := [controls.File_Dialog_Mode]string {
		.Open_File        = "Open file",
		.Save_File        = "Save file",
		.Select_Directory = "Select directory",
	}
	if !result.accepted {
		return fmt.tprintf("%s: cancelled", names[mode])
	}
	text := fmt.tprintf("%s: %s", names[mode], safe_text(result.path))
	filters := filedialog_filters(mode)
	if result.filter_index >= len(filters) {
		return text
	}
	f := filters[result.filter_index]
	return fmt.tprintf(
		"%s\nFile type: %s (%s)",
		text,
		f.name,
		strings.join(f.patterns, ";", context.temp_allocator),
	)
}

filedialog_page_build :: proc(
	demo: ^Demo,
	index: int,
	root: ^yg.Widget,
) -> rawptr {
	p := page_new(Filedialog_Page, demo, index)
	ui := demo.ui
	yg.event_set_register(ui, &p.events, "guidemo.filedialogs")
	p.result = controls.file_dialog_events(ui).result.id
	p.model = yg.model_create_shared(&ui.models, Filedialog_Model)
	m := p.model.model
	m.new_folder, m.preview = true, true
	m.last_result = "none"
	p.new_folder = yg.model_create_shared(
		&ui.models,
		controls.Checkbox_Model,
	)
	p.preview = yg.model_create_shared(&ui.models, controls.Checkbox_Model)
	p.new_folder.model.checked = true
	p.preview.model.checked = true

	build_options(p, root)
	log := section_card(
		root,
		"fileDialogsLogCard",
		"fileDialogsLogCardTitle",
		{655, 68, 605, 180},
		"Last result",
	)
	p.log_label = info_label(
		log,
		"fileDialogsLogLabel",
		{16, 40, 573, 126},
		m.last_result,
		BODY_TEXT,
	)
	keys := section_card(
		root,
		"fileDialogsKeysCard",
		"fileDialogsKeysCardTitle",
		{20, 268, 1240, 180},
		"Keys in the dialogs",
	)
	info_label(
		keys,
		"fileDialogsHint",
		{16, 40, 1208, 130},
		"- Arrows, PgUp / PgDn and Home / End move the selection; letters " +
		"jump to a name.\n" +
		"- Enter opens a directory or accepts a file, like a double " +
		"click; Backspace goes to the parent directory.\n" +
		"- Enter in the path field goes to that directory and leaves the " +
		"dialog open.\n" +
		"- Ctrl+H shows or hides hidden files; a click on a column header " +
		"sorts, a second one reverses.\n" +
		"- Hold Alt to underline the letters that press or focus the " +
		"controls; Tab / Shift+Tab move the focus.\n" +
		"- Saving adds the first suffix of the file type if the name has " +
		"none of them, and asks before an existing file is replaced.\n" +
		"- Esc cancels.",
	)

	page_watch(demo, root, filedialog_update, p, m.slot)
	page_push(p, &FILEDIALOG_PROCS, m.slot)
	filedialog_status(p)
	return p
}

filedialog_page_destroy :: proc(demo: ^Demo, state: rawptr) {
	p := (^Filedialog_Page)(state)
	delete(p.last_result, demo.allocator)
	delete(p.directory, demo.allocator)
	free(p, demo.allocator)
}

@(private = "file")
build_options :: proc(p: ^Filedialog_Page, root: ^yg.Widget) {
	card := section_card(
		root,
		"fileDialogsOptionsCard",
		"fileDialogsOptionsCardTitle",
		{20, 68, 605, 180},
		"1. File dialogs",
	)
	row := yg.widget_make(
		card.ui,
		card,
		{
			name = "fileDialogsButtons",
			rect = {16, 44, 573, 34},
			flex = yg.Flex_Container{gap = 12},
		},
	)
	button :: proc(
		row: ^yg.Widget,
		name, caption: string,
		action: yg.Event_Id,
	) {
		controls.button(
			row.ui,
			row,
			{
				name = name,
				text = caption,
				rect = {0, 0, 150, 34},
				width = yg.Dimension{},
				min_width = 150,
				height = yg.Dimension{34, .Fixed},
				action = action,
			},
		)
	}
	e := p.events
	button(row, "fileDialogsOpenBtn", "Open file...", e.open_file)
	button(row, "fileDialogsSaveBtn", "Save file...", e.save_file)
	button(
		row,
		"fileDialogsDirectoryBtn",
		"Select directory...",
		e.select_directory,
	)
	controls.checkbox(
		p.demo.ui,
		card,
		{
			name = "fileDialogsNewFolderCb",
			text = "New folder button",
			model = p.new_folder.model,
			action = e.new_folder_toggle,
			rect = {16, 92, 180, 28},
		},
	)
	controls.checkbox(
		p.demo.ui,
		card,
		{
			name = "fileDialogsPreviewCb",
			text = "Preview pane",
			model = p.preview.model,
			action = e.preview_toggle,
			rect = {204, 92, 180, 28},
		},
	)
	info_label(
		card,
		"fileDialogsNote",
		{16, 134, 573, 36},
		"Saving only logs the chosen path: this page writes no files. " +
		"\"New folder\" in a dialog does create a folder.",
	)
}

@(private = "file")
filedialog_update :: proc(data: rawptr) {
	p := (^Filedialog_Page)(data)
	yg.widget_update_caption(
		p.log_label,
		yg.handle_get(p.model).last_result,
	)
}

@(private = "file")
filedialog_status :: proc(p: ^Filedialog_Page) {
	demo_page_status(
		p.demo,
		p.index,
		fmt.tprintf("Last result: %s", yg.handle_get(p.model).last_result),
	)
}

@(private = "file")
release_dialog :: proc(p: ^Filedialog_Page) {
	if w := yg.ui_widget(p.demo.ui, p.dialog); w != nil {
		yg.ui_release_widget(p.demo.ui, w)
	}
	p.dialog = {}
	file_preview_release(&p.pane)
}

@(private = "file")
show_dialog :: proc(
	p: ^Filedialog_Page,
	mode: controls.File_Dialog_Mode,
	file_name: string,
) {
	release_dialog(p)
	ui := p.demo.ui
	m := yg.handle_get(p.model)
	icons := [1]controls.File_Type_Icon {
		{VIDEO_SUFFIXES[:], controls.VIDEO_FILE_ICON},
	}
	preview: controls.File_Preview
	if m.preview {
		preview = file_preview(&p.pane)
	}
	dialog := controls.file_dialog(
		ui,
		yg.ui_layer(ui, .Dialog),
		{
			name = "demoFileDialog",
			mode = mode,
			filters = filedialog_filters(mode),
			type_icons = icons[:],
			new_folder = m.new_folder,
			preview = preview,
		},
	)
	p.dialog = dialog.handle
	p.mode = mode
	controls.file_dialog_show(ui, dialog, m.directory, file_name)
}

@(private = "file")
log_result :: proc(
	p: ^Filedialog_Page,
	result: controls.File_Dialog_Result,
) {
	text := filedialog_result_text(p.mode, result)
	m := yg.handle_get(p.model)
	directory := m.directory
	if result.accepted {
		directory =
			result.path if p.mode == .Select_Directory else slashpath.dir(
				result.path,
				context.temp_allocator,
			)
	}
	if m.last_result == text && m.directory == directory {
		return
	}
	allocator := p.demo.allocator
	yg.model_edit(m)
	owned_set(&p.directory, directory, allocator)
	owned_set(&p.last_result, text, allocator)
	m.directory, m.last_result = p.directory, p.last_result
	yg.model_commit(m)
}

@(private = "file", rodata)
FILEDIALOG_PROCS := yg.Controller_Procs {
	on_pop = proc(c: ^yg.Controller) {
		// the texture of the preview
		file_preview_release(&(^Filedialog_Page)(c.data).pane)
	},
	handle_event = proc(c: ^yg.Controller, ev: yg.App_Event) -> bool {
		p := (^Filedialog_Page)(c.data)
		data, ok := ev.data.(yg.View_Data)
		if !ok {
			return false
		}
		e := p.events
		switch data.id {
		case e.open_file:
			show_dialog(p, .Open_File, "")
		case e.save_file:
			show_dialog(p, .Save_File, "untitled")
		case e.select_directory:
			show_dialog(p, .Select_Directory, "")
		case e.new_folder_toggle, e.preview_toggle:
			m := yg.handle_edit(p.model)
			if data.id == e.new_folder_toggle {
				m.new_folder = !m.new_folder
			} else {
				m.preview = !m.preview
			}
			yg.handle_commit(p.model)
		case p.result:
			if data.widget != p.dialog {
				return false
			}
			result, has := yg.payload_get(
				data.payload,
				controls.File_Dialog_Result,
			)
			assert(has)
			log_result(p, result)
		case:
			return false
		}
		return true
	},
	on_models_changed = proc(c: ^yg.Controller) {
		p := (^Filedialog_Page)(c.data)
		m := yg.handle_get(p.model)
		controls.checkbox_model_set_checked(
			p.new_folder.model,
			m.new_folder,
		)
		controls.checkbox_model_set_checked(p.preview.model, m.preview)
		if !page_is_active(p) {
			release_dialog(p)
		}
		filedialog_status(p)
	},
}
