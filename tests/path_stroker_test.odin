package tests

import "core:math"
import "core:mem"
import "core:testing"

import "../yoguilib/render"

@(private = "file")
Point :: render.Point

@(private = "file")
Tri_Stats :: struct {
	low, high: Point,
	area:      f32,
}

@(private = "file")
tri_stats :: proc(t: []f32) -> Tri_Stats {
	s := Tri_Stats {
		low  = math.INF_F32,
		high = -math.INF_F32,
	}
	for i := 0; i + 6 <= len(t); i += 6 {
		for k in 0 ..< 3 {
			p := Point{t[i + 2 * k], t[i + 2 * k + 1]}
			s.low = {min(s.low.x, p.x), min(s.low.y, p.y)}
			s.high = {max(s.high.x, p.x), max(s.high.y, p.y)}
		}
		cross :=
			(t[i + 2] - t[i]) * (t[i + 5] - t[i + 1]) -
			(t[i + 4] - t[i]) * (t[i + 3] - t[i + 1])
		s.area += abs(cross) * 0.5
	}
	return s
}

@(private = "file")
covers :: proc(t: []f32, p: Point) -> bool {
	for i := 0; i + 6 <= len(t); i += 6 {
		sign: f32
		inside := true
		for k in 0 ..< 3 {
			j := (k + 1) % 3
			a := Point{t[i + 2 * k], t[i + 2 * k + 1]}
			b := Point{t[i + 2 * j], t[i + 2 * j + 1]}
			cross := (b.x - a.x) * (p.y - a.y) - (b.y - a.y) * (p.x - a.x)
			if cross == 0 {
				continue
			}
			if sign == 0 {
				sign = cross
			} else if (cross > 0) != (sign > 0) {
				inside = false
			}
		}
		if inside && sign != 0 {
			return true
		}
	}
	return false
}

// Union area estimated on a grid of `step` spacing.
@(private = "file")
covered_area :: proc(t: []f32, step: f32) -> (area: f32) {
	s := tri_stats(t)
	for y := s.low.y + step / 2; y < s.high.y; y += step {
		for x := s.low.x + step / 2; x < s.high.x; x += step {
			if covers(t, {x, y}) {
				area += step * step
			}
		}
	}
	return
}

@(private = "file")
contours_with :: proc(pts: []Point, closed: bool) -> (c: render.Contours) {
	c.points = make([dynamic]Point, context.temp_allocator)
	c.infos = make([dynamic]render.Contour_Info, context.temp_allocator)
	append(&c.points, ..pts)
	append(&c.infos, render.Contour_Info{0, len(pts), closed})
	return
}

@(private = "file")
stroke_with :: proc(
	pts: []Point,
	closed: bool,
	p: render.Stroke_Params,
) -> []f32 {
	c := contours_with(pts, closed)
	tris := make([dynamic]f32, context.temp_allocator)
	scratch := contours_with(nil, false)
	render.contours_stroke(&c, p, &tris, &scratch)
	return tris[:]
}

@(private = "file")
dashed :: proc(
	c: ^render.Contours,
	dash: []f32,
	offset: f32,
) -> (
	res: render.Contours,
) {
	res = contours_with(nil, false)
	d := render.line_dash_from_segments(dash)
	render.contours_apply_dash(c, d, offset, &res)
	return
}

