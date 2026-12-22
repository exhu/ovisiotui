# ovisiotui build driver: thin wrapper around `odin build` / `odin test`.
#
#   make                  release builds of all examples and tools
#   make test             run the test suite (fails on leaks / bad frees)
#   make debug            -debug + tracking allocator (leak report at exit)
#   make asan             debug + AddressSanitizer (use after free, overflow)
#   make small            release builds optimized for size, stripped
#   make run-<prog>       build and run; also run-debug-<prog>, run-asan-<prog>,
#                         run-small-<prog>
#   make check            type-check everything with -vet -strict-style
#   make fmt / lines80    format with odinfmt / list lines over 80 columns
#
# Pass program arguments with ARGS=..., e.g. make run-editor ARGS=README.md

ODIN    ?= odin
ODINFMT ?= odinfmt
BUILD   ?= build

EXAMPLES := hello_dialog checkboxes progress file_dialog editor settings combobox \
	theme_switcher json_app validation
TOOLS    := ui_preview
PROGRAMS := $(EXAMPLES) $(TOOLS)

VET     := -vet -strict-style
RELEASE := -o:speed
# Size-optimized release; -s strips symbols at link time. For a few percent
# more, at the cost of safety: make small SMALL="$(SMALL) -no-bounds-check
# -disable-assert"
SMALL   ?= -o:size -extra-linker-flags:-s
DEBUG   := -debug -define:OVISIOTUI_TRACK_MEMORY=true
ASAN    := $(DEBUG) -sanitize:address
TESTS   := -define:ODIN_TEST_FAIL_ON_BAD_MEMORY=true

ODIN_FILES = $(shell find . -name '*.odin' -not -path './$(BUILD)/*')

.PHONY: all release debug asan small test test-debug test-asan check fmt lines80 \
	clean help

all: release

help:
	@sed -n '1,13p' Makefile

release: $(PROGRAMS)
debug: $(PROGRAMS:%=debug-%)
asan: $(PROGRAMS:%=asan-%)
small: $(PROGRAMS:%=small-%)

# $(1) = program name, $(2) = source directory
define PROGRAM_RULES
.PHONY: $(1) debug-$(1) asan-$(1) small-$(1) run-$(1) run-debug-$(1) \
	run-asan-$(1) run-small-$(1)
$(1):
	@mkdir -p $(BUILD)/release
	$(ODIN) build $(2) $(VET) $(RELEASE) -out:$(BUILD)/release/$(1)
debug-$(1):
	@mkdir -p $(BUILD)/debug
	$(ODIN) build $(2) $(VET) $(DEBUG) -out:$(BUILD)/debug/$(1)
asan-$(1):
	@mkdir -p $(BUILD)/asan
	$(ODIN) build $(2) $(VET) $(ASAN) -out:$(BUILD)/asan/$(1)
small-$(1):
	@mkdir -p $(BUILD)/small
	$(ODIN) build $(2) $(VET) $(SMALL) -out:$(BUILD)/small/$(1)
run-$(1): $(1)
	$(BUILD)/release/$(1) $(ARGS)
run-debug-$(1): debug-$(1)
	$(BUILD)/debug/$(1) $(ARGS)
run-asan-$(1): asan-$(1)
	$(BUILD)/asan/$(1) $(ARGS)
run-small-$(1): small-$(1)
	$(BUILD)/small/$(1) $(ARGS)
endef

$(foreach p,$(EXAMPLES),$(eval $(call PROGRAM_RULES,$(p),examples/$(p))))
$(foreach p,$(TOOLS),$(eval $(call PROGRAM_RULES,$(p),tools/$(p))))

test:
	@mkdir -p $(BUILD)/test
	$(ODIN) test tests $(VET) $(TESTS) -out:$(BUILD)/test/tests

test-debug:
	@mkdir -p $(BUILD)/test
	$(ODIN) test tests $(VET) $(TESTS) -debug -out:$(BUILD)/test/tests-debug

test-asan:
	@mkdir -p $(BUILD)/test
	$(ODIN) test tests $(VET) $(TESTS) -debug -sanitize:address \
		-out:$(BUILD)/test/tests-asan

check:
	$(ODIN) check . -no-entry-point $(VET)
	$(ODIN) check json_ui -no-entry-point $(VET)
	$(ODIN) check tests -no-entry-point $(VET)
	@for p in $(EXAMPLES); do \
		echo "$(ODIN) check examples/$$p $(VET)"; \
		$(ODIN) check examples/$$p $(VET) || exit 1; \
	done
	@for p in $(TOOLS); do \
		echo "$(ODIN) check tools/$$p $(VET)"; \
		$(ODIN) check tools/$$p $(VET) || exit 1; \
	done

fmt:
	$(ODINFMT) -w -path:.

lines80:
	@for f in $(ODIN_FILES); do \
		expand -t4 "$$f" | grep -n '.\{81,\}' | sed "s|^|$$f:|"; \
	done; true

clean:
	rm -rf $(BUILD)
