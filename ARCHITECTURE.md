# Architecture

yoguilib is an Odin port of the D library yguilib: SDL3 windows and OpenGL
ES 3.0, no C code of its own.

## Packages

Imports go one way; `a -> b` means `a` imports `b`.

```
controls, utils -> commands -> yoguilib -> render -> video
image_ext -> render
```

- `yoguilib/`: widgets, events, models, timers, systems, loop, window. One
  package, as these import each other.
- `yoguilib/render/`: renderer, text, canvas, images; knows no widgets. It
  embeds the fonts and shaders of `../assets` with `#load`.
- `yoguilib/video/`: frames, frame queue, producer thread, media clock; no GL.
- `yoguilib/commands/`: commands, key bindings and their JSON.
- `yoguilib/controls/`: button to file dialog.
- `yoguilib/utils/`: debug draw, screenshot and UI scale controllers.
- `yoguilib/image_ext/`: the only importer of SDL3_image.
- `examples/<name>/`: programs taking `--quit-after <ms>`.
  `benchmarks/textbench/`: quits by itself.
- `tests/`: tests without GL; `tests/gl/`: tests needing a GL context, run on
  one thread.

## Ownership

- An allocating proc takes or stores an allocator and passes on
  `loc := #caller_location`. `Ui` stores its own.
- Per step scratch is `context.temp_allocator`, freed at the end of `ui_step`.
- `Ui` owns widgets, their components and strings, systems and the models
  registered with it. Controllers, views and their storage belong to the
  program and must stay in place while the `Ui` uses them.
- Textures, render targets, video queues and streams belong to their creator.
- Borrowed data is named where it is declared; font data and caller-owned
  item lists are the usual cases.

## Threads

- Everything runs on the main thread, except the video producer, one file
  dialog thread per directory request and threads of the program.
- `Message_Bus` is the way into the loop from another thread.

## Renderer

- `Window` creates and owns the `^render.Renderer`. The context must be
  current, on the main thread.
- Framebuffer, viewport, clear color, scissor and program are tracked and
  never queried, so change them only through the renderer (debug builds
  verify this at target begin and end).
- Batches are submitted by `renderer_flush` before any state change.
- Render target textures are premultiplied, bottom-up and borrowed; image
  textures are straight alpha and top-down.

## Text

- The renderer owns text: font manager, run cache, glyph atlas (one RGBA8
  page, 512 to 4096) and quad batch.
- Text is the batch behind `flush_hook`; another batcher must share or chain
  it. It is also submitted before the atlas is grown or cleared.
- `render` links SDL3_ttf. `render/ttf_layout.odin` alone reads SDL_ttf's
  private `TextData`; recheck it on SDL_ttf upgrades.
- `libfontconfig.so.1` is optional, loaded on first use. `Window` enables
  system fallback fonts except under `odin test`.
- Memory font data is borrowed. A managed `^Font` is valid only until the
  next lookup or registration: look it up at each use.
- `renderer_clear_frame` outside render targets starts a text cache frame,
  which protects that frame's runs from eviction.

## Canvas

- Lives in `render`, owned by `Renderer`, reset by `renderer_clear_frame`,
  with separate state per render target depth.
- `renderer_draw_*` ignore the canvas clip and transform; the renderer
  scissor limits both.
- Stencil bit 7 is the canvas clip. Bits 0-6 are per-call work and must be
  zero after each call.
- A single convex contour without a clip is filled without the stencil.
- Shadow passes draw into the renderer's offscreen targets, bypass tracked
  state and restore with `renderer_restore_target`. They must not change
  `r.state`.
- Font names and pattern textures held in canvas state are borrowed.

## Core

- `Ui` runs headless and must not be moved after init.
- A loop step: wait for input, a timer or a frame; events (at most 256,
  stopping early for due timers); model flush; timers and frames; second
  flush; present (view callbacks, then if needed pre-layout, layout,
  post-layout, render, swap).
- Dispatch order: capture systems, controllers newest to oldest, bubble
  systems. `System_Data` events go straight to their system. An unconsumed
  close or quit event ends the loop.
- Widgets and models are referred to by generational handles. Removal inside
  callbacks is deferred to the end of the outermost dispatch, so code calling
  user callbacks is wrapped in `ui_dispatch_begin`/`ui_dispatch_end`.
- Models converge in at most 4 passes. Debug builds assert on cycles and on
  commits from view callbacks. A `Model_Reader` is read-only by convention.
- Controllers and systems are proc tables with a `data` pointer.
- `Message_Bus` is the only thread-safe entry point; events sent from other
  threads need a thread-safe allocator.
- Tests using SDL events or a window belong in `tests/gl`.

## Widgets, layout and painting

- Widgets own their components and strings (`Ui` allocator). Changes need
  `widget_update` with the right scope; debug builds log misses, also of
  changes to descendants of the marked widget.
- A frame syncs the root to the window size, runs pre-layout, layout and
  post-layout if layout is dirty, then renders if anything is dirty. Layout
  also runs without a renderer.
- `ui.visible` and `ui.unclipped` hold widget pointers; they are cleared on
  widget teardown and reused between frames.
- Colors are `Theme_Color`s resolved at paint time, so a theme change
  repaints without a layout.
- A repeated frame makes no heap allocations after warm-up (tested).
- `examples/<name>/` may hold tests, which `make test` runs.

## Input and optional systems

