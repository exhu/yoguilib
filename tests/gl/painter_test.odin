// The painter and the pipeline: ports of the D painter tests, and reading
// pixels of small painted trees.
package gl_tests

import "core:mem"
import "core:os"
import "core:testing"

import yg "../../yoguilib"
import "../../yoguilib/render"

@(private = "file")
BLACK :: render.Color{0, 0, 0, 1}
@(private = "file")
RED :: render.Color{1, 0, 0, 1}
@(private = "file")
GREEN :: render.Color{0, 1, 0, 1}
@(private = "file")
BLUE :: render.Color{0, 0, 1, 1}

// A `Ui` with a test window and a black root filling it. False if there is no
// GL context. Release with `fixture_destroy`.
@(private = "file")
Fixture :: struct {
	ui:   yg.Ui,
	root: ^yg.Widget,
}

@(private = "file")
fixture_init :: proc(
	f: ^Fixture,
	t: ^testing.T,
	title: string,
	loc := #caller_location,
) -> bool {
	yg.ui_init_headless(&f.ui)
	if !gl_test_window_init(t, &f.ui.window, title, loc) {
		yg.ui_destroy(&f.ui)
		return false
	}
	f.root = yg.widget_make(
		&f.ui,
		nil,
		{background = yg.Background{color = BLACK}},
	)
	yg.ui_set_root(&f.ui, f.root)
	return true
}

@(private = "file")
fixture_destroy :: proc(f: ^Fixture) {
	yg.window_destroy(&f.ui.window)
	yg.ui_destroy(&f.ui)
}

@(private = "file")
paint :: proc(
	t: ^testing.T,
	f: ^Fixture,
	loc := #caller_location,
) {
	yg.widget_update(f.root, .All)
	testing.expect(t, yg.pipeline_render_frame(&f.ui), loc = loc)
}

@(private = "file")
expect_rgb :: proc(
	t: ^testing.T,
	x, y: int,
	want: [3]int,
	tol := 8,
	loc := #caller_location,
) {
	p := read_at(x, y)
	testing.expectf(
		t,
		near_pixel(p, want.r, want.g, want.b, tol),
		"(%v, %v) is %v, not %v",
		x,
		y,
		p,
		want,
		loc = loc,
	)
}

// The border is drawn over the full outer rect of a padded widget, custom
// drawing stays clipped to the content rect.
@(test)
test_painter_border_and_content_clip :: proc(t: ^testing.T) {
	f: Fixture
	if !fixture_init(&f, t, "border clip") {
		return
	}
	defer fixture_destroy(&f)
	w := yg.widget_make(
		&f.ui,
		f.root,
		{
			rect = {10, 20, 100, 80},
			size = yg.Size {
				width = {100, .Fixed},
				height = {80, .Fixed},
				padding = yg.insets_all(5),
			},
			background = yg.Background{color = BLUE},
			border = yg.Border{color = RED, width = 2},
		},
	)
	yg.widget_add_custom_draw(
		w,
		{
			procedure = proc(
				r: ^render.Renderer,
				w: ^yg.Widget,
				data: rawptr,
			) {
				render.renderer_fill_rect(r, {0, 0, 320, 240}, GREEN)
			},
		},
	)
	paint(t, &f)
	expect_rgb(t, 60, 20, {255, 0, 0})
	expect_rgb(t, 60, 99, {255, 0, 0})
	expect_rgb(t, 10, 60, {255, 0, 0})
	expect_rgb(t, 109, 60, {255, 0, 0})
	expect_rgb(t, 13, 60, {0, 0, 255})
	expect_rgb(t, 60, 60, {0, 255, 0})
	expect_rgb(t, 5, 60, {0, 0, 0})
}

// The canvas is translated to the content origin and restored afterwards.
@(test)
test_painter_custom_draw_transform :: proc(t: ^testing.T) {
	f: Fixture
	if !fixture_init(&f, t, "custom draw") {
		return
	}
	defer fixture_destroy(&f)
	Seen :: struct {
		calls:  int,
		origin: render.Point,
	}
	seen: Seen
	w := yg.widget_make(
		&f.ui,
		f.root,
		{
			rect = {30, 40, 100, 60},
			size = yg.Size {
				width = {100, .Fixed},
				height = {60, .Fixed},
				padding = yg.insets_vh(4, 6),
			},
		},
	)
	yg.widget_add_custom_draw(
		w,
		{
			proc(r: ^render.Renderer, w: ^yg.Widget, data: rawptr) {
				s := (^Seen)(data)
				s.calls += 1
				xf := render.renderer_canvas(r).state.transform
				s.origin = {xf.e, xf.f}
			},
			&seen,
		},
	)
	paint(t, &f)
	testing.expect_value(t, seen.calls, 1)
	testing.expect_value(t, seen.origin, render.Point{36, 44})
	w.content_offset = {1, 2}
	paint(t, &f)
	testing.expect_value(t, seen.origin, render.Point{37, 46})
	testing.expect_value(
		t,
		render.renderer_canvas(f.ui.window.renderer).state.transform,
		render.TRANSFORM_IDENTITY,
	)
	w.custom_draw.procedure = nil
	paint(t, &f)
	testing.expect_value(t, seen.calls, 2)
}

