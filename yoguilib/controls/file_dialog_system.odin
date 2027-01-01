package controls

// The view and controller of the file dialogs: the only writer of their state.

import "base:runtime"
import "core:strings"
import "core:sys/posix"
import sdl "vendor:sdl3"

import yg ".."

// Something to do after the directory was read.
@(private = "file")
Pending :: enum u8 {
	None,
	Accept,
	New_Folder,
}

// Time without typing after which the letters start a new name.
@(private = "file")
TYPED_TIMEOUT_MS :: 1000

// Of the checks for answers of the readers; slower after some of them.
@(private = "file")
POLL_MS :: 10
@(private = "file")
SLOW_POLL_MS :: 100
@(private = "file")
FAST_POLLS :: 100

// One file dialog, the data of the views of its card and folder dialog.
@(private)
File_View :: struct {
	allocator:         runtime.Allocator,
	sys:               ^File_System,
	card:              ^yg.Widget,
	state:             File_State,
	// Owned copies of the desc.
	filters:           []File_Filter,
	captions:          []string,
	type_icons:        []File_Type_Icon,
	places:            []File_Place,
	preview:           File_Preview,
	// 0 sends none.
	event:             yg.Event_Id,
	// Widgets of the card. `preview_pane` and `name_field` may be nil.
	place_buttons:     [dynamic]^yg.Widget,
	path_field, list:  ^yg.Widget,
	status:            ^yg.Widget,
	sort_arrows:       [File_Sort_Column]^yg.Widget,
	preview_pane:      ^yg.Widget,
	name_field:        ^yg.Widget,
	// The nested dialogs; zero while there is none.
	folder_card:       yg.Widget_Handle,
	replace_box:       yg.Widget_Handle,
	// Of the folder dialog.
	folder_place:      ^yg.Widget,
	folder_field:      ^yg.Widget,
	folder_error:      ^yg.Widget,
	// Owned by the card.
	path_text:         ^yg.Text_Edit_Model,
	name_text:         ^yg.Text_Edit_Model,
	folder_name:       ^yg.Text_Edit_Model,
	filter_model:      ^Combobox_Model,
	hidden_model:      ^Checkbox_Model,
	// The texts of the three field models, which borrow them. Kept here: the
	// models are gone before the view is destroyed.
	path_owned:        string,
	name_owned:        string,
	folder_owned:      string,
	// Number of the running read; 0 for none.
	read_number:       u64,
	// Being read.
	read_path:         string,
	// The running read goes up: after an error it goes on with the parent.
	going_up:          bool,
	// Real name to select after the running read.
	name_to_select:    string,
	pending:           Pending,
	// `rows_version` which the list shows.
	listed:            u64,
	// Scroll offset requested last while the list was at `offset_at_request`.
	requested_offset:  Maybe(f64),
	offset_at_request: f64,
	// Letters typed to find a name, and when the last one came.
	typed_prefix:      [dynamic]u8,
	typed_ns:          i64,
	// File shown by the preview; empty for none.
	preview_path:      string,
	// File to write if the user agrees to replace it.
	replace_path:      string,
	// Of the folder dialog.
	folder_dir:        string,
	folder_problem:    string,
	// The user has resized the card.
	user_size:         bool,
}

@(private)
File_System :: struct {
	using system: yg.Widget_System,
	events:       File_Dialog_Events,
	cancel:       yg.Event_Id,
	cards:        [dynamic]yg.Widget_Handle,
	mailbox:      ^Dir_Mailbox,
	last_read:    u64,
	timer:        yg.Timer_Id,
	polls:        int,
}

// The events, registered on the first call.
file_dialog_events :: proc(ui: ^yg.Ui) -> File_Dialog_Events {
	return file_require_system(ui).events
}

// The mailbox of the directory readers of the file dialogs of `ui`, for their
// test hook.
file_dialog_mailbox :: proc(ui: ^yg.Ui) -> ^Dir_Mailbox {
	return file_require_system(ui).mailbox
}

// Shows the dialog `card` and starts reading `directory`, an absolute path.
// If that is empty or cannot be read, the home directory is shown.
// `file_name` is the name to save, or the entry to select.
file_dialog_show :: proc(
	ui: ^yg.Ui,
	card: ^yg.Widget,
	directory: string,
	file_name := "",
	loc := #caller_location,
) {
	v := file_view(card)
	assert(v != nil, "not a file dialog", loc)
	close_nested(v)
	file_state_show(&v.state, nil, runtime.heap_allocator())
	file_state_set_notice(&v.state, "")
	v.pending = .None
	clear(&v.typed_prefix)
	path: string
	if len(directory) > 0 && directory[0] == '/' {
		path = dir_normalized_path(directory)
	} else {
		path = home_directory()
	}
	set_text(v, v.path_text, &v.path_owned, dir_label(path))
	start_read(v, path, file_name)
	if v.name_field != nil {
		set_name_text(v, dir_label(file_name))
	}
	refresh(v)
	fit_card(v)
	dialog_show(ui, card, loc)
	yg.ui_focus_widget(ui, v.name_field if v.name_field != nil else v.list)
}

// The absolute path of the directory which the dialog shows, empty before it
// was read.
file_dialog_directory :: proc(card: ^yg.Widget) -> string {
	v := file_view(card)
	return file_state_directory(&v.state) if v != nil else ""
}

// The state of the dialog `card`; only for reading.
file_dialog_state :: proc(card: ^yg.Widget) -> ^File_State {
	v := file_view(card)
	return &v.state if v != nil else nil
}

// A directory of the dialog is being read.
file_dialog_is_reading :: proc(card: ^yg.Widget) -> bool {
	v := file_view(card)
	return v != nil && v.read_number != 0
}

