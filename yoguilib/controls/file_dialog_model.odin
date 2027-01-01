package controls

// The state of a file dialog and the pure procs behind it: filtering, sorting,
// search, texts and typed names.

import "base:runtime"
import "core:path/slashpath"
import "core:strings"

import "../render"

File_Dialog_Mode :: enum u8 {
	// An existing file.
	Open_File,
	// A file to write, with a name typed by the user.
	Save_File,
	// A directory. Files are listed but cannot be selected.
	Select_Directory,
}

// Files matching any of the patterns are listed.
File_Filter :: struct {
	// What the files are, e.g. "Video containers".
	name:     string,
	// Globs for the whole file name, ignoring case, e.g. "*.mov": `*`, `?`
	// and `[a-z]`, `[^a-z]`. None matches every file.
	patterns: []string,
}

File_Sort_Column :: enum u8 {
	Name,
	Size,
	Modified,
}

File_Status :: enum u8 {
	// The entries are those of the directory.
	Ready,
	// A directory is being read; the entries are still the old ones.
	Reading,
	// Reading failed (`error`); the entries are still the old ones.
	Failed,
}

File_Row_Options :: struct {
	mode:        File_Dialog_Mode,
	// Ignored when selecting a directory.
	patterns:    []string,
	show_hidden: bool,
	sort_column: File_Sort_Column,
	descending:  bool,
}

// Rows are the entries shown, in order. The selection follows its entry by
// name when the rows change and is cleared if the entry is no longer shown.
File_State :: struct {
	allocator:   runtime.Allocator,
	mode:        File_Dialog_Mode,
	// Of the shown directory; nil before the first one. Owned.
	listing:     ^Dir_Listing,
	// Of `listing`.
	listing_allocator: runtime.Allocator,
	// Indices into `listing.items`.
	rows:        [dynamic]int,
	// Counts the changes of `rows`.
	rows_version: u64,
	// A row, -1 for none.
	selected:    int,
	sort_column: File_Sort_Column,
	descending:  bool,
	// Borrowed.
	filters:     []File_Filter,
	filter:      int,
	show_hidden: bool,
	status:      File_Status,
	// Owned.
	error:       string,
	// What the user has to correct before accepting. Owned.
	notice:      string,
}

file_state_init :: proc(m: ^File_State, allocator := context.allocator) {
	m^ = {
		allocator = allocator,
		selected  = -1,
	}
	m.rows.allocator = allocator
}

file_state_destroy :: proc(m: ^File_State) {
	dir_listing_destroy(m.listing, m.listing_allocator)
	delete(m.rows)
	delete(m.error, m.allocator)
	delete(m.notice, m.allocator)
	m^ = {}
}

file_state_directory :: proc(m: ^File_State) -> string {
	return m.listing.path if m.listing != nil else ""
}

// The entry shown in `row`, which must exist.
file_state_entry :: proc(m: ^File_State, row: int) -> ^Dir_Item {
	return &m.listing.items[m.rows[row]]
}

file_state_path :: proc(
	m: ^File_State,
	row: int,
	allocator := context.temp_allocator,
) -> string {
	return dir_path_join(
		m.listing.path,
		file_state_entry(m, row).name,
		allocator,
	)
}

// False for files when selecting a directory.
file_state_is_selectable :: proc(m: ^File_State, row: int) -> bool {
	return m.mode != .Select_Directory || file_state_entry(m, row).is_dir
}

// Number of rows which can be selected; they come first.
file_state_selectable_count :: proc(m: ^File_State) -> int {
	n := len(m.rows)
	for n > 0 && !file_state_is_selectable(m, n - 1) {
		n -= 1
	}
	return n
}

file_state_set_mode :: proc(m: ^File_State, mode: File_Dialog_Mode) {
	if m.mode != mode {
		name := selected_name(m)
		m.mode = mode
		refresh_rows(m, name)
	}
}

// The filters are borrowed; chooses the first one.
file_state_set_filters :: proc(m: ^File_State, filters: []File_Filter) {
	name := selected_name(m)
	m.filters, m.filter = filters, 0
	refresh_rows(m, name)
}

file_state_set_filter :: proc(m: ^File_State, index: int) {
	if index != m.filter && index >= 0 && index < len(m.filters) {
		name := selected_name(m)
		m.filter = index
		refresh_rows(m, name)
	}
}

file_state_set_show_hidden :: proc(m: ^File_State, value: bool) {
	if m.show_hidden != value {
		name := selected_name(m)
		m.show_hidden = value
		refresh_rows(m, name)
	}
}

