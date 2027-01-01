package tests

// Images need no GL context. Files go to the build directory.

import "core:os"
import "core:testing"
import sdl "vendor:sdl3"

import "../yoguilib/image_ext"
import "../yoguilib/render"

@(private = "file")
test_pattern :: proc() -> render.Image {
	img := render.image_make(3, 2)
	for &b, i in img.pixels {
		b = u8(i * 10 + 5)
	}
	return img
}

@(private = "file")
expect_same :: proc(
	t: ^testing.T,
	img, want: render.Image,
	loc := #caller_location,
) {
	testing.expect_value(t, img.width, want.width, loc = loc)
	testing.expect_value(t, img.height, want.height, loc = loc)
	testing.expect_value(t, string(img.pixels), string(want.pixels), loc = loc)
}

@(test)
test_image_make_and_flip :: proc(t: ^testing.T) {
	img := render.image_make(2, 3)
	defer render.image_destroy(&img)
	testing.expect_value(t, len(img.pixels), 24)
	for b in img.pixels {
		testing.expect_value(t, b, 0)
	}
	for y in 0 ..< 3 {
		img.pixels[y * 8] = u8(10 + y)
	}
	render.image_flip_vertical(&img)
	testing.expect_value(
		t,
		[3]u8{img.pixels[0], img.pixels[8], img.pixels[16]},
		[3]u8{12, 11, 10},
	)

	empty := render.image_make(0, 0)
	testing.expect(t, render.image_is_empty(empty))
	render.image_flip_vertical(&empty)
	render.image_destroy(&empty)
	render.image_destroy(&empty)
}

@(test)
test_image_png_round_trip :: proc(t: ^testing.T) {
	path :: "build/test/image_round_trip.png"
	img := test_pattern()
	defer render.image_destroy(&img)
	testing.expect(t, render.image_save_png(img, path))
	defer os.remove(path)

	loaded, ok := render.image_load_file(path)
	defer render.image_destroy(&loaded)
	testing.expect(t, ok)
	expect_same(t, loaded, img)

	data, err := os.read_entire_file(path, context.allocator)
	defer delete(data)
	testing.expect(t, err == nil)
	decoded, decoded_ok := render.image_load_memory(data)
	defer render.image_destroy(&decoded)
	testing.expect(t, decoded_ok)
	expect_same(t, decoded, img)

	ext, ext_ok := image_ext.load_file(path)
	defer render.image_destroy(&ext)
	testing.expect(t, ext_ok)
	expect_same(t, ext, img)
}

@(test)
test_image_loads_bmp :: proc(t: ^testing.T) {
	path :: "build/test/image.bmp"
	// opaque red, green / blue, white
	pixels := [16]u8 {
		255,
		0,
		0,
		255,
		0,
		255,
		0,
		255,
		0,
		0,
		255,
		255,
		255,
		255,
		255,
		255,
	}
	surface := sdl.CreateSurfaceFrom(2, 2, .RGBA32, raw_data(pixels[:]), 8)
	defer sdl.DestroySurface(surface)
	testing.expect(t, sdl.SaveBMP(surface, path))
	defer os.remove(path)

	loaded, ok := render.image_load_file(path)
	defer render.image_destroy(&loaded)
	testing.expect(t, ok)
	testing.expect_value(t, string(loaded.pixels), string(pixels[:]))
}

@(test)
test_image_ext_decodes_jpeg :: proc(t: ^testing.T) {
	// 8 x 8 of (200, 40, 60)
	data := #load("data/red.jpg")
	img, ok := image_ext.load_memory(data)
	defer render.image_destroy(&img)
	testing.expect(t, ok)
	testing.expect_value(t, [2]int{img.width, img.height}, [2]int{8, 8})
	if ok {
		testing.expect(t, abs(int(img.pixels[0]) - 200) <= 4)
		testing.expect(t, abs(int(img.pixels[1]) - 40) <= 4)
		testing.expect(t, abs(int(img.pixels[2]) - 60) <= 4)
		testing.expect_value(t, img.pixels[3], 255)
	}
}

@(test)
test_image_failures :: proc(t: ^testing.T) {
	missing :: "build/test/no_such_image.png"
	_, ok := render.image_load_file("")
	testing.expect(t, !ok)
	_, ok = render.image_load_file(missing)
	testing.expect(t, !ok)
	_, ok = render.image_load_memory(nil)
	testing.expect(t, !ok)
	junk := [8]u8{1, 2, 3, 4, 5, 6, 7, 8}
	_, ok = render.image_load_memory(junk[:])
	testing.expect(t, !ok)
	_, ok = image_ext.load_file(missing)
	testing.expect(t, !ok)
	_, ok = image_ext.load_memory(nil)
	testing.expect(t, !ok)
	_, ok = image_ext.load_memory(junk[:])
	testing.expect(t, !ok)

	empty: render.Image
	testing.expect(t, !render.image_save_png(empty, "build/test/empty.png"))
	img := render.image_make(1, 1)
	defer render.image_destroy(&img)
	testing.expect(t, !render.image_save_png(img, ""))
	testing.expect(
		t,
		!render.image_save_png(img, "build/test/no_such_dir/x.png"),
	)
}
