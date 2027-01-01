package tests

import "core:testing"
import sdl "vendor:sdl3"

import yg "../yoguilib"

@(test)
test_payload_round_trip :: proc(t: ^testing.T) {
	Forty :: struct {
		words: [5]u64,
	}
	Layout_A :: struct {
		x: i64,
	}
	Layout_B :: struct {
		x: i64,
	}
	Padded :: struct {
		a: u8,
		b: u64,
	}

	p := yg.payload_make(42)
	testing.expect(t, !yg.payload_is_empty(p))
	v, ok := yg.payload_get(p, int)
	testing.expect(t, ok && v == 42)
	_, ok = yg.payload_get(p, f64)
	testing.expect(t, !ok)
	testing.expect(t, yg.payload_is_empty({}))

	forty := yg.payload_make(Forty{{1, 2, 3, 4, 5}})
	f, f_ok := yg.payload_get(forty, Forty)
	testing.expect(t, f_ok && f.words == {1, 2, 3, 4, 5})

	// stale bytes of a larger value do not make equal values differ
	a, b := forty, yg.payload_make(Forty{max(u64)})
	yg.payload_set(&a, Padded{7, 99})
	yg.payload_set(&b, Padded{7, 99})
	testing.expect(t, a == b)
	testing.expect(
		t,
		yg.payload_make(Layout_A{10}) != yg.payload_make(Layout_B{10}),
	)
}

@(test)
test_event_kinds :: proc(t: ^testing.T) {
	window := proc(kind: yg.Window_Event_Kind) -> yg.App_Event {
		return {data = yg.Window_Data{kind = kind, window_id = 7}}
	}
	for kind in yg.Window_Event_Kind {
		ev := window(kind)
		testing.expect(t, yg.event_is_window(ev))
		redraw := yg.event_is_window_redraw(ev)
		#partial switch kind {
		case .Close, .Mouse_Enter, .Mouse_Leave, .Focus_Lost:
			testing.expect(t, !redraw)
		case:
			testing.expect(t, redraw)
		}
		testing.expect_value(t, yg.event_is_quit(ev), kind == .Close)
	}
	key := yg.App_Event{data = yg.Key_Data{key = sdl.K_RETURN}}
	testing.expect(t, yg.event_is_keyboard(key) && !yg.event_is_mouse(key))
	pinch := yg.App_Event{data = yg.Pinch_Data{scale = 1}}
	testing.expect(t, yg.event_is_mouse(pinch))
	pad := yg.App_Event{data = yg.Gamepad_Device_Data{3, true}}
	testing.expect(t, yg.event_is_gamepad(pad) && !yg.event_is_mouse(pad))
	testing.expect(t, yg.event_is_quit({data = yg.Quit_Data{}}))
}

@(test)
test_event_equality_and_ownership :: proc(t: ^testing.T) {
	a := yg.event_text_input(1, "hello")
	b := yg.event_text_input(1, "hello")
	c := yg.event_text_editing(1, "hello", 2, 1)
	defer yg.event_destroy(&a)
	defer yg.event_destroy(&b)
	defer yg.event_destroy(&c)
	testing.expect(t, yg.event_equals(a, b))
	testing.expect(t, !yg.event_equals(a, c))
	testing.expect_value(t, c.data.(yg.Text_Editing_Data).length, 1)

	system: yg.Widget_System
	other: yg.Widget_System
	ev := yg.App_Event{data = yg.System_Data{&system, 1, {}, 3}}
	testing.expect(t, yg.event_equals(ev, ev))
	testing.expect(
		t,
		!yg.event_equals(ev, {data = yg.System_Data{&other, 1, {}, 3}}),
	)
	testing.expect(
		t,
		!yg.event_equals(ev, {data = yg.System_Data{&system, 1, {}, 4}}),
	)
}

@(private = "file")
Names :: struct {
	play:   yg.Event_Id,
	seek:   yg.View_Event(int),
	ping:   yg.View_Event(struct{}),
	custom: yg.Event_Id `event:"shared.custom"`,
}

@(test)
test_event_registry :: proc(t: ^testing.T) {
	reg: yg.Event_Registry
	yg.event_registry_init(&reg)
	defer yg.event_registry_destroy(&reg)

	testing.expect_value(t, yg.event_count(&reg), 0)
	testing.expect_value(t, yg.event_find(&reg, "a"), yg.Event_Id(0))
	testing.expect_value(t, yg.event_name(&reg, 0), "#0")
	testing.expect_value(t, yg.event_name(&reg, 3), "#3")
	testing.expect(t, !yg.event_is_registered(&reg, 1))

	a := yg.event_register(&reg, "test.a")
	b := yg.event_register(&reg, "test.b")
	testing.expect(t, a == 1 && b == 2)
	testing.expect_value(t, yg.event_register(&reg, "test.a"), a)
	testing.expect_value(t, yg.event_count(&reg), 2)
	testing.expect_value(t, yg.event_name(&reg, a), "test.a")
	testing.expect_value(t, yg.event_find(&reg, "test.b"), b)
}

@(test)
test_event_sets_and_view_events :: proc(t: ^testing.T) {
	ui: yg.Ui
	yg.ui_init_headless(&ui)
	defer yg.ui_destroy(&ui)

	set: Names
	testing.expect(t, !yg.event_set_find(&ui, &set))
	yg.event_set_register(&ui, &set, "test.main")
	reg := &ui.events
	testing.expect_value(t, yg.event_name(reg, set.play), "test.main.play")
	testing.expect_value(t, yg.event_name(reg, set.seek.id), "test.main.seek")
	testing.expect_value(t, yg.event_name(reg, set.custom), "shared.custom")

	again: Names
	yg.event_set_register(&ui, &again, "test.main")
	testing.expect_value(t, again, set)
	testing.expect_value(t, yg.event_count(reg), 4)
	found: Names
	testing.expect(t, yg.event_set_find(&ui, &found))
	testing.expect_value(t, found, set)

	ev := yg.view_event_make(set.seek, {}, 77)
	testing.expect(t, yg.view_event_matches(set.seek, ev))
	testing.expect(t, !yg.view_event_matches(set.ping, ev))
	testing.expect_value(t, yg.view_event_payload(set.seek, ev), 77)
	ping := yg.view_event_signal(set.ping, {})
	testing.expect(t, yg.view_event_matches(set.ping, ping))
	testing.expect(
		t,
		yg.payload_is_empty(ping.data.(yg.View_Data).payload),
	)
}

@(test)
test_event_id_map :: proc(t: ^testing.T) {
	m: yg.Event_Id_Map
	defer yg.event_id_map_destroy(&m)
	_, ok := yg.event_id_map_lookup(m, 1)
	testing.expect(t, !ok)
	yg.event_id_map_set(&m, 1, 2)
	yg.event_id_map_set(&m, 2, 0)
	to: yg.Event_Id
	to, ok = yg.event_id_map_lookup(m, 2)
	testing.expect(t, ok && to == 0)
	yg.event_id_map_set(&m, 1, 3)
	testing.expect_value(t, len(m.pairs), 2)

	other: yg.Event_Id_Map
	defer yg.event_id_map_destroy(&other)
	yg.event_id_map_set(&other, 4, 5)
	yg.event_id_map_append(&m, other)
	to, ok = yg.event_id_map_lookup(m, 4)
	testing.expect(t, ok && to == 5 && len(m.pairs) == 3)
}