// The open side of a rounded widget has no border line and square corners,
// and nothing is drawn past it; the other sides keep their line.
@(test)
test_painter_open_side :: proc(t: ^testing.T) {
	f: Fixture
	if !fixture_init(&f, t, "open side") {
		return
	}
	defer fixture_destroy(&f)
	w := yg.widget_make(
		&f.ui,
		f.root,
		{
			rect = {10, 20, 100, 80},
			background = yg.Background {
				color = BLUE,
				style = .Round,
				corner_radius = 8,
			},
			border = yg.Border {
				color = RED,
				style = .Round,
				corner_radius = 8,
				width = 2,
			},
		},
	)
	// in the order of `Open_Side` from `.Top`
	lines := [4][2]int{{60, 20}, {109, 60}, {60, 99}, {10, 60}}
	outside := [4][2]int{{60, 19}, {110, 60}, {60, 100}, {9, 60}}
	square := [4][2]int{{10, 20}, {109, 20}, {109, 99}, {10, 99}}
	rounded := [4][2]int{{109, 99}, {10, 99}, {10, 20}, {109, 20}}
	sides := [4]yg.Open_Side{.Top, .Right, .Bottom, .Left}
	for side, s in sides {
		w.background.open_side = side
		w.border.open_side = side
		paint(t, &f)
		for i in 0 ..< 4 {
			open := i == s
			red := 0 if open else 255
			// the line is anti-aliased, the open edge is not
			tol := 8 if open else 60
			expect_rgb(
				t,
				lines[i].x,
				lines[i].y,
				{red, 0, 255 - red},
				tol,
			)
			expect_rgb(t, outside[i].x, outside[i].y, {0, 0, 0})
		}
		// the side line runs straight into the open side
		expect_rgb(t, square[s].x, square[s].y, {255, 0, 0}, 60)
		expect_rgb(t, rounded[s].x, rounded[s].y, {0, 0, 0})
	}
}

// At a fractional scale the open edge is rounded, not snapped outward.
@(test)
test_painter_open_clip_rounding :: proc(t: ^testing.T) {
	clip := yg.painter_open_clip({0, 10, 50, 21}, .Bottom, 1.25)
	end := (clip.y + clip.height) * 1.25
	testing.expect(t, end > 38 && end <= 39)
	low := yg.painter_open_clip({0, 10, 50, 23}, .Bottom, 1.25)
	low_end := (low.y + low.height) * 1.25
	testing.expect(t, low_end > 40 && low_end <= 41)
}

// An icon replaces the caption, in its color, centered in the content rect.
@(test)
test_painter_icon :: proc(t: ^testing.T) {
	f: Fixture
	if !fixture_init(&f, t, "icon") {
		return
	}
	defer fixture_destroy(&f)
	w := yg.widget_make(
		&f.ui,
		f.root,
		{
			rect = {10, 20, 100, 40},
			text = yg.Text_Label{color = GREEN},
		},
	)
	yg.widget_add_icon(
		w,
		{fill = "M2 2H10V22H2Z", stroke = "M18 2V22"},
		{24, 4},
	)
	paint(t, &f)
	// the 24x24 box starts at (48, 28)
	expect_rgb(t, 54, 40, {0, 255, 0})
	expect_rgb(t, 66, 40, {0, 255, 0})
	expect_rgb(t, 62, 40, {0, 0, 0})
	expect_rgb(t, 40, 40, {0, 0, 0})
}

