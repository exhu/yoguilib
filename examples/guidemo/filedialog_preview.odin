package main

// The preview pane of the demo's file dialogs: the name, size and time of the
// selected file, the start of a text file or the picture of an image file.

import "core:fmt"
import "core:strings"
import "core:sys/posix"
import "core:unicode"
import "core:unicode/utf8"

import yg "../../yoguilib"
import "../../yoguilib/controls"
import "../../yoguilib/image_ext"
import "../../yoguilib/render"

PREVIEW_HEAD_BYTES :: 4096
PREVIEW_TEXT_LINES :: 24
// Images are decoded on the main thread, so only small files are.
PREVIEW_IMAGE_BYTES :: 4 * 1024 * 1024
PREVIEW_IMAGE_HEIGHT :: 160

// One per dialog; zero is ready after `file_preview_init`.
File_Preview_Pane :: struct {
	ui:      ^yg.Ui,
	name:    yg.Widget_Handle,
	details: yg.Widget_Handle,
	text:    yg.Widget_Handle,
	picture: yg.Widget_Handle,
	// Decoded and not uploaded yet.
	image:   render.Image,
	texture: render.Texture,
}

// The texts of the pane for a file, in the temporary allocator.
File_Summary :: struct {
	name, details, text: string,
	// A file which may be shown as a picture.
	picture:             bool,
}

// `text` without control characters and invalid UTF-8, in the temporary
// allocator.
safe_text :: proc(text: string) -> string {
	b := strings.builder_make(context.temp_allocator)
	for s := text; len(s) > 0; {
		c, n := utf8.decode_rune_in_string(s)
		if unicode.is_control(c) {
			c = utf8.RUNE_ERROR
		}
		strings.write_rune(&b, c)
		s = s[n:]
	}
	return strings.to_string(b)
}

// `n` with a comma between groups of three digits.
@(private = "file")
grouped :: proc(n: i64) -> string {
	if n < 1000 {
		return fmt.tprintf("%d", n)
	}
	return fmt.tprintf("%s,%03d", grouped(n / 1000), n % 1000)
}

@(private = "file")
details_text :: proc(size, unix_time: i64) -> string {
	t := posix.time_t(unix_time)
	tm: posix.tm
	posix.localtime_r(&t, &tm)
	return fmt.tprintf(
		"%s %s\n%04d-%02d-%02d %02d:%02d",
		grouped(size),
		"byte" if size == 1 else "bytes",
		int(tm.tm_year) + 1900,
		int(tm.tm_mon) + 1,
		int(tm.tm_mday),
		int(tm.tm_hour),
		int(tm.tm_min),
	)
}

@(private = "file")
error_text :: proc(code: posix.Errno) -> string {
	return fmt.tprintf("Cannot be read: %s", posix.strerror(code))
}

// The start of a regular file; `cut` if there is more.
@(private = "file")
file_head :: proc(
	path: cstring,
) -> (
	head: []u8,
	cut: bool,
	error: posix.Errno,
) {
	// so that a FIFO does not block
	fd := posix.open(path, {.NONBLOCK, .CLOEXEC})
	if fd < 0 {
		error = posix.errno()
		return
	}
	defer posix.close(fd)
	info: posix.stat_t
	if posix.fstat(fd, &info) != .OK {
		error = posix.errno()
		return
	}
	if !posix.S_ISREG(info.st_mode) {
		error = .EINVAL
		return
	}
	buf := make([]u8, PREVIEW_HEAD_BYTES, context.temp_allocator)
	n := 0
	for n < len(buf) {
		left := len(buf) - n
		count := posix.read(fd, raw_data(buf[n:]), uint(left))
		if count < 0 {
			if posix.errno() == .EINTR {
				continue
			}
			error = posix.errno()
			return
		}
		if count == 0 {
			break
		}
		n += count
	}
	return buf[:n], n == len(buf), nil
}

// `bytes` without a UTF-8 character which is cut at the end.
@(private = "file")
without_cut_character :: proc(bytes: []u8) -> []u8 {
	for back in 1 ..= min(len(bytes), 3) {
		c := bytes[len(bytes) - back]
		if c >= 0xc0 {
			needed := 4 if c >= 0xf0 else 3 if c >= 0xe0 else 2
			return bytes[:len(bytes) - back] if needed > back else bytes
		}
		if c < 0x80 {
			break
		}
	}
	return bytes
}

// The first lines of a text; empty for binary data.
preview_text :: proc(bytes: []u8, cut: bool) -> string {
	text := string(without_cut_character(bytes) if cut else bytes)
	if !utf8.valid_string(text) {
		return ""
	}
	for c in text {
		if unicode.is_control(c) && c != '\n' && c != '\r' && c != '\t' {
			return ""
		}
	}
	b := strings.builder_make(context.temp_allocator)
	rest := text
	for i := 0; i < PREVIEW_TEXT_LINES && len(rest) > 0; i += 1 {
		line := strings.split_lines_iterator(&rest) or_break
		if i > 0 {
			strings.write_byte(&b, '\n')
		}
		for c in line {
			if c == '\t' {
				strings.write_string(&b, "  ")
			} else {
				strings.write_rune(&b, c)
			}
		}
	}
	return strings.to_string(b)
}

