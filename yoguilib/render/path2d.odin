// Vector paths of the canvas: a list of verbs and their points, in the
// manner of the HTML `Path2D`. Arcs and ellipses are stored as cubic Bézier
// segments of at most 90 degrees. Negative radii and non-finite inputs are
// ignored.
package render

import "base:runtime"
import "core:math"

Path_Verb :: enum u8 {
	Move_To,
	Line_To,
	Quad_To,
	Cubic_To,
	Close,
}

// Number of points stored for each verb.
path_verb_point_count :: proc(v: Path_Verb) -> int {
	switch v {
	case .Move_To, .Line_To:
		return 1
	case .Quad_To:
		return 2
	case .Cubic_To:
		return 3
	case .Close:
	}
	return 0
}

// The zero value is an empty path which allocates with `context.allocator`
// at the first command; `path_init` names another allocator. Free with
// `path_destroy`. Read `verbs`, `points` and `version` only.
Path2d :: struct {
	verbs:         [dynamic]Path_Verb,
	points:        [dynamic]Point,
	// Changes with every change of the commands, for caches.
	version:       u64,
	has_subpath:   bool,
	// Right after `path_close`, until the next segment.
	closed:        bool,
	subpath_start: Point,
	current:       Point,
}

path_init :: proc(
	p: ^Path2d,
	allocator := context.allocator,
	loc := #caller_location,
) {
	p^ = {}
	p.verbs = make([dynamic]Path_Verb, allocator, loc)
	p.points = make([dynamic]Point, allocator, loc)
}

// Safe on a zeroed path and to call more than once.
path_destroy :: proc(p: ^Path2d) {
	delete(p.verbs)
	delete(p.points)
	p^ = {}
}

// Removes all subpaths, keeping the buffer capacity.
path_clear :: proc(p: ^Path2d) {
	clear(&p.verbs)
	clear(&p.points)
	p.version += 1
	p.has_subpath = false
	p.closed = false
	p.subpath_start = {}
	p.current = {}
}

path_is_empty :: proc(p: ^Path2d) -> bool {
	return len(p.verbs) == 0
}

// Bounds of all points including control points; empty is all zeros.
path_bounds :: proc(p: ^Path2d) -> Rect {
	return points_bounds(p.points[:])
}

@(private = "file")
path_emit :: proc(
	p: ^Path2d,
	verb: Path_Verb,
	points: []Point,
	loc: runtime.Source_Code_Location,
) {
	append(&p.verbs, verb, loc)
	append(&p.points, ..points, loc = loc)
	p.version += 1
}

// Starts a new subpath at `to`.
path_move_to :: proc(p: ^Path2d, to: Point, loc := #caller_location) {
	if !point_is_finite(to) {
		return
	}
	path_emit(p, .Move_To, {to}, loc)
	p.has_subpath = true
	p.closed = false
	p.subpath_start = to
	p.current = to
}

// Line to `to`; acts as `path_move_to` without a subpath.
path_line_to :: proc(p: ^Path2d, to: Point, loc := #caller_location) {
	if !point_is_finite(to) {
		return
	}
	if !p.has_subpath {
		path_move_to(p, to, loc)
		return
	}
	// after a close the flattener starts at the subpath start
	p.closed = false
	path_emit(p, .Line_To, {to}, loc)
	p.current = to
}

@(private = "file")
path_ensure_subpath :: proc(
	p: ^Path2d,
	at: Point,
	loc: runtime.Source_Code_Location,
) {
	if !p.has_subpath {
		path_move_to(p, at, loc)
	} else {
		p.closed = false
	}
}

// Quadratic Bézier with control point `cp` ending at `to`.
path_quad_to :: proc(p: ^Path2d, cp, to: Point, loc := #caller_location) {
	if !point_is_finite(cp) || !point_is_finite(to) {
		return
	}
	path_ensure_subpath(p, cp, loc)
	path_emit(p, .Quad_To, {cp, to}, loc)
	p.current = to
}

// Cubic Bézier with control points `cp1`, `cp2` ending at `to`.
path_cubic_to :: proc(
	p: ^Path2d,
	cp1, cp2, to: Point,
	loc := #caller_location,
) {
	if !point_is_finite(cp1) || !point_is_finite(cp2) || !point_is_finite(to) {
		return
	}
	path_ensure_subpath(p, cp1, loc)
	path_emit(p, .Cubic_To, {cp1, cp2, to}, loc)
	p.current = to
}

// Circular arc around `center`, angles in radians from the +x axis. A line
// connects it to the current point if there is a subpath.
path_arc :: proc(
	p: ^Path2d,
	center: Point,
	radius, start_angle, end_angle: f32,
	counterclockwise := false,
	loc := #caller_location,
) {
	path_ellipse(
		p,
		center,
		{radius, radius},
		0,
		start_angle,
		end_angle,
		counterclockwise,
		loc,
	)
}

