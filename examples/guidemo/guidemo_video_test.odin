package main

// The input modes page and the video page with its transport and producer.

import "core:strings"
import "core:testing"
import "core:time"
import sdl "vendor:sdl3"

import yg "../../yoguilib"
import "../../yoguilib/commands"
import "../../yoguilib/controls"
import "../../yoguilib/video"

@(test)
test_input_modes :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "input_modes")
	defer teardown(&f)
	p := state(&f, Input_Modes_Page, "input_modes")
	e := &p.events
	c := &p.commands
	m := yg.handle_get(p.model)
	command :: proc(
		f: ^Fixture,
		id: yg.Event_Id,
		source := commands.Source.Key,
		phase := commands.Phase.Press,
	) {
		send_value(
			f,
			yg.View_Event(commands.Command_Payload){id = id},
			commands.Command_Payload{phase = phase, source = source},
		)
	}
	tick :: proc(p: ^Input_Modes_Page, f: ^Fixture) {
		p.procs.on_timer(p, p.anim_timer, 0.05)
		step(f)
	}

	send(&f, e.enter_capture)
	testing.expect(t, yg.ui_captured_widget(&f.ui) == p.arena)
	testing.expect(t, m.captured)
	aim := m.aim
	send_value(
		&f,
		yg.View_Event(yg.Mouse_Event_Value){id = e.viewport_move},
		yg.Mouse_Event_Value{rel = {25, -15}},
	)
	testing.expect_value(t, m.aim.x, aim.x + 25)
	testing.expect_value(t, m.aim.y, aim.y - 15)

	x := m.player.x
	command(&f, c.move_right.id)
	testing.expect(t, m.moving[3])
	testing.expect(t, p.anim_timer != yg.INVALID_TIMER_ID)
	tick(p, &f)
	testing.expect(t, m.player.x > x)
	command(&f, c.move_right.id, phase = .Release)
	testing.expect_value(t, p.anim_timer, yg.INVALID_TIMER_ID)

	command(&f, c.spell1.id, .Gamepad)
	testing.expect(t, m.cooldowns[0] > 0)
	testing.expect_value(t, m.last_command, "spell1")
	testing.expect_value(t, m.last_source, "gamepad")
	command(&f, c.primary_fire.id, .Mouse)
	testing.expect(t, m.primary_flash > 0)
	testing.expect_value(t, m.last_source, "mouse")

	yg.ui_send_event(
		&f.ui,
		{data = yg.Gamepad_Axis_Data{axis = .LEFTX, normalized = 0.5}},
	)
	step(&f)
	testing.expect_value(t, m.pad_left.x, 0.5)

	// the overlays push blocking contexts and free the cursor
	command(&f, c.toggle_inventory.id)
	testing.expect_value(t, m.overlay, Arena_Overlay.Inventory)
	testing.expect(t, yg.ui_captured_widget(&f.ui) == nil)
	testing.expect(
		t,
		strings.contains(context_chain(&f.ui), "inventory!"),
	)
	send(&f, e.use_item)
	testing.expect_value(t, m.potions, 4)
	send(&f, e.close_inventory)
	testing.expect_value(t, m.overlay, Arena_Overlay.None)
	send(&f, e.open_spells)
	send(&f, e.prev_spell_page)
	testing.expect_value(t, m.spell_page, SPELL_PAGE_COUNT - 1)
	send(&f, e.next_spell_page)
	testing.expect_value(t, m.spell_page, 0)
	send(&f, e.close_spells)
	testing.expect(
		t,
		!strings.contains(context_chain(&f.ui), "spells"),
	)

	// rebind a key, export the overrides and import them again
	r := commands.registry_of(&f.ui)
	original := strings.clone(
		commands.shortcut_text(r, c.spell1.id, context.temp_allocator),
	)
	defer delete(original)
	send(&f, e.rebind0)
	testing.expect_value(t, m.rebind_target, 0)
	press(&f, sdl.K_Q, .Q)
	testing.expect_value(t, m.rebind_target, -1)
	testing.expect_value(
		t,
		m.rebind_status,
		"Rebound 'Spell 1 (Fireball)' to Q.",
	)
	testing.expect_value(t, p.shortcuts[0].text.caption != original, true)
	send(&f, e.rebind0)
	press(&f, sdl.K_ESCAPE, .ESCAPE)
	testing.expect_value(t, m.rebind_status, "Rebind cancelled.")

	send(&f, e.import_json)
	testing.expect(t, strings.has_prefix(m.json_status, "Nothing exported"))
	send(&f, e.export_json)
	testing.expect(t, strings.contains(m.exported_json, "guidemo.arena"))
	rebound := strings.clone(p.shortcuts[0].text.caption)
	defer delete(rebound)
	send(&f, e.reset_defaults)
	testing.expect(t, p.shortcuts[0].text.caption != rebound)
	send(&f, e.import_json)
	testing.expect(t, strings.contains(m.json_status, " 0 skipped."))
	testing.expect_value(t, p.shortcuts[0].text.caption, rebound)

	// leaving the page releases everything
	send(&f, e.enter_capture)
	send(&f, e.rebind1)
	demo_select_page(&f.demo, 0)
	step(&f)
	testing.expect(t, yg.ui_captured_widget(&f.ui) == nil)
	testing.expect(t, !p.capture.listening)
	testing.expect_value(t, m.rebind_target, -1)
	chain := context_chain(&f.ui)
	testing.expect(t, !strings.contains(chain, "rebind"), chain)
}

