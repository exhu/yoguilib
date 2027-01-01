# Phase 11: Controls 3: Tabs and Virtual List

Part of [odin-port](odin-port.md).

## Goal

Tab controls with linked pages and a list that creates only visible rows.

## In Scope

- Tab control, tabbed panel, virtual list with its system.

## Out of Scope

- File lists and dialogs (phase 12).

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

- From phase 07: widget arrays and scrolling. From phase 09: switcher,
  scrollbars, control pattern.

## D Sources

- `LIB/controls/tabcontrol.d`, `tabbed_panel.d`, `virtlist.d`
- `LIB/widgets/virtlist_comp.d`, `internal/virtlist_system.d`

## Tasks

1. Tab control: `Tabs_Model`, orientation, closable and disabled tabs,
   overflow scrolling, Ctrl+Tab, linked `Switcher_Model`.
2. Tabbed panel: frame that joins the active tab to its page.
3. Virtual list provider as a proc table: count, item size, bind and unbind
   of rows, optional item key.
4. Keep row recycling, scroll anchoring on insert and remove, numbered
   changes and scroll requests, variable heights and both axes.
5. Rows hold handles; binding must not allocate after warm-up for fixed
   content.

## Tests

- Port the tests of every listed file and the tab and list cases of
  `uisystem_test.d`.
- A list of a million rows keeps a bounded number of widgets and bytes.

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
