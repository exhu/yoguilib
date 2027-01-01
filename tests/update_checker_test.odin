// Ports of the update checker tests of the D library.
package tests

import "core:strings"
import "core:testing"

import yg "../yoguilib"
import "../yoguilib/render"

// Root with a fixed size text child and a snapshot of both.
@(private = "file")
Checked_Tree :: struct {
	ui:      yg.Ui,
	root:    ^yg.Widget,
	child:   ^yg.Widget,
	checker: yg.Update_Checker,
}

@(private = "file")
tree_init :: proc(c: ^Checked_Tree) {
	yg.ui_init_headless(&c.ui)
	c.root = yg.widget_make(&c.ui, nil, {rect = {0, 0, 200, 100}})
	c.child = yg.widget_make(
		&c.ui,
		c.root,
		{
			name = "child",
			rect = {0, 0, 50, 20},
			size = yg.size_fixed(50, 20),
			text = yg.Text_Label{caption = "a"},
		},
	)
	yg.update_checker_init(&c.checker)
	yg.update_checker_settle(&c.checker, c.root)
}

@(private = "file")
tree_destroy :: proc(c: ^Checked_Tree) {
	yg.update_checker_destroy(&c.checker)
	yg.ui_destroy(&c.ui)
}

// One miss on the child, which is not returned again.
@(private = "file")
expect_missed :: proc(
	t: ^testing.T,
	c: ^Checked_Tree,
	groups: yg.Update_Groups,
	needed: yg.Widget_Update_Scope,
	visibility := false,
	loc := #caller_location,
) {
	missed := yg.update_checker_take_missed(&c.checker, c.root)
	testing.expect_value(t, len(missed), 1, loc = loc)
	if len(missed) != 1 {
		return
	}
	testing.expect(t, missed[0].widget == c.child, loc = loc)
	testing.expect_value(t, missed[0].groups, groups, loc = loc)
	testing.expect_value(t, missed[0].visibility, visibility, loc = loc)
	testing.expect_value(t, missed[0].needed, needed, loc = loc)
	expect_none(t, c, loc)
}

@(private = "file")
expect_none :: proc(
	t: ^testing.T,
	c: ^Checked_Tree,
	loc := #caller_location,
) {
	missed := yg.update_checker_take_missed(&c.checker, c.root)
	testing.expect_value(t, len(missed), 0, loc = loc)
}

@(test)
test_update_checker_marked_changes :: proc(t: ^testing.T) {
	c: Checked_Tree
	tree_init(&c)
	defer tree_destroy(&c)
	expect_none(t, &c)
	c.child.rect.x = 5
	expect_none(t, &c)

	yg.widget_set_caption(c.child, "b")
	yg.widget_update(c.child, .Content)
	c.child.size.padding = yg.insets_all(2)
	yg.widget_update(c.child, .Layout)
	c.child.hidden = true
	yg.widget_update(c.child, .Layout)
	expect_none(t, &c)
}

@(test)
test_update_checker_paint_marks :: proc(t: ^testing.T) {
	c: Checked_Tree
	tree_init(&c)
	defer tree_destroy(&c)
	yg.widget_set_caption(c.child, "b")
	expect_missed(t, &c, {.Text}, .Visuals)

	c.child.input_disabled = true
	c.child.content_offset = {0, 1}
	expect_missed(t, &c, {.Content_Offset, .Input_Enabled}, .Visuals)

	yg.widget_add_background(c.child, {color = render.Color{0, 0, 0, 1}})
	expect_missed(t, &c, {.Background}, .Visuals)
}

@(test)
test_update_checker_auto_text :: proc(t: ^testing.T) {
	c: Checked_Tree
	tree_init(&c)
	defer tree_destroy(&c)
	c.child.size.width = {}
	yg.update_checker_settle(&c.checker, c.root)
	yg.widget_set_caption(c.child, "longer")
	yg.widget_update(c.child, .Visuals)
	expect_missed(t, &c, {.Auto_Text}, .Content)
}

