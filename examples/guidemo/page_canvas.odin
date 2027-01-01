package main

// Canvas paths, paints, clips, images, offscreen targets, patterns and text.
//
// The draw procedures run with the canvas origin at the content origin of
// their widget; `Renderer` calls take window coordinates, see `to_window`.

import "core:fmt"
import "core:math"
import sdl "vendor:sdl3"

import yg "../../yoguilib"
import "../../yoguilib/render"
import "../../yoguilib/utils"

// The section shown in slot 7, cycled with [I].
Canvas_Slot :: enum {
	Interop,
	Images,
	Offscreen,
	Patterns,
	Text,
}

Canvas_Model :: struct {
	using model: yg.Model,
	// Of the dashed lines, in pixels.
	dash_offset: f32,
	rotation:    f32,
	animating:   bool,
	slot7:       Canvas_Slot,
	// Blur of the hard shadow.
	shadow_blur: int,
	// Counts the [P] requests to save the offscreen image to `save_path`.
	save_serial: int,
	save_path:   [96]u8,
	save_len:    int,
}

ANIM_INTERVAL_MS :: 33
// Per second.
DASH_SPEED :: 24
ROTATION_SPEED :: 1.2
MAX_SHADOW_BLUR :: 16
SHADOW_BLUR_STEP :: 2

@(private = "file")
SAMPLE_PNG := #load("sample.png")

// Side of the offscreen target in logic units.
@(private = "file")
OFFSCREEN_SIZE :: 80

Canvas_Page :: struct {
	using base:  Page_Base,
	model:       yg.Model_Handle(Canvas_Model),
	reader:      yg.Model_Reader(Canvas_Model),
	switcher:    yg.Model_Handle(yg.Switcher_Model),
	// Repainted when the model changes.
	animated:    [dynamic; 6]^yg.Widget,
	timer:       yg.Timer_Id,
	image:       render.Image,
	// Created by the first draw which needs them.
	texture:     render.Texture,
	offscreen:   render.Render_Target,
	saved:       int,
	paths:       Canvas_Paths,
}

Canvas_Paths :: struct {
	curves, arcs, arc_to, ellipse, round_rect, star: render.Path2d,
	cap_line, join, sharp, dash_line, arrow:         render.Path2d,
	stripes, circle, wave, unit_rect:                render.Path2d,
	clip_circle, nested_rect, nested_circle:         render.Path2d,
	grad_rect, grad_circle, image_clip:              render.Path2d,
	shadow_card, shadow_badge, shadow_line:          render.Path2d,
	guide_v, guide_h:                                render.Path2d,
	tile_rect, strip_x, once_rect, rot_circle:       render.Path2d,
	stroke_wave, rt_rect:                            render.Path2d,
}

// `Canvas_Paths` as an array.
@(private = "file")
path_list :: proc(p: ^Canvas_Paths) -> []render.Path2d {
	count := size_of(Canvas_Paths) / size_of(render.Path2d)
	return ([^]render.Path2d)(p)[:count]
}

canvas_page_build :: proc(
	demo: ^Demo,
	index: int,
	root: ^yg.Widget,
) -> rawptr {
	p := page_new(Canvas_Page, demo, index)
	ui := demo.ui
	p.model = yg.model_create_shared(&ui.models, Canvas_Model)
	p.model.model.animating = true
	p.model.model.slot7 = .Images
	p.reader = yg.handle_reader(p.model)
	p.switcher = yg.model_create_shared(&ui.models, yg.Switcher_Model)
	p.switcher.model.active_index = int(Canvas_Slot.Images)
	// the embedded PNG always decodes
	p.image, _ = render.image_load_memory(SAMPLE_PNG, demo.allocator)
	build_paths(&p.paths, demo)
	build_sections(p, root)

	slot_id := p.model.model.slot
	page_watch(demo, root, canvas_update, p, slot_id)
	page_push(p, &CANVAS_PROCS, slot_id)
	sync_anim_timer(p)
	canvas_status(p)
	return p
}

canvas_page_destroy :: proc(demo: ^Demo, state: rawptr) {
	p := (^Canvas_Page)(state)
	for &path in path_list(&p.paths) {
		render.path_destroy(&path)
	}
	render.image_destroy(&p.image)
	page_free(demo, state)
}

@(private = "file")
canvas_status :: proc(p: ^Canvas_Page) {
	m := yg.handle_get(p.model)
	next := [Canvas_Slot]string {
		.Interop   = "images",
		.Images    = "offscreen",
		.Offscreen = "patterns",
		.Patterns  = "text",
		.Text      = "interop",
	}
	demo_page_status(
		p.demo,
		p.index,
		fmt.tprintf(
			"[Space] %s animation | [I] Show %s | [P] Save offscreen PNG " +
			"| [S] Shadow blur",
			"Pause" if m.animating else "Resume",
			next[m.slot7],
		),
	)
}

// Marks the drawings which depend on the model.
@(private = "file")
canvas_update :: proc(data: rawptr) {
	p := (^Canvas_Page)(data)
	if !yg.reader_changed(&p.reader) {
		return
	}
	for w in p.animated {
		yg.widget_update(w, .Visuals)
	}
}

// Starts the timer when animation is wanted, stops it otherwise.
@(private = "file")
sync_anim_timer :: proc(p: ^Canvas_Page) {
	if yg.handle_get(p.model).animating && page_is_active(p) {
		if p.timer == yg.INVALID_TIMER_ID {
			p.timer = yg.controller_start_timer(
				p,
				ANIM_INTERVAL_MS,
				.Repeat,
			)
		}
	} else if p.timer != yg.INVALID_TIMER_ID {
		yg.controller_stop_timer(p, &p.timer)
	}
}

