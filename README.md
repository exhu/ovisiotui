# ovisiotui

A Turbo Vision flavoured text-UI library for [Odin](https://odin-lang.org).
Pure Odin (POSIX termios + ANSI/xterm), no dependencies beyond `core:`.
A port of the D library *dvisiotui*.

* Dialogs with labels, text input, checkboxes, radio groups, list boxes,
  combo boxes (drop-down lists, optionally editable), text areas, progress
  bars, buttons, hot keys (`"~O~K"` markup, Alt+letter).
* **Pull, not callbacks**: widgets are bound to *models* (`Text_Model`,
  `Bool_Model`, `Choice_Model`, `List_Model`, `Progress_Model`,
  `Action_Model`). Every change bumps `model.version`; the application polls
  events and compares versions (`w := watch(&m)` … `changed(&w)`).
* One **event queue**: `app_poll` returns key / mouse / resize / timer events
  plus `.Activated` (button, list item, menu item, status item) and
  `.Dialog_Closed`.
* **Automatic layout**: `vbox` / `hbox` / `Grid` / `Spacer` with weights;
  dialogs size themselves and centre.
* Windows are **tiled panes** (`Pane`, `Split`: drag the seam with the
  mouse); only one **modal `Dialog`** at a time (with shadow). Drop-down
  menus are drawn as a transient overlay. A menu item can be `disabled`
  or `checked`; a checked item toggles a `Bool_Model` when chosen and shows
  a mark while on.
* Keyboard and mouse everywhere (click, double click, drag select, wheel,
  scroll bars, hot keys, Tab/arrows, F10 menu).
* **Themes**: `turbo_vision()` (default), `turbo_vision_ascii()` (7-bit
  frames), `monochrome()`, plus RGB themes `midnight()`, `gruvbox_dark()`,
  `catppuccin_mocha()`, `nord()`, `solarized_light()`, `amber_crt()`; or fill
  in your own `Theme` struct (styles + glyph sets). `theme_by_name` accepts
  `"turboVision"`, `"turbo-vision"`, `"Turbo Vision"`, ….
* **Optional JSON UI** (package `json_ui`): describe desktops, dialogs,
  layouts, widgets, models and symbolic command ids in JSON, wire models by
  name, and preview files live with `ui_preview`.
* **Memory-debug builds**: a tracking allocator that reports leaks and bad
  frees at exit, and an AddressSanitizer build.

## Example

```odin
package hello

import tui "shared:ovisiotui"
import "core:fmt"

main :: proc() {
	// Models first: they must outlive the widgets that show them.
	name: tui.Text_Model
	tui.text_model_init(&name, "Ada")
	defer tui.text_model_destroy(&name)
	loud: tui.Bool_Model

	app: tui.App
	tui.app_init(&app) // raw mode, alternate screen, mouse
	defer tui.app_destroy(&app)

	input := tui.new_text_input(&name)
	grid := tui.new_grid(2)
	tui.add(grid, tui.new_label("~N~ame:", input))
	tui.add(grid, input)
	tui.add(grid, tui.new_label(""))
	tui.add(grid, tui.new_checkbox("~L~oud", &loud))
	dlg := tui.new_dialog("Hello", grid)
	defer tui.widget_destroy(dlg) // whoever shows a dialog destroys it
	tui.dialog_add_button(dlg, "~O~K", tui.ID_OK, true)
	tui.dialog_add_button(dlg, "~C~ancel", tui.ID_CANCEL)

	if tui.app_run_modal(&app, dlg) == tui.ID_OK {
		msg := fmt.tprintf("%s%s", name.text, loud.value ? "!" : ".")
		tui.app_message_box(&app, "Result", msg)
	}
}
```

For non-blocking use, own the loop:

```odin
w := tui.watch(&name)
for ev in tui.app_poll(&app, 50) { // 50 ms: also yields .Timer events
	if ev.kind == .Activated && ev.id == MY_BUTTON { ... }
	if tui.changed(&w) { ... read name.text ... }
}
```

From JSON:

```odin
import ui "shared:ovisiotui/json_ui"

doc, err := ui.load_file("examples/json_app.json")
if msg, failed := err.?; failed {
	fmt.eprintln(msg) // e.g. `$.root.children[0].type: unknown widget ...`
	return
}
defer ui.destroy(doc) // runs after app_destroy: the doc owns the models

app: tui.App
tui.app_init(&app)
defer tui.app_destroy(&app)
ui.apply(doc, &app) // theme; root, menu and status move to the desktop

summary := ui.text_model(doc, "summary")
run_id, _ := ui.id(doc, "run")
```

To use the library, put this directory in a collection
(`odin build . -collection:shared=<parent dir>`) or import it by relative
path, as the examples do (`import tui "../.."`).

## Build / run

Requires a recent Odin compiler (developed with `dev-2026-12`). Everything
goes through the Makefile (`make help`):

    make                        # release builds of examples and tools → build/release
    make small                  # size-optimized (-o:size), stripped → build/small
    make test                   # test suite; fails on leaks and bad frees
    make check                  # odin check -vet -strict-style everything
    make run-hello_dialog       # form dialog with every control
    make run-checkboxes         # tiled panes, models pulled each frame
    make run-progress           # timer-driven progress bar
    make run-validation         # OK/Cancel form with validated fields, error lines
    make run-file_dialog        # file_dialog() open / save
    make run-editor ARGS=file   # menu, status bar, text area, find
    make run-theme_switcher     # runtime theme change incl. ASCII
    make run-json_app           # UI loaded from JSON + wired models
    make run-ui_preview ARGS=examples/json_app.json   # live JSON UI previewer

### Memory debugging

    make debug                  # → build/debug: -debug + tracking allocator
    make run-debug-editor       # quit the program: leak / bad-free report on stderr
    make asan                   # → build/asan: + -sanitize:address
    make run-asan-editor        # use after free / overflow caught at the access
    make test-debug test-asan   # the test suite in the same two modes

Each program starts with `context.allocator = tui.memcheck_begin()`. In a
build with `-define:OVISIOTUI_TRACK_MEMORY=true` this installs a
`mem.Tracking_Allocator`; at exit, after the terminal is restored, it prints
every leak (with the allocating source location of *your* code) and every
bad free, and exits with status 1 if there was a problem. Otherwise it is a
no-op.

## Layout of the source

| files | contents |
| --- | --- |
| `geometry.odin`, `color.odin`, `screen.odin` | rects, styles, clipping `Canvas`, diffing `Flusher` |
| `backend*.odin` | `Backend` proc table, ANSI/termios backend, `Test_Backend` |
| `keys.odin`, `events.odin` | key/mouse events, escape-sequence parser, `Event_Queue` |
| `models.odin` | versioned models, `Watch` |
| `theme.odin`, `frames.odin`, `themes_builtin.odin` | `Theme`, glyph sets, built-in themes |
| `widget.odin`, `layout.odin`, `pane.odin`, `desktop.odin` | `Widget` + variant union, `Context`, layout, `Pane`/`Dialog`/`Split`, `Desktop` |
| `w_*.odin` | the widgets |
| `app.odin`, `dialogs.odin` | `App` (loop, `app_run_modal`, message / input box), `file_dialog` |
| `memcheck.odin` | tracking-allocator helpers |
| `json_ui/` | optional JSON UI loader (`package json_ui`) |
| `examples/`, `tools/ui_preview/`, `tests/` | programs and the test suite |

Keys: Tab / Shift-Tab (or F6) and arrows move the focus; Enter = default
button; Esc cancels a dialog; Alt+letter activates a control; F10 opens the
menu; Ctrl-C copies a selection, otherwise quits.

Limits: POSIX terminals only (Linux / macOS); wide-character support is
basic; no undo in `Text_Area`.

## License

GNU General Public License v3.0; see [LICENSE](LICENSE).
