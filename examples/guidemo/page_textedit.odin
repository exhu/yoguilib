package main

// Single line text fields: validation on commit, the clipboard and the
// context menu.

import "core:fmt"
import "core:strings"

import yg "../../yoguilib"
import "../../yoguilib/controls"
import "../../yoguilib/render"

Textedit_Field :: enum {
	Any,
	Timecode,
	File_Name,
	Clipboard,
}

Textedit_Model :: struct {
	using model: yg.Model,
	// Borrowed from the page.
	last_event:  string,
	accepted:    int,
	rejected:    int,
}

// Registered with the prefix "guidemo.textEdit".
Textedit_Events :: struct {
	any_edited:          yg.View_Event(yg.Text_Edit_Payload),
	timecode_edited:     yg.View_Event(yg.Text_Edit_Payload),
	file_name_edited:    yg.View_Event(yg.Text_Edit_Payload),
	clipboard_edited:    yg.View_Event(yg.Text_Edit_Payload),
	any_selection:       yg.View_Event(yg.Text_Selection),
	timecode_selection:  yg.View_Event(yg.Text_Selection),
	file_name_selection: yg.View_Event(yg.Text_Selection),
	clipboard_selection: yg.View_Event(yg.Text_Selection),
}

Textedit_Page :: struct {
	using base: Page_Base,
	events:     Textedit_Events,
	model:      yg.Model_Handle(Textedit_Model),
	texts:      [Textedit_Field]yg.Model_Handle(yg.Text_Edit_Model),
	// The committed texts, borrowed by the edit models.
	owned:      [Textedit_Field]string,
	edits:      [Textedit_Field]^yg.Widget,
	values:     [Textedit_Field]^yg.Widget,
	log_label:  ^yg.Widget,
	// Owned.
	last_event_text: string,
}

@(private = "file")
Textedit_Section :: struct {
	rect:                     render.Rect,
	card, title_name, title:  string,
	caption_name, caption:    string,
	edit_name, value_name:    string,
	text:                     string,
}

@(private = "file", rodata)
SECTIONS := [Textedit_Field]Textedit_Section {
	.Any = {
		{20, 68, 605, 170},
		"textEditAnyCard",
		"textEditAnyCardTitle",
		"1. Any text",
		"textEditAnyCaption",
		"Accepts any text; Enter or focus loss commits it to the model.",
		"textEditAnyEdit",
		"textEditAnyValue",
		"Hello, 日本語 한국어 Ελληνικά 😀",
	},
	.Timecode = {
		{20, 252, 605, 170},
		"textEditTimecodeCard",
		"textEditTimecodeCardTitle",
		"2. Timecode",
		"textEditTimecodeCaption",
		"Only digits, ':' and '.' (e.g. 00:01:23.500); else rejected.",
		"textEditTimecodeEdit",
		"textEditTimecodeValue",
		"00:01:23.500",
	},
	.File_Name = {
		{20, 436, 605, 170},
		"textEditFileNameCard",
		"textEditFileNameCardTitle",
		"3. File name",
		"textEditFileNameCaption",
		"The characters / \\ : * ? \" < > | are stripped on commit.",
		"textEditFileNameEdit",
		"textEditFileNameValue",
		"clip-001.mp4",
	},
	.Clipboard = {
		{655, 68, 605, 170},
		"textInputClipboardCard",
		"textInputClipboardCardTitle",
		"4. TextInput (clipboard + menu)",
		"textInputClipboardCaption",
		"Composite TextInput: right-click menu + Ctrl+C/V/X/Ins, " +
		"Shift+Ins/Del.",
		"textInputClipboardEdit",
		"textInputClipboardValue",
		"Right-click or Ctrl+C/V/X",
	},
}

textedit_page_build :: proc(
	demo: ^Demo,
	index: int,
	root: ^yg.Widget,
) -> rawptr {
	p := page_new(Textedit_Page, demo, index)
	ui := demo.ui
	yg.event_set_register(ui, &p.events, "guidemo.textEdit")
	p.model = yg.model_create_shared(&ui.models, Textedit_Model)
	p.model.model.last_event = "none"
	e := &p.events
	edited := [Textedit_Field]yg.Event_Id {
		.Any       = e.any_edited.id,
		.Timecode  = e.timecode_edited.id,
		.File_Name = e.file_name_edited.id,
		.Clipboard = e.clipboard_edited.id,
	}
	selection := [Textedit_Field]yg.Event_Id {
		.Any       = e.any_selection.id,
		.Timecode  = e.timecode_selection.id,
		.File_Name = e.file_name_selection.id,
		.Clipboard = e.clipboard_selection.id,
	}
	for field in Textedit_Field {
		build_section(p, root, field, edited[field], selection[field])
	}
	build_log(p, root)

	slots := [5]yg.Model_Slot_Id {
		p.model.model.slot,
		p.texts[.Any].model.slot,
		p.texts[.Timecode].model.slot,
		p.texts[.File_Name].model.slot,
		p.texts[.Clipboard].model.slot,
	}
	page_watch(demo, root, textedit_update, p, ..slots[:])
	page_push(p, &TEXTEDIT_PROCS, ..slots[:])
	textedit_status(p)
	return p
}

