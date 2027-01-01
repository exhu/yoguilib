package controls

// Dialogs which open a file, save a file or select a directory:
//
//	card      view, keys
//	 |- header   title, Close button
//	 |- path_row Up, path field, New folder (optional)
//	 |- body     places | column headers and list | preview (optional)
//	 |- name_row name field (save), file types (not for directories)
//	 `- footer   Show hidden, status text, Cancel, accept button
//
// `file_dialog` builds a hidden card for `file_dialog_show`; it can be shown
// again. It ends in one result event sent from the card, after the dialog is
// closed. Directories are read on background threads; checking for an existing
// file and creating a folder are done on the main thread.
//
// Needs the dialog and popup menu layers (`ui_layers`). Releasing the card
// releases its nested dialogs.

import "core:strings"
import sdl "vendor:sdl3"

import yg ".."

FOLDER_ICON :: yg.Vector_Icon {
	fill   = "M3 5H10L12 7.5H21V19H3Z",
	stroke = "M3 5H10L12 7.5H21V19H3Z",
}
FILE_ICON :: yg.Vector_Icon {
	stroke = "M5 3H14L19 8V21H5ZM14 3V8H19",
}
VIDEO_FILE_ICON :: yg.Vector_Icon {
	fill   = "M10 11L16 14.5L10 18Z",
	stroke = "M5 3H14L19 8V21H5ZM14 3V8H19",
}

// The icon of files with one of some suffixes.
File_Type_Icon :: struct {
	// Ends of the file name, ignoring case, e.g. ".mkv".
	suffixes: []string,
	icon:     yg.Vector_Icon,
}

// Shows a preview of the selected file in a pane of the dialog. The procs run
// on the main thread and must not block it: a slow preview is loaded by the
// app and shown later. The zero value is none.
File_Preview :: struct {
	data:  rawptr,
	// Builds the content of `pane`, a column. Called once.
	build: proc(data: rawptr, pane: ^yg.Widget),
	// The file at the absolute `path` was selected.
	show:  proc(data: rawptr, path: string),
	// No file is selected, or the dialog was closed.
	clear: proc(data: rawptr),
}

File_Dialog_Result :: struct {
	// False if the user cancelled.
	accepted:     bool,
	// Absolute, empty if cancelled; its bytes are those of the file system.
	// Owned by the event: copy it to keep it.
	path:         string,
	// Of the chosen filter; 0 without filters.
	filter_index: int,
}

File_Dialog_Events :: struct {
	// Internal: buttons and column headers.
	press_accept, press_cancel, press_up:        yg.Event_Id,
	press_new_folder, press_place:               yg.Event_Id,
	sort_name, sort_size, sort_modified:         yg.Event_Id,
	// Internal: the checkbox or Ctrl+H.
	toggle_hidden:                               yg.Event_Id,
	// Internal: fields, file types, rows and the list.
	path_edited, name_edited, filter_changed:    yg.Event_Id,
	click_row, list_moved, sidebar_wheel:        yg.Event_Id,
	key_up, key_down, key_page_up:               yg.Event_Id,
	key_page_down, key_home, key_end:            yg.Event_Id,
	key_enter, key_typed:                        yg.Event_Id,
	// Internal: the nested dialogs.
	folder_name_edited, press_create_folder:     yg.Event_Id,
	press_cancel_folder, replace_chosen:         yg.Event_Id,
	// Internal: the resize grip.
	resized:                                     yg.Event_Id,
	// How the dialog ended, unless `File_Dialog_Desc.event` is set.
	result:                                      yg.View_Event(
		File_Dialog_Result,
	),
}

File_Dialog_Desc :: struct {
	// Of the card, borrowed; empty is "file_dialog".
	name:        string,
	mode:        File_Dialog_Mode,
	// Empty is that of the mode.
	title:       string,
	// Of the accept button; empty is Open, Save or Select.
	accept_text: string,
	// File types to choose from, the first one chosen; none lists all files.
	// Ignored when selecting a directory. Cloned, as are `type_icons` and
	// `places`; the icon data is borrowed.
	filters:     []File_Filter,
	// The first match wins.
	type_icons:  []File_Type_Icon,
	// Added after the default ones.
	places:      []File_Place,
	// Adds a button which creates a folder.
	new_folder:  bool,
	// Each dialog needs its own one.
	preview:     File_Preview,
	// Sent with a `File_Dialog_Result`; 0 is `File_Dialog_Events.result`.
	event:       yg.Event_Id,
	no_event:    bool,
	no_resize:   bool,
}

