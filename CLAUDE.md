# CLAUDE.md

Guidance for Claude Code (and humans) working in this repository.

ovisiotui is a Turbo Vision style TUI library in Odin, ported from the D
library dvisiotui (`../dvisiotui`; read its sources when porting behaviour).
The repository root is the library package `ovisiotui`. `json_ui/` is the
optional JSON loader package. `examples/<name>/`, `tools/ui_preview/` and
`tests/` are their own packages that import the library by relative path
(`import tui "../.."`, `import ui "../../json_ui"`; tests use `".."`).

License: GPLv3 (see LICENSE). If a license is mentioned anywhere, it must
say GPLv3.

## Commands

- `make check`: `odin check` with `-vet -strict-style` for the library,
  `json_ui`, tests, every example and tool. Run it before committing.
- `make test`: the test suite. `-define:ODIN_TEST_FAIL_ON_BAD_MEMORY=true`
  makes leaks and bad frees fail it. `make test-asan` runs it under
  AddressSanitizer.
- `make` / `make debug` / `make asan` / `make small`: release (`-o:speed`) /
  tracking-allocator / ASan / size-optimized (`-o:size`, stripped; flags in
  `SMALL`) builds of all programs into `build/{release,debug,asan,small}/`.
- `make run-<prog>`, `make run-debug-<prog>`, `make run-asan-<prog>`,
  `make run-small-<prog>`, with `ARGS=...` for program arguments.
- `make fmt` runs `odinfmt -w` (config in `odinfmt.json`). Then run
  `make lines80`, which lists lines over 80 columns (tabs = 4). odinfmt does
  not always keep within 80, so fix those lines by hand, usually by
  introducing a local variable or by replacing a long ternary with
  `if`/`else`.
- One test: `odin test tests -define:ODIN_TEST_NAMES=ovisiotui_tests.<name>`.

Interactive programs need a TTY. To smoke-test one headlessly with the leak
report:

    (sleep 0.5; printf '\x1bOR'; sleep 0.3; printf '\x03') |
        script -qfec build/asan/editor /dev/null | grep -a memcheck

## Code style

- Tabs for indentation, width 4, 80 columns preferred (`.editorconfig`).
- Odin naming: `Ada_Case` types, `snake_case` procs, fields and locals,
  `SCREAMING_CASE` constants, `.Enum_Value`.
- Procs are prefixed by the type they act on (`text_model_set`,
  `desktop_set_root`). Overload sets are used where natural (`add`,
  `new_label`, `st`).
- Zero is the default: flags are `hidden` and `disabled`, not `visible` and
  `enabled`. Prefer zero-initialised structs plus `*_init` for models.
- Errors are values: `(T, bool)` or `json_ui.Error` (a `Maybe(string)`,
  `"path: message"`, temp allocated). There are no panics for user errors.
- A deferred assignment to a named result does **not** reach the caller
  (this caused a use-after-free once). On error paths, return explicitly
  and destroy local objects in a `defer if err != nil`.

## Architecture

- **Render pipeline**: `app_draw` arranges the desktop (twice, because
  dialog size depends on content), draws into a `Canvas` (cell grid with
  clip stack), and `Flusher` diffs it against the previous frame and writes
  minimal ANSI (true colour, else 256/16 colours).
- **Events**: the backend gives raw bytes to `Input_Parser`, which produces
  `Event`s. These pass through `process` (double click, Ctrl-C fallback) and
  `desktop_dispatch` (menu, modal, focus, hotkeys, mouse capture). The
  library posts `.Activated` / `.Dialog_Closed` / `.Quit` into the single
  `Event_Queue`. `app_poll` returns events one by one and redraws when idle.
- **Models** (`models.odin`) are plain structs with a `version` that
  setters bump only on a real change. The app compares versions with
  `Watch`. Widgets hold `^Model` pointers. Widgets whose model is optional
  embed an `own_model` used when none is given.
- **Widgets** use the base struct + variant union pattern (like
  `core:odin/ast`). Each concrete type starts with `using widget: Widget`,
  and `Widget.variant: Widget_Variant` holds the concrete pointer.
  `new_widget(T)` allocates and links it. Behaviour is in `switch v in
  w.variant` dispatchers in `widget.odin`: `widget_destroy`,
  `widget_children`, `widget_measure`, `widget_arrange`, `widget_draw`,
  `widget_focusable`, `widget_hotkey`, `widget_hot_activate`,
  `widget_handle`, `widget_handle_mouse`, `widget_hit`.
