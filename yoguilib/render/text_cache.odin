// Glyph runs over a glyph atlas: one run per (font id, raster size, outline,
// string) in an LRU cache.
//
// Every hit and insert stamps the entry with an increasing tick, so a hit
// does not allocate. `text_cache_begin_frame` marks the start of a frame.
// When an insert finds `max_entries` runs, the oldest quarter of those not
// used in the frame is removed. Runs used in the frame are kept, so a frame
// drawing more than `max_entries` strings grows the cache instead of
// thrashing; at twice `max_entries` the oldest are removed anyway.
//
// The glyphs of all runs are spans of one pool, which is compacted or grown
// when a span does not fit at its end.
package render

import "base:runtime"
import "core:slice"
import "core:strings"
import sdl "vendor:sdl3"

MAX_TEXT_RUNS :: 2048

// One glyph of a run: its pixel rect relative to the run origin, and the
// part of its atlas slot it samples. `slot.w == 0` draws nothing.
Run_Glyph :: struct {
	dx, dy:       i32,
	dw, dh:       i16,
	glyph:        u32,
	// Font that has the glyph: 0 the font of the run, `i + 1` its fallback.
	font_slot:    u8,
	slot:         Glyph_Slot,
	src_x, src_y: i16,
	src_w, src_h: i16,
}

// Laid out text.
Text_Run :: struct {
	// Text area in pixels (includes the outline ring).
	width, height:    int,
	// Span of the glyphs in the pool, see `text_cache_glyphs`.
	offset, count:    int,
	// Atlas generation the slots belong to.
	atlas_generation: u64,
}

// `Text_Run.atlas_generation` of a run whose slots are incomplete.
UNRESOLVED_GENERATION :: max(u64)

Text_Key :: struct {
	font_id: u64,
	size:    f32,
	outline: i32,
	// Owned by the cache in stored keys.
	text:    string,
}

Text_Entry :: struct {
	run:      Text_Run,
	last_use: u64,
}

// Do not move it after `text_cache_init` if the atlas hook is set.
Text_Cache :: struct {
	entries:       map[Text_Key]Text_Entry,
	atlas:         Glyph_Atlas,
	pool:          []Run_Glyph,
	pool_used:     int,
	live_glyphs:   int,
	max_entries:   int,
	tick:          u64,
	// First tick of the current frame.
	frame_start:   u64,
	// Nothing to evict until the next frame.
	no_stale:      bool,
	logged_thrash: bool,
	compactions:   int,
	allocator:     runtime.Allocator,
}

// The atlas texture is created on first use.
text_cache_init :: proc(
	tc: ^Text_Cache,
	max_entries, atlas_initial, atlas_max: int,
	allocator := context.allocator,
	loc := #caller_location,
) {
	assert(max_entries > 0, "max_entries must be positive", loc)
	tc^ = {
		entries     = make(map[Text_Key]Text_Entry, allocator, loc),
		max_entries = max_entries,
		allocator   = allocator,
	}
	glyph_atlas_init(&tc.atlas, atlas_initial, atlas_max, allocator, loc)
}

// Safe on a zeroed cache.
text_cache_destroy :: proc(tc: ^Text_Cache) {
	text_cache_drop_runs(tc)
	delete(tc.entries)
	glyph_atlas_destroy(&tc.atlas)
	tc^ = {}
}

// Removes every run and frees the atlas texture.
text_cache_clear :: proc(tc: ^Text_Cache) {
	text_cache_drop_runs(tc)
	glyph_atlas_release(&tc.atlas)
}

@(private = "file")
text_cache_drop_runs :: proc(tc: ^Text_Cache) {
	for key in tc.entries {
		delete(key.text, tc.allocator)
	}
	clear(&tc.entries)
	delete(tc.pool, tc.allocator)
	tc.pool = nil
	tc.pool_used = 0
	tc.live_glyphs = 0
	tc.no_stale = false
	tc.logged_thrash = false
}

// Runs used from now on are kept until the next frame.
text_cache_begin_frame :: proc(tc: ^Text_Cache) {
	tc.frame_start = tc.tick + 1
	tc.no_stale = false
}

// The glyphs of a run, valid as long as the run.
text_cache_glyphs :: proc(tc: ^Text_Cache, run: ^Text_Run) -> []Run_Glyph {
	return tc.pool[run.offset:][:run.count]
}

@(private = "file")
text_key :: proc(f: ^Font, text: string, outline: int) -> Text_Key {
	return {f.id, font_scaled_size(f), i32(outline), text}
}

