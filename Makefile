# yoguilib build driver: thin wrapper around `odin build` / `odin test`.
#
#   make                  debug builds of all programs (same as `make debug`):
#                         -debug and memory tracking
#   make release          builds optimized for size, stripped
#   make asan             debug + AddressSanitizer (use after free, overflow)
#   make test             run the tests offscreen (fails on leaks / bad frees)
#   make test-asan        the same with AddressSanitizer
#   make smoke            run each debug build offscreen for a few frames
#   make smoke-asan       the same with the asan builds
#   make <target>-<prog>  debug, release, asan, smoke, smoke-asan of one
#   make bench            run the text benchmark (release build) offscreen
#   make run-<prog>       build and run on the desktop; also run-debug-<prog>,
#                         run-asan-<prog>
#   make check            type-check everything with -vet -strict-style
#   make fmt / lines80    format with odinfmt / list lines over 80 columns
#   make size             release sizes against build/size.txt
#   make size-baseline    measure the flag variants and rewrite build/size.txt
#   make clean            remove the build outputs (keeps build/size.txt)
#
# Pass program arguments with ARGS=..., e.g. make run-helloworld ARGS=...
# Tests and smoke runs use SDL_VIDEO_DRIVER=offscreen whatever the environment
# says; only `make test SDL_VIDEO_DRIVER=...` changes it.

ODIN    ?= odin
ODINFMT ?= odinfmt
BUILD   ?= build

EXAMPLES := helloworld guidemo
BENCHMARKS := textbench
PROGRAMS := $(EXAMPLES) $(BENCHMARKS)

LIB_DIR  := yoguilib
TEST_DIR := tests
GL_DIR   := tests/gl

VET     := -vet -strict-style
# Where SDL3 and SDL3_ttf are, for an installation outside the linker's search path.
SDL_LINK := $(shell pkg-config --libs sdl3 sdl3-ttf 2>/dev/null)
LINK     := -extra-linker-flags:"$(SDL_LINK)"
# RELR packs the relocations of the position independent executable, which
# needs glibc 2.36 or newer to run.
# For more, at the cost of safety: make release SMALL='$(SMALL) ...' with
# -no-bounds-check -disable-assert, or -source-code-locations:none (crash
# messages lose file and line). See build/size.txt for what they gain.
SMALL   ?= -o:size \
	-extra-linker-flags:"-s -Wl,--gc-sections,-z,pack-relative-relocs \
	$(SDL_LINK)"
DEBUG   := -debug -define:YOGUILIB_TRACK_MEMORY=true $(LINK)
ASAN    := $(DEBUG) -sanitize:address
TESTS   := -build-mode:test -define:ODIN_TEST_FAIL_ON_BAD_MEMORY=true \
	-define:ODIN_TEST_FANCY=false $(LINK)
GLTESTS := $(TESTS) -define:ODIN_TEST_THREADS=1

# Only the make command line may choose another driver: an inherited
# environment value must not open windows on the desktop.
ifeq ($(origin SDL_VIDEO_DRIVER),command line)
VIDEO_DRIVER := $(SDL_VIDEO_DRIVER)
else
VIDEO_DRIVER := offscreen
endif
OFFSCREEN := SDL_VIDEO_DRIVER=$(VIDEO_DRIVER)
# LeakSanitizer reports what SDL and the GL driver keep; Odin leaks are found
# by the tracking allocator.
ASAN_ENV := ASAN_OPTIONS=detect_leaks=0

TEST_TIMEOUT  := timeout -k 5 120
BENCH_TIMEOUT := timeout -k 5 300
SMOKE_TIMEOUT := timeout -k 5 30
SMOKE_ARGS    := --quit-after 300

# The smoke run of a program; $(1) = environment, $(2) = binary,
# $(3) = directory for images.
SMOKE_RUN = $(1) $(SMOKE_TIMEOUT) $(2) $(SMOKE_ARGS)

