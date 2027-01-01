# Phase 10: Controls 2: Menus, Combobox and Text Controls

Part of [odin-port](odin-port.md).

## Goal

Popup menus and the controls that open them or edit and show text.

## In Scope

- Popup menu, combobox, text input, selectable text, scrollable text box.

## Out of Scope

- Tabs and lists (phase 11), dialogs (phase 12).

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

- From phase 08: text edit and text view. From phase 09: control pattern,
  scrollbars, layers, composite views.
- Text input and popup menu use each other (the context menu); in one package
  this is no problem. The menu must stay optional, so that a text input
  without one does not link the menu code.
- Left over from phase 07: the access key system does not yet stand down
  while a popup menu is open; add that check with the popup menu.
- Left over from phase 08: `Text_Edit_Style` has no background, border,
  corner or padding fields, which the framed input needs. The text view
  already has `ScrollableTextBox`'s scroll keys; do not add them twice.

## D Sources

- `LIB/controls/`: `popup_menu.d`, `combobox.d`, `text_input.d`,
  `selectable_text.d`, `scrollable_textbox.d`
- `LIB/widgets/internal/popup_menu_system.d`

## Tasks

1. Popup menu: items as a slice of `Menu_Item` structs cloned when opened;
   separators, shortcut hints, checked and disabled items from commands,
   keyboard, letter keys, outside press, flipping and clamping, one open menu
   per `Ui`.
2. Combobox: model with items and selection, keyboard, chevron press.
3. Text input: frame, placeholder, validation by the controller, select on
   focus, optional cut, copy and paste menu.
4. Selectable text and scrollable text box with attached scrollbars, scroll
   requests numbered as in D, optional menu.

## Tests

- Port the tests of every listed file and the matching cases of
  `uisystem_test.d` (combobox chevron, scroll keys, clipboard menu).
- Opening and closing menus repeatedly leaks nothing and reuses memory.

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
