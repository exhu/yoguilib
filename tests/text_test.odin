package tests

// Text parts which need no GL context.

import "core:testing"

import "../yoguilib/render"

@(private = "file")
overlaps :: proc(a, b: render.Glyph_Slot, gutter: i16) -> bool {
	return(
		a.x - gutter < b.x + b.w &&
		b.x - gutter < a.x + a.w &&
		a.y - gutter < b.y + b.h &&
		b.y - gutter < a.y + a.h \
	)
}

@(test)
test_shelf_packer :: proc(t: ^testing.T) {
	p: render.Shelf_Packer
	render.shelf_packer_reset(&p, 64)
	a, a_ok := render.shelf_packer_pack(&p, 10, 10)
	b, b_ok := render.shelf_packer_pack(&p, 10, 20)
	testing.expect(t, a_ok && b_ok)
	testing.expect_value(t, a, render.Glyph_Slot{1, 1, 10, 10})
	testing.expect_value(t, b, render.Glyph_Slot{13, 1, 10, 20})
	// a wide rect wraps to a shelf below the tallest one
	c, c_ok := render.shelf_packer_pack(&p, 50, 5)
	testing.expect(t, c_ok)
	testing.expect_value(t, c, render.Glyph_Slot{1, 23, 50, 5})

	slots := make([dynamic]render.Glyph_Slot, context.temp_allocator)
	append(&slots, a, b, c)
	for {
		s := render.shelf_packer_pack(&p, 7, 9) or_break
		append(&slots, s)
	}
	testing.expect(t, len(slots) > 4)
	for s, i in slots {
		testing.expect(t, s.x >= 1 && s.y >= 1)
		testing.expect(t, s.x + s.w <= 63 && s.y + s.h <= 63)
		for other in slots[i + 1:] {
			// at least one pixel apart
			testing.expect(t, !overlaps(s, other, 1))
		}
	}
	_, wide := render.shelf_packer_pack(&p, 63, 1)
	testing.expect(t, !wide)

	render.shelf_packer_reset(&p, 64)
	_, full := render.shelf_packer_pack(&p, 62, 62)
	testing.expect(t, full)
	_, more := render.shelf_packer_pack(&p, 1, 1)
	testing.expect(t, !more)
}

@(test)
test_font_scale_eighths :: proc(t: ^testing.T) {
	testing.expect_value(t, render.font_scale_eighths(1.51, 10), 12)
	testing.expect_value(t, render.font_scale_eighths(0, 10), 8)
	testing.expect_value(t, render.font_scale_eighths(100, 10), 128)
	testing.expect_value(t, render.font_scale_eighths(1e-6, 10), 1)
	// at most 1024 pixels
	testing.expect_value(t, render.font_scale_eighths(10, 512), 16)
	testing.expect_value(t, render.font_scale_eighths(10, 2048), 4)
}