// Sorts by `column`: ascending, or reversed if it already is the sort column.
file_state_toggle_sort :: proc(m: ^File_State, column: File_Sort_Column) {
	name := selected_name(m)
	m.descending = m.sort_column == column && !m.descending
	m.sort_column = column
	refresh_rows(m, name)
}

// Selects `row`, -1 for none; ignored if it cannot be selected.
file_state_select :: proc(m: ^File_State, row: int) {
	if row < 0 {
		m.selected = -1
	} else if row < len(m.rows) && file_state_is_selectable(m, row) {
		m.selected = row
	}
}

// Selects the entry with this real name. False, keeping the selection, if it
// is not shown or cannot be selected.
file_state_select_name :: proc(m: ^File_State, name: string) -> bool {
	row := row_from_name(m, name)
	if row >= 0 {
		m.selected = row
	}
	return row >= 0
}

// The first row whose name starts with `prefix`, ignoring case, if it can be
// selected; -1 otherwise.
file_state_find_prefix :: proc(m: ^File_State, prefix: string) -> int {
	if prefix == "" || m.listing == nil {
		return -1
	}
	key, _ := strings.to_lower(prefix, context.temp_allocator)
	for index, row in m.rows {
		if strings.has_prefix(m.listing.items[index].key, key) {
			// directories come first: after a file there is none left
			return row if file_state_is_selectable(m, row) else -1
		}
	}
	return -1
}

file_state_start_reading :: proc(m: ^File_State) {
	set_status(m, .Reading, "")
}

// `error` tells the user why; cloned.
file_state_fail :: proc(m: ^File_State, error: string) {
	set_status(m, .Failed, error)
}

// Takes over `listing`, allocated with `allocator`; nil shows nothing. The
// selection is kept only if the directory is the shown one.
file_state_show :: proc(
	m: ^File_State,
	listing: ^Dir_Listing,
	allocator := context.allocator,
) {
	name: string
	if listing != nil && listing.path == file_state_directory(m) {
		name = strings.clone(selected_name(m), context.temp_allocator)
	}
	dir_listing_destroy(m.listing, m.listing_allocator)
	m.listing, m.listing_allocator = listing, allocator
	set_status(m, .Ready, "")
	refresh_rows(m, name)
}

file_state_set_notice :: proc(m: ^File_State, notice: string) {
	if m.notice != notice {
		delete(m.notice, m.allocator)
		m.notice = strings.clone(notice, m.allocator)
	}
}

// The indices of the entries to show, in order.
file_rows :: proc(
	entries: []Dir_Item,
	options: File_Row_Options,
	rows: ^[dynamic]int,
) {
	Key :: struct {
		item:       ^Dir_Item,
		index:      int,
		column:     File_Sort_Column,
		descending: bool,
	}
	// directories first, then the column; equal ones by name
	before :: proc(a, b: Key) -> bool {
		x, y := a.item, b.item
		if x.is_dir != y.is_dir {
			return x.is_dir
		}
		order: int
		switch a.column {
		case .Name:
			order = strings.compare(x.key, y.key)
		case .Size:
			order = compare_maybe(x.size, y.size)
		case .Modified:
			order = compare_maybe(x.mod_time, y.mod_time)
		}
		if order != 0 {
			return order > 0 if a.descending else order < 0
		}
		if x.key != y.key {
			return x.key < y.key
		}
		return x.name < y.name if x.name != y.name else a.index < b.index
	}
	patterns: []string
	if options.mode != .Select_Directory {
		patterns = make(
			[]string,
			len(options.patterns),
			context.temp_allocator,
		)
		for p, i in options.patterns {
			patterns[i], _ = strings.to_lower(p, context.temp_allocator)
		}
	}
	keys := make([dynamic]Key, context.temp_allocator)
	for &entry, i in entries {
		if !options.show_hidden && strings.has_prefix(entry.name, ".") {
			continue
		}
		if entry.is_dir || matches(entry.key, patterns) {
			append(
				&keys,
				Key{&entry, i, options.sort_column, options.descending},
			)
		}
	}
	render.sort_small(keys[:], before)
	clear(rows)
	for k in keys {
		append(rows, k.index)
	}
}

