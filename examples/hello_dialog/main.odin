// A form dialog with inputs, a radio group, check boxes, hotkeys and buttons.
// Run: make run-hello_dialog
package hello_dialog

import tui "../.."
import "core:fmt"

CMD_FORM :: 100
CMD_QUIT :: 101
CMD_ABOUT :: 102

WELCOME :: `Welcome to ovisiotui.

  F10 / Alt+F  open the menu
  Tab          move between controls
  Alt+letter   jump to a control (highlighted)
  Mouse        click anything
  Ctrl+C       quit`

main :: proc() {
	context.allocator = tui.memcheck_begin()

	app: tui.App
	tui.app_init(&app)
	defer tui.app_destroy(&app)

	d := app.desktop
	tui.desktop_set_root(
		d,
		tui.new_pane("ovisiotui demo", tui.new_label(WELCOME)),
	)
	tui.desktop_set_menu(
		d,
		tui.new_menu_bar(
			{
				{
					"~F~ile",
					{
						{text = "~F~orm...", id = CMD_FORM, shortcut = "F3"},
						tui.MENU_SEPARATOR,
						{text = "E~x~it", id = CMD_QUIT, shortcut = "Alt+X"},
					},
				},
				{"~H~elp", {{text = "~A~bout", id = CMD_ABOUT}}},
			},
		),
	)
	tui.desktop_set_status(
		d,
		tui.new_status_bar(
			{{"~F3~ Form", .F3, CMD_FORM}, {"~F10~ Menu", .None, 0}},
		),
	)

	for ev in tui.app_poll(&app) {
		free_all(context.temp_allocator)
		if ev.kind == .Key && tui.key_is_char(ev.key, 'x', {.Alt}) {
			break
		}
		if ev.kind != .Activated {
			continue
		}
		switch ev.id {
		case CMD_QUIT:
			return
		case CMD_ABOUT:
			tui.app_message_box(
				&app,
				"About",
				"ovisiotui - Turbo Vision flavoured\nTUI library for Odin.",
			)
		case CMD_FORM:
			form(&app)
		}
	}
}

form :: proc(app: ^tui.App) {
	// Models are plain values; the dialog never calls back into our code.
	name, pass: tui.Text_Model
	tui.text_model_init(&name, "Ada")
	defer tui.text_model_destroy(&name)
	tui.text_model_init(&pass)
	defer tui.text_model_destroy(&pass)
	level := tui.Choice_Model {
		selected = 1,
	}
	logging := tui.Bool_Model {
		value = true,
	}
	color: tui.Bool_Model

	name_in := tui.new_text_input(&name)
	pass_in := tui.new_text_input(&pass)
	pass_in.password = true
	grid := tui.new_grid(2)
	grid.gap_y = 1
	tui.add(grid, tui.new_label("~N~ame:", name_in))
	tui.add(grid, name_in)
	tui.add(grid, tui.new_label("~P~assword:", pass_in))
	tui.add(grid, pass_in)
	tui.add(grid, tui.new_label("Level:"))
	tui.add(grid, tui.new_radio_group({"~L~ow", "~M~edium", "~H~igh"}, &level))
	tui.add(grid, tui.new_label("Options:"))
	opts := tui.vbox(0)
	tui.add(opts, tui.new_checkbox("Enable lo~g~ging", &logging))
	tui.add(opts, tui.new_checkbox("Use ~c~olour", &color))
	tui.add(grid, opts)

	dlg := tui.new_dialog("Settings", grid)
	defer tui.widget_destroy(dlg)
	tui.dialog_add_button(dlg, "~O~K", tui.ID_OK, true)
	tui.dialog_add_button(dlg, "~C~ancel", tui.ID_CANCEL)
	if tui.app_run_modal(app, dlg) == tui.ID_OK {
		tui.app_message_box(
			app,
			"Result",
			fmt.tprintf(
				"name=%s  password=%d chars\nlevel=%d  logging=%v  colour=%v",
				name.text,
				len(pass.text),
				level.selected,
				logging.value,
				color.value,
			),
		)
	}
}
