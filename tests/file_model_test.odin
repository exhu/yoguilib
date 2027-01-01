package tests

// Directory reader, user directories and the model of the file dialog. Only
// files in temporary directories are touched.

import "base:intrinsics"
import "base:runtime"
import "core:os"
import "core:strings"
import "core:sync"
import "core:sys/posix"
import "core:testing"
import "core:time"

import yg "../yoguilib"
import "../yoguilib/controls"

@(private = "file")
temp_dir :: proc(t: ^testing.T) -> string {
	dir, err := os.make_directory_temp(
		"",
		"yoguilib_files_*",
		context.temp_allocator,
	)
	testing.expect(t, err == nil)
	return dir
}

@(private = "file")
path_of :: proc(dir, name: string) -> string {
	return controls.dir_path_join(dir, name)
}

@(private = "file")
find :: proc(l: ^controls.Dir_Listing, name: string) -> ^controls.Dir_Item {
	for &item in l.items {
		if item.name == name {
			return &item
		}
	}
	return nil
}

@(test)
test_dir_label_and_paths :: proc(t: ^testing.T) {
	labels := [][2]string {
		{"Été 😀.mkv", "Été 😀.mkv"},
		{"caf\xe9.mkv", "caf\uFFFD.mkv"},
		{"\xff\xc3", "\uFFFD\uFFFD"},
		{"a\tb\x7f", "a\uFFFDb\uFFFD"},
		{"", ""},
	}
	for c in labels {
		testing.expect_value(t, controls.dir_label(c[0]), c[1])
	}
	paths := [][2]string {
		{"/", "/"},
		{"//a/./b//", "/a/b"},
		{"/a/b/../c/..", "/a"},
		{"/a/../../..", "/"},
		{"/../a\xff/..b/...", "/a\xff/..b/..."},
	}
	for c in paths {
		testing.expect_value(t, controls.dir_normalized_path(c[0]), c[1])
	}
	testing.expect_value(t, controls.dir_path_join("/", "a"), "/a")
	testing.expect_value(t, controls.dir_path_join("/a", "b"), "/a/b")
	testing.expect_value(t, controls.dir_base_name("/a/b"), "b")
	testing.expect_value(t, controls.dir_base_name("/"), "")
}

@(test)
test_dir_read :: proc(t: ^testing.T) {
	root := temp_dir(t)
	defer os.remove_all(root)
	testing.expect(t, os.make_directory(path_of(root, "sub")) == nil)
	for name in ([]string{"file", "bad\xff\xfe.mkv", "a\nb"}) {
		testing.expect(
			t,
			os.write_entire_file(path_of(root, name), "abc") == nil,
		)
	}
	testing.expect(t, os.symlink("sub", path_of(root, "link")) == nil)
	testing.expect(t, os.symlink("gone", path_of(root, "broken")) == nil)

	l := controls.dir_read(root)
	defer controls.dir_listing_destroy(l)
	testing.expect_value(t, l.error, "")
	testing.expect_value(t, l.path, root)
	testing.expect_value(t, len(l.items), 6)
	sub, file := find(l, "sub"), find(l, "file")
	link, broken := find(l, "link"), find(l, "broken")
	bad, split := find(l, "bad\xff\xfe.mkv"), find(l, "a\nb")
	if sub == nil || file == nil || link == nil || broken == nil ||
	   bad == nil || split == nil {
		testing.fail_now(t, "entries are missing")
	}
	testing.expect(t, sub.is_dir && sub.size == nil && sub.mod_time != nil)
	testing.expect(t, !file.is_dir && file.size.? == 3)
	testing.expect(t, link.is_dir)
	testing.expect(t, !broken.is_dir && broken.size == nil)
	testing.expect_value(t, bad.label, "bad\uFFFD\uFFFD.mkv")
	testing.expect_value(t, split.label, "a\uFFFDb")
}

