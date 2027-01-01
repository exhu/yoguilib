// A centered text and a button cycling its color. `--quit-after <ms>` closes
// the window after that time (for smoke runs), `--screenshot <path>` saves
// the first frame as PNG.
package main

import "core:os"
import "core:strconv"

import yg "../../yoguilib"

main :: proc() {
	context.allocator = yg.memcheck_begin()
	if !run() {
		os.exit(1)
	}
}

// The argument after `name`; empty if not given.
argument :: proc(name: string) -> string {
	for arg, i in os.args {
		if arg == name && i + 1 < len(os.args) {
			return os.args[i + 1]
		}
	}
	return ""
}

Quit_After :: struct {
	using controller: yg.Controller,
	ms:               int,
}

@(rodata)
QUIT_AFTER_PROCS := yg.Controller_Procs {
	on_push = proc(c: ^yg.Controller) {
		yg.controller_start_timer(c, (^Quit_After)(c.data).ms, .One_Shot)
	},
	on_timer = proc(c: ^yg.Controller, id: yg.Timer_Id, dt: f32) {
		yg.ui_request_quit(c.ui)
	},
}

run :: proc() -> bool {
	ui: yg.Ui
	yg.ui_init(&ui, "yguilib Hello World", 640, 480)
	defer yg.ui_destroy(&ui)

	model := yg.model_create_shared(&ui.models, Hello_Model)
	view: Hello_View
	hello_view_init(&view, &ui, yg.handle_reader(model))
	yg.ui_set_root(&ui, view.root)

	controller: Hello_Controller
	hello_controller_init(&controller, &view, model)
	yg.ui_push_controller(&ui, &controller)

	quit: Quit_After
	quit.procs = &QUIT_AFTER_PROCS
	quit.data = &quit
	if ms, ok := strconv.parse_int(argument("--quit-after")); ok && ms > 0 {
		quit.ms = ms
		yg.ui_push_controller(&ui, &quit)
	}
	if path := argument("--screenshot"); path != "" {
		yg.ui_request_screenshot(&ui, path)
	}
	return yg.ui_run(&ui)
}