textedit_page_destroy :: proc(demo: ^Demo, state: rawptr) {
	p := (^Textedit_Page)(state)
	// the models are gone with the `Ui`; only the strings are left
	for s in p.owned {
		delete(s, demo.allocator)
	}
	delete(p.last_event_text, demo.allocator)
	free(p, demo.allocator)
}

@(private = "file")
build_section :: proc(
	p: ^Textedit_Page,
	root: ^yg.Widget,
	field: Textedit_Field,
	edited, selection: yg.Event_Id,
) {
	s := SECTIONS[field]
	ui := p.demo.ui
	card := section_card(root, s.card, s.title_name, s.rect, s.title)
	info_label(card, s.caption_name, {16, 38, 570, 20}, s.caption)
	owned_set(&p.owned[field], s.text, p.demo.allocator)
	p.texts[field] = yg.model_create_shared(&ui.models, yg.Text_Edit_Model)
	m := p.texts[field].model
	m.text = p.owned[field]
	m.cursor, m.sel_start, m.sel_end = len(s.text), len(s.text), len(s.text)
	p.edits[field] = controls.text_input(
		ui,
		card,
		{
			name = s.edit_name,
			rect = {16, 68, 420, 32},
			model = m,
			edited = edited,
			selection = selection,
		},
	)
	if field == .Clipboard {
		controls.text_input_add_menu(p.edits[field])
	}
	p.values[field] = info_label(
		card,
		s.value_name,
		{16, 112, 570, 40},
		textedit_value(m),
	)
}

@(private = "file")
build_log :: proc(p: ^Textedit_Page, root: ^yg.Widget) {
	card := section_card(
		root,
		"textEditLogCard",
		"textEditLogCardTitle",
		{655, 252, 605, 354},
		"Events and validation",
	)
	p.log_label = info_label(
		card,
		"textEditLogLabel",
		{16, 38, 570, 52},
		textedit_log(p),
	)
	info_label(
		card,
		"textEditHint",
		{16, 98, 570, 240},
		"- Click or Tab into a field to edit a draft; Enter or focus " +
		"loss\n" +
		"  commits via the controller, Esc cancels.\n" +
		"- Timecode: only 0-9 : . allowed; File name: strips " +
		"/\\:*?\"<>|.\n" +
		"- Card 4 (TextInput): right-click opens Cut/Copy/Paste menu;\n" +
		"  shortcuts Ctrl+C/V/X, Ctrl+Insert, Shift+Insert, " +
		"Shift+Delete.\n" +
		"- While focused, Q/Esc/digits type text; Ctrl+Tab switches " +
		"pages.",
	)
}

textedit_value :: proc(m: ^yg.Text_Edit_Model) -> string {
	return fmt.tprintf(
		"Model text: \"%s\"\ncursor %d | sel %d..%d",
		m.text,
		m.cursor,
		m.sel_start,
		m.sel_end,
	)
}

@(private = "file")
textedit_log :: proc(p: ^Textedit_Page) -> string {
	m := yg.handle_get(p.model)
	return fmt.tprintf(
		"Last event: %s\nAccepted: %d | Rejected: %d",
		m.last_event,
		m.accepted,
		m.rejected,
	)
}

@(private = "file")
textedit_update :: proc(data: rawptr) {
	p := (^Textedit_Page)(data)
	for field in Textedit_Field {
		yg.widget_update_caption(
			p.values[field],
			textedit_value(yg.handle_get(p.texts[field])),
		)
	}
	yg.widget_update_caption(p.log_label, textedit_log(p))
}

@(private = "file")
textedit_status :: proc(p: ^Textedit_Page) {
	m := yg.handle_get(p.model)
	demo_page_status(
		p.demo,
		p.index,
		fmt.tprintf(
			"Accepted: %d | Rejected: %d | Last: %s",
			m.accepted,
			m.rejected,
			m.last_event,
		),
	)
}

