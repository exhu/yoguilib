package yoguilib

// A list which has widgets only for the visible items. The list scrolls along
// one axis and across it; its rows are reused. Installed by
// `widget_add_virt_list`.
//
// The position is an anchor: the first visible item and its offset from the
// viewport start. Sizes of items which were never shown are estimated.
//
// Items are told apart by index: report insertions, removals and changes with
// `virt_list_insert`, `virt_list_remove` and `virt_list_update`, which keep
// the anchor on its item. A count which changed without that measures and
// binds everything again.

// What the list asks of its items. `data` is passed to every proc.
Virt_List_Provider :: struct {
	// Number of items; required.
	count:      proc(data: rawptr) -> int,
	// Main axis size of an item; nil, or a result of 0, measures its row.
	item_size:  proc(data: rawptr, index: int) -> f32,
	// A new row as a child of `list`; required. One row serves many items,
	// so keep what differs between them in `bind_row`.
	create_row: proc(data: rawptr, list: ^Widget) -> ^Widget,
	// Shows item `index` in `row`; required. Also again for a bound row
	// whose item changed, without an unbind in between. Runs during layout:
	// do not commit models.
	bind_row:   proc(data: rawptr, row: ^Widget, index: int),
	// `row` left the viewport, to be reused; not called for released rows.
	unbind_row: proc(data: rawptr, row: ^Widget),
	// A key naming the item across changes of the index; nil is none. With
	// it the anchor stays on its item through unreported changes.
	item_key:   proc(data: rawptr, index: int) -> u64,
	data:       rawptr,
}

Virt_List_Change_Kind :: enum u8 {
	Insert,
	Remove,
	Update,
}

Virt_List_Change :: struct {
	kind:         Virt_List_Change_Kind,
	index, count: int,
}

// Of the last layout; the payload of `metrics_event`.
Virt_List_Metrics :: struct {
	// Along the main axis, estimated where items were never shown.
	total_size, offset:           f64,
	viewport_size:                f32,
	// Across: the widest measured row, the content area and the scroll.
	max_cross_size:               f32,
	viewport_cross_size:          f32,
	cross_offset:                 f32,
	first_visible, visible_count: i32,
}

// Estimated main axis size of an item which was never shown.
DEFAULT_VIRT_LIST_ITEM_SIZE :: 48

// Measured sizes which are kept; those farthest from the newest are dropped.
VIRT_LIST_SIZE_CACHE :: 512

Virt_List_Options :: struct {
	provider:      Virt_List_Provider,
	// Items go left to right instead of top to bottom.
	horizontal:    bool,
	// Between items.
	gap:           f32,
	// Estimate for unmeasured items and the wheel step; 0 is
	// `DEFAULT_VIRT_LIST_ITEM_SIZE`.
	item_size:     f32,
	// Rows without a fixed cross size fill the viewport across.
	stretch:       bool,
	// View event with a `Virt_List_Metrics`, sent after layout when they
	// changed; 0 is none.
	metrics_event: Event_Id,
}

@(private)
Virt_Row :: struct {
	// -1 while its item is gone.
	index:               int,
	widget:              Widget_Handle,
	offset, main, cross: f32,
	rebind:              bool,
}

@(private)
Virt_Size :: struct {
	index:       int,
	main, cross: f32,
}

Virt_List_Ops :: struct {
	destroy: proc(w: ^Widget),
}

// The component. Read `metrics` and the anchor; change the rest through the
// `virt_list_*` procs, except `using options`, followed by
// `widget_update(w, .Layout)`.
Virt_List :: struct {
	using options:  Virt_List_Options,
	metrics:        Virt_List_Metrics,
	// The first visible item and its position in the viewport, at most 0.
	anchor_index:   int,
	anchor_offset:  f32,
	// Bound rows in item order, and hidden ones ready for reuse.
	rows:           [dynamic]Virt_Row,
	pool:           [dynamic]Widget_Handle,
	// Scratch of the layout, swapped with `rows`.
	next:           [dynamic]Virt_Row,
	// Measured sizes, sorted by index.
	sizes:          [dynamic]Virt_Size,
	changes:        [dynamic]Virt_List_Change,
	// Items at the last layout.
	count:          int,
	reset:          bool,
	// Pending scroll requests.
	scroll_delta:   f64,
	scroll_target:  Maybe(f64),
	scroll_item:    Maybe(int),
	cross_target:   f32,
	last_cross:     f32,
	anchor_key:     u64,
	has_anchor_key: bool,
	sent:           Virt_List_Metrics,
	is_sent:        bool,
	ops:            ^Virt_List_Ops,
}

