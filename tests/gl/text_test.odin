package gl_tests

// Tests of the glyph atlas, the run cache and the text batch.

import "core:fmt"
import "core:mem"
import "core:slice"
import "core:testing"
import gl "vendor:OpenGL"
import "vendor:sdl3/ttf"

import yg "../../yoguilib"
import "../../yoguilib/render"

ALPHABET :: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz"

// Glyph indices of the layout of `text`.
@(private = "file")
glyphs_of :: proc(f: ^render.Font, text: string) -> []u32 {
	out := make([dynamic]u32, context.temp_allocator)
	layout, ok := render.ttf_layout_create(f.handle, text)
	assert(ok)
	defer render.ttf_layout_destroy(&layout)
	index := 0
	for q in render.ttf_layout_next(layout, &index) {
		append(&out, q.glyph)
	}
	return out[:]
}

// RGBA of a rect of a texture, through a temporary framebuffer.
@(private = "file")
read_texture :: proc(texture: u32, x, y, w, h: i16) -> []u8 {
	previous: i32
	gl.GetIntegerv(gl.FRAMEBUFFER_BINDING, &previous)
	fbo: u32
	gl.GenFramebuffers(1, &fbo)
	defer gl.DeleteFramebuffers(1, &fbo)
	defer gl.BindFramebuffer(gl.FRAMEBUFFER, u32(previous))
	gl.BindFramebuffer(gl.FRAMEBUFFER, fbo)
	gl.FramebufferTexture2D(
		gl.FRAMEBUFFER,
		gl.COLOR_ATTACHMENT0,
		gl.TEXTURE_2D,
		texture,
		0,
	)
	buf := make([]u8, int(w) * int(h) * 4, context.temp_allocator)
	gl.ReadPixels(
		i32(x),
		i32(y),
		i32(w),
		i32(h),
		gl.RGBA,
		gl.UNSIGNED_BYTE,
		raw_data(buf),
	)
	return buf
}

@(test)
test_glyph_atlas :: proc(t: ^testing.T) {
	window: yg.Window
	if !gl_test_window_init(t, &window, "test_atlas") {
		return
	}
	defer yg.window_destroy(&window)
	f := open_default_font(16)
	defer render.font_destroy(f)
	f2 := open_default_font(20)
	defer render.font_destroy(f2)

	a: render.Glyph_Atlas
	render.glyph_atlas_init(&a, 256, 256)
	defer render.glyph_atlas_destroy(&a)
	testing.expect_value(t, a.texture, 0)

	glyphs := glyphs_of(f, "AB")
	first, ok := render.glyph_atlas_slot(&a, f, 0, glyphs[0])
	testing.expect(t, ok && first.w > 0 && first.h > 0 && a.texture != 0)
	again, _ := render.glyph_atlas_slot(&a, f, 0, glyphs[0])
	testing.expect_value(t, again, first)
	testing.expect_value(t, len(a.slots), 1)

	// white with the coverage in alpha, and a transparent gutter
	pixels := read_texture(a.texture, first.x, first.y, first.w, first.h)
	lit := 0
	for i := 0; i < len(pixels); i += 4 {
		if pixels[i + 3] > 0 {
			lit += 1
			testing.expect(
				t,
				pixels[i] == 255 &&
				pixels[i + 1] == 255 &&
				pixels[i + 2] == 255,
			)
		}
	}
	testing.expect(t, lit > 0)
	gutter := read_texture(a.texture, first.x - 1, first.y - 1, 1, 1)
	testing.expect_value(t, gutter[3], 0)

	other, _ := render.glyph_atlas_slot(&a, f2, 0, glyphs[0])
	testing.expect(t, other != first)
	render.glyph_atlas_slot(&a, f, 0, glyphs[1])
	testing.expect_value(t, len(a.slots), 3)
	render.glyph_atlas_remove_font(&a, f.id)
	testing.expect_value(t, len(a.slots), 1)
	kept, _ := render.glyph_atlas_slot(&a, f2, 0, glyphs[0])
	testing.expect_value(t, kept, other)

	// blank and unknown glyphs never fail
	for glyph in u32(0) ..< 40 {
		_, stored := render.glyph_atlas_slot(&a, f, 0, glyph)
		testing.expect(t, stored)
	}
	testing.expect_value(t, gl.GetError(), gl.NO_ERROR)
}

