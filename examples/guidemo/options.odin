// The command line: `--page <name>`, `--screenshot <png>` and
// `--quit-after <ms>`.
package main

import "core:os"
import "core:strconv"
import "core:time"

DEFAULT_PAGE :: "video"

Options :: struct {
	// Index in `PAGES` of the first page.
	page:       int,
	// File of `--screenshot`; empty without it.
	screenshot: string,
	// Of `--quit-after`; 0 for never.
	quit_ms:    int,
}

// Why a command line was rejected: `reason` about `arg`.
Options_Error :: struct {
	reason, arg: string,
}

// Parses the arguments after the program name. An empty `reason` means they
// are fine.
options_parse :: proc(args: []string) -> (out: Options, err: Options_Error) {
	out.page, _ = page_find(DEFAULT_PAGE)
	for i := 0; i < len(args); i += 2 {
		name := args[i]
		switch name {
		case "--page", "--screenshot", "--quit-after":
		case:
			return out, {"unknown option:", name}
		}
		if i + 1 >= len(args) || args[i + 1] == "" {
			return out, {"missing value of", name}
		}
		value := args[i + 1]
		switch name {
		case "--page":
			found: bool
			if out.page, found = page_find(value); !found {
				return out, {"unknown page:", value}
			}
		case "--screenshot":
			out.screenshot = value
		case "--quit-after":
			ms, ok := strconv.parse_int(value)
			if !ok || ms <= 0 {
				return out, {"invalid value of", name}
			}
			out.quit_ms = ms
		}
	}
	return
}

// Modification time of the file `path`; false if there is none.
file_time :: proc(path: string) -> (time.Time, bool) {
	if !os.is_file(path) {
		return {}, false
	}
	t, err := os.modification_time_by_path(path)
	return t, err == nil
}

// True if `path` is a file which did not exist or had another time before.
file_written :: proc(path: string, before: time.Time, existed: bool) -> bool {
	now, ok := file_time(path)
	return ok && (!existed || now != before)
}