@(private = "file")
request_save :: proc(m: ^Canvas_Model) {
	now: sdl.Time
	date: sdl.DateTime
	if !sdl.GetCurrentTime(&now) || !sdl.TimeToDateTime(now, &date, true) {
		sdl.Log("guidemo: no time for an image: %s", sdl.GetError())
		return
	}
	path := utils.screenshot_path(".", "offscreen", date)
	m.save_len = copy(m.save_path[:], path)
	m.save_serial += 1
	m.slot7 = .Offscreen
}

@(private = "file")
canvas_key :: proc(p: ^Canvas_Page, ev: yg.App_Event) -> bool {
	m := yg.handle_get(p.model)
	switch {
	case is_key(ev, sdl.K_SPACE, .SPACE):
		yg.model_edit(m)
		m.animating = !m.animating
	case is_key(ev, sdl.K_I, .I):
		yg.model_edit(m)
		m.slot7 = Canvas_Slot((int(m.slot7) + 1) % len(Canvas_Slot))
	case is_key(ev, sdl.K_P, .P):
		yg.model_edit(m)
		request_save(m)
	case is_key(ev, sdl.K_S, .S):
		yg.model_edit(m)
		next := m.shadow_blur + SHADOW_BLUR_STEP
		m.shadow_blur = 0 if next > MAX_SHADOW_BLUR else next
	case:
		return false
	}
	yg.model_commit(m)
	sync_anim_timer(p)
	return true
}

@(private = "file", rodata)
CANVAS_PROCS := yg.Controller_Procs {
	handle_event = proc(c: ^yg.Controller, ev: yg.App_Event) -> bool {
		p := (^Canvas_Page)(c.data)
		return page_is_active(p) && canvas_key(p, ev)
	},
	on_models_changed = proc(c: ^yg.Controller) {
		p := (^Canvas_Page)(c.data)
		slot := int(yg.handle_get(p.model).slot7)
		s := yg.handle_get(p.switcher)
		if s.active_index != slot {
			yg.model_edit(s)
			s.active_index = slot
			yg.model_commit(s)
		}
		sync_anim_timer(p)
		canvas_status(p)
	},
	on_timer = proc(c: ^yg.Controller, id: yg.Timer_Id, dt: f32) {
		p := (^Canvas_Page)(c.data)
		if id != p.timer {
			return
		}
		m := yg.handle_edit(p.model)
		m.dash_offset = math.mod(m.dash_offset + dt * DASH_SPEED, 1000)
		m.rotation = math.mod(m.rotation + dt * ROTATION_SPEED, 2 * math.PI)
		yg.handle_commit(p.model)
	},
	on_pop = proc(c: ^yg.Controller) {
		// while the GL context is alive
		p := (^Canvas_Page)(c.data)
		render.texture_destroy(&p.texture)
		render.render_target_destroy(&p.offscreen)
	},
}

@(private = "file")
build_paths :: proc(p: ^Canvas_Paths, demo: ^Demo) {
	for &path in path_list(p) {
		render.path_init(&path, demo.allocator)
	}
	PI :: math.PI
	move :: render.path_move_to
	line :: render.path_line_to
	cubic :: render.path_cubic_to

	move(&p.curves, {10, 50})
	render.path_quad_to(&p.curves, {60, -10}, {110, 50})
	move(&p.curves, {130, 50})
	cubic(&p.curves, {160, -10}, {210, 100}, {250, 20})

	move(&p.arcs, {55, 115})
	render.path_arc(&p.arcs, {55, 115}, 40, -0.25 * PI, 1.25 * PI)
	render.path_close(&p.arcs)

	move(&p.arc_to, {130, 80})
	render.path_arc_to(&p.arc_to, {240, 80}, {240, 150}, 35)
	line(&p.arc_to, {240, 150})

	render.path_ellipse(&p.ellipse, {60, 195}, {50, 25}, 0.3, 0, 2 * PI)
	render.path_round_rect(&p.round_rect, {130, 170, 120, 50}, 14)

	for i in 0 ..< 5 {
		a := -0.5 * PI + f32(i) * 4 * PI / 5
		point := render.Point{55 * math.cos(a), 55 * math.sin(a)}
		if i == 0 {
			move(&p.star, point)
		} else {
			line(&p.star, point)
		}
	}
	render.path_close(&p.star)

	move(&p.cap_line, {0, 0})
	line(&p.cap_line, {90, 0})
	move(&p.join, {0, 20})
	line(&p.join, {25, 0})
	line(&p.join, {50, 20})
	line(&p.join, {75, 0})
	move(&p.sharp, {0, 0})
	line(&p.sharp, {50, 10})
	line(&p.sharp, {0, 20})
	move(&p.dash_line, {0, 0})
	line(&p.dash_line, {246, 0})

	move(&p.arrow, {-40, -15})
	for point in ([?]render.Point {
			{15, -15},
			{15, -30},
			{45, 0},
			{15, 30},
			{15, 15},
			{-40, 15},
		}) {
		line(&p.arrow, point)
	}
	render.path_close(&p.arrow)

	for i in 0 ..< 24 {
		render.path_rect(&p.stripes, {f32(-60 + i * 16), -10, 8, 260})
	}
	render.path_arc(&p.circle, {0, 0}, 1, 0, 2 * PI)
	move(&p.wave, {10, 200})
	for i in 0 ..< 4 {
		x := f32(10 + i * 60)
		cubic(&p.wave, {x + 20, 170}, {x + 40, 230}, {x + 60, 200})
	}
	render.path_rect(&p.unit_rect, {0, 0, 1, 1})
	render.path_arc(&p.clip_circle, {70, 85}, 60, 0, 2 * PI)
	render.path_rect(&p.nested_rect, {150, 25, 100, 120})
	render.path_arc(&p.nested_circle, {150, 85}, 90, 0, 2 * PI)
	render.path_rect(&p.grad_rect, {10, 10, 110, 130})
	render.path_arc(&p.grad_circle, {195, 75}, 60, 0, 2 * PI)
	render.path_arc(&p.image_clip, {236, 128}, 26, 0, 2 * PI)

	render.path_round_rect(&p.shadow_card, {20, 20, 110, 80}, 14)
	render.path_arc(&p.shadow_badge, {200, 60}, 38, 0, 2 * PI)
	move(&p.shadow_line, {24, 160})
	cubic(&p.shadow_line, {80, 120}, {160, 220}, {240, 160})

	move(&p.guide_v, {133, 0})
	line(&p.guide_v, {133, 56})
	move(&p.guide_h, {0, 80})
	line(&p.guide_h, {130, 80})

	render.path_round_rect(&p.tile_rect, {8, 16, 120, 74}, 10)
	render.path_rect(&p.strip_x, {142, 16, 116, 36})
	render.path_rect(&p.once_rect, {142, 72, 116, 36})
	render.path_arc(&p.rot_circle, {46, 152}, 36, 0, 2 * PI)
	move(&p.stroke_wave, {10, 218})
	cubic(&p.stroke_wave, {34, 198}, {58, 236}, {83, 218})
	cubic(&p.stroke_wave, {108, 198}, {132, 236}, {156, 218})
	render.path_round_rect(&p.rt_rect, {168, 134, 90, 90}, 8)
}