text_cache_contains :: proc(
	tc: ^Text_Cache,
	f: ^Font,
	text: string,
	outline := 0,
) -> bool {
	return f != nil && text_key(f, text, outline) in tc.entries
}

// Removes the runs and glyphs of font `font_id`, before it is destroyed.
text_cache_remove_font :: proc(tc: ^Text_Cache, font_id: u64) {
	keys := make([dynamic]Text_Key, context.temp_allocator)
	for key in tc.entries {
		if key.font_id == font_id {
			append(&keys, key)
		}
	}
	for key in keys {
		text_cache_remove(tc, key)
	}
	glyph_atlas_remove_font(&tc.atlas, font_id)
}

// The run of `text` with outline `outline` (0 for the glyph fill, else a ring
// that many pixels larger per side), laid out on a miss; its slots are
// resolved again if the atlas changed. Nil for a nil font, empty text or a
// layout failure. The run is valid until the next call, which may also grow
// or clear the atlas: draw it right away.
text_cache_run :: proc(
	tc: ^Text_Cache,
	f: ^Font,
	text: string,
	outline := 0,
) -> ^Text_Run {
	if f == nil || len(text) == 0 || outline < 0 {
		return nil
	}
	key := text_key(f, text, outline)
	if entry := &tc.entries[key]; entry != nil {
		tc.tick += 1
		entry.last_use = tc.tick
		run := &entry.run
		if run.count > 0 && run.atlas_generation != tc.atlas.generation {
			if outline > 0 && !font_set_outline(f, outline) {
				return nil
			}
			text_cache_resolve(tc, f, outline, run)
			if outline > 0 {
				font_set_outline(f, 0)
			}
		}
		return run
	}

	font_ensure_coverage(f, text)
	if outline > 0 && !font_set_outline(f, outline) {
		return nil
	}
	// the font is shared: its outline is off outside of this proc
	defer if outline > 0 {
		font_set_outline(f, 0)
	}
	layout, ok := ttf_layout_create(f.handle, text)
	if !ok {
		return nil
	}
	defer ttf_layout_destroy(&layout)
	return text_cache_insert(tc, f, key, outline, layout)
}

@(private = "file")
text_cache_insert :: proc(
	tc: ^Text_Cache,
	f: ^Font,
	key: Text_Key,
	outline: int,
	layout: Ttf_Layout,
) -> ^Text_Run {
	if len(tc.entries) >= tc.max_entries {
		text_cache_evict(tc)
	}
	run := Text_Run {
		width            = layout.width,
		height           = layout.height,
		count            = layout.count,
		atlas_generation = tc.atlas.generation,
	}
	if run.count > 0 {
		run.offset = text_cache_alloc_span(tc, run.count)
		text_cache_fill(tc, f, outline, layout, &run)
		text_cache_resolve(tc, f, outline, &run)
	}
	tc.live_glyphs += run.count
	stored := key
	stored.text = strings.clone(key.text, tc.allocator)
	tc.tick += 1
	tc.entries[stored] = {run, tc.tick}
	return &(&tc.entries[stored]).run
}

// SDL_ttf lays outlined glyphs out `outline` pixels right and below the top
// left of their images, so the position is shifted back.
@(private = "file")
text_cache_fill :: proc(
	tc: ^Text_Cache,
	f: ^Font,
	outline: int,
	layout: Ttf_Layout,
	run: ^Text_Run,
) {
	glyphs := text_cache_glyphs(tc, run)
	index := 0
	for &g in glyphs {
		q, ok := ttf_layout_next(layout, &index)
		assert(ok)
		font_slot := 0
		if q.font != f.handle {
			for fallback, i in f.fallbacks {
				if q.font == fallback.handle {
					font_slot = i + 1
					break
				}
			}
			assert(font_slot > 0, "glyph of an unknown font")
		}
		g = {
			dx        = q.dst.x - i32(outline),
			dy        = q.dst.y - i32(outline),
			dw        = i16(q.dst.w),
			dh        = i16(q.dst.h),
			glyph     = q.glyph,
			font_slot = u8(font_slot),
			src_x     = i16(q.src.x),
			src_y     = i16(q.src.y),
			src_w     = i16(q.src.w),
			src_h     = i16(q.src.h),
		}
	}
}