@(test)
test_video_helpers :: proc(t: ^testing.T) {
	testing.expect_value(t, video_fit_next(.Contain), yg.Video_Fit.Cover)
	testing.expect_value(t, video_fit_next(.Cover), yg.Video_Fit.Stretch)
	testing.expect_value(t, video_fit_next(.Stretch), yg.Video_Fit.Contain)
	testing.expect_value(
		t,
		format_timecode(1_040_000, 60_000_000, 25),
		"00:00:01:01 / 00:01:00:00  frame 26",
	)
	testing.expect_value(
		t,
		format_timecode(3_723_960_000, 7_200_000_000, 25),
		"01:02:03:24 / 02:00:00:00  frame 93099",
	)
	// 30 fps pts are truncated; they still map to their frame
	testing.expect_value(
		t,
		format_timecode(33_333, 1_000_000, 30),
		"00:00:00:01 / 00:00:01:00  frame 1",
	)
}

@(test)
test_video_transport :: proc(t: ^testing.T) {
	queue: video.Frame_Queue
	video.frame_queue_init(&queue, 4)
	defer video.frame_queue_destroy(&queue)
	fake: i64
	clock: video.System_Clock
	video.system_clock_set_source(
		&clock,
		{proc(data: rawptr) -> i64 {return (^i64)(data)^}, &fake},
	)
	tr: Video_Transport
	video_transport_init(&tr, &queue, &clock, 60_000_000, 40_000)
	testing.expect_value(t, video_transport_last_pts(tr), 59_960_000)
	testing.expect(t, !tr.playing)
	video_transport_toggle_play(&tr)
	testing.expect(t, clock.running && tr.playing)
	video_transport_toggle_play(&tr)
	testing.expect(t, !clock.running && !tr.playing)

	g := video.frame_queue_generation(&queue)
	video_transport_seek_by(&tr, 5_000_000)
	testing.expect_value(t, tr.position_us, 5_000_000)
	testing.expect_value(t, video.system_clock_now(clock), 5_000_000)
	testing.expect_value(t, tr.pending_generation, g + 1)
	video_transport_seek_by(&tr, -10_000_000)
	testing.expect_value(t, tr.position_us, 0)
	video_transport_seek_to(&tr, 70_000_000)
	testing.expect_value(t, tr.position_us, 59_960_000)

	video_transport_seek_to(&tr, 0)
	video_transport_play(&tr)
	video_transport_step(&tr, 1)
	testing.expect(t, !tr.playing)
	testing.expect_value(t, tr.position_us, 40_000)

	// a drag pauses and resumes a playing clock only
	video_transport_play(&tr)
	video_transport_begin_drag(&tr)
	testing.expect(t, !clock.running && tr.dragging)
	video_transport_end_drag(&tr)
	testing.expect(t, clock.running && tr.playing && !tr.dragging)
	video_transport_pause(&tr)
	video_transport_begin_drag(&tr)
	video_transport_end_drag(&tr)
	testing.expect(t, !clock.running && !tr.playing)

	// stale reports are ignored; the end pauses at the last frame
	video_transport_seek_to(&tr, 59_920_000)
	video_transport_play(&tr)
	g = tr.pending_generation
	testing.expect(t, !video_transport_on_presented(&tr, 1, g - 1))
	testing.expect(t, !video_transport_on_end(&tr, g - 1))
	testing.expect(t, video_transport_on_end(&tr, g))
	testing.expect(t, tr.playing && tr.end_of_stream)
	testing.expect(t, video_transport_on_presented(&tr, 59_960_000, g))
	testing.expect(t, !tr.playing && !clock.running)
	video_transport_step(&tr, -1)
	testing.expect(t, !tr.end_of_stream)
	video_transport_step(&tr, 1)
	video_transport_toggle_play(&tr)
	testing.expect(t, tr.playing && tr.position_us == 0)

	video_transport_close(&tr)
	video_transport_close(&tr)
	testing.expect(t, video.frame_queue_is_closed(&queue))
}