CARD_WIDTH :: 290
CARD_HEIGHT :: 280
CARD_GAP :: 20

@(private = "file")
Draw_Proc :: #type proc(
	r: ^render.Renderer,
	w: ^yg.Widget,
	data: rawptr,
)

// A card with its drawing board; `names` are the card, its title and the
// board.
@(private = "file")
section :: proc(
	p: ^Canvas_Page,
	parent: ^yg.Widget,
	pos: render.Point,
	card_name, title_name, name, title: string,
	draw: Draw_Proc,
) -> ^yg.Widget {
	card := section_card(
		parent,
		card_name,
		title_name,
		{pos.x, pos.y, CARD_WIDTH, CARD_HEIGHT},
		title,
	)
	// dark in all themes, like the colors drawn on it
	w := yg.widget_make(
		card.ui,
		card,
		{
			name = name,
			rect = {12, 36, 266, 232},
			background = round_bg(render.Color{0.13, 0.15, 0.18, 1}, 6),
		},
	)
	yg.widget_add_custom_draw(w, {procedure = draw, data = p})
	return w
}

@(private = "file")
build_sections :: proc(p: ^Canvas_Page, root: ^yg.Widget) {
	cell :: proc(col, row: int) -> render.Point {
		return {
			f32(20 + col * (CARD_WIDTH + CARD_GAP)),
			f32(68 + row * (CARD_HEIGHT + CARD_GAP)),
		}
	}
	section(
		p,
		root,
		cell(0, 0),
		"canvasPathsCard",
		"canvasPathsTitle",
		"canvasPaths",
		"1. Paths",
		draw_paths,
	)
	section(
		p,
		root,
		cell(1, 0),
		"canvasFillRulesCard",
		"canvasFillRulesTitle",
		"canvasFillRules",
		"2. Fill rules",
		draw_fill_rules,
	)
	strokes := section(
		p,
		root,
		cell(2, 0),
		"canvasStrokesCard",
		"canvasStrokesTitle",
		"canvasStrokes",
		"3. Strokes (caps, joins, dashes)",
		draw_strokes,
	)
	transforms := section(
		p,
		root,
		cell(3, 0),
		"canvasTransformsCard",
		"canvasTransformsTitle",
		"canvasTransforms",
		"4. Transforms",
		draw_transforms,
	)
	section(
		p,
		root,
		cell(0, 1),
		"canvasClipCard",
		"canvasClipTitle",
		"canvasClip",
		"5. Clip",
		draw_clip,
	)
	section(
		p,
		root,
		cell(1, 1),
		"canvasGradientsCard",
		"canvasGradientsTitle",
		"canvasGradients",
		"6. Gradients",
		draw_gradients,
	)
	pos := cell(2, 1)
	slot := yg.widget_make(
		root.ui,
		root,
		{
			name = "canvasSlot7Switcher",
			rect = {pos.x, pos.y, CARD_WIDTH, CARD_HEIGHT},
		},
	)
	yg.widget_add_switcher(slot, p.switcher.model)
	defer yg.widget_switcher_sync(slot)
	// in the order of `Canvas_Slot`
	section(
		p,
		slot,
		{},
		"canvasInteropCard",
		"canvasInteropTitle",
		"canvasInterop",
		"7. Canvas + Renderer interop",
		draw_interop,
	)
	section(
		p,
		slot,
		{},
		"canvasImagesCard",
		"canvasImagesTitle",
		"canvasImages",
		"9. Images (draw_image)",
		draw_images,
	)
	offscreen := section(
		p,
		slot,
		{},
		"canvasOffscreenCard",
		"canvasOffscreenTitle",
		"canvasOffscreen",
		"10. Offscreen (Render_Target)",
		draw_offscreen,
	)
	patterns := section(
		p,
		slot,
		{},
		"canvasPatternsCard",
		"canvasPatternsTitle",
		"canvasPatterns",
		"11. Patterns",
		draw_patterns,
	)
	text := section(
		p,
		slot,
		{},
		"canvasTextCard",
		"canvasTextTitle",
		"canvasText",
		"12. Text (fill_text)",
		draw_text,
	)
	shadows := section(
		p,
		root,
		cell(3, 1),
		"canvasShadowsCard",
		"canvasShadowsTitle",
		"canvasShadows",
		"8. Shadows",
		draw_shadows,
	)
	append(
		&p.animated,
		strokes,
		transforms,
		offscreen,
		patterns,
		text,
		shadows,
	)
}

