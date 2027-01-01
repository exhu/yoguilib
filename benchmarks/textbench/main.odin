// Text rendering benchmark: time per frame, process memory and GL texture
// memory of the renderer's text path, as the D textbench measures them.
//
// A frame draws its labels and ends in `glFinish`, without a swap; vsync is
// off. `make bench` runs it offscreen. An argument is printed as a label.
// Linux only: memory comes from /proc and glibc.
package main

import "core:fmt"
import "core:os"
import "core:slice"
import "core:strconv"
import "core:strings"
import "core:time"
import "core:unicode/utf8"
import gl "vendor:OpenGL"
import sdl "vendor:sdl3"

import yg "../../yoguilib"
import "../../yoguilib/render"

VIEW_W :: 1024
VIEW_H :: 768
MAX_TEXTURE_ID :: 100_000
CJK_PATH :: "/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc"

// Not in GLES 3.0, which the library loads; a 3.1 context has it.
GL_TEXTURE_WIDTH :: 0x1000
GL_TEXTURE_HEIGHT :: 0x1001
get_tex_level: proc "c" (target: u32, level: i32, name: u32, out: ^i32)

foreign import libc "system:c"

Mall_Info :: struct {
	arena, ordblks, smblks, hblks, hblkhd, usmblks, fsmblks: uint,
	uordblks, fordblks, keepcost:                            uint,
}

foreign libc {
	mallinfo2 :: proc() -> Mall_Info ---
}

// Process memory in KiB from /proc/self/status.
Proc_Mem :: struct {
	rss, peak: int,
}

proc_mem :: proc() -> (m: Proc_Mem) {
	data, err := os.read_entire_file(
		"/proc/self/status",
		context.temp_allocator,
	)
	if err != nil {
		return
	}
	text := string(data)
	for line in strings.split_lines_iterator(&text) {
		fields := strings.fields(line, context.temp_allocator)
		if len(fields) < 2 {
			continue
		}
		switch fields[0] {
		case "VmRSS:":
			m.rss, _ = strconv.parse_int(fields[1])
		case "VmHWM:":
			m.peak, _ = strconv.parse_int(fields[1])
		}
	}
	return
}

// C heap usage in KiB, which the Odin heap allocator is part of; the rest of
// RSS is the GL driver, mapped libraries and the stack.
heap_used :: proc() -> int {
	m := mallinfo2()
	return int((m.uordblks + m.hblkhd) / 1024)
}

// Live GL textures and their level 0 size as RGBA8.
Gl_Textures :: struct {
	count, bytes: int,
}

gl_textures :: proc() -> (t: Gl_Textures) {
	previous: i32
	gl.GetIntegerv(gl.TEXTURE_BINDING_2D, &previous)
	for id in u32(1) ..< MAX_TEXTURE_ID {
		if !gl.IsTexture(id) {
			continue
		}
		gl.BindTexture(gl.TEXTURE_2D, id)
		w, h: i32
		get_tex_level(gl.TEXTURE_2D, 0, GL_TEXTURE_WIDTH, &w)
		get_tex_level(gl.TEXTURE_2D, 0, GL_TEXTURE_HEIGHT, &h)
		t.count += 1
		t.bytes += int(w) * int(h) * 4
	}
	gl.BindTexture(gl.TEXTURE_2D, u32(previous))
	return
}

Scenario :: struct {
	name:      string,
	labels:    int,
	frames:    int,
	sizes:     []f32,
	font_name: string,
	// The text of label `i`, in the temporary allocator.
	text:      proc(frame, i: int) -> string,
	colors:    []render.Color,
}

draw_frame :: proc(r: ^render.Renderer, s: Scenario, frame: int) {
	render.renderer_clear_frame(r, {0.1, 0.1, 0.1, 1})
	for i in 0 ..< s.labels {
		size := s.sizes[i % len(s.sizes)]
		x := 8 + f32(i % 4) * 250
		y := 4 + f32(i / 4 % 40) * 18
		color := render.WHITE
		if len(s.colors) > 0 {
			color = s.colors[i % len(s.colors)]
		}
		render.renderer_draw_text_by_name(
			r,
			s.text(frame, i),
			{x, y},
			color,
			size,
			s.font_name,
		)
	}
	render.renderer_flush(r)
	gl.Finish()
	free_all(context.temp_allocator)
}

elapsed_ms :: proc(start: time.Tick) -> f64 {
	return time.duration_milliseconds(time.tick_since(start))
}

run :: proc(r: ^render.Renderer, s: Scenario) {
	render.renderer_clear_text_cache(r)
	gl.Finish()
	base := proc_mem()
	heap_base := heap_used()
	tex_base := gl_textures()

	start := time.tick_now()
	draw_frame(r, s, 0)
	cold := elapsed_ms(start)
	after_cold := proc_mem()
	tex_cold := gl_textures()

	times := make([]f64, s.frames)
	defer delete(times)
	for &t, f in times {
		start = time.tick_now()
		draw_frame(r, s, f + 1)
		t = elapsed_ms(start)
	}
	end := proc_mem()
	heap_end := heap_used()
	tex_end := gl_textures()
	sum: f64
	for t in times {
		sum += t
	}
	slice.sort(times)

	fmt.printfln(
		"%-10s labels=%-5d cold=%7.2fms avg=%7.3fms p95=%7.3fms " +
		"max=%7.3fms",
		s.name,
		s.labels,
		cold,
		sum / f64(len(times)),
		times[len(times) * 95 / 100],
		times[len(times) - 1],
	)
	fmt.printfln(
		"%-10s   rss: +%dKiB after cold, +%dKiB at end (peak %dKiB)",
		"",
		after_cold.rss - base.rss,
		end.rss - base.rss,
		end.peak,
	)
	fmt.printfln(
		"%-10s   heap at end: malloc %+dKiB",
		"",
		heap_end - heap_base,
	)
	fmt.printfln(
		"%-10s   gl textures: %+d / %+.2fMiB after cold, " +
		"%+d / %+.2fMiB at end",
		"",
		tex_cold.count - tex_base.count,
		f64(tex_cold.bytes - tex_base.bytes) / (1 << 20),
		tex_end.count - tex_base.count,
		f64(tex_end.bytes - tex_base.bytes) / (1 << 20),
	)
}

