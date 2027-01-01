package tests

import "core:math"
import "core:testing"

import "../yoguilib/render"

@(private = "file")
convex :: proc(
	p: ^render.Path2d,
	c: ^render.Contours,
	tol: f32 = 0.25,
) -> bool {
	render.path_flatten(p, tol, c)
	return render.contours_is_single_convex(c)
}

@(private = "file")
polygon :: proc(p: ^render.Path2d, points: []render.Point) {
	render.path_clear(p)
	render.path_move_to(p, points[0])
	for at in points[1:] {
		render.path_line_to(p, at)
	}
}

@(test)
test_flatten :: proc(t: ^testing.T) {
	context.allocator = context.temp_allocator
	c: render.Contours
	circle: render.Path2d
	render.path_arc(&circle, {50, 50}, 100, 0, math.TAU)
	render.path_close(&circle)
	render.path_flatten(&circle, 0.25, &c)
	testing.expect_value(t, len(c.infos), 1)
	testing.expect(t, c.infos[0].closed)
	coarse := len(c.points)
	testing.expect(t, coarse > 8)
	// the cubic approximation bulges out by up to 0.027% of the radius
	for p in c.points {
		d := p - {50, 50}
		r := math.sqrt(d.x * d.x + d.y * d.y)
		testing.expect(t, r >= 99.7 && r <= 100.03)
	}
	render.path_flatten(&circle, 0.01, &c)
	testing.expect(t, len(c.points) > coarse)

	// a line stays 2 points
	line: render.Path2d
	polygon(&line, {{0, 0}, {10, 5}, {10, 5}})
	render.path_flatten(&line, 0.25, &c)
	testing.expect_value(t, len(c.infos), 1)
	testing.expect_value(t, len(c.points), 2)
	testing.expect_value(t, c.points[1], render.Point{10, 5})
	testing.expect(t, !c.infos[0].closed)

	// empty paths and lone moves give no contours
	empty, lone: render.Path2d
	render.path_flatten(&empty, 0.25, &c)
	testing.expect(t, len(c.infos) == 0 && len(c.points) == 0)
	render.path_move_to(&lone, {1, 1})
	render.path_move_to(&lone, {2, 2})
	render.path_line_to(&lone, {3, 3})
	render.path_flatten(&lone, 0.25, &c)
	testing.expect_value(t, len(c.infos), 1)
	testing.expect_value(t, len(c.points), 2)
	testing.expect_value(t, c.points[0], render.Point{2, 2})

	// a rect is closed; a line after it starts at its move point
	r: render.Path2d
	render.path_rect(&r, {0, 0, 10, 10})
	render.path_line_to(&r, {-5, -5})
	render.path_flatten(&r, 0.25, &c)
	testing.expect_value(t, len(c.infos), 2)
	testing.expect_value(t, c.infos[0], render.Contour_Info{0, 4, true})
	testing.expect_value(t, c.infos[1], render.Contour_Info{4, 2, false})
	testing.expect_value(t, c.points[4], render.Point{0, 0})
	testing.expect_value(t, c.points[5], render.Point{-5, -5})

	t2 := render.transform_scaling({2, 0.5})
	testing.expect_value(
		t,
		render.flatten_tolerance(1, render.TRANSFORM_IDENTITY),
		0.25,
	)
	testing.expect_value(t, render.flatten_tolerance(2, t2), 0.25 / 4)
}

@(test)
test_single_convex :: proc(t: ^testing.T) {
	context.allocator = context.temp_allocator
	c: render.Contours
	p: render.Path2d
	render.path_rect(&p, {0, 0, 10, 10})
	testing.expect(t, convex(&p, &c))
	// negative size (reversed winding)
	render.path_clear(&p)
	render.path_rect(&p, {10, 10, -10, -5})
	testing.expect(t, convex(&p, &c))
	render.path_clear(&p)
	render.path_arc(&p, {50, 50}, 100, 0, math.TAU)
	testing.expect(t, convex(&p, &c, 0.01))
	render.path_clear(&p)
	render.path_round_rect(&p, {5, 5, 100, 40}, 12)
	testing.expect(t, convex(&p, &c, 0.1))
	// open: filled as if closed
	polygon(&p, {{0, 0}, {10, 0}, {5, 8}})
	testing.expect(t, convex(&p, &c))
	// a collinear point going forward
	polygon(&p, {{0, 0}, {5, 0}, {10, 0}, {10, 10}})
	render.path_close(&p)
	testing.expect(t, convex(&p, &c))
	// a concave arrow
	polygon(&p, {{0, 0}, {10, 5}, {0, 10}, {4, 5}})
	render.path_close(&p)
	testing.expect(t, !convex(&p, &c))
	// a pentagram: equal turns, but it winds twice
	star: [5]render.Point
	for &v, k in star {
		a := -f32(math.PI) / 2 + f32(k) * 4 * math.PI / 5
		v = {50 + 40 * math.cos(a), 50 + 40 * math.sin(a)}
	}
	polygon(&p, star[:])
	render.path_close(&p)
	testing.expect(t, !convex(&p, &c))
	// two contours, a degenerate line, a line
	render.path_clear(&p)
	render.path_rect(&p, {0, 0, 5, 5})
	render.path_rect(&p, {10, 0, 5, 5})
	testing.expect(t, !convex(&p, &c))
	polygon(&p, {{0, 0}, {5, 5}, {10, 10}})
	render.path_close(&p)
	testing.expect(t, !convex(&p, &c))
	polygon(&p, {{0, 0}, {10, 5}})
	testing.expect(t, !convex(&p, &c))
}