// Arc of `radius` tangent to the lines (current, p1) and (p1, p2).
// Degenerate cases (coincident points, collinear, zero radius) add a line to
// `p1`. Without a current point it only moves to `p1`, as in HTML.
path_arc_to :: proc(
	p: ^Path2d,
	p1, p2: Point,
	radius: f32,
	loc := #caller_location,
) {
	if !point_is_finite(p1) ||
	   !point_is_finite(p2) ||
	   !is_finite(radius) ||
	   radius < 0 {
		return
	}
	if !p.has_subpath {
		path_move_to(p, p1, loc)
		return
	}
	p.closed = false
	v1 := p.current - p1
	v2 := p2 - p1
	l1 := math.sqrt(v1.x * v1.x + v1.y * v1.y)
	l2 := math.sqrt(v2.x * v2.x + v2.y * v2.y)
	cross := v1.x * v2.y - v1.y * v2.x
	if radius == 0 || l1 == 0 || l2 == 0 || abs(cross) <= 1e-6 * l1 * l2 {
		path_line_to(p, p1, loc)
		return
	}
	u1 := v1 / l1
	u2 := v2 / l2
	half := math.acos(clamp(u1.x * u2.x + u1.y * u2.y, -1, 1)) * 0.5
	dist := radius / math.tan(half)
	t1 := p1 + u1 * dist
	t2 := p1 + u2 * dist
	b := u1 + u2
	b /= math.sqrt(b.x * b.x + b.y * b.y)
	c := p1 + b * (radius / math.sin(half))
	a0 := math.atan2(t1.y - c.y, t1.x - c.x)
	sweep := math.atan2(t2.y - c.y, t2.x - c.x) - a0
	if sweep > math.PI {
		sweep -= math.TAU
	} else if sweep < -math.PI {
		sweep += math.TAU
	}
	path_append_arc(p, c, {radius, radius}, 0, a0, sweep, loc)
}

// Elliptical arc around `center` with `radii`, turned by `rotation` radians.
// Sweeps are normalized as in HTML: a full ellipse when the sweep in the
// given direction is at least a full turn.
path_ellipse :: proc(
	p: ^Path2d,
	center, radii: Point,
	rotation, start_angle, end_angle: f32,
	counterclockwise := false,
	loc := #caller_location,
) {
	if !point_is_finite(center) ||
	   !point_is_finite(radii) ||
	   !is_finite(rotation) ||
	   !is_finite(start_angle) ||
	   !is_finite(end_angle) ||
	   radii.x < 0 ||
	   radii.y < 0 {
		return
	}
	tau := f32(math.TAU)
	sweep := end_angle - start_angle
	if !counterclockwise {
		if sweep >= tau {
			sweep = tau
		} else {
			sweep = math.mod(sweep, tau)
			if sweep < 0 {
				sweep += tau
			}
		}
	} else {
		if sweep <= -tau {
			sweep = -tau
		} else {
			sweep = math.mod(sweep, tau)
			if sweep > 0 {
				sweep -= tau
			}
		}
	}
	path_append_arc(p, center, radii, rotation, start_angle, sweep, loc)
}

// Closed rectangle subpath; a new subpath then starts at its origin.
path_rect :: proc(p: ^Path2d, r: Rect, loc := #caller_location) {
	if !rect_is_finite(r) {
		return
	}
	path_move_to(p, {r.x, r.y}, loc)
	path_line_to(p, {r.x + r.width, r.y}, loc)
	path_line_to(p, {r.x + r.width, r.y + r.height}, loc)
	path_line_to(p, {r.x, r.y + r.height}, loc)
	path_close(p, loc)
}

// Closed rounded rectangle subpath with the same `radius` for all corners,
// clamped to half the smaller side. A negative radius is ignored. A new
// subpath then starts at the origin of `r`.
path_round_rect :: proc(
	p: ^Path2d,
	r: Rect,
	radius: f32,
	loc := #caller_location,
) {
	if !rect_is_finite(r) || !is_finite(radius) || radius < 0 {
		return
	}
	rad := min(radius, 0.5 * min(abs(r.width), abs(r.height)))
	if rad == 0 {
		path_rect(p, r, loc)
		return
	}
	// signs keep the winding direction of negative-size rects
	sx := -rad if r.width < 0 else rad
	sy := -rad if r.height < 0 else rad
	x0, y0 := r.x, r.y
	x1, y1 := r.x + r.width, r.y + r.height

	// quarter ellipse from `a` toward `corner` ending at `b`
	corner_to :: proc(
		p: ^Path2d,
		a, corner, b: Point,
		loc: runtime.Source_Code_Location,
	) {
		K :: 0.5522847498
		path_cubic_to(p, a + (corner - a) * K, b + (corner - b) * K, b, loc)
	}

	path_move_to(p, {x0 + sx, y0}, loc)
	path_line_to(p, {x1 - sx, y0}, loc)
	corner_to(p, {x1 - sx, y0}, {x1, y0}, {x1, y0 + sy}, loc)
	path_line_to(p, {x1, y1 - sy}, loc)
	corner_to(p, {x1, y1 - sy}, {x1, y1}, {x1 - sx, y1}, loc)
	path_line_to(p, {x0 + sx, y1}, loc)
	corner_to(p, {x0 + sx, y1}, {x0, y1}, {x0, y1 - sy}, loc)
	path_line_to(p, {x0, y0 + sy}, loc)
	corner_to(p, {x0, y0 + sy}, {x0, y0}, {x0 + sx, y0}, loc)
	path_close(p, loc)
	path_move_to(p, {x0, y0}, loc)
}

