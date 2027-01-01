package main

// Nested modal dialogs with access keys and a default button.

import "core:fmt"
import "core:strings"

import yg "../../yoguilib"
import "../../yoguilib/controls"

Dialogs_Model :: struct {
	using model:     yg.Model,
	// Borrowed from the page, as `title`.
	last_event:      string,
	// Empty until one is chosen.
	file_name:       string,
	title:           string,
	keep_subtitles:  bool,
	// A click beside the dialogs closes the top one.
	backdrop_closes: bool,
}

// Registered with the prefix "guidemo.dialogs".
Dialogs_Events :: struct {
	open_export, backdrop_toggle: yg.Event_Id,
	open_file, choose_file:       yg.Event_Id,
	close:                        yg.Event_Id,
	title_edited:                 yg.View_Event(yg.Text_Edit_Payload),
	keep_toggle:                  yg.Event_Id,
	check_audio, check_video:     yg.Event_Id,
}

DIALOGS_FILE_NAME :: "clip-001.mp4"

Dialogs_Page :: struct {
	using base:             Page_Base,
	events:                 Dialogs_Events,
	cancel, backdrop_down:  yg.Event_Id,
	model:                  yg.Model_Handle(Dialogs_Model),
	title_text:             yg.Model_Handle(yg.Text_Edit_Model),
	keep:                   yg.Model_Handle(controls.Checkbox_Model),
	log_label, file_label:  ^yg.Widget,
	export_card, file_card: ^yg.Widget,
	// Owned.
	last_event, title:      string,
}

dialogs_page_build :: proc(
	demo: ^Demo,
	index: int,
	root: ^yg.Widget,
) -> rawptr {
	p := page_new(Dialogs_Page, demo, index)
	ui := demo.ui
	yg.event_set_register(ui, &p.events, "guidemo.dialogs")
	p.cancel = controls.dialog_events(ui).cancel
	p.backdrop_down = controls.layer_events(ui).dialog_backdrop_down
	p.model = yg.model_create_shared(&ui.models, Dialogs_Model)
	m := p.model.model
	owned_set(&p.title, "My clip", demo.allocator)
	m.title = p.title
	m.last_event = "none"
	m.backdrop_closes = true
	p.title_text = yg.model_create_shared(&ui.models, yg.Text_Edit_Model)
	sync_title(p)
	p.keep = yg.model_create_shared(&ui.models, controls.Checkbox_Model)

	build_open_section(p, root)
	log := section_card(
		root,
		"dialogsLogCard",
		"dialogsLogCardTitle",
		{655, 68, 605, 360},
		"Events",
	)
	p.log_label = info_label(
		log,
		"dialogsLogLabel",
		{16, 38, 570, 80},
		dialogs_log(p),
	)
	build_export_dialog(p)
	build_file_dialog(p)

	page_watch(demo, root, dialogs_update, p, m.slot)
	page_push(p, &DIALOGS_PROCS, m.slot)
	dialogs_status(p)
	return p
}

dialogs_page_destroy :: proc(demo: ^Demo, state: rawptr) {
	p := (^Dialogs_Page)(state)
	delete(p.last_event, demo.allocator)
	delete(p.title, demo.allocator)
	free(p, demo.allocator)
}