// The window position of the canvas-local `pos`.
@(private = "file")
to_window :: proc(r: ^render.Renderer, pos: render.Point) -> render.Point {
	cv := render.renderer_canvas(r)
	return render.transform_apply(render.canvas_current_transform(cv), pos)
}

@(private = "file")
rect_at :: proc(
	r: ^render.Renderer,
	pos: render.Point,
	width, height: f32,
) -> render.Rect {
	p := to_window(r, pos)
	return {p.x, p.y, width, height}
}

@(private = "file")
label_at :: proc(r: ^render.Renderer, text: string, pos: render.Point) {
	render.renderer_draw_text(
		r,
		text,
		to_window(r, pos),
		{0.8, 0.85, 0.92, 1},
		render.renderer_font(r, 13),
	)
}

@(private = "file")
fill :: proc(cv: ^render.Canvas, path: ^render.Path2d, color: render.Color) {
	render.canvas_set_fill_style(cv, color)
	render.canvas_fill(cv, path)
}

@(private = "file")
stroke :: proc(
	cv: ^render.Canvas,
	path: ^render.Path2d,
	color: render.Color,
) {
	render.canvas_set_stroke_style(cv, color)
	render.canvas_stroke(cv, path)
}

// Curves, arc, arc_to, ellipse and round rect.
@(private = "file")
draw_paths :: proc(r: ^render.Renderer, w: ^yg.Widget, data: rawptr) {
	p := &(^Canvas_Page)(data).paths
	cv := render.renderer_canvas(r)
	render.canvas_set_line_width(cv, 3)
	stroke(cv, &p.curves, {0.4, 0.75, 1, 1})
	fill(cv, &p.arcs, {0.95, 0.55, 0.25, 1})
	stroke(cv, &p.arc_to, {0.55, 0.95, 0.55, 1})
	fill(cv, &p.ellipse, {0.8, 0.45, 0.95, 1})
	fill(cv, &p.round_rect, {0.25, 0.45, 0.7, 1})
	render.canvas_set_line_width(cv, 2)
	stroke(cv, &p.round_rect, {0.9, 0.9, 0.95, 1})
}

// The same self-intersecting star with both fill rules.
@(private = "file")
draw_fill_rules :: proc(r: ^render.Renderer, w: ^yg.Widget, data: rawptr) {
	p := &(^Canvas_Page)(data).paths
	cv := render.renderer_canvas(r)
	render.canvas_set_line_width(cv, 1.5)
	for rule, i in ([2]render.Fill_Rule{.Non_Zero, .Even_Odd}) {
		render.canvas_save(cv)
		render.canvas_translate(cv, {f32(66 + i * 132), 110})
		render.canvas_set_fill_rule(cv, rule)
		fill(cv, &p.star, {0.95, 0.8, 0.3, 1})
		stroke(cv, &p.star, {0.95, 0.95, 0.95, 1})
		render.canvas_restore(cv)
	}
	label_at(r, "nonZero", {40, 190})
	label_at(r, "evenOdd", {172, 190})
}

// Caps, joins, miter limit and animated dashes.
@(private = "file")
draw_strokes :: proc(r: ^render.Renderer, w: ^yg.Widget, data: rawptr) {
	page := (^Canvas_Page)(data)
	p := &page.paths
	cv := render.renderer_canvas(r)
	render.canvas_set_line_width(cv, 10)
	for cap, i in ([3]render.Line_Cap{.Butt, .Round, .Square}) {
		render.canvas_save(cv)
		render.canvas_translate(cv, {14, f32(12 + i * 24)})
		render.canvas_set_line_cap(cv, cap)
		stroke(cv, &p.cap_line, {0.4, 0.85, 0.95, 1})
		render.canvas_restore(cv)
	}
	render.canvas_set_line_width(cv, 8)
	for join, i in ([3]render.Line_Join{.Miter, .Round, .Bevel}) {
		render.canvas_save(cv)
		render.canvas_translate(cv, {160, f32(2 + i * 26)})
		render.canvas_set_line_join(cv, join)
		stroke(cv, &p.join, {0.95, 0.65, 0.35, 1})
		render.canvas_restore(cv)
	}
	render.canvas_set_line_width(cv, 6)
	render.canvas_set_line_join(cv, .Miter)
	for limit, i in ([2]f32{10, 1.5}) {
		render.canvas_save(cv)
		render.canvas_translate(cv, {f32(20 + i * 130), 90})
		render.canvas_set_miter_limit(cv, limit)
		stroke(cv, &p.sharp, {0.75, 0.9, 0.45, 1})
		render.canvas_restore(cv)
	}

	offset := yg.handle_get(page.model).dash_offset
	dash0 := [2]f32{14, 6}
	dash1 := [4]f32{2, 6, 10, 6}
	yellow := render.Color{0.95, 0.95, 0.55, 1}
	render.canvas_save(cv)
	render.canvas_set_line_width(cv, 4)
	render.canvas_set_line_cap(cv, .Butt)
	render.canvas_set_line_dash_offset(cv, offset)
	render.canvas_set_line_dash(cv, render.line_dash_from_segments(dash0[:]))
	render.canvas_translate(cv, {10, 140})
	stroke(cv, &p.dash_line, yellow)
	render.canvas_set_line_cap(cv, .Round)
	render.canvas_set_line_dash(cv, render.line_dash_from_segments(dash1[:]))
	render.canvas_translate(cv, {0, 24})
	stroke(cv, &p.dash_line, yellow)
	render.canvas_set_line_dash_offset(cv, -offset)
	render.canvas_set_line_width(cv, 8)
	render.canvas_set_line_cap(cv, .Butt)
	render.canvas_set_line_dash(cv, render.line_dash_from_segments(dash0[:]))
	render.canvas_translate(cv, {0, 26})
	stroke(cv, &p.dash_line, {0.85, 0.45, 0.85, 1})
	render.canvas_restore(cv)
}