@(test)
test_glyph_atlas_growth :: proc(t: ^testing.T) {
	window: yg.Window
	if !gl_test_window_init(t, &window, "test_atlas_growth") {
		return
	}
	defer yg.window_destroy(&window)
	f := open_default_font(32)
	defer render.font_destroy(f)

	Reset :: struct {
		atlas:  ^render.Glyph_Atlas,
		count:  int,
		size:   int,
		usable: bool,
	}
	a: render.Glyph_Atlas
	render.glyph_atlas_init(&a, 64, 128)
	defer render.glyph_atlas_destroy(&a)
	reset := Reset {
		atlas = &a,
	}
	a.data = &reset
	a.before_reset = proc(data: rawptr) {
		s := cast(^Reset)data
		s.count += 1
		s.size = s.atlas.size
		s.usable = bool(gl.IsTexture(s.atlas.texture))
	}
	// no texture yet: nothing to submit
	render.glyph_atlas_clear(&a)
	testing.expect_value(t, reset.count, 0)

	glyphs := glyphs_of(f, ALPHABET)
	testing.expect_value(t, len(glyphs), len(ALPHABET))
	generation := a.generation
	grown, cleared := false, false
	for _ in 0 ..< 3 {
		for glyph in glyphs {
			_, ok := render.glyph_atlas_slot(&a, f, 0, glyph)
			testing.expect(t, ok)
			if a.generation != generation {
				generation = a.generation
				if grown {
					cleared = true
				} else if a.size == 128 {
					grown = true
					// called with the old texture still there
					testing.expect_value(t, reset.size, 64)
					testing.expect(t, reset.usable)
				}
			}
		}
	}
	testing.expect(t, grown && cleared)
	testing.expect_value(t, a.size, 128)

	count := reset.count
	render.glyph_atlas_release(&a)
	testing.expect_value(t, reset.count, count + 1)
	testing.expect_value(t, a.texture, 0)
	testing.expect_value(t, len(a.slots), 0)

	// a glyph larger than twice the initial size
	big := open_default_font(96)
	defer render.font_destroy(big)
	b: render.Glyph_Atlas
	render.glyph_atlas_init(&b, 16, 256)
	defer render.glyph_atlas_destroy(&b)
	slot, ok := render.glyph_atlas_slot(&b, big, 0, glyphs_of(big, "W")[0])
	testing.expect(t, ok && int(slot.w) + 2 > 32)
	testing.expect(t, b.size >= int(max(slot.w, slot.h)) + 2)
	testing.expect_value(t, gl.GetError(), gl.NO_ERROR)
}

@(test)
test_text_cache_eviction :: proc(t: ^testing.T) {
	window: yg.Window
	if !gl_test_window_init(t, &window, "test_cache") {
		return
	}
	defer yg.window_destroy(&window)
	f := open_default_font(12)
	defer render.font_destroy(f)

	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	tc: render.Text_Cache
	render.text_cache_init(&tc, 8, 512, 2048, mem.tracking_allocator(&track))
	defer render.text_cache_destroy(&tc)

	keys: [40]string
	for &key, i in keys {
		key = fmt.tprintf("k%d", i)
	}
	has :: proc(tc: ^render.Text_Cache, f: ^render.Font, k: string) -> bool {
		return render.text_cache_contains(tc, f, k)
	}

	// runs of the current frame are not evicted: the cache grows
	render.text_cache_begin_frame(&tc)
	for key in keys[:9] {
		testing.expect(t, render.text_cache_run(&tc, f, key) != nil)
	}
	testing.expect_value(t, len(tc.entries), 9)

	// next frame: the oldest untouched ones go
	render.text_cache_begin_frame(&tc)
	render.text_cache_run(&tc, f, keys[0])
	render.text_cache_run(&tc, f, keys[1])
	render.text_cache_run(&tc, f, keys[9])
	testing.expect_value(t, len(tc.entries), 8)
	for key, i in keys[:10] {
		testing.expect_value(t, has(&tc, f, key), i != 2 && i != 3)
	}

	// one frame with more than twice the maximum
	render.text_cache_begin_frame(&tc)
	for key in keys[10:] {
		testing.expect(t, render.text_cache_run(&tc, f, key) != nil)
		testing.expect(t, len(tc.entries) <= 16)
	}
	testing.expect(t, len(tc.entries) >= 8 && has(&tc, f, keys[39]))

	// a hit allocates nothing, whatever string holds the text
	copied := fmt.tprintf("k%d", 39)
	allocations := track.total_allocation_count
	run := render.text_cache_run(&tc, f, keys[39])
	for _ in 0 ..< 100 {
		testing.expect(t, render.text_cache_run(&tc, f, copied) == run)
	}
	testing.expect_value(t, track.total_allocation_count, allocations)

	// another font has its own runs
	g := open_default_font(12)
	defer render.font_destroy(g)
	testing.expect(t, !has(&tc, g, keys[39]))

	render.text_cache_clear(&tc)
	testing.expect_value(t, len(tc.entries), 0)
	testing.expect_value(t, len(tc.pool), 0)
	testing.expect_value(t, tc.atlas.texture, 0)
	testing.expect(t, render.text_cache_run(&tc, f, "again") != nil)
}

