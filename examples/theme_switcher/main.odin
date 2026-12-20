// Switch between the built-in themes (including ASCII-only) at runtime.
// Run: make run-theme_switcher
package theme_switcher

import tui "../.."

SHOW_DIALOG_ID :: 200
APPLY_ID :: 100

main :: proc() {
	context.allocator = tui.memcheck_begin()

	themes: [len(tui.BUILTIN_THEMES)]tui.Theme
	names: [len(tui.BUILTIN_THEMES)]string
	for make_theme, i in tui.BUILTIN_THEMES {
		themes[i] = make_theme()
		names[i] = themes[i].name
	}
	choice: tui.Choice_Model
	check := tui.Bool_Model {
		value = true,
	}
	text: tui.Text_Model
	tui.text_model_init(&text, "Type here")
	defer tui.text_model_destroy(&text)
	items: tui.List_Model
	tui.list_model_init(&items, {"one", "two", "three", "four"})
	defer tui.list_model_destroy(&items)
	prog: tui.Progress_Model
	tui.progress_model_init(&prog)
	defer tui.progress_model_destroy(&prog)
	tui.progress_model_set(&prog, 0.6)
	off_text: tui.Text_Model
	tui.text_model_init(&off_text, "Disabled")
	defer tui.text_model_destroy(&off_text)

	app: tui.App
	tui.app_init(&app)
	defer tui.app_destroy(&app)

	picker := tui.vbox(1)
	tui.add(picker, tui.new_label("Theme:"))
	tui.add(picker, tui.new_radio_group(names[:], &choice))

	sample := tui.vbox(1)
	tui.add(sample, tui.new_checkbox("A ~c~heckbox", &check))
	inp := tui.new_text_input(&text)
	tui.add(sample, tui.new_label("~I~nput:", inp))
	tui.add(sample, inp)
	tui.add(sample, tui.new_progress_bar(&prog))
	lb := tui.new_list_box(&items)
	lb.pref_height = 4
	tui.add(sample, lb)
	br := tui.hbox(2)
	tui.add(br, tui.new_button("~O~K", APPLY_ID))
	tui.add(br, tui.new_button("~C~ancel", 0))
	tui.add(sample, br)

	tui.add(sample, tui.new_label("Disabled:"))
	off_row := tui.hbox(2)
	off_check := tui.new_checkbox("Chec~k~box", &check)
	off_check.disabled = true
	tui.add(off_row, off_check)
	off_btn := tui.new_button("~O~K", 0)
	off_btn.disabled = true
	tui.add(off_row, off_btn)
	tui.add(sample, off_row)
	off_inp := tui.new_text_input(&off_text)
	off_inp.disabled = true
	tui.add(sample, off_inp)
	off_label := tui.new_label("Disabled label")
	off_label.disabled = true
	tui.add(sample, off_label)

	root := tui.new_split(
		true,
		tui.new_pane("Themes", picker),
		tui.new_pane("Preview", sample),
		0.35,
	)
	tui.desktop_set_root(app.desktop, root)
	tui.desktop_set_menu(
		app.desktop,
		tui.new_menu_bar(
			{
				{
					"~D~ialog",
					{
						{text = "~S~how dialog", id = SHOW_DIALOG_ID},
						tui.MENU_SEPARATOR,
						{text = "Disa~b~led item", id = 201, disabled = true},
						{
							text = "Disabled ~c~hecked",
							id = 202,
							disabled = true,
							checked = &check,
						},
					},
				},
				{
					"~V~iew",
					{
						{text = "~E~nabled item", id = 203},
						{text = "Disabled ite~m~", id = 204, disabled = true},
					},
				},
			},
		),
	)
	tui.desktop_set_status(
		app.desktop,
		tui.new_status_bar({{"~F10~ Menu", .None, 0}}),
	)

	w := tui.watch(&choice)
	for ev in tui.app_poll(&app) {
		if tui.changed(&w) {
			tui.app_set_theme(&app, themes[choice.selected])
		}
		if ev.kind == .Activated && ev.id == SHOW_DIALOG_ID {
			tui.app_message_box(
				&app,
				"Modal dialog",
				"Frames, shadows and buttons\nfollow the active theme.",
				{"~O~K", "~C~ancel"},
			)
		}
	}
}
