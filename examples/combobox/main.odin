// Combo boxes: a read-only drop-down, editable ones (a text field with a
// drop-down list that fills it), and one inside a modal dialog. The summary
// line shows the current values.
// Run: make run-combobox
package combobox

import tui "../.."
import "core:fmt"

CMD_PICK :: 100

main :: proc() {
	context.allocator = tui.memcheck_begin()

	// Models are declared before the app so they outlive its widgets.
	colors: tui.List_Model
	tui.list_model_init(
		&colors,
		{
			"Red",
			"Green",
			"Blue",
			"Yellow",
			"Magenta",
			"Cyan",
			"Black",
			"White",
		},
	)
	defer tui.list_model_destroy(&colors)

	fonts: tui.List_Model
	tui.list_model_init(&fonts, {"Mono", "Serif", "Sans", "Script", "Display"})
	defer tui.list_model_destroy(&fonts)
	font_text: tui.Text_Model
	tui.text_model_init(&font_text, "Sans")
	defer tui.text_model_destroy(&font_text)

	searches: tui.List_Model
	tui.list_model_init(
		&searches,
		{"odin", "turbo vision", "tui", "combo box"},
	)
	defer tui.list_model_destroy(&searches)
	search_text: tui.Text_Model
	tui.text_model_init(&search_text, "")
	defer tui.text_model_destroy(&search_text)

	cities: tui.List_Model
	tui.list_model_init(
		&cities,
		{"Amsterdam", "Berlin", "Lisbon", "Oslo", "Riga"},
	)
	defer tui.list_model_destroy(&cities)

	summary: tui.Text_Model
	tui.text_model_init(&summary, "")
	defer tui.text_model_destroy(&summary)

	app: tui.App
	tui.app_init(&app)
	defer tui.app_destroy(&app)

	color_box := tui.new_combo_box(&colors)
	color_box.pref_width = 16

	font_box := tui.new_combo_box(&fonts)
	font_box.editable = true
	font_box.text = &font_text
	font_box.input.model = &font_text
	font_box.pref_width = 16

	search_box := tui.new_combo_box(&searches)
	search_box.editable = true
	search_box.text = &search_text
	search_box.input.model = &search_text
	search_box.pref_width = 16

	grid := tui.new_grid(2)
	grid.gap_y = 1
	tui.add(grid, tui.new_label("~C~olor:", color_box))
	tui.add(grid, color_box)
	tui.add(grid, tui.new_label("~F~ont:", font_box))
	tui.add(grid, font_box)
	tui.add(grid, tui.new_label("~S~earch:", search_box))
	tui.add(grid, search_box)
	tui.add(grid, tui.new_label("Current:"))
	tui.add(grid, tui.new_label(&summary))

	d := app.desktop
	tui.desktop_set_root(d, tui.new_pane("Combo boxes", grid))
	tui.desktop_set_status(
		d,
		tui.new_status_bar({{"~F2~ Pick city", .F2, CMD_PICK}}),
	)
	update_summary(&summary, &colors, &font_text, &search_text)

	for ev in tui.app_poll(&app) {
		free_all(context.temp_allocator)
		if ev.kind == .Activated && ev.id == CMD_PICK {
			pick_city(&app, &cities)
		}
		update_summary(&summary, &colors, &font_text, &search_text)
	}
}

// A dialog holding one combo box: its list opens on top of the dialog.
pick_city :: proc(app: ^tui.App, cities: ^tui.List_Model) {
	box := tui.new_combo_box(cities)
	box.pref_width = 18
	dlg := tui.new_dialog("Pick a city", box)
	defer tui.widget_destroy(dlg)
	tui.dialog_add_button(dlg, "~O~K", tui.ID_OK, true)
	tui.dialog_add_button(dlg, "~C~ancel", tui.ID_CANCEL)
	if tui.app_run_modal(app, dlg) == tui.ID_OK {
		tui.app_message_box(app, "City", tui.list_model_current(cities))
	}
}

// Show the current values; setting an unchanged text is a no-op.
update_summary :: proc(
	summary: ^tui.Text_Model,
	colors: ^tui.List_Model,
	font: ^tui.Text_Model,
	search: ^tui.Text_Model,
) {
	tui.text_model_set(
		summary,
		fmt.tprintf(
			"Color=%s  Font=%s  Search=%s",
			tui.list_model_current(colors),
			font.text,
			search.text,
		),
	)
}
