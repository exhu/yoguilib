package gl_tests

// Tests of fonts, fallback fonts and the font manager. They need no GL
// context, but SDL_ttf fonts are used from one thread.

import "core:os"
import "core:testing"

import "../../yoguilib/render"

CJK_FONT_PATH :: #directory + "../../yoguilib/assets/fonts/TestCjkSubset.otf"

// A finder over the test font, which has only U+65E5, U+672C and U+8A9E.
Fake_Fonts :: struct {
	lookups: int,
}

fake_fonts_finder :: proc(f: ^Fake_Fonts) -> render.Font_Finder {
	return {find = proc(data: rawptr, c: rune) -> (render.Font_File, bool) {
				(cast(^Fake_Fonts)data).lookups += 1
				switch c {
				case 0x65E5, 0x672C, 0x8A9E:
					return {path = CJK_FONT_PATH}, true
				}
				return {}, false
			}, data = f}
}

open_default_font :: proc(size: f32, scale: f32 = 1) -> ^render.Font {
	data := render.DEFAULT_FONT
	return render.font_open_memory(data, size, scale)
}

@(test)
test_font_loading_and_metrics :: proc(t: ^testing.T) {
	f := open_default_font(12)
	if !testing.expect(t, f != nil) {
		return
	}
	defer render.font_destroy(f)
	testing.expect(t, f.id != 0)
	testing.expect_value(t, render.font_scaled_size(f), 12)
	testing.expect(t, render.font_height(f) > 0)
	testing.expect(t, render.font_ascent(f) > 0)
	testing.expect(t, render.font_descent(f) <= 0)
	testing.expect(t, render.font_line_skip(f) > 0)

	small := render.font_measure(f, "Hello")
	testing.expect(t, small.x > 0 && small.y > 0)
	testing.expect_value(t, render.font_measure(f, ""), render.Point{})
	// the length counts, not a terminator
	text := "Hello, world"
	testing.expect_value(t, render.font_measure(f, text[:5]), small)

	render.font_set_scale(f, 2)
	testing.expect_value(t, render.font_scaled_size(f), 24)
	big := render.font_measure(f, "Hello")
	testing.expect(t, big.x > small.x && big.y > small.y)
	for bad in ([]f32{0, -1, transmute(f32)u32(0x7FC00000)}) {
		render.font_set_scale(f, bad)
		testing.expect_value(t, render.font_scaled_size(f), 12)
	}

	data := render.DEFAULT_FONT
	path := "build/test/default_font.ttf"
	testing.expect(t, os.write_entire_file(path, data) == nil)
	defer os.remove(path)
	from_file := render.font_open_file(path, 16, 1.5)
	testing.expect(t, from_file != nil && from_file.id != f.id)
	testing.expect_value(t, render.font_scaled_size(from_file), 24)
	render.font_destroy(from_file)

	missing := render.font_open_file("build/test/no_such_font.ttf", 12)
	testing.expect(t, missing == nil)
	no_face := render.font_open_memory(data, 12, face_index = 3)
	testing.expect(t, no_face == nil)
	render.font_destroy(nil)
}