@(private = "file")
is_picture_name :: proc(name: string) -> bool {
	lower := strings.to_lower(name, context.temp_allocator)
	for suffix in ([?]string{".png", ".jpg", ".jpeg", ".webp", ".bmp"}) {
		if strings.has_suffix(lower, suffix) {
			return true
		}
	}
	return false
}

file_summary :: proc(path: string) -> (s: File_Summary) {
	base := path[strings.last_index_byte(path, '/') + 1:]
	s.name = safe_text(base)
	cpath := strings.clone_to_cstring(path, context.temp_allocator)
	info: posix.stat_t
	if posix.stat(cpath, &info) != .OK {
		s.details = error_text(posix.errno())
		return
	}
	if !posix.S_ISREG(info.st_mode) {
		s.details = "Not a regular file"
		return
	}
	size := i64(info.st_size)
	s.details = details_text(size, i64(info.st_mtim.tv_sec))
	head, cut, error := file_head(cpath)
	if error != nil {
		s.details = fmt.tprintf("%s\n%s", s.details, error_text(error))
		return
	}
	s.text = preview_text(head, cut)
	s.picture = size <= PREVIEW_IMAGE_BYTES && is_picture_name(base)
	return
}

// The preview procs of a dialog using `pane`.
file_preview :: proc(pane: ^File_Preview_Pane) -> (p: controls.File_Preview) {
	p.data = pane
	p.build = preview_build
	p.show = proc(data: rawptr, path: string) {
		pane := (^File_Preview_Pane)(data)
		s := file_summary(path)
		if s.picture {
			image, ok := image_ext.load_file(path, pane.ui.allocator)
			if ok {
				preview_set(pane, s, image)
				return
			}
		}
		preview_set(pane, s, {})
	}
	p.clear = proc(data: rawptr) {
		preview_set(
			(^File_Preview_Pane)(data),
			{name = "No file selected"},
			{},
		)
	}
	return
}

// Frees the image and the texture; the context must be current if there is a
// texture.
file_preview_release :: proc(pane: ^File_Preview_Pane) {
	if pane.image.pixels != nil {
		render.image_destroy(&pane.image)
	}
	if pane.texture.id != 0 {
		render.texture_destroy(&pane.texture)
	}
}

@(private = "file")
preview_label :: proc(
	parent: ^yg.Widget,
	name: string,
	color: yg.Theme_Color,
	height := yg.Dimension{},
) -> yg.Widget_Handle {
	size := yg.Size {
		width  = {1, .Fraction},
		height = height,
	}
	if height.mode == .Fraction {
		size.min_height = 1
	}
	return(
		yg.widget_make(
			parent.ui,
			parent,
			{
				name = name,
				size = size,
				text = txt("", color, 12, multiline = true),
			},
		).handle \
	)
}

@(private = "file")
preview_build :: proc(data: rawptr, parent: ^yg.Widget) {
	p := (^File_Preview_Pane)(data)
	p.ui = parent.ui
	p.name = preview_label(parent, "filePreviewName", BODY_TEXT)
	p.details = preview_label(parent, "filePreviewDetails", HINT_TEXT)
	picture := yg.widget_make(
		parent.ui,
		parent,
		{
			name = "filePreviewPicture",
			size = yg.Size {
				width = {1, .Fraction},
				height = {PREVIEW_IMAGE_HEIGHT, .Fixed},
			},
		},
	)
	picture.hidden = true
	yg.widget_add_custom_draw(picture, {picture_draw, p})
	p.picture = picture.handle
	p.text = preview_label(
		parent,
		"filePreviewText",
		BODY_TEXT,
		{1, .Fraction},
	)
	preview_set(p, {name = "No file selected"}, {})
}

// Takes over `image`.
@(private = "file")
preview_set :: proc(
	p: ^File_Preview_Pane,
	s: File_Summary,
	image: render.Image,
) {
	if p.image.pixels != nil {
		render.image_destroy(&p.image)
	}
	p.image = image
	shown := image.pixels != nil
	caption :: proc(p: ^File_Preview_Pane, h: yg.Widget_Handle, s: string) {
		if w := yg.ui_widget(p.ui, h); w != nil {
			yg.widget_update_caption(w, s)
		}
	}
	caption(p, p.name, s.name)
	caption(p, p.details, s.details)
	caption(p, p.text, "" if shown else s.text)
	if w := yg.ui_widget(p.ui, p.picture); w != nil {
		yg.widget_update_visibility(w, shown)
		yg.widget_update(w, .Visuals)
	}
}

// Draws the picture scaled down to fit; uploads it first, as only here the
// context is known to be current.
@(private = "file")
picture_draw :: proc(r: ^render.Renderer, w: ^yg.Widget, data: rawptr) {
	p := (^File_Preview_Pane)(data)
	if p.image.pixels != nil {
		render.texture_update(&p.texture, p.image)
		render.image_destroy(&p.image)
	}
	t := p.texture
	if t.id == 0 || t.width == 0 || t.height == 0 {
		return
	}
	size := render.Point{f32(t.width), f32(t.height)}
	scale := min(1, w.rect.width / size.x, w.rect.height / size.y)
	render.canvas_draw_image(
		render.renderer_canvas(r),
		t,
		{0, 0, size.x * scale, size.y * scale},
	)
}