@(private)
FILE_CARD_WIDTH :: 820
@(private)
FILE_CARD_HEIGHT :: 560
// Space kept between the card and the window edges.
@(private)
FILE_CARD_MARGIN :: 8
@(private)
FILE_CARD_MIN_WIDTH :: 560
@(private)
FILE_CARD_MIN_HEIGHT :: 360
// Extra card width for the preview pane.
@(private)
FILE_PREVIEW_WIDTH :: 240
// The preview is hidden in a narrower card, to leave space for the names.
@(private)
FILE_PREVIEW_MIN_CARD :: 760
@(private)
FILE_ROW_HEIGHT :: 26
@(private = "file")
SIDEBAR_WIDTH :: 150
@(private = "file")
GAP :: 8
@(private = "file")
BUTTON_HEIGHT :: 30
@(private = "file")
FILTER_WIDTH :: 300
@(private = "file")
FONT_SIZE :: 13
@(private = "file")
PLACE_HEIGHT :: 26
@(private = "file")
COLUMN_HEADER_HEIGHT :: 24
@(private = "file")
COLUMN_GAP :: 4
@(private = "file")
SIZE_WIDTH :: 84
@(private = "file")
DATE_WIDTH :: 100
@(private = "file")
ROW_PADDING :: 4
@(private = "file")
NEW_FOLDER_WIDTH :: 380

// Access keys of the fixed captions. The path field and the file types have
// no caption which could show theirs.
@(private = "file")
TAKEN_KEYS :: "ulfnthc"

// Builds the hidden card under `parent`, normally the dialog layer. A nested
// dialog for new folders is added to the dialog layer.
file_dialog :: proc(
	ui: ^yg.Ui,
	parent: ^yg.Widget,
	desc: File_Dialog_Desc,
	loc := #caller_location,
) -> ^yg.Widget {
	assert(
		yg.ui_layer(ui, .Dialog) != nil,
		"build the dialog layer before file dialogs",
		loc,
	)
	s := file_require_system(ui, loc)
	events := &s.events

	card := dialog_card(
		ui,
		parent,
		{
			name = desc.name if desc.name != "" else "file_dialog",
			width = file_card_width(desc.preview.show != nil),
			height = FILE_CARD_HEIGHT,
			min_width = FILE_CARD_MIN_WIDTH,
			min_height = FILE_CARD_MIN_HEIGHT,
		},
		loc,
	)
	card.size.margin = yg.insets_all(FILE_CARD_MARGIN)
	v := file_view_create(ui, card, desc, events^, loc)

	titles := [File_Dialog_Mode]string {
		.Open_File        = "Open file",
		.Save_File        = "Save file",
		.Select_Directory = "Select directory",
	}
	dialog_header(
		ui,
		card,
		{
			title = desc.title if desc.title != "" else titles[desc.mode],
			close = events.press_cancel,
		},
		loc,
	)

	path_row := make_row(card, "path_row", loc)
	make_button(path_row, "up", "Up", events.press_up, 'u', false, loc)
	v.path_field = make_field(
		path_row,
		"path_field",
		v.path_text,
		events.path_edited,
		loc,
	)
	yg.widget_add_access_key(
		v.path_field,
		{key = 'l', action = .Focus},
		loc,
	)
	if desc.new_folder {
		make_button(
			path_row,
			"new_folder",
			"New folder",
			events.press_new_folder,
			'f',
			false,
			loc,
		)
	}

	build_body(v, card, desc, events^, loc)
	build_name_row(v, card, desc, events^, loc)
	build_footer(v, card, desc, events^, loc)
	if !desc.no_resize {
		resize_grip(
			ui,
			card,
			{
				min_size = {FILE_CARD_MIN_WIDTH, FILE_CARD_MIN_HEIGHT},
				event = events.resized,
			},
			loc,
		)
	}
	yg.widget_add_key_events(
		card,
		{
			bindings = {
				{
					chord = {
						key = sdl.K_H,
						scancode = .H,
						mods = sdl.KMOD_CTRL,
					},
					event = events.toggle_hidden,
				},
			},
			works_unfocused = true,
		},
		loc,
	)
	if desc.new_folder {
		build_folder_dialog(v, events^, loc)
	}
	return card
}

