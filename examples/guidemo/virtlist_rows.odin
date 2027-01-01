package main

// The rows and cards of the virtual list page. One template per list holds a
// subtree per item kind; binding shows one of them.

import yg "../../yoguilib"
import "../../yoguilib/render"

// Children of a vertical row, by `Vertical_Kind`.
@(private = "file")
Row_Part :: Vertical_Kind

// A widget of a fixed size.
@(private = "file")
fixed :: proc(
	parent: ^yg.Widget,
	name: string,
	width, height: f32,
	desc := yg.Widget_Desc{},
) -> ^yg.Widget {
	d := desc
	d.name = name
	d.rect = {0, 0, width, height}
	size := d.size.? or_else yg.Size{}
	size.width, size.height = {width, .Fixed}, {height, .Fixed}
	d.size = size
	return yg.widget_make(parent.ui, parent, d)
}

@(private = "file")
fixed_text :: proc(
	parent: ^yg.Widget,
	name: string,
	width, height: f32,
	caption: string,
	color: yg.Theme_Color,
	size: f32,
	multiline := false,
) -> ^yg.Widget {
	return fixed(
		parent,
		name,
		width,
		height,
		{text = txt(caption, color, size, multiline)},
	)
}

@(private = "file")
resize_widget :: proc(w: ^yg.Widget, width, height: f32) {
	w.rect.width, w.rect.height = width, height
	if w.size != nil {
		w.size.width = {width, .Fixed}
		w.size.height = {height, .Fixed}
	}
	yg.widget_update(w, .Layout)
}

// A card of a row: fill, border, padding and a flex layout.
@(private = "file")
Card :: struct {
	bg, border: yg.Theme_Color,
	radius:     f32,
	padding:    yg.Insets,
	flex:       yg.Flex_Container,
}

@(private = "file")
card :: proc(
	parent: ^yg.Widget,
	name: string,
	width, height: f32,
	c: Card,
) -> ^yg.Widget {
	return fixed(
		parent,
		name,
		width,
		height,
		{
			size = yg.Size{padding = c.padding},
			flex = c.flex,
			background = round_bg(c.bg, c.radius),
			border = edge(c.border),
		},
	)
}

vertical_provider :: proc(p: ^Virtlist_Page) -> yg.Virt_List_Provider {
	return {
		count = proc(data: rawptr) -> int {
			return len((^Virtlist_Page)(data).v_items)
		},
		create_row = vertical_create_row,
		bind_row = vertical_bind_row,
		unbind_row = proc(data: rawptr, row: ^yg.Widget) {
			p := (^Virtlist_Page)(data)
			if video_remove(p, row) {
				p.stops += 1
			}
		},
		data = p,
	}
}

@(private = "file")
video_find :: proc(p: ^Virtlist_Page, row: ^yg.Widget) -> int {
	for video, i in p.videos {
		if video.row == row.handle {
			return i
		}
	}
	return -1
}

@(private = "file")
video_remove :: proc(p: ^Virtlist_Page, row: ^yg.Widget) -> bool {
	i := video_find(p, row)
	if i < 0 {
		return false
	}
	unordered_remove(&p.videos, i)
	return true
}

@(private = "file")
vertical_create_row :: proc(data: rawptr, list: ^yg.Widget) -> ^yg.Widget {
	row := fixed(
		list,
		"vMediaRowTemplate",
		530,
		56,
		{flex = yg.Flex_Container{direction = .Column}},
	)
	row.clip_children = true
	// in the order of `Vertical_Kind`
	build_header_part(row)
	build_video_part(row)
	build_image_part(row)
	build_file_part(row)
	return row
}

@(private = "file")
build_header_part :: proc(row: ^yg.Widget) {
	w := card(
		row,
		"vHeaderSubtree",
		530,
		34,
		{
			tint_bg({0.16, 0.21, 0.30, 1}),
			tint_line({0.32, 0.44, 0.64, 1}),
			4,
			yg.insets_vh(6, 12),
			{gap = 8, justify = .Space_Between, align = .Center},
		},
	)
	fixed_text(w, "vHeaderTitle", 360, 20, "Section", BODY_TEXT, 13)
	fixed_text(w, "vHeaderCount", 120, 18, "12 items", HINT_TEXT, 11)
}