@(test)
test_dir_read_errors :: proc(t: ^testing.T) {
	root := temp_dir(t)
	defer os.remove_all(root)
	testing.expect(
		t,
		os.write_entire_file(path_of(root, "file"), "") == nil,
	)
	testing.expect(t, os.symlink("loop", path_of(root, "loop")) == nil)
	expect :: proc(
		t: ^testing.T,
		path, error: string,
		loc := #caller_location,
	) {
		l := controls.dir_read(path)
		defer controls.dir_listing_destroy(l)
		testing.expect_value(t, l.error, error, loc = loc)
		testing.expect_value(t, len(l.items), 0, loc = loc)
	}
	expect(t, path_of(root, "none"), "The directory does not exist")
	expect(t, path_of(root, "file"), "This is not a directory")
	expect(t, path_of(root, "loop"), "Too many symbolic links")
	long := strings.repeat("a", 300, context.temp_allocator)
	expect(t, path_of(root, long), "The path is too long")

	// permissions do not stop root
	if posix.geteuid() == 0 {
		return
	}
	locked := path_of(root, "locked")
	testing.expect(t, os.make_directory(locked) == nil)
	testing.expect(t, os.make_directory(path_of(locked, "a")) == nil)
	testing.expect(
		t,
		os.write_entire_file(path_of(locked, "b"), "x") == nil,
	)
	cpath := strings.clone_to_cstring(locked, context.temp_allocator)
	defer posix.chmod(cpath, {.IRUSR, .IWUSR, .IXUSR})
	testing.expect(t, posix.chmod(cpath, {}) == .OK)
	expect(t, locked, "No permission to read the directory")
	// it can be listed, but not entered
	testing.expect(t, posix.chmod(cpath, {.IRUSR}) == .OK)
	l := controls.dir_read(locked)
	defer controls.dir_listing_destroy(l)
	testing.expect_value(t, l.error, "")
	testing.expect_value(t, len(l.items), 2)
	for item in l.items {
		testing.expect(t, item.size == nil && item.mod_time == nil)
		testing.expect_value(t, item.is_dir, item.name == "a")
	}
}

// Waits until only the caller's reference is left: the reader threads end.
@(private = "file")
wait_alone :: proc(t: ^testing.T, box: ^controls.Dir_Mailbox) {
	for _ in 0 ..< 5000 {
		if intrinsics.atomic_load(&box.refs) == 1 {
			return
		}
		time.sleep(time.Millisecond)
	}
	testing.fail_now(t, "a reader did not end")
}

@(test)
test_dir_mailbox :: proc(t: ^testing.T) {
	root := temp_dir(t)
	defer os.remove_all(root)
	box := controls.dir_mailbox_create()
	controls.dir_read_start(box, 7, root)
	wait_alone(t, box)
	r, ok := controls.dir_mailbox_take(box)
	testing.expect(t, ok)
	testing.expect_value(t, r.number, 7)
	testing.expect_value(t, r.listing.path, root)
	controls.dir_listing_destroy(r.listing, runtime.heap_allocator())
	_, ok = controls.dir_mailbox_take(box)
	testing.expect(t, !ok)
	// a result which is not taken is freed with the mailbox
	controls.dir_read_start(box, 8, root)
	wait_alone(t, box)
	controls.dir_mailbox_release(box)
}

// The owner goes away while the reader hangs, as on a dead mount.
@(test)
test_dir_mailbox_closed_while_reading :: proc(t: ^testing.T) {
	root := temp_dir(t)
	defer os.remove_all(root)
	gate: sync.Sema
	box := controls.dir_mailbox_create()
	box.hook = proc(data: rawptr) {
		sync.sema_wait((^sync.Sema)(data))
	}
	box.hook_data = &gate
	controls.dir_read_start(box, 1, root)
	controls.dir_mailbox_retain(box)
	controls.dir_mailbox_close(box)
	sync.sema_post(&gate)
	wait_alone(t, box)
	_, ok := controls.dir_mailbox_take(box)
	testing.expect(t, !ok)
	controls.dir_mailbox_release(box)
}

@(test)
test_places_from_text :: proc(t: ^testing.T) {
	text := `# comment
XDG_DESKTOP_DIR="$HOME/Desktop"
  XDG_MUSIC_DIR = "/media/My \"Music\""
XDG_DOCUMENTS_DIR="relative"
XDG_PICTURES_DIR="$HOMELESS/x"
XDG_VIDEOS_DIR="/unclosed
XDG_ROOT_DIR="/"
XDG_AGAIN_DIR="$HOME/Desktop/"
XDG_HOME_DIR="$HOME"
OTHER_DIR="/other"
XDG_OTHER="/other"
`
	places := controls.places_from_text(text, "/home/u")
	want := []controls.File_Place {
		{"Home", "/home/u"},
		{"Desktop", "/home/u/Desktop"},
		{`My "Music"`, `/media/My "Music"`},
		{"/", "/"},
	}
	testing.expect_value(t, len(places), len(want))
	for p, i in places[:min(len(places), len(want))] {
		testing.expect_value(t, p, want[i])
	}
}

