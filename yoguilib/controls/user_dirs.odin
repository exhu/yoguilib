package controls

// The default places of file dialogs: Home, the XDG user directories and the
// file system root.

import "core:os"
import "core:strings"
import "core:sys/posix"
import "core:unicode/utf8"

// A directory offered in the sidebar of a file dialog.
File_Place :: struct {
	// Shown to the user.
	name: string,
	// Absolute.
	path: string,
}

// The home directory, "/" if unknown: `$HOME`, else the user database.
home_directory :: proc(
	allocator := context.temp_allocator,
	loc := #caller_location,
) -> string {
	home := string(posix.getenv("HOME"))
	if home == "" {
		if user := posix.getpwuid(posix.getuid()); user != nil {
			home = string(user.pw_dir)
		}
	}
	if home == "" || home[0] != '/' {
		home = "/"
	}
	return dir_normalized_path(home, allocator, loc)
}

// Home, the directories of the text of a `user-dirs.dirs` file and "/", each
// path once. Lines which are not understood are skipped. Everything is
// allocated with `allocator`, best an arena or the temporary one.
places_from_text :: proc(
	text, home: string,
	allocator := context.temp_allocator,
	loc := #caller_location,
) -> []File_Place {
	add :: proc(places: ^[dynamic]File_Place, name, path: string) {
		for p in places {
			if p.path == path {
				return
			}
		}
		append(places, File_Place{name, path})
	}
	places := make([dynamic]File_Place, allocator, loc)
	add(&places, "Home", home)
	rest := text
	for line in strings.split_lines_iterator(&rest) {
		path := path_from_line(line, home, allocator)
		// the root comes last, under its own name
		if path != "" && path != "/" {
			add(&places, dir_label(dir_base_name(path), allocator), path)
		}
	}
	add(&places, "/", "/")
	return places[:]
}

// The existing default places, in the temporary allocator.
default_places :: proc() -> []File_Place {
	home := home_directory()
	config := os.get_env("XDG_CONFIG_HOME", context.temp_allocator)
	places := places_from_text(user_dirs_text(config, home), home)
	n := 0
	for p in places {
		if dir_exists(p.path) {
			places[n] = p
			n += 1
		}
	}
	return places[:n]
}

// The text of `user-dirs.dirs`, empty if it cannot be read. `config_home` is
// `$XDG_CONFIG_HOME`; `~/.config` is used if it is empty or, as the
// specification says, relative.
user_dirs_text :: proc(config_home, home: string) -> string {
	dir := config_home
	if dir == "" || dir[0] != '/' {
		dir = dir_path_join(home, ".config")
	}
	data, err := os.read_entire_file(
		dir_path_join(dir, "user-dirs.dirs"),
		context.temp_allocator,
	)
	if err != nil || !utf8.valid_string(string(data)) {
		return ""
	}
	return string(data)
}

// The path set by a line `XDG_NAME_DIR="$HOME/path"` or
// `XDG_NAME_DIR="/path"`, empty for any other line.
@(private = "file")
path_from_line :: proc(
	line, home: string,
	allocator := context.temp_allocator,
) -> string {
	eq := strings.index_byte(line, '=')
	if eq < 0 {
		return ""
	}
	key := strings.trim_space(line[:eq])
	quoted := strings.trim_space(line[eq + 1:])
	if !strings.has_prefix(key, "XDG_") ||
	   !strings.has_suffix(key, "_DIR") ||
	   !strings.has_prefix(quoted, `"`) {
		return ""
	}
	// up to the closing quote, without the backslashes of escapes
	value := make([dynamic]u8, context.temp_allocator)
	closed := false
	for i := 1; i < len(quoted); i += 1 {
		if quoted[i] == '"' {
			closed = true
			break
		}
		if quoted[i] == '\\' && i + 1 < len(quoted) {
			i += 1
		}
		append(&value, quoted[i])
	}
	if !closed {
		return ""
	}
	v := string(value[:])
	if v == "$HOME" || strings.has_prefix(v, "$HOME/") {
		rest := v[len("$HOME"):]
		v = strings.concatenate({home, rest}, context.temp_allocator)
	}
	if v == "" || v[0] != '/' {
		return ""
	}
	return dir_normalized_path(v, allocator)
}
