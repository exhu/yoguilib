// Ports of the layout tests of the D library which need no renderer.
package tests

import "core:math"
import "core:testing"

import yg "../yoguilib"
import "../yoguilib/render"

// A widget with `rect` added to `parent` (unless nil).
@(private = "file")
child :: proc(ui: ^yg.Ui, parent: ^yg.Widget, rect: render.Rect) -> ^yg.Widget {
	return yg.widget_make(ui, parent, {rect = rect})
}

// A root which `ui_destroy` frees with its subtree.
@(private = "file")
root_make :: proc(ui: ^yg.Ui, rect: render.Rect) -> ^yg.Widget {
	return child(ui, nil, rect)
}

@(private = "file")
close_to :: proc(a, b: f32) -> bool {
	return abs(a - b) < 0.01
}

@(test)
test_dimension_clamp :: proc(t: ^testing.T) {
	inf := math.inf_f32(1)
	nan := math.nan_f32()
	compute :: yg.compute_dimension
	testing.expect_value(t, compute({50, .Fixed}, 10, 20, 5, 5, 99), 50)
	testing.expect_value(t, compute({0, .Auto}, 10, 20, 5, 5, 99), 25)
	testing.expect_value(t, compute({1, .Fraction}, 10, 20, 5, 15, 99), 15)
	testing.expect_value(t, compute({150, .Fixed}, 0, 0, 0, 20, 100), 100)
	testing.expect_value(t, compute({10, .Fixed}, 0, 0, 0, 20, 100), 20)

	clamp :: yg.clamp_dimension
	testing.expect_value(t, clamp(120, 10, 100), 100)
	testing.expect_value(t, clamp(5, 10, 100), 10)
	testing.expect_value(t, clamp(-5, -20, 100), 0)
	testing.expect_value(t, clamp(nan, 10, 100), 10)
	testing.expect_value(t, clamp(inf, 0, inf), 0)
	testing.expect_value(t, clamp(-inf, 10, 100), 10)
}

@(test)
test_anchor_corners :: proc(t: ^testing.T) {
	ui: yg.Ui
	yg.ui_init_headless(&ui)
	defer yg.ui_destroy(&ui)
	parent := root_make(&ui, {10, 10, 200, 100})
	place :: proc(
		ui: ^yg.Ui,
		parent: ^yg.Widget,
		a: yg.Anchor,
	) -> render.Rect {
		w := yg.widget_make(
			ui,
			parent,
			{rect = {0, 0, 30, 20}, anchor = a},
		)
		yg.layout_anchor(w)
		return w.rect
	}
	tr := place(&ui, parent, {right = 0, top = 0})
	testing.expect_value(t, tr, render.Rect{170, 0, 30, 20})
	bl := place(&ui, parent, {left = 0, bottom = 0})
	testing.expect_value(t, bl, render.Rect{0, 80, 30, 20})
	br := place(&ui, parent, {right = 5, bottom = 10})
	testing.expect_value(t, br, render.Rect{165, 70, 30, 20})
}

@(test)
test_anchor_insets_and_margin :: proc(t: ^testing.T) {
	ui: yg.Ui
	yg.ui_init_headless(&ui)
	defer yg.ui_destroy(&ui)
	parent := root_make(&ui, {0, 0, 300, 200})
	yg.widget_add_size(parent, {padding = {10, 15, 10, 15}})
	yg.widget_add_border(parent, {width = 5})
	w := child(&ui, parent, {0, 0, 40, 30})
	yg.widget_add_size(w, {margin = {2, 3, 4, 5}})
	yg.widget_add_anchor(w, {right = 10, bottom = 10})
	yg.layout_anchor(w)
	testing.expect_value(t, w.rect.x, 227)
	testing.expect_value(t, w.rect.y, 141)
}

