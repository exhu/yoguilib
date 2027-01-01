// Ports of the text layout, label cache and text sizing tests of the D
// library.
package gl_tests

import "core:math"
import "core:strings"
import "core:testing"
import "core:unicode/utf8"

import yg "../../yoguilib"
import "../../yoguilib/render"

@(private = "file")
LONG :: "Long text that should overflow"
@(private = "file")
WORDS :: "Word one word two word three word four"

@(private = "file")
measure :: proc(
	r: ^render.Renderer,
	text: string,
	font: ^render.Font,
) -> render.Point {
	return render.renderer_measure_text(r, text, font)
}

@(test)
test_text_layout_lines :: proc(t: ^testing.T) {
	window: yg.Window
	if !gl_test_window_init(t, &window, "text layout") {
		return
	}
	defer yg.window_destroy(&window)
	r := window.renderer
	font := render.renderer_default_font(r)

	params :: proc(
		caption: string,
		multiline: bool,
		w, h: f32,
		no_ellipsis := false,
		alignment := yg.Text_Alignment.Left,
	) -> yg.Text_Layout_Params {
		return {caption, multiline, no_ellipsis, alignment, {w, h}}
	}
	Env :: struct {
		r:    ^render.Renderer,
		font: ^render.Font,
	}
	env := Env{r, font}
	lay :: proc(e: Env, p: yg.Text_Layout_Params) -> []yg.Text_Line {
		lines, _ := yg.text_layout(e.r, e.font, p)
		return lines
	}
	cut :: proc(e: Env, p: yg.Text_Layout_Params) -> bool {
		_, truncated := yg.text_layout(e.r, e.font, p)
		return truncated
	}

	one := lay(env, params("Hello", false, 200, 100))
	testing.expect_value(t, len(one), 1)
	testing.expect_value(t, one[0].text, "Hello")
	testing.expect_value(t, one[0].x_offset, 0)
	joined := lay(env, params("Hello\r\nWorld", false, 200, 100))
	testing.expect_value(t, len(joined), 1)
	testing.expect_value(t, joined[0].text, "Hello World")

	full := measure(r, LONG, font).x
	over := lay(env, params(LONG, false, full / 2, 100))
	testing.expect_value(t, len(over), 1)
	testing.expect(t, strings.has_suffix(over[0].text, "..."))
	testing.expect(t, over[0].width <= full / 2)
	whole := lay(env, params(LONG, false, full / 2, 100, true))
	testing.expect_value(t, whole[0].text, LONG)

	center := lay(
		env,
		params("Centered", false, 200, 100, false, .Center),
	)
	testing.expect_value(t, center[0].x_offset, (200 - center[0].width) / 2)
	right := lay(env, params("Right", false, 200, 100, false, .Right))
	testing.expect_value(t, right[0].x_offset, 200 - right[0].width)

	three := "Line 1\nLine 2\r\nLine 3"
	multi := lay(env, params(three, true, 200, 100))
	testing.expect_value(t, len(multi), 3)
	for want, i in ([]string{"Line 1", "Line 2", "Line 3"}) {
		testing.expect_value(t, multi[i].text, want)
	}
	wrap_w := measure(r, "Word one word two", font).x + 5
	wrapped := lay(env, params(WORDS, true, wrap_w, 500))
	testing.expect(t, len(wrapped) >= 2)
	for line in wrapped {
		testing.expect(t, line.width <= wrap_w)
	}

	// room for exactly two lines
	step := yg.text_line_step(r, font)
	first := measure(r, "A", font).y
	limit := step + first + 2
	tall := lay(env, params(three, true, 200, limit))
	testing.expect_value(t, len(tall), 2)
	testing.expect(t, strings.has_suffix(tall[1].text, "..."))
	near_w := measure(r, "Line 2", font).x + 1
	tight := lay(env, params("Line 1\nLine 2\nLine 3", true, near_w, limit))
	testing.expect_value(t, len(tight), 2)
	testing.expect(t, strings.has_suffix(tight[1].text, "..."))
	testing.expect(t, tight[1].width <= near_w)
	plain := lay(env, params(three, true, 200, limit, true))
	testing.expect_value(t, len(plain), 2)
	testing.expect_value(t, plain[1].text, "Line 2")

	testing.expect(t, !cut(env, params("Hello", false, 200, 100)))
	testing.expect(t, cut(env, params(LONG, false, full / 2, 100)))
	testing.expect(t, cut(env, params(LONG, false, full / 2, 100, true)))
	testing.expect(t, !cut(env, params(three, true, 200, 200)))
	testing.expect(t, cut(env, params(three, true, 200, limit)))

	size := yg.text_measure_content(
		r,
		font,
		params("Hello World", false, 0, 0),
	)
	testing.expect_value(
		t,
		size,
		render.Point{measure(r, "Hello World", font).x, first},
	)
	short := yg.text_measure_content(
		r,
		font,
		params(LONG, false, full / 2, 0),
	)
	testing.expect(t, short.x <= full / 2)
	testing.expect_value(t, short.y, first)
	rows := yg.text_measure_content(r, font, params(WORDS, true, wrap_w, 0))
	testing.expect(t, rows.x <= wrap_w && rows.y > first)
}

