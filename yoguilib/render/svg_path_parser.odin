// W3C SVG path data strings. Parsing allocates only what the path needs.
package render

import "base:runtime"
import "core:math"

// Why `path_add_svg` stopped.
Svg_Error :: enum {
	None,
	// The data does not start with a move command.
	Missing_Move,
	Unknown_Command,
	// A missing or malformed number or flag, or one out of range.
	Bad_Argument,
}

// Appends the commands of the SVG path data `d`. Stops at the first error,
// keeping what was added.
path_add_svg :: proc(
	p: ^Path2d,
	d: string,
	loc := #caller_location,
) -> Svg_Error {
	s := Svg_Parser {
		path = p,
		src  = d,
		loc  = loc,
	}
	svg_skip_space(&s)
	for s.pos < len(s.src) {
		cmd := s.src[s.pos]
		if !s.moved && cmd != 'M' && cmd != 'm' {
			return .Missing_Move
		}
		s.pos += 1
		if err := svg_command(&s, cmd); err != .None {
			return err
		}
		svg_skip_space(&s)
	}
	return .None
}

// A path of the SVG path data `d`, see `path_add_svg`. Destroy it even after
// an error.
path_from_svg :: proc(
	d: string,
	allocator := context.allocator,
	loc := #caller_location,
) -> (
	p: Path2d,
	err: Svg_Error,
) {
	path_init(&p, allocator, loc)
	err = path_add_svg(&p, d, loc)
	return
}

@(private = "file")
Svg_Parser :: struct {
	path:          ^Path2d,
	src:           string,
	pos:           int,
	loc:           runtime.Source_Code_Location,
	cur, start:    Point,
	moved:         bool,
	prev_cmd:      u8,
	last_cubic_cp: Point,
	last_quad_cp:  Point,
}

@(private = "file")
svg_skip_space :: proc(s: ^Svg_Parser) {
	for s.pos < len(s.src) {
		switch s.src[s.pos] {
		case ' ', '\t', '\n', '\r', '\f':
			s.pos += 1
		case:
			return
		}
	}
}

// Skips space and at most one comma; true if there was a comma.
@(private = "file")
svg_skip_comma :: proc(s: ^Svg_Parser) -> bool {
	svg_skip_space(s)
	if s.pos < len(s.src) && s.src[s.pos] == ',' {
		s.pos += 1
		svg_skip_space(s)
		return true
	}
	return false
}

@(private = "file")
svg_digit :: proc(s: ^Svg_Parser) -> (digit: int, ok: bool) {
	if s.pos < len(s.src) && s.src[s.pos] >= '0' && s.src[s.pos] <= '9' {
		return int(s.src[s.pos] - '0'), true
	}
	return 0, false
}

@(private = "file")
svg_peek :: proc(s: ^Svg_Parser) -> u8 {
	return s.src[s.pos] if s.pos < len(s.src) else 0
}

// True if a negative sign was read.
@(private = "file")
svg_sign :: proc(s: ^Svg_Parser) -> bool {
	switch svg_peek(s) {
	case '-':
		s.pos += 1
		return true
	case '+':
		s.pos += 1
	}
	return false
}

@(private = "file")
svg_number :: proc(s: ^Svg_Parser) -> (value: f32, ok: bool) {
	MAX_MANTISSA :: 1_000_000_000_000_000_000
	negative := svg_sign(s)
	mantissa: u64
	exponent := 0
	digits := false
	for d in svg_digit(s) {
		digits = true
		if mantissa <= MAX_MANTISSA {
			mantissa = mantissa * 10 + u64(d)
		} else {
			exponent += 1
		}
		s.pos += 1
	}
	if svg_peek(s) == '.' {
		s.pos += 1
		for d in svg_digit(s) {
			digits = true
			if mantissa <= MAX_MANTISSA {
				mantissa = mantissa * 10 + u64(d)
				exponent -= 1
			}
			s.pos += 1
		}
	}
	if !digits {
		return
	}
	if c := svg_peek(s); c == 'e' || c == 'E' {
		s.pos += 1
		negative_exponent := svg_sign(s)
		e := svg_digit(s) or_return
		value_exponent := 0
		for {
			if value_exponent < 100_000 {
				value_exponent = value_exponent * 10 + e
			}
			s.pos += 1
			e = svg_digit(s) or_break
		}
		exponent += -value_exponent if negative_exponent else value_exponent
	}
	return svg_float(negative, mantissa, exponent)
}

