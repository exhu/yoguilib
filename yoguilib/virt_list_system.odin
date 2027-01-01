package yoguilib

// Lays out `Virt_List` widgets and scrolls them by the wheel. Installed by
// `widget_add_virt_list`.

import "render"

// How far from the old anchor index the anchor key is looked for.
@(private = "file")
KEY_SEARCH :: 1000

@(private = "file")
Pass :: struct {
	w:               ^Widget,
	v:               ^Virt_List,
	r:               ^render.Renderer,
	content:         render.Rect,
	viewport, cross: f32,
	// Items now.
	count:           int,
	// Estimate for unmeasured items.
	avg:             f64,
	gap:             f32,
}

@(private)
ui_require_virt_list_system :: proc(ui: ^Ui, loc := #caller_location) {
	if ui_find_system(ui, &VIRT_LIST_PROCS) != nil {
		return
	}
	s := new(Widget_System, ui.allocator, loc)
	s.allocator = ui.allocator
	s.procs = &VIRT_LIST_PROCS
	s.data = s
	// after the layout system
	s.priority = 5
	s.phases = {.Event, .Layout, .Post_Layout}
	ui_register_system(ui, s, loc)
}

// The position of the first cached size at or after `index`.
@(private = "file")
size_search :: proc(v: ^Virt_List, index: int) -> int {
	low, high := 0, len(v.sizes)
	for low < high {
		mid := (low + high) / 2
		if v.sizes[mid].index < index {
			low = mid + 1
		} else {
			high = mid
		}
	}
	return low
}

@(private = "file")
size_store :: proc(v: ^Virt_List, index: int, main, cross: f32) {
	i := size_search(v, index)
	if i < len(v.sizes) && v.sizes[i].index == index {
		v.sizes[i] = {index, main, cross}
		return
	}
	inject_at(&v.sizes, i, Virt_Size{index, main, cross})
	if len(v.sizes) > VIRT_LIST_SIZE_CACHE {
		if index - v.sizes[0].index > v.sizes[len(v.sizes) - 1].index - index {
			ordered_remove(&v.sizes, 0)
		} else {
			pop(&v.sizes)
		}
	}
}

@(private = "file")
average_size :: proc(v: ^Virt_List) -> f64 {
	if len(v.sizes) > 0 {
		sum: f64
		for s in v.sizes {
			sum += f64(s.main)
		}
		return max(1, sum / f64(len(v.sizes)))
	}
	if v.item_size > 0 {
		return f64(max(1, v.item_size))
	}
	return DEFAULT_VIRT_LIST_ITEM_SIZE
}

// The known or estimated main size of item `index`.
@(private = "file")
size_of_item :: proc(p: ^Pass, index: int) -> f32 {
	v := p.v
	if v.provider.item_size != nil {
		if n := v.provider.item_size(v.provider.data, index); n > 0 {
			return max(1, n)
		}
	}
	i := size_search(v, index)
	if i < len(v.sizes) && v.sizes[i].index == index {
		return v.sizes[i].main
	}
	return f32(p.avg)
}

@(private = "file")
total_size :: proc(p: ^Pass) -> f64 {
	if p.count == 0 {
		return 0
	}
	sum := f64(p.gap) * f64(p.count - 1)
	sum += f64(p.count) * p.avg
	for s in p.v.sizes {
		sum += f64(s.main) - p.avg
	}
	return sum
}

@(private = "file")
current_offset :: proc(p: ^Pass) -> f64 {
	v := p.v
	sum := f64(v.anchor_index) * (p.avg + f64(p.gap))
	for s in v.sizes {
		if s.index >= v.anchor_index {
			break
		}
		sum += f64(s.main) - p.avg
	}
	return max(0, sum - f64(v.anchor_offset))
}

// Puts the anchor at the content offset `target`.
@(private = "file")
jump_to :: proc(p: ^Pass, target: f64) {
	v := p.v
	step := p.avg + f64(p.gap)
	index := 0
	done: f64
	found := false
	for s in v.sizes {
		before := f64(s.index - index) * step
		if done + before > target {
			break
		}
		done += before
		index = s.index
		own := f64(s.main + p.gap)
		if done + own > target {
			found = true
			break
		}
		done += own
		index += 1
	}
	if !found {
		skip := int(max(0, target - done) / step)
		index += skip
		done += f64(skip) * step
	}
	if index > p.count - 1 {
		done -= f64(index - (p.count - 1)) * step
		index = p.count - 1
	}
	v.anchor_index = index
	v.anchor_offset = -f32(target - done)
}