// Rotation from the model and a mirrored copy.
@(private = "file")
draw_transforms :: proc(r: ^render.Renderer, w: ^yg.Widget, data: rawptr) {
	page := (^Canvas_Page)(data)
	p := &page.paths
	rotation := yg.handle_get(page.model).rotation
	cv := render.renderer_canvas(r)
	render.canvas_save(cv)
	render.canvas_translate(cv, {70, 85})
	render.canvas_rotate(cv, rotation)
	fill(cv, &p.arrow, {0.35, 0.75, 0.95, 1})
	render.canvas_restore(cv)

	render.canvas_save(cv)
	render.canvas_translate(cv, {195, 85})
	render.canvas_scale(cv, {-1, 1})
	fill(cv, &p.arrow, {0.95, 0.55, 0.35, 1})
	render.canvas_restore(cv)

	render.canvas_save(cv)
	render.canvas_translate(cv, {133, 180})
	render.canvas_rotate(cv, -rotation)
	render.canvas_scale(cv, {1.1, 0.5})
	fill(cv, &p.arrow, {0.6, 0.9, 0.5, 1})
	render.canvas_restore(cv)
	label_at(r, "rotate", {48, 0})
	label_at(r, "scale(-1, 1)", {155, 0})
}

// Stripes inside a circle clip and a nested clip.
@(private = "file")
draw_clip :: proc(r: ^render.Renderer, w: ^yg.Widget, data: rawptr) {
	p := &(^Canvas_Page)(data).paths
	cv := render.renderer_canvas(r)
	render.canvas_save(cv)
	render.canvas_clip(cv, &p.clip_circle)
	render.canvas_translate(cv, {70, 110})
	render.canvas_rotate(cv, 0.5)
	render.canvas_translate(cv, {-70, -110})
	fill(cv, &p.stripes, {0.95, 0.8, 0.3, 1})
	render.canvas_restore(cv)

	// square, then circle: the intersection
	render.canvas_save(cv)
	render.canvas_clip(cv, &p.nested_rect)
	render.canvas_clip(cv, &p.nested_circle)
	fill(cv, &p.stripes, {0.4, 0.85, 0.95, 1})
	render.canvas_restore(cv)
	label_at(r, "circle", {45, 180})
	label_at(r, "rect + circle", {150, 180})
}

// Linear and two-circle radial fills and a gradient stroke.
@(private = "file")
draw_gradients :: proc(r: ^render.Renderer, w: ^yg.Widget, data: rawptr) {
	p := &(^Canvas_Page)(data).paths
	cv := render.renderer_canvas(r)
	linear := render.Linear_Gradient {
		p0 = {10, 10},
		p1 = {120, 140},
	}
	stops := &linear.stops
	render.gradient_stops_add(stops, 0, {0.95, 0.3, 0.3, 1})
	render.gradient_stops_add(stops, 0.5, {0.95, 0.9, 0.3, 1})
	render.gradient_stops_add(stops, 1, {0.3, 0.6, 0.95, 1})
	render.canvas_set_fill_style(cv, linear)
	render.canvas_fill(cv, &p.grad_rect)

	// highlight off center
	radial := render.Radial_Gradient {
		c0 = {175, 55},
		r0 = 4,
		c1 = {195, 75},
		r1 = 60,
	}
	render.gradient_stops_add(&radial.stops, 0, {1, 1, 1, 1})
	render.gradient_stops_add(&radial.stops, 0.4, {0.5, 0.8, 0.95, 1})
	render.gradient_stops_add(&radial.stops, 1, {0.1, 0.2, 0.5, 1})
	render.canvas_set_fill_style(cv, radial)
	render.canvas_fill(cv, &p.grad_circle)

	line := render.Linear_Gradient {
		p0 = {10, 0},
		p1 = {250, 0},
	}
	render.gradient_stops_add(&line.stops, 0, {0.55, 0.95, 0.45, 1})
	render.gradient_stops_add(&line.stops, 1, {0.85, 0.4, 0.95, 1})
	render.canvas_set_stroke_style(cv, line)
	render.canvas_set_line_width(cv, 8)
	render.canvas_set_line_cap(cv, .Round)
	render.canvas_stroke(cv, &p.wave)
}