@(private = "file")
svg_pow10 :: proc(e: int) -> f64 {
	result, base := 1.0, 10.0
	for n := e; n > 0; {
		if n & 1 != 0 {
			result *= base
		}
		n >>= 1
		if n > 0 {
			base *= base
		}
	}
	return result
}

@(private = "file")
svg_float :: proc(
	negative: bool,
	mantissa: u64,
	exponent: int,
) -> (
	f32,
	bool,
) {
	if mantissa == 0 {
		return 0, true
	}
	if exponent > 308 {
		return 0, false
	}
	value := f64(mantissa)
	switch {
	case exponent < -340:
		value = 0
	case exponent > 0:
		value *= svg_pow10(exponent)
	case exponent < -308:
		value = value / svg_pow10(300) / svg_pow10(-exponent - 300)
	case exponent < 0:
		value /= svg_pow10(-exponent)
	}
	result := f32(-value if negative else value)
	return result, is_finite(result)
}

// A coordinate pair.
@(private = "file")
svg_point :: proc(s: ^Svg_Parser) -> (p: Point, ok: bool) {
	p.x = svg_number(s) or_return
	svg_skip_comma(s)
	p.y = svg_number(s) or_return
	return p, true
}

@(private = "file")
svg_flag :: proc(s: ^Svg_Parser) -> (flag, ok: bool) {
	c := svg_peek(s)
	if c != '0' && c != '1' {
		return false, false
	}
	s.pos += 1
	return c == '1', true
}

// True if another group of arguments follows.
@(private = "file")
svg_more :: proc(s: ^Svg_Parser, first: bool) -> bool {
	if first {
		svg_skip_space(s)
		return true
	}
	if svg_skip_comma(s) {
		return true
	}
	c := svg_peek(s)
	return c >= '0' && c <= '9' || c == '+' || c == '-' || c == '.'
}

// `count` points separated by optional commas.
@(private = "file")
svg_points :: proc(s: ^Svg_Parser, points: []Point) -> bool {
	for &p, i in points {
		if i > 0 {
			svg_skip_comma(s)
		}
		p = svg_point(s) or_return
	}
	return true
}

// Remembers a finite point in `dst`.
@(private = "file")
svg_keep :: proc(dst: ^Point, p: Point) {
	if point_is_finite(p) {
		dst^ = p
	}
}

// Parses the arguments of `cmd` and adds its segments.
@(private = "file")
svg_command :: proc(s: ^Svg_Parser, cmd: u8) -> Svg_Error {
	upper := cmd &~ 0x20
	relative := cmd != upper
	switch upper {
	case 'Z':
		path_close(s.path, s.loc)
		s.cur = s.start
		s.prev_cmd = cmd
		return .None
	case 'M', 'L', 'H', 'V', 'C', 'S', 'Q', 'T', 'A':
	case:
		return .Unknown_Command
	}
	for first := true; svg_more(s, first); first = false {
		// the first move is absolute even if written as `m`
		base := s.cur if relative && s.moved else Point{}
		prev := s.prev_cmd &~ 0x20
		s.prev_cmd = cmd
		end: Point
		switch upper {
		case 'M', 'L':
			p, ok := svg_point(s)
			if !ok {
				return .Bad_Argument
			}
			end = base + p
			if upper == 'M' && first {
				path_move_to(s.path, end, s.loc)
				svg_keep(&s.start, end)
				s.moved = true
			} else {
				path_line_to(s.path, end, s.loc)
				// pairs after a move are lines
				s.prev_cmd = 'l' if relative else 'L'
			}
		case 'H', 'V':
			v, ok := svg_number(s)
			if !ok {
				return .Bad_Argument
			}
			end = s.cur
			if upper == 'H' {
				end.x = base.x + v
			} else {
				end.y = base.y + v
			}
			path_line_to(s.path, end, s.loc)
		case 'C', 'S':
			p: [3]Point
			n := 3 if upper == 'C' else 2
			if !svg_points(s, p[3 - n:]) {
				return .Bad_Argument
			}
			cp1 := base + p[0]
			if upper == 'S' {
				reflect := prev == 'C' || prev == 'S'
				cp1 = 2 * s.cur - s.last_cubic_cp if reflect else s.cur
			}
			cp2 := base + p[1]
			end = base + p[2]
			path_cubic_to(s.path, cp1, cp2, end, s.loc)
			svg_keep(&s.last_cubic_cp, cp2)
		case 'Q', 'T':
			p: [2]Point
			n := 2 if upper == 'Q' else 1
			if !svg_points(s, p[2 - n:]) {
				return .Bad_Argument
			}
			cp := base + p[0]
			if upper == 'T' {
				reflect := prev == 'Q' || prev == 'T'
				cp = 2 * s.cur - s.last_quad_cp if reflect else s.cur
			}
			end = base + p[1]
			path_quad_to(s.path, cp, end, s.loc)
			svg_keep(&s.last_quad_cp, cp)
		case 'A':
			arc, ok := svg_arc_args(s)
			if !ok {
				return .Bad_Argument
			}
			arc.end = base + arc.end
			end = arc.end
			svg_emit_arc(s, arc)
		}
		svg_keep(&s.cur, end)
	}
	return .None
}