@(private = "file")
wait_for :: proc(done: proc(data: rawptr) -> bool, data: rawptr) -> bool {
	start := time.tick_now()
	for !done(data) && time.tick_since(start) < 5 * time.Second {
		time.sleep(time.Millisecond)
	}
	return done(data)
}

@(test)
test_video_source :: proc(t: ^testing.T) {
	s: Synthetic_Source
	synthetic_source_init(&s, {320, 180, 25, 2_000_000})
	defer synthetic_source_destroy(&s)
	index, ok := synthetic_acquire(&s, time.Millisecond)
	testing.expect(t, ok)
	testing.expect_value(t, synthetic_free_count(&s), VIDEO_POOL_SIZE - 1)
	f := synthetic_fill_frame(&s, index, 25)
	testing.expect_value(t, f.pts_us, 1_000_000)
	testing.expect_value(t, f.planes[0].pitch, 320)
	testing.expect_value(t, f.planes[1].pitch, 160)
	y := f.planes[0].data
	box_y := (25 % 50) * (180 - 32 - 30) / 49 &~ 1
	testing.expect_value(t, y[box_y * 320 + 144], 235)
	testing.expect(t, y[box_y * 320 + 143] != 235)
	testing.expect_value(t, y[0], 180)
	testing.expect_value(t, f.planes[1].data[0], 128)
	// 25 = 0b11001: bits 11, 12 and 15 of the strip
	strip := (180 - 16) * 320
	testing.expect_value(t, y[strip + 11 * 20 + 1], 235)
	testing.expect_value(t, y[strip + 13 * 20 + 1], 16)
	testing.expect_value(t, y[strip + 15 * 20 + 1], 235)
	video.frame_release(&f)
	testing.expect_value(t, synthetic_free_count(&s), VIDEO_POOL_SIZE)
	// a reused buffer gets its bars back
	g := synthetic_fill_frame(&s, index, 0)
	testing.expect(t, g.planes[0].data[box_y * 320 + 144] != 235)
	video.frame_release(&g)
}

