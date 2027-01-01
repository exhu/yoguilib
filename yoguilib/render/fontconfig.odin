// Finds installed fonts for characters that a font lacks, through
// fontconfig, which is loaded on first use. Without it nothing is found.
// Main thread only.
package render

import "core:c"
import "core:strings"
import sdl "vendor:sdl3"

@(private = "file")
Fc_Config :: struct {}
@(private = "file")
Fc_Pattern :: struct {}
@(private = "file")
Fc_Char_Set :: struct {}

@(private = "file")
Fc_Bool :: c.int

@(private = "file")
Fc_Result :: enum c.int {
	Match,
	No_Match,
	Type_Mismatch,
	No_Id,
	Out_Of_Memory,
}

@(private = "file")
FC_MATCH_PATTERN :: c.int(0)

@(private = "file")
Fontconfig :: struct {
	FcInitLoadConfigAndFonts: proc "c" () -> ^Fc_Config,
	FcPatternCreate:          proc "c" () -> ^Fc_Pattern,
	FcPatternDestroy:         proc "c" (p: ^Fc_Pattern),
	FcCharSetCreate:          proc "c" () -> ^Fc_Char_Set,
	FcCharSetDestroy:         proc "c" (s: ^Fc_Char_Set),
	FcCharSetAddChar:         proc "c" (s: ^Fc_Char_Set, ch: u32) -> Fc_Bool,
	FcCharSetHasChar:         proc "c" (s: ^Fc_Char_Set, ch: u32) -> Fc_Bool,
	FcPatternAddCharSet:      proc "c" (
		p: ^Fc_Pattern,
		object: cstring,
		s: ^Fc_Char_Set,
	) -> Fc_Bool,
	FcPatternAddString:       proc "c" (
		p: ^Fc_Pattern,
		object, value: cstring,
	) -> Fc_Bool,
	FcPatternAddBool:         proc "c" (
		p: ^Fc_Pattern,
		object: cstring,
		value: Fc_Bool,
	) -> Fc_Bool,
	FcConfigSubstitute:       proc "c" (
		config: ^Fc_Config,
		p: ^Fc_Pattern,
		kind: c.int,
	) -> Fc_Bool,
	FcDefaultSubstitute:      proc "c" (p: ^Fc_Pattern),
	FcFontMatch:              proc "c" (
		config: ^Fc_Config,
		p: ^Fc_Pattern,
		result: ^Fc_Result,
	) -> ^Fc_Pattern,
	FcPatternGetCharSet:      proc "c" (
		p: ^Fc_Pattern,
		object: cstring,
		n: c.int,
		s: ^^Fc_Char_Set,
	) -> Fc_Result,
	FcPatternGetBool:         proc "c" (
		p: ^Fc_Pattern,
		object: cstring,
		n: c.int,
		value: ^Fc_Bool,
	) -> Fc_Result,
	FcPatternGetString:       proc "c" (
		p: ^Fc_Pattern,
		object: cstring,
		n: c.int,
		value: ^cstring,
	) -> Fc_Result,
	FcPatternGetInteger:      proc "c" (
		p: ^Fc_Pattern,
		object: cstring,
		n: c.int,
		value: ^c.int,
	) -> Fc_Result,
}

@(private = "file")
fc: Fontconfig
@(private = "file")
fc_config: ^Fc_Config
@(private = "file")
fc_tried: bool

// A finder of installed fonts. The first search takes some milliseconds.
system_font_finder :: proc() -> Font_Finder {
	return {find = system_font_find}
}

// An installed scalable font without colors which has `codepoint`. The path
// is in the temporary allocator.
system_font_find :: proc(
	_: rawptr,
	codepoint: rune,
) -> (
	file: Font_File,
	ok: bool,
) {
	if !fc_tried {
		fc_tried = true
		fc_load()
	}
	if fc_config == nil {
		return
	}
	pattern := fc_create_pattern(u32(codepoint))
	if pattern == nil {
		return
	}
	result := Fc_Result.No_Match
	font := fc.FcFontMatch(fc_config, pattern, &result)
	fc.FcPatternDestroy(pattern)
	if font == nil {
		return
	}
	defer fc.FcPatternDestroy(font)
	if !fc_is_usable(font, u32(codepoint)) {
		return
	}
	path: cstring
	if fc.FcPatternGetString(font, "file", 0, &path) != .Match {
		return
	}
	index: c.int
	fc.FcPatternGetInteger(font, "index", 0, &index)
	file.path = strings.clone_from_cstring(path, context.temp_allocator)
	// the upper bits are a variable font instance
	file.face_index = int(index & 0xFFFF)
	return file, true
}

