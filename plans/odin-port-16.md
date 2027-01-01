# Phase 16: Benchmark, Size Pass and Documentation

Part of [odin-port](odin-port.md).

## Goal

Measured performance and size, and documents that describe the result.

## In Scope

- textbench, binary size work, `README.md`, final `ARCHITECTURE.md` text.

## Out of Scope

- New features; changes of public behaviour.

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

- From all earlier phases. `build/size.txt` holds the size history.
- From phase 11: the debug GL tests print `missed update` warnings for
  `combobox`, `check` and `button`. Find out whether a `widget_update` call
  is missing or the checker is wrong, and fix it.
- From phase 15: the Odin guidemo ignores unknown options and exits 0 when a
  screenshot is not written; the D guidemo exits non-zero for both. Match it.
- From phase 15: screenshot pairs only cover each page's first state. Only
  guidemo links SDL3_image (file dialog preview).

## D Sources

- `../yvidtrim/yguilib/benchmarks/textbench/app.d`
- `../yvidtrim/yguilib/dub.json` (to build the D programs for comparison)

## Tasks

1. Port textbench: CPU time per frame, process memory from `/proc`, GL
   texture memory. It runs offscreen; vsync must be off.
2. Build size-optimized, stripped D versions of helloworld, guidemo and
   textbench (`ldc2 -Oz`, release, GC sections) in a scratch copy. Compare
   sizes and textbench results fairly: same SDL, offscreen, several runs.
3. Size pass on release builds: list the largest symbols of an unstripped
   build, look for `fmt`, type info, unused systems and repeated generic
   instances, and remove what is avoidable without changing behaviour.
4. Idle check: helloworld offscreen for 10 seconds uses no measurable CPU
   after startup.
5. `README.md`: requirements, make targets, a short example, offscreen
   testing, sizes and benchmark results with machine and date.
6. Complete `ARCHITECTURE.md` text: packages and import order, ownership,
   threads, loop phases, invariants, caveats. Brief, as `AGENTS.md` asks.
7. List postponed findings for `TODO.md`.

## Tests

- All existing tests stay green after the size pass.

## Verification

```bash
make check lines80
make test
make test-asan
make smoke smoke-asan
make debug asan release size
```

Pass: no compiler, vet or line-length reports; all tests pass; no leaks, bad
frees or ASan reports; no window appeared on the desktop.

Also: run the plan-level checks under "Final Verification" in
[odin-port](odin-port.md), except the user's manual check.