is_timecode_text :: proc(text: string) -> bool {
	for c in transmute([]u8)text {
		switch c {
		case '0' ..= '9', ':', '.':
		case:
			return false
		}
	}
	return true
}

FORBIDDEN_FILE_NAME_CHARS :: "/\\:*?\"<>|"

// `p` without the forbidden characters, its positions moved along. The text
// is in the temporary allocator.
sanitized_file_name :: proc(
	p: yg.Text_Edit_Payload,
) -> yg.Text_Edit_Payload {
	b := strings.builder_make(context.temp_allocator)
	at := [3]int{p.cursor, p.sel_start, p.sel_end}
	shifted := at
	for c, i in transmute([]u8)p.text {
		if strings.index_byte(FORBIDDEN_FILE_NAME_CHARS, c) < 0 {
			strings.write_byte(&b, c)
			continue
		}
		for pos, k in at {
			if i < pos {
				shifted[k] -= 1
			}
		}
	}
	text := strings.to_string(b)
	return {
		text,
		min(shifted[0], len(text)),
		min(shifted[1], len(text)),
		min(shifted[2], len(text)),
	}
}

@(private = "file")
commit_text :: proc(
	p: ^Textedit_Page,
	field: Textedit_Field,
	v: yg.Text_Edit_Payload,
) {
	m := yg.handle_edit(p.texts[field])
	owned_set(&p.owned[field], v.text, p.demo.allocator)
	m.text = p.owned[field]
	m.cursor, m.sel_start, m.sel_end = v.cursor, v.sel_start, v.sel_end
	yg.handle_commit(p.texts[field])
}

// `what` with the quoted `text` is the last event.
@(private = "file")
log_event :: proc(p: ^Textedit_Page, what, text: string, accepted: bool) {
	m := yg.handle_edit(p.model)
	owned_set(
		&p.last_event_text,
		fmt.tprintf("%s \"%s\"", what, text),
		p.demo.allocator,
	)
	m.last_event = p.last_event_text
	if accepted {
		m.accepted += 1
	} else {
		m.rejected += 1
	}
	yg.handle_commit(p.model)
}

@(private = "file")
textedit_edited :: proc(p: ^Textedit_Page, ev: yg.App_Event) -> bool {
	e := &p.events
	switch ev.data.(yg.View_Data).id {
	case e.any_edited.id:
		v := yg.view_event_payload(e.any_edited, ev)
		commit_text(p, .Any, v)
		log_event(p, "any: accepted", v.text, true)
	case e.timecode_edited.id:
		v := yg.view_event_payload(e.timecode_edited, ev)
		// a rejected model is left alone, so the field reverts
		if !is_timecode_text(v.text) {
			log_event(p, "timecode: rejected", v.text, false)
			return true
		}
		commit_text(p, .Timecode, v)
		log_event(p, "timecode: accepted", v.text, true)
	case e.file_name_edited.id:
		v := yg.view_event_payload(e.file_name_edited, ev)
		s := sanitized_file_name(v)
		commit_text(p, .File_Name, s)
		if len(s.text) != len(v.text) {
			log_event(p, "file name: stripped to", s.text, true)
		} else {
			log_event(p, "file name: accepted", v.text, true)
		}
	case e.clipboard_edited.id:
		v := yg.view_event_payload(e.clipboard_edited, ev)
		commit_text(p, .Clipboard, v)
		log_event(p, "textInput: accepted", v.text, true)
	case:
		return false
	}
	return true
}

@(private = "file", rodata)
TEXTEDIT_PROCS := yg.Controller_Procs {
	handle_event = proc(c: ^yg.Controller, ev: yg.App_Event) -> bool {
		p := (^Textedit_Page)(c.data)
		data, ok := ev.data.(yg.View_Data)
		if !ok {
			return false
		}
		if textedit_edited(p, ev) {
			return true
		}
		e := &p.events
		field: Textedit_Field
		switch data.id {
		case e.any_selection.id:
			field = .Any
		case e.timecode_selection.id:
			field = .Timecode
		case e.file_name_selection.id:
			field = .File_Name
		case e.clipboard_selection.id:
			field = .Clipboard
		case:
			return false
		}
		sel, has := yg.payload_get(data.payload, yg.Text_Selection)
		assert(has)
		m := yg.handle_edit(p.texts[field])
		m.cursor = sel.cursor
		m.sel_start = sel.sel_start
		m.sel_end = sel.sel_end
		yg.handle_commit(p.texts[field])
		return true
	},
	on_models_changed = proc(c: ^yg.Controller) {
		textedit_status((^Textedit_Page)(c.data))
	},
}
