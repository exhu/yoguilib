// Values of the canvas: transforms, line styles, paints, shadows and text
// settings. No GL, no allocation.
package render

import "core:math"

// Affine 2D transform `[a c e; b d f]` (as DOMMatrix), which maps `(x, y)`
// to `(a*x + c*y + e, b*x + d*y + f)`. The zero value is not the identity:
// use `TRANSFORM_IDENTITY`.
Transform2d :: struct {
	a, b, c, d, e, f: f32,
}

TRANSFORM_IDENTITY :: Transform2d{1, 0, 0, 1, 0, 0}

transform_translation :: proc(offset: Point) -> Transform2d {
	return {1, 0, 0, 1, offset.x, offset.y}
}

// Rotation by `radians`, clockwise with y down.
transform_rotation :: proc(radians: f32) -> Transform2d {
	cs, sn := math.cos(radians), math.sin(radians)
	return {cs, sn, -sn, cs, 0, 0}
}

// Scaling per axis; negative factors mirror.
transform_scaling :: proc(factor: Point) -> Transform2d {
	return {factor.x, 0, 0, factor.y, 0, 0}
}

// `l * r`: `r` is applied first, then `l`.
transform_mul :: proc(l, r: Transform2d) -> Transform2d {
	return {
		l.a * r.a + l.c * r.b,
		l.b * r.a + l.d * r.b,
		l.a * r.c + l.c * r.d,
		l.b * r.c + l.d * r.d,
		l.a * r.e + l.c * r.f + l.e,
		l.b * r.e + l.d * r.f + l.f,
	}
}

transform_apply :: proc(t: Transform2d, p: Point) -> Point {
	return {t.a * p.x + t.c * p.y + t.e, t.b * p.x + t.d * p.y + t.f}
}

transform_determinant :: proc(t: Transform2d) -> f32 {
	return t.a * t.d - t.b * t.c
}

transform_is_finite :: proc(t: Transform2d) -> bool {
	return(
		is_finite(t.a) &&
		is_finite(t.b) &&
		is_finite(t.c) &&
		is_finite(t.d) &&
		is_finite(t.e) &&
		is_finite(t.f) \
	)
}

// The determinant is finite and its magnitude at least 1e-12, and the
// translation is finite.
transform_is_invertible :: proc(t: Transform2d) -> bool {
	det := transform_determinant(t)
	return(
		is_finite(det) &&
		is_finite(t.e) &&
		is_finite(t.f) &&
		abs(det) >= 1e-12 \
	)
}

// The identity for a singular transform.
transform_inverse :: proc(t: Transform2d) -> Transform2d {
	if !transform_is_invertible(t) {
		return TRANSFORM_IDENTITY
	}
	inv := 1 / transform_determinant(t)
	return {
		t.d * inv,
		-t.b * inv,
		-t.c * inv,
		t.a * inv,
		(t.c * t.f - t.d * t.e) * inv,
		(t.b * t.e - t.a * t.f) * inv,
	}
}

// Largest stretch factor (singular value) of the linear part.
transform_max_scale :: proc(t: Transform2d) -> f32 {
	s := t.a * t.a + t.b * t.b + t.c * t.c + t.d * t.d
	det := transform_determinant(t)
	disc := max(s * s - 4 * det * det, 0)
	return math.sqrt((s + math.sqrt(disc)) * 0.5)
}

Line_Cap :: enum {
	Butt,
	Round,
	Square,
}

Line_Join :: enum {
	Miter,
	Round,
	Bevel,
}

DEFAULT_MITER_LIMIT :: 10

Fill_Rule :: enum {
	Non_Zero,
	Even_Odd,
}

// Capacity of the normalized segment list of a dash.
MAX_DASH_SEGMENTS :: 32

// Alternating dash and gap lengths; the zero value is solid. Build it with
// `line_dash_from_segments`.
Line_Dash :: struct {
	segments: [MAX_DASH_SEGMENTS]f32,
	// An even number of used `segments`.
	count:    int,
	// Their sum.
	period:   f32,
}

// An odd number of lengths is doubled. A negative or non-finite value gives a
// solid dash, and so (unlike HTML, which has no limit) do more than
// `MAX_DASH_SEGMENTS` normalized segments.
line_dash_from_segments :: proc(src: []f32) -> (dash: Line_Dash) {
	for v in src {
		if !is_finite(v) || v < 0 {
			return
		}
	}
	count := len(src) * 2 if len(src) % 2 == 1 else len(src)
	if count > MAX_DASH_SEGMENTS {
		return
	}
	sum: f32
	for i in 0 ..< count {
		dash.segments[i] = src[i % len(src)]
		sum += dash.segments[i]
	}
	if !is_finite(sum) {
		return {}
	}
	dash.count = count
	dash.period = sum
	return
}

line_dash_is_solid :: proc(dash: Line_Dash) -> bool {
	return dash.count == 0 || dash.period <= 0
}

// Color stop at `offset` in [0, 1].
Gradient_Stop :: struct {
	offset: f32,
	color:  Color,
}

// Maximum number of stops of a gradient, as in the shader.
MAX_GRADIENT_STOPS :: 8

// Color stops sorted by offset.
Gradient_Stops :: struct {
	items: [MAX_GRADIENT_STOPS]Gradient_Stop,
	count: int,
}