@(private = "file")
apply_changes :: proc(v: ^Virt_List) -> (expected: int) {
	expected = v.count
	for c in v.changes {
		index := c.index
		switch c.kind {
		case .Insert:
			for &s in v.sizes {
				if s.index >= index {
					s.index += c.count
				}
			}
			for &row in v.rows {
				if row.index >= index {
					row.index += c.count
				}
			}
			if expected > 0 && index <= v.anchor_index {
				v.anchor_index += c.count
			}
			expected += c.count
		case .Remove:
			n := min(c.count, max(0, expected - index))
			end := index + n
			expected -= n
			kept := 0
			for s in v.sizes {
				if s.index >= index && s.index < end {
					continue
				}
				v.sizes[kept] = s
				if s.index >= end {
					v.sizes[kept].index -= n
				}
				kept += 1
			}
			resize(&v.sizes, kept)
			for &row in v.rows {
				if row.index >= end {
					row.index -= n
				} else if row.index >= index {
					row.index = -1
				}
			}
			if end <= v.anchor_index {
				v.anchor_index -= n
			} else if index <= v.anchor_index {
				v.anchor_index = max(0, min(index, expected - 1))
				v.anchor_offset = 0
			}
		case .Update:
			end := index + min(c.count, max(int) - index)
			first := size_search(v, index)
			last := size_search(v, end)
			if last > first {
				remove_range(&v.sizes, first, last)
			}
			for &row in v.rows {
				if row.index >= index && row.index < end {
					row.rebind = true
				}
			}
		}
	}
	clear(&v.changes)
	return
}

// Unreported changes: forgets the sizes and binds the rows again. With an
// item key the anchor follows its item.
@(private = "file")
reset_items :: proc(v: ^Virt_List, count: int) {
	clear(&v.sizes)
	for &row in v.rows {
		row.rebind = true
		if row.index >= count {
			row.index = -1
		}
	}
	key := v.provider.item_key
	if key == nil || !v.has_anchor_key {
		return
	}
	for distance in 0 ..= KEY_SEARCH {
		for index in ([2]int{v.anchor_index - distance,
			v.anchor_index + distance}) {
			if index >= 0 &&
			   index < count &&
			   key(v.provider.data, index) == v.anchor_key {
				v.anchor_index = index
				return
			}
		}
	}
}

@(private = "file")
apply_scroll_requests :: proc(p: ^Pass) {
	v := p.v
	if v.anchor_index >= p.count {
		v.anchor_index = p.count - 1
		v.anchor_offset = 0
	}
	if index, ok := v.scroll_item.?; ok {
		v.anchor_index = clamp(index, 0, p.count - 1)
		v.anchor_offset = 0
		v.scroll_item = nil
	}
	if target, ok := v.scroll_target.?; ok {
		v.scroll_target = nil
		most := max(0, total_size(p) - f64(p.viewport))
		to := clamp(target, 0, most)
		delta := to - current_offset(p)
		if abs(delta) <= f64(p.viewport) * 2 {
			v.anchor_offset -= f32(delta)
		} else {
			jump_to(p, to)
		}
	}
	v.anchor_offset -= f32(v.scroll_delta)
	v.scroll_delta = 0
}

// Moves the anchor to the item at the viewport start.
@(private = "file")
normalize_anchor :: proc(p: ^Pass) {
	v := p.v
	step := p.avg + f64(p.gap)
	// far jumps by estimate, so that only nearby items are asked for
	if v.anchor_offset < -p.viewport * 2 {
		skip := int((f64(-v.anchor_offset) - f64(p.viewport)) / step)
		skip = clamp(skip, 0, p.count - 1 - v.anchor_index)
		v.anchor_index += skip
		v.anchor_offset += f32(f64(skip) * step)
	} else if v.anchor_offset > p.viewport * 2 {
		skip := int((f64(v.anchor_offset) - f64(p.viewport)) / step)
		skip = clamp(skip, 0, v.anchor_index)
		v.anchor_index -= skip
		v.anchor_offset -= f32(f64(skip) * step)
	}
	for v.anchor_index + 1 < p.count {
		n := size_of_item(p, v.anchor_index) + p.gap
		if v.anchor_offset + n > 0 {
			break
		}
		v.anchor_offset += n
		v.anchor_index += 1
	}
	for v.anchor_offset > 0 && v.anchor_index > 0 {
		v.anchor_index -= 1
		v.anchor_offset -= size_of_item(p, v.anchor_index) + p.gap
	}
	if v.anchor_index == 0 {
		v.anchor_offset = min(v.anchor_offset, 0)
	}
}