@(test)
test_anchor_both_sides :: proc(t: ^testing.T) {
	ui: yg.Ui
	yg.ui_init_headless(&ui)
	defer yg.ui_destroy(&ui)
	parent := root_make(&ui, {0, 0, 200, 150})
	w := child(&ui, parent, {})
	yg.widget_add_anchor(w, {left = 10, right = 20, top = 5, bottom = 15})
	yg.layout_anchor(w)
	testing.expect_value(t, w.rect, render.Rect{10, 5, 170, 130})

	yg.widget_add_size(w, {max_width = 100, min_height = 140})
	yg.layout_anchor(w)
	testing.expect_value(t, w.rect.width, 100)
	testing.expect_value(t, w.rect.height, 140)

	// with a fixed size the left and top anchors win
	fixed := child(&ui, parent, {0, 0, 50, 40})
	yg.widget_add_size(fixed, yg.size_fixed(50, 40))
	yg.widget_add_anchor(
		fixed,
		{left = 15, right = 10, top = 25, bottom = 20},
	)
	yg.layout_anchor(fixed)
	testing.expect_value(t, fixed.rect, render.Rect{15, 25, 50, 40})
}

@(test)
test_content_size_parts :: proc(t: ^testing.T) {
	ui: yg.Ui
	yg.ui_init_headless(&ui)
	defer yg.ui_destroy(&ui)
	w := root_make(&ui, {})
	testing.expect_value(t, yg.border_inset(w.border), 0)
	yg.widget_add_border(w, {style = .None, width = 5})
	testing.expect_value(t, yg.border_inset(w.border), 0)
	yg.widget_add_border(w, {width = 3})
	testing.expect_value(t, yg.border_inset(w.border), 3)
	yg.widget_add_size(w, {padding = {2, 4, 6, 8}})
	testing.expect_value(t, yg.padding_and_border(w), render.Point{18, 14})

	box := root_make(&ui, {})
	c := child(&ui, box, {10, 5, 40, 20})
	yg.widget_add_size(c, {margin = {1, 6, 8, 2}})
	size, ok := yg.children_bounds_size(box)
	testing.expect(t, ok)
	testing.expect_value(t, size, render.Point{56, 33})
}

@(test)
test_content_size_wrapped_flex :: proc(t: ^testing.T) {
	ui: yg.Ui
	yg.ui_init_headless(&ui)
	defer yg.ui_destroy(&ui)
	parent := root_make(&ui, {})
	yg.widget_add_flex(parent, {gap = 10, wrap = true, cross_gap = 8})
	s := yg.widget_add_size(
		parent,
		{width = {200, .Fixed}, padding = yg.insets_vh(4, 10)},
	)
	for height in ([3]f32{20, 30, 40}) {
		child(&ui, parent, {0, 0, 80, height})
	}
	size, ok := yg.flex_content_size(parent)
	testing.expect(t, ok)
	testing.expect_value(t, size, render.Point{170, 78})
	s.width = {}
	s.max_width = 200
	size, ok = yg.flex_content_size(parent)
	testing.expect(t, ok)
	testing.expect_value(t, size, render.Point{170, 78})
}

@(test)
test_flex_justify :: proc(t: ^testing.T) {
	ui: yg.Ui
	yg.ui_init_headless(&ui)
	defer yg.ui_destroy(&ui)
	parent := root_make(&ui, {0, 0, 200, 100})
	flex := yg.widget_add_flex(parent, {gap = 10, align = .Start})
	c1 := child(&ui, parent, {0, 0, 40, 20})
	c2 := child(&ui, parent, {0, 0, 50, 30})
	Case :: struct {
		justify: yg.Justify_Content,
		x1, x2:  f32,
	}
	for c in ([]Case {
			{.Start, 0, 50},
			{.End, 100, 150},
			{.Center, 50, 100},
			{.Space_Between, 0, 150},
		}) {
		flex.justify = c.justify
		yg.layout_flex(parent, nil)
		testing.expect_value(t, c1.rect.x, c.x1)
		testing.expect_value(t, c2.rect.x, c.x2)
		testing.expect_value(t, c1.rect.y, 0)
	}
}

