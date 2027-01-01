# Phase 07: Input, Focus, Commands and Utilities

Part of [odin-port](odin-port.md).

## Goal

Mouse, keyboard, focus, press, scroll and command behaviour of the D widget
systems.

## In Scope

- Input components and systems, widget views, command registry and contexts,
  key bindings with JSON, debug draw, screenshots, UI scaling.

## Out of Scope

- Text editing (phase 08); tooltip, switcher and popup systems (09, 10).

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

- From phase 05: dispatch order capture, controllers, bubble. From phase 06:
  visible widget list, painter, style, test fixture.
- Every system except input, layout and painting is installed on demand by
  `ui_require_system`-like procs; nothing else may refer to its proc table.
- Keep the priorities listed in `LIB/widgets/system.d` lines 190 to 236.

## D Sources

- `LIB/widgets/`: `input_comp.d`, `scroll_comp.d`, `state_look_comp.d`,
  `widget_view.d`
- `LIB/widgets/internal/`: `input_system.d`, `press_action_system.d`,
  `press_support.d`, `key_activation_system.d`, `key_events_system.d`,
  `access_key_system.d`, `focus_system.d`, `focus_ring_system.d`,
  `state_look_system.d`, `scroll_system.d`, `attach_system.d`,
  `data_system.d`, `debug_draw_system.d`
- `LIB/commands/` (all), `LIB/utils/` (all)
- Tests: `LIB/internal/access_key_test.d`, matching parts of
  `uisystem_test.d`

## Tasks

1. Input system: hit tests for every motion event in order, enter and leave,
   drag, wheel, pinch, cursor shapes, mouse capture and lock, disabled
   subtrees swallowing clicks. Replace the provisional path of phase 06.
2. Keep widget references in systems as handles.
3. Press actions sending an event or a command, with repeat; hover and press
   state; `State_Look` fades driven by frames.
4. Focus: scopes, groups with memory, Tab, F6, keyboard-only ring; key
   events; Enter and Space activation; access keys.
5. Viewport capture (`captured` context, Esc and F6, automatic leave).
6. Scroll and attach systems; widget arrays (`data_system.d`).
7. `Widget_View`: proc table with update and destroy, event renames.
8. Commands: registry, contexts, conflicts, enabled and checked state, key,
   mouse and gamepad bindings; JSON import and export with
   `core:encoding/json`, collecting errors as values.
9. Utilities as controllers: debug draw, F12 screenshot, UI scale.

## Step Boundaries

Large phase. Order: input, press and looks; focus, keys and access keys;
scroll, attach and arrays; commands; utilities. If context runs short, finish
the current step with passing checks and report which steps are done; the
coordinator resumes from there.

## Tests

- Port the tests of each system, `commands/` and `utils/`.
- SDL-level test: push `sdl3` events in an offscreen window and check that
  press, hover and Tab work through the whole loop.
- helloworld does not contain command or access key code (check symbols in
  an unstripped release build).

## Verification

```bash
make check lines80
make test
make test-asan
make smoke smoke-asan
make release size
```

Pass: no compiler, vet or line-length reports; all tests pass; no leaks, bad
frees or ASan reports; no window appeared on the desktop.