// Text is painted in its color, whatever the font size; invalid sizes fall
// back to the default font, which is not changed.
@(test)
test_painter_text :: proc(t: ^testing.T) {
	f: Fixture
	if !fixture_init(&f, t, "text") {
		return
	}
	defer fixture_destroy(&f)
	w := yg.widget_make(
		&f.ui,
		f.root,
		{
			rect = {10, 20, 200, 60},
			text = yg.Text_Label{caption = "HHHH", color = GREEN},
		},
	)
	r := f.ui.window.renderer
	size := render.renderer_default_font(r).size
	inf := f32(1e38) * 10
	for font_size in ([]f32{0, 24, -5, inf, inf - inf}) {
		w.text.font_size = font_size
		paint(t, &f)
		box := frame_bounds(1)
		testing.expect(t, !pixel_box_empty(box))
		testing.expect(t, box.x0 >= 10 && box.y0 >= 20)
		testing.expect(t, box.x1 < 210 && box.y1 < 80)
		testing.expect_value(
			t,
			render.renderer_default_font(r).size,
			size,
		)
	}
	// an access key is underlined below the text
	w.text.font_size = 0
	paint(t, &f)
	plain := frame_bounds(1)
	yg.widget_add_access_key(w, {key = 'h', shown = true})
	paint(t, &f)
	testing.expect(t, frame_bounds(1).y1 > plain.y1)
	// nothing to draw into
	w.rect = {}
	paint(t, &f)
	testing.expect(t, pixel_box_empty(frame_bounds(1)))
}

// Clipping of children, hidden widgets and a shadow.
@(test)
test_painter_clip_children_and_shadow :: proc(t: ^testing.T) {
	f: Fixture
	if !fixture_init(&f, t, "clip children") {
		return
	}
	defer fixture_destroy(&f)
	parent := yg.widget_make(&f.ui, f.root, {rect = {10, 10, 50, 50}})
	parent.clip_children = true
	child := yg.widget_make(
		&f.ui,
		parent,
		{
			rect = {0, 0, 100, 20},
			background = yg.Background{color = GREEN},
		},
	)
	paint(t, &f)
	expect_rgb(t, 30, 15, {0, 255, 0})
	expect_rgb(t, 70, 15, {0, 0, 0})
	child.hidden = true
	paint(t, &f)
	expect_rgb(t, 30, 15, {0, 0, 0})

	yg.widget_make(
		&f.ui,
		f.root,
		{
			rect = {100, 100, 40, 40},
			background = yg.Background {
				color = BLUE,
				shadow = {{20, 0}, 0, RED},
				corner_radius = 0,
			},
		},
	)
	paint(t, &f)
	expect_rgb(t, 120, 120, {0, 0, 255})
	expect_rgb(t, 150, 120, {255, 0, 0})
}

// Roles follow the theme, which repaints without a layout; the relief look
// shades a raised face.
@(test)
test_painter_theme_and_relief :: proc(t: ^testing.T) {
	f: Fixture
	if !fixture_init(&f, t, "theme") {
		return
	}
	defer fixture_destroy(&f)
	w := yg.widget_make(
		&f.ui,
		f.root,
		{
			rect = {10, 10, 100, 100},
			background = yg.Background {
				color = yg.Color_Role.Accent,
				style = .Rect,
			},
		},
	)
	rgb :: proc(c: render.Color) -> [3]int {
		return {
			int(c.r * 255 + 0.5),
			int(c.g * 255 + 0.5),
			int(c.b * 255 + 0.5),
		}
	}
	paint(t, &f)
	testing.expect(t, !yg.pipeline_render_frame(&f.ui))
	for kind in ([]yg.Theme_Kind{.Dark, .Light, .Light_Contrast}) {
		yg.theme_set_kind(&f.ui.theme, kind)
		testing.expect(t, yg.pipeline_render_frame(&f.ui))
		p := yg.theme_palette(kind)
		expect_rgb(t, 50, 50, rgb(p[.Accent]), 2)
		expect_rgb(t, 200, 200, {0, 0, 0}, 2)
	}
	w.background.relief = yg.RELIEF_RAISED
	paint(t, &f)
	top, bottom := read_at(50, 20), read_at(50, 100)
	testing.expect(t, int(top.b) > int(bottom.b) + 10)
	yg.theme_set_look(&f.ui.theme, .Flat)
	testing.expect(t, yg.pipeline_render_frame(&f.ui))
	testing.expect_value(t, read_at(50, 20), read_at(50, 100))
}

