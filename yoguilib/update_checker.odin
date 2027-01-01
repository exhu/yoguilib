package yoguilib

// Finds widget fields changed without the matching `widget_update`. Debug
// builds run it on every loop step; view tests can use it too.
//
// Not covered: `Widget.rect` (written by layout), widgets inside a hidden
// parent (showing it marks them), state which custom draw procs read, and
// state kept by widget systems and models.

import "core:hash"
import "core:strings"

import "render"

// Layout groups come first, up to `.Auto_Text`.
Update_Group :: enum u8 {
	Size,
	Anchor,
	Attach_Id,
	Attached_To,
	Flex,
	Border_Width,
	Clip_Children,
	Auto_Text,
	Background,
	Border,
	Text,
	Icon,
	Content_Offset,
	Clip_Contents,
	Input_Enabled,
	Custom_Draw,
	Video,
}

Update_Groups :: bit_set[Update_Group]

// A widget changed without the `widget_update` call which shows the change.
Missed_Update :: struct {
	widget: ^Widget,
	// `visible` for a changed `hidden` flag.
	groups: Update_Groups,
	visibility: bool,
	// Narrowest scope covering all of them.
	needed: Widget_Update_Scope,
}

@(private = "file")
Checker_Entry :: struct {
	generation: u32,
	hidden:     bool,
	hashes:     [Update_Group]u64,
}

Update_Checker :: struct {
	entries:    map[Widget_Handle]Checker_Entry,
	// Of the last snapshot; 0 marks entries to skip.
	generation: u32,
	visited:    int,
}

update_checker_init :: proc(
	c: ^Update_Checker,
	allocator := context.allocator,
	loc := #caller_location,
) {
	c^ = {}
	c.entries = make(map[Widget_Handle]Checker_Entry, 0, allocator, loc)
}

update_checker_destroy :: proc(c: ^Update_Checker) {
	delete(c.entries)
	c^ = {}
}

// Remembers the state of the tree; call it after a render.
update_checker_snapshot :: proc(c: ^Update_Checker, root: ^Widget) {
	c.generation += 1
	c.visited = 0
	snapshot_tree(c, root)
	if len(c.entries) == c.visited {
		return
	}
	stale := make([dynamic]Widget_Handle, context.temp_allocator)
	for handle, entry in c.entries {
		if entry.generation != c.generation {
			append(&stale, handle)
		}
	}
	for handle in stale {
		delete_key(&c.entries, handle)
	}
}

// Clears the dirty flags as a render does, and takes a snapshot.
update_checker_settle :: proc(c: ^Update_Checker, root: ^Widget) {
	widget_clear_layout_dirty(root)
	widget_clear_dirty(root)
	update_checker_snapshot(c, root)
}

// Drops the state of a released widget.
update_checker_remove :: proc(c: ^Update_Checker, handle: Widget_Handle) {
	delete_key(&c.entries, handle)
}

// The unmarked changes since the snapshot, each returned once.
update_checker_take_missed :: proc(
	c: ^Update_Checker,
	root: ^Widget,
	allocator := context.temp_allocator,
	loc := #caller_location,
) -> []Missed_Update {
	missed := make([dynamic]Missed_Update, allocator, loc)
	check_tree(c, root, &missed)
	return missed[:]
}

// A message for a log, in the temporary allocator.
missed_update_describe :: proc(m: Missed_Update) -> string {
	names := [Update_Group]string {
		.Size           = "size",
		.Anchor         = "anchor",
		.Attach_Id      = "attach_id",
		.Attached_To    = "attached_to",
		.Flex           = "flex",
		.Border_Width   = "border width",
		.Clip_Children  = "clip_children",
		.Auto_Text      = "auto sized text",
		.Background     = "background",
		.Border         = "border",
		.Text           = "text",
		.Icon           = "icon",
		.Content_Offset = "content offset",
		.Clip_Contents  = "unclipped_contents",
		.Input_Enabled  = "input_disabled",
		.Custom_Draw    = "custom_draw",
		.Video          = "video",
	}
	scopes := [Widget_Update_Scope]string {
		.Parent_View = "Parent_View",
		.Content     = "Content",
		.Visuals     = "Visuals",
		.Layout      = "Layout",
		.All         = "All",
	}
	b := strings.builder_make(context.temp_allocator)
	strings.write_string(&b, "widget '")
	strings.write_string(&b, m.widget.name)
	strings.write_string(&b, "': changed")
	if m.visibility {
		strings.write_string(&b, " visible")
	}
	separator := " "
	for group in m.groups {
		strings.write_string(&b, separator)
		strings.write_string(&b, names[group])
		separator = ", "
	}
	strings.write_string(&b, " without widget_update(.")
	strings.write_string(&b, scopes[m.needed])
	strings.write_string(&b, ")")
	return strings.to_string(b)
}

