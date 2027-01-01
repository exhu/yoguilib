// Text drawing and measuring of the renderer.
//
// Consecutive texts are batched: the batch is submitted by `renderer_flush`,
// through the renderer's flush hook, and before the atlas changes.
package render

import "core:math"

Text_State :: struct {
	cache:        Text_Cache,
	fonts:        Font_Manager,
	batch:        Text_Batch,
	// Borrowed from the caller; nil for the managed default font.
	default_font: ^Font,
}

@(private)
renderer_text_init :: proc(r: ^Renderer, loc := #caller_location) -> bool {
	t := &r.text
	if !text_batch_init(&t.batch, &r.programs, r.allocator) {
		return false
	}
	largest := min(4096, r.max_target_size)
	text_cache_init(
		&t.cache,
		MAX_TEXT_RUNS,
		min(512, largest),
		largest,
		r.allocator,
		loc,
	)
	t.cache.atlas.before_reset = renderer_text_flush
	t.cache.atlas.data = r
	font_manager_init(&t.fonts, r.allocator, loc)
	t.fonts.data = &t.cache
	t.fonts.on_destroy = proc(data: rawptr, font_id: u64) {
		text_cache_remove_font(cast(^Text_Cache)data, font_id)
	}
	r.flush_hook = renderer_text_flush
	r.flush_data = r
	return true
}

// Queued text is dropped.
@(private)
renderer_text_destroy :: proc(r: ^Renderer) {
	t := &r.text
	r.flush_hook = nil
	t.cache.atlas.before_reset = nil
	t.fonts.on_destroy = nil
	text_batch_destroy(&t.batch)
	text_cache_destroy(&t.cache)
	font_manager_destroy(&t.fonts)
	t.default_font = nil
}

@(private = "file")
renderer_text_flush :: proc(data: rawptr) {
	r := cast(^Renderer)data
	text_batch_flush(&r.text.batch, &r.programs, renderer_logic_size(r))
}

@(private)
renderer_text_scaling_changed :: proc(r: ^Renderer) {
	scale := renderer_scaling(r)
	font_manager_set_scaling(&r.text.fonts, scale)
	if r.text.default_font != nil {
		font_set_scale(r.text.default_font, scale)
	}
}

// The managed font of `name` ("" or "default" for the built-in one, as for
// unregistered names) at `size` logical points; nil if it cannot be loaded.
// It is borrowed: a later lookup may evict it, registering its name destroys
// it.
renderer_font :: proc(r: ^Renderer, size: f32, name := "") -> ^Font {
	return font_manager_font(&r.text.fonts, size, name, renderer_scaling(r))
}

// A managed font at a fixed raster scale, for canvas text.
renderer_font_at_scale :: proc(
	r: ^Renderer,
	size: f32,
	name: string,
	scale: f32,
) -> ^Font {
	return font_manager_font_at_scale(&r.text.fonts, size, name, scale)
}

// The font used when none is given.
renderer_default_font :: proc(r: ^Renderer) -> ^Font {
	if r.text.default_font != nil {
		return r.text.default_font
	}
	return renderer_font(r, DEFAULT_FONT_PT_SIZE)
}

// Sets the default font (nil restores the built-in one). It stays owned by
// the caller, who must keep it alive while set; the renderer rescales it.
renderer_set_default_font :: proc(r: ^Renderer, f: ^Font) {
	r.text.default_font = f
}

// A font of TTF data in memory at the renderer's current scaling, owned by
// the caller: free with `font_destroy`. The data must stay alive.
renderer_create_font :: proc(
	r: ^Renderer,
	data: []u8,
	size: f32,
	allocator := context.allocator,
	loc := #caller_location,
) -> ^Font {
	scale := renderer_scaling(r)
	return font_open_memory(data, size, scale, 0, allocator, loc)
}

// Sets where characters missing in a managed font come from; the zero value
// for nowhere. Set it before any text is measured or drawn.
renderer_set_font_finder :: proc(r: ^Renderer, finder: Font_Finder) {
	font_manager_set_finder(&r.text.fonts, finder)
}

// Names TTF data in memory, which must stay alive as long as the renderer.
renderer_register_font_memory :: proc(
	r: ^Renderer,
	name: string,
	data: []u8,
	loc := #caller_location,
) {
	font_manager_register_memory(&r.text.fonts, name, data, loc)
}