// `month-day` in `current_year`, else `year-month-day`.
file_date_text :: proc(
	year, month, day, current_year: int,
	allocator := context.temp_allocator,
) -> string {
	b := strings.builder_make(0, 10, allocator)
	digits :: proc(b: ^strings.Builder, value, count: int) {
		d := 1
		for _ in 1 ..< count {
			d *= 10
		}
		for ; d > 0; d /= 10 {
			strings.write_byte(b, '0' + u8(value / d % 10))
		}
	}
	if year != current_year {
		digits(&b, year, 4)
		strings.write_byte(&b, '-')
	}
	digits(&b, month, 2)
	strings.write_byte(&b, '-')
	digits(&b, day, 2)
	return strings.to_string(b)
}

// Why `name` cannot name a new file or directory, empty if it can.
file_name_error :: proc(name: string) -> string {
	switch {
	case strings.trim_space(name) == "":
		return "Enter a name"
	case name == "." || name == "..":
		return "This name is reserved"
	case strings.index_byte(name, '/') >= 0:
		return "A name cannot contain /"
	case strings.index_byte(name, 0) >= 0:
		return "A name cannot contain a null character"
	}
	return ""
}

// `name` with a suffix of `filter` if no pattern of it matches. The suffix is
// that of the first pattern like "*.mkv"; without one the name is kept.
file_name_with_suffix :: proc(
	name: string,
	filter: File_Filter,
	allocator := context.temp_allocator,
) -> string {
	lower, _ := strings.to_lower(name, context.temp_allocator)
	patterns := make([]string, len(filter.patterns), context.temp_allocator)
	for p, i in filter.patterns {
		patterns[i], _ = strings.to_lower(p, context.temp_allocator)
	}
	if matches(lower, patterns) {
		return strings.clone(name, allocator)
	}
	for p in filter.patterns {
		if strings.has_prefix(p, "*.") &&
		   len(p) > 2 &&
		   strings.index_any(p[1:], "*?[]{}") < 0 {
			return strings.concatenate({name, p[1:]}, allocator)
		}
	}
	return strings.clone(name, allocator)
}

// The normalized absolute path for text typed by the user: relative to
// `directory`, or to `home` if it is `~` or starts with `~/`. `..` is resolved
// without looking at symlinks. Both directories must be absolute.
file_typed_path :: proc(
	typed, directory, home: string,
	allocator := context.temp_allocator,
) -> string {
	path: string
	switch {
	case typed == "~" || strings.has_prefix(typed, "~/"):
		path = strings.concatenate(
			{home, "/", typed[1:]},
			context.temp_allocator,
		)
	case strings.has_prefix(typed, "/"):
		path = typed
	case:
		path = dir_path_join(directory, typed)
	}
	return dir_normalized_path(path, allocator)
}

@(private = "file")
matches :: proc(key: string, patterns: []string) -> bool {
	for p in patterns {
		if ok, _ := slashpath.match(p, key); ok {
			return true
		}
	}
	return len(patterns) == 0
}

// Nil is less than any value.
@(private = "file")
compare_maybe :: proc(a, b: Maybe($T)) -> int {
	x, has_x := a.?
	y, has_y := b.?
	if !has_x || !has_y {
		return int(has_x) - int(has_y)
	}
	return -1 if x < y else 1 if x > y else 0
}

// Borrowed from the listing, empty for none.
@(private = "file")
selected_name :: proc(m: ^File_State) -> string {
	if m.selected < 0 {
		return ""
	}
	return file_state_entry(m, m.selected).name
}

// No entry has an empty name.
@(private = "file")
row_from_name :: proc(m: ^File_State, name: string) -> int {
	for _, row in m.rows {
		if file_state_entry(m, row).name == name {
			return row if file_state_is_selectable(m, row) else -1
		}
	}
	return -1
}

// Computes the rows again and selects `name` if possible.
@(private = "file")
refresh_rows :: proc(m: ^File_State, name: string) {
	entries: []Dir_Item
	if m.listing != nil {
		entries = m.listing.items
	}
	options := File_Row_Options {
		mode        = m.mode,
		show_hidden = m.show_hidden,
		sort_column = m.sort_column,
		descending  = m.descending,
	}
	if len(m.filters) > 0 {
		options.patterns = m.filters[m.filter].patterns
	}
	file_rows(entries, options, &m.rows)
	m.rows_version += 1
	m.selected = row_from_name(m, name)
}

@(private = "file")
set_status :: proc(m: ^File_State, status: File_Status, error: string) {
	m.status = status
	if m.error != error {
		delete(m.error, m.allocator)
		m.error = strings.clone(error, m.allocator)
	}
}