// Hides the row and keeps it for reuse.
@(private = "file")
recycle :: proc(v: ^Virt_List, ui: ^Ui, handle: Widget_Handle) {
	row := ui_widget(ui, handle)
	if row == nil {
		return
	}
	widget_update_visibility(row, false)
	append(&v.pool, handle)
	if v.provider.unbind_row != nil {
		v.provider.unbind_row(v.provider.data, row)
	}
}

// The row for item `index`: its own, a pooled one, one of an item which left
// or a new one. Taken rows are cleared in `v.rows`.
@(private = "file")
acquire :: proc(p: ^Pass, index: int) -> (row: ^Widget, bind: bool) {
	v := p.v
	ui := p.w.ui
	for &old in v.rows {
		if old.index == index && old.widget != {} {
			row = ui_widget(ui, old.widget)
			old.widget = {}
			if row != nil {
				return row, old.rebind
			}
		}
	}
	for len(v.pool) > 0 {
		if row = ui_widget(ui, pop(&v.pool)); row != nil {
			return row, true
		}
	}
	steal :: proc(p: ^Pass, old: ^Virt_Row) -> ^Widget {
		row := ui_widget(p.w.ui, old.widget)
		old.widget = {}
		if row != nil && p.v.provider.unbind_row != nil {
			p.v.provider.unbind_row(p.v.provider.data, row)
		}
		return row
	}
	// first one which cannot be needed, else the last
	for &old in v.rows {
		if old.widget != {} &&
		   (old.index < index || old.index >= p.count) {
			if row = steal(p, &old); row != nil {
				return row, true
			}
		}
	}
	#reverse for &old in v.rows {
		if old.widget != {} {
			if row = steal(p, &old); row != nil {
				return row, true
			}
		}
	}
	row = v.provider.create_row(v.provider.data, p.w)
	assert(row != nil, "create_row returned nil")
	if row.parent != p.w {
		widget_add_child(p.w, row)
	}
	return row, true
}

// Lays out the subtree of `row`: `cross` fills the viewport across if the
// list stretches, `main` is the size of the provider, if positive.
@(private = "file")
measure :: proc(p: ^Pass, row: ^Widget, main: f32) {
	h := p.v.horizontal
	saved: Size
	s := row.size
	if s != nil {
		saved = s^
		across := &s.height if h else &s.width
		if p.v.stretch && across.mode != .Fixed {
			low := s.min_height if h else s.min_width
			high := size_max_height(s^) if h else size_max_width(s^)
			across^ = {clamp_dimension(p.cross, low, high), .Fixed}
		}
		if main > 0 {
			(&s.width if h else &s.height)^ = {main, .Fixed}
		}
	} else {
		if p.v.stretch {
			(&row.rect.height if h else &row.rect.width)^ = p.cross
		}
		if main > 0 {
			(&row.rect.width if h else &row.rect.height)^ = main
		}
	}
	nodes := make([dynamic]Visible_Widget, context.temp_allocator)
	widgets_collect_visible(row, {}, true, &nodes)
	layout_run(nodes[:], p.r)
	// a text without children wraps at the width it got
	if row.flex == nil && len(row.children) == 0 {
		flex_update_text_height(row, p.r)
	}
	if s != nil {
		s^ = saved
	}
}

