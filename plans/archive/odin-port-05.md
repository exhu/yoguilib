# Phase 05: Headless Core: Events, Models and Event Loop

Part of [odin-port](odin-port.md).

## Goal

`Ui` runs without a window: events, controllers, widget systems, models,
timers and frames behave as in the D event loop.

## In Scope

- Event types, event ids, payloads, message bus, SDL event conversion.
- Models, model store, controllers, timers, frame clock, settings.
- Minimal `Widget` tree with handles and release; system registration and
  event dispatch; the event loop; window events.

## Out of Scope

- Layout, painting, components (phase 06); built-in systems and commands
  (phase 07). Do not edit `yoguilib/render/`.

## Rules for Every Phase

- D sources: `../yvidtrim` (relative to the repo root), commit `05d4fe9`.
  Read only; never edit, build or run anything inside it. `LIB` below means
  `../yvidtrim/yguilib/source/yguilib`, `DEMO` means
  `../yvidtrim/source/guidemo`.
- Behaviour follows the D code unless this file or `ARCHITECTURE.md` says
  otherwise. Port comments that explain why; drop D-specific ones.
- Style: `AGENTS.md`, `.editorconfig`; `Ada_Case` types, `snake_case` procs
  prefixed by their type (`widget_update`), 80 columns, tabs.
- No C code. Use `core:`, `base:` and `vendor:` before writing a helper.
- Binary size: no `fmt` and no formatted logging in library code outside
  `when ODIN_DEBUG`; generic procs are thin wrappers over untyped ones; zero
  value means default.
- Ownership: every allocating proc takes or stores an allocator and passes
  on `loc := #caller_location`. Per-step scratch is `context.temp_allocator`.
- **Offscreen only:** tests and checks must not open windows on the desktop.
  Run them through the Makefile, which sets `SDL_VIDEO_DRIVER=offscreen`; set
  it yourself for any program you start directly. Never use `make run-*`.
  A failing offscreen GL context is a test failure, not a skip. Always use a
  timeout.
- Port the behavioural tests (`unittest` blocks and `*_test.d`) of the listed
  sources. Skip tests of GC, invariants, D builders and containers.
- If an assumption here is wrong or a design conflict appears, stop and
  report `blocked`. Report `ARCHITECTURE.md` impact; the coordinator edits
  it. Do not commit.

## Context and Prerequisites

- From phase 01: `Window`, memory check. From phase 02: `Renderer` type.
- May run beside phase 03 or 04: only add files in `yoguilib/` and `tests/`.
- `../yvidtrim/documentation/yguilib-architecture-overview.md` describes the
  loop steps, phases, watches, lifetimes and teardown order. Keep them.

## D Sources

- `LIB/events/`: all files, including `internal/message_bus.d`,
  `sdl_events.d`, `touch_pinch.d`
- `LIB/model.d`, `model_store.d`, `controller.d`, `timers.d`, `settings.d`
- `LIB/internal/`: `controller_stack.d`, `event_loop.d`, `frame_clock.d`,
  `timer_service.d`, `uisystem_impl.d`
- `LIB/uisystem.d`, `app.d`, `window.d` (metrics model, event handling)
- `LIB/widgets/system.d`, `widget.d` (tree, release, dirty flags),
  `internal/system_pipeline.d` (registration and dispatch part)
- `../yvidtrim/yguilib/yguilib-clibs/yguilib_sdl3.c` from line 100 to 480
  (event conversion) and `yguilib_sdl3_pinch.h`
- Tests: `LIB/internal/uisystem_test.d` (parts on this phase's scope)

## Tasks

1. `event.odin`: `App_Event` as a tagged union with the D kinds. View payload:
   40 inline bytes plus `typeid`; larger types are rejected at compile time.
   Events owning heap data carry a destroy proc (decision 5 of the plan).
2. `event_id.odin`: registry of named ids. `event_set_register(ui, &set,
   "prefix")` fills a struct of `Event_Id` and `View_Event(T)` fields through
   run-time type info; registering again gives the same ids.
3. `message_bus.odin`: mutex-protected `core:container/queue`, FIFO, wakes
   the main thread with a pushed SDL event; never merges mouse motion; drops
   duplicate `no_repeat` events.
4. `sdl_events.odin`: convert `sdl3.Event` directly. Keep the workaround that
   Wayland and X11 report the pinch scale since the pinch began, and the
   touch-pinch fallback for touch screens.
5. `model_store.odin`: slots in a handle map, owners, watches by controller,
   system, widget view, controller view and system view; at most 4 passes;
   debug asserts for cycles and for commits during presentation. Registered
   models are freed by the store through a destroy proc.
6. `controller.odin`, `widget_system.odin`: proc tables with a `data`
   pointer; who frees them: the `Ui`, through an optional destroy proc, on
   removal and at exit.
7. `timers.odin`, `frame_clock.odin`: owners are pointers to the embedded
   controller or system header.
8. `widget.odin`: handle map slots pointing to separately allocated widgets,
   children array, parent, dirty flags, `widget_update(scope)`. Release is
   bottom-up and deferred to the end of the running dispatch.
9. `event_loop.odin`, `ui.odin`: the five loop steps, quit rules, 256 events
   per step, teardown order. Step end frees the temp allocator.
10. `ui_init_headless` and `ui_run_queued_events` for tests, with a settable
    clock.

## Step Boundaries

Large phase. Order: events and bus; models; timers and frames; widgets, systems
and loop. If context runs short, finish the current step with passing checks
and report which steps are done; the coordinator resumes from there.

## Tests

- Port the tests of every file above and, from `uisystem_test.d`, those on
  dispatch order, quit, timers, frames, convergence, watches, owners, stale
  views, removal and idle timeouts.
- Threads: many senders, one receiver, under ASan.
- Releasing a widget and removing a controller inside their own callbacks.

## Verification

```bash
make check lines80
make test
make test-asan
```

Pass: no compiler, vet or line-length reports; all tests pass; no leaks, bad
frees or ASan reports; no window appeared on the desktop.