// The nested dialog for the name of a new folder, or nil.
file_dialog_folder_card :: proc(card: ^yg.Widget) -> ^yg.Widget {
	v := file_view(card)
	return yg.ui_widget(card.ui, v.folder_card) if v != nil else nil
}

// The "Replace?" message box while it is shown, or nil.
file_dialog_replace_box :: proc(card: ^yg.Widget) -> ^yg.Widget {
	v := file_view(card)
	return yg.ui_widget(card.ui, v.replace_box) if v != nil else nil
}

@(private = "file")
file_view :: proc(card: ^yg.Widget) -> ^File_View {
	return (^File_View)(view_data(card, &FILE_VIEW))
}

@(private)
file_view_create :: proc(
	ui: ^yg.Ui,
	card: ^yg.Widget,
	desc: File_Dialog_Desc,
	events: File_Dialog_Events,
	loc := #caller_location,
) -> ^File_View {
	a := ui.allocator
	s := file_require_system(ui, loc)
	v := new(File_View, a, loc)
	v^ = {
		allocator = a,
		sys       = s,
		card      = card,
		preview   = desc.preview,
	}
	if !desc.no_event {
		v.event = desc.event if desc.event != 0 else events.result.id
	}
	v.place_buttons.allocator = a
	v.typed_prefix.allocator = a

	v.filters = make([]File_Filter, len(desc.filters), a, loc)
	v.captions = make([]string, len(desc.filters), a, loc)
	for filter, i in desc.filters {
		patterns := make([]string, len(filter.patterns), a, loc)
		for p, j in filter.patterns {
			patterns[j] = strings.clone(p, a, loc)
		}
		v.filters[i] = {strings.clone(filter.name, a, loc), patterns}
		v.captions[i] = filter_caption(filter, a)
	}
	v.type_icons = make([]File_Type_Icon, len(desc.type_icons), a, loc)
	for type, i in desc.type_icons {
		suffixes := make([]string, len(type.suffixes), a, loc)
		for suffix, j in type.suffixes {
			suffixes[j] = strings.clone(suffix, a, loc)
		}
		v.type_icons[i] = {suffixes, type.icon}
	}
	places := make([dynamic]File_Place, context.temp_allocator)
	append(&places, ..default_places())
	added: for place in desc.places {
		for p in places {
			if p.path == place.path {
				continue added
			}
		}
		append(&places, place)
	}
	v.places = make([]File_Place, len(places), a, loc)
	for p, i in places {
		v.places[i] = {
			strings.clone(p.name, a, loc),
			strings.clone(p.path, a, loc),
		}
	}

	file_state_init(&v.state, a)
	file_state_set_mode(&v.state, desc.mode)
	if desc.mode != .Select_Directory {
		file_state_set_filters(&v.state, v.filters)
	}

	own :: proc(card: ^yg.Widget, $T: typeid) -> ^T {
		return yg.model_create_for_widget(
			&card.ui.models,
			card.handle,
			T,
		).model
	}
	v.path_text = own(card, yg.Text_Edit_Model)
	v.name_text = own(card, yg.Text_Edit_Model)
	v.folder_name = own(card, yg.Text_Edit_Model)
	v.filter_model = own(card, Combobox_Model)
	v.filter_model.items = v.captions
	v.hidden_model = own(card, Checkbox_Model)
	yg.widget_add_view(card, &FILE_VIEW, v, loc)
	append(&s.cards, card.handle, loc)
	return v
}

// "Video containers (*.mov;*.mkv)"
@(private = "file")
filter_caption :: proc(
	filter: File_Filter,
	allocator: runtime.Allocator,
) -> string {
	if len(filter.patterns) == 0 {
		return strings.clone(filter.name, allocator)
	}
	joined := strings.join(filter.patterns, ";", context.temp_allocator)
	return strings.concatenate({filter.name, " (", joined, ")"}, allocator)
}

@(private)
file_row_provider :: proc(v: ^File_View) -> yg.Virt_List_Provider {
	return {
		data = v,
		count = proc(data: rawptr) -> int {
			return len((^File_View)(data).state.rows)
		},
		create_row = row_create,
		bind_row = row_bind,
	}
}

@(private = "file")
row_create :: proc(data: rawptr, list: ^yg.Widget) -> ^yg.Widget {
	v := (^File_View)(data)
	row := part(list, "row")
	row.handle_input = true
	row.rect.height = FILE_ROW_HEIGHT
	yg.widget_add_size(
		row,
		{
			width = {1, .Fraction},
			height = {FILE_ROW_HEIGHT, .Fixed},
			padding = {0, 4, 0, 4},
		},
	)
	yg.widget_add_flex(row, {direction = .Row, gap = 8, align = .Center})
	style := flat_style(yg.Color_Role.Surface)
	add_face(row, style.normal.bg, nil, 0, 3)
	yg.widget_add_hover_state(row)
	yg.widget_add_mouse_event(row, {click = v.sys.events.click_row})

	icon := part(row, "icon")
	icon.rect = {0, 0, 18, 18}
	yg.widget_add_size(icon, yg.size_fixed(18, 18))
	yg.widget_add_text(icon, {})
	yg.widget_add_icon(icon, {}, {18, 1.6})
	name := make_label(row, "name", "", yg.Color_Role.Text)
	name.size.width = {1, .Fraction}
	name.size.min_width = 1
	size := make_label(row, "size", "", yg.Color_Role.Text_Muted)
	size.size.width = {84, .Fixed}
	size.text.alignment = .Right
	date := make_label(row, "date", "", yg.Color_Role.Text_Muted)
	date.size.width = {100, .Fixed}
	date.text.alignment = .Right
	yg.widget_add_state_look(row, style)
	return row
}

