package tests

import "core:testing"

import "../yoguilib/render"

@(private = "file")
parsed :: proc(d: string) -> render.Path2d {
	p, _ := render.path_from_svg(d, context.temp_allocator)
	return p
}

@(private = "file")
expect_path :: proc(
	t: ^testing.T,
	p: render.Path2d,
	verbs: []render.Path_Verb,
	points: []render.Point,
	loc := #caller_location,
) {
	if verbs != nil {
		testing.expect_value(t, len(p.verbs), len(verbs), loc = loc)
		for v, i in verbs[:min(len(verbs), len(p.verbs))] {
			testing.expect_value(t, p.verbs[i], v, loc = loc)
		}
	}
	if points != nil {
		testing.expect_value(t, len(p.points), len(points), loc = loc)
		for v, i in points[:min(len(points), len(p.points))] {
			testing.expect_value(t, p.points[i], v, loc = loc)
		}
	}
}

@(private = "file")
last :: proc(p: render.Path2d) -> render.Point {
	return p.points[len(p.points) - 1]
}

@(test)
test_svg_basic_commands :: proc(t: ^testing.T) {
	empty := parsed("")
	testing.expect(t, render.path_is_empty(&empty))
	testing.expect_value(
		t,
		render.path_add_svg(&empty, "   \t\n\r\f  "),
		render.Svg_Error.None,
	)
	testing.expect(t, render.path_is_empty(&empty))

	expect_path(
		t,
		parsed("M 10 20 L 30 40 H 50 V 60 Z"),
		{.Move_To, .Line_To, .Line_To, .Line_To, .Close},
		{{10, 20}, {30, 40}, {50, 40}, {50, 60}},
	)
	// a first `m` is absolute; later implicit pairs are lines
	expect_path(
		t,
		parsed("m 10 20 5 -5 h 10 v -10 l 2 3 z"),
		{.Move_To, .Line_To, .Line_To, .Line_To, .Line_To, .Close},
		{{10, 20}, {15, 15}, {25, 15}, {25, 5}, {27, 8}},
	)
	expect_path(
		t,
		parsed("M 10 20 30 40 z m 5 5"),
		{.Move_To, .Line_To, .Close, .Move_To},
		{{10, 20}, {30, 40}, {15, 25}},
	)
}

@(test)
test_svg_curves :: proc(t: ^testing.T) {
	expect_path(
		t,
		parsed("M 0 0 C 10 20 30 40 50 60 S 70 80 90 100"),
		{.Move_To, .Cubic_To, .Cubic_To},
		{{0, 0}, {10, 20}, {30, 40}, {50, 60}, {70, 80}, {70, 80}, {90, 100}},
	)
	expect_path(
		t,
		parsed("M 10 10 s 20 0 30 10 c 1 2 3 4 5 6"),
		nil,
		{{10, 10}, {10, 10}, {30, 10}, {40, 20}, {41, 22}, {43, 24}, {45, 26}},
	)
	expect_path(
		t,
		parsed("M 0 0 Q 10 20 30 0 T 60 0 t 10 5"),
		{.Move_To, .Quad_To, .Quad_To, .Quad_To},
		{{0, 0}, {10, 20}, {30, 0}, {50, -20}, {60, 0}, {70, 20}, {70, 5}},
	)
	expect_path(t, parsed("M 5 5 T 15 15"), nil, {{5, 5}, {5, 5}, {15, 15}})
}

