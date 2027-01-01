# Phase 03: Text Rendering

Part of [odin-port](odin-port.md).

## Goal

Text drawing and measuring with the D glyph atlas, run cache and batching.

## In Scope

- Fonts, font manager, system fallback fonts, glyph atlas, run cache, batch.
- Renderer text procs.

## Out of Scope

- Wrapping, ellipsis and label layout (phase 06), canvas text (phase 04).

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

- From phase 02: `Renderer`, `renderer_flush` hook, pipelines, GL state.
- `vendor:sdl3/ttf` exposes `TextData.ops` and `CopyOperation`, so the glyph
  quads can be read without C. This is SDL_ttf-internal data: keep the access
  in one file.

## D Sources

- `LIB/render/font.d`
- `LIB/render/internal/`: `font_manager.d`, `system_fonts.d`,
  `glyph_atlas.d`, `text_cache.d`, `text_batch.d`
- `../yvidtrim/yguilib/yguilib-clibs/yguilib_sdl3_ttf.c` (layout engine, quad
  extraction with the fallback font ascent fix) and `yguilib_fontconfig.c`

## Tasks

1. `font.odin`: load from memory and file with face index, scale, outline,
   fallback fonts, `ensure_coverage`. Embedded font data must stay alive.
2. `fontconfig.odin`: declare only the needed types and proc pointers; load
   `libfontconfig.so.1` with `sdl3.LoadObject` on first use. If it is
   missing, no fallback is found; log once. Keep the C code's checks that the
   match has the character, is scalable and is not a color font.
3. `glyph_atlas.odin`: one RGBA8 page growing from 512 to 4096, generation
   counter, flush before reset.
4. `text_cache.odin`: pooled glyph spans with compaction and LRU 2048. Use
   `core:container/lru` only if it can evict without per-entry allocations;
   otherwise port the D structure. Look up by font, size and text without
   allocating on a hit.
5. `text_batch.odin`: indexed quads with vertex color; flush on the same
   conditions as in D (including 2048 quads).
6. Renderer procs: draw and measure by font or font name, register fonts,
   clear cache. Strings are passed with length, not as `cstring` copies.

## Tests

- Port tests of measuring, cache hits and eviction, atlas growth and reset,
  batching order with shapes between texts, scaling, outline, colors.
- Fallback with `TestCjkSubset.otf` through a fake finder; real fontconfig is
  checked only for not crashing.

## Verification

```bash
make check lines80
make test
make test-asan
```

Pass: no compiler, vet or line-length reports; all tests pass; no leaks, bad
frees or ASan reports; no window appeared on the desktop.