// Draws `text` alone and prints its measured size and the lit pixels.
fidelity :: proc(
	r: ^render.Renderer,
	label, text: string,
	size: f32,
	font: string,
) {
	ROWS :: 200
	render.renderer_clear_frame(r, render.BLACK)
	render.renderer_draw_text_by_name(
		r,
		text,
		{10, 10},
		render.WHITE,
		size,
		font,
	)
	render.renderer_flush(r)
	gl.Finish()
	pixels := make([][4]u8, VIEW_W * ROWS)
	defer delete(pixels)
	gl.ReadPixels(
		0,
		VIEW_H - ROWS,
		VIEW_W,
		ROWS,
		gl.RGBA,
		gl.UNSIGNED_BYTE,
		raw_data(pixels),
	)
	lit, x0, x1 := 0, max(int), -1
	for p, i in pixels {
		if p.r > 60 {
			lit += 1
			x0 = min(x0, i % VIEW_W)
			x1 = max(x1, i % VIEW_W)
		}
	}
	m := render.renderer_measure_text_by_name(r, text, size, font)
	fmt.printfln(
		"fidelity %-14s measure=%.1fx%.1f lit=%d x=[%d..%d]",
		label,
		m.x,
		m.y,
		lit,
		x0,
		x1,
	)
}

// CJK text mixed with latin text and digits.
mixed_label :: proc(f, i: int) -> string {
	return fmt.tprintf(
		"视频剪辑 Video Trim 第%d段 00:%02d 完成 OK",
		i,
		f % 60,
	)
}

// Distinct han characters (U+4E00..), which stress the atlas.
han_label :: proc(f, i: int) -> string {
	runes: [8]rune
	for &c, j in runes {
		c = rune(0x4E00 + (i * 8 + j) * 3 % 6000)
	}
	return fmt.tprintf(
		"Cn %s #%d",
		utf8.runes_to_string(runes[:], context.temp_allocator),
		i,
	)
}

fox_label :: proc(f, i: int) -> string {
	return fmt.tprintf("Label %d: the quick brown fox", i)
}

// Digits which change every frame: timecodes and counters.
churn_label :: proc(f, i: int) -> string {
	return fmt.tprintf(
		"%02d:%02d:%02d.%03d",
		i,
		f / 60,
		f % 60,
		(f * 7 + i) % 1000,
	)
}

item_label :: proc(f, i: int) -> string {
	return fmt.tprintf("Item %04d / file_%d.mp4", i, i * 37)
}

cjk_scenarios :: proc(r: ^render.Renderer) {
	mixed := "视频剪辑 Video Trim 第3段 完成 OK"
	fmt.println("-- default font (no CJK glyphs expected)")
	fidelity(r, "default-mixed", mixed, 14, "")
	if !os.exists(CJK_PATH) {
		fmt.println("--", CJK_PATH, "missing, CJK font scenarios skipped")
		return
	}
	render.renderer_register_font_file(r, "cjk", CJK_PATH)
	fmt.println("-- registered font", CJK_PATH)
	fidelity(r, "cjk-mixed", mixed, 14, "cjk")
	fidelity(r, "cjk-latin", "Video Trim OK", 14, "cjk")
	run(r, {"cjk-mix", 100, 300, {11, 14, 20}, "cjk", mixed_label, nil})
	run(r, {"cjk-many", 1500, 100, {14}, "cjk", han_label, nil})
}

main :: proc() {
	context.allocator = yg.memcheck_begin()
	window: yg.Window
	if !yg.window_init(&window, "textbench", VIEW_W, VIEW_H) {
		os.exit(1)
	}
	defer yg.window_destroy(&window)
	sdl.GL_SetSwapInterval(0)
	yg.window_set_display_scaling(&window, 1)
	yg.window_set_pixel_size(&window, VIEW_W, VIEW_H)
	get_tex_level = auto_cast sdl.GL_GetProcAddress(
		"glGetTexLevelParameteriv",
	)
	if get_tex_level == nil {
		fmt.eprintln("textbench: no glGetTexLevelParameteriv")
		os.exit(1)
	}
	r := window.renderer

	fmt.println("textbench", os.args[1] if len(os.args) > 1 else "")
	three := []f32{11, 14, 20}
	// fixed labels redrawn every frame: steady state, all cache hits
	run(r, {"static", 200, 300, three, "", fox_label, nil})
	run(r, {"churn", 100, 300, {14}, "", churn_label, nil})
	// more labels than the historical cap of 512 runs
	run(r, {"many", 1500, 100, three, "", item_label, nil})
	// more distinct strings per frame than the hard cap (2 * 2048)
	run(r, {"thrash", 5000, 50, three, "", item_label, nil})
	// labels cycling 4 colors: batching with colors per vertex
	palette := []render.Color {
		{1, 0.3, 0.3, 1},
		{0.3, 1, 0.3, 1},
		{0.3, 0.6, 1, 1},
		{1, 0.85, 0.2, 1},
	}
	run(r, {"multicolor", 200, 300, three, "", fox_label, palette})
	cjk_scenarios(r)
}