@(test)
test_svg_syntax_and_errors :: proc(t: ^testing.T) {
	p := parsed("M10-20L.5.5l1.2.3M1e-2-3e+1l+1.5E2-.25")
	testing.expect_value(t, len(p.points), 5)
	testing.expect_value(t, p.points[0], render.Point{10, -20})
	testing.expect_value(t, p.points[1], render.Point{0.5, 0.5})
	testing.expect(t, abs(p.points[2].x - 1.7) < 1e-5)
	testing.expect(t, abs(p.points[2].y - 0.8) < 1e-5)
	testing.expect(t, abs(p.points[3].x - 0.01) < 1e-5)
	testing.expect_value(t, p.points[3].y, -30)
	testing.expect(t, abs(p.points[4].x - 150.01) < 1e-4)
	testing.expect_value(t, p.points[4].y, -30.25)

	// compact arc flags: large 0, sweep 1, x 20
	arc := parsed("M 0 0 A 10 10 0 0120 0")
	testing.expect(t, len(arc.verbs) >= 2)
	testing.expect_value(t, last(arc), render.Point{20, 0})

	Case :: struct {
		d:   string,
		err: render.Svg_Error,
	}
	cases := []Case {
		{"L 10 20", .Missing_Move},
		{"M 10,, 20", .Bad_Argument},
		{"M,10 20", .Bad_Argument},
		{"M 10 20, L 30 40", .Bad_Argument},
		{"M 10 20,", .Bad_Argument},
		{"M 10", .Bad_Argument},
		{"M 10 20 X 30 40", .Unknown_Command},
		{"M 10 20 A 10 10 0 2 1 30 40", .Bad_Argument},
		{"M 1e999 0", .Bad_Argument},
		{"M 1e 0", .Bad_Argument},
	}
	for c in cases {
		q: render.Path2d
		render.path_init(&q, context.temp_allocator)
		testing.expectf(t, render.path_add_svg(&q, c.d) == c.err, "%q", c.d)
	}
	// the valid prefix stays
	q := parsed("M 10 20 L 30 40 bad")
	expect_path(t, q, {.Move_To, .Line_To}, {{10, 20}, {30, 40}})
}

@(test)
test_svg_arcs :: proc(t: ^testing.T) {
	// (large, sweep) = (0, 1): the short way, one cubic
	a := parsed("M 10 0 A 10 10 0 0 1 0 10")
	expect_path(t, a, {.Move_To, .Cubic_To}, nil)
	testing.expect_value(t, last(a), render.Point{0, 10})
	ba := render.path_bounds(&a)
	testing.expect(t, ba.x >= -0.01 && ba.y >= -0.01)
	// (1, 1): 270 degrees, 3 cubics
	b := parsed("M 10 0 A 10 10 0 1 1 0 10")
	testing.expect_value(t, len(b.verbs), 4)
	testing.expect_value(t, last(b), render.Point{0, 10})
	bb := render.path_bounds(&b)
	testing.expect(t, bb.x > -1 && bb.width > 15)
	// (0, 0): about the center (10, 10), within [0, 10]
	c := parsed("M 10 0 A 10 10 0 0 0 0 10")
	expect_path(t, c, {.Move_To, .Cubic_To}, nil)
	testing.expect_value(t, last(c), render.Point{0, 10})
	bc := render.path_bounds(&c)
	testing.expect(t, bc.x >= -0.01 && bc.y >= -0.01)
	d := parsed("M 10 0 A 10 10 0 1 0 0 10")
	testing.expect_value(t, len(d.verbs), 4)
	testing.expect_value(t, last(d), render.Point{0, 10})
	bd := render.path_bounds(&d)
	testing.expect(t, bd.x < -5 && bd.y < -5)
	// turned, with radii scaled up to reach the end
	e := parsed("M 0 0 a 10 5 35 0 1 100 0")
	testing.expect(t, len(e.verbs) >= 2)
	testing.expect(t, abs(last(e).x - 100) < 1e-3 && abs(last(e).y) < 1e-3)
	// a zero radius is a line; an arc to the current point is skipped
	expect_path(
		t,
		parsed("M 10 20 A 0 10 0 0 1 30 40 A 10 10 0 0 1 30 40"),
		{.Move_To, .Line_To},
		{{10, 20}, {30, 40}},
	)
}

@(test)
test_svg_shapes :: proc(t: ^testing.T) {
	expect_path(
		t,
		parsed("M 155 112 C 165 88, 225 88, 235 106 Z"),
		{.Move_To, .Cubic_To, .Close},
		{{155, 112}, {165, 88}, {225, 88}, {235, 106}},
	)
	body := parsed(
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
	expect_path(
		t,
		body,
		{
			.Move_To,
			.Line_To,
			.Cubic_To,
			.Cubic_To,
			.Cubic_To,
			.Cubic_To,
			.Line_To,
			.Cubic_To,
			.Cubic_To,
			.Cubic_To,
			.Cubic_To,
			.Close,
		},
		nil,
	)
	testing.expect_value(t, body.points[0], render.Point{190, 105})
	testing.expect_value(t, last(body), render.Point{190, 105})
}
