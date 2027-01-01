// File dialogs over temporary directories, with `HOME` inside them.
package gl_tests

import "core:os"
import "core:strings"
import "core:sync"
import "core:testing"
import "core:time"
import sdl "vendor:sdl3"

import yg "../../yoguilib"
import "../../yoguilib/controls"

@(private = "file")
Bed :: struct {
	using f:     Dlg_Fx,
	root:        string,
	home, xdg:   string,
	had_home:    bool,
	had_xdg:     bool,
}

@(private = "file")
path_of :: proc(b: ^Bed, name: string) -> string {
	return controls.dir_path_join(b.root, name)
}

@(private = "file")
bed_init :: proc(
	b: ^Bed,
	t: ^testing.T,
	width := 900,
	height := 640,
) -> bool {
	// after the window: the GL driver keeps its cache under `HOME`
	if !dlg_init(&b.f, t, width, height) {
		return false
	}
	root, err := os.make_directory_temp(
		"",
		"yoguilib_dialog_*",
		context.allocator,
	)
	testing.expect(t, err == nil)
	b.root = root
	b.home, b.had_home = os.lookup_env("HOME", context.allocator)
	b.xdg, b.had_xdg = os.lookup_env("XDG_CONFIG_HOME", context.allocator)
	os.set_env("HOME", root)
	os.set_env("XDG_CONFIG_HOME", "")
	os.make_directory(path_of(b, "alpha"))
	os.make_directory(path_of(b, "beta"))
	files := [?][2]string {
		{"alpha/inner.mkv", ""},
		{"clip.mkv", "123"},
		{"movie.mp4", "12"},
		{"notes.txt", "1"},
		{".hidden.mkv", ""},
	}
	for file in files {
		testing.expect(
			t,
			os.write_entire_file(path_of(b, file[0]), file[1]) == nil,
		)
	}
	b.file_result = controls.file_dialog_events(&b.host).result.id
	return true
}

@(private = "file")
bed_destroy :: proc(b: ^Bed) {
	dlg_destroy(&b.f)
	if b.had_home {
		os.set_env("HOME", b.home)
	} else {
		os.unset_env("HOME")
	}
	if b.had_xdg {
		os.set_env("XDG_CONFIG_HOME", b.xdg)
	} else {
		os.unset_env("XDG_CONFIG_HOME")
	}
	os.remove_all(b.root)
	delete(b.root)
	delete(b.home)
	delete(b.xdg)
}

@(private = "file")
MKV := []string{"*.mkv"}
@(private = "file")
filters :: proc() -> []controls.File_Filter {
	out := make([]controls.File_Filter, 2, context.temp_allocator)
	out[0] = {"Matroska", MKV}
	out[1] = {"All files", nil}
	return out
}

@(private = "file")
make_dialog :: proc(
	b: ^Bed,
	desc: controls.File_Dialog_Desc,
) -> ^yg.Widget {
	return controls.file_dialog(&b.host, b.layers.dialog, desc)
}

// Frames until no directory is being read.
@(private = "file")
wait :: proc(b: ^Bed, card: ^yg.Widget) {
	for _ in 0 ..< 2000 {
		dlg_frame(&b.f)
		if !controls.file_dialog_is_reading(card) {
			break
		}
		time.sleep(time.Millisecond)
	}
	dlg_settle(&b.f)
}

@(private = "file")
show :: proc(
	b: ^Bed,
	card: ^yg.Widget,
	directory: string,
	file_name := "",
) {
	controls.file_dialog_show(&b.host, card, directory, file_name)
	wait(b, card)
	dlg_take(&b.f)
}

@(private = "file")
find :: proc(card: ^yg.Widget, name: string) -> ^yg.Widget {
	w := yg.widget_find(card, name)
	assert(w != nil, name)
	return w
}