@(test)
test_text_cache_outline_and_atlas :: proc(t: ^testing.T) {
	window: yg.Window
	if !gl_test_window_init(t, &window, "test_cache_outline") {
		return
	}
	defer yg.window_destroy(&window)
	f := open_default_font(24)
	defer render.font_destroy(f)
	tc: render.Text_Cache
	render.text_cache_init(&tc, 8, 512, 2048)
	defer render.text_cache_destroy(&tc)

	fill := render.text_cache_run(&tc, f, "Hi")^
	ring := render.text_cache_run(&tc, f, "Hi", 3)^
	testing.expect_value(t, len(tc.entries), 2)
	testing.expect(t, render.text_cache_contains(&tc, f, "Hi", 3))
	testing.expect(t, !render.text_cache_contains(&tc, f, "Hi", 2))
	testing.expect_value(t, ring.width, fill.width + 6)
	testing.expect_value(t, ring.height, fill.height + 6)
	testing.expect_value(t, ttf.GetFontOutline(f.handle), 0)
	testing.expect(t, render.text_cache_run(&tc, f, "Hi", -1) == nil)
	testing.expect(t, render.text_cache_run(&tc, f, "") == nil)
	testing.expect(t, render.text_cache_run(&tc, nil, "Hi") == nil)

	run := render.text_cache_run(&tc, f, "Ag g")
	glyphs := render.text_cache_glyphs(&tc, run)
	testing.expect_value(t, len(glyphs), 3)
	testing.expect(t, glyphs[0].slot.w > 0 && glyphs[1].slot.w > 0)
	// the repeated glyph shares one slot
	testing.expect_value(t, glyphs[1].slot, glyphs[2].slot)

	// slots are resolved again after the atlas was cleared
	render.glyph_atlas_clear(&tc.atlas)
	testing.expect(t, run.atlas_generation != tc.atlas.generation)
	testing.expect(t, render.text_cache_run(&tc, f, "Ag g") == run)
	testing.expect_value(t, run.atlas_generation, tc.atlas.generation)
	testing.expect_value(t, ttf.GetFontOutline(f.handle), 0)

	render.text_cache_remove_font(&tc, f.id)
	testing.expect_value(t, len(tc.entries), 0)
	testing.expect_value(t, len(tc.atlas.slots), 0)
	testing.expect_value(t, tc.live_glyphs, 0)
	testing.expect_value(t, tc.pool_used, 0)
	testing.expect_value(t, gl.GetError(), gl.NO_ERROR)
}