// Binds and measures the row of item `index`.
@(private = "file")
show_item :: proc(p: ^Pass, index: int) -> Virt_Row {
	v := p.v
	row, bind := acquire(p, index)
	widget_update_visibility(row, true)
	if bind {
		v.provider.bind_row(v.provider.data, row, index)
		widget_update(row, .All)
	}
	given: f32
	if v.provider.item_size != nil {
		given = v.provider.item_size(v.provider.data, index)
	}
	measure(p, row, given)
	main := row.rect.width if v.horizontal else row.rect.height
	cross := row.rect.height if v.horizontal else row.rect.width
	// never 0, which would show all items
	main = max(1, main)
	size_store(v, index, main, max(0, cross))
	return {index, row.handle, 0, main, max(0, cross), false}
}

@(private = "file")
fill :: proc(p: ^Pass) {
	v := p.v
	index := v.anchor_index
	pos := v.anchor_offset
	for index < p.count && pos < p.viewport {
		row := show_item(p, index)
		row.offset = pos
		append(&v.next, row)
		pos += row.main + p.gap
		index += 1
	}
}

// With the last item above the viewport end, moves the items down and shows
// earlier ones.
@(private = "file")
fill_underflow :: proc(p: ^Pass) {
	v := p.v
	if len(v.next) == 0 {
		return
	}
	last := v.next[len(v.next) - 1]
	bottom := last.offset + last.main
	first := v.next[0]
	if last.index + 1 != p.count ||
	   bottom >= p.viewport ||
	   (first.index == 0 && first.offset >= 0) {
		return
	}
	for &row in v.next {
		row.offset += p.viewport - bottom
	}
	for v.next[0].offset > 0 && v.next[0].index > 0 {
		row := show_item(p, v.next[0].index - 1)
		row.offset = v.next[0].offset - p.gap - row.main
		inject_at(&v.next, 0, row)
	}
	if first = v.next[0]; first.index == 0 && first.offset > 0 {
		for &row in v.next {
			row.offset -= first.offset
		}
	}
}

@(private = "file")
virt_list_layout :: proc(w: ^Widget, r: ^render.Renderer) {
	v := w.virt_list
	w.clip_children = true
	p := Pass {
		w       = w,
		v       = v,
		r       = r,
		content = widget_content_area(w),
		count   = max(0, v.provider.count(v.provider.data)),
		gap     = max(0, v.gap),
	}
	h := v.horizontal
	p.viewport = p.content.width if h else p.content.height
	p.cross = p.content.height if h else p.content.width

	expected := apply_changes(v)
	if v.reset || expected != p.count {
		v.reset = false
		reset_items(v, p.count)
	} else if v.last_cross > 0 && abs(p.cross - v.last_cross) > 0.5 {
		// wrapped rows have other heights now
		clear(&v.sizes)
	}
	v.last_cross = p.cross
	v.count = p.count

	clear(&v.next)
	if p.count == 0 || p.viewport <= 0 || p.cross <= 0 {
		for row in v.rows {
			recycle(v, w.ui, row.widget)
		}
		clear(&v.rows)
		// a list without room yet keeps its position and requests
		if p.count == 0 {
			v.anchor_index, v.anchor_offset = 0, 0
			v.scroll_delta, v.scroll_target, v.scroll_item = 0, nil, nil
			v.cross_target = 0
			v.has_anchor_key = false
		}
		v.metrics = {
			viewport_size       = p.viewport,
			viewport_cross_size = p.cross,
		}
		return
	}

	p.avg = average_size(v)
	apply_scroll_requests(&p)
	normalize_anchor(&p)
	fill(&p)
	fill_underflow(&p)
	// rows entirely above the viewport, as estimates were too large
	for len(v.next) > 1 && v.next[0].offset + v.next[0].main + p.gap <= 0 {
		recycle(v, w.ui, v.next[0].widget)
		ordered_remove(&v.next, 0)
	}
	for row in v.rows {
		if row.widget != {} {
			recycle(v, w.ui, row.widget)
		}
	}
	v.rows, v.next = v.next, v.rows
	clear(&v.next)
	finish(&p)
}