@(private = "file")
labels :: proc(card: ^yg.Widget) -> string {
	m := controls.file_dialog_state(card)
	out := make([]string, len(m.rows), context.temp_allocator)
	for _, i in m.rows {
		out[i] = controls.file_state_entry(m, i).label
	}
	return strings.join(out, " ", context.temp_allocator)
}

@(private = "file")
selected :: proc(card: ^yg.Widget) -> string {
	m := controls.file_dialog_state(card)
	if m.selected < 0 {
		return ""
	}
	return controls.file_state_entry(m, m.selected).label
}

@(private = "file")
row_widget :: proc(card: ^yg.Widget, index: int) -> ^yg.Widget {
	view := controls.virt_list_viewport(find(card, "list"))
	for row in view.children {
		if i, ok := yg.virt_list_row_index(row);
		   ok && i == index && !row.hidden {
			return row
		}
	}
	return nil
}

// A double click is two presses.
@(private = "file")
click_row :: proc(b: ^Bed, card: ^yg.Widget, index: int, clicks: u8 = 1) {
	row := row_widget(card, index)
	assert(row != nil, "row is not shown")
	dlg_click(&b.f, row, clicks)
	wait(b, card)
}

@(private = "file")
click :: proc(b: ^Bed, card: ^yg.Widget, name: string) {
	dlg_click(&b.f, find(card, name))
}

@(private = "file")
key :: proc(
	b: ^Bed,
	card: ^yg.Widget,
	code: sdl.Keycode,
	scancode: sdl.Scancode,
	mod: sdl.Keymod = {},
) {
	dlg_tap(&b.f, code, scancode, mod)
	wait(b, card)
}

@(private = "file")
field_text :: proc(b: ^Bed, card: ^yg.Widget, name: string) -> string {
	w := find(card, name)
	return w.text_edit.model.model.text
}

@(private = "file")
status :: proc(card: ^yg.Widget) -> string {
	return find(card, "status").text.caption
}

// The one result sent since the last take.
@(private = "file")
expect_result :: proc(
	b: ^Bed,
	t: ^testing.T,
	accepted: bool,
	path: string,
	filter := 0,
	loc := #caller_location,
) {
	seen := dlg_take(&b.f)
	testing.expect_value(t, len(seen), 1, loc = loc)
	if len(seen) != 1 {
		return
	}
	testing.expect_value(t, seen[0].id, b.file_result, loc = loc)
	r, _ := yg.payload_get(seen[0].payload, controls.File_Dialog_Result)
	testing.expect_value(t, r.accepted, accepted, loc = loc)
	testing.expect_value(t, seen[0].path, path, loc = loc)
	testing.expect_value(t, r.filter_index, filter, loc = loc)
}

