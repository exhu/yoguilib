package tests

import "core:math"
import "core:testing"

import "../yoguilib/render"

@(private = "file")
close :: proc(a, b: render.Point, tol: f32 = 1e-5) -> bool {
	return abs(a.x - b.x) <= tol && abs(a.y - b.y) <= tol
}

@(test)
test_transform :: proc(t: ^testing.T) {
	move := render.transform_translation({10, 0})
	double := render.transform_scaling({2, 2})
	apply :: render.transform_apply
	mul :: render.transform_mul
	// the right one is applied first
	testing.expect(t, close(apply(mul(move, double), {1, 1}), {12, 2}))
	testing.expect(t, close(apply(mul(double, move), {1, 1}), {22, 2}))

	turn := render.transform_rotation(math.PI / 2)
	testing.expect(t, close(apply(turn, {1, 0}), {0, 1}))

	m := mul(mul(move, turn), render.transform_scaling({3, -0.5}))
	id := mul(render.transform_inverse(m), m)
	testing.expect(t, close(apply(id, {7, -3}), {7, -3}))
	testing.expect(t, abs(id.a - 1) < 1e-5 && abs(id.d - 1) < 1e-5)
	testing.expect(t, abs(id.b) < 1e-5 && abs(id.c) < 1e-5)

	zero := render.transform_scaling({0, 0})
	testing.expect_value(
		t,
		render.transform_inverse(zero),
		render.TRANSFORM_IDENTITY,
	)
	flip := render.transform_scaling({2, -3})
	testing.expect_value(t, render.transform_determinant(flip), -6)
	testing.expect(t, render.transform_is_invertible(m))
	flat := render.transform_scaling({0, 1})
	testing.expect(t, !render.transform_is_invertible(flat))
	broken := render.Transform2d{math.nan_f32(), 0, 0, 1, 0, 0}
	testing.expect(t, !render.transform_is_invertible(broken))

	tall := render.transform_scaling({2, 3})
	testing.expect(t, abs(render.transform_max_scale(tall) - 3) < 1e-5)
	wide := mul(turn, render.transform_scaling({-4, 1}))
	testing.expect(t, abs(render.transform_max_scale(wide) - 4) < 1e-5)
}

@(test)
test_line_dash :: proc(t: ^testing.T) {
	dash :: proc(src: []f32) -> render.Line_Dash {
		return render.line_dash_from_segments(src)
	}
	d := dash({1, 2, 3})
	testing.expect_value(t, d.count, 6)
	expected := [6]f32{1, 2, 3, 1, 2, 3}
	for v, i in expected {
		testing.expect_value(t, d.segments[i], v)
	}
	testing.expect_value(t, d.period, 12)
	testing.expect(t, !render.line_dash_is_solid(d))
	testing.expect_value(t, dash({4, 5}).count, 2)
	testing.expect(t, render.line_dash_is_solid(dash({1, -2})))
	testing.expect_value(t, dash({1, math.nan_f32()}).count, 0)
	testing.expect(t, render.line_dash_is_solid(dash({1, math.INF_F32})))
	testing.expect(t, render.line_dash_is_solid(dash({0, 0})))
	testing.expect(t, render.line_dash_is_solid({}))

	// odd counts double, overflow gives solid
	odd: [17]f32 = 1
	testing.expect_value(t, dash(odd[:]).count, 0)
	even: [16]f32
	for &v, i in even {
		v = f32(i + 1)
	}
	testing.expect_value(t, dash(even[:]).count, 16)
	testing.expect_value(t, dash(even[:]).period, 136)
	full: [render.MAX_DASH_SEGMENTS]f32 = 2
	testing.expect_value(t, dash(full[:]).count, len(full))
}