@(private = "file")
row_bind :: proc(data: rawptr, row: ^yg.Widget, index: int) {
	v := (^File_View)(data)
	if index < 0 || index >= len(v.state.rows) {
		return
	}
	item := file_state_entry(&v.state, index)
	enabled := file_state_is_selectable(&v.state, index)
	yg.widget_update_input_enabled(row, enabled)
	icon, name := row.children[0], row.children[1]
	size, date := row.children[2], row.children[3]
	yg.widget_set_icon(icon, file_icon(item^, v.type_icons))
	role :: yg.Color_Role
	icon_color := role.Accent if item.is_dir else role.Text_Muted
	set_color(icon, icon_color if enabled else role.Text_Disabled)
	set_color(name, role.Text if enabled else role.Text_Disabled)
	set_color(size, role.Text_Muted if enabled else role.Text_Disabled)
	set_color(date, role.Text_Muted if enabled else role.Text_Disabled)
	yg.widget_update_caption(name, item.label)
	text: string
	if bytes, ok := item.size.?; ok {
		text = yg.format_byte_size(bytes)
	}
	yg.widget_update_caption(size, text)
	text = ""
	if time, ok := item.mod_time.?; ok {
		text = local_date_text(time)
	}
	yg.widget_update_caption(date, text)
	// the hover of the entry shown before must not fade out here
	row.state_look.is_checked = index == v.state.selected
	yg.state_look_reset(row)
	yg.widget_update(row, .Layout)
}

@(private = "file")
set_color :: proc(w: ^yg.Widget, color: yg.Theme_Color) {
	if yg.assign_if_changed(&w.text.color, color) {
		yg.widget_update(w, .Visuals)
	}
}

@(private = "file")
local_date_text :: proc(unix_time: i64) -> string {
	year_of :: proc(unix_time: i64) -> (tm: posix.tm) {
		t := posix.time_t(unix_time)
		posix.localtime_r(&t, &tm)
		return
	}
	then := year_of(unix_time)
	now := year_of(i64(posix.time(nil)))
	return file_date_text(
		int(then.tm_year) + 1900,
		int(then.tm_mon) + 1,
		int(then.tm_mday),
		int(now.tm_year) + 1900,
	)
}

// Replaces an owned string.
@(private = "file")
set_string :: proc(v: ^File_View, field: ^string, value: string) {
	// cloned first: `value` may be part of the old one
	copied := strings.clone(value, v.allocator)
	delete(field^, v.allocator)
	field^ = copied
}

@(private = "file")
set_text_selected :: proc(
	v: ^File_View,
	m: ^yg.Text_Edit_Model,
	owned: ^string,
	text: string,
	start, end: int,
) {
	if m.text == text &&
	   m.cursor == end &&
	   m.sel_start == start &&
	   m.sel_end == end {
		return
	}
	// before the old one is freed: `text` may be part of it
	copied := strings.clone(text, v.allocator)
	delete(owned^, v.allocator)
	owned^ = copied
	yg.model_edit(m)
	m.text = copied
	m.cursor, m.sel_start, m.sel_end = end, start, end
	yg.model_commit(m)
}

// Shows `text` with the cursor at its end.
@(private = "file")
set_text :: proc(
	v: ^File_View,
	m: ^yg.Text_Edit_Model,
	owned: ^string,
	text: string,
) {
	set_text_selected(v, m, owned, text, len(text), len(text))
}

// Shows `name` in the name field, selected up to its suffix.
@(private = "file")
set_name_text :: proc(v: ^File_View, name: string) {
	end := strings.last_index_byte(name, '.')
	if end <= 0 {
		end = len(name)
	}
	set_text_selected(v, v.name_text, &v.name_owned, name, 0, end)
}

// Sizes the card to its preferred, or the user's, size within the window, and
// hides the preview if there is too little space.
@(private = "file")
fit_card :: proc(v: ^File_View) {
	// the root: the layer has no layout before its first dialog
	root := v.card
	for root.parent != nil {
		root = root.parent
	}
	size := v.card.size
	want: [2]f32 = {
		file_card_width(v.preview.show != nil),
		FILE_CARD_HEIGHT,
	}
	if v.user_size {
		want = {size.width.value, size.height.value}
	}
	mins := [2]f32{FILE_CARD_MIN_WIDTH, FILE_CARD_MIN_HEIGHT}
	space := [2]f32{root.rect.width, root.rect.height}
	for i in 0 ..< 2 {
		if space[i] > 1 {
			available := max(1, space[i] - 2 * FILE_CARD_MARGIN)
			want[i] = clamp(want[i], min(mins[i], available), available)
		}
	}
	changed := yg.assign_if_changed(
		&size.width,
		yg.Dimension{want.x, .Fixed},
	)
	changed |= yg.assign_if_changed(
		&size.height,
		yg.Dimension{want.y, .Fixed},
	)
	if changed {
		yg.widget_update(v.card, .Layout)
	}
	yg.widget_update_visibility(
		v.preview_pane,
		want.x >= FILE_PREVIEW_MIN_CARD,
	)
}

// Directory which the user is in or going to.
@(private = "file")
target_directory :: proc(v: ^File_View) -> string {
	if v.read_number != 0 {
		return strings.clone(v.read_path, context.temp_allocator)
	}
	if directory := file_state_directory(&v.state); directory != "" {
		return strings.clone(directory, context.temp_allocator)
	}
	return home_directory()
}