@(test)
test_text_truncate_and_wrap :: proc(t: ^testing.T) {
	window: yg.Window
	if !gl_test_window_init(t, &window, "truncate") {
		return
	}
	defer yg.window_destroy(&window)
	r := window.renderer
	font := render.renderer_default_font(r)
	Env :: struct {
		r:    ^render.Renderer,
		font: ^render.Font,
	}
	env := Env{r, font}
	mono := yg.Text_Measure {
		proc(data: rawptr, text: string) -> f32 {
			e := (^Env)(data)
			return render.renderer_measure_text(e.r, text, e.font).x
		},
		&env,
	}

	testing.expect_value(
		t,
		yg.text_truncate(r, font, "Hello", math.nan_f32()),
		"",
	)
	ru := "Привет мир тест"
	half := measure(r, ru, font).x / 2
	short := yg.text_truncate(r, font, ru, half)
	testing.expect(t, strings.has_suffix(short, "..."))
	testing.expect(t, utf8.valid_string(short))
	long_word := "ПриветМирДлинноеСлово"
	parts := yg.text_wrap_ranges(long_word, half, mono)
	testing.expect(t, len(parts) >= 2)
	for p in parts {
		testing.expect(t, utf8.valid_string(long_word[p.start:p.end]))
	}

	// graphemes stay whole at every width
	for g in ([]string{"e\u0301", "\U0001F1E9\U0001F1EA"}) {
		word := strings.repeat(g, 12, context.temp_allocator)
		width := measure(r, word, font).x
		for i in 1 ..< 40 {
			w := width * f32(i) / 40
			rows := yg.text_wrap_ranges(word, w, mono)
			testing.expect(t, len(rows) > 1)
			at := 0
			for row in rows {
				testing.expect_value(t, row.start, at)
				at = row.end
				n := row.end - row.start
				testing.expect(t, n > 0 && n % len(g) == 0)
			}
			testing.expect_value(t, at, len(word))
			cut := yg.text_truncate(r, font, word, w)
			if len(cut) > 3 {
				testing.expect_value(t, (len(cut) - 3) % len(g), 0)
			}
		}
	}
	// malformed UTF-8, as in some file names
	for bad in ([]string{"clip\xFF\xFEname.mp4", "abcdefgh\xF0\x9F"}) {
		w := measure(r, "clip", font).x
		testing.expect(t, len(yg.text_wrap_ranges(bad, w, mono)) > 0)
		yg.text_truncate(r, font, bad, w)
	}
}

@(test)
test_text_label_caches :: proc(t: ^testing.T) {
	window: yg.Window
	if !gl_test_window_init(t, &window, "label cache") {
		return
	}
	defer yg.window_destroy(&window)
	r := window.renderer
	font := render.renderer_font(r, 14, "")

	cache: yg.Text_Layout_Cache
	defer yg.text_layout_cache_destroy(&cache)
	params := yg.Text_Layout_Params {
		caption   = "Line 1",
		multiline = true,
		available = {200, 1},
	}
	// an empty result is cached too
	lines := yg.text_layout_cached(&cache, r, font, params)
	testing.expect_value(t, len(lines), 0)
	testing.expect(t, cache.valid && cache.truncated)

	params = {caption = "Cached line", available = {200, 100}}
	first := yg.text_layout_cached(&cache, r, font, params)
	testing.expect_value(t, first[0].text, "Cached line")
	testing.expect(t, !cache.truncated)
	key := cache.key
	again := yg.text_layout_cached(&cache, r, font, params)
	testing.expect(t, raw_data(again) == raw_data(first))
	testing.expect(t, cache.key == key)
	params.caption = "Updated line"
	updated := yg.text_layout_cached(&cache, r, font, params)
	testing.expect_value(t, updated[0].text, "Updated line")
	testing.expect(t, cache.key != key)

	// another size, and another scale at the same size
	key = cache.key
	yg.text_layout_cached(
		&cache,
		r,
		render.renderer_font(r, 18, ""),
		params,
	)
	testing.expect(t, cache.key != key)
	yg.text_layout_cached(&cache, r, render.renderer_font(r, 14, ""), params)
	key = cache.key
	yg.window_set_display_scaling(&window, 2)
	yg.text_layout_cached(&cache, r, render.renderer_font(r, 14, ""), params)
	testing.expect(t, cache.key != key)
}