// The metrics, and the rows at their places.
@(private = "file")
finish :: proc(p: ^Pass) {
	v := p.v
	p.avg = average_size(v)
	m := Virt_List_Metrics {
		total_size          = total_size(p),
		viewport_size       = p.viewport,
		viewport_cross_size = p.cross,
		visible_count       = i32(len(v.rows)),
	}
	if len(v.rows) > 0 {
		v.anchor_index = v.rows[0].index
		v.anchor_offset = v.rows[0].offset
		m.offset = current_offset(p)
		m.first_visible = i32(v.anchor_index)
		if v.provider.item_key != nil {
			v.anchor_key = v.provider.item_key(
				v.provider.data,
				v.anchor_index,
			)
			v.has_anchor_key = true
		}
	}
	for s in v.sizes {
		m.max_cross_size = max(m.max_cross_size, s.cross)
	}
	v.cross_target = clamp(
		v.cross_target,
		0,
		max(0, m.max_cross_size - p.cross),
	)
	m.cross_offset = v.cross_target
	v.metrics = m

	for row in v.rows {
		w := ui_widget(p.w.ui, row.widget)
		if w == nil {
			continue
		}
		pos := render.Point{row.offset, -v.cross_target}
		if !v.horizontal {
			pos = pos.yx
		}
		w.rect.x = p.content.x + pos.x
		w.rect.y = p.content.y + pos.y
	}
}

// True if the wheel scrolls the list.
@(private = "file")
wheel :: proc(w: ^Widget, e: Mouse_Wheel_Data) -> bool {
	v := w.virt_list
	step := max(16, v.item_size > 0 ? v.item_size : DEFAULT_VIRT_LIST_ITEM_SIZE)
	if v.horizontal {
		if e.x != 0 {
			virt_list_scroll_by(w, e.x * step)
		} else if e.y != 0 {
			virt_list_scroll_by(w, -e.y * step)
		} else {
			return false
		}
		return true
	}
	if e.y != 0 {
		virt_list_scroll_by(w, -e.y * step)
	}
	if e.x != 0 {
		virt_list_scroll_cross_to(w, v.metrics.cross_offset + e.x * 24)
	}
	return e.x != 0 || e.y != 0
}

@(private = "file", rodata)
VIRT_LIST_PROCS := Widget_System_Procs {
	handle_event = proc(
		s: ^Widget_System,
		ev: App_Event,
		ctx: ^System_Context,
	) -> (
		result: System_Event_Result,
	) {
		e, ok := ev.data.(Mouse_Wheel_Data)
		if !ok {
			return
		}
		at := render.Point{e.mouse_x, e.mouse_y}
		#reverse for entry, i in ctx.visible {
			w := entry.widget
			if w.releasing ||
			   w.virt_list == nil ||
			   !visible_widget_contains(entry, at) {
				continue
			}
			// a widget above which is not part of the list blocks it
			for above in ctx.visible[i + 1:] {
				o := above.widget
				if o.handle_input &&
				   visible_widget_contains(above, at) &&
				   !widget_is_child_of(o, w) {
					return
				}
			}
			if widget_is_enabled(w) && wheel(w, e) {
				result.consumed = true
			}
			return
		}
		return
	},
	layout = proc(s: ^Widget_System, ctx: ^System_Context) {
		if ctx.root == nil || ctx.root.hidden {
			return
		}
		for entry in ctx.unclipped {
			if entry.widget.virt_list != nil {
				virt_list_layout(entry.widget, ctx.renderer)
			}
		}
	},
	post_layout = proc(s: ^Widget_System, ctx: ^System_Context) {
		if ctx.root == nil || ctx.root.hidden {
			return
		}
		for entry in ctx.unclipped {
			v := entry.widget.virt_list
			if v == nil || v.is_sent && v.sent == v.metrics {
				continue
			}
			v.sent = v.metrics
			v.is_sent = true
			if v.metrics_event != 0 {
				ui_pass_view_event(
					ctx.ui,
					entry.widget,
					v.metrics_event,
					payload_make(v.metrics),
				)
			}
		}
	},
	on_widget_released = proc(s: ^Widget_System, w: ^Widget) {
		// called before `w` is detached
		p := w.parent
		if p == nil || p.virt_list == nil || p.releasing {
			return
		}
		v := p.virt_list
		for handle, i in v.pool {
			if handle == w.handle {
				unordered_remove(&v.pool, i)
				return
			}
		}
		for row, i in v.rows {
			if row.widget == w.handle {
				ordered_remove(&v.rows, i)
				widget_update(p, .Layout)
				return
			}
		}
	},
	destroy = system_free,
}
