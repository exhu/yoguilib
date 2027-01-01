package yoguilib

// Where a video frame lies in a widget: fit, orientation and transform.

import "render"

// How a video is fitted into the content rect.
Video_Fit :: enum u8 {
	// The whole frame, aspect kept, with letterbox bars.
	Contain,
	// The rect filled, aspect kept, overflow clipped.
	Cover,
	// The rect filled, aspect ignored.
	Stretch,
	// A fixed scale and pan point.
	Zoom,
}

Video_Placement :: struct {
	fit:    Video_Fit,
	// Logic units per display pixel of the video, of `.Zoom`; 0 is 1.
	zoom:   f32,
	// Point of the video, normalized to 0..1, shown at the middle of the area
	// with `.Zoom`; nil is the middle. Clamped so that no gap opens on an
	// axis where the video overflows the area.
	center: Maybe(render.Point),
}

// How the stored frames of a stream are shown: turned upright and with their
// pixel shape applied.
Video_Orientation :: struct {
	// Clockwise quarter turns applied to a stored frame.
	quarter_turns: int,
	// Width over height of one stored pixel; 0 is 1.
	pixel_aspect:  f32,
}

// How one view shows the upright frame of its stream: a part of it, turned,
// then mirrored, then drawn at `display_size`.
Video_Transform :: struct {
	// Shown part of the upright frame, normalized to 0..1; empty is all.
	crop:            render.Rect,
	// Clockwise quarter turns applied to the cropped frame.
	quarter_turns:   int,
	// Mirror the turned picture left to right, and top to bottom.
	flip_horizontal: bool,
	flip_vertical:   bool,
	// Shown size in square pixels; zero derives it from the cropped frame.
	display_size:    render.Point,
}

// Where a video of display size `size` (square pixels) lands in `area`. A size
// which is not positive gives `area`.
video_rect_from_area :: proc(
	area: render.Rect,
	size: render.Point,
	p: Video_Placement,
) -> render.Rect {
	if size.x <= 0 || size.y <= 0 || p.fit == .Stretch {
		return area
	}
	if p.fit == .Zoom {
		zoom := p.zoom if p.zoom != 0 else 1
		center := p.center.? or_else render.Point{0.5, 0.5}
		w, h := size.x * zoom, size.y * zoom
		return {
			area.x + pan_offset(area.width, w, center.x),
			area.y + pan_offset(area.height, h, center.y),
			w,
			h,
		}
	}
	sx, sy := area.width / size.x, area.height / size.y
	by_width := sx <= sy if p.fit == .Contain else sx >= sy
	scale := sx if by_width else sy
	w, h := size.x * scale, size.y * scale
	return {
		area.x + (area.width - w) * 0.5,
		area.y + (area.height - h) * 0.5,
		w,
		h,
	}
}

// Shown size, in square pixels, of a stored `w` x `h` frame.
video_orientation_display_size :: proc(
	o: Video_Orientation,
	w, h: int,
) -> render.Point {
	aspect := o.pixel_aspect if o.pixel_aspect != 0 else 1
	if o.quarter_turns & 1 != 0 {
		return {f32(h), f32(w) * aspect}
	}
	return {f32(w) * aspect, f32(h)}
}

// Turns from a stored frame to the shown picture, in 0..3.
video_transform_quarter_turns :: proc(
	t: Video_Transform,
	o: Video_Orientation,
) -> int {
	return (o.quarter_turns + t.quarter_turns) %% 4
}

// Shown part of a stored `w` x `h` frame in its pixels. A negative width or
// height mirrors that axis of the stored frame.
video_transform_source_rect :: proc(
	t: Video_Transform,
	o: Video_Orientation,
	w, h: int,
) -> render.Rect {
	// the crop in the coordinates of the stored frame
	c := transform_crop(t)
	right := 1 - c.x - c.width
	bottom := 1 - c.y - c.height
	r := c
	switch o.quarter_turns %% 4 {
	case 1:
		r = {c.y, right, c.height, c.width}
	case 2:
		r = {right, bottom, c.width, c.height}
	case 3:
		r = {bottom, c.x, c.height, c.width}
	}
	// an odd total turn swaps the axes a flip of the picture mirrors
	odd := video_transform_quarter_turns(t, o) & 1 != 0
	if t.flip_vertical if odd else t.flip_horizontal {
		r.x += r.width
		r.width = -r.width
	}
	if t.flip_horizontal if odd else t.flip_vertical {
		r.y += r.height
		r.height = -r.height
	}
	fw, fh := f32(w), f32(h)
	return {r.x * fw, r.y * fh, r.width * fw, r.height * fh}
}

// Shown size of a stored `w` x `h` frame, in square pixels.
video_transform_display_size :: proc(
	t: Video_Transform,
	o: Video_Orientation,
	w, h: int,
) -> render.Point {
	if t.display_size.x > 0 && t.display_size.y > 0 {
		return t.display_size
	}
	c := transform_crop(t)
	size := video_orientation_display_size(o, w, h)
	size *= {c.width, c.height}
	return size.yx if t.quarter_turns & 1 != 0 else size
}

@(private = "file")
transform_crop :: proc(t: Video_Transform) -> render.Rect {
	if t.crop.width == 0 || t.crop.height == 0 {
		return {0, 0, 1, 1}
	}
	return t.crop
}

@(private = "file")
pan_offset :: proc(area, video, center: f32) -> f32 {
	if video <= area {
		return (area - video) * 0.5
	}
	return clamp(area * 0.5 - center * video, area - video, 0)
}
