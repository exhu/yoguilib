# Phase 09: Controls 1: Button, Checkbox, Scrollbars, Layers

Part of [odin-port](odin-port.md).

## Goal

Package `controls` with its conventions and the controls that others build
on.

## In Scope

- Shared control helpers, button, checkbox, scrollbars, resize grip, tooltip,
  UI layers, switcher system.

## Out of Scope

- Menus, text controls, tabs, dialogs (phases 10 to 12).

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

- From phase 07: press, looks, focus, scroll, widget views, commands.
- UI layers need the switcher and tooltip systems, hence they are here.
- This phase sets the API pattern for phases 10 to 12; keep it uniform.

## D Sources

- `LIB/controls/`: `options.d`, `button.d`, `checkbox.d`, `checkbox_model.d`,
  `checkbox_view.d`, `scrollbars.d`, `resize_grip.d`, `tooltip.d`,
  `ui_layers.d`
- `LIB/controls/internal/common.d`, `composite_view.d`
- `LIB/widgets/`: `switcher_comp.d`, `tooltip_comp.d`,
  `dialog_layer_comp.d`, `popup_menu_comp.d`
- `LIB/widgets/internal/`: `switcher_system.d`, `tooltip_system.d`

## Tasks

1. Pattern: `name(ui, parent, Name_Desc) -> ^Widget`, or a small struct of
   widgets for composites. `Name_Desc` embeds shared option structs for size,
   activation, tooltip and disabled state with `using`.
2. Constructors install the systems they use and register their event set.
3. Composite controls take a `^Model` from the caller, or create one owned by
   their widget when it is nil. Their view state is freed on release.
4. Button: text, icon, repeat, command, arrow buttons, hover colors,
   default button.
5. Checkbox: plain, tri-state if D has it, and command-bound.
6. Scrollbars: drag, track click by page or jump, auto-hide, and the
   attached pair used by scrollable controls.
7. Resize grip, tooltips with placement, and `ui_layers` with content,
   dialog, popup menu and tooltip layers.
8. Put the pattern in a short doc comment at the top of `controls/`.

## Tests

- Port the tests of every listed file and the button cases of
  `uisystem_test.d`.
- Releasing each control inside its own event leaks nothing.
- Colors: every control passes the fixed-color check in all themes.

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