// `Renderer` primitives between canvas fills.
@(private = "file")
draw_interop :: proc(r: ^render.Renderer, w: ^yg.Widget, data: rawptr) {
	p := &(^Canvas_Page)(data).paths
	cv := render.renderer_canvas(r)
	render.renderer_fill_round_rect(
		r,
		rect_at(r, {10, 20}, 150, 90),
		12,
		{0.2, 0.35, 0.55, 1},
	)
	render.canvas_save(cv)
	render.canvas_translate(cv, {150, 95})
	render.canvas_scale(cv, {60, 60})
	fill(cv, &p.circle, {0.95, 0.55, 0.25, 0.85})
	render.canvas_restore(cv)
	render.renderer_draw_text(
		r,
		"Renderer text over Canvas",
		to_window(r, {20, 85}),
		render.WHITE,
		render.renderer_font(r, 14),
	)
	render.canvas_save(cv)
	render.canvas_translate(cv, {60, 160})
	render.canvas_scale(cv, {200, 50})
	fill(cv, &p.unit_rect, {0.55, 0.95, 0.55, 0.5})
	render.canvas_restore(cv)
	render.renderer_fill_round_rect(
		r,
		rect_at(r, {30, 175}, 120, 24),
		6,
		{0.85, 0.4, 0.85, 0.9},
	)
}

// Blurred, hard and stroke shadows.
@(private = "file")
draw_shadows :: proc(r: ^render.Renderer, w: ^yg.Widget, data: rawptr) {
	page := (^Canvas_Page)(data)
	p := &page.paths
	blur := yg.handle_get(page.model).shadow_blur
	cv := render.renderer_canvas(r)
	render.canvas_save(cv)
	render.canvas_set_shadow(cv, {{4, 6}, 14, {0, 0, 0, 0.75}})
	fill(cv, &p.shadow_card, {0.35, 0.6, 0.9, 1})
	render.canvas_set_shadow(
		cv,
		{{8, 8}, f32(blur), {0.95, 0.45, 0.25, 0.9}},
	)
	fill(cv, &p.shadow_badge, {0.95, 0.85, 0.35, 1})
	render.canvas_set_shadow(cv, {{0, 4}, 8, {0.3, 0.95, 0.55, 0.8}})
	render.canvas_set_line_width(cv, 6)
	render.canvas_set_line_cap(cv, .Round)
	stroke(cv, &p.shadow_line, {0.85, 1, 0.9, 1})
	render.canvas_restore(cv)
	label_at(r, "blur 14", {48, 108})
	label_at(r, fmt.tprintf("blur %d", blur), {178, 108})
	label_at(r, "stroke", {110, 205})
}

// False without a texture of the sample image.
@(private = "file")
sync_texture :: proc(r: ^render.Renderer, p: ^Canvas_Page) -> bool {
	if p.texture.id == 0 {
		texture, ok := render.renderer_create_texture(r, p.image)
		if ok {
			p.texture = texture
		}
	}
	return p.texture.id != 0
}

// The sample 1:1, tinted, a source quadrant and 2x, and on the canvas
// transformed, clipped and shadowed.
@(private = "file")
draw_images :: proc(r: ^render.Renderer, w: ^yg.Widget, data: rawptr) {
	p := (^Canvas_Page)(data)
	if !sync_texture(r, p) {
		label_at(r, "sample texture unavailable", {8, 0})
		return
	}
	t := p.texture
	w1, h1 := f32(t.width), f32(t.height)
	label_at(r, "1:1", {8, 0})
	render.renderer_draw_image(r, t, rect_at(r, {8, 16}, w1, h1))
	label_at(r, "tint 50%", {88, 0})
	render.renderer_draw_image(
		r,
		t,
		rect_at(r, {88, 16}, w1, h1),
		{1, 1, 1, 0.5},
	)
	label_at(r, "src quadrant", {168, 0})
	render.renderer_draw_image_region(
		r,
		t,
		rect_at(r, {168, 16}, w1, h1),
		{0, 0, w1 / 2, h1 / 2},
	)
	label_at(r, "2x", {8, 88})
	render.renderer_draw_image(r, t, rect_at(r, {8, 104}, w1 * 2, h1 * 2))

	cv := render.renderer_canvas(r)
	render.canvas_save(cv)
	render.canvas_translate(cv, {176, 130})
	render.canvas_rotate(cv, 0.45)
	render.canvas_scale(cv, {0.6, 0.6})
	render.canvas_draw_image(cv, t, {-w1 / 2, -h1 / 2, w1, h1})
	render.canvas_restore(cv)

	render.canvas_save(cv)
	render.canvas_clip(cv, &p.paths.image_clip)
	render.canvas_draw_image(cv, t, {204, 96, w1, h1})
	render.canvas_restore(cv)

	render.canvas_save(cv)
	render.canvas_set_shadow(cv, {{4, 5}, 8, {0, 0, 0, 0.8}})
	render.canvas_draw_image(
		cv,
		t,
		{150, 170, 40, 40},
		{0.55, 0.85, 1, 0.9},
	)
	render.canvas_restore(cv)
	label_at(r, "Canvas", {150, 84})
	label_at(r, "shadow+tint", {196, 176})
}

// Creates the render target or keeps it in step with the display scale,
// drawing into it when it is new or was reallocated. False without one.
@(private = "file")
sync_offscreen :: proc(r: ^render.Renderer, p: ^Canvas_Page) -> bool {
	rt := &p.offscreen
	dirty := false
	if !render.render_target_is_valid(rt^) {
		target, ok := render.renderer_create_render_target(
			r,
			OFFSCREEN_SIZE,
			OFFSCREEN_SIZE,
			true,
		)
		if !ok {
			return false
		}
		rt^ = target
		dirty = true
	} else {
		width, height := rt.texture.width, rt.texture.height
		render.renderer_resize_render_target(
			r,
			rt,
			OFFSCREEN_SIZE,
			OFFSCREEN_SIZE,
		)
		dirty = width != rt.texture.width || height != rt.texture.height
	}
	if !render.render_target_is_valid(rt^) {
		return false
	}
	if dirty {
		draw_into_target(r, p)
	}
	return true
}

