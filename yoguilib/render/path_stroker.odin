// Stroke triangles of flattened contours (CPU, path space): (x, y) float
// pairs, 3 vertices per triangle. Triangles may overlap; the canvas draws
// each pixel once with the stencil.
package render

import "core:math"

Stroke_Params :: struct {
	width:       f32,
	cap:         Line_Cap,
	join:        Line_Join,
	// 0 stands for `DEFAULT_MITER_LIMIT`.
	miter_limit: f32,
	// Solid by default.
	dash:        Line_Dash,
	dash_offset: f32,
	// Of round caps and joins; 0 stands for 0.25.
	tolerance:   f32,
}

// Upper bound of dashes per `contours_apply_dash` before dashing is skipped.
MAX_DASHES :: 100_000

@(private = "file")
EPS :: 1e-6
@(private = "file")
MAX_FAN_SEGMENTS :: 256

// Appends the stroke triangles of all contours of `c` to `tris`. A width
// which is not positive and finite draws nothing. A dashed `p` writes its
// dash contours into `dash_scratch` (overwritten; passed so that the caller
// keeps its capacity).
contours_stroke :: proc(
	c: ^Contours,
	p: Stroke_Params,
	tris: ^[dynamic]f32,
	dash_scratch: ^Contours,
) {
	if !is_finite(p.width) || p.width <= 0 {
		return
	}
	tolerance := p.tolerance if p.tolerance != 0 else 0.25
	if !is_finite(tolerance) || tolerance <= 1e-4 {
		tolerance = 1e-4
	}
	miter := p.miter_limit if p.miter_limit != 0 else DEFAULT_MITER_LIMIT
	s := Stroker {
		tris        = tris,
		hw          = p.width * 0.5,
		cap         = p.cap,
		join        = p.join,
		miter_limit = miter,
		tolerance   = tolerance,
	}
	source := c
	if dash_is_active(p.dash) {
		contours_apply_dash(c, p.dash, p.dash_offset, dash_scratch)
		source = dash_scratch
	}
	for info in source.infos {
		if info.count > 0 {
			pts := source.points[info.start:][:info.count]
			stroker_contour(&s, pts, info.closed)
		}
	}
}

// Splits the contours of `c` into open contours along their arc length by the
// dashes of `dash`, starting `offset` into its period, and writes them to
// `dst` (cleared first; not `c`). A closed contour is dashed across its
// closing segment; its first and last dash are merged when both touch the
// seam. A zero-length dash gives a contour of one point. A solid `dash`, or
// one producing more than `MAX_DASHES`, copies `c`.
contours_apply_dash :: proc(
	c: ^Contours,
	dash: Line_Dash,
	offset: f32,
	dst: ^Contours,
) {
	assert(c != dst)
	contours_clear(dst)
	if !dash_is_active(dash) || dash_is_excessive(c, dash) {
		append(&dst.points, ..c.points[:])
		append(&dst.infos, ..c.infos[:])
		return
	}
	pattern := dash_phase(dash, offset)
	for info in c.infos {
		pts := c.points[info.start:][:info.count]
		dash_contour(pts, info.closed, &pattern, dst)
	}
}

// `Line_Dash` validates its segments; only the period sum can overflow.
@(private = "file")
dash_is_active :: proc(dash: Line_Dash) -> bool {
	return !line_dash_is_solid(dash) && is_finite(dash.period)
}

@(private = "file")
point_distance :: proc(a, b: Point) -> f32 {
	d := b - a
	return math.sqrt(d.x * d.x + d.y * d.y)
}

@(private = "file")
dash_is_excessive :: proc(c: ^Contours, dash: Line_Dash) -> bool {
	total: f32
	for info in c.infos {
		pts := c.points[info.start:][:info.count]
		for i in 1 ..< len(pts) {
			total += point_distance(pts[i - 1], pts[i])
		}
		if info.closed && len(pts) > 1 {
			total += point_distance(pts[len(pts) - 1], pts[0])
		}
	}
	n := total / dash.period * f32(dash.count)
	return !is_finite(n) || n > MAX_DASHES
}

// Dash pattern and where its phase starts.
@(private = "file")
Dash_Phase :: struct {
	dash:       Line_Dash,
	start:      int,
	start_left: f32,
}

