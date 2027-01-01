package tests

import "core:testing"

import yg "../yoguilib"
import "../yoguilib/render"

@(private = "file")
AREA :: render.Rect{10, 20, 200, 100}

@(private = "file")
expect_rect :: proc(
	t: ^testing.T,
	got, want: render.Rect,
	loc := #caller_location,
) {
	ok :=
		abs(got.x - want.x) < 1e-3 &&
		abs(got.y - want.y) < 1e-3 &&
		abs(got.width - want.width) < 1e-3 &&
		abs(got.height - want.height) < 1e-3
	testing.expectf(t, ok, "%v, not %v", got, want, loc = loc)
}

@(test)
test_video_rect_fits :: proc(t: ^testing.T) {
	fit :: proc(w, h: f32, f: yg.Video_Fit) -> render.Rect {
		return yg.video_rect_from_area(AREA, {w, h}, {fit = f})
	}
	// 4:3 into 2:1: pillarbox
	expect_rect(
		t,
		fit(400, 300, .Contain),
		{10 + (200 - 400.0 / 3) / 2, 20, 400.0 / 3, 100},
	)
	// 4:1 into 2:1: letterbox
	expect_rect(t, fit(400, 100, .Contain), {10, 45, 200, 50})
	expect_rect(t, fit(20, 10, .Contain), AREA)
	expect_rect(t, fit(400, 300, .Cover), {10, -5, 200, 150})
	expect_rect(t, fit(400, 100, .Cover), {-90, 20, 400, 100})
	expect_rect(t, fit(400, 300, .Stretch), AREA)
	expect_rect(t, fit(0, 300, .Contain), AREA)
	expect_rect(t, fit(400, 0, .Cover), AREA)
}

@(test)
test_video_rect_zoom :: proc(t: ^testing.T) {
	zoomed :: proc(zoom, cx, cy: f32) -> render.Rect {
		return yg.video_rect_from_area(
			AREA,
			{100, 40},
			{.Zoom, zoom, render.Point{cx, cy}},
		)
	}
	expect_rect(t, zoomed(1, 0, 1), {60, 50, 100, 40})
	expect_rect(t, zoomed(4, 0.5, 0.5), {-90, -10, 400, 160})
	expect_rect(t, zoomed(4, 0, 0), {10, 20, 400, 160})
	expect_rect(t, zoomed(4, 1, 1), {-190, -40, 400, 160})
	// only the width overflows
	expect_rect(t, zoomed(2.5, 1, 1), {-40, 20, 250, 100})
	// the zero values: 1:1, centered
	expect_rect(
		t,
		yg.video_rect_from_area(AREA, {100, 40}, {fit = .Zoom}),
		{60, 50, 100, 40},
	)
}

@(test)
test_video_orientation_size :: proc(t: ^testing.T) {
	size :: yg.video_orientation_display_size
	o: yg.Video_Orientation
	testing.expect_value(t, size(o, 720, 576), render.Point{720, 576})
	o.pixel_aspect = 2
	testing.expect_value(t, size(o, 100, 50), render.Point{200, 50})
	// a quarter turn swaps the sides, pixel shape included
	o.quarter_turns = 1
	testing.expect_value(t, size(o, 100, 50), render.Point{50, 200})
	o.quarter_turns = 2
	testing.expect_value(t, size(o, 100, 50), render.Point{200, 50})
}

@(test)
test_video_transform :: proc(t: ^testing.T) {
	upright: yg.Video_Orientation
	tr: yg.Video_Transform
	source :: yg.video_transform_source_rect
	size :: yg.video_transform_display_size
	expect_rect(t, source(tr, upright, 80, 40), {0, 0, 80, 40})
	testing.expect_value(t, size(tr, upright, 80, 40), render.Point{80, 40})

	tr.crop = {0.125, 0.25, 0.5, 0.25}
	expect_rect(t, source(tr, upright, 80, 40), {10, 10, 40, 10})
	turned :: proc(tr: yg.Video_Transform, turns: int) -> render.Rect {
		return yg.video_transform_source_rect(
			tr,
			{quarter_turns = turns},
			80,
			40,
		)
	}
	expect_rect(t, turned(tr, 1), {20, 15, 20, 20})
	expect_rect(t, turned(tr, 2), {30, 20, 40, 10})
	expect_rect(t, turned(tr, 3), {40, 5, 20, 20})
	expect_rect(t, turned(tr, -1), turned(tr, 3))

	// a turn of the view keeps the source part and swaps the shown sides
	tr.quarter_turns = 1
	turns :: yg.video_transform_quarter_turns
	testing.expect_value(t, turns(tr, upright), 1)
	testing.expect_value(t, turns(tr, {quarter_turns = 3}), 0)
	expect_rect(t, source(tr, upright, 80, 40), {10, 10, 40, 10})
	testing.expect_value(t, size(tr, upright, 80, 40), render.Point{10, 40})

	// flips mirror the shown picture: on a turned one, the other source axis
	tr.flip_horizontal = true
	expect_rect(t, source(tr, upright, 80, 40), {10, 20, 40, -10})
	tr.quarter_turns = 0
	expect_rect(t, source(tr, upright, 80, 40), {50, 10, -40, 10})
	tr.flip_vertical = true
	expect_rect(t, source(tr, upright, 80, 40), {50, 20, -40, -10})

	tr.display_size = {64, 48}
	testing.expect_value(t, size(tr, upright, 80, 40), render.Point{64, 48})
}