// Reads `path` instead of what is being read now, then selects `select`.
@(private = "file")
start_read :: proc(v: ^File_View, path, select: string, going_up := false) {
	s := v.sys
	s.last_read += 1
	v.read_number = s.last_read
	set_string(v, &v.read_path, path)
	set_string(v, &v.name_to_select, select)
	v.going_up = going_up
	v.pending = .None
	file_state_start_reading(&v.state)
	dir_read_start(s.mailbox, v.read_number, v.read_path)
	if s.timer == yg.INVALID_TIMER_ID {
		s.polls = 0
		s.timer = yg.system_start_timer(s, POLL_MS, .Repeat)
	}
}

@(private = "file")
finish_read :: proc(v: ^File_View, listing: ^Dir_Listing) {
	v.read_number = 0
	if listing.error != "" {
		read_error(v, listing)
		return
	}
	pending := v.pending
	v.pending = .None
	file_state_show(&v.state, listing, runtime.heap_allocator())
	file_state_select_name(&v.state, v.name_to_select)
	set_string(v, &v.name_to_select, "")
	set_text(v, v.path_text, &v.path_owned, dir_label(listing.path))
	// the actions start from the rows shown
	refresh(v)
	// a nested dialog may have covered this one
	if dialog_active(v.card.ui) != v.card {
		return
	}
	switch pending {
	case .None:
	case .Accept:
		accept(v)
	case .New_Folder:
		ask_folder_name(v)
	}
}

// Takes over `listing`.
@(private = "file")
read_error :: proc(v: ^File_View, listing: ^Dir_Listing) {
	defer dir_listing_destroy(listing, runtime.heap_allocator())
	path := listing.path
	home := home_directory()
	if v.going_up && path != "/" {
		// the parent may be gone, too
		parent := strings.concatenate({path, "/.."}, context.temp_allocator)
		start_read(v, dir_normalized_path(parent), "", true)
	} else if file_state_directory(&v.state) == "" && path != "/" {
		// nothing is shown yet
		start_read(v, home if path != home else "/", "")
	} else {
		v.pending = .None
		set_string(v, &v.name_to_select, "")
		text := strings.concatenate(
			{listing.error, ": ", dir_label(path)},
			context.temp_allocator,
		)
		file_state_fail(&v.state, text)
	}
}

@(private = "file")
go_up :: proc(v: ^File_View) {
	from := target_directory(v)
	if from != "/" {
		parent := strings.concatenate({from, "/.."}, context.temp_allocator)
		start_read(v, dir_normalized_path(parent), dir_base_name(from), true)
	}
}

// The path field was committed: by Enter, or because it lost the focus.
@(private = "file")
open_typed_path :: proc(v: ^File_View, text: string) {
	changed := text != v.path_text.text
	enter := yg.ui_focused_widget(v.card.ui) == v.path_field
	if !changed && !enter {
		return
	}
	file_state_set_notice(&v.state, "")
	directory := target_directory(v)
	if changed {
		directory = file_typed_path(text, directory, home_directory())
	}
	start_read(v, directory, "")
}

// `row` was chosen by the user: in a save dialog a file gives its name.
@(private = "file")
select_row :: proc(v: ^File_View, row: int) {
	file_state_select(&v.state, row)
	if v.name_field != nil && !file_state_entry(&v.state, row).is_dir {
		set_name_text(v, file_state_entry(&v.state, row).label)
	}
}

@(private = "file")
click_row :: proc(v: ^File_View, w: ^yg.Widget, clicks: u8) {
	row, ok := yg.virt_list_row_index(w)
	if !ok ||
	   row >= len(v.state.rows) ||
	   !file_state_is_selectable(&v.state, row) {
		return
	}
	if v.card.ui.settings.mouse_open_action == .Single_Click {
		// a second click of a habitual double click must not open an item in
		// the directory which the first one entered
		if clicks <= 1 {
			open_row(v, row)
		}
		return
	}
	// the first click of a double click has selected the row; clicks 3 and 4
	// are a double click in the directory which 1 and 2 have opened
	if clicks != 0 && clicks % 2 == 0 && v.state.selected == row {
		open_row(v, row)
	} else {
		// not scrolled, so that the second click hits the same row
		select_row(v, row)
	}
}

// Enters the directory or accepts the file in `row`.
@(private = "file")
open_row :: proc(v: ^File_View, row: int) {
	if file_state_entry(&v.state, row).is_dir {
		start_read(v, file_state_path(&v.state, row), "")
	} else if v.name_field != nil {
		select_row(v, row)
		accept_name(v)
	} else {
		close_dialog(v, true, file_state_path(&v.state, row))
	}
}

@(private = "file")
viewport :: proc(v: ^File_View) -> ^yg.Widget {
	return virt_list_viewport(v.list)
}

// Offset of the list, or the requested one if it has not moved since.
@(private = "file")
list_offset :: proc(v: ^File_View) -> f64 {
	offset := viewport(v).virt_list.metrics.offset
	requested, ok := v.requested_offset.?
	if !ok || offset != v.offset_at_request {
		return offset
	}
	return requested
}

@(private = "file")
request_top_row :: proc(v: ^File_View, row: int) {
	metrics := viewport(v).virt_list.metrics
	most := max(
		0,
		f64(len(v.state.rows) * FILE_ROW_HEIGHT) - f64(metrics.viewport_size),
	)
	offset := min(f64(row * FILE_ROW_HEIGHT), most)
	v.requested_offset = offset
	v.offset_at_request = metrics.offset
	yg.virt_list_scroll_to(viewport(v), offset)
}

// Number of rows which fit completely; 0 before the first layout.
@(private = "file")
full_rows :: proc(v: ^File_View) -> int {
	return int(viewport(v).virt_list.metrics.viewport_size / FILE_ROW_HEIGHT)
}