# guidemo renders every page into <directory>/<page>.png and quits. An image
# which is not newer than the binary is from an earlier run and fails.
GUIDEMO_PAGES := layout textlabel button button_system tabcontrol \
	scrollbars virtlist knob simple_button canvas gamepad video \
	textedit popupmenu dialogs input_modes messagebox filedialog
define SMOKE_guidemo
@mkdir -p $(3)
@set -e; for page in $(GUIDEMO_PAGES); do \
	echo "$(2) --page $$page --screenshot $(3)/$$page.png"; \
	$(1) $(SMOKE_TIMEOUT) $(2) --page $$page \
		--screenshot $(3)/$$page.png; \
	test $(3)/$$page.png -nt $(2); \
done
endef

ODIN_FILES = $(shell find . -name '*.odin' -not -path './$(BUILD)/*')

.DEFAULT_GOAL := debug

.PHONY: all debug release asan test test-asan smoke smoke-asan bench check \
	fmt lines80 size size-baseline clean help

all: debug

help:
	@sed -n '/^$$/q;p' Makefile

debug: $(PROGRAMS:%=debug-%)
release: $(PROGRAMS:%=release-%)
asan: $(PROGRAMS:%=asan-%)
smoke: $(EXAMPLES:%=smoke-%)
smoke-asan: $(EXAMPLES:%=smoke-asan-%)

# $(1) = program name, $(2) = source directory
define PROGRAM_RULES
.PHONY: debug-$(1) release-$(1) asan-$(1) smoke-$(1) smoke-asan-$(1) \
	run-$(1) run-debug-$(1) run-asan-$(1)
debug-$(1):
	@mkdir -p $(BUILD)/debug
	$(ODIN) build $(2) $(VET) $(DEBUG) -out:$(BUILD)/debug/$(1)
release-$(1):
	@mkdir -p $(BUILD)/release
	$(ODIN) build $(2) $(VET) $(SMALL) -out:$(BUILD)/release/$(1)
asan-$(1):
	@mkdir -p $(BUILD)/asan
	$(ODIN) build $(2) $(VET) $(ASAN) -out:$(BUILD)/asan/$(1)
smoke-$(1): debug-$(1)
	$$(call $(if $(filter guidemo,$(1)),SMOKE_guidemo,SMOKE_RUN),\
$$(OFFSCREEN),$$(BUILD)/debug/$(1),$$(BUILD)/smoke)
smoke-asan-$(1): asan-$(1)
	$$(call $(if $(filter guidemo,$(1)),SMOKE_guidemo,SMOKE_RUN),\
$$(OFFSCREEN) $$(ASAN_ENV),$$(BUILD)/asan/$(1),$$(BUILD)/smoke/asan)
run-$(1): release-$(1)
	$(BUILD)/release/$(1) $(ARGS)
run-debug-$(1): debug-$(1)
	$(BUILD)/debug/$(1) $(ARGS)
run-asan-$(1): asan-$(1)
	$(ASAN_ENV) $(BUILD)/asan/$(1) $(ARGS)
endef

$(foreach p,$(EXAMPLES),$(eval $(call PROGRAM_RULES,$(p),examples/$(p))))
$(foreach p,$(BENCHMARKS),\
$(eval $(call PROGRAM_RULES,$(p),benchmarks/$(p))))

bench: release-textbench
	$(OFFSCREEN) $(BENCH_TIMEOUT) $(BUILD)/release/textbench $(ARGS)

# $(1) = source directory, $(2) = output, $(3) = odin flags, $(4) = run env
define RUN_TEST
$(ODIN) build $(1) $(VET) $(3) -out:$(BUILD)/test/$(2)
$(OFFSCREEN) $(4) $(TEST_TIMEOUT) $(BUILD)/test/$(2)
endef

test:
	@mkdir -p $(BUILD)/test
	$(call RUN_TEST,$(TEST_DIR),unit,$(TESTS))
	$(call RUN_TEST,$(GL_DIR),gl,$(GLTESTS))
	@set -e; for p in $(EXAMPLES); do \
		$(ODIN) build examples/$$p $(VET) $(TESTS) \
			-out:$(BUILD)/test/$$p; \
		$(OFFSCREEN) $(TEST_TIMEOUT) $(BUILD)/test/$$p; \
	done