// A gradient star, its outline and a label.
@(private = "file")
draw_into_target :: proc(r: ^render.Renderer, p: ^Canvas_Page) {
	render.renderer_begin_target(r, &p.offscreen)
	defer render.renderer_end_target(r)
	cv := render.renderer_canvas(r)
	render.canvas_save(cv)
	render.canvas_translate(cv, {40, 42})
	render.canvas_scale(cv, {0.62, 0.62})
	gradient := render.Linear_Gradient {
		p0 = {-55, -55},
		p1 = {55, 55},
	}
	stops := &gradient.stops
	render.gradient_stops_add(stops, 0, {1, 0.85, 0.3, 1})
	render.gradient_stops_add(stops, 0.5, {0.95, 0.4, 0.45, 1})
	render.gradient_stops_add(stops, 1, {0.45, 0.35, 0.95, 1})
	render.canvas_set_fill_style(cv, gradient)
	render.canvas_fill(cv, &p.paths.star)
	render.canvas_set_line_width(cv, 4)
	render.canvas_set_line_join(cv, .Round)
	stroke(cv, &p.paths.star, {1, 1, 1, 0.9})
	render.canvas_restore(cv)
	render.renderer_draw_text(
		r,
		"RT",
		{31, 34},
		{0.1, 0.1, 0.2, 1},
		render.renderer_font(r, 14),
	)
}

// Once per new [P] request.
@(private = "file")
save_if_requested :: proc(r: ^render.Renderer, p: ^Canvas_Page) {
	m := yg.handle_get(p.model)
	if m.save_serial == p.saved {
		return
	}
	p.saved = m.save_serial
	path := string(m.save_path[:m.save_len])
	image, ok := render.renderer_target_to_image(
		r,
		&p.offscreen,
		p.demo.allocator,
	)
	defer render.image_destroy(&image)
	saved := ok && render.image_save_png(image, path)
	sdl.Log(
		"guidemo: offscreen image %s %.*s",
		cstring("saved to") if saved else "not saved to",
		i32(len(path)),
		raw_data(path),
	)
}

// A cached offscreen drawing shown with `canvas_draw_image`.
@(private = "file")
draw_offscreen :: proc(r: ^render.Renderer, w: ^yg.Widget, data: rawptr) {
	p := (^Canvas_Page)(data)
	if !sync_offscreen(r, p) {
		label_at(r, "render target unavailable", {8, 0})
		return
	}
	t := p.offscreen.texture
	cv := render.renderer_canvas(r)
	S :: OFFSCREEN_SIZE
	label_at(r, "1:1", {8, 0})
	render.canvas_draw_image(cv, t, {8, 16, S, S})

	label_at(r, "rotate", {150, 0})
	render.canvas_save(cv)
	render.canvas_translate(cv, {186, 70})
	render.canvas_rotate(cv, yg.handle_get(p.model).rotation)
	render.canvas_draw_image(cv, t, {-40, -40, S, S})
	render.canvas_restore(cv)

	label_at(r, "small", {8, 108})
	render.canvas_draw_image(cv, t, {8, 124, 32, 32})
	render.canvas_draw_image(cv, t, {48, 124, 32, 32}, {1, 1, 1, 0.5})

	label_at(r, "shadow 1.2x", {130, 130})
	render.canvas_save(cv)
	render.canvas_set_shadow(cv, {{5, 6}, 10, {0, 0, 0, 0.8}})
	render.canvas_draw_image_region(
		cv,
		t,
		{150, 140, 96, 96},
		{0, 0, f32(t.width), f32(t.height)},
	)
	render.canvas_restore(cv)
	save_if_requested(r, p)
}