// The library stays loaded, and its configuration, for the whole run.
@(private = "file")
fc_load :: proc() {
	lib := sdl.LoadObject("libfontconfig.so.1")
	symbols := [?]struct {
		name: cstring,
		slot: rawptr,
	} {
		{"FcInitLoadConfigAndFonts", &fc.FcInitLoadConfigAndFonts},
		{"FcPatternCreate", &fc.FcPatternCreate},
		{"FcPatternDestroy", &fc.FcPatternDestroy},
		{"FcCharSetCreate", &fc.FcCharSetCreate},
		{"FcCharSetDestroy", &fc.FcCharSetDestroy},
		{"FcCharSetAddChar", &fc.FcCharSetAddChar},
		{"FcCharSetHasChar", &fc.FcCharSetHasChar},
		{"FcPatternAddCharSet", &fc.FcPatternAddCharSet},
		{"FcPatternAddString", &fc.FcPatternAddString},
		{"FcPatternAddBool", &fc.FcPatternAddBool},
		{"FcConfigSubstitute", &fc.FcConfigSubstitute},
		{"FcDefaultSubstitute", &fc.FcDefaultSubstitute},
		{"FcFontMatch", &fc.FcFontMatch},
		{"FcPatternGetCharSet", &fc.FcPatternGetCharSet},
		{"FcPatternGetBool", &fc.FcPatternGetBool},
		{"FcPatternGetString", &fc.FcPatternGetString},
		{"FcPatternGetInteger", &fc.FcPatternGetInteger},
	}
	complete := lib != nil
	for symbol in symbols {
		if !complete {
			break
		}
		address := sdl.LoadFunction(lib, symbol.name)
		(cast(^rawptr)symbol.slot)^ = rawptr(address)
		complete = address != nil
	}
	if complete {
		fc_config = fc.FcInitLoadConfigAndFonts()
	}
	if fc_config == nil {
		sdl.Log(
			"yoguilib: system fonts cannot be searched for missing characters",
		)
	}
}

// Returns nil if there is no memory.
@(private = "file")
fc_create_pattern :: proc(codepoint: u32) -> ^Fc_Pattern {
	pattern := fc.FcPatternCreate()
	chars := fc.FcCharSetCreate()
	ok :=
		pattern != nil &&
		chars != nil &&
		fc.FcCharSetAddChar(chars, codepoint) != 0 &&
		fc.FcPatternAddCharSet(pattern, "charset", chars) != 0 &&
		fc.FcPatternAddString(pattern, "family", "sans-serif") != 0 &&
		fc.FcPatternAddBool(pattern, "color", 0) != 0 &&
		fc.FcPatternAddBool(pattern, "scalable", 1) != 0 &&
		fc.FcConfigSubstitute(fc_config, pattern, FC_MATCH_PATTERN) != 0
	if chars != nil {
		// the pattern has its own reference
		fc.FcCharSetDestroy(chars)
	}
	if !ok {
		if pattern != nil {
			fc.FcPatternDestroy(pattern)
		}
		return nil
	}
	// adds the language, among others
	fc.FcDefaultSubstitute(pattern)
	return pattern
}

// FcFontMatch returns the closest font even if it lacks what was asked for.
@(private = "file")
fc_is_usable :: proc(font: ^Fc_Pattern, codepoint: u32) -> bool {
	chars: ^Fc_Char_Set
	if fc.FcPatternGetCharSet(font, "charset", 0, &chars) != .Match ||
	   fc.FcCharSetHasChar(chars, codepoint) == 0 {
		return false
	}
	color, scalable: Fc_Bool
	fc.FcPatternGetBool(font, "color", 0, &color)
	fc.FcPatternGetBool(font, "scalable", 0, &scalable)
	return color == 0 && scalable == 1
}