@(test)
test_file_dialog_open :: proc(t: ^testing.T) {
	b: Bed
	if !bed_init(&b, t) {
		return
	}
	defer bed_destroy(&b)
	os.make_directory(path_of(&b, ".config"))
	testing.expect(
		t,
		os.write_entire_file(
			path_of(&b, ".config/user-dirs.dirs"),
			"XDG_MUSIC_DIR=\"$HOME/beta\"\nXDG_VIDEOS_DIR=\"$HOME/no\"\n",
		) ==
		nil,
	)
	app := path_of(&b, "alpha")
	card := make_dialog(
		&b,
		{filters = filters(), places = {{"App", app}, {"Again", b.root}}},
	)
	show(&b, card, b.root)
	testing.expect_value(t, controls.file_dialog_directory(card), b.root)
	testing.expect_value(t, labels(card), "alpha beta clip.mkv")
	testing.expect_value(t, status(card), "")
	testing.expect_value(t, field_text(&b, card, "path_field"), b.root)
	testing.expect(t, yg.ui_focused_widget(&b.host) == find(card, "list"))
	testing.expect_value(t, card.rect.width, 820)
	testing.expect_value(t, card.rect.height, 560)

	// Home first, app places last, the shown one checked
	places := find(card, "places")
	captions := make([]string, len(places.children), context.temp_allocator)
	for p, i in places.children {
		captions[i] = p.text.caption
	}
	testing.expect_value(
		t,
		strings.join(captions, " ", context.temp_allocator),
		"Home beta / App",
	)
	testing.expect(t, places.children[0].state_look.is_checked)
	testing.expect(t, !places.children[3].state_look.is_checked)

	// the headers stand above the columns
	row := row_widget(card, 2)
	testing.expect_value(t, row.children[2].text.caption, "3 B")
	name := yg.widget_window_rect(row.children[1])
	header := yg.widget_window_rect(find(card, "sort_name"))
	testing.expect(t, header.x <= name.x && name.x - header.x <= 40)
	size := yg.widget_window_rect(row.children[2])
	header = yg.widget_window_rect(find(card, "sort_size"))
	testing.expect_value(
		t,
		header.x + header.width,
		size.x + size.width,
	)

	click(&b, card, "accept")
	testing.expect_value(t, status(card), "Select a file")
	click_row(&b, card, 2)
	testing.expect_value(t, selected(card), "clip.mkv")
	testing.expect_value(t, status(card), "")
	// the look follows without the pointer moving
	testing.expect(t, row_widget(card, 2).state_look.is_checked)
	testing.expect_value(t, len(dlg_take(&b.f)), 0)
	click_row(&b, card, 2, 2)
	expect_result(&b, t, true, path_of(&b, "clip.mkv"))
	testing.expect(t, !controls.dialog_is_open(&b.host, card))

	// a double click enters a directory, whose rows then count anew
	show(&b, card, b.root)
	click_row(&b, card, 0)
	click_row(&b, card, 0, 2)
	testing.expect_value(
		t,
		controls.file_dialog_directory(card),
		path_of(&b, "alpha"),
	)
	testing.expect_value(t, labels(card), "inner.mkv")
	testing.expect(t, places.children[3].state_look.is_checked)
	key(&b, card, sdl.K_BACKSPACE, .BACKSPACE)
	testing.expect_value(t, controls.file_dialog_directory(card), b.root)
	testing.expect_value(t, selected(card), "alpha")
	click(&b, card, "up")
	wait(&b, card)
	testing.expect_value(t, selected(card), os.base(b.root))
	dlg_click(&b.f, places.children[1])
	wait(&b, card)
	testing.expect_value(
		t,
		controls.file_dialog_directory(card),
		path_of(&b, "beta"),
	)
	testing.expect_value(t, status(card), "No matching files")
	click(&b, card, "cancel")
	expect_result(&b, t, false, "")

	// an entry to select, and single clicks
	yg.ui_settings_set_mouse_open_action(&b.host.settings, .Single_Click)
	show(&b, card, b.root, "clip.mkv")
	testing.expect_value(t, selected(card), "clip.mkv")
	click_row(&b, card, 0)
	testing.expect_value(
		t,
		controls.file_dialog_directory(card),
		path_of(&b, "alpha"),
	)
	// the second click of a habitual double click
	click_row(&b, card, 0, 2)
	testing.expect_value(t, len(dlg_take(&b.f)), 0)
	click_row(&b, card, 0)
	expect_result(&b, t, true, path_of(&b, "alpha/inner.mkv"))
}

@(test)
test_file_dialog_directory :: proc(t: ^testing.T) {
	b: Bed
	if !bed_init(&b, t) {
		return
	}
	defer bed_destroy(&b)
	card := make_dialog(
		&b,
		{mode = .Select_Directory, filters = filters()},
	)
	show(&b, card, b.root)
	testing.expect(t, yg.widget_find(card, "name_row") == nil)
	testing.expect_value(
		t,
		labels(card),
		"alpha beta clip.mkv movie.mp4 notes.txt",
	)
	click_row(&b, card, 2)
	testing.expect_value(t, selected(card), "")
	key(&b, card, sdl.K_END, .END)
	testing.expect_value(t, selected(card), "beta")
	click(&b, card, "accept")
	expect_result(&b, t, true, path_of(&b, "beta"))
	show(&b, card, b.root)
	click(&b, card, "accept")
	expect_result(&b, t, true, b.root)
}