// Resolves the atlas slot of every glyph of `run` (the outline of the font is
// set). Starts again while the atlas grows; if it is reset twice at its
// largest size the run stays empty and unresolved, to be tried again.
@(private = "file")
text_cache_resolve :: proc(
	tc: ^Text_Cache,
	f: ^Font,
	outline: int,
	run: ^Text_Run,
) {
	glyphs := text_cache_glyphs(tc, run)
	retried := false
	for {
		generation := tc.atlas.generation
		size := tc.atlas.size
		changed := false
		for &g in glyphs {
			font := f if g.font_slot == 0 else f.fallbacks[g.font_slot - 1]
			slot, ok := glyph_atlas_slot(&tc.atlas, font, outline, g.glyph)
			if tc.atlas.generation != generation {
				changed = true
				break
			}
			g.slot = slot if ok else {}
		}
		if !changed {
			run.atlas_generation = generation
			return
		}
		if tc.atlas.size > size {
			retried = false
		} else if !retried {
			retried = true
		} else {
			break
		}
	}
	for &g in glyphs {
		g.slot = {}
	}
	run.atlas_generation = UNRESOLVED_GENERATION
	if !tc.logged_thrash {
		tc.logged_thrash = true
		sdl.Log("yoguilib: glyph atlas full, text not drawn")
	}
}

@(private = "file")
text_cache_alloc_span :: proc(tc: ^Text_Cache, count: int) -> int {
	if tc.live_glyphs == 0 {
		tc.pool_used = 0
	}
	if tc.pool_used + count > len(tc.pool) {
		needed := tc.live_glyphs + count
		if tc.pool_used > tc.live_glyphs && needed * 4 <= len(tc.pool) * 3 {
			text_cache_compact(tc)
		} else {
			text_cache_grow(tc, needed)
		}
	}
	offset := tc.pool_used
	tc.pool_used += count
	return offset
}

// Moves the spans to the start of the pool, in place.
@(private = "file")
text_cache_compact :: proc(tc: ^Text_Cache) {
	runs := make([dynamic]^Text_Run, context.temp_allocator)
	for _, &entry in tc.entries {
		append(&runs, &entry.run)
	}
	slice.sort_by(runs[:], proc(a, b: ^Text_Run) -> bool {
		return a.offset < b.offset
	})
	end := 0
	for run in runs {
		if end != run.offset {
			copy(tc.pool[end:], text_cache_glyphs(tc, run))
			run.offset = end
		}
		end += run.count
	}
	assert(end == tc.live_glyphs)
	tc.pool_used = end
	tc.compactions += 1
}

@(private = "file")
text_cache_grow :: proc(tc: ^Text_Cache, needed: int) {
	target := needed + needed / 3 + 1
	capacity := len(tc.pool) * 2
	if capacity == 0 {
		capacity = max(64, min(4096, tc.max_entries * 16))
	}
	for capacity < target {
		capacity *= 2
	}
	pool := make([]Run_Glyph, capacity, tc.allocator)
	end := 0
	for _, &entry in tc.entries {
		copy(pool[end:], text_cache_glyphs(tc, &entry.run))
		entry.run.offset = end
		end += entry.run.count
	}
	assert(end == tc.live_glyphs)
	delete(tc.pool, tc.allocator)
	tc.pool = pool
	tc.pool_used = end
}

@(private = "file")
text_cache_evict :: proc(tc: ^Text_Cache) {
	Candidate :: struct {
		last_use: u64,
		key:      Text_Key,
	}
	// At the cap every run is a candidate; stale ones still sort first.
	at_cap := len(tc.entries) >= 2 * tc.max_entries
	if !at_cap && tc.no_stale {
		return
	}
	candidates := make([dynamic]Candidate, context.temp_allocator)
	for key, entry in tc.entries {
		if at_cap || entry.last_use < tc.frame_start {
			append(&candidates, Candidate{entry.last_use, key})
		}
	}
	if !at_cap && len(candidates) == 0 {
		tc.no_stale = true
		return
	}
	slice.sort_by(candidates[:], proc(a, b: Candidate) -> bool {
		return a.last_use < b.last_use
	})
	count := min(max(1, tc.max_entries / 4), len(candidates))
	for c in candidates[:count] {
		text_cache_remove(tc, c.key)
	}
}

@(private = "file")
text_cache_remove :: proc(tc: ^Text_Cache, key: Text_Key) {
	stored, entry := delete_key(&tc.entries, key)
	delete(stored.text, tc.allocator)
	tc.live_glyphs -= entry.run.count
	if tc.live_glyphs == 0 {
		tc.pool_used = 0
	}
}