@(private = "file")
dash_phase :: proc(dash: Line_Dash, offset: f32) -> (d: Dash_Phase) {
	d.dash = dash
	phase := math.mod(offset, dash.period) if is_finite(offset) else 0
	if phase < 0 {
		phase += dash.period
	}
	if phase >= dash.period {
		phase = 0
	}
	for phase > 0 && phase >= d.dash.segments[d.start] {
		phase -= d.dash.segments[d.start]
		d.start = (d.start + 1) % int(dash.count)
	}
	d.start_left = d.dash.segments[d.start] - phase
	return
}

// Builds the dash contours of one contour.
@(private = "file")
Dash_Writer :: struct {
	dst:         ^Contours,
	open:        bool,
	start:       int,
	// Counts of `dst` before this contour.
	first_info:  int,
	first_point: int,
	// The contour starts inside a dash.
	started_on:  bool,
	// Dash and gap boundaries crossed so far.
	toggles:     int,
}

@(private = "file")
dash_writer_start :: proc(w: ^Dash_Writer, p: Point) {
	w.open = true
	w.start = len(w.dst.points)
	append(&w.dst.points, p)
}

@(private = "file")
dash_writer_add :: proc(w: ^Dash_Writer, p: Point) {
	if w.dst.points[len(w.dst.points) - 1] != p {
		append(&w.dst.points, p)
	}
}

// Ends the open dash and returns its info.
@(private = "file")
dash_writer_end :: proc(w: ^Dash_Writer) -> Contour_Info {
	w.open = false
	return {w.start, len(w.dst.points) - w.start, false}
}

@(private = "file")
dash_writer_discard :: proc(w: ^Dash_Writer) {
	w.open = false
	resize(&w.dst.points, w.start)
}

// Ends the contour `pts` whose last dash is still open: a contour which never
// toggled is kept whole, a closed one which started "on" merges its last dash
// into the first, and a last dash of one point is dropped.
@(private = "file")
dash_writer_finish :: proc(w: ^Dash_Writer, pts: []Point, closed: bool) {
	switch {
	case w.toggles == 0:
		dash_writer_discard(w)
		append(&w.dst.points, ..pts)
		info := Contour_Info{w.first_point, len(pts), closed}
		append(&w.dst.infos, info)
	case closed && w.started_on:
		first := w.dst.infos[w.first_info]
		for k in first.start + 1 ..< first.start + first.count {
			p := w.dst.points[k]
			dash_writer_add(w, p)
		}
		w.dst.infos[w.first_info] = dash_writer_end(w)
	case len(w.dst.points) - w.start > 1:
		info := dash_writer_end(w)
		append(&w.dst.infos, info)
	case:
		// a dash starting exactly at the seam (rounding) has no length
		dash_writer_discard(w)
	}
}

@(private = "file")
dash_contour :: proc(
	pts: []Point,
	closed: bool,
	pattern: ^Dash_Phase,
	dst: ^Contours,
) {
	w := Dash_Writer {
		dst         = dst,
		first_info  = len(dst.infos),
		first_point = len(dst.points),
		started_on  = pattern.start % 2 == 0,
	}
	index := pattern.start
	left := pattern.start_left
	if w.started_on {
		dash_writer_start(&w, pts[0])
	}
	segments := len(pts) if closed else len(pts) - 1
	for i in 0 ..< segments {
		a := pts[i]
		b := pts[(i + 1) % len(pts)]
		length := point_distance(a, b)
		pos: f32
		for left <= length - pos {
			pos += left
			at := a + (b - a) * (pos / length if length > 0 else 1)
			if index % 2 == 0 {
				dash_writer_add(&w, at)
				info := dash_writer_end(&w)
				append(&dst.infos, info)
			} else if !closed && i + 1 == segments && pos >= length {
				// dashes only start before the end of an open contour
				return
			} else {
				dash_writer_start(&w, at)
			}
			index = (index + 1) % int(pattern.dash.count)
			left = pattern.dash.segments[index]
			w.toggles += 1
		}
		left -= length - pos
		if w.open {
			dash_writer_add(&w, b)
		}
	}
	if w.open {
		dash_writer_finish(&w, pts, closed)
	}
}

@(private = "file")
Stroker :: struct {
	tris:        ^[dynamic]f32,
	hw:          f32,
	cap:         Line_Cap,
	join:        Line_Join,
	miter_limit: f32,
	tolerance:   f32,
}