test-asan:
	@mkdir -p $(BUILD)/test
	$(call RUN_TEST,$(TEST_DIR),unit-asan,$(TESTS) -debug \
		-sanitize:address,$(ASAN_ENV))
	$(call RUN_TEST,$(GL_DIR),gl-asan,$(GLTESTS) -debug \
		-sanitize:address,$(ASAN_ENV))
	@set -e; for p in $(EXAMPLES); do \
		$(ODIN) build examples/$$p $(VET) $(TESTS) -debug \
			-sanitize:address -out:$(BUILD)/test/$$p-asan; \
		$(OFFSCREEN) $(ASAN_ENV) $(TEST_TIMEOUT) $(BUILD)/test/$$p-asan; \
	done

check:
	$(ODIN) check $(LIB_DIR) -no-entry-point $(VET)
	$(ODIN) check $(LIB_DIR)/image_ext -no-entry-point $(VET)
	$(ODIN) check $(LIB_DIR)/commands -no-entry-point $(VET)
	$(ODIN) check $(LIB_DIR)/controls -no-entry-point $(VET)
	$(ODIN) check $(LIB_DIR)/utils -no-entry-point $(VET)
	$(ODIN) check $(TEST_DIR) -no-entry-point $(VET)
	$(ODIN) check $(GL_DIR) -no-entry-point $(VET)
	@for p in $(EXAMPLES); do \
		echo "$(ODIN) check examples/$$p $(VET)"; \
		$(ODIN) check examples/$$p $(VET) || exit 1; \
	done
	@for p in $(BENCHMARKS); do \
		echo "$(ODIN) check benchmarks/$$p $(VET)"; \
		$(ODIN) check benchmarks/$$p $(VET) || exit 1; \
	done

fmt:
	$(ODINFMT) -w -path:.

lines80:
	@! for f in $(ODIN_FILES); do \
		expand -t4 "$$f" | grep -n '.\{81,\}' | sed "s|^|$$f:|"; \
	done | grep .

# Lines of build/size.txt: <program> <variant> <bytes>; variant `release` is
# the baseline of `make size`.
size: release
	@for p in $(PROGRAMS); do \
		now=$$(stat -c %s $(BUILD)/release/$$p); \
		base=$$(awk -v p=$$p '$$1 == p && $$2 == "release" {print $$3}' \
			$(BUILD)/size.txt 2>/dev/null); \
		if [ -z "$$base" ]; then \
			echo "$$p release $$now" >> $(BUILD)/size.txt; \
			echo "$$p: $$now bytes (new baseline)"; \
		else \
			echo "$$p: $$now bytes, baseline $$base ($$((now - base)))"; \
		fi; \
	done

size-baseline:
	@mkdir -p $(BUILD)/size
	@: > $(BUILD)/size.txt
	@set -e; for d in $(EXAMPLES:%=examples/%) \
		$(BENCHMARKS:%=benchmarks/%); do \
		p=$${d##*/}; \
		for v in release:"" lto:"-lto:thin" \
			no-assert:"-disable-assert" \
			no-bounds:"-no-bounds-check" \
			no-locations:"-source-code-locations:none" \
			all:"-lto:thin -disable-assert -no-bounds-check"; do \
			name=$${v%%:*}; flags=$${v#*:}; \
			$(ODIN) build $$d $(VET) $(SMALL) $$flags \
				-out:$(BUILD)/size/$$p \
				&& size=$$(stat -c %s $(BUILD)/size/$$p) \
				|| size=failed; \
			echo "$$p $$name $$size" >> $(BUILD)/size.txt; \
		done; \
	done
	@cat $(BUILD)/size.txt

clean:
	@if [ -d $(BUILD) ]; then \
		find $(BUILD) -mindepth 1 -maxdepth 1 ! -name size.txt \
			-exec rm -rf {} +; \
	fi