// The first letter or digit of `caption` which is no other access key of a
// file dialog, or 0.
file_accept_key :: proc(caption: string) -> u8 {
	for c in transmute([]u8)caption {
		key := c + ('a' - 'A') if c >= 'A' && c <= 'Z' else c
		switch key {
		case 'a' ..= 'z', '0' ..= '9':
			if strings.index_byte(TAKEN_KEYS, key) < 0 {
				return key
			}
		}
	}
	return 0
}

// The icon of the first of `types` which matches the file, or the default one.
file_icon :: proc(item: Dir_Item, types: []File_Type_Icon) -> yg.Vector_Icon {
	if item.is_dir {
		return FOLDER_ICON
	}
	for type in types {
		for suffix in type.suffixes {
			lower, _ := strings.to_lower(suffix, context.temp_allocator)
			if strings.has_suffix(item.key, lower) {
				return type.icon
			}
		}
	}
	return FILE_ICON
}

@(private)
file_card_width :: proc(has_preview: bool) -> f32 {
	if has_preview {
		return FILE_CARD_WIDTH + FILE_PREVIEW_WIDTH + GAP
	}
	return FILE_CARD_WIDTH
}

// A row over the whole width of a card.
@(private = "file")
make_row :: proc(
	card: ^yg.Widget,
	name: string,
	loc := #caller_location,
) -> ^yg.Widget {
	row := part(card, name, loc)
	yg.widget_add_size(row, {width = {1, .Fraction}}, loc)
	yg.widget_add_flex(
		row,
		{direction = .Row, gap = GAP, align = .Center},
		loc,
	)
	return row
}

@(private = "file")
make_button :: proc(
	row: ^yg.Widget,
	name, caption: string,
	action: yg.Event_Id,
	key: u8,
	is_default: bool,
	loc := #caller_location,
) {
	button(
		row.ui,
		row,
		{
			name = name,
			text = caption,
			rect = {0, 0, 80, BUTTON_HEIGHT},
			width = yg.Dimension{},
			min_width = 80,
			action = action,
			access_key = key,
			default_button = is_default,
		},
		loc,
	)
}

@(private = "file")
make_field :: proc(
	row: ^yg.Widget,
	name: string,
	model: ^yg.Text_Edit_Model,
	edited: yg.Event_Id,
	loc := #caller_location,
) -> ^yg.Widget {
	return text_input(
		row.ui,
		row,
		{
			name = name,
			model = model,
			edited = edited,
			rect = {0, 0, 80, BUTTON_HEIGHT},
			width = yg.Dimension{1, .Fraction},
			min_width = 1,
		},
		loc,
	)
}

// A one line label sized to its text.
@(private)
make_label :: proc(
	parent: ^yg.Widget,
	name, caption: string,
	color: yg.Theme_Color,
	loc := #caller_location,
) -> ^yg.Widget {
	w := part(parent, name, loc)
	yg.widget_add_size(w, {}, loc)
	yg.widget_add_text(
		w,
		{caption = caption, color = color, font_size = FONT_SIZE},
		loc,
	)
	return w
}

@(private = "file")
fill :: proc(
	parent: ^yg.Widget,
	name: string,
	flex: yg.Flex_Container,
	loc := #caller_location,
) -> ^yg.Widget {
	w := part(parent, name, loc)
	yg.widget_add_size(
		w,
		{
			width = {1, .Fraction},
			height = {1, .Fraction},
			min_width = 1,
			min_height = 1,
		},
		loc,
	)
	yg.widget_add_flex(w, flex, loc)
	return w
}

