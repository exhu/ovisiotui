// Timer-driven progress indicator: app_poll with a timeout returns `Timer`
// events, so we can animate.
// Run: make run-progress
package progress

import tui "../.."
import "core:fmt"

SPINNER := [4]rune{'|', '/', '-', '\\'}

START_ID :: 100
RESET_ID :: 101

main :: proc() {
	context.allocator = tui.memcheck_begin()

	prog: tui.Progress_Model
	tui.progress_model_init(&prog)
	defer tui.progress_model_destroy(&prog)
	status: tui.Text_Model
	tui.text_model_init(&status, "Idle")
	defer tui.text_model_destroy(&status)
	act_start: tui.Action_Model

	app: tui.App
	tui.app_init(&app)
	defer tui.app_destroy(&app)

	body := tui.vbox(1)
	tui.add(body, tui.new_label("Copying files..."))
	tui.add(body, tui.new_progress_bar(&prog))
	tui.add(body, tui.new_label(&status))
	row := tui.hbox(2)
	row.main_align = .Center
	start := tui.add(row, tui.new_button("~S~tart", START_ID))
	start.action = &act_start
	tui.add(row, tui.new_button("~R~eset", RESET_ID))
	tui.add(body, row)
	tui.desktop_set_root(app.desktop, tui.new_pane("Progress", body))
	tui.desktop_set_status(
		app.desktop,
		tui.new_status_bar({{"~Tab~ Next", .None, 0}}),
	)

	running := false
	tick := 0
	for {
		free_all(context.temp_allocator)
		ev := tui.app_poll(&app, running ? 40 : -1) or_break
		if ev.kind == .Activated {
			switch ev.id {
			case START_ID:
				running = true
				tui.progress_model_set(&prog, 0)
			case RESET_ID:
				running = false
				tui.progress_model_set(&prog, 0)
				tui.text_model_set(&status, "Idle")
			}
		}
		if running && ev.kind == .Timer {
			tui.progress_model_set(&prog, prog.value + 0.01)
			tui.text_model_set(
				&status,
				fmt.tprintf(
					"%c working... started %d time(s)",
					SPINNER[tick % 4],
					act_start.count,
				),
			)
			tick += 1
			if prog.value >= 1 {
				running = false
				tui.text_model_set(&status, "Done!")
				tui.app_message_box(&app, "Progress", "Finished.")
			}
		}
	}
}
