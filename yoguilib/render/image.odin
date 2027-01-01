// CPU-side images. Needs no GL context. PNG and BMP load through SDL; for
// other formats see the `image_ext` package.
package render

import "base:runtime"
import "core:strings"
import sdl "vendor:sdl3"

// RGBA8 with straight (non-premultiplied) alpha, rows top-down with a tight
// pitch of `width * 4`. The zero value is empty.
Image :: struct {
	width:     int,
	height:    int,
	pixels:    []u8,
	allocator: runtime.Allocator,
}

// A transparent image; free with `image_destroy`.
image_make :: proc(
	width, height: int,
	allocator := context.allocator,
	loc := #caller_location,
) -> Image {
	assert(width >= 0 && height >= 0, "image size must not be negative", loc)
	return {
		width,
		height,
		make([]u8, width * height * 4, allocator, loc),
		allocator,
	}
}

// Safe on a zeroed image and to call more than once.
image_destroy :: proc(image: ^Image, loc := #caller_location) {
	delete(image.pixels, image.allocator, loc)
	image^ = {}
}

image_is_empty :: proc(image: Image) -> bool {
	return image.width == 0 || image.height == 0
}

// Flips the rows in place.
image_flip_vertical :: proc(image: ^Image) {
	row := image.width * 4
	for y in 0 ..< image.height / 2 {
		top := y * row
		bottom := (image.height - 1 - y) * row
		for i in 0 ..< row {
			p := image.pixels
			p[top + i], p[bottom + i] = p[bottom + i], p[top + i]
		}
	}
}

// Copies a surface of any format. The surface stays the caller's.
image_from_surface :: proc(
	surface: ^sdl.Surface,
	allocator := context.allocator,
	loc := #caller_location,
) -> (
	image: Image,
	ok: bool,
) {
	converted := sdl.ConvertSurface(surface, .RGBA32)
	if converted == nil {
		sdl.Log("yoguilib: cannot convert an image: %s", sdl.GetError())
		return
	}
	defer sdl.DestroySurface(converted)
	w, h, pitch := int(converted.w), int(converted.h), int(converted.pitch)
	if w <= 0 || h <= 0 || converted.pixels == nil || pitch < w * 4 {
		sdl.Log("yoguilib: invalid image surface")
		return
	}
	image = image_make(w, h, allocator, loc)
	source := ([^]u8)(converted.pixels)
	for y in 0 ..< h {
		copy(image.pixels[y * w * 4:][:w * 4], source[y * pitch:][:w * 4])
	}
	return image, true
}

// Loads a PNG or BMP file. On failure logs the reason and returns false.
image_load_file :: proc(
	path: string,
	allocator := context.allocator,
	loc := #caller_location,
) -> (
	image: Image,
	ok: bool,
) {
	cpath := strings.clone_to_cstring(path, context.temp_allocator)
	return image_load_stream(sdl.IOFromFile(cpath, "rb"), allocator, loc)
}

// Decodes a PNG or BMP from memory; `data` is not retained. On failure logs
// the reason and returns false.
image_load_memory :: proc(
	data: []u8,
	allocator := context.allocator,
	loc := #caller_location,
) -> (
	image: Image,
	ok: bool,
) {
	if len(data) == 0 {
		sdl.Log("yoguilib: cannot decode an empty image")
		return
	}
	stream := sdl.IOFromConstMem(raw_data(data), len(data))
	return image_load_stream(stream, allocator, loc)
}

// Closes `stream` (nil if it could not be opened).
@(private = "file")
image_load_stream :: proc(
	stream: ^sdl.IOStream,
	allocator: runtime.Allocator,
	loc: runtime.Source_Code_Location,
) -> (
	image: Image,
	ok: bool,
) {
	surface: ^sdl.Surface
	if stream != nil {
		surface = sdl.LoadSurface_IO(stream, true)
	}
	if surface == nil {
		sdl.Log("yoguilib: cannot load an image: %s", sdl.GetError())
		return
	}
	defer sdl.DestroySurface(surface)
	return image_from_surface(surface, allocator, loc)
}

// Returns false and logs the reason on failure, including an empty image.
image_save_png :: proc(image: Image, path: string) -> bool {
	if image_is_empty(image) || path == "" {
		sdl.Log("yoguilib: cannot save an empty image or to an empty path")
		return false
	}
	cpath := strings.clone_to_cstring(path, context.temp_allocator)
	surface := sdl.CreateSurfaceFrom(
		i32(image.width),
		i32(image.height),
		.RGBA32,
		raw_data(image.pixels),
		i32(image.width * 4),
	)
	defer sdl.DestroySurface(surface)
	if surface == nil || !sdl.SavePNG(surface, cpath) {
		sdl.Log("yoguilib: cannot save an image: %s", sdl.GetError())
		return false
	}
	return true
}