@(private = "file")
snapshot_tree :: proc(c: ^Update_Checker, w: ^Widget) {
	c.visited += 1
	entry := Checker_Entry {
		generation = c.generation,
		hidden     = w.hidden,
	}
	if !w.hidden {
		entry.hashes = widget_hashes(w)
	}
	c.entries[w.handle] = entry
	if !w.hidden {
		for child in w.children {
			snapshot_tree(c, child)
		}
	}
}

@(private = "file")
check_tree :: proc(
	c: ^Update_Checker,
	w: ^Widget,
	missed: ^[dynamic]Missed_Update,
) {
	if entry, ok := &c.entries[w.handle];
	   ok && entry.generation == c.generation {
		check_widget(w, entry, missed)
	}
	if !w.hidden {
		for child in w.children {
			check_tree(c, child, missed)
		}
	}
}

@(private = "file")
check_widget :: proc(
	w: ^Widget,
	entry: ^Checker_Entry,
	missed: ^[dynamic]Missed_Update,
) {
	// the layout runs only if the mark reached the ancestors
	layout_marked :=
		w.layout_dirty && (w.parent == nil || w.parent.layout_dirty)
	if w.hidden != entry.hidden {
		if !layout_marked {
			append(
				missed,
				Missed_Update{w, {}, true, .Layout},
			)
			entry.hidden = w.hidden
			// the rest was not compared: skip it until the next snapshot
			entry.generation = 0
		}
		return
	}
	if w.hidden {
		return
	}
	hashes := widget_hashes(w)
	found := Missed_Update{w, {}, false, .Visuals}
	for group in Update_Group {
		if hashes[group] == entry.hashes[group] {
			continue
		}
		is_layout := group <= .Auto_Text
		if layout_marked if is_layout else w.dirty {
			continue
		}
		if is_layout && group != .Auto_Text {
			found.needed = .Layout
		} else if group == .Auto_Text && found.needed == .Visuals {
			found.needed = .Content
		}
		found.groups += {group}
		entry.hashes[group] = hashes[group]
	}
	if found.groups != {} {
		append(missed, found)
	}
}

// Hashes field by field: padding bytes must not count.
@(private = "file")
Hasher :: struct {
	h: u64,
}

@(private = "file")
put :: proc(h: ^Hasher, value: $T) {
	v := value
	put_bytes(h, ([^]u8)(&v)[:size_of(T)])
}

@(private = "file")
put_bytes :: proc(h: ^Hasher, bytes: []u8) {
	h.h = hash.fnv64a(bytes, h.h)
}

@(private = "file")
put_string :: proc(h: ^Hasher, s: string) {
	put(h, len(s))
	put_bytes(h, transmute([]u8)s)
}

@(private = "file")
put_maybe :: proc(h: ^Hasher, m: Maybe($T)) {
	v, ok := m.?
	put(h, ok)
	put(h, v)
}

@(private = "file")
put_color :: proc(h: ^Hasher, color: Theme_Color) {
	switch c in color {
	case render.Color:
		put(h, u8(1))
		put(h, c)
	case Color_Role:
		put(h, u8(2))
		put(h, c)
	case Color_Pair:
		put(h, u8(3))
		put(h, c.dark)
		put(h, c.light)
	case Faded_Role:
		put(h, u8(4))
		put(h, c.role)
		put(h, c.factor)
	case:
		put(h, u8(0))
	}
}

@(private = "file")
put_insets :: proc(h: ^Hasher, i: Insets) {
	put(h, [4]f32{i.top, i.right, i.bottom, i.left})
}

@(private = "file")
put_text :: proc(h: ^Hasher, t: ^Text_Label) {
	put_string(h, t.caption)
	put_string(h, t.font)
	put(h, t.font_size)
	put(h, t.multiline)
	put(h, t.no_ellipsis)
	put(h, len(t.size_captions))
	for caption in t.size_captions {
		put_string(h, caption)
	}
}

