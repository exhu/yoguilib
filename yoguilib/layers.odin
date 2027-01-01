package yoguilib

// The shared full window overlay layers of a `Ui`, built by the `controls`
// package.

Layer_Kind :: enum u8 {
	Dialog,
	Popup_Menu,
	Tooltip,
}

// The layer of `kind`, or nil.
ui_layer :: proc(ui: ^Ui, kind: Layer_Kind) -> ^Widget {
	return ui_widget(ui, ui.layers[kind])
}

// Only one live layer of each kind.
ui_set_layer :: proc(
	ui: ^Ui,
	kind: Layer_Kind,
	w: ^Widget,
	loc := #caller_location,
) {
	assert(ui_layer(ui, kind) == nil, "the Ui already has this layer", loc)
	ui.layers[kind] = w.handle
}