@(test)
test_file_dialog_keys_and_sorting :: proc(t: ^testing.T) {
	b: Bed
	if !bed_init(&b, t) {
		return
	}
	defer bed_destroy(&b)
	card := make_dialog(&b, {filters = filters()})
	show(&b, card, b.root)
	key(&b, card, sdl.K_DOWN, .DOWN)
	testing.expect_value(t, selected(card), "alpha")
	key(&b, card, sdl.K_DOWN, .DOWN)
	key(&b, card, sdl.K_END, .END)
	testing.expect_value(t, selected(card), "clip.mkv")
	key(&b, card, sdl.K_UP, .UP)
	testing.expect_value(t, selected(card), "beta")
	key(&b, card, sdl.K_HOME, .HOME)
	testing.expect_value(t, selected(card), "alpha")
	key(&b, card, sdl.K_PAGEDOWN, .PAGEDOWN)
	testing.expect_value(t, selected(card), "clip.mkv")

	// letters add up while typed quickly
	b.now += 2_000_000_000
	key(&b, card, sdl.K_B, .B)
	testing.expect_value(t, selected(card), "beta")
	key(&b, card, sdl.K_C, .C)
	testing.expect_value(t, selected(card), "beta")
	b.now += 2_000_000_000
	key(&b, card, sdl.K_C, .C)
	testing.expect_value(t, selected(card), "clip.mkv")

	key(&b, card, sdl.K_H, .H, sdl.KMOD_LCTRL)
	testing.expect_value(t, labels(card), "alpha beta .hidden.mkv clip.mkv")
	click(&b, card, "hidden_box")
	testing.expect_value(t, labels(card), "alpha beta clip.mkv")

	// Alt+T opens the file types
	key(&b, card, sdl.K_T, .T, sdl.KMOD_LALT)
	key(&b, card, sdl.K_DOWN, .DOWN)
	key(&b, card, sdl.K_RETURN, .RETURN)
	testing.expect_value(
		t,
		labels(card),
		"alpha beta clip.mkv movie.mp4 notes.txt",
	)
	click(&b, card, "sort_size")
	testing.expect_value(
		t,
		labels(card),
		"alpha beta notes.txt movie.mp4 clip.mkv",
	)
	click(&b, card, "sort_size")
	testing.expect_value(
		t,
		labels(card),
		"alpha beta clip.mkv movie.mp4 notes.txt",
	)
	arrow := find(find(card, "sort_size"), "arrow")
	testing.expect(t, !arrow.hidden)
	testing.expect(t, find(find(card, "sort_name"), "arrow").hidden)

	// access keys
	key(&b, card, sdl.K_L, .L, sdl.KMOD_LALT)
	testing.expect(
		t,
		yg.ui_focused_widget(&b.host) == find(card, "path_field"),
	)
	key(&b, card, sdl.K_U, .U, sdl.KMOD_LALT)
	testing.expect_value(t, selected(card), os.base(b.root))
	key(&b, card, sdl.K_C, .C, sdl.KMOD_LALT)
	expect_result(&b, t, false, "", 1)
}

