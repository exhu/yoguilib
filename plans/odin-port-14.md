# Phase 14: guidemo: Shell and First Nine Pages

Part of [odin-port](odin-port.md).

## Goal

guidemo runs with its shell, debug tools and the pages that show layout,
text, buttons, tabs, scrolling and the canvas.

## In Scope

- App, shell view, controller, commands, models, themes, user-extension
  system, and the pages listed below.

## Out of Scope

- The other nine pages (phase 15); they are absent from the tab bar until
  then.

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

- From all earlier phases: the full library. `examples/guidemo` imports only
  public procs; if it needs something private, report it.
- guidemo opens on the page given by `--page <name>` (default: video, as in
  D; until phase 15, layout). `--screenshot <png>` saves the first settled
  frame and quits. `--quit-after <ms>` quits.

## D Sources

- `DEMO/`: `guidemoapp.d`, `demo_ui.d`, `view.d`, `controller.d`, `model.d`,
  `commands.d`, `common.d`, `assets.d`, `demo_model_helpers.d`,
  `hover_button.d`, `shimmer_system.d`
- `DEMO/pages/` (`_page.d` and `_controller.d` of each): `layout_painter`,
  `textlabel`, `button`, `button_system`, `simple_button`, `tabcontrol`,
  `scrollbars`, `knob`, `canvas`
- `../yvidtrim/assets/guidemo/images/sample.png`

## Tasks

1. A page is a struct with a proc table (name, build, destroy) in one array;
   the D templates `registerModelPage` and friends are not needed.
2. Port the shell: header tabs, page switcher, status, key handling, Ctrl+T
   themes, focus groups, debug draw, F12 screenshot, UI scale.
3. Port `shimmer_system.d` as the example of a user component and system.
4. Port the pages with the descriptor API. Page-private state belongs to the
   page and is freed in its destroy proc.
5. Extend `smoke` to run every registered page with `--screenshot` into
   `build/smoke/`, then quit.
6. Collect API friction found while porting; fix small things in the library,
   report larger ones.

## Step Boundaries

Large phase. Order: shell and layout page; label and button pages; tabs,
scrollbars and knob; canvas. If context runs short, finish the current step
with passing checks and report which steps are done; the coordinator resumes
from there.

## Tests

- Port the page and controller tests that check behaviour.
- Each page: switch to it and away, quit while it is shown, no leaks.

## Verification

```bash
make check lines80
make test
make test-asan
make smoke smoke-asan
```

Pass: no compiler, vet or line-length reports; all tests pass; no leaks, bad
frees or ASan reports; no window appeared on the desktop.

Also: look at each `build/smoke/<page>.png` and describe visible defects in
the report.