// Subtree: [top row [badge, title], meta, track [fill]].
@(private = "file")
build_video_part :: proc(row: ^yg.Widget) {
	w := card(
		row,
		"vVideoSubtree",
		530,
		74,
		{
			tint_bg({0.12, 0.18, 0.22, 1}),
			tint_line({0.24, 0.56, 0.50, 1}),
			6,
			yg.insets_vh(8, 12),
			{direction = .Column, gap = 6},
		},
	)
	top := fixed(
		w,
		"vVideoTopRow",
		506,
		22,
		{flex = yg.Flex_Container{gap = 8, align = .Center}},
	)
	fixed(
		top,
		"vVideoPulseBadge",
		14,
		14,
		{background = round_bg(tint_line({0.25, 0.85, 0.45, 1}), 7)},
	)
	fixed_text(top, "vVideoTitle", 470, 20, "Video Clip", BODY_TEXT, 13)
	fixed_text(w, "vVideoMeta", 506, 18, "H.264 1920x1080", HINT_TEXT, 11)
	track := fixed(
		w,
		"vVideoProgressTrack",
		506,
		10,
		{background = round_bg(NOTE_BG, 4)},
	)
	yg.widget_make(
		track.ui,
		track,
		{
			name = "vVideoProgressFill",
			rect = {2, 2, 120, 6},
			background = round_bg(tint_line({0.28, 0.80, 0.60, 1}), 3),
		},
	)
}

// Subtree: [thumb, column [title, exif]].
@(private = "file")
build_image_part :: proc(row: ^yg.Widget) {
	w := card(
		row,
		"vImageSubtree",
		530,
		84,
		{
			tint_bg({0.17, 0.14, 0.22, 1}),
			tint_line({0.50, 0.36, 0.68, 1}),
			6,
			yg.insets_vh(8, 10),
			{gap = 10, align = .Center},
		},
	)
	fixed(
		w,
		"vImageThumb",
		88,
		64,
		{
			background = round_bg(tint_bg({0.32, 0.24, 0.46, 1}), 4),
			border = edge(tint_line({0.65, 0.50, 0.85, 1})),
			text = txt("IMG", BODY_TEXT, 12),
		},
	)
	col := fixed(
		w,
		"vImageTextCol",
		410,
		64,
		{flex = yg.Flex_Container{direction = .Column, gap = 6}},
	)
	fixed_text(col, "vImageTitle", 410, 22, "Image", BODY_TEXT, 13)
	fixed_text(col, "vImageExif", 410, 34, "EXIF", HINT_TEXT, 11, true)
}

@(private = "file")
build_file_part :: proc(row: ^yg.Widget) {
	w := card(
		row,
		"vFileSubtree",
		530,
		38,
		{
			NOTE_BG,
			FRAME_BORDER,
			4,
			yg.insets_vh(6, 10),
			{gap = 8, align = .Center},
		},
	)
	fixed(
		w,
		"vFileIcon",
		38,
		24,
		{
			background = round_bg(tint_bg({0.22, 0.26, 0.34, 1}), 3),
			text = txt("FILE", BODY_TEXT, 10),
		},
	)
	fixed_text(w, "vFileName", 360, 20, "project_cut.mp4", BODY_TEXT, 12)
	fixed_text(w, "vFileSize", 96, 20, "42.8 MB", HINT_TEXT, 11)
}

// The size of a row of `item`.
vertical_row_size :: proc(item: Vertical_Item) -> render.Point {
	e := item.expanded
	switch item.kind {
	case .Header:
		return {640, 76} if e else {530, 34}
	case .Video:
		return {700, 400} if e else {530, 74}
	case .Image:
		if e {
			return {700, 220}
		}
		if item.id % 24 == 10 {
			return {680, 380}
		}
		return {650 if item.id % 8 == 2 else 530, 84}
	case .File:
		return {640, 110} if e else {530, 38}
	}
	return {}
}