@(test)
test_file_dialog_scroll :: proc(t: ^testing.T) {
	b: Bed
	if !bed_init(&b, t) {
		return
	}
	defer bed_destroy(&b)
	many := path_of(&b, "beta")
	for i in 0 ..< 60 {
		name := [?]u8{'f', 'i', 'l', 'e', '0' + u8(i / 10), '0' + u8(i % 10)}
		file := controls.dir_path_join(many, string(name[:]))
		testing.expect(t, os.write_entire_file(file, "") == nil)
	}
	card := make_dialog(&b, {})
	show(&b, card, many, "file40")
	testing.expect_value(t, selected(card), "file40")
	visible :: proc(card: ^yg.Widget, index: int) -> bool {
		row := row_widget(card, index)
		if row == nil {
			return false
		}
		view := yg.widget_window_rect(
			controls.virt_list_viewport(find(card, "list")),
		)
		r := yg.widget_window_rect(row)
		return r.y >= view.y - 1 && r.y + r.height <= view.y + view.height + 1
	}
	testing.expect(t, visible(card, 40))
	key(&b, card, sdl.K_END, .END)
	testing.expect(t, visible(card, 59))
	key(&b, card, sdl.K_HOME, .HOME)
	testing.expect(t, visible(card, 0))
	for _ in 0 ..< 30 {
		dlg_tap(&b.f, sdl.K_DOWN, .DOWN)
	}
	testing.expect_value(t, selected(card), "file30")
	testing.expect(t, visible(card, 30))
}

@(test)
test_file_dialog_path_field :: proc(t: ^testing.T) {
	b: Bed
	if !bed_init(&b, t) {
		return
	}
	defer bed_destroy(&b)
	card := make_dialog(&b, {filters = filters()})
	show(&b, card, b.root)
	type_path :: proc(b: ^Bed, card: ^yg.Widget, text: string) {
		field := find(card, "path_field")
		yg.ui_focus_widget(&b.host, field)
		dlg_tap(&b.f, sdl.K_A, .A, sdl.KMOD_LCTRL)
		dlg_type(&b.f, text)
	}
	// Enter only goes there
	type_path(&b, card, "~/alpha")
	key(&b, card, sdl.K_RETURN, .RETURN)
	testing.expect_value(
		t,
		controls.file_dialog_directory(card),
		path_of(&b, "alpha"),
	)
	testing.expect_value(t, len(dlg_take(&b.f)), 0)
	// without a change, Enter reads again
	yg.ui_focus_widget(&b.host, find(card, "up"))
	dlg_settle(&b.f)
	yg.ui_focus_widget(&b.host, find(card, "path_field"))
	dlg_settle(&b.f)
	testing.expect(
		t,
		os.write_entire_file(path_of(&b, "alpha/new.mkv"), "") == nil,
	)
	key(&b, card, sdl.K_RETURN, .RETURN)
	testing.expect_value(t, labels(card), "inner.mkv new.mkv")

	type_path(&b, card, "nowhere")
	key(&b, card, sdl.K_RETURN, .RETURN)
	testing.expect(
		t,
		strings.has_prefix(status(card), "The directory does not exist: "),
	)
	testing.expect_value(t, labels(card), "inner.mkv new.mkv")

	// a click on Open right after typing a directory
	type_path(&b, card, "..")
	click(&b, card, "accept")
	wait(&b, card)
	testing.expect_value(t, controls.file_dialog_directory(card), b.root)
	testing.expect_value(t, len(dlg_take(&b.f)), 0)

	key(&b, card, sdl.K_ESCAPE, .ESCAPE)
	expect_result(&b, t, false, "")
}

