// Ports of the theme and style tests of the D library.
package tests

import "core:math"
import "core:testing"

import yg "../yoguilib"
import "../yoguilib/render"

@(private = "file")
RED :: render.Color{1, 0, 0, 1}
@(private = "file")
BLUE :: render.Color{0, 0, 1, 0.5}

@(test)
test_theme_color_literals :: proc(t: ^testing.T) {
	c := yg.Theme_Color(RED)
	testing.expect_value(t, yg.theme_color_resolve(c, .Dark), RED)
	testing.expect_value(t, yg.theme_color_resolve(c, .Light), RED)

	c = yg.theme_color_pair(RED, BLUE)
	testing.expect_value(t, yg.theme_color_resolve(c, .Dark), RED)
	testing.expect_value(t, yg.theme_color_resolve(c, .Light), BLUE)
	testing.expect_value(
		t,
		yg.theme_color_resolve(c, .Light_Contrast),
		BLUE,
	)
	testing.expect(t, yg.theme_color_pair(RED, RED) == yg.Theme_Color(RED))

	// nil takes the fallback
	testing.expect_value(
		t,
		yg.theme_color_resolve(nil, .Dark),
		render.Color{},
	)
	testing.expect_value(
		t,
		yg.theme_color_resolve(nil, .Dark, yg.Color_Role.Text),
		yg.theme_palette(.Dark)[.Text],
	)
	testing.expect(t, !yg.theme_color_is_visible(nil))
}

@(test)
test_theme_color_roles :: proc(t: ^testing.T) {
	c := yg.Theme_Color(yg.Color_Role.Text)
	testing.expect(t, yg.theme_color_is_visible(c))
	for kind in yg.Theme_Kind {
		testing.expect_value(
			t,
			yg.theme_color_resolve(c, kind),
			yg.theme_palette(kind)[.Text],
		)
	}
	half := yg.theme_color_with_alpha(c, 0.5)
	testing.expect(t, half != c)
	testing.expect(t, yg.theme_color_with_alpha(half, 2) == c)
	testing.expect_value(
		t,
		yg.theme_color_resolve(half, .Dark).a,
		yg.theme_color_resolve(c, .Dark).a * 0.5,
	)
	testing.expect(
		t,
		!yg.theme_color_is_visible(yg.theme_color_with_alpha(c, 0)),
	)
	lit := yg.theme_color_with_alpha(render.Color{1, 1, 1, 0.5}, 0.5)
	testing.expect(
		t,
		lit == yg.Theme_Color(render.Color{1, 1, 1, 0.25}),
	)
	testing.expect(
		t,
		!yg.theme_color_is_visible(yg.theme_color_with_alpha(lit, 0)),
	)
	testing.expect(t, yg.theme_color_with_alpha(nil, 0.5) == nil)
}

@(test)
test_theme_model :: proc(t: ^testing.T) {
	ui: yg.Ui
	yg.ui_init_headless(&ui)
	defer yg.ui_destroy(&ui)
	m := &ui.theme
	testing.expect_value(t, m.kind, yg.Theme_Kind.Light_Contrast)
	testing.expect_value(t, m.look, yg.Control_Look.Relief)
	v := yg.model_version(m)
	yg.theme_set_kind(m, .Light_Contrast)
	yg.theme_set_look(m, .Relief)
	testing.expect_value(t, yg.model_version(m), v)
	yg.theme_set_kind(m, .Light)
	testing.expect_value(t, yg.model_version(m), v + 1)
	yg.theme_set_look(m, .Flat)
	testing.expect_value(t, yg.model_version(m), v + 2)
	testing.expect_value(t, m.kind, yg.Theme_Kind.Light)
	yg.theme_set_kind(m, .Dark)
	testing.expect_value(t, m.look, yg.Control_Look.Flat)
}

@(test)
test_box_shadow_visible :: proc(t: ^testing.T) {
	s: yg.Box_Shadow
	testing.expect(t, !yg.box_shadow_is_visible(s))
	s.color = render.Color{0, 0, 0, 0.5}
	testing.expect(t, !yg.box_shadow_is_visible(s))
	s.offset = {2, 3}
	testing.expect(t, yg.box_shadow_is_visible(s))
	s.color = render.Color{}
	testing.expect(t, !yg.box_shadow_is_visible(s))
}

