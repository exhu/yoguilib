// Showcase and testbed of the library. `--page <name>` picks the first page
// (default: video), `--screenshot <png>` saves the first settled frame and
// quits, and `--quit-after <ms>` closes the window after that time. Other
// options are an error.
//
// Keys: [1-9,0] and [Ctrl+(Shift+)Tab] switch pages, [Tab]/[Shift+Tab] and
// [F6] move the focus, [Ctrl+T] next theme, [Ctrl+Shift+T] relief or flat
// controls, [Alt+F12] debug draw, [F12] screenshot, [Ctrl+=/-/0] UI scale,
// [Q]/[Esc] quit. Each page shows its own keys.
package main

import "core:fmt"
import "core:os"

import yg "../../yoguilib"

// Exits with 2 for a rejected command line and with 1 if the demo failed or
// a screenshot was asked for and not written, as the D guidemo does.
main :: proc() {
	context.allocator = yg.memcheck_begin()
	options, err := options_parse(os.args[1:])
	if err.reason != "" {
		fmt.eprintfln("guidemo: %s %s", err.reason, err.arg)
		os.exit(2)
	}
	if !run(options) {
		os.exit(1)
	}
}

run :: proc(options: Options) -> bool {
	shoot := options.screenshot != ""
	before, existed := file_time(options.screenshot)

	// freed after the `Ui`, whose controllers are part of the page states
	demo: Demo
	defer demo_destroy(&demo)
	ui: yg.Ui
	yg.ui_init(&ui, "yoguilib feature demo - guidemo", 1280, 720)
	defer yg.ui_destroy(&ui)
	demo_init(&demo, &ui, options.page)

	auto: Auto_Quit
	auto_quit_push(&auto, &ui, options.quit_ms, options.screenshot)
	if !yg.ui_run(&ui) {
		return false
	}
	if shoot && !file_written(options.screenshot, before, existed) {
		fmt.eprintfln("guidemo: not written: %s", options.screenshot)
		return false
	}
	return true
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
