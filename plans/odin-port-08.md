# Phase 08: Text Editing and Text View

Part of [odin-port](odin-port.md).

## Goal

Single-line editing with IME and selectable multi-line text, as widget
systems.

## In Scope

- `Text_Edit` and `Text_View` components, state, systems, painting.

## Out of Scope

- Framed inputs, context menus and scrollable boxes (phase 10); multiline
  editing (does not exist in D either).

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

- From phase 06: painter, text layout, graphemes. From phase 07: focus, key
  events, press support, timers for the caret.

## D Sources

- `LIB/widgets/text_edit_comp.d`, `text_view_comp.d`
- `LIB/widgets/internal/`: `text_edit_state.d`, `text_edit_system.d`,
  `text_view_system.d`; text parts of `widget_painter.d`
- `LIB/window.d`: text input area and clipboard

## Tasks

1. Evaluate `core:text/edit` for the editing state. It offers undo and word
   movement; required are grapheme boundaries, no newline insertion and IME
   composition. Use it if it satisfies the ported tests without workarounds;
   otherwise port `text_edit_state.d`. Report the choice.
2. Edit session: focus starts SDL text input and a draft copied from
   `Text_Edit_Model`; Enter or focus loss sends `edited`; Esc reverts; only a
   text change of the model resets the draft. The draft owns its buffer.
3. Mouse selection, double and triple click, drag scrolling, clipboard, caret
   blink by timer, composition underline, input area for the IME window.
4. Caret x positions are cached per text, font and scale.
5. Text view: selection, copy, keyboard scrolling when focused.
6. The `edited` payload: text is valid until the dispatch ends.

## Tests

- Port the tests of the three internal files and the text edit cases of
  `uisystem_test.d`.
- Emoji sequences, flags, combining marks and malformed UTF-8.
- IME by pushed `TEXT_EDITING` and `TEXT_INPUT` events; clipboard with the
  in-process one of a headless `Ui`.

## Verification

```bash
make check lines80
make test
make test-asan
```

Pass: no compiler, vet or line-length reports; all tests pass; no leaks, bad
frees or ASan reports; no window appeared on the desktop.