// 0 stands for an absent component.
@(private = "file")
widget_hashes :: proc(w: ^Widget) -> (out: [Update_Group]u64) {
	seed :: Hasher{0xcbf29ce484222325}
	if s := w.size; s != nil {
		h := seed
		for d in ([2]Dimension{s.width, s.height}) {
			put(&h, d.value)
			put(&h, d.mode)
		}
		put(&h, [2]f32{s.min_width, s.min_height})
		put_maybe(&h, s.max_width)
		put_maybe(&h, s.max_height)
		put_insets(&h, s.padding)
		put_insets(&h, s.margin)
		out[.Size] = h.h
	}
	if a := w.anchor; a != nil {
		h := seed
		put_maybe(&h, a.left)
		put_maybe(&h, a.top)
		put_maybe(&h, a.right)
		put_maybe(&h, a.bottom)
		out[.Anchor] = h.h
	}
	if a := w.attach_id; a != nil {
		h := seed
		put_string(&h, a.name)
		out[.Attach_Id] = h.h
	}
	// `is_resolved` is written by the layout
	if a := w.attached_to; a != nil {
		h := seed
		put_string(&h, a.target)
		put_maybe(&h, a.pivot)
		put_maybe(&h, a.target_point)
		put(&h, a.keep_in_parent)
		out[.Attached_To] = h.h
	}
	if f := w.flex; f != nil {
		h := seed
		put(&h, f.direction)
		put(&h, f.gap)
		put(&h, f.justify)
		put(&h, f.align)
		put(&h, f.wrap)
		put_maybe(&h, f.cross_gap)
		out[.Flex] = h.h
	}
	out[.Border_Width] = u64(transmute(u32)border_inset(w.border))
	out[.Clip_Children] = u64(w.clip_children)
	if t := w.text; t != nil {
		h := seed
		put_text(&h, t)
		// the text of a fixed size widget is a paint input only
		if widget_has_auto_sizing(w) {
			out[.Auto_Text] = h.h
		}
		put_color(&h, t.color)
		put(&h, t.alignment)
		if k := w.access_key; k != nil {
			put(&h, k.key)
			put(&h, k.shown)
		}
		out[.Text] = h.h
	}
	if b := w.background; b != nil {
		h := seed
		put_color(&h, b.color)
		put(&h, b.style)
		put_maybe(&h, b.corner_radius)
		put(&h, b.open_side)
		put(&h, b.relief)
		put(&h, b.relief_fill)
		put(&h, b.shadow.offset)
		put(&h, b.shadow.blur)
		put_color(&h, b.shadow.color)
		out[.Background] = h.h
	}
	if b := w.border; b != nil {
		h := seed
		put_color(&h, b.color)
		put(&h, b.style)
		put_maybe(&h, b.width)
		put_maybe(&h, b.dash_len)
		put_maybe(&h, b.gap)
		put_maybe(&h, b.corner_radius)
		put(&h, b.open_side)
		out[.Border] = h.h
	}
	if i := w.icon; i != nil {
		h := seed
		put_string(&h, i.icon.fill)
		put_string(&h, i.icon.stroke)
		put(&h, i.icon.view_box)
		put(&h, i.style.size)
		put(&h, i.style.stroke_width)
		out[.Icon] = h.h
	}
	offset := seed
	put(&offset, w.content_offset)
	out[.Content_Offset] = offset.h
	out[.Clip_Contents] = u64(w.unclipped_contents)
	out[.Input_Enabled] = u64(w.input_disabled)
	if d := w.custom_draw; d != nil {
		h := seed
		put(&h, rawptr(d.procedure))
		put(&h, d.data)
		out[.Custom_Draw] = h.h
	}
	// the state of the stream is the video system's
	if v := w.video; v != nil {
		h := seed
		put(&h, rawptr(v.stream))
		put(&h, v.fit)
		put(&h, v.zoom)
		put_maybe(&h, v.center)
		t := v.transform
		put(&h, t.crop)
		put(&h, t.quarter_turns)
		put(&h, t.flip_horizontal)
		put(&h, t.flip_vertical)
		put(&h, t.display_size)
		put_color(&h, v.letterbox)
		put_color(&h, v.tint)
		out[.Video] = h.h
	}
	return
}