- `commands/` and `utils/` import `yoguilib`; `yoguilib` imports neither.
- Only layout, painter and input are built in. Other widget systems are
  installed by `widget_add_*` or `ui_require_*` procs and nothing else may
  refer to their proc tables, so unused ones are not linked.
- Systems keep widgets as handles. Pointers in focus and visible lists are
  only valid for the current event or pass.
- Input and focus systems do not consume input events. Widget view events go
  through `ui_pass_view_event`, which applies view renames.
- A `Widget_View` never moves once added: model watches point at it.
- The command registry is itself a widget system, freed with the `Ui`.

## Text editing

- Painter, layout and teardown reach text edit and text view only through
  each component's `ops` table, so unused ones are not linked.
- An `edited` event's text is owned by the text edit system and valid only
  during that dispatch.
- The text edit system captures at priority 0: after focus and access keys,
  before key events, activation and commands.
- Without a window the clipboard is a string in the `Ui`.
- `core:text/edit` is not used: it moves by code points and does not keep the
  caret on grapheme boundaries.

## Controls

- `controls/` imports `yoguilib`: `name(ui, parent, Name_Desc)`, view state as
  the root's `Widget_View` (do not replace it), one system per composite that
  consumes internal events in capture. Unused controls are not linked.
- Switcher, tooltips and the layer registry live in the core; their systems
  are installed only by `widget_add_switcher` and `widget_add_tooltip[_layer]`.
  `ui.layers` holds one live layer per kind.
- A caller-owned model shared by controls must be registered first, or the
  first widget becomes its owner.
- The popup menu is one per `Ui`, built on open and released on close. While
  open it captures at priority -200 and access keys stand down. Its events
  come from its `owner` widget.
- Context menus are added by `*_add_menu` procs, so controls without one
  link no menu code.
- A `Text_View` with `box_keys` gets the scroll keys through its
  `press_target`, even without focus.
- Virtual list: the provider owns the item count and changes are reported by
  `virt_list_insert/remove/update`, else all rows are rebound. Rows are
  pooled and the size cache is bounded, so memory does not grow with the item
  count. Its system is installed only by `widget_add_virt_list`.
- A tab control never removes tabs; a linked switcher is synced by its system,
  not in the view update.
- Dialogs are a stack on the dialog layer, only the top one visible, with its
  system installed on first use. While open it pushes the blocking `dialog`
  input context, closes popup menus, leaves captured mode and restores focus.
  Esc sends `cancel`; dialogs never close themselves.
- The file dialog reads directories on one detached thread per request.
  Threads share only a reference-counted `Dir_Mailbox` on the heap allocator.
  Existence checks and folder creation block the main thread.
- `ui_destroy` disposes models before widget views, so a view's `destroy` must
  not read a widget-owned model.

## Video

- `video` is used from two threads: its allocator must be thread safe. Frames
  are released exactly once, on either thread, often under the queue lock.
- A queue has one consumer, a caller-owned `Video_Stream`; widgets are views
  of it. Stop the producer, destroy the stream, then the queue.
- The queue wake runs under the queue lock and only sends a system event.
- The video system (priority -10, installed by `widget_add_video`) pops on
  timers and uploads once per stream in the render phase; painter and teardown
  reach it through `ops`, so it is not linked when unused.

## guidemo

- One `Page` array drives the tabs, build and destroy. Each page state is its
  own controller, freed after the `Ui`. The shimmer system is the example of a
  user widget system.
- Pages release textures and threads in the controller's `on_pop`. The video
  page stops the producer and closes the queue, then destroys the stream.
- Only guidemo (the file dialog preview) links SDL3_image.

## Window

- `Window` is a plain struct; a zeroed one is safe to destroy. It initializes
  the SDL video subsystem itself and calls `SDL_Quit` when the last
  subsystem is gone.
- GLES 3.0, 8-bit stencil, MSAA 4x with a retry without it (which may
  recreate the SDL window, so read the window id after the context).
- Logic units = pixels / (display scaling * units scaling), truncated.

## Debug only

Under `when ODIN_DEBUG`: the missed update checker, the JSON widget dump,
event statistics and the assert on model cycles.

## Conventions and caveats

- Binary size: no `fmt` or formatted logging in library code outside
  `when ODIN_DEBUG`; zero value means default.
- Do not use `slice.sort_by` or `stable_sort_by`: each adds over 100 KB to a
  binary. Use `render.sort_small` (not stable) or an insertion sort.
- A checked type assertion (`x.(T)` without `ok`) links run time type
  information and its printer.
- Release builds pack relocations (`-z pack-relative-relocs`, glibc 2.36),
  which saves a fifth of guidemo.
- `-disable-assert` crashes the compiler on guidemo (`dev-2026-12`).
- SDL's offscreen driver cannot block in `WaitEventTimeout` and polls every
  millisecond: idle CPU there is not 0.
- Library code must not call `commands.bind_defaults`: it links the JSON
  parser into every program using it.
- Memory: `memcheck_begin` (`-define:YOGUILIB_TRACK_MEMORY=true`) sees Odin
  allocations only. ASan runs use `detect_leaks=0` because SDL and the GL
  driver keep memory.
- Tests and smoke runs are offscreen: the Makefile overrides an inherited
  `SDL_VIDEO_DRIVER`, and the GL fixture selects offscreen when it is unset.
- The Makefile takes the SDL3 link flags from `pkg-config`. Odin takes one
  `-extra-linker-flags`, so all linker options share that string.
