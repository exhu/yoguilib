package tests

import "base:runtime"
import "core:testing"

import yg "../yoguilib"

@(private = "file")
Counter :: struct {
	using model: yg.Model,
	value:       int,
}

@(private = "file")
Other :: struct {
	using model: yg.Model,
}

@(test)
test_model_versions_and_readers :: proc(t: ^testing.T) {
	m: Counter
	testing.expect_value(t, yg.model_version(&m), 1)
	h := yg.model_handle(&m)
	r := yg.handle_reader(h)
	testing.expect(t, yg.reader_changed(&r))
	testing.expect(t, !yg.reader_changed(&r))
	yg.handle_edit(h).value = 5
	yg.handle_commit(h)
	testing.expect_value(t, yg.model_version(&m), 2)
	testing.expect(t, yg.reader_changed(&r))
	testing.expect_value(t, yg.reader_get(r).value, 5)
	testing.expect(t, yg.handle_is_alive(h) && yg.reader_is_alive(r))
}

@(test)
test_ui_settings :: proc(t: ^testing.T) {
	m: yg.Ui_Settings_Model
	testing.expect_value(t, m.mouse_open_action, .Double_Click)
	v := yg.model_version(&m)
	yg.ui_settings_set_mouse_open_action(&m, .Double_Click)
	testing.expect_value(t, yg.model_version(&m), v)
	yg.ui_settings_set_mouse_open_action(&m, .Single_Click)
	yg.ui_settings_set_mouse_open_action(&m, .Single_Click)
	testing.expect_value(t, yg.model_version(&m), v + 1)
	testing.expect_value(t, m.mouse_open_action, .Single_Click)
}

@(test)
test_window_metrics_model :: proc(t: ^testing.T) {
	m: yg.Window_Metrics_Model
	v := yg.model_version(&m)
	yg.window_metrics_sync(&m, {})
	testing.expect_value(t, yg.model_version(&m), v)
	s := yg.Window_Metrics{800, 600, 1600, 1200, 2, 2, 1, false}
	yg.window_metrics_sync(&m, s)
	yg.window_metrics_sync(&m, s)
	testing.expect_value(t, yg.model_version(&m), v + 1)
	s.fullscreen = true
	yg.window_metrics_sync(&m, s)
	testing.expect_value(t, yg.model_version(&m), v + 2)
	testing.expect_value(t, m.metrics, s)
}

@(test)
test_model_store_owners :: proc(t: ^testing.T) {
	s: yg.Model_Store
	yg.model_store_init(&s)
	defer yg.model_store_destroy(&s)
	c: yg.Controller
	w := yg.Widget_Handle{1, 1}

	testing.expect_value(t, yg.model_live_count(&s), 0)
	testing.expect_value(
		t,
		yg.model_find_system(&s, Counter),
		yg.Model_Slot_Id{},
	)
	system := yg.model_create_system(&s, Counter)
	other := yg.model_create_system(&s, Other)
	shared := yg.model_create_shared(&s, Counter)
	owned := yg.model_create_for_controller(&s, &c, Counter)
	of_widget := yg.model_create_for_widget(&s, w, Counter)
	own := new(Counter)
	registered := yg.model_register_shared(&s, own)

	testing.expect_value(t, yg.model_live_count(&s), 6)
	testing.expect(t, yg.model_is_registered(own))
	testing.expect_value(t, own.slot, registered.slot)
	testing.expect_value(t, yg.model_find_system(&s, Counter), system.slot)
	testing.expect_value(t, yg.model_find_system(&s, Other), other.slot)
	kinds := []struct {
		id:   yg.Model_Slot_Id,
		kind: yg.Model_Owner_Kind,
	} {
		{system.slot, .System},
		{shared.slot, .Shared},
		{owned.slot, .Controller},
		{of_widget.slot, .Widget},
	}
	for k in kinds {
		testing.expect_value(t, yg.model_owner_kind(&s, k.id), k.kind)
	}
	// an existing owner is kept
	again := yg.model_ensure_for_widget(&s, w, own)
	testing.expect_value(t, again.slot, registered.slot)
	testing.expect_value(
		t,
		yg.model_owner_kind(&s, again.slot),
		yg.Model_Owner_Kind.Shared,
	)

	// a reused slot does not revive old handles
	stale := shared
	testing.expect(t, yg.model_dispose(&s, shared.slot))
	testing.expect(t, !yg.model_dispose(&s, shared.slot))
	testing.expect(t, !yg.handle_is_alive(stale))
	fresh := yg.model_create_shared(&s, Counter)
	testing.expect_value(t, fresh.slot.idx, stale.slot.idx)
	testing.expect(
		t,
		yg.handle_is_alive(fresh) && !yg.handle_is_alive(stale),
	)

	yg.model_store_on_widget_released(&s, w)
	testing.expect(t, !yg.handle_is_alive(of_widget))
	yg.model_store_on_controller_removed(&s, &c)
	testing.expect(t, !yg.handle_is_alive(owned))
	yg.model_store_dispose_all(&s)
	testing.expect_value(t, yg.model_live_count(&s), 0)
	testing.expect(t, !yg.handle_is_alive(system))
}