@(test)
test_gradient_stops :: proc(t: ^testing.T) {
	s: render.Gradient_Stops
	render.gradient_stops_add(&s, 0.5, {1, 0, 0, 1})
	render.gradient_stops_add(&s, -3, {0, 1, 0, 1})
	render.gradient_stops_add(&s, 7, {0, 0, 1, 1})
	render.gradient_stops_add(&s, 0.5, {1, 1, 1, 1})
	render.gradient_stops_add(&s, math.nan_f32(), {0, 0, 0, 1})
	testing.expect_value(t, s.count, 4)
	testing.expect_value(t, s.items[0], render.Gradient_Stop{0, {0, 1, 0, 1}})
	testing.expect_value(
		t,
		s.items[1],
		render.Gradient_Stop{0.5, {1, 0, 0, 1}},
	)
	testing.expect_value(t, s.items[2], render.Gradient_Stop{0.5, 1})
	testing.expect_value(t, s.items[3], render.Gradient_Stop{1, {0, 0, 1, 1}})

	many: render.Gradient_Stops
	for i in 0 ..< render.MAX_GRADIENT_STOPS + 3 {
		color := render.Color{f32(i), 0, 0, 1}
		render.gradient_stops_add(&many, 1 - f32(i) * 0.05, color)
	}
	testing.expect_value(t, many.count, render.MAX_GRADIENT_STOPS)
	testing.expect_value(
		t,
		many.items[0].color.r,
		render.MAX_GRADIENT_STOPS - 1,
	)
	testing.expect_value(t, many.items[many.count - 1].offset, 1)
}

@(test)
test_paint_and_shadow_values :: proc(t: ^testing.T) {
	style: render.Fill_Style
	testing.expect(t, style == nil)
	p: render.Pattern
	testing.expect_value(t, p.repeat, render.Pattern_Repeat.Repeat)
	testing.expect_value(
		t,
		render.pattern_transform(p),
		render.TRANSFORM_IDENTITY,
	)
	testing.expect_value(t, render.pattern_tint(p), render.WHITE)

	s: render.Shadow
	testing.expect(t, !render.shadow_is_visible(s))
	s.color = {0, 0, 0, 0.5}
	testing.expect(t, !render.shadow_is_visible(s))
	s.blur = 4
	testing.expect(t, render.shadow_is_visible(s))
}

@(test)
test_shadow_blur :: proc(t: ^testing.T) {
	blur :: render.shadow_blur_from_sigma_px
	B :: render.Shadow_Blur
	testing.expect_value(t, blur(0), B{0, 1})
	testing.expect_value(t, blur(math.nan_f32()), B{0, 1})
	testing.expect_value(t, blur(10), B{10, 1})
	testing.expect_value(t, blur(32), B{32, 1})
	testing.expect_value(t, blur(48), B{24, 2})
	testing.expect_value(t, blur(64), B{32, 2})
	testing.expect_value(t, blur(65), B{16, 4})
	testing.expect_value(t, blur(math.INF_F32), B{16, 4})
	// the effective sigma never exceeds the clamp in device pixels
	for s in ([]f32{1, 33, 64, 500, 1e9}) {
		b := blur(s)
		testing.expect(
			t,
			b.sigma * f32(b.downsample) <= render.MAX_SHADOW_SIGMA_PX,
		)
	}
}

@(test)
test_text_anchor :: proc(t: ^testing.T) {
	m := render.Text_Metrics{100, 20, 5}
	at :: render.text_anchor_offset
	P :: render.Point
	testing.expect_value(t, at(m, .Left, .Top, .Ltr), P{0, 0})
	testing.expect_value(t, at(m, .Right, .Alphabetic, .Ltr), P{-100, -20})
	testing.expect_value(t, at(m, .Center, .Middle, .Ltr), P{-50, -12.5})
	testing.expect_value(t, at(m, .Start, .Bottom, .Ltr), P{0, -25})
	testing.expect_value(t, at(m, .Start, .Ideographic, .Rtl), P{-100, -25})
	testing.expect_value(t, at(m, .End, .Hanging, .Ltr), P{-100, -4})
	testing.expect_value(t, at(m, .End, .Top, .Rtl), P{0, 0})
	testing.expect_value(t, at({}, .Center, .Middle, .Ltr), P{0, 0})
}
