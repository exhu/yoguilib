// Font face registry and `Font` cache.
//
// Two kinds of cached fonts: at the renderer's scaling, rescaled in place by
// `font_manager_set_scaling`, and at an explicit raster scale (canvas text),
// quantized to 1/8 steps. Face 0 is the embedded default font.
package render

import "base:runtime"
import "core:math"
import "core:slice"
import "core:strings"

Font_Face :: struct {
	name: string,
	// Borrowed font data, or an owned path if nil.
	data: []u8,
	path: string,
}

Font_Key :: struct {
	face:       int,
	size_milli: int,
	// Raster scale in 1/8 steps; 0 for the renderer's scaling.
	eighths:    int,
}

Cached_Font :: struct {
	font:     ^Font,
	last_use: u64,
}

// A remembered answer of the font finder.
Font_Lookup :: struct {
	file:  Font_File,
	found: bool,
}

// Do not move it after `font_manager_set_finder`: the fonts point to it.
Font_Manager :: struct {
	// Registered faces; face `i + 1` of `Font_Key`.
	faces:      [dynamic]Font_Face,
	cache:      map[Font_Key]Cached_Font,
	tick:       u64,
	finder:     Font_Finder,
	lookups:    map[rune]Font_Lookup,
	// Called with the id of a cached font (and of its fallbacks) right
	// before the manager destroys it.
	on_destroy: proc(data: rawptr, font_id: u64),
	data:       rawptr,
	allocator:  runtime.Allocator,
}

MAX_UNSCALED_FONTS :: 256
MAX_SCALED_FONTS :: 64
MAX_FONT_PT_SIZE :: 4096

font_manager_init :: proc(
	m: ^Font_Manager,
	allocator := context.allocator,
	loc := #caller_location,
) {
	m^ = {
		faces     = make([dynamic]Font_Face, allocator, loc),
		cache     = make(map[Font_Key]Cached_Font, allocator, loc),
		lookups   = make(map[rune]Font_Lookup, allocator, loc),
		allocator = allocator,
	}
}

// Destroys all cached fonts and forgets the faces. Safe on a zeroed one.
font_manager_destroy :: proc(m: ^Font_Manager) {
	for _, entry in m.cache {
		font_manager_destroy_font(m, entry.font)
	}
	delete(m.cache)
	for face in m.faces {
		delete(face.name, m.allocator)
		delete(face.path, m.allocator)
	}
	delete(m.faces)
	font_manager_clear_lookups(m)
	delete(m.lookups)
	m^ = {}
}

@(private = "file")
font_manager_destroy_font :: proc(m: ^Font_Manager, f: ^Font) {
	if m.on_destroy != nil {
		m.on_destroy(m.data, f.id)
		for fallback in f.fallbacks {
			m.on_destroy(m.data, fallback.id)
		}
	}
	font_destroy(f)
}

@(private = "file")
font_manager_clear_lookups :: proc(m: ^Font_Manager) {
	for _, lookup in m.lookups {
		delete(lookup.file.path, m.allocator)
	}
	clear(&m.lookups)
}

// Sets where characters missing in a font come from, for all fonts of the
// manager. Each character is looked up once. Set it before any text is drawn.
font_manager_set_finder :: proc(m: ^Font_Manager, finder: Font_Finder) {
	m.finder = finder
	font_manager_clear_lookups(m)
	for _, entry in m.cache {
		font_manager_attach_finder(m, entry.font)
	}
}

@(private = "file")
font_manager_attach_finder :: proc(m: ^Font_Manager, f: ^Font) {
	finder: Font_Finder
	if m.finder.find != nil {
		finder = {font_manager_find, m}
	}
	font_set_finder(f, finder)
}

// `finder` with remembered answers.
@(private = "file")
font_manager_find :: proc(
	data: rawptr,
	codepoint: rune,
) -> (
	Font_File,
	bool,
) {
	m := cast(^Font_Manager)data
	if known, ok := m.lookups[codepoint]; ok {
		return known.file, known.found
	}
	file, found := m.finder.find(m.finder.data, codepoint)
	file.path = strings.clone(file.path, m.allocator) if found else ""
	m.lookups[codepoint] = {file, found}
	return file, found
}

// Registers a face of TTF data in memory, which must stay alive until the
// manager is destroyed. Fonts cached for the name are destroyed.
font_manager_register_memory :: proc(
	m: ^Font_Manager,
	name: string,
	data: []u8,
	loc := #caller_location,
) {
	assert(len(data) > 0, "font data must not be empty", loc)
	font_manager_register(m, {name = name, data = data}, loc)
}

// `font_manager_register_memory` of a font file.
font_manager_register_file :: proc(
	m: ^Font_Manager,
	name, path: string,
	loc := #caller_location,
) {
	assert(len(path) > 0, "font path must not be empty", loc)
	font_manager_register(m, {name = name, path = path}, loc)
}

