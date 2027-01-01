package tests

import "core:math"
import "core:mem"
import "core:testing"

import "../yoguilib/render"

@(private = "file")
close :: proc(a, b: render.Point) -> bool {
	return abs(a.x - b.x) <= 1e-3 && abs(a.y - b.y) <= 1e-3
}

@(private = "file")
verbs_are :: proc(p: ^render.Path2d, expected: []render.Path_Verb) -> bool {
	if len(p.verbs) != len(expected) {
		return false
	}
	for v, i in expected {
		if p.verbs[i] != v {
			return false
		}
	}
	return true
}

@(test)
test_path_rect_and_arcs :: proc(t: ^testing.T) {
	p: render.Path2d
	defer render.path_destroy(&p)
	testing.expect(t, render.path_is_empty(&p))
	render.path_rect(&p, {1, 2, 10, 20})
	testing.expect(
		t,
		verbs_are(&p, {.Move_To, .Line_To, .Line_To, .Line_To, .Close}),
	)
	testing.expect_value(t, len(p.points), 4)
	testing.expect_value(t, render.path_bounds(&p), render.Rect{1, 2, 10, 20})

	// full circle: a move and 4 cubics, ending at the start
	version := p.version
	render.path_clear(&p)
	testing.expect(t, p.version != version)
	testing.expect(t, render.path_is_empty(&p))
	render.path_arc(&p, {0, 0}, 10, 0, math.TAU)
	testing.expect(
		t,
		verbs_are(&p, {.Move_To, .Cubic_To, .Cubic_To, .Cubic_To, .Cubic_To}),
	)
	testing.expect_value(t, p.points[0], p.points[len(p.points) - 1])
	testing.expect(t, close(p.points[0], {10, 0}))
	b := render.path_bounds(&p)
	testing.expect(t, abs(b.width - b.height) < 1e-3 && b.width > 20)

	// counterclockwise half passes through the top, clockwise the bottom
	render.path_clear(&p)
	render.path_arc(&p, {0, 0}, 10, 0, math.PI, true)
	testing.expect_value(t, len(p.verbs), 3)
	testing.expect(t, close(p.points[3], {0, -10}))
	testing.expect(t, close(p.points[len(p.points) - 1], {-10, 0}))
	render.path_clear(&p)
	render.path_arc(&p, {0, 0}, 10, 0, math.PI)
	testing.expect(t, close(p.points[3], {0, 10}))

	// ignored input
	render.path_clear(&p)
	render.path_arc(&p, {0, 0}, -1, 0, 1)
	render.path_line_to(&p, {math.nan_f32(), 0})
	testing.expect(t, render.path_is_empty(&p))

	// ellipse turned by a quarter: the x radius maps to y
	render.path_ellipse(&p, {0, 0}, {10, 2}, math.PI / 2, 0, 0.1)
	testing.expect(t, close(p.points[0], {0, 10}))
}

@(test)
test_path_arc_to_and_lines :: proc(t: ^testing.T) {
	p: render.Path2d
	defer render.path_destroy(&p)
	// right angle: tangent points at distance r from the corner
	render.path_move_to(&p, {0, 0})
	render.path_arc_to(&p, {10, 0}, {10, 10}, 3)
	testing.expect(t, verbs_are(&p, {.Move_To, .Line_To, .Cubic_To}))
	testing.expect(t, close(p.points[1], {7, 0}))
	testing.expect(t, close(p.points[len(p.points) - 1], {10, 3}))
	// collinear is a line
	render.path_clear(&p)
	render.path_move_to(&p, {0, 0})
	render.path_arc_to(&p, {5, 0}, {10, 0}, 3)
	testing.expect(t, verbs_are(&p, {.Move_To, .Line_To}))
	// without a current point it only moves (HTML)
	render.path_clear(&p)
	render.path_arc_to(&p, {5, 0}, {10, 10}, 3)
	testing.expect(t, verbs_are(&p, {.Move_To}))
	testing.expect_value(t, p.points[0], render.Point{5, 0})
	// a line without a subpath moves
	render.path_clear(&p)
	render.path_line_to(&p, {3, 4})
	testing.expect(t, verbs_are(&p, {.Move_To}))
	render.path_line_to(&p, {5, 6})
	testing.expect(t, verbs_are(&p, {.Move_To, .Line_To}))
}

@(test)
test_path_add_bounds_round_rect :: proc(t: ^testing.T) {
	p, q: render.Path2d
	defer render.path_destroy(&p)
	defer render.path_destroy(&q)
	render.path_move_to(&p, {3, 4})
	render.path_line_to(&p, {5, 6})
	render.path_add_path(&q, &p, render.transform_translation({10, 100}))
	testing.expect(t, verbs_are(&q, {.Move_To, .Line_To}))
	testing.expect_value(t, q.points[0], render.Point{13, 104})
	testing.expect_value(t, q.points[1], render.Point{15, 106})
	render.path_line_to(&q, {0, 0})
	testing.expect_value(t, len(q.verbs), 3)
	// to itself
	render.path_add_path(&p, &p)
	testing.expect_value(t, len(p.points), 4)

	// bounds include control points
	render.path_clear(&p)
	render.path_move_to(&p, {0, 0})
	render.path_quad_to(&p, {5, -10}, {10, 0})
	testing.expect_value(
		t,
		render.path_bounds(&p),
		render.Rect{0, -10, 10, 10},
	)
	empty: render.Path2d
	testing.expect_value(t, render.path_bounds(&empty), render.Rect{})

	// the radius is clamped; 4 cubics, ending with a move to the origin
	render.path_clear(&p)
	render.path_round_rect(&p, {0, 0, 10, 4}, 100)
	testing.expect_value(t, render.path_bounds(&p), render.Rect{0, 0, 10, 4})
	testing.expect(t, close(p.points[0], {2, 0}))
	cubics := 0
	for v in p.verbs {
		cubics += int(v == .Cubic_To)
	}
	testing.expect_value(t, cubics, 4)
	testing.expect_value(t, p.verbs[len(p.verbs) - 2], render.Path_Verb.Close)
	testing.expect_value(
		t,
		p.verbs[len(p.verbs) - 1],
		render.Path_Verb.Move_To,
	)
}

@(test)
test_path_warm_rebuild_does_not_allocate :: proc(t: ^testing.T) {
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	allocator := mem.tracking_allocator(&track)
	p, q: render.Path2d
	render.path_init(&p, allocator)
	render.path_init(&q, allocator)
	defer render.path_destroy(&p)
	defer render.path_destroy(&q)
	SVG ::
		"M 10 20 L 30 40 H 50 V 60 " +
		"C 60 10, 90 10, 100 60 S 130 90, 150 60 " +
		"Q 160 20, 180 60 T 210 60 " +
		"A 25 15 30 0 1 260 60 Z"
	build :: proc(p, q: ^render.Path2d) -> render.Svg_Error {
		render.path_clear(p)
		render.path_rect(p, {0, 0, 10, 10})
		render.path_round_rect(p, {1, 1, 8, 8}, 2)
		render.path_arc(p, {5, 5}, 4, 0, 6)
		err := render.path_add_svg(p, SVG)
		render.path_clear(q)
		render.path_add_path(q, p, render.transform_translation({3, 4}))
		return err
	}
	testing.expect_value(t, build(&p, &q), render.Svg_Error.None)
	verbs := len(p.verbs)
	count := track.total_allocation_count
	for _ in 0 ..< 100 {
		build(&p, &q)
	}
	testing.expect_value(t, len(p.verbs), verbs)
	testing.expect_value(t, track.total_allocation_count, count)
}