@(test)
test_flex_align :: proc(t: ^testing.T) {
	ui: yg.Ui
	yg.ui_init_headless(&ui)
	defer yg.ui_destroy(&ui)
	parent := root_make(&ui, {0, 0, 200, 100})
	flex := yg.widget_add_flex(parent, {})
	c := child(&ui, parent, {0, 0, 40, 20})
	Case :: struct {
		align:     yg.Align_Items,
		y, height: f32,
	}
	check :: proc(
		t: ^testing.T,
		parent, c: ^yg.Widget,
		cases: []Case,
		loc := #caller_location,
	) {
		for item in cases {
			parent.flex.align = item.align
			yg.layout_flex(parent, nil)
			testing.expect_value(t, c.rect.y, item.y, loc = loc)
			testing.expect_value(
				t,
				c.rect.height,
				item.height,
				loc = loc,
			)
		}
	}
	check(
		t,
		parent,
		c,
		{
			{.Start, 0, 20},
			{.End, 80, 20},
			{.Center, 40, 20},
			{.Stretch, 0, 100},
		},
	)

	// margins on the cross axis
	c.rect.height = 20
	yg.widget_add_size(c, {margin = {10, 0, 20, 0}})
	flex.align = .Start
	check(
		t,
		parent,
		c,
		{
			{.Start, 10, 20},
			{.End, 60, 20},
			{.Center, 35, 20},
			{.Stretch, 10, 70},
		},
	)
}

@(test)
test_flex_column_and_hidden :: proc(t: ^testing.T) {
	ui: yg.Ui
	yg.ui_init_headless(&ui)
	defer yg.ui_destroy(&ui)
	parent := root_make(&ui, {0, 0, 100, 200})
	flex := yg.widget_add_flex(
		parent,
		{direction = .Column, gap = 10, align = .Center},
	)
	c1 := child(&ui, parent, {0, 0, 30, 40})
	hidden := child(&ui, parent, {0, 0, 80, 20})
	hidden.hidden = true
	c2 := child(&ui, parent, {0, 0, 50, 50})
	yg.layout_flex(parent, nil)
	testing.expect_value(t, c1.rect, render.Rect{35, 0, 30, 40})
	testing.expect_value(t, c2.rect, render.Rect{25, 50, 50, 50})
	flex.justify = .Space_Between
	yg.layout_flex(parent, nil)
	testing.expect_value(t, c1.rect.y, 0)
	testing.expect_value(t, c2.rect.y, 150)
}

@(test)
test_flex_fractions :: proc(t: ^testing.T) {
	ui: yg.Ui
	yg.ui_init_headless(&ui)
	defer yg.ui_destroy(&ui)
	parent := root_make(&ui, {0, 0, 320, 100})
	yg.widget_add_flex(parent, {gap = 10})
	fixed := child(&ui, parent, {0, 0, 50, 40})
	yg.widget_add_size(fixed, {width = {50, .Fixed}})
	f1 := child(&ui, parent, {0, 0, 0, 40})
	yg.widget_add_size(f1, {width = {1, .Fraction}})
	f2 := child(&ui, parent, {0, 0, 0, 40})
	yg.widget_add_size(f2, {width = {2, .Fraction}})
	yg.layout_flex(parent, nil)
	testing.expect_value(t, fixed.rect.width, 50)
	testing.expect(t, close_to(f1.rect.width, 250.0 / 3))
	testing.expect(t, close_to(f2.rect.width, 500.0 / 3))
	testing.expect_value(t, fixed.rect.x, 0)
	testing.expect_value(t, f1.rect.x, 60)
	testing.expect(t, close_to(f2.rect.x, 70 + 250.0 / 3))
}