@(test)
test_video_producer :: proc(t: ^testing.T) {
	s: Synthetic_Source
	synthetic_source_init(&s, {64, 36, 25, 1_000_000})
	defer synthetic_source_destroy(&s)
	queue: video.Frame_Queue
	video.frame_queue_init(&queue, 4)
	defer video.frame_queue_destroy(&queue)
	producer: video.Producer
	video.producer_init(&producer, &queue, synthetic_source_frame_source(&s))
	clock: video.System_Clock
	tr: Video_Transport
	video_transport_init(&tr, &queue, &clock, 1_000_000, 40_000)
	tr.producer = &producer
	video.producer_start(&producer, 0)
	full :: proc(data: rawptr) -> bool {
		return video.frame_queue_len((^video.Frame_Queue)(data)) == 4
	}
	some :: proc(data: rawptr) -> bool {
		return video.frame_queue_len((^video.Frame_Queue)(data)) > 0
	}
	testing.expect(t, wait_for(full, &queue))
	video_transport_seek_to(&tr, 500_000)
	testing.expect(t, wait_for(some, &queue))
	head, ok := video.frame_queue_pop_first(&queue)
	testing.expect(t, ok)
	testing.expect_value(t, head.generation, tr.pending_generation)
	// frame 13 of 25 fps
	testing.expect_value(t, head.pts_us, 520_000)
	video.frame_release(&head)
	video_transport_close(&tr)
	testing.expect(t, !video.producer_is_running(&producer))
	testing.expect_value(t, synthetic_free_count(&s), VIDEO_POOL_SIZE)
}

@(test)
test_video_page :: proc(t: ^testing.T) {
	f: Fixture
	setup(&f, "video")
	defer teardown(&f)
	p := state(&f, Video_Page, "video")
	e := &p.events
	fake: i64
	video.system_clock_set_source(
		&p.clock,
		{proc(data: rawptr) -> i64 {return (^i64)(data)^}, &fake},
	)
	m := yg.handle_get(p.model)
	bar := yg.handle_get(p.progress)
	testing.expect_value(t, bar.max, 59_960)
	testing.expect(t, video.producer_is_running(&p.producer))
	testing.expect(t, p.video.video.stream == p.mirror.video.stream)

	send(&f, e.play)
	testing.expect(t, p.clock.running && m.state.playing)
	testing.expect_value(t, p.play_button.text.caption, "Pause")
	send(&f, e.play)
	testing.expect(t, !m.state.playing)
	send(&f, e.fwd5)
	testing.expect_value(t, m.state.position_us, 5_000_000)
	testing.expect_value(t, bar.value, 5_000)
	send(&f, e.back5)
	testing.expect_value(t, bar.value, 0)
	send(&f, e.frame_fwd)
	testing.expect_value(t, bar.value, 40)
	send(&f, e.frame_back)
	testing.expect_value(t, m.state.position_us, 0)
	send_value(&f, e.seek, controls.Scroll_Pos{12_000})
	testing.expect_value(t, m.state.position_us, 12_000_000)
	testing.expect(t, status_has(&f, "Paused | 00:00:12:00"))

	// the bar waits while its thumb is dragged
	send(&f, e.play)
	send_value(&f, e.drag, controls.Drag_State{true})
	testing.expect(t, m.state.dragging && !m.state.playing)
	generation := m.state.pending_generation
	send_value(
		&f,
		e.presented,
		yg.Video_Presented{15_000_000, generation},
	)
	testing.expect_value(t, bar.value, 12_000)
	send_value(&f, e.drag, controls.Drag_State{false})
	testing.expect(t, m.state.playing)
	testing.expect_value(t, bar.value, 15_000)

	send_value(&f, e.seek, controls.Scroll_Pos{59_920})
	generation = m.state.pending_generation
	send_value(&f, e.eos, video.Eos{generation})
	send_value(
		&f,
		e.presented,
		yg.Video_Presented{59_960_000, generation},
	)
	testing.expect(t, !m.state.playing && m.state.end_of_stream)
	testing.expect_value(t, bar.value, 59_960)

	press(&f, sdl.K_C, .C)
	testing.expect_value(t, m.mirror_fit, yg.Video_Fit.Stretch)
	testing.expect_value(t, p.mirror.video.fit, yg.Video_Fit.Stretch)

	// stop: play, then leave the page
	send(&f, e.play)
	testing.expect(t, m.state.playing)
	demo_select_page(&f.demo, 0)
	step(&f)
	testing.expect(t, !m.state.playing && !p.clock.running)
	press(&f, sdl.K_C, .C)
	testing.expect_value(t, m.mirror_fit, yg.Video_Fit.Stretch)
}