@(test)
test_stroke_caps_and_joins :: proc(t: ^testing.T) {
	line := []Point{{0, 0}, {100, 0}}
	p := render.Stroke_Params {
		width = 10,
	}
	butt := tri_stats(stroke_with(line, false, p))
	testing.expect(t, abs(butt.low.x) < 1e-3 && abs(butt.high.x - 100) < 1e-3)
	testing.expect(
		t,
		abs(butt.low.y + 5) < 1e-3 && abs(butt.high.y - 5) < 1e-3,
	)
	testing.expect(t, abs(butt.area - 1000) < 0.5)

	p.cap = .Square
	sq := tri_stats(stroke_with(line, false, p))
	testing.expect(t, abs(sq.low.x + 5) < 1e-3 && abs(sq.high.x - 105) < 1e-3)
	testing.expect(t, abs(sq.area - 1100) < 0.5)

	p.cap = .Round
	rd := tri_stats(stroke_with(line, false, p))
	testing.expect(t, abs(rd.low.x + 5) < 0.25 && abs(rd.high.x - 105) < 0.25)
	testing.expect(t, rd.area > butt.area + 70 && rd.area < sq.area)

	l := []Point{{0, 0}, {100, 0}, {100, 100}}
	p.cap = .Butt
	testing.expect(t, covers(stroke_with(l, false, p), {104, -4}))
	p.join = .Bevel
	bevel := stroke_with(l, false, p)
	testing.expect(t, !covers(bevel, {104, -4}))
	testing.expect(t, covers(bevel, {101, -2}))
	// the inner side has only the segment quads
	testing.expect(t, !covers(bevel, {94, 6}))
	p.join = .Round
	round := stroke_with(l, false, p)
	testing.expect(t, covers(round, {103, -3}))
	testing.expect(t, !covers(round, {104.9, -4.9}))
}

@(test)
test_stroke_miter_limit :: proc(t: ^testing.T) {
	a := f32(10 * math.PI / 180)
	v := Point{100, 0}
	pts := []Point{{0, 0}, v, {0, 100 * math.tan(a)}}
	// the outward bisector is d0 - d1
	d := pts[2] - v
	d1 := d / math.sqrt(d.x * d.x + d.y * d.y)
	bis := Point{1, 0} - d1
	tip := v + bis / math.sqrt(bis.x * bis.x + bis.y * bis.y) * 20

	p := render.Stroke_Params {
		width = 10,
	}
	testing.expect(t, !covers(stroke_with(pts, false, p), tip))
	p.miter_limit = 20
	testing.expect(t, covers(stroke_with(pts, false, p), tip))
}

@(test)
test_stroke_dashes :: proc(t: ^testing.T) {
	line := []Point{{0, 0}, {100, 0}}
	c := contours_with(line, false)
	dash := []f32{10, 10}
	testing.expect_value(t, len(dashed(&c, dash, 0).infos), 5)
	p := render.Stroke_Params {
		width = 10,
		dash  = render.line_dash_from_segments(dash),
	}
	s := stroke_with(line, false, p)
	testing.expect(t, covers(s, {5, 0}) && covers(s, {45, 0}))
	testing.expect(t, !covers(s, {15, 0}) && !covers(s, {95, 0}))
	p.dash_offset = 5
	s5 := stroke_with(line, false, p)
	testing.expect(t, covers(s5, {2, 0}) && !covers(s5, {7, 0}))
	testing.expect(t, covers(s5, {17, 0}))
	// a negative offset wraps: -5 is 15
	p.dash_offset = -5
	sn := stroke_with(line, false, p)
	testing.expect(t, !covers(sn, {2, 0}) && covers(sn, {7, 0}))

	// an odd count repeats
	testing.expect_value(t, len(dashed(&c, {10}, 0).infos), 5)
	// zero-length dashes are dots
	z := dashed(&c, {0, 50}, 0)
	testing.expect_value(t, len(z.infos), 2)
	testing.expect(t, z.infos[0].count == 1 && z.infos[1].count == 1)

	// the destination is cleared first; a solid dash copies
	dst := dashed(&c, dash, 0)
	render.contours_apply_dash(
		&c,
		render.line_dash_from_segments(dash),
		0,
		&dst,
	)
	testing.expect_value(t, len(dst.infos), 5)
	render.contours_apply_dash(&c, {}, 0, &dst)
	testing.expect(t, len(dst.infos) == 1 && dst.infos[0] == c.infos[0])
	testing.expect_value(t, len(dst.points), 2)
}

