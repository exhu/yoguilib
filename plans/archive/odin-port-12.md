# Phase 12: Dialogs, Message Box and File Dialog

Part of [odin-port](odin-port.md).

## Goal

Modal dialogs, the message box, and the file dialog with background directory
reading.

## In Scope

- Dialog layer system, dialogs, message box, file dialog, directory reader,
  user directories, `format_byte_size`.

## Out of Scope

- Native dialogs of SDL. Image decoding in previews: the app supplies these.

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

- From phase 07: blocking input contexts. From phases 09 to 11: layers,
  buttons, checkbox, combobox, text input, virtual list, resize grip.
- Left over from phase 07: dialog code must push `DIALOG_INPUT_CONTEXT`;
  focus and activation know about dialogs only through `modal_root`.
- From phase 10: D's `showDialog` closes any open popup menu; call
  `controls.popup_menu_close(ui)` there.

## D Sources

- `LIB/controls/`: `dialog.d`, `message_box.d`, `file_dialog.d`,
  `file_dialog_controller.d`
- `LIB/controls/internal/`: `file_dialog_model.d`, `file_dialog_view.d`,
  `file_icons.d`, `message_box_icons.d`
- `LIB/widgets/internal/dialog_layer_system.d`
- `LIB/internal/dir_reader.d`, `user_dirs.d`, `LIB/common.d`
- Tests: `LIB/internal/file_dialog_test.d`

## Tasks

1. Dialog stack with `dialog` context, Esc, default button, focus restore,
   nested dialogs, resizable cards.
2. Message box: button sets, icons, letter keys, copy of the message.
3. Directory reader: one detached thread per request, never joined, so that a
   dead mount cannot block closing. The request and result use
   `runtime.heap_allocator()` directly, outside the tracked allocator, and
   are freed by whoever holds them last. A result arriving after the `Ui` is
   gone must be dropped safely: the thread may only touch a shared,
   reference-counted mailbox, never the `Ui` itself.
4. File names may be invalid UTF-8: keep the raw name for paths and a cleaned
   label for display.
5. File dialog: open, save, directory modes; filters, sorting, hidden files,
   places, new folder, overwrite question, letter search, preview proc table,
   numbered requests.
6. User directories from `user-dirs.dirs` as in D.

## Step Boundaries

Large phase. Order: dialogs; message box; directory reader; file dialog. If
context runs short, finish the current step with passing checks and report
which steps are done; the coordinator resumes from there.

## Tests

- Port `file_dialog_test.d`, the tests of the listed files and the dialog
  cases of `uisystem_test.d`. Use temporary directories.
- Close the `Ui` while a reader thread is blocked (test hook): no crash, no
  report under ASan.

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