@(test)
test_text_cache_pool :: proc(t: ^testing.T) {
	window: yg.Window
	if !gl_test_window_init(t, &window, "test_cache_pool") {
		return
	}
	defer yg.window_destroy(&window)
	f := open_default_font(12)
	defer render.font_destroy(f)
	tc: render.Text_Cache
	render.text_cache_init(&tc, 8, 512, 2048)
	defer render.text_cache_destroy(&tc)

	snapshot := make(map[string][]render.Run_Glyph, context.temp_allocator)
	insert :: proc(
		tc: ^render.Text_Cache,
		f: ^render.Font,
		snapshot: ^map[string][]render.Run_Glyph,
		i: int,
	) {
		key := fmt.tprintf("item%04d", i)
		run := render.text_cache_run(tc, f, key)
		glyphs := render.text_cache_glyphs(tc, run)
		snapshot[key] = slice.clone(glyphs, context.temp_allocator)
	}

	// churn compacts the pool in place and never grows it
	for i in 0 ..< 8 {
		insert(&tc, f, &snapshot, i)
	}
	testing.expect_value(t, len(tc.pool), 128)
	testing.expect_value(t, tc.live_glyphs, 64)
	for step in 0 ..< 240 {
		render.text_cache_begin_frame(&tc)
		compactions := tc.compactions
		insert(&tc, f, &snapshot, 8 + step)
		testing.expect_value(t, len(tc.pool), 128)
		if tc.compactions == compactions {
			continue
		}
		for key, expected in snapshot {
			if !render.text_cache_contains(&tc, f, key) {
				continue
			}
			run := render.text_cache_run(&tc, f, key)
			glyphs := render.text_cache_glyphs(&tc, run)
			testing.expect(t, slice.equal(glyphs, expected))
		}
	}
	testing.expect(t, tc.compactions >= 20)

	// a run longer than 64 glyphs, non-ASCII text and blanks
	long := ALPHABET + ALPHABET
	run := render.text_cache_run(&tc, f, long)
	testing.expect_value(t, run.count, len(long))
	testing.expect(t, len(tc.pool) > 128)
	utf := render.text_cache_run(&tc, f, "Héllo café — αβγ")
	testing.expect(t, utf != nil && utf.count > 0)
	testing.expect(t, render.text_cache_run(&tc, f, "   ") != nil)
	testing.expect(t, render.text_cache_contains(&tc, f, "   "))
}

// Overlapping spans move intact when the pool is compacted.
@(test)
test_text_cache_pool_overlap :: proc(t: ^testing.T) {
	window: yg.Window
	if !gl_test_window_init(t, &window, "test_cache_overlap") {
		return
	}
	defer yg.window_destroy(&window)
	f := open_default_font(12)
	defer render.font_destroy(f)
	tc: render.Text_Cache
	render.text_cache_init(&tc, 2, 512, 2048)
	defer render.text_cache_destroy(&tc)

	long := "CDEFGHIJKLMNOPQRSTUVWXYZ"
	render.text_cache_run(&tc, f, "AB")
	run := render.text_cache_run(&tc, f, long)
	expected := slice.clone(
		render.text_cache_glyphs(&tc, run),
		context.temp_allocator,
	)
	testing.expect_value(t, len(tc.pool), 64)
	testing.expect_value(t, tc.pool_used, 26)
	fillers := []string{"aaaaaaaaaa", "bbbbbbbbbb", "cccccccccc", "dddddddddd"}
	for filler in fillers {
		render.text_cache_begin_frame(&tc)
		render.text_cache_run(&tc, f, long)
		render.text_cache_run(&tc, f, filler)
	}
	testing.expect(t, !render.text_cache_contains(&tc, f, "AB"))
	testing.expect_value(t, tc.compactions, 1)
	testing.expect_value(t, len(tc.pool), 64)
	testing.expect_value(t, tc.pool_used, tc.live_glyphs)
	after := render.text_cache_run(&tc, f, long)
	testing.expect(
		t,
		slice.equal(render.text_cache_glyphs(&tc, after), expected),
	)
}

@(test)
test_text_cache_atlas_limits :: proc(t: ^testing.T) {
	window: yg.Window
	if !gl_test_window_init(t, &window, "test_cache_limits") {
		return
	}
	defer yg.window_destroy(&window)
	f := open_default_font(28)
	defer render.font_destroy(f)

	// the atlas grows more than once in the middle of a run
	tc: render.Text_Cache
	render.text_cache_init(&tc, 8, 64, 512)
	defer render.text_cache_destroy(&tc)
	resets := 0
	tc.atlas.data = &resets
	tc.atlas.before_reset = proc(data: rawptr) {
		(cast(^int)data)^ += 1
	}
	run := render.text_cache_run(&tc, f, ALPHABET)
	testing.expect_value(t, run.count, 52)
	testing.expect_value(t, run.atlas_generation, tc.atlas.generation)
	testing.expect(t, tc.atlas.size >= 256 && resets >= 2)
	for g in render.text_cache_glyphs(&tc, run) {
		testing.expect(t, g.slot.w > 0)
	}

	// a run which cannot fit stays empty and unresolved
	small: render.Text_Cache
	render.text_cache_init(&small, 8, 64, 64)
	defer render.text_cache_destroy(&small)
	thrash := render.text_cache_run(&small, f, ALPHABET)
	testing.expect_value(
		t,
		thrash.atlas_generation,
		render.UNRESOLVED_GENERATION,
	)
	for g in render.text_cache_glyphs(&small, thrash) {
		testing.expect_value(t, g.slot.w, 0)
	}
}