@(private = "file")
build_open_section :: proc(p: ^Dialogs_Page, root: ^yg.Widget) {
	card := section_card(
		root,
		"dialogsOpenCard",
		"dialogsOpenCardTitle",
		{20, 68, 605, 360},
		"1. Nested dialogs (one visible at a time)",
	)
	action_button(
		card,
		"dialogsOpenExportBtn",
		"Export settings...",
		{16, 40, 190, 34},
		p.events.open_export,
	)
	action_button(
		card,
		"dialogsBackdropToggleBtn",
		"Toggle backdrop click",
		{222, 40, 190, 34},
		p.events.backdrop_toggle,
	)
	info_label(
		card,
		"dialogsHint",
		{16, 90, 570, 256},
		"- \"Export settings...\" opens dialog A; its \"Choose file " +
		"name...\"\n" +
		"  opens dialog B, which hides A and restates the context.\n" +
		"- Closing B (Close, Esc, \"Use\" or the backdrop) shows A again.\n" +
		"- Esc or Close closes the top dialog only.\n" +
		"- A backdrop click closes the top dialog or is ignored\n" +
		"  (\"Toggle backdrop click\"); it never reaches the page.\n" +
		"- Tab / Shift+Tab move focus inside the visible dialog.\n" +
		"- Enter presses the default button \"Use\" of dialog B.\n" +
		"- Hold Alt in a dialog to underline the access keys. In A, Alt+T\n" +
		"  focuses the title, Alt+K toggles the checkbox, Alt+F presses\n" +
		"  \"Choose file name...\"; Alt+C moves between the two \"Check\"\n" +
		"  buttons that share it. In B, Alt+U presses \"Use\".",
	)
}

// A full width line of text in a dialog card.
@(private = "file")
body_label :: proc(
	card: ^yg.Widget,
	name, caption: string,
) -> ^yg.Widget {
	width := card.rect.width - 32
	return yg.widget_make(
		card.ui,
		card,
		{
			name = name,
			rect = {0, 0, width, 20},
			size = yg.Size{width = {1, .Fraction}, min_width = 1},
			text = txt(caption, BODY_TEXT, 14, multiline = true),
		},
	)
}

@(private = "file")
dialog_row :: proc(
	card: ^yg.Widget,
	name: string,
	height: f32,
	justify: yg.Justify_Content,
) -> ^yg.Widget {
	return yg.widget_make(
		card.ui,
		card,
		{
			name = name,
			rect = {0, 0, card.rect.width - 32, height},
			size = yg.Size {
				width = {1, .Fraction},
				height = {height, .Fixed},
			},
			flex = yg.Flex_Container {
				gap = 10,
				justify = justify,
				align = .Center,
			},
		},
	)
}

@(private = "file")
build_export_dialog :: proc(p: ^Dialogs_Page) {
	ui := p.demo.ui
	card := controls.dialog_card(
		ui,
		yg.ui_layer(ui, .Dialog),
		{name = "dialogsExportCard", width = 520, height = 270},
	)
	p.export_card = card
	controls.dialog_header(
		ui,
		card,
		{
			name = "dialogsExportHeader",
			title = "Export settings",
			close = p.events.close,
		},
	)
	body_label(
		card,
		"dialogsExportText",
		"Export the trimmed clip with the current settings.",
	)
	p.file_label = body_label(card, "dialogsExportFile", export_file_text(p))

	title_row := dialog_row(card, "dialogsTitleRow", 32, .Start)
	caption := yg.widget_make(
		ui,
		title_row,
		{
			name = "dialogsTitleLabel",
			size = yg.Size{},
			text = txt("Title", BODY_TEXT, 14),
		},
	)
	field := controls.text_input(
		ui,
		title_row,
		{
			name = "dialogsTitleEdit",
			model = p.title_text.model,
			edited = p.events.title_edited.id,
			rect = {0, 0, 420, 32},
			width = yg.Dimension{1, .Fraction},
			height = yg.Dimension{32, .Fixed},
		},
	)
	yg.widget_add_access_key(
		caption,
		{key = 't', action = .Focus, target = field.handle},
	)

	keep_row := dialog_row(card, "dialogsKeepRow", 28, .Start)
	controls.checkbox(
		ui,
		keep_row,
		{
			name = "dialogsKeepCb",
			text = "Keep subtitles",
			model = p.keep.model,
			action = p.events.keep_toggle,
			access_key = 'k',
			rect = {0, 0, 150, 28},
		},
	)

	row := dialog_row(card, "dialogsExportButtons", 34, .End)
	check_button(
		row,
		"dialogsCheckAudioBtn",
		"Check audio",
		p.events.check_audio,
	)
	check_button(
		row,
		"dialogsCheckVideoBtn",
		"Check video",
		p.events.check_video,
	)
	controls.button(
		ui,
		row,
		{
			name = "dialogsChooseFileBtn",
			text = "Choose file name...",
			rect = {0, 0, 190, 34},
			size = yg.size_fixed(190, 34),
			action = p.events.open_file,
			access_key = 'f',
		},
	)
	controls.resize_grip(
		ui,
		card,
		{name = "dialogsExportResizeGrip", min_size = {420, 240}},
	)
}