// Closes the current subpath; the next one starts at its start point.
path_close :: proc(p: ^Path2d, loc := #caller_location) {
	if !p.has_subpath || p.closed {
		return
	}
	path_emit(p, .Close, {}, loc)
	p.current = p.subpath_start
	p.closed = true
}

// Appends `other` transformed by `t`; `other` may be `p`. Nothing is added
// if a transformed point is not finite.
path_add_path :: proc(
	p, other: ^Path2d,
	t := TRANSFORM_IDENTITY,
	loc := #caller_location,
) {
	if !transform_is_finite(t) || len(other.verbs) == 0 {
		return
	}
	verbs, points := len(other.verbs), len(other.points)
	closed := other.closed
	start := transform_apply(t, other.subpath_start)
	current := transform_apply(t, other.current)
	if !point_is_finite(start) || !point_is_finite(current) {
		return
	}
	for point in other.points {
		if !point_is_finite(transform_apply(t, point)) {
			return
		}
	}
	// indexed: appending may move the buffers of `other` if it is `p`
	for i in 0 ..< verbs {
		verb := other.verbs[i]
		append(&p.verbs, verb, loc)
	}
	for i in 0 ..< points {
		point := transform_apply(t, other.points[i])
		append(&p.points, point, loc)
	}
	p.version += 1
	p.has_subpath = true
	p.closed = closed
	p.subpath_start = start
	p.current = current
}

// Center-parameterized elliptical arc.
Path_Arc :: struct {
	center, radii:                Point,
	rotation, start_angle, sweep: f32,
	end_point:                    Point,
}

// Appends an SVG elliptical arc as cubic segments from the current point,
// without a line to the arc start, ending exactly at `arc.end_point`.
@(private)
path_append_svg_arc :: proc(
	p: ^Path2d,
	arc: Path_Arc,
	loc := #caller_location,
) {
	if arc.sweep == 0 ||
	   !point_is_finite(arc.center) ||
	   !point_is_finite(arc.radii) ||
	   !point_is_finite(arc.end_point) ||
	   !is_finite(arc.rotation) ||
	   !is_finite(arc.start_angle) ||
	   !is_finite(arc.sweep) {
		return
	}
	path_append_arc_cubics(p, arc, true, loc)
}

// Appends an elliptical arc, connected to the current subpath by a line.
@(private = "file")
path_append_arc :: proc(
	p: ^Path2d,
	center, radii: Point,
	rotation, start_angle, sweep: f32,
	loc: runtime.Source_Code_Location,
) {
	cr, sr := math.cos(f64(rotation)), math.sin(f64(rotation))
	x0 := math.cos(f64(start_angle)) * f64(radii.x)
	y0 := math.sin(f64(start_angle)) * f64(radii.y)
	start := Point {
		f32(f64(center.x) + x0 * cr - y0 * sr),
		f32(f64(center.y) + x0 * sr + y0 * cr),
	}
	path_line_to(p, start, loc)
	if sweep == 0 {
		return
	}
	full := f64(abs(sweep)) >= math.TAU - 1e-6
	arc := Path_Arc{center, radii, rotation, start_angle, sweep, start}
	path_append_arc_cubics(p, arc, full, loc)
}

@(private = "file")
path_append_arc_cubics :: proc(
	p: ^Path2d,
	arc: Path_Arc,
	snap_end: bool,
	loc: runtime.Source_Code_Location,
) {
	cr, sr := math.cos(f64(arc.rotation)), math.sin(f64(arc.rotation))
	on_ellipse :: proc(arc: Path_Arc, cr, sr, ux, uy: f64) -> Point {
		x := ux * f64(arc.radii.x)
		y := uy * f64(arc.radii.y)
		return {
			f32(f64(arc.center.x) + x * cr - y * sr),
			f32(f64(arc.center.y) + x * sr + y * cr),
		}
	}

	n := max(int(math.ceil(abs(f64(arc.sweep)) / (math.PI / 2) - 1e-4)), 1)
	step := f64(arc.sweep) / f64(n)
	k := 4.0 / 3.0 * math.tan(step / 4)
	a0 := f64(arc.start_angle)
	for i in 0 ..< n {
		s0 := a0 + step * f64(i)
		s1 := s0 + step
		c0, n0 := math.cos(s0), math.sin(s0)
		c1, n1 := math.cos(s1), math.sin(s1)
		end := arc.end_point
		if !(snap_end && i == n - 1) {
			end = on_ellipse(arc, cr, sr, c1, n1)
		}
		path_cubic_to(
			p,
			on_ellipse(arc, cr, sr, c0 - k * n0, n0 + k * c0),
			on_ellipse(arc, cr, sr, c1 + k * n1, n1 - k * c1),
			end,
			loc,
		)
	}
}
