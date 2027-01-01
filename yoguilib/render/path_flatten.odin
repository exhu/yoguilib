// Flattening of path curves into polyline contours (CPU, path space).
package render

import "core:math"

// One polyline in `Contours.points[start:][:count]`.
Contour_Info :: struct {
	start, count: int,
	closed:       bool,
}

// Reusable output buffers of `path_flatten`. The zero value allocates with
// `context.allocator` on first use.
Contours :: struct {
	points: [dynamic]Point,
	infos:  [dynamic]Contour_Info,
}

contours_destroy :: proc(c: ^Contours) {
	delete(c.points)
	delete(c.infos)
	c^ = {}
}

// Empties both buffers, keeping their capacity.
contours_clear :: proc(c: ^Contours) {
	clear(&c.points)
	clear(&c.infos)
}

@(private = "file")
MAX_CURVE_SEGMENTS :: 256

// Flattens `p` into `dst` (cleared first) so that curves deviate from their
// chords by about `tolerance` at most. Consecutive duplicate points and
// contours of fewer than 2 points are dropped. A closed contour does not
// repeat its first point at the end.
path_flatten :: proc(p: ^Path2d, tolerance: f32, dst: ^Contours) {
	contours_clear(dst)
	tol := tolerance if tolerance > 1e-6 else 1e-6
	f := Flattener {
		dst = dst,
	}
	i := 0
	for verb in p.verbs {
		pts := p.points[i:]
		switch verb {
		case .Move_To:
			flattener_finish(&f, false)
			f.last_move = pts[0]
			flattener_begin(&f, pts[0])
		case .Line_To:
			flattener_ensure_open(&f)
			flattener_add(&f, pts[0])
		case .Quad_To:
			flattener_ensure_open(&f)
			flattener_quad(&f, pts[0], pts[1], tol)
		case .Cubic_To:
			flattener_ensure_open(&f)
			flattener_cubic(&f, pts[0], pts[1], pts[2], tol)
		case .Close:
			flattener_finish(&f, true)
		}
		i += path_verb_point_count(verb)
	}
	flattener_finish(&f, false)
}

// Path space flattening tolerance for a device tolerance of 0.25 px.
flatten_tolerance :: proc(total_scaling: f32, t: Transform2d) -> f32 {
	s := total_scaling * transform_max_scale(t)
	return 0.25 / (s if s > 1e-6 else 1e-6)
}

// True when `c` is one contour (closed, or closed by a fill) forming a
// convex polygon of non-zero area, so that its fan triangles do not overlap
// and fill it exactly once with both fill rules. Zero-length edges are
// skipped; collinear edges must continue forward. Every turn has the same
// sign and each axis direction flips at most twice around the contour, which
// rejects contours winding more than once, like a pentagram.
contours_is_single_convex :: proc(c: ^Contours) -> bool {
	if len(c.infos) != 1 || c.infos[0].count < 3 {
		return false
	}
	pts := c.points[c.infos[0].start:][:c.infos[0].count]
	s: Convex_Scan
	for a, i in pts {
		b := pts[(i + 1) % len(pts)]
		if !convex_scan_edge(&s, b - a) {
			return false
		}
	}
	return(
		s.any &&
		convex_scan_turn(&s, s.prev, s.first) &&
		s.turn != 0 &&
		axis_flips_cyclic(s.xs) <= 2 &&
		axis_flips_cyclic(s.ys) <= 2 \
	)
}

@(private = "file")
Flattener :: struct {
	dst:            ^Contours,
	last_move, cur: Point,
	start:          int,
	open:           bool,
	has_segment:    bool,
}

@(private = "file")
flattener_begin :: proc(f: ^Flattener, p: Point) {
	f.start = len(f.dst.points)
	f.open = true
	f.has_segment = false
	append(&f.dst.points, p)
	f.cur = p
}

// After a close, a segment starts at the last move point.
@(private = "file")
flattener_ensure_open :: proc(f: ^Flattener) {
	if !f.open {
		flattener_begin(f, f.last_move)
	}
}

@(private = "file")
flattener_add :: proc(f: ^Flattener, p: Point) {
	f.has_segment = true
	if p == f.cur {
		return
	}
	append(&f.dst.points, p)
	f.cur = p
}

