package tests

import "core:strings"
import "core:testing"

import "../yoguilib/render"

@(test)
test_shader_preludes :: proc(t: ^testing.T) {
	version := "#version 300 es\n"
	vert: string = render.COLOR_VERT_SOURCE
	testing.expect(t, strings.has_prefix(vert, version))
	testing.expect(t, strings.contains(vert, "vec4 logicToClip("))
	testing.expect_value(t, strings.count(vert, "#version"), 1)

	frag: string = render.ROUND_RECT_FRAG_SOURCE
	testing.expect(t, strings.has_prefix(frag, version))
	testing.expect(t, strings.contains(frag, "float sdRoundBox("))
	testing.expect_value(t, strings.count(frag, "#version"), 1)
}

@(test)
test_mask_shader_variants :: proc(t: ^testing.T) {
	prefix := "#version 300 es\n#define MASK 1\n"
	paint: string = render.PAINT_MASK_FRAG_SOURCE
	pattern: string = render.PATTERN_MASK_FRAG_SOURCE
	testing.expect(t, strings.has_prefix(paint, prefix))
	testing.expect(t, strings.has_prefix(pattern, prefix))
	testing.expect_value(t, strings.count(paint, "#version"), 1)
	testing.expect_value(t, strings.count(pattern, "#version"), 1)
}

@(test)
test_default_font_is_embedded :: proc(t: ^testing.T) {
	// the TrueType sfnt version
	magic := [4]u8{0, 1, 0, 0}
	font := render.DEFAULT_FONT
	testing.expect(t, len(font) > 1000)
	testing.expect_value(t, [4]u8{font[0], font[1], font[2], font[3]}, magic)
}