@(test)
test_stroke_dash_seam_and_ring :: proc(t: ^testing.T) {
	sq := []Point{{0, 0}, {100, 0}, {100, 100}, {0, 100}}
	c := contours_with(sq, true)
	// on [0, 20], off [20, 60], ...; the last on [380, 400] merges with it
	d := dashed(&c, {40, 40}, 20)
	testing.expect_value(t, len(d.infos), 5)
	seam := false
	for info in d.infos {
		testing.expect(t, !info.closed)
		pts := d.points[info.start:][:info.count]
		if pts[0] == {0, 20} {
			seam = true
			testing.expect_value(t, len(pts), 3)
			testing.expect_value(t, pts[1], Point{0, 0})
			testing.expect_value(t, pts[2], Point{20, 0})
		}
	}
	testing.expect(t, seam)
	// a dash longer than the contour keeps it closed
	full := dashed(&c, {1000, 10}, 0)
	testing.expect(t, len(full.infos) == 1 && full.infos[0].closed)
	testing.expect_value(t, full.infos[0].count, 4)

	p := render.Stroke_Params {
		width = 10,
	}
	ring := stroke_with(sq, true, p)
	for corner in ([]Point{{-4, -4}, {104, -4}, {104, 104}, {-4, 104}}) {
		testing.expect(t, covers(ring, corner))
	}
	area: f32 = 110 * 110 - 90 * 90
	testing.expect(t, abs(covered_area(ring, 0.5) - area) <= area * 0.01)
	// closed: no caps, even if square ones are requested
	p.join = .Round
	p.cap = .Square
	r := stroke_with(sq, true, p)
	testing.expect(t, !covers(r, {-4.5, -4.5}))
	testing.expect(t, covers(r, {-3, -3}))
}

@(test)
test_stroke_degenerate :: proc(t: ^testing.T) {
	line := []Point{{0, 0}, {100, 0}}
	p: render.Stroke_Params
	testing.expect_value(t, len(stroke_with(line, false, p)), 0)
	p.width = math.nan_f32()
	testing.expect_value(t, len(stroke_with(line, false, p)), 0)
	p.width = 10
	testing.expect_value(t, len(stroke_with(nil, false, p)), 0)

	dot := []Point{{7, 7}, {7, 7}}
	testing.expect_value(t, len(stroke_with(dot, false, p)), 0)
	p.cap = .Round
	rd := stroke_with(dot, false, p)
	testing.expect(t, covers(rd, {7, 7}) && covers(rd, {7, 11.5}))
	testing.expect(t, !covers(rd, {7, 12.5}))
	p.cap = .Square
	sd := stroke_with({{7, 7}}, false, p)
	testing.expect(t, covers(sd, {11.5, 11.5}))
	testing.expect(t, !covers(sd, {12.5, 7}))
}

@(test)
test_stroke_warm_does_not_allocate :: proc(t: ^testing.T) {
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	context.allocator = mem.tracking_allocator(&track)

	c := contours_with({{0, 0}, {100, 0}, {100, 100}, {0, 100}}, true)
	p := render.Stroke_Params {
		width       = 40,
		join        = .Round,
		cap         = .Round,
		tolerance   = 0.05,
		dash        = render.line_dash_from_segments({7, 3, 2}),
		dash_offset = 4,
	}
	tris: [dynamic]f32
	scratch: render.Contours
	defer delete(tris)
	defer render.contours_destroy(&scratch)
	render.contours_stroke(&c, p, &tris, &scratch)
	length := len(tris)
	testing.expect(t, length > 6 * 64 && len(scratch.infos) > 10)
	count := track.total_allocation_count
	for _ in 0 ..< 100 {
		clear(&tris)
		render.contours_stroke(&c, p, &tris, &scratch)
	}
	testing.expect_value(t, len(tris), length)
	testing.expect_value(t, track.total_allocation_count, count)
}