// Scrolls `row` to the nearer edge if it is not completely visible.
@(private = "file")
scroll_to_row :: proc(v: ^File_View, row: int) {
	TOLERANCE :: 0.5
	top := list_offset(v)
	row_top := f64(row * FILE_ROW_HEIGHT)
	height := f64(viewport(v).virt_list.metrics.viewport_size)
	full := full_rows(v)
	if row_top < top - TOLERANCE || full == 0 {
		request_top_row(v, row)
	} else if row_top + FILE_ROW_HEIGHT > top + height + TOLERANCE {
		request_top_row(v, row + 1 - full)
	}
}

// Moves the selection for the key event `id` of the list.
@(private = "file")
move_selection :: proc(v: ^File_View, id: yg.Event_Id) {
	e := &v.sys.events
	count := file_state_selectable_count(&v.state)
	if count == 0 {
		return
	}
	page := max(2, full_rows(v)) - 1
	row := v.state.selected
	target: int
	switch id {
	case e.key_home:
		target = 0
	case e.key_end:
		target = count - 1
	case e.key_up:
		target = row - 1
	case e.key_down:
		target = row + 1
	case e.key_page_up:
		target = row - page
	case e.key_page_down:
		target = row + page
	case:
		return
	}
	if row < 0 && id != e.key_home && id != e.key_end {
		target = 0
	}
	target = clamp(target, 0, count - 1)
	select_row(v, target)
	scroll_to_row(v, target)
}

// The letters add up while they are typed quickly.
@(private = "file")
find_typed :: proc(v: ^File_View, key: sdl.Keycode) {
	now := yg.clock_now_ns(v.card.ui.timers.clock)
	if now - v.typed_ns >= TYPED_TIMEOUT_MS * 1_000_000 {
		clear(&v.typed_prefix)
	}
	v.typed_ns = now
	b := strings.Builder{v.typed_prefix}
	strings.write_rune(&b, rune(key))
	v.typed_prefix = b.buf
	row := file_state_find_prefix(&v.state, string(v.typed_prefix[:]))
	if row >= 0 {
		select_row(v, row)
		scroll_to_row(v, row)
	}
}

// Gives the list the rows of the state, if they are others, and shows the
// selected one.
@(private = "file")
sync_list :: proc(v: ^File_View) {
	if v.listed == v.state.rows_version {
		return
	}
	v.listed = v.state.rows_version
	// binds the rows again even if their number is the same
	yg.virt_list_reset(viewport(v))
	selected := max(0, v.state.selected)
	full := full_rows(v)
	// around the middle if the list has to scroll
	request_top_row(v, 0 if selected < full else selected - full / 2)
}

@(private = "file")
show_checked :: proc(w: ^yg.Widget, checked: bool) {
	if yg.assign_if_changed(&w.state_look.is_checked, checked) {
		yg.widget_update(w, .Visuals)
		yg.ui_request_system_update(w.ui)
	}
}

// Brings everything which depends on the state up to date.
@(private = "file")
refresh :: proc(v: ^File_View) {
	m := &v.state
	sync_list(v)
	for row in viewport(v).children {
		if row.hidden || row.releasing {
			continue
		}
		if index, ok := yg.virt_list_row_index(row); ok {
			show_checked(row, index == m.selected)
		}
	}

	text: string
	error := m.notice != ""
	switch {
	case error:
		text = m.notice
	case m.status == .Reading:
		text = "Reading..."
	case m.status == .Failed:
		text, error = m.error, true
	case file_state_directory(m) != "" && len(m.rows) == 0:
		text = "No matching files"
	}
	yg.widget_update_caption(v.status, text)
	set_color(
		v.status,
		yg.Color_Role.Danger if error else yg.Color_Role.Text_Muted,
	)

	for arrow, column in v.sort_arrows {
		shown := m.sort_column == column
		yg.widget_update_visibility(arrow, shown)
		icon := yg.Vector_Icon {
			fill = "M6 8L12 16L18 8Z" if m.descending else "M6 16L12 8L18 16Z",
		}
		if shown && yg.widget_set_icon(arrow, icon) {
			yg.widget_update(arrow, .Visuals)
		}
	}
	for button, i in v.place_buttons {
		show_checked(button, v.places[i].path == file_state_directory(m))
	}
	checkbox_model_set_checked(v.hidden_model, m.show_hidden)
	if v.folder_place != nil && yg.ui_widget(v.card.ui, v.folder_card) != nil {
		place := strings.concatenate(
			{"In ", dir_label(v.folder_dir)},
			context.temp_allocator,
		)
		yg.widget_update_caption(v.folder_place, place)
		yg.widget_update_caption(v.folder_error, v.folder_problem)
		yg.widget_update_visibility(v.folder_error, v.folder_problem != "")
	}
	sync_preview(v)
}

@(private = "file")
sync_preview :: proc(v: ^File_View) {
	if v.preview.show == nil {
		return
	}
	m := &v.state
	path: string
	if dialog_is_open(v.card.ui, v.card) &&
	   m.selected >= 0 &&
	   !file_state_entry(m, m.selected).is_dir {
		path = file_state_path(m, m.selected)
	}
	if path == v.preview_path {
		return
	}
	set_string(v, &v.preview_path, path)
	if path != "" {
		v.preview.show(v.preview.data, v.preview_path)
	} else if v.preview.clear != nil {
		v.preview.clear(v.preview.data)
	}
}

@(private = "file")
accept :: proc(v: ^File_View) {
	m := &v.state
	file_state_set_notice(m, "")
	if m.status == .Reading {
		// e.g. a click on the button after typing a path: it is about the
		// directory being read, which has no selected file to open yet
		if m.mode != .Open_File {
			v.pending = .Accept
		}
		return
	}
	if file_state_directory(m) == "" {
		return
	}
	row := m.selected
	switch m.mode {
	case .Open_File:
		if row < 0 {
			file_state_set_notice(m, "Select a file")
		} else {
			open_row(v, row)
		}
	case .Select_Directory:
		path := file_state_directory(m)
		if row >= 0 {
			path = file_state_path(m, row)
		}
		close_dialog(v, true, path)
	case .Save_File:
		if v.name_text.text == "" && row >= 0 {
			open_row(v, row)
		} else {
			accept_name(v)
		}
	}
}