@(private = "file")
stroker_contour :: proc(s: ^Stroker, pts: []Point, closed: bool) {
	have := false
	first_start, first_dir, prev_dir, last_end: Point
	segments := len(pts) if closed else len(pts) - 1
	for i in 0 ..< segments {
		a := pts[i]
		b := pts[(i + 1) % len(pts)]
		length := point_distance(a, b)
		if !(length > EPS) {
			continue
		}
		d := (b - a) / length
		n := Point{-d.y, d.x} * s.hw
		stroker_quad(s, a + n, b + n, b - n, a - n)
		if have {
			stroker_join(s, a, prev_dir, d)
		} else {
			first_start, first_dir = a, d
			have = true
		}
		prev_dir = d
		last_end = b
	}
	switch {
	case !have:
		stroker_dot(s, pts[0])
	case closed:
		stroker_join(s, first_start, prev_dir, first_dir)
	case:
		stroker_cap(s, first_start, -first_dir)
		stroker_cap(s, last_end, prev_dir)
	}
}

// Join at `p` from the incoming direction `d0` to the outgoing `d1`.
@(private = "file")
stroker_join :: proc(s: ^Stroker, p, d0, d1: Point) {
	cross := d0.x * d1.y - d0.y * d1.x
	dot := d0.x * d1.x + d0.y * d1.y
	if abs(cross) < EPS && dot > 0 {
		return
	}
	// signed turn angle; a reversal sweeps through d0 (beyond p)
	theta := f32(math.PI) if abs(cross) < EPS else math.atan2(cross, dot)
	side := -s.hw if theta > 0 else s.hw
	o0 := Point{-d0.y, d0.x} * side
	o1 := Point{-d1.y, d1.x} * side
	switch s.join {
	case .Bevel:
		stroker_tri(s, p, p + o0, p + o1)
	case .Miter:
		stroker_tri(s, p, p + o0, p + o1)
		stroker_miter_tip(s, p, o0, o1, theta)
	case .Round:
		stroker_fan(s, p, o0, theta)
	}
}

@(private = "file")
stroker_miter_tip :: proc(s: ^Stroker, p, o0, o1: Point, theta: f32) {
	// 1/sin(interior/2) == 1/cos(theta/2)
	c := math.cos(abs(theta) * 0.5)
	if !(c > EPS) || 1 / c > s.miter_limit {
		return
	}
	m := o0 + o1
	length := math.sqrt(m.x * m.x + m.y * m.y)
	if !(length > EPS) {
		return
	}
	stroker_tri(s, p + o0, p + m * (s.hw / c / length), p + o1)
}

@(private = "file")
stroker_cap :: proc(s: ^Stroker, e, d: Point) {
	n := Point{-d.y, d.x} * s.hw
	switch s.cap {
	case .Butt:
	case .Square:
		ext := d * s.hw
		stroker_quad(s, e + n, e + n + ext, e - n + ext, e - n)
	case .Round:
		// from +n rotating through d to -n
		stroker_fan(s, e, n, -math.PI)
	}
}

// Zero-length contour: a dot (round) or an axis-aligned square.
@(private = "file")
stroker_dot :: proc(s: ^Stroker, p: Point) {
	hw := s.hw
	switch s.cap {
	case .Butt:
	case .Square:
		stroker_quad(
			s,
			p + {-hw, -hw},
			p + {hw, -hw},
			p + {hw, hw},
			p + {-hw, hw},
		)
	case .Round:
		stroker_fan(s, p, {hw, 0}, math.TAU)
	}
}

// Fan around `c` from offset `o0` rotating by the signed `angle`.
@(private = "file")
stroker_fan :: proc(s: ^Stroker, c, o0: Point, angle: f32) {
	step := 2 * math.acos(clamp(1 - s.tolerance / s.hw, -1, 1))
	count := math.ceil(abs(angle) / step)
	n := MAX_FAN_SEGMENTS
	if is_finite(count) && count <= MAX_FAN_SEGMENTS {
		n = max(int(count), 1)
	}
	prev := c + o0
	for k in 1 ..= n {
		t := angle * f32(k) / f32(n)
		cs, sn := math.cos(t), math.sin(t)
		cur := c + {o0.x * cs - o0.y * sn, o0.x * sn + o0.y * cs}
		stroker_tri(s, c, prev, cur)
		prev = cur
	}
}

@(private = "file")
stroker_tri :: proc(s: ^Stroker, a, b, c: Point) {
	append(s.tris, a.x, a.y, b.x, b.y, c.x, c.y)
}

// Quad `a b c d` in winding order as 2 triangles.
@(private = "file")
stroker_quad :: proc(s: ^Stroker, a, b, c, d: Point) {
	stroker_tri(s, a, b, c)
	stroker_tri(s, a, c, d)
}
