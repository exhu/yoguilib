package main

// A gamepad drawn with canvas paths from SVG data and CSS colors.

import "core:math"

import yg "../../yoguilib"
import "../../yoguilib/render"

// The paths of the drawing, built once.
Gamepad_Paths :: struct {
	left_bumper, right_bumper: render.Path2d,
	body:                      render.Path2d,
	dpad, dpad_center:         render.Path2d,
	faces:                     [4]render.Path2d,
	sockets, caps:             [2]render.Path2d,
	menu, home:                render.Path2d,
}

Gamepad_Page :: struct {
	using base: Page_Base,
	paths:      Gamepad_Paths,
}

@(private = "file")
gamepad_path_list :: proc(p: ^Gamepad_Paths) -> [15]^render.Path2d {
	return {
		&p.left_bumper,
		&p.right_bumper,
		&p.body,
		&p.dpad,
		&p.dpad_center,
		&p.faces[0],
		&p.faces[1],
		&p.faces[2],
		&p.faces[3],
		&p.sockets[0],
		&p.sockets[1],
		&p.caps[0],
		&p.caps[1],
		&p.menu,
		&p.home,
	}
}

@(private = "file")
build_gamepad :: proc(p: ^Gamepad_Paths, demo: ^Demo) {
	for path in gamepad_path_list(p) {
		render.path_init(path, demo.allocator)
	}
	render.path_add_svg(
		&p.left_bumper,
		"M 155 112 C 165 88, 225 88, 235 106 Z",
	)
	render.path_add_svg(
		&p.right_bumper,
		"M 365 106 C 375 88, 435 88, 445 112 Z",
	)
	render.path_add_svg(
		&p.body,
		"M 190 105 L 410 105 " +
		"C 455 105, 485 135, 500 200 " +
		"C 515 265, 505 320, 465 325 " +
		"C 435 328, 415 295, 395 260 " +
		"C 385 242, 370 235, 350 235 " +
		"L 250 235 " +
		"C 230 235, 215 242, 205 260 " +
		"C 185 295, 165 328, 135 325 " +
		"C 95 320, 85 265, 100 200 " +
		"C 115 135, 145 105, 190 105 Z",
	)
	render.path_round_rect(&p.dpad, {180, 145, 20, 60}, 4)
	render.path_round_rect(&p.dpad, {160, 165, 60, 20}, 4)
	render.path_arc(&p.dpad_center, {190, 175}, 5, 0, 2 * math.PI)
	centers := [4]render.Point {
		{410, 150},
		{435, 175},
		{410, 200},
		{385, 175},
	}
	for c, i in centers {
		render.path_arc(&p.faces[i], c, 11, 0, 2 * math.PI)
	}
	for x, i in ([2]f32{248, 352}) {
		render.path_arc(&p.sockets[i], {x, 212}, 24, 0, 2 * math.PI)
		render.path_arc(&p.caps[i], {x, 212}, 16, 0, 2 * math.PI)
	}
	render.path_round_rect(&p.menu, {268, 152, 18, 7}, 3.5)
	render.path_round_rect(&p.menu, {314, 152, 18, 7}, 3.5)
	render.path_arc(&p.home, {300, 178}, 9, 0, 2 * math.PI)
}

gamepad_page_build :: proc(
	demo: ^Demo,
	index: int,
	root: ^yg.Widget,
) -> rawptr {
	p := page_new(Gamepad_Page, demo, index)
	build_gamepad(&p.paths, demo)
	card := section_card(
		root,
		"gamepadCard",
		"gamepadCardTitle",
		{20, 68, 1240, 572},
		"Canvas 2D Gamepad Vector",
	)
	w := yg.widget_make(
		card.ui,
		card,
		{
			name = "gamepadCanvas",
			rect = {320, 98, 600, 400},
			background = round_bg(NOTE_BG, 12),
			border = yg.Border {
				color = FRAME_BORDER,
				style = .Round_Dashed,
				width = 1,
				corner_radius = 12,
				dash_len = 6,
				gap = 4,
			},
		},
	)
	w.clip_children = true
	yg.widget_add_custom_draw(w, {procedure = draw_gamepad, data = p})
	page_push(p, &GAMEPAD_PROCS)
	gamepad_status(p)
	return p
}

gamepad_page_destroy :: proc(demo: ^Demo, state: rawptr) {
	p := (^Gamepad_Page)(state)
	for path in gamepad_path_list(&p.paths) {
		render.path_destroy(path)
	}
	page_free(demo, state)
}

@(private = "file")
gamepad_status :: proc(p: ^Gamepad_Page) {
	demo_page_status(
		p.demo,
		p.index,
		"Path2d SVG & color helpers (600x400)",
	)
}

@(private = "file")
draw_gamepad :: proc(r: ^render.Renderer, w: ^yg.Widget, data: rawptr) {
	p := &(^Gamepad_Page)(data).paths
	light := w.ui.theme.kind != .Dark
	shown :: proc(light: bool, dark, pale: string) -> render.Color {
		return render.color_from_string(pale if light else dark)
	}
	inset := shown(light, "#151821", "#eef1f6")
	body := shown(light, "#2b3140", "#c3cad8")
	grey := render.color_from_string("#64748b")
	c := render.renderer_canvas(r)
	render.canvas_set_line_join(c, .Round)
	render.canvas_set_line_cap(c, .Round)
	render.canvas_set_fill_style(c, shown(light, "#1f2430", "#a3adc0"))
	render.canvas_fill(c, &p.left_bumper)
	render.canvas_fill(c, &p.right_bumper)
	render.canvas_set_fill_style(c, body)
	render.canvas_set_stroke_style(c, shown(light, "#4b556b", "#75829a"))
	render.canvas_set_line_width(c, 4)
	render.canvas_fill(c, &p.body)
	render.canvas_stroke(c, &p.body)
	render.canvas_set_fill_style(c, inset)
	render.canvas_fill(c, &p.dpad)
	render.canvas_set_fill_style(c, body)
	render.canvas_fill(c, &p.dpad_center)
	colors := [4]string{"#f59e0b", "#ef4444", "#10b981", "#3b82f6"}
	for color, i in colors {
		render.canvas_set_fill_style(c, render.color_from_string(color))
		render.canvas_fill(c, &p.faces[i])
	}
	cap_fill := shown(light, "#3c4457", "#d5dae5")
	cap_stroke := shown(light, "#5a657d", "#75829a")
	for i in 0 ..< 2 {
		render.canvas_set_fill_style(c, inset)
		render.canvas_fill(c, &p.sockets[i])
		render.canvas_set_fill_style(c, cap_fill)
		render.canvas_set_stroke_style(c, cap_stroke)
		render.canvas_set_line_width(c, 2)
		render.canvas_fill(c, &p.caps[i])
		render.canvas_stroke(c, &p.caps[i])
	}
	render.canvas_set_fill_style(c, grey)
	render.canvas_fill(c, &p.menu)
	render.canvas_set_fill_style(c, inset)
	render.canvas_set_stroke_style(c, grey)
	render.canvas_set_line_width(c, 2)
	render.canvas_fill(c, &p.home)
	render.canvas_stroke(c, &p.home)
}

@(private = "file", rodata)
GAMEPAD_PROCS := yg.Controller_Procs {
	on_models_changed = proc(c: ^yg.Controller) {
		gamepad_status((^Gamepad_Page)(c.data))
	},
}