@(private = "file")
vertical_bind_row :: proc(data: rawptr, row: ^yg.Widget, index: int) {
	p := (^Virtlist_Page)(data)
	item := p.v_items[index]
	size := vertical_row_size(item)
	resize_widget(row, size.x, size.y)
	for part, i in row.children {
		yg.widget_update_visibility(part, Row_Part(i) == item.kind)
	}
	part := row.children[int(item.kind)]
	resize_widget(part, size.x, size.y)
	if item.kind != .Video {
		video_remove(p, row)
	}
	switch item.kind {
	case .Header:
		set_caption(
			part.children[0],
			"Section #%d (Reel %d) [Row %d]%s",
			item.id / 12 + 1,
			item.id,
			index,
			" [EXPANDED]" if item.expanded else "",
		)
		set_caption(part.children[1], "%dx%d", int(size.x), int(size.y))
	case .Video:
		bind_video(p, row, item, index, size)
	case .Image:
		resize_widget(part.children[1], size.x - 120, size.y - 16)
		title, exif :=
			part.children[1].children[0], part.children[1].children[1]
		resize_widget(exif, size.x - 120, size.y - 44)
		set_caption(
			title,
			"Still Frame #%d (idx %d) [%dx%d]",
			item.id,
			index,
			int(size.x),
			int(size.y),
		)
		if size.x > 600 {
			set_caption(
				exif,
				"EXIF: 50mm f/1.8 ISO 200 | Wide metadata span exceeding " +
				"viewport (%dpx)",
				int(size.x),
			)
		} else {
			yg.widget_update_caption(
				exif,
				"EXIF: 35mm f/2.8 ISO 100 | 1/500s sRGB",
			)
		}
	case .File:
		set_caption(
			part.children[1],
			"media_take_%04d.mkv (idx %d)",
			item.id,
			index,
		)
		set_caption(
			part.children[2],
			"%.1f MB",
			12.4 + f64(item.id % 90) * 1.3,
		)
	}
}

@(private = "file")
bind_video :: proc(
	p: ^Virtlist_Page,
	row: ^yg.Widget,
	item: Vertical_Item,
	index: int,
	size: render.Point,
) {
	part := row.children[int(Vertical_Kind.Video)]
	top, meta, track :=
		part.children[0], part.children[1], part.children[2]
	track_w := size.x - 24
	resize_widget(track, track_w, 10)
	resize_widget(top, track_w, 22)
	resize_widget(meta, track_w, 40 if item.expanded else 18)
	set_caption(
		top.children[1],
		"LIVE Video Clip #%d (idx %d)%s",
		item.id,
		index,
		" [OVERSIZED 700x400]" if item.expanded else "",
	)
	if item.expanded {
		set_caption(
			meta,
			"H.264 3840x2160 60fps | GOP: 2.0s | Smart-cut preview %dx%d",
			int(size.x),
			int(size.y),
		)
	} else {
		set_caption(
			meta,
			"H.264 1920x1080 | Duration 00:%02d.%d",
			item.id % 59 + 1,
			item.id % 9,
		)
	}
	phase := f32(item.id % 10) * 0.1
	if i := video_find(p, row); i >= 0 {
		p.videos[i].track_width = track_w
	} else {
		append(&p.videos, Video_Anim{row.handle, phase, track_w})
	}
	track.children[0].rect.width = 4 + (track_w - 4) * phase
}

// Shows the phase of `video` in its row.
vertical_row_animate :: proc(row: ^yg.Widget, video: Video_Anim) {
	part := row.children[int(Vertical_Kind.Video)]
	badge := part.children[0].children[0]
	pulse := 1 - abs(video.phase * 2 - 1)
	badge.background.color = tint_line(
		{0.20 + 0.70 * pulse, 0.65 + 0.30 * pulse, 0.35, 1},
	)
	yg.widget_update(badge, .Visuals)
	fill := part.children[2].children[0]
	fill.rect.width = 4
	if video.track_width > 12 {
		fill.rect.width = 4 + (video.track_width - 4) * video.phase
	}
	yg.widget_update(fill, .Layout)
}

horizontal_provider :: proc(p: ^Virtlist_Page) -> yg.Virt_List_Provider {
	return {
		count = proc(data: rawptr) -> int {
			return len((^Virtlist_Page)(data).h_items)
		},
		create_row = horizontal_create_row,
		bind_row = horizontal_bind_row,
		data = p,
	}
}

@(private = "file")
horizontal_create_row :: proc(
	data: rawptr,
	list: ^yg.Widget,
) -> ^yg.Widget {
	w := fixed(
		list,
		"hStripCardTemplate",
		140,
		180,
		{flex = yg.Flex_Container{direction = .Column}},
	)
	w.clip_children = true
	// in the order of `Horizontal_Kind`
	build_keyframe_part(w)
	build_segment_part(w)
	build_marker_part(w)
	return w
}

