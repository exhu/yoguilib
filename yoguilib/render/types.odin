// The 2D renderer over GL ES 3.0: primitives, clipping, images, video
// planes, offscreen targets and readback, in logic units.
//
// This file: plain value types and their helpers. No GL, no allocation.
package render

import "core:math"

Point :: [2]f32

// Axis-aligned rectangle; the zero value is empty.
Rect :: struct {
	x, y, width, height: f32,
}

// Straight-alpha RGBA in [0, 1].
Color :: [4]f32

// Named opaque colors (16-color CGA-like palette).
BLACK :: Color{0, 0, 0, 1}
BLUE :: Color{0, 0, 0.667, 1}
GREEN :: Color{0, 0.667, 0, 1}
CYAN :: Color{0, 0.667, 0.667, 1}
RED :: Color{0.667, 0, 0, 1}
MAGENTA :: Color{0.667, 0, 0.667, 1}
BROWN :: Color{0.667, 0.333, 0, 1}
LIGHT_GRAY :: Color{0.667, 0.667, 0.667, 1}
DARK_GRAY :: Color{0.333, 0.333, 0.333, 1}
BRIGHT_BLUE :: Color{0.333, 0.333, 1, 1}
BRIGHT_GREEN :: Color{0.333, 1, 0.333, 1}
BRIGHT_CYAN :: Color{0.333, 1, 1, 1}
BRIGHT_RED :: Color{1, 0.333, 0.333, 1}
BRIGHT_MAGENTA :: Color{1, 0.333, 1, 1}
YELLOW :: Color{1, 1, 0.333, 1}
BRIGHT_WHITE :: Color{1, 1, 1, 1}
// White, the tint which leaves a texture as it is.
WHITE :: BRIGHT_WHITE

// Dashes of `dash` logic units separated by gaps of `gap`. The zero value
// (or either length <= 0) draws a solid line.
Dash_Pattern :: struct {
	dash, gap: f32,
}

// Strengths in [0, 1] of the relief shading: how far a color is mixed with
// white or black.
Relief_Shades :: struct {
	// White at the lit edge of the gradient of a raised face.
	light:        f32,
	// Black at the edge opposite to it.
	dark:         f32,
	// White of the thin line inside the border of a raised face.
	highlight:    f32,
	// Black at the lit edge of a sunken face.
	inner_shadow: f32,
	// Black at the darkest side of a border.
	border:       f32,
}

// Direction of the gradient of a raised face; also where its light is.
Relief_Fill :: enum {
	// Lit from the top.
	Vertical,
	// Lit from the left, for tall and narrow faces.
	Horizontal,
	// Lit from the top, fading to the plain color at the bottom: for a face
	// that continues into a neighbour there.
	Vertical_Fade,
	// Lit from the left, fading to the plain color at the right.
	Horizontal_Fade,
	// No gradient, only edges lit from the top; for large panels.
	None,
}

// Rounded rectangle with relief shading, see `renderer_draw_relief`.
Relief_Shape :: struct {
	rect:          Rect,
	// Corner radius (clamped to half the smaller side).
	radius:        f32,
	// 0 fills, > 0 draws an outline growing inside `rect`.
	line_width:    f32,
	// Border width of a fill: the highlight and shadow start inside it.
	inset:         f32,
	// From -1 (sunken) to 1 (raised).
	relief:        f32,
	fill:          Relief_Fill,
	// Area the gradient spans; an empty one stands for `rect`.
	gradient_rect: Rect,
	shades:        Relief_Shades,
}

rect_contains :: proc(r: Rect, p: Point) -> bool {
	return(
		p.x >= r.x &&
		p.y >= r.y &&
		p.x < r.x + r.width &&
		p.y < r.y + r.height \
	)
}

// Width and height are 0 where the rectangles do not overlap.
rect_intersect :: proc(a, b: Rect) -> Rect {
	x1 := max(a.x, b.x)
	y1 := max(a.y, b.y)
	x2 := min(a.x + a.width, b.x + b.width)
	y2 := min(a.y + a.height, b.y + b.height)
	return {x1, y1, max(x2 - x1, 0), max(y2 - y1, 0)}
}

// True if `r` has a positive size and intersects a `width` x `height`
// viewport at the origin.
rect_is_visible :: proc(r: Rect, width, height: f32) -> bool {
	return(
		r.width > 0 &&
		r.height > 0 &&
		r.x < width &&
		r.y < height &&
		r.x + r.width > 0 &&
		r.y + r.height > 0 \
	)
}

is_finite :: proc(v: f32) -> bool {
	return !math.is_nan(v) && !math.is_inf(v)
}

point_is_finite :: proc(p: Point) -> bool {
	return is_finite(p.x) && is_finite(p.y)
}

// True when the origin and size of `r` are finite (any sign).
rect_is_finite :: proc(r: Rect) -> bool {
	return(
		is_finite(r.x) &&
		is_finite(r.y) &&
		is_finite(r.width) &&
		is_finite(r.height) \
	)
}

// Bounds of `points`; an empty slice gives an empty rect.
points_bounds :: proc(points: []Point) -> Rect {
	if len(points) == 0 {
		return {}
	}
	low, high := points[0], points[0]
	for p in points[1:] {
		low = {min(low.x, p.x), min(low.y, p.y)}
		high = {max(high.x, p.x), max(high.y, p.y)}
	}
	return {low.x, low.y, high.x - low.x, high.y - low.y}
}

// `points_bounds` of interleaved (x, y) floats; a trailing odd float is
// ignored.
xy_bounds :: proc(xy: []f32) -> Rect {
	return points_bounds((cast([^]Point)raw_data(xy))[:len(xy) / 2])
}

// Position of `p` normalized within `r` and clamped to [0, 1]; the center
// when `r` has a non-positive width or height.
rect_normalize :: proc(r: Rect, p: Point) -> Point {
	if r.width <= 0 || r.height <= 0 {
		return {0.5, 0.5}
	}
	return {
		clamp((p.x - r.x) / r.width, 0, 1),
		clamp((p.y - r.y) / r.height, 0, 1),
	}
}

// Linear interpolation, `t` clamped to [0, 1].
color_lerp :: proc(a, b: Color, t: f32) -> Color {
	k := clamp(t, 0, 1)
	if k == 1 {
		// the formula below may miss `b` by a rounding error
		return b
	}
	return a + (b - a) * k
}