- **Desktop** = tiled `root` (a `Pane` or a tree of `Split`s) + optional
  `Menu_Bar` + `Status_Bar` + at most one modal `Dialog`. The menu
  drop-down is an overlay drawn last.
- **Backend**: a small proc table (`backend.odin`). `ansi_backend` is the
  real terminal (termios raw mode, alternate screen, SGR mouse, SIGWINCH);
  `test_backend` is headless, for tests.
- **App scratch**: the App has its own arena, installed as
  `context.temp_allocator` during `app_draw` and event processing, so the
  library never frees the user's temp allocations. Users call
  `free_all(context.temp_allocator)` in their own loop.

## Ownership and allocators (important)

- Constructors (`new_*`) allocate with `context.allocator` (or an explicit
  `allocator` argument) and store it in the widget. `widget_destroy` frees
  the subtree with that allocator.
- Containers own their children (`Box`, `Grid`, `Pane`, `Split`, `Dialog`).
  `pane_set_child`, `desktop_set_root/menu/status` destroy the previous
  widget. Use `desktop_take_*`, `pane_take_child` or `split_take_children`
  to detach a widget without destroying it.
- The Desktop owns root, menu and status, but **not** the modal dialog: the
  code that shows a dialog destroys it after it closed (`defer
  tui.widget_destroy(dlg)`). `app_run_modal` handles quit by closing the
  dialog and re-posting `Quit`. Custom modal loops must call
  `app_abort_modal` when `app_poll` returns false.
- Widgets clone the strings passed to them. Models clone and free their
  strings. Models and `Label.target` are references: models must outlive
  their widgets, so declare models *before* `app` (defers run in reverse
  order).
- `json_ui.Document` owns the models it created (not the bound ones) and its
  widgets until `apply` moves root/menu/status to the desktop. It keeps a
  standalone `dialog`. `build_dialog` results belong to the caller. Destroy
  the document after the App (declare it first).
- Allocating library procs take `loc := #caller_location` and pass it on, so
  leak reports point at user code. Keep doing this for new allocating
  procs.

## Memory debugging

- `memcheck.odin`: `TRACK_MEMORY :: #config(OVISIOTUI_TRACK_MEMORY, false)`.
  Programs start with `context.allocator = tui.memcheck_begin()`
  (`deferred_out` prints the report at exit and exits 1 on leaks or bad
  frees; bad frees are recorded, not panicked on, so the terminal is
  restored first). It is a no-op unless built with `make debug` / `asan`.
- Every example and tool must report `memcheck: no leaks, no bad frees`
  under `make debug` and stay silent under `make asan`, including after
  dialogs, reloads and quitting from inside a modal.

## Tests

`tests/` (package `ovisiotui_tests`): `core_test.odin` (geometry, canvas,
parser, models, themes), `ui_test.odin` (headless UI scenarios),
`json_test.odin` (JSON loader). The pattern is: `Harness` (a `Test_Backend`
plus an `App`), `test_backend_feed(&h.be, "\x1b[B")` to inject input,
`pump(&h.app)` to process until idle (returns the events), then
`screen_text` / model values / `saw(evs, .Activated, id)` to assert. Every
test frees everything it allocates (the runner tracks memory). The JSON
example-file test reads `examples/*.json` relative to the repository root.

## Adding things

- **A widget**: create `w_<name>.odin` with the struct (`using widget:
  Widget` first), `new_<name>` (use `new_widget`), and measure, draw and
  handle procs. Add it to `Widget_Variant` and to every dispatcher in
  `widget.odin` that applies (at least destroy, measure, draw; children if
  it is a container). Add it to `json_ui/builder.odin` (`build_widget`) if
  it should be available from JSON. Add a headless test.
- **An example**: `examples/<name>/main.odin` with `package <name>`,
  `context.allocator = tui.memcheck_begin()` first, models declared before
  the App. Add `<name>` to `EXAMPLES` in the Makefile (tools go in `TOOLS`
  under `tools/<name>/`).
- **A theme**: a proc returning `Theme` in `themes_builtin.odin`, added to
  `BUILTIN_THEMES` (which `theme_by_name` searches).

## Workflow notes

- Commit only with the user's permission; never push; no Claude
  attribution in commit messages.
- After changes: `make fmt && make lines80 && make check && make test`,
  then `make debug asan` and smoke-run the affected programs.