@(private = "file")
refuse_name :: proc(v: ^File_View, error: string) {
	file_state_set_notice(&v.state, error)
	yg.ui_focus_widget(v.card.ui, v.name_field)
}

// The real name of the selected file if `typed` is its label, else `typed`
// with the suffix of the filter.
@(private = "file")
real_name :: proc(v: ^File_View, typed: string) -> string {
	m := &v.state
	if m.selected >= 0 {
		item := file_state_entry(m, m.selected)
		if !item.is_dir && item.label == typed {
			return strings.clone(item.name, context.temp_allocator)
		}
	}
	if len(m.filters) == 0 {
		return strings.clone(typed, context.temp_allocator)
	}
	return file_name_with_suffix(typed, m.filters[m.filter])
}

// Accepts the name in the name field, asking before a file is replaced.
@(private = "file")
accept_name :: proc(v: ^File_View) {
	typed := v.name_text.text
	if error := file_name_error(typed); error != "" {
		refuse_name(v, error)
		return
	}
	name := real_name(v, typed)
	directory := file_state_directory(&v.state)
	path := dir_path_join(directory, name)
	if dir_exists(path) {
		refuse_name(
			v,
			strings.concatenate(
				{"This is a directory: ", dir_label(name)},
				context.temp_allocator,
			),
		)
		return
	}
	// listed ones include broken symlinks, which `stat` does not find
	info: posix.stat_t
	cpath := strings.clone_to_cstring(path, context.temp_allocator)
	exists := posix.stat(cpath, &info) == .OK
	if v.state.listing != nil {
		for item in v.state.listing.items {
			exists |= item.name == name
		}
	}
	if exists {
		ask_replace(v, path, name)
	} else {
		close_dialog(v, true, path)
	}
}

@(private = "file")
ask_replace :: proc(v: ^File_View, path, name: string) {
	ui := v.card.ui
	set_string(v, &v.replace_path, path)
	box := message_box(
		ui,
		yg.ui_layer(ui, .Dialog),
		{
			name = "replace_box",
			title = "Replace file",
			message = strings.concatenate(
				{
					"Replace ",
					dir_label(name),
					"?\n\nThis file already exists in\n",
					dir_label(file_state_directory(&v.state)),
				},
				context.temp_allocator,
			),
			buttons = .Yes_No,
			default_button = 2,
			icon = .Warning,
			event = v.sys.events.replace_chosen,
		},
	)
	v.replace_box = box.handle
	dialog_show(ui, box)
}

// The message box has closed itself.
@(private = "file")
finish_replace :: proc(v: ^File_View, answer: Message_Box_Result) {
	path := strings.clone(v.replace_path, context.temp_allocator)
	close_nested(v)
	if answer == .Yes {
		close_dialog(v, true, path)
	} else {
		yg.ui_focus_widget(v.card.ui, v.name_field)
	}
}

@(private = "file")
close_nested :: proc(v: ^File_View) {
	ui := v.card.ui
	if folder := yg.ui_widget(ui, v.folder_card); folder != nil {
		dialog_close(ui, folder)
	}
	if box := yg.ui_widget(ui, v.replace_box); box != nil {
		v.replace_box = {}
		set_string(v, &v.replace_path, "")
		yg.ui_release_widget(ui, box)
	}
}

// Closes the dialog, then sends the result.
@(private = "file")
close_dialog :: proc(v: ^File_View, accepted: bool, path: string) {
	ui := v.card.ui
	v.read_number = 0
	v.pending = .None
	result := File_Dialog_Result {
		accepted     = accepted,
		path         = strings.clone(path, ui.allocator),
		filter_index = v.state.filter,
	}
	close_nested(v)
	dialog_close(ui, v.card)
	if v.event == 0 {
		delete(result.path, ui.allocator)
		return
	}
	yg.ui_send_event(
		ui,
		{
			data = yg.View_Data {
				v.event,
				v.card.handle,
				v.card.handle,
				yg.payload_make(result),
			},
			// frees the path
			destroy = proc(ev: ^yg.App_Event) {
				data, _ := ev.data.(yg.View_Data)
				r, _ := yg.payload_get(data.payload, File_Dialog_Result)
				delete(r.path, ev.allocator)
			},
			allocator = ui.allocator,
		},
	)
}

@(private = "file")
ask_folder_name :: proc(v: ^File_View) {
	ui := v.card.ui
	if v.state.status == .Reading {
		v.pending = .New_Folder
		return
	}
	folder := yg.ui_widget(ui, v.folder_card)
	directory := file_state_directory(&v.state)
	if folder == nil || directory == "" {
		return
	}
	set_string(v, &v.folder_dir, directory)
	v.folder_problem = ""
	set_text(v, v.folder_name, &v.folder_owned, "")
	dialog_show(ui, folder)
	yg.ui_focus_widget(ui, v.folder_field)
}

@(private = "file")
close_folder_dialog :: proc(v: ^File_View) {
	ui := v.card.ui
	dialog_close(ui, yg.ui_widget(ui, v.folder_card))
	yg.ui_focus_widget(ui, v.list)
}