@(test)
test_font_fallback :: proc(t: ^testing.T) {
	fonts: Fake_Fonts
	plain := open_default_font(16)
	defer render.font_destroy(plain)
	f := open_default_font(16)
	defer render.font_destroy(f)
	render.font_set_finder(f, fake_fonts_finder(&fonts))

	// nothing is looked up for characters the font has or invisible ones
	testing.expect_value(
		t,
		render.font_measure(f, "ab\u00E9"),
		render.font_measure(plain, "ab\u00E9"),
	)
	render.font_ensure_coverage(f, "a\u200D\uFE0F\u2028\uE000\U000E0061")
	testing.expect_value(t, fonts.lookups, 0)

	// one lookup serves all characters of the font it finds
	mixed := render.font_measure(f, "a\u65E5\u672Cb")
	testing.expect_value(t, fonts.lookups, 1)
	testing.expect_value(t, len(f.fallbacks), 1)
	without := render.font_measure(plain, "a\u65E5\u672Cb")
	testing.expect(t, mixed.x > without.x)
	testing.expect_value(t, mixed.y, render.font_measure(plain, "a").y)

	// not found: asked once
	for _ in 0 ..< 2 {
		testing.expect_value(
			t,
			render.font_measure(f, "\uD55C"),
			render.font_measure(plain, "\uD55C"),
		)
	}
	testing.expect_value(t, fonts.lookups, 2)

	render.font_set_scale(f, 2)
	testing.expect_value(t, render.font_scaled_size(f.fallbacks[0]), 32)
	wide := render.font_measure(f, "\u65E5").x
	testing.expect(t, wide >= 30 && wide <= 34)

	// malformed UTF-8 is harmless
	render.font_measure(f, "a\xFF\xFEb\xE6\x97")
}

@(test)
test_unusable_fallback :: proc(t: ^testing.T) {
	f := open_default_font(16)
	defer render.font_destroy(f)
	finder := render.Font_Finder {
		find = proc(_: rawptr, _: rune) -> (render.Font_File, bool) {
			return {path = "build/test/no_such_font.ttf"}, true
		},
	}
	render.font_set_finder(f, finder)
	testing.expect(t, render.font_measure(f, "\u65E5\u672C").x > 0)
	testing.expect_value(t, len(f.fallbacks), 0)
	testing.expect_value(t, len(f.unusable), 1)
}

// Depends on the machine: checks only what holds everywhere.
@(test)
test_system_fonts :: proc(t: ^testing.T) {
	finder := render.system_font_finder()
	_, found := finder.find(finder.data, 0x10FFFF)
	testing.expect(t, !found)
	for c in "A\u65E5\u0627" {
		file, ok := finder.find(finder.data, c)
		if ok {
			testing.expect(t, os.exists(file.path) && file.face_index >= 0)
		}
	}

	f := open_default_font(16)
	defer render.font_destroy(f)
	render.font_set_finder(f, finder)
	render.font_measure(f, "\u65E5")
}

@(private = "file")
Destroyed :: struct {
	ids: [dynamic]u64,
}

@(private = "file")
manager_init :: proc(m: ^render.Font_Manager, d: ^Destroyed) {
	render.font_manager_init(m)
	d.ids = make([dynamic]u64, context.temp_allocator)
	m.data = d
	m.on_destroy = proc(data: rawptr, id: u64) {
		append(&(cast(^Destroyed)data).ids, id)
	}
}

@(test)
test_font_manager :: proc(t: ^testing.T) {
	m: render.Font_Manager
	d: Destroyed
	manager_init(&m, &d)
	defer render.font_manager_destroy(&m)

	f11 := render.font_manager_font(&m, 11, "", 1)
	testing.expect(t, f11 != nil && f11.size == 11)
	testing.expect(t, render.font_manager_font(&m, 11, "default", 1) == f11)
	f24 := render.font_manager_font(&m, 24, "", 1)
	testing.expect(t, f24 != f11 && f24.size == 24)
	for bad in ([]f32{0, -5}) {
		f := render.font_manager_font(&m, bad, "", 1)
		testing.expect_value(t, f.size, 11)
	}
	huge := render.font_manager_font(&m, 1e10, "", 1)
	testing.expect(t, huge == nil || huge.size == 4096)

	// scaled fonts are quantized and keep their scale
	s15 := render.font_manager_font_at_scale(&m, 10, "", 1.51)
	testing.expect_value(t, render.font_scaled_size(s15), 15)
	same := render.font_manager_font_at_scale(&m, 10, "", 1.49)
	testing.expect(t, same == s15)
	testing.expect(t, render.font_manager_font_at_scale(&m, 10, "", 2) != s15)
	render.font_manager_set_scaling(&m, 2)
	testing.expect_value(t, render.font_scaled_size(f11), 22)
	testing.expect_value(t, render.font_scaled_size(f24), 48)
	testing.expect_value(t, render.font_scaled_size(s15), 15)

	testing.expect(t, render.font_manager_has_font(&m, ""))
	testing.expect(t, render.font_manager_has_font(&m, "default"))
	testing.expect(t, !render.font_manager_has_font(&m, "Foo"))
}