@(private = "file")
build_body :: proc(
	v: ^File_View,
	card: ^yg.Widget,
	desc: File_Dialog_Desc,
	events: File_Dialog_Events,
	loc := #caller_location,
) {
	ui := card.ui
	body := fill(card, "body", {direction = .Row, gap = GAP}, loc)

	// scrolls with the wheel if there are many places
	area := part(body, "sidebar", loc)
	area.handle_input = true
	yg.widget_add_size(area, {width = {SIDEBAR_WIDTH, .Fixed}}, loc)
	yg.widget_add_scroll(area, {}, loc)
	yg.widget_add_mouse_event(
		area,
		{mouse_wheel = events.sidebar_wheel},
		loc,
	)
	column := part(area, "places", loc)
	column.rect.width = SIDEBAR_WIDTH
	yg.widget_add_size(column, {width = {SIDEBAR_WIDTH, .Fixed}}, loc)
	yg.widget_add_flex(column, {direction = .Column, gap = 2}, loc)
	style := flat_style(yg.Color_Role.Surface_Raised)
	for place in v.places {
		b := button(
			ui,
			column,
			{
				name = "place",
				text = place.name,
				style = style,
				hover = true,
				tooltip = dir_label(place.path),
				shape = Button_Shape{4, 1, FONT_SIZE, {4, 8, 4, 8}},
				rect = {0, 0, SIDEBAR_WIDTH, PLACE_HEIGHT},
				action = events.press_place,
			},
			loc,
		)
		b.text.alignment = .Left
		append(&v.place_buttons, b, loc)
	}

	files := fill(body, "files", {direction = .Column, gap = COLUMN_GAP}, loc)
	list_style := virt_list_style_default()
	list_style.item_gap = 0
	// the headers stand above the columns of the rows
	headers := part(files, "columns", loc)
	headers_size := yg.Size {
		width  = {1, .Fraction},
		height = {COLUMN_HEADER_HEIGHT, .Fixed},
	}
	headers_size.padding.right =
		list_style.scrollbar_thickness + list_style.scrollbar_gap
	yg.widget_add_size(headers, headers_size, loc)
	yg.widget_add_flex(headers, {direction = .Row, gap = COLUMN_GAP}, loc)
	// the columns are `GAP` apart; the headers are nearer to each other
	extra := f32(GAP - COLUMN_GAP)
	edge :=
		list_style.viewport_padding.right +
		list_style.border_width +
		ROW_PADDING
	column_header(
		v,
		headers,
		.Name,
		"sort_name",
		"Name",
		{1, .Fraction},
		events.sort_name,
		loc,
	)
	column_header(
		v,
		headers,
		.Size,
		"sort_size",
		"Size",
		{SIZE_WIDTH + extra, .Fixed},
		events.sort_size,
		loc,
	)
	column_header(
		v,
		headers,
		.Modified,
		"sort_modified",
		"Modified",
		{DATE_WIDTH + extra + edge, .Fixed},
		events.sort_modified,
		loc,
	)

	v.list = virt_list(
		ui,
		files,
		{
			name = "list",
			provider = file_row_provider(v),
			item_size = FILE_ROW_HEIGHT,
			stretch = true,
			no_cross_bar = true,
			style = list_style,
			rect = {0, 0, FILE_CARD_WIDTH, FILE_CARD_HEIGHT},
			width = yg.Dimension{1, .Fraction},
			height = yg.Dimension{1, .Fraction},
			min_width = 1,
			min_height = 1,
			event = events.list_moved,
		},
		loc,
	)
	yg.widget_add_focus(v.list, loc = loc)
	keys := [?]struct {
		key:      sdl.Keycode,
		scancode: sdl.Scancode,
		event:    yg.Event_Id,
		repeats:  bool,
	} {
		{sdl.K_UP, .UP, events.key_up, true},
		{sdl.K_DOWN, .DOWN, events.key_down, true},
		{sdl.K_PAGEUP, .PAGEUP, events.key_page_up, true},
		{sdl.K_PAGEDOWN, .PAGEDOWN, events.key_page_down, true},
		{sdl.K_HOME, .HOME, events.key_home, false},
		{sdl.K_END, .END, events.key_end, false},
		{sdl.K_RETURN, .RETURN, events.key_enter, false},
		{sdl.K_KP_ENTER, .KP_ENTER, events.key_enter, false},
		{sdl.K_BACKSPACE, .BACKSPACE, events.press_up, false},
	}
	bindings: [len(keys)]yg.Key_Event_Binding
	for k, i in keys {
		bindings[i] = {{key = k.key, scancode = k.scancode}, k.event, k.repeats}
	}
	// `captures_focused`: before Enter goes to the default button
	yg.widget_add_key_events(
		v.list,
		{
			bindings = bindings[:],
			typed = events.key_typed,
			captures_focused = true,
		},
		loc,
	)

	if desc.preview.show == nil {
		return
	}
	pane := part(body, "preview", loc)
	yg.widget_add_size(
		pane,
		{
			width = {FILE_PREVIEW_WIDTH, .Fixed},
			height = {1, .Fraction},
			padding = yg.insets_all(GAP),
		},
		loc,
	)
	yg.widget_add_flex(pane, {direction = .Column, gap = GAP}, loc)
	pane.clip_children = true
	add_face(
		pane,
		yg.Color_Role.Surface,
		yg.Color_Role.Border,
		1,
		0,
		loc = loc,
	)
	v.preview_pane = pane
	if desc.preview.build != nil {
		desc.preview.build(desc.preview.data, pane)
	}
}