// WCAG contrast ratio of two opaque colors.
@(private = "file")
contrast :: proc(a, b: render.Color) -> f64 {
	linear :: proc(c: f32) -> f64 {
		v := f64(c)
		if v <= 0.04045 {
			return v / 12.92
		}
		return math.pow((v + 0.055) / 1.055, 2.4)
	}
	luminance :: proc(c: render.Color) -> f64 {
		return(
			0.2126 * linear(c.r) +
			0.7152 * linear(c.g) +
			0.0722 * linear(c.b) \
		)
	}
	la, lb := luminance(a), luminance(b)
	return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
}

@(private = "file")
check :: proc(
	t: ^testing.T,
	kind: yg.Theme_Kind,
	fg, bg: yg.Color_Role,
	least: f64,
	loc := #caller_location,
) {
	p := yg.theme_palette(kind)
	got := contrast(p[fg], p[bg])
	testing.expectf(
		t,
		got >= least,
		"%v: %v on %v is %.2f",
		kind,
		fg,
		bg,
		got,
		loc = loc,
	)
}

// The text stays readable on the gradient of a raised face: a caption covers
// at most the middle half of it, where the shading has half its strength.
@(test)
test_contrast_on_relief :: proc(t: ^testing.T) {
	for kind in yg.Theme_Kind {
		shades := yg.relief_shades(kind)
		p := yg.theme_palette(kind)
		for bg in ([]yg.Color_Role{.Control_Bg, .Control_Hover_Bg}) {
			face := p[bg]
			ends := [2]render.Color {
				render.color_lerp(
					face,
					{1, 1, 1, 1},
					shades.light * 0.5,
				),
				render.color_lerp(
					face,
					{0, 0, 0, 1},
					shades.dark * 0.5,
				),
			}
			for end in ends {
				testing.expect(t, contrast(p[.Text], end) >= 4.5)
			}
		}
		check(t, kind, .On_Accent, .Accent, 4)
	}
}

// Contrast of the pairs used by controls; disabled text is exempt.
@(test)
test_contrast_of_palettes :: proc(t: ^testing.T) {
	for kind in yg.Theme_Kind {
		for bg in ([]yg.Color_Role {
				.Window_Bg,
				.Surface,
				.Surface_Raised,
				.Surface_Sunken,
				.Field_Bg,
				.Control_Bg,
			}) {
			check(t, kind, .Text, bg, 4.5)
			check(t, kind, .Text_Muted, bg, 3)
			check(t, kind, .Focus_Ring, bg, 3)
		}
		for bg in ([]yg.Color_Role {
				.Window_Bg,
				.Surface,
				.Surface_Raised,
				.Surface_Sunken,
			}) {
			for fg in ([]yg.Color_Role{.Danger, .Warning, .Success}) {
				check(t, kind, fg, bg, 4.5)
			}
		}
		for bg in ([]yg.Color_Role {
				.Control_Hover_Bg,
				.Control_Pressed_Bg,
				.Selection_Bg,
			}) {
			check(t, kind, .Text, bg, 4.5)
		}
		for bg in ([]yg.Color_Role{.Accent, .Toggle_Bg, .Danger_Bg}) {
			check(t, kind, .On_Accent, bg, 4.5)
		}
		check(t, kind, .Focus_Ring, .Accent, 1.5)
		check(t, kind, .Thumb, .Surface_Sunken, 1.5)
		check(t, kind, .Control_Border, .Field_Bg, 1.5)
	}
}

// The high contrast theme keeps its promise with stricter limits.
@(test)
test_contrast_high :: proc(t: ^testing.T) {
	kind := yg.Theme_Kind.Light_Contrast
	for bg in ([]yg.Color_Role {
			.Window_Bg,
			.Surface,
			.Surface_Raised,
			.Surface_Sunken,
			.Field_Bg,
			.Control_Bg,
		}) {
		check(t, kind, .Text, bg, 15)
		check(t, kind, .Text_Muted, bg, 9)
	}
	for bg in ([]yg.Color_Role{.Accent, .Toggle_Bg, .Danger_Bg}) {
		check(t, kind, .On_Accent, bg, 7)
	}
	check(t, kind, .Text_Disabled, .Control_Disabled_Bg, 4)
	check(t, kind, .Control_Border, .Field_Bg, 4.5)
	check(t, kind, .Thumb, .Surface_Sunken, 3)
}
