package tests

import "core:testing"

import "../yoguilib/video"

@(private = "file")
fake_source :: proc(us: ^i64) -> video.Time_Source {
	return {now_us = proc(data: rawptr) -> i64 {
			return (^i64)(data)^
		}, data = us}
}

@(test)
test_system_clock :: proc(t: ^testing.T) {
	now: i64 = 1_000
	c: video.System_Clock
	video.system_clock_set_source(&c, fake_source(&now))
	// starts paused at 0
	testing.expect(t, !c.running)
	testing.expect_value(t, video.system_clock_now(c), 0)
	now += 500
	testing.expect_value(t, video.system_clock_now(c), 0)
	video.system_clock_resume(&c)
	now += 300
	testing.expect_value(t, video.system_clock_now(c), 300)
	video.system_clock_pause(&c)
	now += 1_000
	testing.expect_value(t, video.system_clock_now(c), 300)
	// a seek keeps it paused
	video.system_clock_seek(&c, 5_000)
	testing.expect(t, !c.running)
	now += 100
	testing.expect_value(t, video.system_clock_now(c), 5_000)
	video.system_clock_resume(&c)
	now += 200
	testing.expect_value(t, video.system_clock_now(c), 5_200)
	video.system_clock_seek(&c, 100)
	testing.expect(t, c.running)
	testing.expect_value(t, video.system_clock_now(c), 100)
	now += 50
	testing.expect_value(t, video.system_clock_now(c), 150)
	// a rate change does not jump
	video.system_clock_set_rate(&c, 2)
	testing.expect_value(t, video.system_clock_rate(c), 2)
	testing.expect_value(t, video.system_clock_now(c), 150)
	now += 100
	testing.expect_value(t, video.system_clock_now(c), 350)

	media := video.system_clock_media(&c)
	state := media.sample(media.data)
	testing.expect_value(t, state, video.Clock_State{350, false, 2})
}

@(test)
test_system_clock_default_source :: proc(t: ^testing.T) {
	c: video.System_Clock
	media := video.system_clock_media(&c)
	state := media.sample(media.data)
	testing.expect_value(t, state, video.Clock_State{0, true, 1})
	video.system_clock_resume(&c)
	first := video.system_clock_now(c)
	testing.expect(t, first >= 0 && video.system_clock_now(c) >= first)
}

@(test)
test_frame_pts_conversion :: proc(t: ^testing.T) {
	testing.expect_value(t, video.pts_from_frame(0, 25), 0)
	testing.expect_value(t, video.pts_from_frame(13, 25), 520_000)
	testing.expect_value(t, video.pts_from_frame(1, 30), 33_333)
	testing.expect_value(t, video.frame_from_pts(0, 25), 0)
	testing.expect_value(t, video.frame_from_pts(500_000, 25), 13)
	testing.expect_value(t, video.frame_from_pts(519_999, 25), 13)
	testing.expect_value(t, video.frame_from_pts(33_333, 30), 1)
	for i in i64(0) ..< 100 {
		pts := video.pts_from_frame(i, 30)
		testing.expect_value(t, video.frame_from_pts(pts, 30), i)
	}
}