@(test)
test_model_store_destroy_proc :: proc(t: ^testing.T) {
	Named :: struct {
		using model: yg.Model,
		items:       [dynamic]int,
		destroyed:   ^int,
	}
	s: yg.Model_Store
	yg.model_store_init(&s)
	defer yg.model_store_destroy(&s)
	destroyed := 0
	destroy := proc(model: rawptr, allocator: runtime.Allocator) {
		m := (^Named)(model)
		m.destroyed^ += 1
		delete(m.items)
		free(m, allocator)
	}
	h := yg.model_create_shared(&s, Named, destroy)
	h.model.destroyed = &destroyed
	append(&h.model.items, 1)

	// while a callback runs, the memory stays
	s.defer_frees = 1
	yg.model_dispose(&s, h.slot)
	testing.expect(t, !yg.handle_is_alive(h))
	testing.expect_value(t, destroyed, 0)
	testing.expect_value(t, h.model.items[0], 1)
	s.defer_frees = 0
	yg.model_store_flush_dead(&s)
	testing.expect_value(t, destroyed, 1)
}

@(test)
test_model_store_watches :: proc(t: ^testing.T) {
	s: yg.Model_Store
	yg.model_store_init(&s)
	defer yg.model_store_destroy(&s)
	c1, c2: yg.Controller
	system: yg.Widget_System
	w1, w2 := yg.Widget_Handle{1, 1}, yg.Widget_Handle{2, 1}
	callback := yg.View_Callback {
		procedure = proc(data: rawptr) {},
	}
	a := yg.model_create_shared(&s, Counter)
	b := yg.model_create_shared(&s, Counter)
	for id in ([]yg.Model_Slot_Id{a.slot, b.slot}) {
		yg.model_watch_controller(&s, id, &c1)
		yg.model_watch_controller(&s, id, &c1)
		yg.model_watch_system(&s, id, &system)
		yg.model_watch_widget_view(&s, id, w1, callback)
		yg.model_watch_system_view(&s, id, callback)
	}
	yg.model_watch_controller(&s, a.slot, &c2)
	yg.model_watch_widget_view(&s, a.slot, w2, callback)
	yg.model_watch_controller_view(&s, a.slot, &c2, callback)

	controllers: [dynamic]^yg.Controller
	views: [dynamic]yg.View_Watch
	systems: [dynamic]^yg.Widget_System
	defer {
		delete(controllers)
		delete(views)
		delete(systems)
	}
	collect :: proc(
		s: ^yg.Model_Store,
		ids: []yg.Model_Slot_Id,
		controllers: ^[dynamic]^yg.Controller,
		views: ^[dynamic]yg.View_Watch,
		systems: ^[dynamic]^yg.Widget_System,
	) {
		clear(controllers)
		clear(views)
		clear(systems)
		yg.model_store_collect_observers(s, ids, controllers, views, systems)
	}
	ids := []yg.Model_Slot_Id{a.slot, b.slot}
	collect(&s, ids, &controllers, &views, &systems)
	testing.expect_value(t, len(controllers), 2)
	// w1, system, w2 and c2
	testing.expect_value(t, len(views), 4)
	testing.expect_value(t, len(systems), 1)

	yg.model_store_on_widget_released(&s, w1)
	yg.model_store_on_controller_removed(&s, &c2)
	yg.model_store_on_system_unregistered(&s, &system)
	collect(&s, ids, &controllers, &views, &systems)
	testing.expect(t, len(controllers) == 1 && controllers[0] == &c1)
	// the system view and that of w2
	testing.expect_value(t, len(views), 2)
	testing.expect_value(t, views[0].owner, nil)
	testing.expect_value(t, views[1].owner, w2)
	testing.expect_value(t, len(systems), 0)
	yg.model_unwatch_controller(&s, a.slot, &c1)
	yg.model_unwatch_controller(&s, b.slot, &c1)
	collect(&s, ids, &controllers, &views, &systems)
	testing.expect_value(t, len(controllers), 0)

	// commits queue each model once
	for _ in 0 ..< 2 {
		yg.handle_edit(a)
		yg.handle_commit(a)
	}
	testing.expect(t, yg.model_store_has_dirty(&s))
	dirty: [dynamic]yg.Model_Slot_Id
	defer delete(dirty)
	yg.model_store_take_dirty(&s, &dirty)
	testing.expect(t, len(dirty) == 1 && dirty[0] == a.slot)
	testing.expect(t, !yg.model_store_has_dirty(&s))
}