@(test)
test_flex_fraction_limits :: proc(t: ^testing.T) {
	ui: yg.Ui
	yg.ui_init_headless(&ui)
	defer yg.ui_destroy(&ui)
	parent := root_make(&ui, {0, 0, 300, 100})
	yg.widget_add_flex(parent, {})
	c1 := child(&ui, parent, {0, 0, 0, 30})
	yg.widget_add_size(
		c1,
		{width = {1, .Fraction}, max_width = 50, height = {30, .Fixed}},
	)
	c2 := child(&ui, parent, {0, 0, 0, 20})
	// an infinite weight counts as 1
	yg.widget_add_size(c2, {width = {math.inf_f32(1), .Fraction}})
	yg.layout_flex(parent, nil)
	testing.expect_value(t, c1.rect.width, 50)
	testing.expect_value(t, c1.rect.height, 30)
	testing.expect_value(t, c2.rect.width, 250)
	testing.expect_value(t, c2.rect.height, 100)
}

@(test)
test_flex_padding_and_border :: proc(t: ^testing.T) {
	ui: yg.Ui
	yg.ui_init_headless(&ui)
	defer yg.ui_destroy(&ui)
	parent := root_make(&ui, {0, 0, 200, 100})
	flex := yg.widget_add_flex(parent, {align = .Start})
	yg.widget_add_size(parent, {padding = {10, 15, 20, 25}})
	yg.widget_add_border(parent, {width = 5})
	c := child(&ui, parent, {0, 0, 50, 20})
	yg.layout_flex(parent, nil)
	testing.expect_value(t, c.rect.x, 30)
	testing.expect_value(t, c.rect.y, 15)
	flex.align = .Stretch
	yg.layout_flex(parent, nil)
	testing.expect_value(t, c.rect.height, 60)
}

@(test)
test_flex_margins :: proc(t: ^testing.T) {
	ui: yg.Ui
	yg.ui_init_headless(&ui)
	defer yg.ui_destroy(&ui)
	parent := root_make(&ui, {0, 0, 200, 100})
	yg.widget_add_flex(parent, {gap = 10})
	c1 := child(&ui, parent, {0, 0, 40, 20})
	yg.widget_add_size(c1, {margin = {0, 15, 0, 5}})
	c2 := child(&ui, parent, {0, 0, 50, 30})
	yg.widget_add_size(c2, {margin = {0, 20, 0, 10}})
	// the sizes are `.Auto` but nothing measures them here
	yg.layout_flex(parent, nil)
	testing.expect_value(t, c1.rect.x, 5)
	testing.expect_value(t, c1.rect.width, 40)
	testing.expect_value(t, c2.rect.x, 80)
	testing.expect_value(t, c2.rect.width, 50)

	wide := root_make(&ui, {0, 0, 320, 100})
	yg.widget_add_flex(wide, {gap = 10})
	fixed := child(&ui, wide, {0, 0, 50, 40})
	yg.widget_add_size(
		fixed,
		{width = {50, .Fixed}, margin = {0, 10, 0, 10}},
	)
	frac := child(&ui, wide, {0, 0, 0, 40})
	yg.widget_add_size(
		frac,
		{width = {1, .Fraction}, margin = {0, 5, 0, 5}},
	)
	yg.layout_flex(wide, nil)
	testing.expect_value(t, fixed.rect.x, 10)
	testing.expect_value(t, frac.rect.width, 230)
	testing.expect_value(t, frac.rect.x, 85)
}