// The list clips its rows, which are its only children. Its size comes from
// its own `Size` or rect, not from the rows.
widget_add_virt_list :: proc(
	w: ^Widget,
	options: Virt_List_Options,
	loc := #caller_location,
) -> ^Virt_List {
	p := options.provider
	assert(
		p.count != nil && p.create_row != nil && p.bind_row != nil,
		"count, create_row and bind_row are required",
		loc,
	)
	assert(w.virt_list == nil, "widget is a list already", loc)
	ui_require_virt_list_system(w.ui, loc)
	allocator := w.ui.allocator
	v := new(Virt_List, allocator, loc)
	v.options = options
	v.ops = &VIRT_LIST_OPS
	v.rows.allocator = allocator
	v.pool.allocator = allocator
	v.next.allocator = allocator
	v.changes.allocator = allocator
	// one more than kept: never grows
	v.sizes = make(
		[dynamic]Virt_Size,
		0,
		VIRT_LIST_SIZE_CACHE + 1,
		allocator,
		loc,
	)
	w.virt_list = v
	w.clip_children = true
	widget_update(w, .Layout)
	return v
}

@(private = "file", rodata)
VIRT_LIST_OPS := Virt_List_Ops {
	destroy = proc(w: ^Widget) {
		v := w.virt_list
		delete(v.rows)
		delete(v.pool)
		delete(v.next)
		delete(v.sizes)
		delete(v.changes)
		free(v, w.ui.allocator)
		w.virt_list = nil
	},
}

// `count` items were inserted at `index`.
virt_list_insert :: proc(w: ^Widget, index, count: int) {
	virt_list_change(w, {.Insert, index, count})
}

// `count` items from `index` on were removed.
virt_list_remove :: proc(w: ^Widget, index, count: int) {
	virt_list_change(w, {.Remove, index, count})
}

// `count` items from `index` on changed: they are bound and measured again.
virt_list_update :: proc(w: ^Widget, index, count: int) {
	virt_list_change(w, {.Update, index, count})
}

virt_list_change :: proc(
	w: ^Widget,
	change: Virt_List_Change,
	loc := #caller_location,
) {
	assert(w.virt_list != nil, "widget is not a list", loc)
	if change.count > 0 && change.index >= 0 {
		append(&w.virt_list.changes, change, loc)
		widget_update(w, .Layout)
	}
}

// Binds and measures everything again.
virt_list_reset :: proc(w: ^Widget) {
	w.virt_list.reset = true
	widget_update(w, .Layout)
}

// The scroll requests take effect at the next layout; `virt_list_scroll_to`
// and `virt_list_scroll_to_index` replace the earlier ones.

virt_list_scroll_by :: proc(w: ^Widget, delta: f32) {
	if !virt_is_finite(f64(delta)) {
		return
	}
	w.virt_list.scroll_delta += f64(delta)
	widget_update(w, .Layout)
}

// `offset` from the start of the content, clamped.
virt_list_scroll_to :: proc(w: ^Widget, offset: f64) {
	v := w.virt_list
	v.scroll_target = offset if virt_is_finite(offset) else 0
	v.scroll_item = nil
	v.scroll_delta = 0
	widget_update(w, .Layout)
}

// Puts item `index` (clamped) at the viewport start, as far as the content
// after it allows.
virt_list_scroll_to_index :: proc(w: ^Widget, index: int) {
	v := w.virt_list
	v.scroll_item = index
	v.scroll_target = nil
	v.scroll_delta = 0
	widget_update(w, .Layout)
}

virt_list_scroll_cross_to :: proc(w: ^Widget, offset: f32) {
	w.virt_list.cross_target = offset if virt_is_finite(f64(offset)) else 0
	widget_update(w, .Layout)
}

// The item shown by the row which is or holds `w`, for events of widgets in
// rows.
virt_list_row_index :: proc(w: ^Widget) -> (index: int, ok: bool) {
	for row := w; row != nil && row.parent != nil; row = row.parent {
		v := row.parent.virt_list
		if v == nil {
			continue
		}
		for r in v.rows {
			if r.widget == row.handle && r.index >= 0 {
				return r.index, true
			}
		}
		break
	}
	return 0, false
}

@(private = "file")
virt_is_finite :: proc(v: f64) -> bool {
	return v - v == 0
}