@(test)
test_file_dialog_save_and_replace :: proc(t: ^testing.T) {
	b: Bed
	if !bed_init(&b, t) {
		return
	}
	defer bed_destroy(&b)
	card := make_dialog(&b, {mode = .Save_File, filters = filters()})
	show(&b, card, b.root, "out.mkv")
	name := find(card, "name_field")
	testing.expect(t, yg.ui_focused_widget(&b.host) == name)
	model := name.text_edit.model.model
	testing.expect_value(t, model.text, "out.mkv")
	testing.expect_value(t, model.sel_start, 0)
	testing.expect_value(t, model.sel_end, 3)
	dlg_type(&b.f, "new")
	key(&b, card, sdl.K_RETURN, .RETURN)
	expect_result(&b, t, true, path_of(&b, "new.mkv"))

	// the suffix of the filter, and refused names
	type_name :: proc(b: ^Bed, card: ^yg.Widget, text: string) {
		yg.ui_focus_widget(&b.host, find(card, "name_field"))
		dlg_tap(&b.f, sdl.K_A, .A, sdl.KMOD_LCTRL)
		dlg_type(&b.f, text)
		click(b, card, "accept")
	}
	show(&b, card, b.root)
	type_name(&b, card, "a/b")
	testing.expect_value(t, status(card), "A name cannot contain /")
	type_name(&b, card, "alpha")
	testing.expect_value(t, status(card), "")
	expect_result(&b, t, true, path_of(&b, "alpha.mkv"))
	os.make_directory(path_of(&b, "dir.mkv"))
	show(&b, card, b.root)
	type_name(&b, card, "dir")
	testing.expect_value(t, status(card), "This is a directory: dir.mkv")

	// a click on a file gives its name; replacing asks first
	show(&b, card, b.root)
	index := -1
	m := controls.file_dialog_state(card)
	for _, i in m.rows {
		if controls.file_state_entry(m, i).name == "clip.mkv" {
			index = i
		}
	}
	click_row(&b, card, index)
	testing.expect_value(t, field_text(&b, card, "name_field"), "clip.mkv")
	click(&b, card, "accept")
	box := controls.file_dialog_replace_box(card)
	testing.expect(t, box != nil && controls.dialog_active(&b.host) == box)
	// the default is No
	key(&b, card, sdl.K_RETURN, .RETURN)
	testing.expect(t, controls.file_dialog_replace_box(card) == nil)
	testing.expect(t, controls.dialog_active(&b.host) == card)
	testing.expect(
		t,
		yg.ui_focused_widget(&b.host) == find(card, "name_field"),
	)
	testing.expect_value(t, len(dlg_take(&b.f)), 0)
	click(&b, card, "accept")
	box = controls.file_dialog_replace_box(card)
	dlg_click(&b.f, find(box, "yes"))
	expect_result(&b, t, true, path_of(&b, "clip.mkv"))
	testing.expect(t, controls.dialog_active(&b.host) == nil)
}

@(test)
test_file_dialog_new_folder :: proc(t: ^testing.T) {
	b: Bed
	if !bed_init(&b, t) {
		return
	}
	defer bed_destroy(&b)
	card := make_dialog(&b, {new_folder = true})
	show(&b, card, b.root)
	folder := controls.file_dialog_folder_card(card)
	testing.expect(t, folder != nil && folder.hidden)
	click(&b, card, "new_folder")
	testing.expect(t, controls.dialog_active(&b.host) == folder)
	testing.expect_value(t, folder.rect.width, 380)
	field := find(folder, "folder_name_field")
	testing.expect(t, yg.ui_focused_widget(&b.host) == field)
	error := find(folder, "folder_error")
	testing.expect(t, error.hidden)
	dlg_type(&b.f, "alpha")
	key(&b, card, sdl.K_RETURN, .RETURN)
	testing.expect_value(t, error.text.caption, "This name already exists")
	testing.expect(t, !error.hidden)
	key(&b, card, sdl.K_ESCAPE, .ESCAPE)
	testing.expect(t, controls.dialog_active(&b.host) == card)
	testing.expect_value(t, len(dlg_take(&b.f)), 0)

	click(&b, card, "new_folder")
	testing.expect(t, error.hidden)
	dlg_type(&b.f, "made")
	dlg_click(&b.f, find(folder, "folder_create"))
	wait(&b, card)
	testing.expect(t, os.is_dir(path_of(&b, "made")))
	testing.expect(t, controls.dialog_active(&b.host) == card)
	testing.expect_value(t, selected(card), "made")

	// releasing the card releases the nested dialog
	handle := folder.handle
	click(&b, card, "new_folder")
	yg.ui_release_widget(&b.host, card)
	dlg_settle(&b.f)
	testing.expect(t, yg.ui_widget(&b.host, handle) == nil)
	testing.expect(t, controls.dialog_active(&b.host) == nil)
	testing.expect(t, b.layers.dialog.hidden)
}