@(test)
test_user_dirs_text :: proc(t: ^testing.T) {
	root := temp_dir(t)
	defer os.remove_all(root)
	config := path_of(root, ".config")
	testing.expect(t, os.make_directory(config) == nil)
	file := path_of(config, "user-dirs.dirs")
	testing.expect(t, os.write_entire_file(file, "home one") == nil)
	other := path_of(root, "other")
	testing.expect(t, os.make_directory(other) == nil)
	testing.expect(
		t,
		os.write_entire_file(path_of(other, "user-dirs.dirs"), "two") == nil,
	)
	testing.expect_value(t, controls.user_dirs_text("", root), "home one")
	testing.expect_value(t, controls.user_dirs_text("rel", root), "home one")
	testing.expect_value(t, controls.user_dirs_text(other, root), "two")
	testing.expect(t, os.write_entire_file(file, "\xff") == nil)
	testing.expect_value(t, controls.user_dirs_text("", root), "")
	testing.expect_value(t, controls.user_dirs_text(root, root), "")
}

@(private = "file")
Entry :: struct {
	name:   string,
	is_dir: bool,
	size:   Maybe(u64),
	time:   Maybe(i64),
}

@(private = "file")
listing :: proc(path: string, entries: []Entry) -> ^controls.Dir_Listing {
	l := new(controls.Dir_Listing)
	l.path = strings.clone(path)
	l.items = make([]controls.Dir_Item, len(entries))
	for e, i in entries {
		l.items[i] = controls.dir_item_make(e.name, e.is_dir)
		l.items[i].size, l.items[i].mod_time = e.size, e.time
	}
	return l
}

@(private = "file")
ENTRIES := []Entry {
	{"beta", true, nil, i64(5)},
	{"Alpha", true, nil, i64(9)},
	{".git", true, nil, nil},
	{"b.MKV", false, u64(1), i64(3)},
	{"a.txt", false, u64(3), nil},
	{"c.mkv", false, u64(1), i64(7)},
}

@(private = "file")
expect_rows :: proc(
	t: ^testing.T,
	m: ^controls.File_State,
	names: []string,
	loc := #caller_location,
) {
	testing.expect_value(t, len(m.rows), len(names), loc = loc)
	for _, row in m.rows[:min(len(m.rows), len(names))] {
		name := controls.file_state_entry(m, row).name
		testing.expect_value(t, name, names[row], loc = loc)
	}
}

@(private = "file")
selected :: proc(m: ^controls.File_State) -> string {
	if m.selected < 0 {
		return ""
	}
	return controls.file_state_entry(m, m.selected).name
}

@(test)
test_file_state :: proc(t: ^testing.T) {
	m: controls.File_State
	controls.file_state_init(&m)
	defer controls.file_state_destroy(&m)
	testing.expect_value(t, controls.file_state_directory(&m), "")
	testing.expect_value(t, controls.file_state_find_prefix(&m, "a"), -1)
	controls.file_state_show(&m, listing("/d", ENTRIES))
	expect_rows(t, &m, {"Alpha", "beta", "a.txt", "b.MKV", "c.mkv"})
	testing.expect_value(t, controls.file_state_path(&m, 0), "/d/Alpha")

	testing.expect(t, controls.file_state_select_name(&m, "b.MKV"))
	testing.expect(t, !controls.file_state_select_name(&m, ".git"))
	testing.expect_value(t, selected(&m), "b.MKV")

	// equal sizes are ordered by name, directories stay first
	controls.file_state_toggle_sort(&m, .Size)
	expect_rows(t, &m, {"Alpha", "beta", "b.MKV", "c.mkv", "a.txt"})
	controls.file_state_toggle_sort(&m, .Size)
	expect_rows(t, &m, {"Alpha", "beta", "a.txt", "b.MKV", "c.mkv"})
	controls.file_state_toggle_sort(&m, .Modified)
	expect_rows(t, &m, {"beta", "Alpha", "a.txt", "b.MKV", "c.mkv"})
	controls.file_state_toggle_sort(&m, .Modified)
	expect_rows(t, &m, {"Alpha", "beta", "c.mkv", "b.MKV", "a.txt"})
	testing.expect_value(t, selected(&m), "b.MKV")
	controls.file_state_toggle_sort(&m, .Name)

	mkv := []string{"*.mkv"}
	filters := []controls.File_Filter{{"Matroska", mkv}, {"All", nil}}
	controls.file_state_set_filters(&m, filters)
	expect_rows(t, &m, {"Alpha", "beta", "b.MKV", "c.mkv"})
	testing.expect_value(t, selected(&m), "b.MKV")
	controls.file_state_set_filter(&m, 1)
	controls.file_state_select_name(&m, "a.txt")
	controls.file_state_set_filter(&m, 0)
	testing.expect_value(t, m.selected, -1)

	controls.file_state_set_show_hidden(&m, true)
	expect_rows(t, &m, {".git", "Alpha", "beta", "b.MKV", "c.mkv"})
	controls.file_state_set_show_hidden(&m, false)

	testing.expect_value(t, controls.file_state_find_prefix(&m, "AL"), 0)
	testing.expect_value(t, controls.file_state_find_prefix(&m, "c."), 3)
	testing.expect_value(t, controls.file_state_find_prefix(&m, "x"), -1)

	// files cannot be selected when selecting a directory
	controls.file_state_set_mode(&m, .Select_Directory)
	expect_rows(t, &m, {"Alpha", "beta", "a.txt", "b.MKV", "c.mkv"})
	testing.expect_value(t, controls.file_state_selectable_count(&m), 2)
	controls.file_state_select(&m, 3)
	testing.expect_value(t, m.selected, -1)
	testing.expect_value(t, controls.file_state_find_prefix(&m, "c"), -1)
	controls.file_state_set_mode(&m, .Open_File)

	// the same directory keeps the selection, another one does not
	controls.file_state_select_name(&m, "c.mkv")
	controls.file_state_start_reading(&m)
	testing.expect_value(t, m.status, controls.File_Status.Reading)
	controls.file_state_show(&m, listing("/d", ENTRIES))
	testing.expect_value(t, selected(&m), "c.mkv")
	testing.expect_value(t, m.status, controls.File_Status.Ready)
	controls.file_state_fail(&m, "broken")
	testing.expect_value(t, m.error, "broken")
	testing.expect_value(t, controls.file_state_directory(&m), "/d")
	controls.file_state_set_notice(&m, "note")
	testing.expect_value(t, m.notice, "note")
	controls.file_state_show(&m, listing("/e", ENTRIES))
	testing.expect_value(t, m.selected, -1)
}

