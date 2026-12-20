// A settings dialog with path fields. Each "..." button opens the file
// dialog on top of the settings dialog; closing it returns to the settings
// dialog with its fields as they were. The settings dialog runs its own
// loop, so it can call `file_dialog` directly (dialogs stack).
// Run: make run-settings
package settings

import tui "../.."
import "core:fmt"

CMD_SETTINGS :: 100

// The "..." button of field i has id BROWSE_BASE + i.
BROWSE_BASE :: 200
FIELDS :: 3


WELCOME :: `Welcome to ovisiotui.

  F2      open the settings dialog
  Ctrl+C  quit

In the settings dialog, "..." opens a file dialog on top of it;
closing that returns to the settings with its fields unchanged.`

main :: proc() {
	context.allocator = tui.memcheck_begin()

	app: tui.App
	tui.app_init(&app)
	defer tui.app_destroy(&app)

	d := app.desktop
	tui.desktop_set_root(
		d,
		tui.new_pane("Settings demo", tui.new_label(WELCOME)),
	)
	tui.desktop_set_status(
		d,
		tui.new_status_bar({{"~F2~ Settings", .F2, CMD_SETTINGS}}),
	)

	for ev in tui.app_poll(&app) {
		free_all(context.temp_allocator)
		if ev.kind != .Activated {
			continue
		}
		if ev.id == CMD_SETTINGS {
			settings(&app)
		}
	}
}

settings :: proc(app: ^tui.App) {
	// Models are declared before the dialog so they outlive its widgets.
	starts := [FIELDS]string{".", "/tmp", "."}
	paths: [FIELDS]tui.Text_Model
	for &m, i in paths {
		tui.text_model_init(&m, starts[i])
	}
	defer {
		for &m in paths {
			tui.text_model_destroy(&m)
		}
	}

	grid := tui.new_grid(3)
	grid.gap_y = 1
	labels := [FIELDS]string{"~D~ata:", "~L~ogs:", "~C~ache:"}
	for i in 0 ..< FIELDS {
		input := tui.new_text_input(&paths[i])
		input.pref_width = 40
		tui.add(grid, tui.new_label(labels[i], input))
		tui.add(grid, input)
		tui.add(grid, tui.new_button("...", BROWSE_BASE + i))
	}

	dlg := tui.new_dialog("Settings", grid)
	defer tui.widget_destroy(dlg)
	tui.dialog_add_button(dlg, "~O~K", tui.ID_OK, true)
	tui.dialog_add_button(dlg, "~C~ancel", tui.ID_CANCEL)
	if !tui.app_show(app, dlg) {
		return
	}

	for !dlg.done {
		ev, ok := tui.app_poll(app)
		if !ok {
			tui.app_abort_modal(app, dlg)
			return
		}
		if ev.kind != .Activated ||
		   ev.id < BROWSE_BASE ||
		   ev.id >= BROWSE_BASE + FIELDS {
			continue
		}
		i := ev.id - BROWSE_BASE
		// Opens on top of the settings dialog; returns to it when closed.
		chosen, picked := tui.file_dialog(
			app,
			"Choose path",
			paths[i].text,
			false,
			"",
			"*",
			context.temp_allocator,
		)
		if picked {
			tui.text_model_set(&paths[i], chosen)
		}
	}
	if dlg.result != tui.ID_OK {
		return
	}
	tui.app_message_box(
		app,
		"Saved",
		fmt.tprintf(
			"data=%s\nlogs=%s\ncache=%s",
			paths[0].text,
			paths[1].text,
			paths[2].text,
		),
	)
}