@(test)
test_update_checker_layout_inputs :: proc(t: ^testing.T) {
	c: Checked_Tree
	tree_init(&c)
	defer tree_destroy(&c)
	c.child.size.padding = yg.insets_all(4)
	yg.widget_update(c.child, .Visuals)
	expect_missed(t, &c, {.Size}, .Layout)

	anchor := yg.widget_add_anchor(c.child, {})
	expect_missed(t, &c, {.Anchor}, .Layout)
	anchor.left = 3
	expect_missed(t, &c, {.Anchor}, .Layout)

	id := yg.widget_add_attach_id(c.child, {"a"})
	expect_missed(t, &c, {.Attach_Id}, .Layout)
	id.name = "b"
	expect_missed(t, &c, {.Attach_Id}, .Layout)

	attached := yg.widget_add_attached_to(c.child, {target = "target"})
	expect_missed(t, &c, {.Attached_To}, .Layout)
	// written by the layout
	attached.is_resolved = true
	expect_none(t, &c)
	attached.target = "other"
	expect_missed(t, &c, {.Attached_To}, .Layout)
	attached.pivot = render.Point{0, 0}
	expect_missed(t, &c, {.Attached_To}, .Layout)
	attached.target_point = render.Point{1, 1}
	expect_missed(t, &c, {.Attached_To}, .Layout)
	attached.keep_in_parent = true
	expect_missed(t, &c, {.Attached_To}, .Layout)
}

@(test)
test_update_checker_visibility :: proc(t: ^testing.T) {
	c: Checked_Tree
	tree_init(&c)
	defer tree_destroy(&c)
	c.child.hidden = true
	expect_missed(t, &c, {}, .Layout, true)

	yg.widget_update(c.child, .Layout)
	yg.update_checker_settle(&c.checker, c.root)
	testing.expect(t, c.child.layout_dirty)
	// changes of a hidden widget do not matter until it is shown
	yg.widget_set_caption(c.child, "b")
	expect_none(t, &c)
	c.child.hidden = false
	expect_missed(t, &c, {}, .Layout, true)
}

@(test)
test_update_checker_added_and_removed :: proc(t: ^testing.T) {
	c: Checked_Tree
	tree_init(&c)
	defer tree_destroy(&c)
	added := yg.widget_make(&c.ui, c.root, {rect = {0, 0, 10, 10}})
	added.input_disabled = true
	expect_none(t, &c)

	yg.widget_remove_child(c.root, c.child)
	yg.update_checker_settle(&c.checker, c.root)
	testing.expect(t, c.child.handle not_in c.checker.entries)
	yg.update_checker_remove(&c.checker, added.handle)
	testing.expect(t, added.handle not_in c.checker.entries)
	// it has no parent, so `ui_destroy` would not reach it by the tree
	yg.ui_release_widget(&c.ui, c.child)
}

@(test)
test_update_checker_describe :: proc(t: ^testing.T) {
	c: Checked_Tree
	tree_init(&c)
	defer tree_destroy(&c)
	text := yg.missed_update_describe(
		{c.child, {.Size}, false, .Layout},
	)
	for part in ([]string{"'child'", "size", "widget_update(.Layout)"}) {
		testing.expect(t, strings.contains(text, part))
	}
}

@(test)
test_update_checker_theme_colors :: proc(t: ^testing.T) {
	c: Checked_Tree
	tree_init(&c)
	defer tree_destroy(&c)
	bg := yg.widget_add_background(
		c.child,
		{color = yg.Color_Role.Surface},
	)
	yg.update_checker_settle(&c.checker, c.root)
	red := render.Color{1, 0, 0, 1}
	blue := render.Color{0, 0, 1, 1}
	green := render.Color{0, 1, 0, 1}
	role := yg.Theme_Color(yg.Color_Role.Accent)
	for color in ([]yg.Theme_Color {
			role,
			yg.theme_color_with_alpha(role, 0.5),
			red,
			yg.theme_color_pair(red, blue),
			yg.theme_color_pair(red, green),
			yg.theme_color_pair(blue, green),
		}) {
		bg.color = color
		expect_missed(t, &c, {.Background}, .Visuals)
		bg.color = color
		expect_none(t, &c)
	}
	bg.shadow.color = role
	expect_missed(t, &c, {.Background}, .Visuals)
	c.child.text.color = role
	expect_missed(t, &c, {.Text}, .Visuals)
}
