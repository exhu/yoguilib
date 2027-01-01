package tests

import "core:testing"

import yg "../yoguilib"

@(test)
test_widget_tree :: proc(t: ^testing.T) {
	ui: yg.Ui
	yg.ui_init_headless(&ui)
	defer yg.ui_destroy(&ui)
	root := yg.widget_create(&ui, "root")
	a := yg.widget_create(&ui, "a")
	b := yg.widget_create(&ui, "b")
	leaf := yg.widget_create(&ui, "leaf")
	root.is_view = true

	yg.widget_add_child(a, leaf)
	yg.widget_add_child(root, a)
	yg.widget_add_child(root, b)
	yg.widget_add_child(root, b)
	testing.expect_value(t, len(root.children), 2)
	testing.expect(t, leaf.parent_view == root && a.parent_view == root)
	testing.expect(t, yg.widget_is_child_of(leaf, root))
	testing.expect(t, !yg.widget_is_child_of(root, leaf))
	testing.expect(t, yg.widget_find(root, "leaf") == leaf)
	testing.expect(t, yg.widget_find(root, "none") == nil)

	// reparenting
	yg.widget_add_child(b, leaf)
	testing.expect(t, len(a.children) == 0 && leaf.parent == b)
	testing.expect(t, yg.widget_remove_child(b, leaf))
	testing.expect(t, !yg.widget_remove_child(b, leaf))
	testing.expect(t, leaf.parent == nil && leaf.parent_view == nil)
	testing.expect(t, yg.ui_widget(&ui, leaf.handle) == leaf)
	testing.expect(t, yg.ui_widget(&ui, {}) == nil)
}

@(test)
test_widget_dirty_flags :: proc(t: ^testing.T) {
	ui: yg.Ui
	yg.ui_init_headless(&ui)
	defer yg.ui_destroy(&ui)
	root := yg.widget_create(&ui)
	mid := yg.widget_create(&ui)
	leaf := yg.widget_create(&ui)
	yg.widget_add_child(root, mid)
	yg.widget_add_child(mid, leaf)
	clean :: proc(root: ^yg.Widget) {
		yg.widget_clear_layout_dirty(root)
		yg.widget_clear_dirty(root)
	}
	dirty :: yg.widget_is_tree_dirty
	layout :: yg.widget_is_tree_layout_dirty
	testing.expect(t, dirty(root) && layout(root))

	clean(root)
	testing.expect(t, !dirty(root) && !layout(root))
	yg.widget_update(leaf, .Visuals)
	testing.expect(t, leaf.dirty && dirty(root) && !layout(root))
	testing.expect(t, !mid.dirty)

	clean(root)
	yg.widget_update(leaf, .Content)
	testing.expect(t, dirty(root) && !layout(root))
	yg.widget_add_size(leaf, {})
	yg.widget_update(leaf, .Content)
	testing.expect(t, layout(root) && mid.layout_dirty)

	clean(root)
	yg.widget_update(mid, .Layout)
	testing.expect(t, root.layout_dirty && mid.layout_dirty)
	testing.expect(t, !leaf.layout_dirty)

	clean(root)
	yg.widget_update(mid, .All)
	testing.expect(t, root.layout_dirty && leaf.layout_dirty && leaf.dirty)

	// hidden subtrees need nothing
	clean(root)
	mid.hidden = true
	yg.widget_update(leaf, .Layout)
	root.dirty, root.layout_dirty = false, false
	testing.expect(t, !dirty(root) && !layout(root))

	clean(root)
	mid.hidden = false
	mid.is_view = true
	yg.widget_update(mid, .Parent_View)
	testing.expect(t, leaf.parent_view == mid)
}

@(test)
test_widget_release :: proc(t: ^testing.T) {
	Model :: struct {
		using model: yg.Model,
	}
	ui: yg.Ui
	yg.ui_init_headless(&ui)
	defer yg.ui_destroy(&ui)
	s := &ui.models
	parent := yg.widget_create(&ui)
	child := yg.widget_create(&ui)
	unrelated := yg.widget_create(&ui)
	yg.widget_add_child(parent, child)
	yg.ui_set_root(&ui, parent)
	shared := yg.model_create_shared(s, Model)
	of_parent := yg.model_create_for_widget(s, parent.handle, Model)
	of_child := yg.model_create_for_widget(s, child.handle, Model)
	of_other := yg.model_create_for_widget(s, unrelated.handle, Model)
	callback := yg.View_Callback {
		procedure = proc(data: rawptr) {},
	}
	for w in ([]^yg.Widget{parent, child, unrelated}) {
		yg.model_watch_widget_view(s, shared.slot, w.handle, callback)
	}
	handle, child_handle := parent.handle, child.handle

	yg.ui_release_widget(&ui, parent)
	yg.ui_release_widget(&ui, nil)
	testing.expect(t, yg.ui_widget(&ui, handle) == nil)
	testing.expect(t, yg.ui_widget(&ui, child_handle) == nil)
	testing.expect(t, yg.ui_root(&ui) == nil)
	testing.expect_value(t, yg.ui_widget_count(&ui), 1)
	testing.expect(t, !yg.handle_is_alive(of_parent))
	testing.expect(t, !yg.handle_is_alive(of_child))
	testing.expect(t, yg.handle_is_alive(of_other))
	testing.expect(t, yg.handle_is_alive(shared))
	views: [dynamic]yg.View_Watch
	controllers: [dynamic]^yg.Controller
	systems: [dynamic]^yg.Widget_System
	defer delete(views)
	yg.model_store_collect_observers(
		s,
		{shared.slot},
		&controllers,
		&views,
		&systems,
	)
	testing.expect_value(t, len(views), 1)
	testing.expect_value(t, views[0].owner, unrelated.handle)
}