// A label with auto size and `padding` in a widget of its own.
@(private = "file")
label_make :: proc(
	ui: ^yg.Ui,
	parent: ^yg.Widget,
	label: yg.Text_Label,
	size := yg.Size{},
) -> ^yg.Widget {
	return yg.widget_make(
		ui,
		parent,
		{rect = {0, 0, 10, 10}, size = size, text = label},
	)
}

@(test)
test_layout_text_sizes :: proc(t: ^testing.T) {
	ui: yg.Ui
	yg.ui_init_headless(&ui)
	defer yg.ui_destroy(&ui)
	if !gl_test_window_init(t, &ui.window, "text sizes") {
		return
	}
	defer yg.window_destroy(&ui.window)
	r := ui.window.renderer
	font := render.renderer_default_font(r)
	text := measure(r, "Test", font)

	// a root each, freed by `ui_destroy` as children of this one
	root := yg.widget_make(&ui, nil, {})
	pad := yg.Size{padding = {2, 4, 2, 4}}
	small := label_make(&ui, root, {caption = "Test"}, pad)
	yg.layout_tree(small, r)
	testing.expect_value(t, small.rect.width, text.x + 8)
	testing.expect_value(t, small.rect.height, text.y + 4)
	big := label_make(&ui, root, {caption = "Test", font_size = 24}, pad)
	yg.layout_tree(big, r)
	big_text := measure(r, "Test", render.renderer_font(r, 24, ""))
	testing.expect(t, big_text.x > text.x && big_text.y > text.y)
	testing.expect_value(t, big.rect.width, big_text.x + 8)
	testing.expect_value(t, big.rect.height, big_text.y + 4)

	font = render.renderer_default_font(r)
	single := label_make(&ui, root, {caption = "Hello\r\nWorld"})
	yg.layout_tree(single, r)
	expected := measure(r, "Hello World", font)
	testing.expect_value(t, single.rect.width, expected.x)
	testing.expect_value(t, single.rect.height, expected.y)
	multi := label_make(
		&ui,
		root,
		{caption = "Line 1\nLine 2", multiline = true},
	)
	yg.layout_tree(multi, r)
	testing.expect(t, multi.rect.height > expected.y)

	line := measure(r, "Word one word two", font).x
	fixed := label_make(
		&ui,
		root,
		{caption = WORDS, multiline = true},
		{width = {line + 5, .Fixed}},
	)
	yg.layout_tree(fixed, r)
	testing.expect_value(t, fixed.rect.width, line + 5)
	testing.expect(t, fixed.rect.height > expected.y)

	long := "A very long text that must truncate"
	limit := measure(r, long, font).x / 2
	capped := label_make(
		&ui,
		root,
		{caption = long},
		{max_width = limit},
	)
	yg.layout_tree(capped, r)
	testing.expect(t, capped.rect.width <= limit)
	wrapped := label_make(
		&ui,
		root,
		{caption = WORDS, multiline = true},
		{max_width = line + 5},
	)
	yg.layout_tree(wrapped, r)
	testing.expect(t, wrapped.rect.width <= line + 5)
	testing.expect(t, wrapped.rect.height > expected.y)

	// widest of the size captions
	stable := label_make(
		&ui,
		root,
		{caption = "a", size_captions = {"a", "wide caption"}},
	)
	yg.layout_tree(stable, r)
	testing.expect_value(
		t,
		stable.rect.width,
		math.ceil(measure(r, "wide caption", font).x),
	)

	// a stretching column, with a wrapping child above a fixed one
	column := yg.widget_make(
		&ui,
		root,
		{
			rect = {0, 0, line + 10, 300},
			size = yg.size_fixed(line + 10, 300),
			flex = yg.Flex_Container{direction = .Column, gap = 5},
		},
	)
	child := label_make(
		&ui,
		column,
		{caption = WORDS, multiline = true},
	)
	second := label_make(
		&ui,
		column,
		{},
		{height = {20, .Fixed}},
	)
	yg.layout_tree(column, r)
	testing.expect_value(t, child.rect.width, line + 10)
	testing.expect(t, child.rect.height > expected.y)
	testing.expect(t, second.rect.y >= child.rect.height + 5)
}