// Inserts a stop; equal offsets keep their order. The offset is clamped to
// [0, 1]; non-finite offsets and stops beyond the capacity are ignored.
gradient_stops_add :: proc(s: ^Gradient_Stops, offset: f32, color: Color) {
	if !is_finite(offset) || s.count >= MAX_GRADIENT_STOPS {
		return
	}
	at := clamp(offset, 0, 1)
	pos := s.count
	for pos > 0 && s.items[pos - 1].offset > at {
		s.items[pos] = s.items[pos - 1]
		pos -= 1
	}
	s.items[pos] = {at, color}
	s.count += 1
}

Linear_Gradient :: struct {
	p0, p1: Point,
	stops:  Gradient_Stops,
}

// Between the circles (`c0`, `r0`) and (`c1`, `r1`). A negative radius draws
// nothing.
Radial_Gradient :: struct {
	c0:    Point,
	r0:    f32,
	c1:    Point,
	r1:    f32,
	stops: Gradient_Stops,
}

// How a pattern repeats outside its tile.
Pattern_Repeat :: enum {
	// In both directions.
	Repeat,
	// Horizontally; transparent above and below the tile.
	Repeat_X,
	// Vertically; transparent beside the tile.
	Repeat_Y,
	// The tile once; transparent outside.
	No_Repeat,
}

// Repeating image paint.
Pattern :: struct {
	// Borrowed; nil or destroyed draws nothing.
	texture:   ^Texture,
	repeat:    Pattern_Repeat,
	// Pattern pixels to user space; the zero value is the identity.
	transform: Transform2d,
	// Straight-alpha; the zero value is white.
	tint:      Color,
}

pattern_transform :: proc(p: Pattern) -> Transform2d {
	return p.transform if p.transform != {} else TRANSFORM_IDENTITY
}

pattern_tint :: proc(p: Pattern) -> Color {
	return p.tint if p.tint != {} else WHITE
}

// Paint of fills and strokes; nil is opaque black.
Fill_Style :: union {
	Color,
	Linear_Gradient,
	Radial_Gradient,
	Pattern,
}

// Strokes take the same paints.
Stroke_Style :: Fill_Style

// Drop shadow of canvas drawing: the coverage of the shape, blurred with a
// Gaussian of standard deviation `blur / 2`, tinted with `color` and drawn at
// `offset` (not transformed) under the shape. The zero value is none.
Shadow :: struct {
	offset: Point,
	// In logic units, >= 0. The sigma is clamped to
	// `MAX_SHADOW_SIGMA_PX` device pixels; big blurs run at a lower
	// resolution, see `shadow_blur_from_sigma_px`.
	blur:   f32,
	color:  Color,
}

// Largest Gaussian standard deviation of a shadow, in device pixels.
MAX_SHADOW_SIGMA_PX :: 64

shadow_is_visible :: proc(s: Shadow) -> bool {
	return s.color.a > 0 && (s.blur > 0 || s.offset != {})
}

// A shadow mask is drawn and blurred at `1 / downsample` of the device
// resolution, with the sigma in those pixels.
Shadow_Blur :: struct {
	sigma:      f32,
	downsample: int,
}

// For a sigma of `sigma_px` device pixels: clamped to `MAX_SHADOW_SIGMA_PX`,
// at 1/2 resolution over half of it and at 1/4 over it.
shadow_blur_from_sigma_px :: proc(sigma_px: f32) -> Shadow_Blur {
	MAX_PX :: MAX_SHADOW_SIGMA_PX
	switch {
	case !(sigma_px > 0):
		return {0, 1}
	case sigma_px > MAX_PX:
		return {MAX_PX / 4, 4}
	case sigma_px > MAX_PX / 2:
		return {sigma_px / 2, 2}
	}
	return {sigma_px, 1}
}

// Font of canvas text.
Font_Spec :: struct {
	// Logical points.
	size: f32,
	// Registered font name, borrowed; "" is the default font.
	name: string,
}

// Horizontal text anchor; `Start` and `End` depend on the direction.
Text_Align :: enum {
	Start,
	End,
	Left,
	Right,
	Center,
}

// Vertical text anchor.
Text_Baseline :: enum {
	Alphabetic,
	Top,
	Hanging,
	Middle,
	Ideographic,
	Bottom,
}

Text_Direction :: enum {
	Ltr,
	Rtl,
}

// Measured text in logic units; the descent is a positive distance.
Text_Metrics :: struct {
	width, ascent, descent: f32,
}

// Offset from the anchor point to the top left of the text box (`width` by
// `ascent + descent`). Approximations: the hanging baseline is 0.2 ascent
// below the top, the ideographic one is the box bottom, the middle is half of
// the box height.
text_anchor_offset :: proc(
	m: Text_Metrics,
	align: Text_Align,
	baseline: Text_Baseline,
	direction: Text_Direction,
) -> (
	offset: Point,
) {
	height := m.ascent + m.descent
	switch align {
	case .Left:
	case .Right:
		offset.x = -m.width
	case .Center:
		offset.x = -m.width * 0.5
	case .Start:
		offset.x = 0 if direction == .Ltr else -m.width
	case .End:
		offset.x = -m.width if direction == .Ltr else 0
	}
	switch baseline {
	case .Top:
	case .Hanging:
		offset.y = -0.2 * m.ascent
	case .Alphabetic:
		offset.y = -m.ascent
	case .Middle:
		offset.y = -height * 0.5
	case .Ideographic, .Bottom:
		offset.y = -height
	}
	return
}