@(private = "file")
check_button :: proc(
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
			rect = {0, 0, 110, 34},
			width = yg.Dimension{},
			min_width = 110,
			height = yg.Dimension{34, .Fixed},
			action = action,
			access_key = 'c',
		},
	)
}

@(private = "file")
build_file_dialog :: proc(p: ^Dialogs_Page) {
	ui := p.demo.ui
	card := controls.dialog_card(
		ui,
		yg.ui_layer(ui, .Dialog),
		{name = "dialogsFileCard", width = 520, height = 200},
	)
	p.file_card = card
	controls.dialog_header(
		ui,
		card,
		{
			name = "dialogsFileHeader",
			title = "Export: file name",
			close = p.events.close,
		},
	)
	body_label(
		card,
		"dialogsFileText",
		"Select file name to store the exported video as...",
	)
	row := dialog_row(card, "dialogsFileButtons", 34, .End)
	controls.button(
		ui,
		row,
		{
			name = "dialogsUseFileBtn",
			text = "Use " + DIALOGS_FILE_NAME,
			rect = {0, 0, 190, 34},
			size = yg.size_fixed(190, 34),
			action = p.events.choose_file,
			default_button = true,
			access_key = 'u',
		},
	)
}

@(private = "file")
file_name_text :: proc(name: string) -> string {
	return name if name != "" else "(not selected)"
}

@(private = "file")
backdrop_mode_text :: proc(closes: bool) -> string {
	return "closes the top dialog" if closes else "ignored"
}

@(private = "file")
export_file_text :: proc(p: ^Dialogs_Page) -> string {
	return fmt.tprintf(
		"Output file: %s",
		file_name_text(yg.handle_get(p.model).file_name),
	)
}

@(private = "file")
dialogs_log :: proc(p: ^Dialogs_Page) -> string {
	m := yg.handle_get(p.model)
	return fmt.tprintf(
		"Last event: %s\nBackdrop click: %s\nFile name: %s",
		m.last_event,
		backdrop_mode_text(m.backdrop_closes),
		file_name_text(m.file_name),
	)
}

@(private = "file")
dialogs_update :: proc(data: rawptr) {
	p := (^Dialogs_Page)(data)
	yg.widget_update_caption(p.log_label, dialogs_log(p))
	yg.widget_update_caption(p.file_label, export_file_text(p))
}

@(private = "file")
dialogs_status :: proc(p: ^Dialogs_Page) {
	m := yg.handle_get(p.model)
	demo_page_status(
		p.demo,
		p.index,
		fmt.tprintf(
			"Last: %s | Backdrop click: %s",
			m.last_event,
			backdrop_mode_text(m.backdrop_closes),
		),
	)
}

@(private = "file")
sync_title :: proc(p: ^Dialogs_Page) {
	title := yg.handle_get(p.model).title
	t := yg.handle_get(p.title_text)
	if t.text == title {
		return
	}
	yg.model_edit(t)
	t.text = title
	t.cursor, t.sel_start, t.sel_end = len(title), len(title), len(title)
	yg.model_commit(t)
}

@(private = "file")
log_event :: proc(p: ^Dialogs_Page, parts: ..string) {
	owned_set(
		&p.last_event,
		strings.concatenate(parts, context.temp_allocator),
		p.demo.allocator,
	)
	m := yg.handle_edit(p.model)
	m.last_event = p.last_event
	yg.handle_commit(p.model)
}