@(private = "file")
Gate :: struct {
	sema: sync.Sema,
}

@(private = "file")
hold :: proc(data: rawptr) {
	sync.sema_wait(&(^Gate)(data).sema)
}

@(test)
test_file_dialog_late_results :: proc(t: ^testing.T) {
	b: Bed
	if !bed_init(&b, t) {
		return
	}
	defer bed_destroy(&b)
	gate: Gate
	box := controls.file_dialog_mailbox(&b.host)
	box.hook, box.hook_data = hold, &gate
	card := make_dialog(&b, {})
	// the first show is overtaken by the second one
	controls.file_dialog_show(&b.host, card, path_of(&b, "alpha"))
	controls.file_dialog_show(&b.host, card, path_of(&b, "beta"))
	dlg_settle(&b.f)
	testing.expect_value(t, status(card), "Reading...")
	sync.sema_post(&gate.sema, 2)
	wait(&b, card)
	testing.expect_value(
		t,
		controls.file_dialog_directory(card),
		path_of(&b, "beta"),
	)

	// cancelled and released while reading
	controls.file_dialog_show(&b.host, card, b.root)
	dlg_settle(&b.f)
	dlg_take(&b.f)
	key_cancel := find(card, "cancel")
	dlg_click(&b.f, key_cancel)
	expect_result(&b, t, false, "")
	controls.file_dialog_show(&b.host, card, b.root)
	yg.ui_release_widget(&b.host, card)
	dlg_settle(&b.f)
	sync.sema_post(&gate.sema, 2)
	for _ in 0 ..< 2000 {
		dlg_frame(&b.f)
		if sync.atomic_load(&box.refs) == 1 {
			break
		}
		time.sleep(time.Millisecond)
	}
	testing.expect_value(t, sync.atomic_load(&box.refs), 1)
	testing.expect_value(t, len(dlg_take(&b.f)), 0)
}

// Closing the `Ui` while a reader hangs, as on a dead mount.
@(test)
test_file_dialog_close_while_reading :: proc(t: ^testing.T) {
	b: Bed
	if !bed_init(&b, t) {
		return
	}
	gate: Gate
	box := controls.file_dialog_mailbox(&b.host)
	box.hook, box.hook_data = hold, &gate
	card := make_dialog(&b, {})
	controls.file_dialog_show(&b.host, card, b.root)
	dlg_settle(&b.f)
	controls.dir_mailbox_retain(box)
	bed_destroy(&b)

	sync.sema_post(&gate.sema)
	for _ in 0 ..< 5000 {
		if sync.atomic_load(&box.refs) == 1 {
			break
		}
		time.sleep(time.Millisecond)
	}
	testing.expect_value(t, sync.atomic_load(&box.refs), 1)
	_, ok := controls.dir_mailbox_take(box)
	testing.expect(t, !ok)
	controls.dir_mailbox_release(box)
}

@(test)
test_file_dialog_names_and_fallback :: proc(t: ^testing.T) {
	b: Bed
	if !bed_init(&b, t) {
		return
	}
	defer bed_destroy(&b)
	odd := path_of(&b, "beta")
	raw := controls.dir_path_join(odd, "bad\xff\xfe.mkv", context.allocator)
	defer delete(raw)
	testing.expect(t, os.write_entire_file(raw, "") == nil)
	card := make_dialog(&b, {mode = .Save_File})
	show(&b, card, odd)
	testing.expect_value(t, labels(card), "bad\uFFFD\uFFFD.mkv")
	click_row(&b, card, 0)
	click(&b, card, "accept")
	box := controls.file_dialog_replace_box(card)
	testing.expect(t, box != nil)
	dlg_click(&b.f, find(box, "yes"))
	expect_result(&b, t, true, raw)

	// home if the directory cannot be read
	show(&b, card, path_of(&b, "none"))
	testing.expect_value(t, controls.file_dialog_directory(card), b.root)
	testing.expect_value(t, status(card), "")
	show(&b, card, "relative")
	testing.expect_value(t, controls.file_dialog_directory(card), b.root)
	// up goes on past a removed parent
	os.make_directory(path_of(&b, "x"))
	os.make_directory(path_of(&b, "x/y"))
	show(&b, card, path_of(&b, "x/y"))
	os.remove_all(path_of(&b, "x"))
	click(&b, card, "up")
	wait(&b, card)
	testing.expect_value(t, controls.file_dialog_directory(card), b.root)
}