@(private = "file")
flattener_finish :: proc(f: ^Flattener, closed: bool) {
	if !f.open {
		return
	}
	f.open = false
	points := &f.dst.points
	count := len(points) - f.start
	if closed && count > 1 && points[len(points) - 1] == points[f.start] {
		count -= 1
		resize(points, f.start + count)
	}
	if count < 2 && !f.has_segment {
		resize(points, f.start)
	} else {
		append(&f.dst.infos, Contour_Info{f.start, count, closed})
	}
	f.cur = f.last_move
}

// Wang's formula: `ceil(sqrt(sqrt(dd) * k / tol))` clamped to [1, 256].
@(private = "file")
curve_segment_count :: proc(dd, k, tol: f32) -> int {
	n := math.ceil(math.sqrt(math.sqrt(dd) * k / tol))
	if !is_finite(n) || n > MAX_CURVE_SEGMENTS {
		return MAX_CURVE_SEGMENTS
	}
	return max(int(n), 1)
}

@(private = "file")
flattener_quad :: proc(f: ^Flattener, c, e: Point, tol: f32) {
	f.has_segment = true
	s := f.cur
	d := s - 2 * c + e
	n := curve_segment_count(d.x * d.x + d.y * d.y, 0.25, tol)
	for i in 1 ..< n {
		t := f32(i) / f32(n)
		u := 1 - t
		flattener_add(f, u * u * s + 2 * u * t * c + t * t * e)
	}
	flattener_add(f, e)
}

@(private = "file")
flattener_cubic :: proc(f: ^Flattener, c1, c2, e: Point, tol: f32) {
	f.has_segment = true
	s := f.cur
	d1 := s - 2 * c1 + c2
	d2 := c1 - 2 * c2 + e
	dd := max(d1.x * d1.x + d1.y * d1.y, d2.x * d2.x + d2.y * d2.y)
	n := curve_segment_count(dd, 0.75, tol)
	for i in 1 ..< n {
		t := f32(i) / f32(n)
		u := 1 - t
		b0 := u * u * u
		b1 := 3 * u * u * t
		b2 := 3 * u * t * t
		b3 := t * t * t
		flattener_add(f, b0 * s + b1 * c1 + b2 * c2 + b3 * e)
	}
	flattener_add(f, e)
}

// Sign changes of one coordinate along the edges of a contour.
@(private = "file")
Axis_Flips :: struct {
	first, last: int,
	flips:       int,
}

@(private = "file")
axis_flips_add :: proc(a: ^Axis_Flips, v: f32) {
	s := 1 if v > 0 else (-1 if v < 0 else 0)
	if s == 0 {
		return
	}
	if a.first == 0 {
		a.first = s
	} else if s != a.last {
		a.flips += 1
	}
	a.last = s
}

// `flips` plus the change from the last edge back to the first.
@(private = "file")
axis_flips_cyclic :: proc(a: Axis_Flips) -> int {
	return a.flips + (1 if a.last != a.first else 0)
}

// Edge-by-edge state of `contours_is_single_convex`.
@(private = "file")
Convex_Scan :: struct {
	first, prev: Point,
	any:         bool,
	// Sign of the turns seen so far (0: none yet).
	turn:        int,
	xs, ys:      Axis_Flips,
}

@(private = "file")
convex_scan_turn :: proc(s: ^Convex_Scan, p, e: Point) -> bool {
	cross := p.x * e.y - p.y * e.x
	dot := p.x * e.x + p.y * e.y
	// relative tolerance: rounding noise on nearly collinear edges
	tol := 1e-6 * (abs(p.x) + abs(p.y)) * (abs(e.x) + abs(e.y))
	if abs(cross) <= tol {
		return dot > 0
	}
	sign := 1 if cross > 0 else -1
	if s.turn == 0 {
		s.turn = sign
	}
	return sign == s.turn
}

// Adds edge `e`; false as soon as the polygon cannot be convex.
@(private = "file")
convex_scan_edge :: proc(s: ^Convex_Scan, e: Point) -> bool {
	if e.x == 0 && e.y == 0 {
		return true
	}
	if !s.any {
		s.first = e
		s.any = true
	} else if !convex_scan_turn(s, s.prev, e) {
		return false
	}
	s.prev = e
	axis_flips_add(&s.xs, e.x)
	axis_flips_add(&s.ys, e.y)
	return s.xs.flips <= 2 && s.ys.flips <= 2
}
