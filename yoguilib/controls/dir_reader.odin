package controls

// Reads directories without blocking the GUI: one detached thread per request,
// which is never joined, so that a dead mount cannot block closing. The thread
// touches only a `Dir_Mailbox`, shared and counted by the reader threads and
// their owner. Requests, results and the mailbox use the heap allocator: they
// may outlive the `Ui`.
//
// File names are bytes: paths keep them, and `label` is what can be shown.

import "base:intrinsics"
import "base:runtime"
import "core:strings"
import "core:sync"
import "core:sys/posix"
import "core:thread"
import "core:unicode"
import "core:unicode/utf8"

Dir_Item :: struct {
	// The real name, for paths. May be invalid UTF-8.
	name:     string,
	// Valid UTF-8 without control characters.
	label:    string,
	// `label` in lower case, for comparing without case.
	key:      string,
	// Also of a symlink to a directory.
	is_dir:   bool,
	// Of a regular file; nil for others and if it cannot be read.
	size:     Maybe(u64),
	// Unix time in seconds; nil if it cannot be read.
	mod_time: Maybe(i64),
}

// Not changed once read.
Dir_Listing :: struct {
	// As requested.
	path:  string,
	// In no particular order; none after an error.
	items: []Dir_Item,
	// Why it could not be read, for the user; empty if it was. Static.
	error: string,
}

Dir_Result :: struct {
	// Of the request.
	number:  u64,
	// Owned by whoever takes the result, see `dir_listing_destroy`.
	listing: ^Dir_Listing,
}

Dir_Mailbox :: struct {
	mutex:     sync.Mutex,
	refs:      int,
	closed:    bool,
	results:   [dynamic]Dir_Result,
	// Runs on the reader thread before reading, for tests; may be nil.
	hook:      proc(data: rawptr),
	hook_data: rawptr,
}

@(private = "file")
Dir_Request :: struct {
	box:       ^Dir_Mailbox,
	number:    u64,
	path:      string,
	hook:      proc(data: rawptr),
	hook_data: rawptr,
}

// A mailbox with one reference, of the caller.
dir_mailbox_create :: proc() -> ^Dir_Mailbox {
	box := new(Dir_Mailbox, runtime.heap_allocator())
	box.refs = 1
	box.results.allocator = runtime.heap_allocator()
	return box
}

dir_mailbox_retain :: proc(box: ^Dir_Mailbox) {
	intrinsics.atomic_add(&box.refs, 1)
}

// Frees the mailbox and the results left in it with the last reference.
dir_mailbox_release :: proc(box: ^Dir_Mailbox) {
	if intrinsics.atomic_sub(&box.refs, 1) != 1 {
		return
	}
	for r in box.results {
		dir_listing_destroy(r.listing, runtime.heap_allocator())
	}
	delete(box.results)
	free(box, runtime.heap_allocator())
}

// Drops the results, also later ones, and the owner's reference.
dir_mailbox_close :: proc(box: ^Dir_Mailbox) {
	{
		sync.guard(&box.mutex)
		box.closed = true
	}
	dir_mailbox_release(box)
}

// The oldest result; the caller destroys its listing.
dir_mailbox_take :: proc(box: ^Dir_Mailbox) -> (r: Dir_Result, ok: bool) {
	sync.guard(&box.mutex)
	if len(box.results) == 0 {
		return
	}
	r = box.results[0]
	ordered_remove(&box.results, 0)
	return r, true
}

// Starts reading the directory `path` and returns at once. One result with
// `number` follows, also after an error, unless the read never ends.
dir_read_start :: proc(box: ^Dir_Mailbox, number: u64, path: string) {
	// the thread and its data are not in the tracked allocator
	context.allocator = runtime.heap_allocator()
	req := new(Dir_Request)
	req^ = {box, number, strings.clone(path), box.hook, box.hook_data}
	dir_mailbox_retain(box)
	t := thread.create(proc(t: ^thread.Thread) {
		req := (^Dir_Request)(t.data)
		if req.hook != nil {
			req.hook(req.hook_data)
		}
		dir_send(req, dir_read(req.path, runtime.heap_allocator()))
	})
	if t == nil {
		failed := new(Dir_Listing)
		failed.path = strings.clone(req.path)
		failed.error = UNKNOWN_ERROR
		dir_send(req, failed)
		return
	}
	t.data = req
	intrinsics.atomic_or(&t.flags, {.Self_Cleanup})
	thread.start(t)
}

// Gives the listing to the mailbox and frees the request.
@(private = "file")
dir_send :: proc(req: ^Dir_Request, listing: ^Dir_Listing) {
	box := req.box
	{
		sync.guard(&box.mutex)
		if box.closed {
			dir_listing_destroy(listing, runtime.heap_allocator())
		} else {
			append(&box.results, Dir_Result{req.number, listing})
		}
	}
	delete(req.path, runtime.heap_allocator())
	free(req, runtime.heap_allocator())
	dir_mailbox_release(box)
}

@(private = "file")
UNKNOWN_ERROR :: "The directory cannot be read"