@(test)
test_flex_wrap_rows :: proc(t: ^testing.T) {
	ui: yg.Ui
	yg.ui_init_headless(&ui)
	defer yg.ui_destroy(&ui)
	parent := root_make(&ui, {0, 0, 200, 200})
	flex := yg.widget_add_flex(
		parent,
		{gap = 10, wrap = true, cross_gap = 6, align = .Start},
	)
	sizes := [5]render.Point{{80, 20}, {90, 30}, {70, 25}, {60, 40}, {100, 15}}
	c: [5]^yg.Widget
	for s, i in sizes {
		c[i] = child(&ui, parent, {0, 0, s.x, s.y})
	}
	yg.layout_flex(parent, nil)
	testing.expect_value(t, c[0].rect, render.Rect{0, 0, 80, 20})
	testing.expect_value(t, c[1].rect, render.Rect{90, 0, 90, 30})
	testing.expect_value(t, c[2].rect, render.Rect{0, 36, 70, 25})
	testing.expect_value(t, c[3].rect, render.Rect{80, 36, 60, 40})
	testing.expect_value(t, c[4].rect, render.Rect{0, 82, 100, 15})

	flex.justify = .Center
	flex.align = .Center
	yg.layout_flex(parent, nil)
	at := [5]render.Point{{10, 5}, {100, 0}, {30, 44}, {110, 36}, {50, 82}}
	for p, i in at {
		testing.expect_value(t, render.Point{c[i].rect.x, c[i].rect.y}, p)
	}

	// stretch takes the height of the row, not of the container
	flex.justify = .Start
	flex.align = .Stretch
	yg.layout_flex(parent, nil)
	for h, i in ([5]f32{30, 30, 40, 40, 15}) {
		testing.expect_value(t, c[i].rect.height, h)
	}
}

@(test)
test_flex_wrap_oversized_fraction_column :: proc(t: ^testing.T) {
	ui: yg.Ui
	yg.ui_init_headless(&ui)
	defer yg.ui_destroy(&ui)
	parent := root_make(&ui, {0, 0, 100, 200})
	yg.widget_add_flex(parent, {gap = 8, wrap = true, align = .Start})
	big := child(&ui, parent, {0, 0, 150, 24})
	next := child(&ui, parent, {0, 0, 40, 20})
	yg.layout_flex(parent, nil)
	testing.expect_value(t, big.rect, render.Rect{0, 0, 150, 24})
	testing.expect_value(t, next.rect, render.Rect{0, 32, 40, 20})

	frac_parent := root_make(&ui, {0, 0, 160, 200})
	yg.widget_add_flex(frac_parent, {gap = 10, wrap = true, align = .Start})
	fixed := child(&ui, frac_parent, {0, 0, 100, 30})
	frac := child(&ui, frac_parent, {0, 0, 0, 30})
	yg.widget_add_size(frac, {width = {1, .Fraction}, min_width = 80})
	for _ in 0 ..< 2 {
		yg.layout_flex(frac_parent, nil)
		testing.expect_value(t, fixed.rect, render.Rect{0, 0, 100, 30})
		testing.expect_value(t, frac.rect, render.Rect{0, 40, 160, 30})
	}

	col := root_make(&ui, {0, 0, 300, 100})
	yg.widget_add_flex(
		col,
		{
			direction = .Column,
			gap = 10,
			wrap = true,
			cross_gap = 12,
			align = .Start,
		},
	)
	a := child(&ui, col, {0, 0, 40, 45})
	b := child(&ui, col, {0, 0, 50, 45})
	c := child(&ui, col, {0, 0, 30, 45})
	yg.layout_flex(col, nil)
	testing.expect_value(t, a.rect, render.Rect{0, 0, 40, 45})
	testing.expect_value(t, b.rect, render.Rect{0, 55, 50, 45})
	testing.expect_value(t, c.rect, render.Rect{62, 0, 30, 45})
}