@(test)
test_text_cache_fallback :: proc(t: ^testing.T) {
	window: yg.Window
	if !gl_test_window_init(t, &window, "test_cache_fallback") {
		return
	}
	defer yg.window_destroy(&window)
	fonts: Fake_Fonts
	f := open_default_font(16)
	defer render.font_destroy(f)
	render.font_set_finder(f, fake_fonts_finder(&fonts))
	tc: render.Text_Cache
	render.text_cache_init(&tc, 8, 512, 2048)
	defer render.text_cache_destroy(&tc)

	glyphs :: proc(
		tc: ^render.Text_Cache,
		f: ^render.Font,
		text: string,
		outline := 0,
	) -> []render.Run_Glyph {
		run := render.text_cache_run(tc, f, text, outline)
		return slice.clone(
			render.text_cache_glyphs(tc, run),
			context.temp_allocator,
		)
	}

	fill := glyphs(&tc, f, "a\u65E5b")
	if !testing.expect_value(t, len(fill), 3) {
		return
	}
	testing.expect_value(t, fill[0].font_slot, 0)
	testing.expect_value(t, fill[1].font_slot, 1)
	testing.expect_value(t, fill[2].font_slot, 0)
	testing.expect(t, fill[1].slot.w > 0)

	ring := glyphs(&tc, f, "a\u65E5b", 2)[1]
	testing.expect(t, ring.font_slot == 1 && ring.dw > fill[1].dw)
	testing.expect_value(t, ttf.GetFontOutline(f.handle), 0)
	testing.expect_value(t, ttf.GetFontOutline(f.fallbacks[0].handle), 0)
	// the outline is off again for the next text
	testing.expect_value(t, glyphs(&tc, f, "\u65E5")[0].dw, fill[1].dw)

	render.font_set_scale(f, 2)
	big := glyphs(&tc, f, "a\u65E5b")[1]
	testing.expect(t, abs(big.dw - 2 * fill[1].dw) <= 2)

	render.text_cache_remove_font(&tc, f.id)
	render.text_cache_remove_font(&tc, f.fallbacks[0].id)
	testing.expect_value(t, len(tc.entries), 0)
	testing.expect_value(t, len(tc.atlas.slots), 0)
}

@(test)
test_text_batch :: proc(t: ^testing.T) {
	window: yg.Window
	if !gl_test_window_init(t, &window, "test_batch") {
		return
	}
	defer yg.window_destroy(&window)
	r := window.renderer
	b := &r.text.batch
	quad: [4]render.Text_Vertex

	testing.expect(t, !render.text_batch_needs_flush(b, 1, true))
	render.text_batch_push(b, 7, true, quad)
	testing.expect(t, !render.text_batch_needs_flush(b, 7, true))
	testing.expect(t, render.text_batch_needs_flush(b, 8, true))
	testing.expect(t, render.text_batch_needs_flush(b, 7, false))
	b.quads = 0

	texture: u32
	gl.GenTextures(1, &texture)
	defer gl.DeleteTextures(1, &texture)
	for _ in 0 ..< render.MAX_TEXT_QUADS {
		render.text_batch_push(b, texture, false, quad)
	}
	testing.expect(t, render.text_batch_needs_flush(b, texture, false))
	render.renderer_flush(r)
	testing.expect_value(t, b.quads, 0)
	testing.expect_value(t, b.flushes, 1)
	testing.expect_value(t, b.flushed_quads, render.MAX_TEXT_QUADS)
	render.renderer_flush(r)
	testing.expect_value(t, b.flushes, 1)
	testing.expect_value(t, gl.GetError(), gl.NO_ERROR)
}
