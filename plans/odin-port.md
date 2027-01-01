# Port yguilib (D) to yoguilib (Odin)

## Goal

Rewrite yguilib in Odin with its example, benchmark and guidemo, as asked in
`docs/initial-prompt.txt`: reuse Odin's core and vendor packages, change the
architecture where D's approach does not fit, optimize for binary size, and
build through a Makefile with debug, release and memory-check targets.

- **Port from:** `../yvidtrim` (`yguilib/` and `source/guidemo/`), commit
  `05d4fe9`. Read only, with one exception: phase 15 adds `--page` and
  `--screenshot` to the D guidemo, for the visual comparison. The path in the
  prompt has one `../` too many. `~/my-projects/yvidtrim` is an older checkout;
  do not use it.
- **Size:** about 64k lines of D code (15k of them guidemo), 45k of tests.
- **Read first:** `../yvidtrim/documentation/yguilib-architecture-overview.md`
  and `../yvidtrim/ARCHITECTURE.md`. Behaviour described there stays unless
  changed below.

User decisions: descriptor-struct API; behavioural tests only; PNG and BMP
built in, other formats through an optional SDL3_image package; all automated
tests and checks run offscreen.

## Phases

| #  | File                             | Delivers                 | Status  |
|----|----------------------------------|--------------------------|---------|
| 01 | [scaffold](odin-port-01.md)      | Makefile, window, GL     | done    |
| 02 | [renderer](odin-port-02.md)      | shapes, images, targets  | done    |
| 03 | [text](odin-port-03.md)          | fonts, atlas, batching   | done    |
| 04 | [canvas](odin-port-04.md)        | paths, clips, shadows    | in_progress |
| 05 | [core](odin-port-05.md)          | events, models, loop     | pending |
| 06 | [widgets](odin-port-06.md)       | layout, paint, example   | pending |
| 07 | [input](odin-port-07.md)         | focus, press, commands   | pending |
| 08 | [text edit](odin-port-08.md)     | editing, selection       | pending |
| 09 | [controls 1](odin-port-09.md)    | button to scrollbars     | pending |
| 10 | [controls 2](odin-port-10.md)    | menus, text controls     | pending |
| 11 | [controls 3](odin-port-11.md)    | tabs, virtual list       | pending |
| 12 | [dialogs](odin-port-12.md)       | message and file dialogs | pending |
| 13 | [video](odin-port-13.md)         | producer, video widget   | pending |
| 14 | [guidemo 1](odin-port-14.md)     | shell and 9 pages        | pending |
| 15 | [guidemo 2](odin-port-15.md)     | the other 9 pages        | pending |
| 16 | [finish](odin-port-16.md)        | benchmark, size, docs    | pending |

Phase 05 touches only `yoguilib/` and its tests, phases 03 and 04 only
`yoguilib/render/`, so 05 may run beside 03 or 04 once 02 is done. All other
phases run in order.

Before executing: ask the user for permission to commit to the current
branch, and separately before committing in `../yvidtrim` (phase 15).
Never push. No Claude attribution in commit messages.

## Dependencies

Nothing has to be downloaded into this repository. System libraries: SDL3
(3.4+), SDL3_ttf, and optionally SDL3_image and fontconfig.

| Needed for            | yguilib             | yoguilib                  |
|-----------------------|---------------------|---------------------------|
| Window, input         | C wrapper           | `vendor:sdl3`             |
| Shaping, rasterizing  | C wrapper, SDL3_ttf | `vendor:sdl3/ttf`         |
| PNG and BMP           | SDL3_image          | `sdl3.LoadSurface_IO`,    |
|                       |                     | `sdl3.SavePNG`            |
| JPEG and others       | SDL3_image          | package `image_ext`, over |
|                       |                     | `vendor:sdl3/image`       |
| OpenGL ES 3.0         | glad2               | `vendor:OpenGL`,          |
|                       |                     | `load_gles_up_to(3, 0)`   |
| System fallback fonts | fontconfig wrapper  | own small binding, loaded |
|                       |                     | with `sdl3.LoadObject`    |
| Queues, small arrays  | `allochelpers.d`    | `core:container/queue`,   |
|                       |                     | `small_array`, `[dynamic]`|
| Generational slots    | own, on the GC      | `container/handle_map`    |
| LRU, ordered timers   | own                 | `container/lru` and       |
|                       |                     | `priority_queue`, if fit  |
| Graphemes, case       | `std.uni`           | `core:unicode`, `utf8`    |
| JSON, threads, files  | Phobos              | `encoding/json`,          |
|                       |                     | `thread`, `sync`, `os`    |

## Layout

```
yoguilib/            core: ui, event loop, events, models, timers, widgets,
                     layout, systems, commands, theme, style, window
yoguilib/render/     renderer, text, canvas, images (knows no widgets)
yoguilib/video/      frames, queue, clock, producer (no GL)
yoguilib/controls/   button ... file dialog
yoguilib/image_ext/  optional SDL3_image loader
yoguilib/assets/     font (OFL) and shaders, embedded with #load
examples/helloworld/, examples/guidemo/, benchmarks/textbench/, tests/
Makefile, ARCHITECTURE.md, odinfmt.json, ols.json
```