@(private = "file")
Preview_Log :: struct {
	built, cleared: int,
	shown:          strings.Builder,
}

@(test)
test_file_dialog_preview_and_small_window :: proc(t: ^testing.T) {
	b: Bed
	if !bed_init(&b, t) {
		return
	}
	defer bed_destroy(&b)
	log: Preview_Log
	strings.builder_init(&log.shown)
	defer strings.builder_destroy(&log.shown)
	preview := controls.File_Preview {
		data = &log,
		build = proc(data: rawptr, pane: ^yg.Widget) {
			(^Preview_Log)(data).built += 1
		},
		show = proc(data: rawptr, path: string) {
			log := (^Preview_Log)(data)
			strings.write_string(&log.shown, os.base(path))
			strings.write_byte(&log.shown, ' ')
		},
		clear = proc(data: rawptr) {
			(^Preview_Log)(data).cleared += 1
		},
	}
	card := make_dialog(&b, {preview = preview})
	show(&b, card, b.root)
	// the window is narrower than the card with its preview
	pane := find(card, "preview")
	testing.expect_value(t, card.rect.width, 884)
	testing.expect(t, !pane.hidden)
	testing.expect_value(t, log.built, 1)
	key(&b, card, sdl.K_END, .END)
	key(&b, card, sdl.K_UP, .UP)
	key(&b, card, sdl.K_HOME, .HOME)
	testing.expect_value(
		t,
		strings.to_string(log.shown),
		"notes.txt movie.mp4 ",
	)
	testing.expect_value(t, log.cleared, 1)
	key(&b, card, sdl.K_END, .END)
	key(&b, card, sdl.K_ESCAPE, .ESCAPE)
	testing.expect_value(t, log.cleared, 2)
}

@(test)
test_file_dialog_small_window :: proc(t: ^testing.T) {
	b: Bed
	if !bed_init(&b, t, 620, 420) {
		return
	}
	defer bed_destroy(&b)
	preview := controls.File_Preview {
		show = proc(data: rawptr, path: string) {},
	}
	places := make([]controls.File_Place, 20, context.temp_allocator)
	for &p, i in places {
		path := [?]u8{'/', 'a' + u8(i)}
		p = {"place", strings.clone(string(path[:]), context.temp_allocator)}
	}
	card := make_dialog(
		&b,
		{
			mode = .Save_File,
			preview = preview,
			filters = filters(),
			places = places,
		},
	)
	show(&b, card, b.root)

	// many places scroll with the wheel
	area := find(card, "sidebar")
	x, y := dlg_center(area)
	dlg_send(&b.f, yg.Mouse_Motion_Data{x = x, y = y})
	dlg_send(&b.f, yg.Mouse_Wheel_Data{y = -1, mouse_x = x, mouse_y = y})
	dlg_settle(&b.f)
	testing.expect_value(t, area.scroll.offset.y, 40)
	testing.expect_value(t, card.rect.width, 604)
	testing.expect_value(t, card.rect.height, 404)
	testing.expect(t, find(card, "preview").hidden)
	accept := yg.widget_window_rect(find(card, "accept"))
	testing.expect(t, accept.x + accept.width <= 612)
	testing.expect(t, accept.y + accept.height <= 412)
}