// Names a font file.
renderer_register_font_file :: proc(
	r: ^Renderer,
	name, path: string,
	loc := #caller_location,
) {
	font_manager_register_file(&r.text.fonts, name, path, loc)
}

renderer_has_font :: proc(r: ^Renderer, name: string) -> bool {
	return font_manager_has_font(&r.text.fonts, name)
}

// Drops the cached text runs and frees the glyph atlas texture.
renderer_clear_text_cache :: proc(r: ^Renderer) {
	renderer_flush(r)
	text_cache_clear(&r.text.cache)
}

// The cached run of `text`, see `text_cache_run`; `f` nil for the default
// font.
renderer_text_run :: proc(
	r: ^Renderer,
	text: string,
	f: ^Font = nil,
	outline := 0,
) -> ^Text_Run {
	if len(text) == 0 {
		return nil
	}
	font := f if f != nil else renderer_default_font(r)
	return text_cache_run(&r.text.cache, font, text, outline)
}

// Queues a run with its top left at `pos`, snapped to whole pixels. Nil
// draws nothing.
renderer_draw_text_run :: proc(
	r: ^Renderer,
	run: ^Text_Run,
	pos: Point,
	color: Color,
	stencil_clip := false,
) {
	t := &r.text
	texture := t.cache.atlas.texture
	if run == nil || texture == 0 {
		return
	}
	scale := renderer_scaling(r)
	screen := Point{math.round(pos.x * scale), math.round(pos.y * scale)}
	texel := 1 / f32(t.cache.atlas.size)
	packed: [4]u8
	for v, i in color {
		packed[i] = u8(clamp(v, 0, 1) * 255 + 0.5)
	}
	glyphs := text_cache_glyphs(&t.cache, run)
	// a run is not split if it fits in a batch of its own
	if text_batch_needs_flush(&t.batch, texture, stencil_clip, len(glyphs)) {
		renderer_text_flush(r)
	}
	for g in glyphs {
		if g.slot.w <= 0 {
			continue
		}
		if text_batch_needs_flush(&t.batch, texture, stencil_clip) {
			renderer_text_flush(r)
		}
		x0 := (screen.x + f32(g.dx)) / scale
		y0 := (screen.y + f32(g.dy)) / scale
		x1 := (screen.x + f32(g.dx) + f32(g.dw)) / scale
		y1 := (screen.y + f32(g.dy) + f32(g.dh)) / scale
		left := f32(g.slot.x) + f32(g.src_x)
		top := f32(g.slot.y) + f32(g.src_y)
		u0, v0 := left * texel, top * texel
		u1 := (left + f32(g.src_w)) * texel
		v1 := (top + f32(g.src_h)) * texel
		text_batch_push(
			&t.batch,
			texture,
			stencil_clip,
			{
				{x0, y0, u0, v0, packed},
				{x1, y0, u1, v0, packed},
				{x0, y1, u0, v1, packed},
				{x1, y1, u1, v1, packed},
			},
		)
	}
}

// Draws `text` with its top left at `pos`; `f` nil for the default font.
renderer_draw_text :: proc(
	r: ^Renderer,
	text: string,
	pos: Point,
	color := WHITE,
	f: ^Font = nil,
) {
	renderer_draw_text_run(r, renderer_text_run(r, text, f), pos, color)
}

// `renderer_draw_text` with the managed font of `renderer_font`.
renderer_draw_text_by_name :: proc(
	r: ^Renderer,
	text: string,
	pos: Point,
	color: Color,
	size: f32,
	name := "",
) {
	renderer_draw_text(r, text, pos, color, renderer_font(r, size, name))
}

// Size of `text` in logic units; `f` nil for the default font.
renderer_measure_text :: proc(
	r: ^Renderer,
	text: string,
	f: ^Font = nil,
) -> Point {
	if len(text) == 0 {
		return {}
	}
	font := f if f != nil else renderer_default_font(r)
	if font == nil {
		return {}
	}
	return renderer_logic_from_pixels(r, font_measure(font, text))
}

// `renderer_measure_text` with the managed font of `renderer_font`.
renderer_measure_text_by_name :: proc(
	r: ^Renderer,
	text: string,
	size: f32,
	name := "",
) -> Point {
	return renderer_measure_text(r, text, renderer_font(r, size, name))
}
