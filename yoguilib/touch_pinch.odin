package yoguilib

// Two finger pinch recognizer for touch screens. Touchpad pinches come from
// SDL itself.

import "core:math/linalg"

Finger_Kind :: enum u8 {
	Down,
	Motion,
	Up,
}

// A touch screen finger, in window coordinates.
Finger_Input :: struct {
	kind:      Finger_Kind,
	window_id: u32,
	touch_id:  u64,
	finger_id: u64,
	x, y:      f32,
}

@(private = "file")
Finger :: struct {
	used:      bool,
	touch_id:  u64,
	finger_id: u64,
	position:  [2]f32,
}

// Fingers closer than this (window units) do not change the scale.
@(private = "file")
MIN_DISTANCE :: 8

// Tracks up to two fingers of one touch device. A pinch starts when the
// second finger lands (reported with scale 1, so that one finger drags can be
// cancelled) and ends when either one is lifted. Further fingers and other
// devices are ignored meanwhile.
Touch_Pinch :: struct {
	fingers: [2]Finger,
}

// The pinch step caused by `input`, if any.
touch_pinch_feed :: proc(
	p: ^Touch_Pinch,
	input: Finger_Input,
) -> (
	pinch: Pinch_Data,
	ok: bool,
) {
	index := -1
	for f, i in p.fingers {
		if f.used &&
		   f.touch_id == input.touch_id &&
		   f.finger_id == input.finger_id {
			index = i
			break
		}
	}

	finger := Finger {
		true,
		input.touch_id,
		input.finger_id,
		{input.x, input.y},
	}
	if input.kind == .Down {
		// A lost up event leaves a stale finger of another device behind.
		for f in p.fingers {
			if f.used && f.touch_id != input.touch_id {
				p.fingers = {}
				index = -1
				break
			}
		}
		if index < 0 {
			index = 0 if !p.fingers[0].used else 1
			if p.fingers[index].used {
				return
			}
		}
		p.fingers[index] = finger
		if !(p.fingers[0].used && p.fingers[1].used) {
			return
		}
		return touch_pinch_data(p, input.window_id, 1, {}), true
	}

	if index < 0 {
		return
	}
	if input.kind == .Up {
		p.fingers[index].used = false
		return
	}
	old_distance := touch_pinch_distance(p)
	old_center := touch_pinch_center(p)
	p.fingers[index].position = finger.position
	if !(p.fingers[0].used && p.fingers[1].used) {
		return
	}
	distance := touch_pinch_distance(p)
	scale: f32 = 1
	if old_distance >= MIN_DISTANCE && distance >= MIN_DISTANCE {
		scale = distance / old_distance
	}
	motion := touch_pinch_center(p) - old_center
	return touch_pinch_data(p, input.window_id, scale, motion), true
}

@(private = "file")
touch_pinch_center :: proc(p: ^Touch_Pinch) -> [2]f32 {
	return (p.fingers[0].position + p.fingers[1].position) * 0.5
}

@(private = "file")
touch_pinch_distance :: proc(p: ^Touch_Pinch) -> f32 {
	return linalg.length(p.fingers[1].position - p.fingers[0].position)
}

@(private = "file")
touch_pinch_data :: proc(
	p: ^Touch_Pinch,
	window_id: u32,
	scale: f32,
	motion: [2]f32,
) -> Pinch_Data {
	center := touch_pinch_center(p)
	return {
		window_id = window_id,
		scale = scale,
		x = center.x,
		y = center.y,
		has_position = true,
		dx = motion.x,
		dy = motion.y,
	}
}