@(test)
test_file_texts :: proc(t: ^testing.T) {
	testing.expect_value(
		t,
		controls.file_date_text(2027, 3, 4, 2027),
		"03-04",
	)
	testing.expect_value(
		t,
		controls.file_date_text(1999, 12, 31, 2027),
		"1999-12-31",
	)
	names := [][2]string {
		{"  ", "Enter a name"},
		{".", "This name is reserved"},
		{"..", "This name is reserved"},
		{"a/b", "A name cannot contain /"},
		{"a\x00", "A name cannot contain a null character"},
		{"...", ""},
	}
	for c in names {
		testing.expect_value(t, controls.file_name_error(c[0]), c[1])
	}
	filter := controls.File_Filter{"v", {"a?", "*.[ch]", "*.MKV", "*.mp4"}}
	suffixed := [][2]string {
		{"x", "x.MKV"},
		{"x.mkv", "x.mkv"},
		{"x.Mp4", "x.Mp4"},
		{"main.c", "main.c"},
		{"ab", "ab"},
	}
	for c in suffixed {
		name := controls.file_name_with_suffix(c[0], filter)
		testing.expect_value(t, name, c[1])
	}
	none := controls.File_Filter{"All", nil}
	testing.expect_value(
		t,
		controls.file_name_with_suffix("x", none),
		"x",
	)
	typed := [][2]string {
		{"~", "/h"},
		{"~/a", "/h/a"},
		{"~a", "/d/e/~a"},
		{"/x/./y", "/x/y"},
		{"..", "/d"},
		{"f", "/d/e/f"},
	}
	for c in typed {
		path := controls.file_typed_path(c[0], "/d/e", "/h")
		testing.expect_value(t, path, c[1])
	}
	testing.expect_value(t, controls.file_accept_key("Open"), 'o')
	testing.expect_value(t, controls.file_accept_key("Cut"), 0)
	testing.expect_value(t, controls.file_accept_key("... Convert"), 'o')
	types := []controls.File_Type_Icon {
		{{".mkv", ".MP4"}, controls.VIDEO_FILE_ICON},
	}
	icon :: proc(
		name: string,
		is_dir: bool,
		types: []controls.File_Type_Icon,
	) -> yg.Vector_Icon {
		item := controls.dir_item_make(name, is_dir, context.temp_allocator)
		return controls.file_icon(item, types)
	}
	testing.expect_value(
		t,
		icon("a.mp4", false, types),
		controls.VIDEO_FILE_ICON,
	)
	testing.expect_value(t, icon("a.txt", false, types), controls.FILE_ICON)
	testing.expect_value(t, icon("a.mkv", true, types), controls.FOLDER_ICON)
}