@(test)
test_layout_sizes :: proc(t: ^testing.T) {
	ui: yg.Ui
	yg.ui_init_headless(&ui)
	defer yg.ui_destroy(&ui)
	w := root_make(&ui, {10, 10, 50, 50})
	yg.layout_size(w, nil)
	testing.expect_value(t, w.rect, render.Rect{10, 10, 50, 50})
	s := yg.widget_add_size(w, yg.size_fixed(120, 80))
	yg.layout_size(w, nil)
	testing.expect_value(t, w.rect, render.Rect{10, 10, 120, 80})

	s^ = {padding = {5, 10, 15, 20}}
	border := yg.widget_add_border(w, {width = 3})
	yg.layout_size(w, nil)
	testing.expect_value(t, w.rect, render.Rect{10, 10, 36, 26})
	border.style = .None
	yg.layout_size(w, nil)
	testing.expect_value(t, w.rect, render.Rect{10, 10, 30, 20})

	s^ = yg.size_fixed(20, 200)
	s.min_width, s.max_width = 50, 100
	s.min_height, s.max_height = 50, 100
	yg.layout_size(w, nil)
	testing.expect_value(t, w.rect, render.Rect{10, 10, 50, 100})
	// fraction sizes start at the minimum
	s.width, s.height = {1, .Fraction}, {1, .Fraction}
	s.min_width, s.min_height = 40, 60
	s.max_width, s.max_height = 200, 200
	yg.layout_size(w, nil)
	testing.expect_value(t, w.rect, render.Rect{10, 10, 40, 60})
	// the minimum wins over the maximum
	s.width = {80, .Fixed}
	s.min_width, s.max_width = 120, 100
	yg.layout_size(w, nil)
	testing.expect_value(t, w.rect.width, 120)
}

@(test)
test_layout_auto_flex_size :: proc(t: ^testing.T) {
	ui: yg.Ui
	yg.ui_init_headless(&ui)
	defer yg.ui_destroy(&ui)
	parent := root_make(&ui, {})
	yg.widget_add_size(parent, {})
	flex := yg.widget_add_flex(parent, {gap = 10})
	child(&ui, parent, {0, 0, 40, 25})
	child(&ui, parent, {0, 0, 60, 35})
	child(&ui, parent, {0, 0, 100, 100}).hidden = true
	yg.layout_size(parent, nil)
	testing.expect_value(t, parent.rect, render.Rect{0, 0, 110, 35})
	flex.direction = .Column
	yg.layout_size(parent, nil)
	testing.expect_value(t, parent.rect, render.Rect{0, 0, 60, 70})

	margins := root_make(&ui, {})
	yg.widget_add_size(margins, {})
	yg.widget_add_flex(margins, {gap = 10})
	c1 := child(&ui, margins, {0, 0, 40, 20})
	yg.widget_add_size(c1, {margin = {5, 10, 15, 20}})
	c2 := child(&ui, margins, {0, 0, 50, 30})
	yg.widget_add_size(c2, {margin = {10, 5, 5, 15}})
	yg.layout_size(margins, nil)
	testing.expect_value(t, margins.rect, render.Rect{0, 0, 150, 45})

	// without flex: the bounding box
	box := root_make(&ui, {})
	yg.widget_add_size(box, {})
	child(&ui, box, {10, 5, 40, 20})
	child(&ui, box, {20, 15, 60, 30})
	yg.layout_size(box, nil)
	testing.expect_value(t, box.rect, render.Rect{0, 0, 80, 45})
}

@(test)
test_layout_anchored_is_out_of_flow :: proc(t: ^testing.T) {
	ui: yg.Ui
	yg.ui_init_headless(&ui)
	defer yg.ui_destroy(&ui)
	parent := root_make(&ui, {0, 0, 200, 100})
	yg.widget_add_flex(parent, {gap = 10})
	c1 := child(&ui, parent, {0, 0, 40, 20})
	c2 := child(&ui, parent, {0, 0, 50, 20})
	anchored := child(&ui, parent, {0, 0, 30, 30})
	yg.widget_add_anchor(anchored, {right = 0, bottom = 0})
	yg.layout_tree(parent, nil)
	testing.expect_value(t, c1.rect.x, 0)
	testing.expect_value(t, c2.rect.x, 50)
	testing.expect_value(t, anchored.rect, render.Rect{170, 70, 30, 30})
	testing.expect(t, !yg.widget_is_tree_layout_dirty(parent))
}