@(private = "file")
owns_top_dialog :: proc(p: ^Dialogs_Page) -> bool {
	top := controls.dialog_active(p.demo.ui)
	return top != nil && (top == p.export_card || top == p.file_card)
}

@(private = "file")
dialog_letter :: proc(p: ^Dialogs_Page, dialog: ^yg.Widget) -> string {
	return "A" if dialog == p.export_card else "B"
}

@(private = "file")
shown_suffix :: proc(p: ^Dialogs_Page) -> string {
	top := controls.dialog_active(p.demo.ui)
	return ", A shown" if top == p.export_card else ""
}

@(private = "file")
close_top :: proc(p: ^Dialogs_Page, how: string) {
	if !owns_top_dialog(p) {
		return
	}
	top := controls.dialog_active(p.demo.ui)
	controls.dialog_close(p.demo.ui, top)
	log_event(
		p,
		dialog_letter(p, top),
		": closed by ",
		how,
		shown_suffix(p),
	)
}

@(private = "file", rodata)
DIALOGS_PROCS := yg.Controller_Procs {
	handle_event = proc(c: ^yg.Controller, ev: yg.App_Event) -> bool {
		p := (^Dialogs_Page)(c.data)
		data, ok := ev.data.(yg.View_Data)
		if !ok {
			return false
		}
		ui := p.demo.ui
		e := &p.events
		switch data.id {
		case e.open_export:
			controls.dialog_show(ui, p.export_card)
			log_event(p, "A: opened")
		case e.open_file:
			controls.dialog_show(ui, p.file_card)
			log_event(p, "B: opened (A hidden)")
		case e.choose_file:
			controls.dialog_close(ui, p.file_card)
			suffix := shown_suffix(p)
			m := yg.handle_edit(p.model)
			m.file_name = DIALOGS_FILE_NAME
			yg.handle_commit(p.model)
			log_event(p, "B: chose ", DIALOGS_FILE_NAME, suffix)
		case e.close:
			close_top(p, "Close")
		case p.cancel:
			from := yg.ui_widget(ui, data.widget)
			if from == nil ||
			   (from != p.export_card && from != p.file_card) {
				return false
			}
			close_top(p, "Esc")
		case p.backdrop_down:
			if !owns_top_dialog(p) {
				return false
			}
			if yg.handle_get(p.model).backdrop_closes {
				close_top(p, "backdrop")
			} else {
				top := controls.dialog_active(ui)
				log_event(p, dialog_letter(p, top), ": backdrop ignored")
			}
		case e.backdrop_toggle:
			m := yg.handle_edit(p.model)
			m.backdrop_closes = !m.backdrop_closes
			closes := m.backdrop_closes
			yg.handle_commit(p.model)
			log_event(
				p,
				"backdrop click ",
				"closes" if closes else "ignored",
			)
		case e.title_edited.id:
			text := yg.view_event_payload(e.title_edited, ev).text
			owned_set(&p.title, text, p.demo.allocator)
			m := yg.handle_edit(p.model)
			m.title = p.title
			yg.handle_commit(p.model)
			log_event(p, "A: title \"", p.title, "\"")
		case e.keep_toggle:
			m := yg.handle_edit(p.model)
			m.keep_subtitles = !m.keep_subtitles
			keep := m.keep_subtitles
			yg.handle_commit(p.model)
			log_event(p, "A: keep subtitles ", "on" if keep else "off")
		case e.check_audio:
			log_event(p, "A: check audio")
		case e.check_video:
			log_event(p, "A: check video")
		case:
			return false
		}
		return true
	},
	on_models_changed = proc(c: ^yg.Controller) {
		p := (^Dialogs_Page)(c.data)
		sync_title(p)
		controls.checkbox_model_set_checked(
			p.keep.model,
			yg.handle_get(p.model).keep_subtitles,
		)
		if !page_is_active(p) {
			controls.dialog_close(p.demo.ui, p.file_card)
			controls.dialog_close(p.demo.ui, p.export_card)
		}
		dialogs_status(p)
	},
}