@(private = "file")
column_header :: proc(
	v: ^File_View,
	row: ^yg.Widget,
	column: File_Sort_Column,
	name, caption: string,
	width: yg.Dimension,
	action: yg.Event_Id,
	loc := #caller_location,
) {
	b := button(
		row.ui,
		row,
		{
			name = name,
			text = caption,
			shape = Button_Shape{3, 1, FONT_SIZE, {2, 8, 2, 8}},
			rect = {0, 0, 1, COLUMN_HEADER_HEIGHT},
			width = width,
			min_width = 1,
			action = action,
		},
		loc,
	)
	// the caption is aligned like the values below it, the arrow is opposite
	left := column == .Name
	b.text.alignment = .Left if left else .Right
	arrow := part(b, "arrow", loc)
	arrow.hidden = true
	arrow.rect = {0, 0, 12, 12}
	yg.widget_add_size(arrow, yg.size_fixed(12, 12), loc)
	anchor := yg.Anchor {
		top = (COLUMN_HEADER_HEIGHT - 12) * 0.5 - 2,
	}
	if left {
		anchor.right = 0
	} else {
		anchor.left = 0
	}
	yg.widget_add_anchor(arrow, anchor, loc)
	yg.widget_add_text(arrow, {color = yg.Color_Role.Text_Muted}, loc)
	yg.widget_add_icon(arrow, {}, {12, 0}, loc)
	v.sort_arrows[column] = arrow
}

@(private = "file")
build_name_row :: proc(
	v: ^File_View,
	card: ^yg.Widget,
	desc: File_Dialog_Desc,
	events: File_Dialog_Events,
	loc := #caller_location,
) {
	has_filters := desc.mode != .Select_Directory && len(v.filters) > 0
	if desc.mode != .Save_File && !has_filters {
		return
	}
	row := make_row(card, "name_row", loc)
	row.flex.justify = .End
	if desc.mode == .Save_File {
		label := make_label(
			row,
			"name_label",
			"Name:",
			yg.Color_Role.Text,
			loc,
		)
		v.name_field = make_field(
			row,
			"name_field",
			v.name_text,
			events.name_edited,
			loc,
		)
		yg.widget_add_access_key(
			label,
			{key = 'n', action = .Focus, target = v.name_field.handle},
			loc,
		)
	}
	if has_filters {
		box := combobox(
			row.ui,
			row,
			{
				name = "filter_box",
				model = v.filter_model,
				event = events.filter_changed,
				rect = {0, 0, FILTER_WIDTH, BUTTON_HEIGHT},
			},
			loc,
		)
		yg.widget_add_access_key(box, {key = 't'}, loc)
	}
}