@(test)
test_layout_anchored_flex_keeps_stretch :: proc(t: ^testing.T) {
	ui: yg.Ui
	yg.ui_init_headless(&ui)
	defer yg.ui_destroy(&ui)
	root := root_make(&ui, {0, 0, 1280, 720})
	backdrop := child(&ui, root, {0, 0, 1280, 720})
	yg.widget_add_size(backdrop, {})
	yg.widget_add_anchor(
		backdrop,
		{left = 0, top = 0, right = 0, bottom = 0},
	)
	yg.widget_add_flex(
		backdrop,
		{direction = .Column, justify = .Center, align = .Center},
	)
	card := child(&ui, backdrop, {0, 0, 640, 480})
	yg.widget_add_size(card, yg.size_fixed(640, 480))
	yg.layout_tree(root, nil)
	testing.expect_value(t, backdrop.rect, render.Rect{0, 0, 1280, 720})
	testing.expect_value(t, card.rect, render.Rect{320, 120, 640, 480})

	root.rect = {0, 0, 1600, 900}
	yg.layout_tree(root, nil)
	testing.expect_value(t, backdrop.rect, render.Rect{0, 0, 1600, 900})
	testing.expect_value(t, card.rect, render.Rect{480, 210, 640, 480})
}

@(test)
test_layout_wrapping_bar_grows :: proc(t: ^testing.T) {
	ui: yg.Ui
	yg.ui_init_headless(&ui)
	defer yg.ui_destroy(&ui)
	root := root_make(&ui, {0, 0, 220, 300})
	root_size := yg.widget_add_size(root, yg.size_fixed(220, 300))
	yg.widget_add_flex(root, {direction = .Column})
	main_area := child(&ui, root, {})
	yg.widget_add_size(main_area, yg.size_fraction(1, 1))
	bar := child(&ui, root, {})
	yg.widget_add_size(
		bar,
		{width = {1, .Fraction}, padding = yg.insets_vh(4, 10)},
	)
	yg.widget_add_flex(
		bar,
		{gap = 10, wrap = true, justify = .Center, align = .Center},
	)
	buttons: [3]^yg.Widget
	for &b in buttons {
		b = child(&ui, bar, {0, 0, 80, 28})
		yg.widget_add_size(b, yg.size_fixed(80, 28))
	}
	yg.layout_tree(root, nil)
	testing.expect_value(t, bar.rect, render.Rect{0, 226, 220, 74})
	testing.expect_value(t, main_area.rect.height, 226)
	testing.expect_value(t, buttons[0].rect.y, 4)
	testing.expect_value(t, buttons[1].rect.y, 4)
	testing.expect_value(t, buttons[2].rect.y, 42)

	root_size.width = {300, .Fixed}
	yg.layout_tree(root, nil)
	testing.expect_value(t, bar.rect, render.Rect{0, 264, 300, 36})
	testing.expect_value(t, main_area.rect.height, 264)
	for b in buttons {
		testing.expect_value(t, b.rect.y, 4)
	}
}

@(test)
test_layout_anchored_wrapping_row :: proc(t: ^testing.T) {
	ui: yg.Ui
	yg.ui_init_headless(&ui)
	defer yg.ui_destroy(&ui)
	root := root_make(&ui, {0, 0, 200, 200})
	bar := child(&ui, root, {})
	yg.widget_add_size(bar, {})
	yg.widget_add_anchor(bar, {left = 10, right = 10, bottom = 5})
	yg.widget_add_flex(bar, {gap = 10, wrap = true, align = .Start})
	c1 := child(&ui, bar, {0, 0, 100, 20})
	yg.widget_add_size(c1, yg.size_fixed(100, 20))
	c2 := child(&ui, bar, {0, 0, 100, 20})
	yg.widget_add_size(c2, yg.size_fixed(100, 20))
	yg.layout_tree(root, nil)
	testing.expect_value(t, bar.rect, render.Rect{10, 145, 180, 50})
	testing.expect_value(t, c1.rect, render.Rect{0, 0, 100, 20})
	testing.expect_value(t, c2.rect, render.Rect{0, 30, 100, 20})
}