@(private = "file")
build_keyframe_part :: proc(parent: ^yg.Widget) {
	w := card(
		parent,
		"hKeyframeSubtree",
		140,
		180,
		{
			tint_bg({0.14, 0.19, 0.27, 1}),
			tint_line({0.32, 0.52, 0.80, 1}),
			6,
			yg.insets_vh(8, 8),
			{direction = .Column, gap = 8},
		},
	)
	fixed_text(w, "hKeyframeTitle", 124, 22, "Keyframe", BODY_TEXT, 12)
	fixed(
		w,
		"hKeyframePreview",
		124,
		90,
		{
			background = round_bg(tint_bg({0.20, 0.30, 0.45, 1}), 4),
			text = txt("I-FRAME", HINT_TEXT, 12),
		},
	)
	fixed_text(
		w,
		"hKeyframeSub",
		124,
		32,
		"TC 00:00:00",
		HINT_TEXT,
		11,
		true,
	)
}

// Subtree: [title, video track, audio track, meta].
@(private = "file")
build_segment_part :: proc(parent: ^yg.Widget) {
	w := card(
		parent,
		"hSegmentSubtree",
		340,
		250,
		{
			tint_bg({0.14, 0.22, 0.18, 1}),
			tint_line({0.28, 0.68, 0.48, 1}),
			6,
			yg.insets_vh(10, 12),
			{direction = .Column, gap = 10},
		},
	)
	fixed_text(
		w,
		"hSegmentTitle",
		316,
		24,
		"Multi-GOP Segment",
		BODY_TEXT,
		13,
	)
	fixed(
		w,
		"hSegmentVideoTrack",
		316,
		76,
		{
			background = round_bg(tint_bg({0.20, 0.36, 0.30, 1}), 4),
			text = txt("Video Stream (Smart-Cut Copy)", BODY_TEXT, 12),
		},
	)
	fixed(
		w,
		"hSegmentAudioTrack",
		316,
		54,
		{
			background = round_bg(tint_bg({0.18, 0.28, 0.34, 1}), 4),
			text = txt("Audio PCM/AAC Waveform", HINT_TEXT, 11),
		},
	)
	fixed_text(
		w,
		"hSegmentMeta",
		316,
		40,
		"Oversized cross-axis card (250px > viewport height)",
		HINT_TEXT,
		11,
		true,
	)
}

@(private = "file")
build_marker_part :: proc(parent: ^yg.Widget) {
	w := card(
		parent,
		"hMarkerSubtree",
		76,
		140,
		{
			tint_bg({0.24, 0.18, 0.12, 1}),
			tint_line({0.78, 0.56, 0.24, 1}),
			6,
			yg.insets_vh(8, 6),
			{direction = .Column, gap = 8, align = .Center},
		},
	)
	fixed_text(
		w,
		"hMarkerTitle",
		62,
		116,
		"CH",
		tint_text({0.98, 0.88, 0.62, 1}),
		12,
		true,
	)
}

// The size of a card of `item`.
horizontal_card_size :: proc(item: Horizontal_Item) -> render.Point {
	r := item.resized
	switch item.kind {
	case .Keyframe:
		return {360, 260} if r else {140, 180}
	case .Segment:
		return {600, 285} if r else {340, 250}
	case .Marker:
		return {220, 245} if r else {76, 140}
	}
	return {}
}

@(private = "file")
horizontal_bind_row :: proc(data: rawptr, row: ^yg.Widget, index: int) {
	p := (^Virtlist_Page)(data)
	item := p.h_items[index]
	size := horizontal_card_size(item)
	resize_widget(row, size.x, size.y)
	for part, i in row.children {
		yg.widget_update_visibility(part, i == int(item.kind))
	}
	part := row.children[int(item.kind)]
	resize_widget(part, size.x, size.y)
	w, h := int(size.x), int(size.y)
	switch item.kind {
	case .Keyframe:
		set_caption(part.children[0], "KF #%d (i:%d)", item.id, index)
		set_caption(
			part.children[2],
			"PTS %02d:%02d\n%dx%d",
			item.id * 2 / 60,
			item.id * 2 % 60,
			w,
			h,
		)
	case .Segment:
		for child in part.children {
			resize_widget(child, size.x - 24, child.rect.height)
		}
		set_caption(
			part.children[0],
			"GOP Segment #%d (idx %d) [%dx%d]%s",
			item.id,
			index,
			w,
			h,
			" [WIDE]" if item.resized else "",
		)
		set_caption(
			part.children[3],
			"Oversized card (%dx%d): exceeds viewport height (210px) -> " +
			"activates vertical cross scrollbar.",
			w,
			h,
		)
	case .Marker:
		set_caption(
			part.children[0],
			"CH\n#%d\nidx\n%d\n%dx%d",
			item.id,
			index,
			w,
			h,
		)
	}
}