// Reads the directory on the calling thread, allocating the listing with the
// heap allocator unless given another one.
dir_read :: proc(
	path: string,
	allocator := context.allocator,
	loc := #caller_location,
) -> ^Dir_Listing {
	listing := new(Dir_Listing, allocator, loc)
	listing.path = strings.clone(path, allocator, loc)
	cpath := strings.clone_to_cstring(path, context.temp_allocator)
	dir := posix.opendir(cpath)
	if dir == nil {
		#partial switch posix.errno() {
		case .ENOENT:
			listing.error = "The directory does not exist"
		case .ENOTDIR:
			listing.error = "This is not a directory"
		case .EACCES, .EPERM:
			listing.error = "No permission to read the directory"
		case .ELOOP:
			listing.error = "Too many symbolic links"
		case .ENAMETOOLONG:
			listing.error = "The path is too long"
		case:
			listing.error = UNKNOWN_ERROR
		}
		return listing
	}
	defer posix.closedir(dir)
	items := make([dynamic]Dir_Item, allocator, loc)
	for {
		entry := posix.readdir(dir)
		if entry == nil {
			break
		}
		name := string(cstring(raw_data(entry.d_name[:])))
		if name == "." || name == ".." {
			continue
		}
		item := dir_item_make(name, entry.d_type == .DIR, allocator, loc)
		full := dir_path_join(path, name, context.temp_allocator)
		// follows symlinks; fails for broken ones and without permission
		info: posix.stat_t
		if posix.stat(
			   strings.clone_to_cstring(full, context.temp_allocator),
			   &info,
		   ) ==
		   .OK {
			item.is_dir = posix.S_ISDIR(info.st_mode)
			item.mod_time = i64(info.st_mtim.tv_sec)
			if posix.S_ISREG(info.st_mode) {
				item.size = u64(info.st_size)
			}
		}
		append(&items, item, loc)
	}
	shrink(&items)
	listing.items = items[:]
	return listing
}

// Of a listing from `dir_read` with the same allocator.
dir_listing_destroy :: proc(
	listing: ^Dir_Listing,
	allocator := context.allocator,
) {
	if listing == nil {
		return
	}
	for item in listing.items {
		dir_item_destroy(item, allocator)
	}
	delete(listing.items, allocator)
	delete(listing.path, allocator)
	free(listing, allocator)
}

// An item without size and time, owning its strings.
dir_item_make :: proc(
	name: string,
	is_dir: bool,
	allocator := context.allocator,
	loc := #caller_location,
) -> (
	item: Dir_Item,
) {
	item.name = strings.clone(name, allocator, loc)
	item.label = dir_label(name, allocator, loc)
	lower, _ := strings.to_lower(item.label, allocator)
	item.key = lower
	item.is_dir = is_dir
	return
}

dir_item_destroy :: proc(item: Dir_Item, allocator := context.allocator) {
	delete(item.name, allocator)
	delete(item.label, allocator)
	delete(item.key, allocator)
}

// `name` (or a path) as text to show: control characters and each byte of
// invalid UTF-8 are replaced by U+FFFD.
dir_label :: proc(
	name: string,
	allocator := context.temp_allocator,
	loc := #caller_location,
) -> string {
	b := strings.builder_make(0, len(name), allocator, loc)
	for i := 0; i < len(name); {
		r, n := utf8.decode_rune_in_string(name[i:])
		if (r == utf8.RUNE_ERROR && n == 1) || unicode.is_control(r) {
			r = utf8.RUNE_ERROR
		}
		strings.write_rune(&b, r)
		i += n
	}
	return strings.to_string(b)
}

// The absolute `path` without `.`, `..` and extra slashes, not looking at
// symlinks. Keeps every byte of the names.
dir_normalized_path :: proc(
	path: string,
	allocator := context.temp_allocator,
	loc := #caller_location,
) -> string {
	assert(len(path) > 0 && path[0] == '/', "path must be absolute", loc)
	out := make([dynamic]u8, 0, len(path), allocator, loc)
	start := 1
	for end in 1 ..= len(path) {
		if end < len(path) && path[end] != '/' {
			continue
		}
		name := path[start:max(start, end)]
		start = end + 1
		if name == ".." {
			for len(out) > 0 && pop(&out) != '/' {}
		} else if name != "" && name != "." {
			append(&out, '/')
			append(&out, name)
		}
	}
	if len(out) == 0 {
		append(&out, '/')
	}
	return string(out[:])
}

// The path of the entry `name` of the absolute `directory`.
dir_path_join :: proc(
	directory, name: string,
	allocator := context.temp_allocator,
	loc := #caller_location,
) -> string {
	assert(directory != "", "directory must not be empty", loc)
	slash := "" if directory[len(directory) - 1] == '/' else "/"
	return strings.concatenate({directory, slash, name}, allocator, loc)
}

// The last name of a normalized absolute path, empty for "/".
dir_base_name :: proc(path: string) -> string {
	return path[strings.last_index_byte(path, '/') + 1:]
}

// `path` is a directory, following symlinks.
dir_exists :: proc(path: string) -> bool {
	info: posix.stat_t
	cpath := strings.clone_to_cstring(path, context.temp_allocator)
	return posix.stat(cpath, &info) == .OK && posix.S_ISDIR(info.st_mode)
}