@(private = "file")
create_folder :: proc(v: ^File_View) {
	name := v.folder_name.text
	error := file_name_error(name)
	if error == "" {
		path := dir_path_join(v.folder_dir, name)
		cpath := strings.clone_to_cstring(path, context.temp_allocator)
		all := posix.mode_t {
			.IRUSR,
			.IWUSR,
			.IXUSR,
			.IRGRP,
			.IWGRP,
			.IXGRP,
			.IROTH,
			.IWOTH,
			.IXOTH,
		}
		if posix.mkdir(cpath, all) != .OK {
			#partial switch posix.errno() {
			case .EEXIST:
				error = "This name already exists"
			case .EACCES, .EPERM:
				error = "No permission to create a folder here"
			case .ENAMETOOLONG:
				error = "The name is too long"
			case .ENOENT:
				error = "The directory does not exist any more"
			case .ENOSPC:
				error = "The disk is full"
			case .EROFS:
				error = "The disk is read-only"
			case:
				error = "The folder cannot be created"
			}
		}
	}
	if error != "" {
		// static
		v.folder_problem = error
		yg.ui_focus_widget(v.card.ui, v.folder_field)
		return
	}
	created := strings.clone(name, context.temp_allocator)
	close_folder_dialog(v)
	start_read(v, v.folder_dir, created)
}

@(private = "file")
handle_folder_event :: proc(v: ^File_View, data: yg.View_Data) {
	e := &v.sys.events
	switch data.id {
	case e.folder_name_edited:
		if p, ok := yg.payload_get(data.payload, yg.Text_Edit_Payload); ok {
			set_text(v, v.folder_name, &v.folder_owned, p.text)
		}
	case e.press_create_folder:
		create_folder(v)
	case e.press_cancel_folder, v.sys.cancel:
		close_folder_dialog(v)
	}
}

@(private = "file")
handle_card_event :: proc(v: ^File_View, data: yg.View_Data) {
	e := &v.sys.events
	ui := v.card.ui
	switch data.id {
	case e.resized:
		v.user_size = true
		if size, ok := yg.payload_get(data.payload, Resize_Grip_Size); ok {
			yg.widget_update_visibility(
				v.preview_pane,
				size.width >= FILE_PREVIEW_MIN_CARD,
			)
		}
	case e.list_moved:
		v.requested_offset = nil
	case e.path_edited:
		if p, ok := yg.payload_get(data.payload, yg.Text_Edit_Payload); ok {
			open_typed_path(v, p.text)
		}
	case e.name_edited:
		if p, ok := yg.payload_get(data.payload, yg.Text_Edit_Payload); ok {
			set_text(v, v.name_text, &v.name_owned, p.text)
			file_state_set_notice(&v.state, "")
		}
	case e.replace_chosen:
		if r, ok := yg.payload_get(data.payload, Message_Box_Result); ok {
			finish_replace(v, r)
		}
	case e.press_accept:
		// Enter in the path field only goes there
		if yg.ui_focused_widget(ui) != v.path_field {
			accept(v)
		}
	case e.press_cancel, v.sys.cancel:
		close_dialog(v, false, "")
	case:
		file_state_set_notice(&v.state, "")
		handle_list_event(v, data)
	}
}

@(private = "file")
handle_list_event :: proc(v: ^File_View, data: yg.View_Data) {
	e := &v.sys.events
	ui := v.card.ui
	w := yg.ui_widget(ui, data.widget)
	switch data.id {
	case e.click_row:
		mouse, ok := yg.payload_get(data.payload, yg.Mouse_Event_Value)
		if ok && w != nil {
			click_row(v, w, mouse.clicks)
		}
	case e.key_typed:
		if key, ok := yg.payload_get(data.payload, sdl.Keycode); ok {
			find_typed(v, key)
		}
	case e.key_enter:
		if v.state.selected >= 0 {
			open_row(v, v.state.selected)
		}
	case e.press_up:
		go_up(v)
	case e.press_place:
		for button, i in v.place_buttons {
			if button == w {
				path := dir_normalized_path(v.places[i].path)
				start_read(v, path, "")
			}
		}
	case e.press_new_folder:
		ask_folder_name(v)
	case e.toggle_hidden:
		file_state_set_show_hidden(&v.state, !v.state.show_hidden)
	case e.filter_changed:
		if p, ok := yg.payload_get(data.payload, Combobox_Selection); ok {
			file_state_set_filter(&v.state, p.index)
		}
	case e.sort_name:
		file_state_toggle_sort(&v.state, .Name)
	case e.sort_size:
		file_state_toggle_sort(&v.state, .Size)
	case e.sort_modified:
		file_state_toggle_sort(&v.state, .Modified)
	case:
		move_selection(v, data.id)
	}
}

@(private = "file")
is_own_event :: proc(s: ^File_System, id: yg.Event_Id) -> bool {
	e := &s.events
	switch id {
	case e.press_accept, e.press_cancel, e.press_up, e.press_new_folder,
	     e.press_place, e.sort_name, e.sort_size, e.sort_modified,
	     e.toggle_hidden, e.path_edited, e.name_edited, e.filter_changed,
	     e.click_row, e.list_moved, e.key_up, e.key_down, e.key_page_up,
	     e.key_page_down, e.key_home, e.key_end, e.key_enter, e.key_typed,
	     e.folder_name_edited, e.press_create_folder, e.press_cancel_folder,
	     e.replace_chosen, e.resized, s.cancel:
		return true
	}
	return false
}

// The dialog which `w` belongs to, also as a part of a nested one.
@(private = "file")
view_above :: proc(s: ^File_System, w: ^yg.Widget) -> ^File_View {
	for p := w; p != nil; p = p.parent {
		if v := file_view(p); v != nil {
			return v
		}
		if v := (^File_View)(view_data(p, &FOLDER_VIEW)); v != nil {
			return v
		}
		// the message box has its own view
		for handle in s.cards {
			card := yg.ui_widget(s.ui, handle)
			v := file_view(card)
			if v != nil && v.replace_box == p.handle {
				return v
			}
		}
	}
	return nil
}

