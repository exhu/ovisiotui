// Pull-based models: the summary pane re-reads the models whenever their
// version changes. Tiled panes, check boxes, a radio group and a list box;
// no callbacks anywhere.
// Run: make run-checkboxes
package checkboxes

import tui "../.."
import "core:fmt"
import "core:strings"

SIZES := [?]string{"small", "medium", "large"}

main :: proc() {
	context.allocator = tui.memcheck_begin()

	bold, italic: tui.Bool_Model
	under := tui.Bool_Model {
		value = true,
	}
	size := tui.Choice_Model {
		selected = 1,
	}
	fonts: tui.List_Model
	tui.list_model_init(
		&fonts,
		{"Courier", "Fixed", "Terminus", "Unifont", "Hack", "Iosevka"},
	)
	defer tui.list_model_destroy(&fonts)
	summary: tui.Text_Model
	tui.text_model_init(&summary)
	defer tui.text_model_destroy(&summary)

	app: tui.App
	tui.app_init(&app)
	defer tui.app_destroy(&app)

	left := tui.vbox(1)
	tui.add(left, tui.new_label("Style:"))
	tui.add(left, tui.new_checkbox("~B~old", &bold))
	tui.add(left, tui.new_checkbox("~I~talic", &italic))
	tui.add(left, tui.new_checkbox("~U~nderline", &under))
	tui.add(left, tui.new_label("Size:"))
	tui.add(
		left,
		tui.new_radio_group({"~S~mall", "M~e~dium", "~L~arge"}, &size),
	)

	fl := tui.new_list_box(&fonts)
	mid := tui.vbox(0)
	tui.add(mid, tui.new_label("~F~ont:", fl))
	tui.add(mid, fl, 1)

	top := tui.new_split(
		true,
		tui.new_pane("Options", left),
		tui.new_pane("Fonts", mid),
		0.5,
	)
	out := tui.new_pane(
		"Summary (pulled from models)",
		tui.new_label(&summary),
	)
	tui.desktop_set_root(app.desktop, tui.new_split(true, top, out, 0.65))
	tui.desktop_set_status(
		app.desktop,
		tui.new_status_bar({{"~Ctrl+C~ Quit", .None, 0}}),
	)

	// Watchers remember the last seen version of each model.
	watched := [?]tui.Watch {
		tui.watch(&bold),
		tui.watch(&italic),
		tui.watch(&under),
		tui.watch(&size),
		tui.watch(&fonts),
	}
	for {
		free_all(context.temp_allocator)
		dirty := false
		for &w in watched {
			dirty |= tui.changed(&w)
		}
		if dirty {
			st := make([dynamic]string, context.temp_allocator)
			if bold.value {
				append(&st, "bold")
			}
			if italic.value {
				append(&st, "italic")
			}
			if under.value {
				append(&st, "underline")
			}
			style := "plain"
			if len(st) > 0 {
				style = strings.join(st[:], ", ", context.temp_allocator)
			}
			tui.text_model_set(
				&summary,
				fmt.tprintf(
					"Font:  %s\nSize:  %s\nStyle: %s\n\n" +
					"Model versions:\n  bold=%d italic=%d\n  size=%d fonts=%d",
					tui.list_model_current(&fonts),
					SIZES[size.selected],
					style,
					bold.version,
					italic.version,
					size.version,
					fonts.version,
				),
			)
		}
		tui.app_poll(&app) or_break
	}
}