@(test)
test_font_registration :: proc(t: ^testing.T) {
	m: render.Font_Manager
	d: Destroyed
	manager_init(&m, &d)
	data := render.DEFAULT_FONT

	// an unregistered name is the default face
	before := render.font_manager_font(&m, 12, "Foo", 1)
	testing.expect(t, before == render.font_manager_font(&m, 12, "", 1))

	path := "build/test/no_such_font.ttf"
	render.font_manager_register_file(&m, "Foo", path)
	testing.expect_value(t, len(d.ids), 0)
	testing.expect(t, render.font_manager_font(&m, 12, "Foo", 1) == nil)

	render.font_manager_register_memory(&m, "Foo", data)
	testing.expect(t, render.font_manager_has_font(&m, "Foo"))
	foo := render.font_manager_font(&m, 12, "Foo", 1)
	testing.expect(t, foo != nil && foo != before)
	scaled := render.font_manager_font_at_scale(&m, 12, "Foo", 2)
	ids := [2]u64{foo.id, scaled.id}

	// registering again destroys the fonts of the name only
	render.font_manager_register_memory(&m, "Foo", data)
	testing.expect_value(t, len(d.ids), 2)
	for id in ids {
		testing.expect(t, d.ids[0] == id || d.ids[1] == id)
	}
	testing.expect(t, render.font_manager_font(&m, 12, "", 1) == before)
	again := render.font_manager_font(&m, 12, "Foo", 1)
	testing.expect(t, again.id != ids[0])

	clear(&d.ids)
	render.font_manager_destroy(&m)
	testing.expect_value(t, len(d.ids), 2)
}

@(test)
test_font_eviction :: proc(t: ^testing.T) {
	m: render.Font_Manager
	d: Destroyed
	manager_init(&m, &d)
	defer render.font_manager_destroy(&m)

	unscaled := render.font_manager_font(&m, 8, "", 1)
	first_id: u64
	for i in 0 ..< render.MAX_SCALED_FONTS {
		size := 8 + f32(i) * 0.5
		f := render.font_manager_font_at_scale(&m, size, "", 1)
		if i == 0 {
			first_id = f.id
		}
	}
	testing.expect_value(t, len(d.ids), 0)
	render.font_manager_font_at_scale(&m, 50, "", 1)
	testing.expect_value(t, len(d.ids), 16)
	testing.expect_value(t, d.ids[0], first_id)
	testing.expect_value(t, len(m.cache), 64 - 16 + 1 + 1)
	testing.expect(t, render.font_manager_font(&m, 8, "", 1) == unscaled)
}

@(test)
test_manager_fallbacks :: proc(t: ^testing.T) {
	fonts: Fake_Fonts
	m: render.Font_Manager
	d: Destroyed
	manager_init(&m, &d)

	early := render.font_manager_font(&m, 10, "", 1)
	render.font_manager_set_finder(&m, fake_fonts_finder(&fonts))
	late := render.font_manager_font(&m, 20, "", 1)
	scaled := render.font_manager_font_at_scale(&m, 20, "", 2)
	for f in ([]^render.Font{early, late, scaled}) {
		render.font_ensure_coverage(f, "\u65E5\uD55C")
		if !testing.expect_value(t, len(f.fallbacks), 1) {
			continue
		}
		testing.expect_value(
			t,
			render.font_scaled_size(f.fallbacks[0]),
			render.font_scaled_size(f),
		)
	}
	// the answers are shared by all sizes
	testing.expect_value(t, fonts.lookups, 2)
	render.font_manager_destroy(&m)
	testing.expect_value(t, len(d.ids), 6)
}