// Hands the answers of the readers to the dialogs which wait for them; late
// ones are dropped.
@(private = "file")
take_results :: proc(s: ^File_System) {
	for {
		result, ok := dir_mailbox_take(s.mailbox)
		if !ok {
			break
		}
		waiting: ^File_View
		for handle in s.cards {
			v := file_view(yg.ui_widget(s.ui, handle))
			if v != nil && v.read_number == result.number {
				waiting = v
			}
		}
		if waiting == nil {
			dir_listing_destroy(result.listing, runtime.heap_allocator())
			continue
		}
		finish_read(waiting, result.listing)
		refresh(waiting)
	}
}

@(private)
file_require_system :: proc(
	ui: ^yg.Ui,
	loc := #caller_location,
) -> ^File_System {
	if s := yg.ui_find_system(ui, &FILE_PROCS); s != nil {
		return (^File_System)(s.data)
	}
	s := new(File_System, ui.allocator, loc)
	s.allocator = ui.allocator
	s.cards.allocator = ui.allocator
	s.procs = &FILE_PROCS
	s.data = s
	s.phases = {.Capture}
	s.mailbox = dir_mailbox_create()
	s.cancel = dialog_events(ui).cancel
	yg.event_set_register(ui, &s.events, "yoguilib.file_dialog", loc)
	yg.ui_register_system(ui, s, loc)
	return s
}

@(private = "file", rodata)
FILE_VIEW := yg.Widget_View_Procs {
	destroy = proc(data: rawptr) {
		v := (^File_View)(data)
		a := v.allocator
		file_state_destroy(&v.state)
		for filter, i in v.filters {
			for p in filter.patterns {
				delete(p, a)
			}
			delete(filter.patterns, a)
			delete(filter.name, a)
			delete(v.captions[i], a)
		}
		delete(v.filters, a)
		delete(v.captions, a)
		for type in v.type_icons {
			for suffix in type.suffixes {
				delete(suffix, a)
			}
			delete(type.suffixes, a)
		}
		delete(v.type_icons, a)
		for place in v.places {
			delete(place.name, a)
			delete(place.path, a)
		}
		delete(v.places, a)
		delete(v.place_buttons)
		delete(v.typed_prefix)
		delete(v.path_owned, a)
		delete(v.name_owned, a)
		delete(v.folder_owned, a)
		delete(v.read_path, a)
		delete(v.name_to_select, a)
		delete(v.preview_path, a)
		delete(v.replace_path, a)
		delete(v.folder_dir, a)
		free(v, a)
	},
}

// Of the folder dialog, which is released with the card.
@(private)
FOLDER_VIEW: yg.Widget_View_Procs

@(private = "file", rodata)
FILE_PROCS := yg.Widget_System_Procs {
	handle_capture_event = proc(
		sys: ^yg.Widget_System,
		ev: yg.App_Event,
		ctx: ^yg.System_Context,
	) -> (
		result: yg.System_Event_Result,
	) {
		data, ok := ev.data.(yg.View_Data)
		if !ok {
			return
		}
		s := (^File_System)(sys.data)
		if data.id == s.events.sidebar_wheel {
			area := yg.ui_widget(ctx.ui, data.widget)
			mouse, has := yg.payload_get(data.payload, yg.Mouse_Event_Value)
			if area != nil && area.scroll != nil && has {
				area.scroll.offset.y -= mouse.rel.y * 40
				yg.widget_update(area, .Layout)
				result = {true, true}
			}
			return
		}
		if !is_own_event(s, data.id) {
			return
		}
		v := view_above(s, yg.ui_widget(ctx.ui, data.widget))
		if v == nil {
			return
		}
		result = {true, true}
		// it may be queued behind the one which closed or covered the dialog
		if !dialog_is_open(ctx.ui, v.card) {
			return
		}
		top := dialog_active(ctx.ui)
		if top == v.card {
			handle_card_event(v, data)
		} else if top != nil && top.handle == v.folder_card {
			handle_folder_event(v, data)
		}
		refresh(v)
		return
	},
	on_timer = proc(
		sys: ^yg.Widget_System,
		ctx: ^yg.System_Context,
		id: yg.Timer_Id,
		dt: f32,
	) {
		s := (^File_System)(sys.data)
		take_results(s)
		waiting := false
		for handle in s.cards {
			v := file_view(yg.ui_widget(s.ui, handle))
			waiting |= v != nil && v.read_number != 0
		}
		if !waiting {
			yg.system_stop_timer(s, &s.timer)
			return
		}
		s.polls += 1
		if s.polls == FAST_POLLS {
			yg.system_stop_timer(s, &s.timer)
			s.timer = yg.system_start_timer(s, SLOW_POLL_MS, .Repeat)
		}
	},
	on_widget_released = proc(sys: ^yg.Widget_System, w: ^yg.Widget) {
		s := (^File_System)(sys.data)
		for handle, i in s.cards {
			if handle != w.handle {
				continue
			}
			unordered_remove(&s.cards, i)
			if v := (^File_View)(view_data(w, &FILE_VIEW)); v != nil {
				ui := s.ui
				yg.ui_release_widget(ui, yg.ui_widget(ui, v.folder_card))
				yg.ui_release_widget(ui, yg.ui_widget(ui, v.replace_box))
			}
			return
		}
	},
	destroy = proc(sys: ^yg.Widget_System) {
		s := (^File_System)(sys.data)
		// a reader which is still blocked keeps the mailbox
		dir_mailbox_close(s.mailbox)
		delete(s.cards)
		yg.system_free(s)
	},
}
