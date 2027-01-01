// Components, widget helpers, visible collection and the other tests of the
// widget modules which need no renderer.
package tests

import "core:strings"
import "core:testing"

import yg "../yoguilib"
import "../yoguilib/render"

@(test)
test_layout_components :: proc(t: ^testing.T) {
	testing.expect_value(t, yg.insets_all(8), yg.Insets{8, 8, 8, 8})
	testing.expect_value(t, yg.insets_vh(6, 12), yg.Insets{6, 12, 6, 12})
	flex := yg.Flex_Container{gap = 8}
	testing.expect_value(t, yg.flex_cross_gap(flex), 8)
	flex.cross_gap = 12
	testing.expect_value(t, yg.flex_cross_gap(flex), 12)

	fixed := yg.size_fixed(100, 50)
	testing.expect_value(t, fixed.width, yg.Dimension{100, .Fixed})
	frac := yg.size_fraction(1, 0)
	testing.expect_value(t, frac.width.mode, yg.Sizing_Mode.Fraction)
	testing.expect_value(t, frac.height.mode, yg.Sizing_Mode.Auto)
}

@(test)
test_widget_make_and_components :: proc(t: ^testing.T) {
	ui: yg.Ui
	yg.ui_init_headless(&ui)
	defer yg.ui_destroy(&ui)
	caption := strings.clone("text", context.temp_allocator)
	w := yg.widget_make(
		&ui,
		nil,
		{
			name = "w",
			border = yg.Border{},
			text = yg.Text_Label{caption = caption},
		},
	)
	testing.expect_value(
		t,
		yg.border_width(w.border^),
		yg.DEFAULT_DESC_BORDER_WIDTH,
	)
	testing.expect(t, !w.handle_input)
	testing.expect(t, w.size == nil && w.background == nil)
	// the strings are copies
	testing.expect(t, raw_data(w.text.caption) != raw_data(caption))

	testing.expect(t, !yg.widget_set_caption(w, "text"))
	testing.expect(t, yg.widget_set_caption(w, "other"))
	// a part of the old string
	testing.expect(t, yg.widget_set_caption(w, w.text.caption[1:]))
	testing.expect_value(t, w.text.caption, "ther")
	testing.expect(t, yg.widget_set_font(w, "mono"))
	testing.expect(t, yg.widget_set_size_captions(w, {"a", "bb"}))
	testing.expect(t, !yg.widget_set_size_captions(w, {"a", "bb"}))
	// replacing a component frees the old strings
	yg.widget_add_text(w, {caption = "new", size_captions = {"c"}})
	testing.expect_value(t, w.text.caption, "new")
}

@(test)
test_widget_icon :: proc(t: ^testing.T) {
	ui: yg.Ui
	yg.ui_init_headless(&ui)
	defer yg.ui_destroy(&ui)
	w := yg.widget_make(&ui, nil, {})
	glyph := yg.Vector_Icon{fill = "M4 4H20V20Z"}
	icon := yg.widget_add_icon(w, glyph)
	testing.expect_value(t, icon.icon, glyph)
	testing.expect(t, !render.path_is_empty(&icon.fill_path))
	testing.expect(t, render.path_is_empty(&icon.stroke_path))
	testing.expect(t, !yg.widget_set_icon(w, glyph))
	testing.expect(t, yg.widget_set_icon(w, {stroke = "M4 4L20 20"}))
	testing.expect(t, render.path_is_empty(&icon.fill_path))
	testing.expect(t, !render.path_is_empty(&icon.stroke_path))
}

@(test)
test_widget_sync :: proc(t: ^testing.T) {
	number := 1
	testing.expect(t, !yg.assign_if_changed(&number, 1))
	testing.expect(t, yg.assign_if_changed(&number, 2))
	testing.expect_value(t, number, 2)

	ui: yg.Ui
	yg.ui_init_headless(&ui)
	defer yg.ui_destroy(&ui)
	yg.widget_update_caption(nil, "x")
	yg.widget_update_visibility(nil, false)
	yg.widget_update_input_enabled(nil, false)

	w := yg.widget_make(&ui, nil, {})
	clean :: proc(w: ^yg.Widget) {
		yg.widget_clear_layout_dirty(w)
		yg.widget_clear_dirty(w)
	}
	clean(w)
	yg.widget_update_caption(w, "x")
	testing.expect(t, !yg.widget_is_tree_dirty(w))
	yg.widget_add_text(w, {caption = "old"})
	yg.widget_update_caption(w, "old")
	testing.expect(t, !yg.widget_is_tree_dirty(w))
	yg.widget_update_caption(w, "new")
	testing.expect_value(t, w.text.caption, "new")
	testing.expect(t, yg.widget_is_tree_dirty(w))

	clean(w)
	yg.widget_update_visibility(w, true)
	testing.expect(t, !w.layout_dirty)
	yg.widget_update_visibility(w, false)
	testing.expect(t, w.hidden && w.layout_dirty)
	w.hidden = false

	clean(w)
	yg.widget_update_input_enabled(w, true)
	testing.expect(t, !w.dirty)
	yg.widget_update_input_enabled(w, false)
	testing.expect(t, w.input_disabled && w.dirty && !w.layout_dirty)
}