@(private = "file")
font_manager_register :: proc(
	m: ^Font_Manager,
	face: Font_Face,
	loc: runtime.Source_Code_Location,
) {
	assert(
		len(face.name) > 0 && face.name != "default",
		"font name must not be empty or \"default\"",
		loc,
	)
	path := strings.clone(face.path, m.allocator, loc)
	index := font_manager_face(m, face.name)
	if index == 0 {
		name := strings.clone(face.name, m.allocator, loc)
		append(&m.faces, Font_Face{name, face.data, path}, loc)
		return
	}
	dropped := make([dynamic]Font_Key, context.temp_allocator)
	for key in m.cache {
		if key.face == index {
			append(&dropped, key)
		}
	}
	for key in dropped {
		font_manager_drop(m, key)
	}
	old := &m.faces[index - 1]
	delete(old.path, m.allocator)
	old.data = face.data
	old.path = path
}

@(private = "file")
font_manager_drop :: proc(m: ^Font_Manager, key: Font_Key) {
	_, entry := delete_key(&m.cache, key)
	font_manager_destroy_font(m, entry.font)
}

// Index of the face `name`; 0 (the default face) for "", "default" and
// unregistered names.
font_manager_face :: proc(m: ^Font_Manager, name: string) -> int {
	for face, i in m.faces {
		if face.name == name {
			return i + 1
		}
	}
	return 0
}

// True for a registered face, "" and "default".
font_manager_has_font :: proc(m: ^Font_Manager, name: string) -> bool {
	return name == "" || name == "default" || font_manager_face(m, name) != 0
}

// Invalid sizes give the default one, huge ones are clamped.
@(private = "file")
font_sanitize_size :: proc(size: f32) -> f32 {
	if !is_finite(size) || size <= 0 {
		return DEFAULT_FONT_PT_SIZE
	}
	return min(size, MAX_FONT_PT_SIZE)
}

// Raster scale in 1/8 steps, in [1/8, 16] and such that the pixel size
// `size * scale` stays at most 1024.
font_scale_eighths :: proc(scale, size: f32) -> int {
	s := scale if is_finite(scale) && scale > 0 else 1
	s = min(s, 16, 1024 / size)
	return max(1, int(math.round(s * 8)))
}

// The cached font of `name` at `size` logical points, rasterized at
// `total_scale`; nil if it cannot be loaded. It is borrowed: a later lookup
// may evict it and registering its face destroys it.
font_manager_font :: proc(
	m: ^Font_Manager,
	size: f32,
	name: string,
	total_scale: f32,
) -> ^Font {
	pt := font_sanitize_size(size)
	return font_manager_lookup(m, name, pt, 0, total_scale)
}

// `font_manager_font` at a fixed raster scale, quantized to 1/8 steps, which
// `font_manager_set_scaling` does not change.
font_manager_font_at_scale :: proc(
	m: ^Font_Manager,
	size: f32,
	name: string,
	scale: f32,
) -> ^Font {
	pt := font_sanitize_size(size)
	eighths := font_scale_eighths(scale, pt)
	return font_manager_lookup(m, name, pt, eighths, f32(eighths) / 8)
}

@(private = "file")
font_manager_lookup :: proc(
	m: ^Font_Manager,
	name: string,
	size: f32,
	eighths: int,
	scale: f32,
) -> ^Font {
	face := font_manager_face(m, name)
	key := Font_Key{face, int(size * 1000 + 0.5), eighths}
	m.tick += 1
	if entry := &m.cache[key]; entry != nil {
		entry.last_use = m.tick
		return entry.font
	}
	font_manager_make_room(m, eighths != 0)

	data := DEFAULT_FONT
	path: string
	if face != 0 {
		data = m.faces[face - 1].data
		path = m.faces[face - 1].path
	}
	font: ^Font
	if data != nil {
		font = font_open_memory(data, size, scale, 0, m.allocator)
	} else {
		font = font_open_file(path, size, scale, 0, m.allocator)
	}
	if font == nil {
		return nil
	}
	font_manager_attach_finder(m, font)
	m.cache[key] = {font, m.tick}
	return font
}

// Evicts the oldest quarter of a full kind of cache.
@(private = "file")
font_manager_make_room :: proc(m: ^Font_Manager, scaled: bool) {
	Candidate :: struct {
		last_use: u64,
		key:      Font_Key,
	}
	limit := MAX_SCALED_FONTS if scaled else MAX_UNSCALED_FONTS
	if len(m.cache) < limit {
		return
	}
	candidates := make([dynamic]Candidate, context.temp_allocator)
	for key, entry in m.cache {
		if (key.eighths != 0) == scaled {
			append(&candidates, Candidate{entry.last_use, key})
		}
	}
	if len(candidates) < limit {
		return
	}
	slice.sort_by(candidates[:], proc(a, b: Candidate) -> bool {
		return a.last_use < b.last_use
	})
	for c in candidates[:limit / 4] {
		font_manager_drop(m, c.key)
	}
}

// Rasterizes the fonts which follow the renderer's scaling anew.
font_manager_set_scaling :: proc(m: ^Font_Manager, total_scale: f32) {
	for key, entry in m.cache {
		if key.eighths == 0 {
			font_set_scale(entry.font, total_scale)
		}
	}
}
