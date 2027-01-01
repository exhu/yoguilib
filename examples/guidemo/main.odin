// Showcase and testbed of the library. `--page <name>` picks the first page,
// `--screenshot <png>` saves the first settled frame and quits, and
// `--quit-after <ms>` closes the window after that time.
//
// Keys: [1-9,0] and [Ctrl+(Shift+)Tab] switch pages, [Tab]/[Shift+Tab] and
// [F6] move the focus, [Ctrl+T] next theme, [Ctrl+Shift+T] relief or flat
// controls, [Alt+F12] debug draw, [F12] screenshot, [Ctrl+=/-/0] UI scale,
// [Q]/[Esc] quit. Each page shows its own keys.
package main

import "core:os"
import "core:strconv"

import yg "../../yoguilib"

// Until the video page exists.
DEFAULT_PAGE :: "layout"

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

run :: proc() -> bool {
	page_name := argument("--page")
	page, found := page_find(page_name if page_name != "" else DEFAULT_PAGE)
	if !found {
		os.write_string(os.stderr, "guidemo: unknown page\n")
		return false
	}

	// freed after the `Ui`, whose controllers are part of the page states
	demo: Demo
	defer demo_destroy(&demo)
	ui: yg.Ui
	yg.ui_init(&ui, "yoguilib feature demo - guidemo", 1280, 720)
	defer yg.ui_destroy(&ui)
	demo_init(&demo, &ui, page)

	auto: Auto_Quit
	ms, ok := strconv.parse_int(argument("--quit-after"))
	auto_quit_push(
		&auto,
		&ui,
		ms if ok else 0,
		argument("--screenshot"),
	)
	return yg.ui_run(&ui)
}

// Time for the first frames and the fades of a new window to finish.
SCREENSHOT_DELAY_MS :: 500

// Serves `--quit-after` and `--screenshot`.
Auto_Quit :: struct {
	using controller: yg.Controller,
	quit_ms:          int,
	screenshot:       string,
	quit_timer:       yg.Timer_Id,
	shot_timer:       yg.Timer_Id,
}

auto_quit_push :: proc(
	a: ^Auto_Quit,
	ui: ^yg.Ui,
	quit_ms: int,
	screenshot: string,
) {
	a.procs = &AUTO_QUIT_PROCS
	a.data = a
	a.quit_ms = quit_ms
	a.screenshot = screenshot
	yg.ui_push_controller(ui, a)
}

@(private = "file", rodata)
AUTO_QUIT_PROCS := yg.Controller_Procs {
	on_push = proc(c: ^yg.Controller) {
		a := (^Auto_Quit)(c.data)
		if a.quit_ms > 0 {
			a.quit_timer = yg.controller_start_timer(c, a.quit_ms, .One_Shot)
		}
		if a.screenshot != "" {
			a.shot_timer = yg.controller_start_timer(
				c,
				SCREENSHOT_DELAY_MS,
				.One_Shot,
			)
		}
	},
	on_timer = proc(c: ^yg.Controller, id: yg.Timer_Id, dt: f32) {
		a := (^Auto_Quit)(c.data)
		if id != a.shot_timer {
			yg.ui_request_quit(c.ui)
			return
		}
		yg.ui_request_screenshot(c.ui, a.screenshot)
		if root := yg.ui_root(c.ui); root != nil {
			// a frame to capture
			yg.widget_update(root, .Visuals)
		}
		// quits after the step which paints it
		a.quit_timer = yg.controller_start_timer(c, 50, .One_Shot)
	},
}