@(test)
test_visible_contains :: proc(t: ^testing.T) {
	v := yg.Visible_Widget{abs_rect = {10, 10, 50, 50}}
	testing.expect(t, yg.visible_widget_contains(v, {10, 10}))
	testing.expect(t, yg.visible_widget_contains(v, {59, 59}))
	testing.expect(t, !yg.visible_widget_contains(v, {60, 10}))
	v.has_clip = true
	v.clip_rect = {20, 20, 15, 15}
	testing.expect(t, yg.visible_widget_contains(v, {25, 25}))
	testing.expect(t, !yg.visible_widget_contains(v, {15, 15}))
	testing.expect(t, !yg.visible_widget_contains(v, {40, 40}))
}

@(test)
test_collect_visible :: proc(t: ^testing.T) {
	ui: yg.Ui
	yg.ui_init_headless(&ui)
	defer yg.ui_destroy(&ui)
	make_at :: proc(
		ui: ^yg.Ui,
		parent: ^yg.Widget,
		rect: render.Rect,
	) -> ^yg.Widget {
		return yg.widget_make(ui, parent, {rect = rect})
	}
	root := make_at(&ui, nil, {0, 0, 640, 480})
	on := make_at(&ui, root, {10, 10, 100, 100})
	hidden := make_at(&ui, root, {120, 10, 50, 50})
	hidden.hidden = true
	make_at(&ui, hidden, {5, 5, 20, 20})
	off := make_at(&ui, root, {700, 50, 100, 100})
	make_at(&ui, off, {5, 5, 50, 50})
	nested := make_at(&ui, on, {10, 10, 40, 40})

	list := make([dynamic]yg.Visible_Widget)
	defer delete(list)
	yg.widgets_collect_visible(root, {640, 480}, false, &list)
	testing.expect_value(t, len(list), 3)
	testing.expect(t, list[0].widget == root && list[1].widget == on)
	testing.expect(t, list[2].widget == nested)
	testing.expect_value(t, list[2].abs_rect, render.Rect{20, 20, 40, 40})

	// clip propagation
	clipper := make_at(&ui, nil, {0, 0, 640, 480})
	parent := make_at(&ui, clipper, {50, 50, 200, 100})
	parent.clip_children = true
	child := make_at(&ui, parent, {10, 10, 300, 50})
	make_at(&ui, child, {5, 5, 20, 20})
	make_at(&ui, clipper, {300, 50, 100, 100})
	// outside the clip rect: culled
	make_at(&ui, parent, {300, 0, 50, 50})
	yg.widgets_collect_visible(clipper, {640, 480}, false, &list)
	testing.expect_value(t, len(list), 5)
	for v, i in list {
		testing.expect_value(t, v.has_clip, i == 2 || i == 3)
		if v.has_clip {
			testing.expect_value(
				t,
				v.clip_rect,
				render.Rect{50, 50, 200, 100},
			)
		}
	}
	yg.widgets_collect_visible(clipper, {640, 480}, true, &list)
	testing.expect_value(t, len(list), 6)
	for v in list {
		testing.expect(t, !v.has_clip)
	}
}

@(test)
test_fixed_colors :: proc(t: ^testing.T) {
	ui: yg.Ui
	yg.ui_init_headless(&ui)
	defer yg.ui_destroy(&ui)
	root := yg.widget_make(
		&ui,
		nil,
		{
			background = yg.Background{color = yg.Color_Role.Surface},
			border = yg.Border{color = yg.Color_Role.Border},
		},
	)
	fixed := yg.widget_make(
		&ui,
		root,
		{text = yg.Text_Label{color = render.Color{1, 0, 0, 1}}},
	)
	fixed.hidden = true
	// transparent colors and black shadows are fine
	yg.widget_make(
		&ui,
		root,
		{
			background = yg.Background {
				color = render.Color{},
				shadow = {{2, 2}, 4, render.Color{0, 0, 0, 0.5}},
			},
		},
	)
	found := yg.widgets_with_fixed_colors(root, context.temp_allocator)
	testing.expect_value(t, len(found), 1)
	testing.expect(t, len(found) == 1 && found[0] == fixed)
}

when ODIN_DEBUG {

	@(test)
	test_widget_dump :: proc(t: ^testing.T) {
		ui: yg.Ui
		yg.ui_init_headless(&ui)
		defer yg.ui_destroy(&ui)
		root := yg.widget_make(&ui, nil, {name = "root"})
		child := yg.widget_make(
			&ui,
			root,
			{
				name = "child",
				size = yg.size_fixed(1, 2),
				text = yg.Text_Label{caption = "shown"},
				background = yg.Background {
					color = yg.Color_Role.Surface,
				},
			},
		)
		yg.widget_add_icon(child, {fill = "M0 0H1V1Z"})
		text := yg.widget_dump(root)
		defer delete(text)
		for part in ([]string{"\"root\"", "\"child\"", "shown", "Fixed"}) {
			testing.expect(t, strings.contains(text, part), part)
		}
		alone := yg.widget_dump(root, false)
		defer delete(alone)
		testing.expect(t, !strings.contains(alone, "\"child\""))
	}
}