@(private = "file")
Svg_Arc :: struct {
	rx, ry, rotation_degrees: f32,
	large_arc, sweep:         bool,
	end:                      Point,
}

@(private = "file")
svg_arc_args :: proc(s: ^Svg_Parser) -> (a: Svg_Arc, ok: bool) {
	a.rx = svg_number(s) or_return
	svg_skip_comma(s)
	a.ry = svg_number(s) or_return
	svg_skip_comma(s)
	a.rotation_degrees = svg_number(s) or_return
	svg_skip_comma(s)
	a.large_arc = svg_flag(s) or_return
	svg_skip_comma(s)
	a.sweep = svg_flag(s) or_return
	svg_skip_comma(s)
	a.end = svg_point(s) or_return
	return a, true
}

// Endpoint to center parameterization (SVG implementation notes).
@(private = "file")
svg_emit_arc :: proc(s: ^Svg_Parser, a: Svg_Arc) {
	if a.end == s.cur {
		return
	}
	if a.rx == 0 || a.ry == 0 {
		path_line_to(s.path, a.end, s.loc)
		return
	}
	rx, ry := abs(f64(a.rx)), abs(f64(a.ry))
	phi := f64(a.rotation_degrees) * (math.PI / 180)
	cos_phi, sin_phi := math.cos(phi), math.sin(phi)
	dx2 := (f64(s.cur.x) - f64(a.end.x)) * 0.5
	dy2 := (f64(s.cur.y) - f64(a.end.y)) * 0.5
	x1 := cos_phi * dx2 + sin_phi * dy2
	y1 := -sin_phi * dx2 + cos_phi * dy2
	lambda := x1 * x1 / (rx * rx) + y1 * y1 / (ry * ry)
	if lambda > 1 {
		k := math.sqrt(lambda)
		rx *= k
		ry *= k
	}
	rx2, ry2 := rx * rx, ry * ry
	den := rx2 * y1 * y1 + ry2 * x1 * x1
	radicand: f64
	if den > 0 {
		radicand = max((rx2 * ry2 - den) / den, 0)
	}
	coefficient := math.sqrt(radicand)
	if a.large_arc == a.sweep {
		coefficient = -coefficient
	}
	cxp := coefficient * (rx * y1 / ry)
	cyp := coefficient * -(ry * x1 / rx)
	cx := cos_phi * cxp - sin_phi * cyp + (f64(s.cur.x) + f64(a.end.x)) * 0.5
	cy := sin_phi * cxp + cos_phi * cyp + (f64(s.cur.y) + f64(a.end.y)) * 0.5
	ux, uy := (x1 - cxp) / rx, (y1 - cyp) / ry
	vx, vy := (-x1 - cxp) / rx, (-y1 - cyp) / ry
	theta := math.atan2(uy, ux)
	delta := math.atan2(ux * vy - uy * vx, ux * vx + uy * vy)
	if !a.sweep && delta > 0 {
		delta -= math.TAU
	} else if a.sweep && delta < 0 {
		delta += math.TAU
	}
	arc := Path_Arc {
		center      = {f32(cx), f32(cy)},
		radii       = {f32(rx), f32(ry)},
		rotation    = f32(phi),
		start_angle = f32(theta),
		sweep       = f32(delta),
		end_point   = a.end,
	}
	path_append_svg_arc(s.path, arc, s.loc)
}