@(test)
test_pipeline_second_frame_allocates_nothing :: proc(t: ^testing.T) {
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	context.allocator = mem.tracking_allocator(&track)

	f: Fixture
	if !fixture_init(&f, t, "allocations") {
		return
	}
	defer fixture_destroy(&f)
	column := yg.widget_make(
		&f.ui,
		f.root,
		{
			anchor = yg.Anchor{left = 0, top = 0, right = 0, bottom = 0},
			flex = yg.Flex_Container{direction = .Column, gap = 4},
		},
	)
	column.clip_children = true
	label := yg.widget_make(
		&f.ui,
		column,
		{
			size = yg.Size{},
			text = yg.Text_Label {
				caption = "some words which wrap over lines",
				multiline = true,
				alignment = .Center,
			},
		},
	)
	box := yg.widget_make(
		&f.ui,
		column,
		{
			size = yg.size_fixed(80, 30),
			background = yg.Background {
				color = yg.Color_Role.Control_Bg,
				style = .Round,
				relief = 1,
				shadow = {{2, 2}, 4, yg.Color_Role.Shadow},
			},
			border = yg.Border{style = .Round_Dashed},
			text = yg.Text_Label{caption = "a caption too long to fit"},
		},
	)
	yg.widget_add_icon(
		yg.widget_make(&f.ui, f.root, {rect = {200, 10, 20, 20}}),
		{fill = "M4 4H20V20Z"},
	)
	// warm-up
	for _ in 0 ..< 3 {
		paint(t, &f)
		free_all(context.temp_allocator)
	}
	before := track.total_allocation_count
	for _ in 0 ..< 3 {
		yg.widget_update(label, .Visuals)
		yg.widget_update(box, .Layout)
		testing.expect(t, yg.pipeline_render_frame(&f.ui))
		free_all(context.temp_allocator)
	}
	testing.expect_value(t, track.total_allocation_count, before)
}

@(test)
test_pipeline_screenshot :: proc(t: ^testing.T) {
	f: Fixture
	if !fixture_init(&f, t, "screenshot") {
		return
	}
	defer fixture_destroy(&f)
	path :: "build/test/screenshot.png"
	os.remove(path)
	yg.ui_request_screenshot(&f.ui, "replaced")
	yg.ui_request_screenshot(&f.ui, path)
	testing.expect(t, yg.pipeline_update_and_render(&f.ui))
	testing.expect(t, os.exists(path))
	testing.expect_value(t, f.ui.screenshot_path, "")
	// no frame, no swap
	testing.expect(t, !yg.pipeline_update_and_render(&f.ui))
}

// A left button press on a widget with a `mouse_down` event sends it.
@(test)
test_pipeline_mouse_down :: proc(t: ^testing.T) {
	f: Fixture
	if !fixture_init(&f, t, "mouse down") {
		return
	}
	defer fixture_destroy(&f)
	Seen :: struct {
		using controller: yg.Controller,
		id:               yg.Event_Id,
		count:            int,
		widget:           yg.Widget_Handle,
	}
	procs := yg.Controller_Procs {
		handle_event = proc(c: ^yg.Controller, ev: yg.App_Event) -> bool {
			s := (^Seen)(c.data)
			data, ok := ev.data.(yg.View_Data)
			if !ok || data.id != s.id {
				return false
			}
			s.count += 1
			s.widget = data.widget
			return true
		},
	}
	seen: Seen
	seen.procs = &procs
	seen.data = &seen
	seen.id = yg.event_register(&f.ui.events, "test.press")
	yg.ui_push_controller(&f.ui, &seen)
	button := yg.widget_make(
		&f.ui,
		f.root,
		{rect = {10, 10, 50, 20}, mouse = {mouse_down = seen.id}},
	)
	paint(t, &f)
	press :: proc(ui: ^yg.Ui, x, y: f32, button: u8 = 1) {
		yg.ui_send_event(
			ui,
			{
				data = yg.Mouse_Button_Data {
					x = x,
					y = y,
					button = button,
					down = true,
				},
			},
		)
		yg.ui_run_queued_events(ui)
	}
	press(&f.ui, 20, 20)
	testing.expect_value(t, seen.count, 1)
	testing.expect(t, seen.widget == button.handle)
	press(&f.ui, 100, 100)
	// every button sends `mouse_down`
	press(&f.ui, 20, 20, 3)
	testing.expect_value(t, seen.count, 2)
	// disabled with its parent
	yg.widget_update_input_enabled(f.root, false)
	press(&f.ui, 20, 20)
	testing.expect_value(t, seen.count, 2)
	yg.widget_update_input_enabled(f.root, true)
	// a widget in front takes the press
	cover := yg.widget_make(&f.ui, f.root, {rect = {0, 0, 100, 100}})
	cover.handle_input = true
	paint(t, &f)
	press(&f.ui, 20, 20)
	testing.expect_value(t, seen.count, 2)
}
