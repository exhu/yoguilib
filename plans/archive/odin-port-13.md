# Phase 13: Video

Part of [odin-port](odin-port.md).

## Goal

Video surfaces fed by a producer thread, independent of any decoder.

## In Scope

- Package `video` and the video widget component and system.

## Out of Scope

- Real decoders and audio. The guidemo transport bar (phase 15).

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

- From phase 02: `video/frame.odin`, YUV pipeline, video textures. From phase
  07: timers, input views. Does not depend on phases 08 to 12.

## D Sources

- `LIB/video/`: `clock.d`, `frame_queue.d`, `producer.d`
- `LIB/widgets/video_comp.d`, `internal/video_system.d`
- `../yvidtrim/documentation/video_playback_architecture.md`
- Tests: `LIB/render/video_test.d` parts not ported in phase 02

## Tasks

1. Frame queue: mutex and condition variables around a
   `core:container/queue` or fixed ring, with flush, seek serials and end of
   stream. Each frame is released exactly once through its proc, which may
   run on either thread.
2. Producer: thread over a `Frame_Source` proc table; stops and joins
   cleanly; wakes the UI through the message bus.
3. Media clock: pure code with injected time.
4. Stream and system: pops due frames on timers, one upload for several
   views, orientation, fit modes, transform, presented event.
5. `video` allocates with an allocator that is safe for use from two threads;
   state this in the package comment.

## Tests

- Port the tests of the listed files.
- Producer stress under ASan: start, seek, flush and stop in a loop.
- Also try `-sanitize:thread` once for the GL-free `video` tests and report
  the result; it does not become a target unless it is useful.

## Verification

```bash
make check lines80
make test
make test-asan
```

Pass: no compiler, vet or line-length reports; all tests pass; no leaks, bad
frees or ASan reports; no window appeared on the desktop.