Imports go one way: `controls -> yoguilib -> render -> video` (`render`
needs the frame type for YUV textures). Odin forbids import cycles, and
yguilib's widgets, events, commands, controllers and UI system import each
other, so they form one package.

## Architectural Decisions

1. **Widgets are referred to by handle.** A `Dynamic_Handle_Map` slot holds
   the handle and a `^Widget` allocated on its own. Anything that outlives
   one callback keeps a `Widget_Handle`; a stale one resolves to nil. This
   replaces most `onWidgetReleased` cleanup. Separate allocations let ASan
   see use after free without manual poisoning.
2. **Proc tables instead of classes.** `Controller` and `Widget_System` are
   structs embedded with `using`; their procs may be nil, meaning no-op.
   Delegates become a proc plus `data: rawptr`.
3. **Components are optional pointers** on `Widget`, owned and freed by it.
   User components live in a `map[typeid]` with a destroy proc.
4. **Explicit ownership.** `Ui` stores its allocator; components clone the
   strings they get; each loop step frees `context.temp_allocator`. Releasing
   a widget during a dispatch is deferred to the end of that dispatch.
5. **Events are a tagged union.** View payloads stay 40 bytes inline, checked
   by `typeid`. An event that carries heap data has a destroy proc, run after
   dispatch or when the queue is dropped.
6. **Models** embed `using model: Model`. `Model_Handle(T)` and
   `Model_Reader(T)` are thin typed wrappers. Odin has no `const` pointers:
   not writing through a reader is a convention.
7. **Pay only for what is used.** The core registers layout, painting and
   input. The constructor of a control installs the systems it needs (once),
   because the proc table of an always-registered system keeps its code in
   every binary. This replaces `registerStandardControls`.
8. **Descriptor API.** One constructor per control taking a struct whose zero
   value means default, e.g. `controls.button(ui, parent, {text = "OK"})`.
   Booleans are named so that `false` is the usual value.
9. **Debug-only reflection.** JSON tree dump, missed-update checker and
   telemetry exist only under `when ODIN_DEBUG`.

Unchanged: the phased event loop, model convergence in at most 4 passes,
capture, controller and bubble dispatch, `update(scope)`, unmerged mouse
motion, sleeping when idle, GLES shaders, stencil canvas, glyph atlas and
text batching.

Dropped D modules and their replacement:

| D module                        | Instead                              |
|---------------------------------|--------------------------------------|
| `clibs/*`, `yguilib-clibs/*`    | vendor bindings                      |
| `internal/allochelpers`         | core containers                      |
| `model_registry`, `view_args`,  | descriptors take typed model         |
| `control_models`                | pointers, not names                  |
| `object_registry`, `register`,  | handles; constructors install what   |
| `control_events`                | they need                            |
| `widgets/builder`               | descriptors                          |
| `internal/serhelpers`           | `encoding/json` marshal, debug only  |

## Memory Checks

`make debug` uses `mem.Tracking_Allocator` and reports leaks and bad frees at
exit. `make asan` finds use after free and overflows; LeakSanitizer is off
because of GL driver noise. `-sanitize:memory` only finds uninitialized reads
and reports falsely with uninstrumented SDL and GL, so it has no target.

## Offscreen Rule

No automated check may open a window on the desktop session. Test, smoke and
benchmark targets set `SDL_VIDEO_DRIVER=offscreen`; only `run-*` uses the
desktop. Probed on this machine (SDL 3.4.10): the offscreen driver gives an
OpenGL ES 3.2 context on the AMD GPU with MSAA 4x and an 8-bit stencil. What
it cannot show (IME, real clipboard, pointer lock, fullscreen, display
scaling, vsync, XWayland) is left to the user's manual check.

## TODO.md

`TODO.md` has one item from planning: a debug check for views
that write to shared models (decision 6). It is postponed, not part of any
phase. Postponed findings are added there too. Open items of the D
`TODO.md` (multiline edit, RTL text, color emoji scaling, separate 2D
library) are not part of this plan.

## Final Verification

1. `make debug asan release` builds helloworld, guidemo and textbench.
2. `make check lines80 test test-asan smoke smoke-asan` is clean, with every
   guidemo page covered by the smoke runs.
3. Offscreen screenshots of every page look like those of the D guidemo;
   both programs make them with `--page <name> --screenshot <png>`.
4. Idle helloworld uses 0% CPU offscreen.
5. textbench and binary sizes are compared with optimized D builds and
   recorded in `README.md`.
6. The user checks by hand, with `make run-guidemo`: mouse, focus, IME,
   clipboard, gamepad, UI scaling, fullscreen and video playback.
