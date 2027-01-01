// Controllers of common tools: screenshots, UI scale and debug draw. Their
// shortcuts are commands of the global input context.
package utils

import "core:strconv"
import "core:strings"
import sdl "vendor:sdl3"

import yg ".."
import "../commands"

// Binds `chords` (`fallback` if none) to the command in the global context,
// unless it has bindings already.
@(private)
bind_shortcuts :: proc(
	reg: ^commands.Registry,
	id: yg.Event_Id,
	chords: []yg.Key_Chord,
	fallback: yg.Key_Chord,
) {
	if len(commands.bindings(reg, id)) > 0 {
		return
	}
	defaults := [1]yg.Key_Chord{fallback}
	list := chords if len(chords) > 0 else defaults[:]
	for chord in list {
		commands.bind(
			reg,
			{
				trigger = chord,
				command = id,
				context_name = yg.GLOBAL_INPUT_CONTEXT,
			},
		)
	}
}

// A press of the command `def`.
@(private)
is_press :: proc(def: commands.Command, ev: yg.App_Event) -> bool {
	return(
		yg.view_event_matches(def, ev) &&
		yg.view_event_payload(def, ev).phase == .Press \
	)
}

// The command set, registered with the prefix "yguilib.screenshot".
Screenshot_Commands :: struct {
	capture: commands.Command,
}

// The zero value is F12, the current directory and "screenshot".
Screenshot_Options :: struct {
	// Only read by `screenshot_controller_push`.
	shortcuts: []yg.Key_Chord,
	// Borrowed; created when missing.
	directory: string,
	// Of the file name, borrowed.
	prefix:    string,
}

Screenshot_Controller :: struct {
	using controller: yg.Controller,
	commands:         Screenshot_Commands,
	options:          Screenshot_Options,
}

// Saves `<dir>/<prefix>-YYYYMMDD-HHMMSS.png` on the shortcut. The `Ui` owns
// the controller; push one only.
screenshot_controller_push :: proc(
	ui: ^yg.Ui,
	options := Screenshot_Options{},
	loc := #caller_location,
) -> ^Screenshot_Controller {
	c := new(Screenshot_Controller, ui.allocator, loc)
	c.procs = &SCREENSHOT_PROCS
	c.data = c
	c.options = options
	if c.options.directory == "" {
		c.options.directory = "."
	}
	if c.options.prefix == "" {
		c.options.prefix = "screenshot"
	}
	reg := commands.registry_of(ui, loc)
	commands.register_set(
		reg,
		&c.commands,
		"yguilib.screenshot",
		{{field = "capture", label = "Take screenshot"}},
		loc,
	)
	bind_shortcuts(
		reg,
		c.commands.capture.id,
		options.shortcuts,
		{key = sdl.K_F12, scancode = .F12},
	)
	c.options.shortcuts = nil
	yg.ui_push_controller(ui, c, loc)
	return c
}

// `<dir>/<prefix>-YYYYMMDD-HHMMSS.png` for `time`, with `-2`, `-3`, ...
// while the file exists. In the temporary allocator.
screenshot_path :: proc(
	directory, prefix: string,
	time: sdl.DateTime,
) -> string {
	buf: [15]u8
	put :: proc(buf: []u8, value: i32) {
		v := value
		#reverse for &c in buf {
			c = u8('0' + v % 10)
			v /= 10
		}
	}
	put(buf[0:4], i32(time.year))
	put(buf[4:6], i32(time.month))
	put(buf[6:8], i32(time.day))
	buf[8] = '-'
	put(buf[9:11], i32(time.hour))
	put(buf[11:13], i32(time.minute))
	put(buf[13:15], i32(time.second))
	base := strings.concatenate(
		{directory, "/", prefix, "-", string(buf[:])},
		context.temp_allocator,
	)
	path := strings.concatenate({base, ".png"}, context.temp_allocator)
	for n := 2; path_exists(path); n += 1 {
		digits: [24]u8
		path = strings.concatenate(
			{base, "-", strconv.write_int(digits[:], i64(n), 10), ".png"},
			context.temp_allocator,
		)
	}
	return path
}

@(private = "file")
path_exists :: proc(path: string) -> bool {
	cpath := strings.clone_to_cstring(path, context.temp_allocator)
	return sdl.GetPathInfo(cpath, nil)
}

@(private = "file")
take_screenshot :: proc(c: ^Screenshot_Controller) {
	dir := strings.clone_to_cstring(
		c.options.directory,
		context.temp_allocator,
	)
	if !sdl.CreateDirectory(dir) {
		sdl.Log("yoguilib: cannot create the screenshot directory %s", dir)
		return
	}
	now: sdl.Time
	date: sdl.DateTime
	if !sdl.GetCurrentTime(&now) || !sdl.TimeToDateTime(now, &date, true) {
		sdl.Log("yoguilib: no time for a screenshot: %s", sdl.GetError())
		return
	}
	path := screenshot_path(c.options.directory, c.options.prefix, date)
	yg.ui_request_screenshot(c.ui, path)
	// a frame to capture
	if root := yg.ui_root(c.ui); root != nil {
		yg.widget_update(root, .Visuals)
	}
}

@(private = "file", rodata)
SCREENSHOT_PROCS := yg.Controller_Procs {
	handle_event = proc(c: ^yg.Controller, ev: yg.App_Event) -> bool {
		self := (^Screenshot_Controller)(c.data)
		if !is_press(self.commands.capture, ev) {
			return false
		}
		take_screenshot(self)
		return true
	},
	destroy = proc(c: ^yg.Controller) {
		free(c.data, c.ui.allocator)
	},
}