@(private = "file")
build_footer :: proc(
	v: ^File_View,
	card: ^yg.Widget,
	desc: File_Dialog_Desc,
	events: File_Dialog_Events,
	loc := #caller_location,
) {
	row := make_row(card, "footer", loc)
	checkbox(
		row.ui,
		row,
		{
			name = "hidden_box",
			text = "Show hidden",
			model = v.hidden_model,
			action = events.toggle_hidden,
			access_key = 'h',
		},
		loc,
	)
	v.status = make_label(
		row,
		"status",
		"",
		yg.Color_Role.Text_Muted,
		loc,
	)
	v.status.size.width = {1, .Fraction}
	v.status.size.min_width = 1
	make_button(row, "cancel", "Cancel", events.press_cancel, 'c', false, loc)
	captions := [File_Dialog_Mode]string {
		.Open_File        = "Open",
		.Save_File        = "Save",
		.Select_Directory = "Select",
	}
	caption :=
		desc.accept_text if desc.accept_text != "" else captions[desc.mode]
	make_button(
		row,
		"accept",
		caption,
		events.press_accept,
		file_accept_key(caption),
		true,
		loc,
	)
}

@(private = "file")
build_folder_dialog :: proc(
	v: ^File_View,
	events: File_Dialog_Events,
	loc := #caller_location,
) {
	ui := v.card.ui
	card := dialog_card(
		ui,
		yg.ui_layer(ui, .Dialog),
		{
			name = "folder_dialog",
			width = NEW_FOLDER_WIDTH,
			auto_size = true,
			max_width = f32(NEW_FOLDER_WIDTH),
		},
		loc,
	)
	v.folder_card = card.handle
	dialog_header(
		ui,
		card,
		{title = "New folder", close = events.press_cancel_folder},
		loc,
	)
	v.folder_place = make_label(
		card,
		"folder_place",
		"",
		yg.Color_Role.Text_Muted,
		loc,
	)
	row := make_row(card, "folder_name_row", loc)
	label := make_label(row, "name_label", "Name:", yg.Color_Role.Text, loc)
	v.folder_field = make_field(
		row,
		"folder_name_field",
		v.folder_name,
		events.folder_name_edited,
		loc,
	)
	yg.widget_add_access_key(
		label,
		{key = 'n', action = .Focus, target = v.folder_field.handle},
		loc,
	)
	v.folder_error = make_label(
		card,
		"folder_error",
		"",
		yg.Color_Role.Danger,
		loc,
	)
	v.folder_error.hidden = true
	buttons := make_row(card, "folder_buttons", loc)
	buttons.flex.justify = .End
	make_button(
		buttons,
		"folder_cancel",
		"Cancel",
		events.press_cancel_folder,
		'c',
		false,
		loc,
	)
	make_button(
		buttons,
		"folder_create",
		"Create",
		events.press_create_folder,
		'r',
		true,
		loc,
	)
	yg.widget_add_view(card, &FOLDER_VIEW, v, loc)
}

// Without relief, press animation or visible border; a selected row or the
// place of the shown directory is checked.
@(private)
flat_style :: proc(bg: yg.Theme_Color) -> yg.Button_Style {
	role :: yg.Color_Role
	hover := yg.Theme_Color(role.Control_Hover_Bg)
	selected := yg.Theme_Color(role.Selection_Bg)
	s := yg.button_style_default()
	s.normal = {bg, bg, role.Text}
	s.hovered = {hover, hover, role.Text}
	s.pressed = {selected, selected, role.Text}
	s.checked = {selected, selected, role.Text}
	s.disabled = {bg, bg, role.Text_Disabled}
	s.relief, s.pressed_relief = yg.RELIEF_FLAT, yg.RELIEF_FLAT
	s.checked_relief, s.disabled_relief = yg.RELIEF_FLAT, yg.RELIEF_FLAT
	s.sink_px = 0
	s.hover_in, s.hover_out = 0.08, 0.12
	return s
}