// Pattern fills and strokes: repeat modes, transforms, tint and a target.
@(private = "file")
draw_patterns :: proc(r: ^render.Renderer, w: ^yg.Widget, data: rawptr) {
	page := (^Canvas_Page)(data)
	if !sync_texture(r, page) {
		label_at(r, "sample texture unavailable", {8, 0})
		return
	}
	p := &page.paths
	cv := render.renderer_canvas(r)
	placed :: proc(pos: render.Point, scale: f32) -> render.Transform2d {
		return render.transform_mul(
			render.transform_translation(pos),
			render.transform_scaling({scale, scale}),
		)
	}
	pattern :: proc(
		t: ^render.Texture,
		transform: render.Transform2d,
		repeat := render.Pattern_Repeat.Repeat,
		tint := render.Color{},
	) -> render.Pattern {
		return {t, repeat, transform, tint}
	}
	tex := &page.texture

	label_at(r, "repeat", {8, 0})
	render.canvas_save(cv)
	render.canvas_set_shadow(cv, {{3, 4}, 8, {0, 0, 0, 0.7}})
	render.canvas_set_fill_style(cv, pattern(tex, placed({8, 16}, 0.4)))
	render.canvas_fill(cv, &p.tile_rect)
	render.canvas_restore(cv)

	label_at(r, "repeatX", {142, 0})
	render.canvas_set_fill_style(
		cv,
		pattern(tex, placed({142, 16}, 0.5), .Repeat_X),
	)
	render.canvas_fill(cv, &p.strip_x)

	label_at(r, "noRepeat", {142, 56})
	render.canvas_set_fill_style(
		cv,
		pattern(tex, placed({142, 72}, 0.5), .No_Repeat),
	)
	render.canvas_fill(cv, &p.once_rect)
	render.canvas_set_line_width(cv, 1)
	stroke(cv, &p.once_rect, {0.45, 0.5, 0.58, 0.6})

	label_at(r, "rot+tint", {8, 98})
	rotated := render.transform_mul(
		render.transform_mul(
			render.transform_translation({46, 152}),
			render.transform_rotation(yg.handle_get(page.model).rotation),
		),
		render.transform_scaling({0.45, 0.45}),
	)
	render.canvas_set_fill_style(
		cv,
		pattern(tex, rotated, tint = {0.6, 0.85, 1, 1}),
	)
	render.canvas_fill(cv, &p.rot_circle)

	label_at(r, "stroke", {8, 194})
	render.canvas_save(cv)
	render.canvas_set_stroke_style(
		cv,
		pattern(tex, render.transform_scaling({0.35, 0.35})),
	)
	render.canvas_set_line_width(cv, 10)
	render.canvas_set_line_cap(cv, .Round)
	render.canvas_stroke(cv, &p.stroke_wave)
	render.canvas_restore(cv)

	if !sync_offscreen(r, page) {
		return
	}
	target := &page.offscreen.texture
	label_at(r, "RT pattern", {168, 118})
	tile := render.transform_mul(
		render.transform_translation({168, 134}),
		render.transform_scaling(
			{32 / f32(target.width), 32 / f32(target.height)},
		),
	)
	render.canvas_set_fill_style(cv, pattern(target, tile))
	render.canvas_fill(cv, &p.rt_rect)
}

// Alignment and baseline guides, rotation, gradient fill, outline, shadow
// and `max_width`.
@(private = "file")
draw_text :: proc(r: ^render.Renderer, w: ^yg.Widget, data: rawptr) {
	page := (^Canvas_Page)(data)
	p := &page.paths
	cv := render.renderer_canvas(r)
	text :: render.canvas_fill_text

	render.canvas_save(cv)
	render.canvas_set_font(cv, {size = 13})
	render.canvas_set_line_width(cv, 1)
	guide := render.Color{0.95, 0.45, 0.45, 0.7}
	stroke(cv, &p.guide_v, guide)
	stroke(cv, &p.guide_h, guide)
	render.canvas_set_fill_style(cv, render.Color{0.9, 0.92, 0.98, 1})
	aligns := [3]render.Text_Align{.Left, .Center, .Right}
	for name, i in ([3]string{"left", "center", "right"}) {
		render.canvas_set_text_align(cv, aligns[i])
		render.canvas_set_text_baseline(cv, .Alphabetic)
		text(cv, name, {133, f32(18 + i * 16)})
	}
	render.canvas_set_text_align(cv, .Left)
	bases := [3]render.Text_Baseline{.Top, .Middle, .Alphabetic}
	for name, i in ([3]string{"top", "mid", "alpha"}) {
		render.canvas_set_text_baseline(cv, bases[i])
		text(cv, name, {f32(8 + i * 40), 80})
	}
	render.canvas_set_text_baseline(cv, .Alphabetic)
	render.canvas_set_direction(cv, .Rtl)
	render.canvas_set_text_align(cv, .Start)
	text(cv, "rtl start", {258, 100})
	render.canvas_restore(cv)

	render.canvas_save(cv)
	render.canvas_set_font(cv, {size = 22})
	render.canvas_set_text_baseline(cv, .Middle)
	render.canvas_set_text_align(cv, .Center)
	render.canvas_save(cv)
	render.canvas_translate(cv, {60, 160})
	render.canvas_rotate(cv, yg.handle_get(page.model).rotation)
	render.canvas_set_fill_style(cv, render.Color{0.95, 0.8, 0.3, 1})
	text(cv, "Rotate", {0, 0})
	render.canvas_restore(cv)

	gradient := render.Linear_Gradient {
		p0 = {130, 0},
		p1 = {250, 0},
	}
	stops := &gradient.stops
	render.gradient_stops_add(stops, 0, {0.95, 0.35, 0.35, 1})
	render.gradient_stops_add(stops, 0.5, {0.95, 0.9, 0.3, 1})
	render.gradient_stops_add(stops, 1, {0.35, 0.65, 0.95, 1})
	render.canvas_set_fill_style(cv, gradient)
	render.canvas_set_font(cv, {size = 26})
	text(cv, "Gradient", {190, 130})

	// outline only, then filled with a drop shadow
	render.canvas_save(cv)
	render.canvas_set_line_width(cv, 1.5)
	render.canvas_set_stroke_style(cv, render.Color{0.55, 0.9, 1, 1})
	render.canvas_stroke_text(cv, "Stroke", {60, 205})
	render.canvas_set_shadow(cv, {{3, 4}, 5, {0, 0, 0, 0.85}})
	render.canvas_set_fill_style(cv, render.Color{0.95, 0.55, 0.35, 1})
	text(cv, "Shadow", {190, 170})
	render.canvas_restore(cv)

	// squeezed horizontally
	render.canvas_set_font(cv, {size = 16})
	render.canvas_set_fill_style(cv, render.Color{0.6, 0.95, 0.6, 1})
	render.canvas_fill_text_max_width(
		cv,
		"maxWidth 60 squeezed",
		{190, 210},
		60,
	)
	render.canvas_restore(cv)
}
