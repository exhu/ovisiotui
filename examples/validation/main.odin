// A dialog that validates its text fields. OK does not close it by itself:
// the dialog's loop checks every field first, shows the errors under the
// fields and moves the focus to the first invalid one.
// Run: make run-validation
package validation

import tui "../.."
import "core:fmt"
import "core:strings"

CMD_FORM :: 100

QUANTITY_MIN :: 1
QUANTITY_MAX :: 9

WELCOME :: `Welcome to ovisiotui.

  F2      open the form
  Ctrl+C  quit

OK closes the form only when every field is valid; otherwise an
error message is shown under each invalid field.`

// A validated text field: its value, its error message ("" when valid) and
// the input widget (owned by the dialog).
Field :: struct {
	value:    tui.Text_Model,
	error:    tui.Text_Model,
	input:    ^tui.Text_Input,
	edited:   tui.Watch,
	// Returns the error message for `text`, "" if it is valid.
	validate: proc(text: string) -> string,
}

main :: proc() {
	context.allocator = tui.memcheck_begin()

	app: tui.App
	tui.app_init(&app)
	defer tui.app_destroy(&app)

	d := app.desktop
	tui.desktop_set_root(
		d,
		tui.new_pane("Validation demo", tui.new_label(WELCOME)),
	)
	tui.desktop_set_status(
		d,
		tui.new_status_bar({{"~F2~ Form", .F2, CMD_FORM}}),
	)

	for ev in tui.app_poll(&app) {
		free_all(context.temp_allocator)
		if ev.kind == .Activated && ev.id == CMD_FORM {
			form(&app)
		}
	}
}

form :: proc(app: ^tui.App) {
	// Models are declared before the dialog so they outlive its widgets.
	name, quantity: Field
	field_init(&name, validate_name)
	defer field_destroy(&name)
	field_init(&quantity, validate_quantity)
	defer field_destroy(&quantity)
	fields := [?]^Field{&name, &quantity}

	grid := tui.new_grid(2)
	add_field(app, grid, "~N~ame:", &name)
	quantity_label := fmt.tprintf(
		"~Q~uantity (%d-%d):",
		QUANTITY_MIN,
		QUANTITY_MAX,
	)
	add_field(app, grid, quantity_label, &quantity)

	dlg := tui.new_dialog("Order", grid)
	defer tui.widget_destroy(dlg)
	// closes = false: OK only posts `Activated`; the loop below decides.
	tui.dialog_add_button(dlg, "~O~K", tui.ID_OK, true, false)
	tui.dialog_add_button(dlg, "~C~ancel", tui.ID_CANCEL)
	if !tui.app_show(app, dlg) {
		return
	}

	// Errors appear on the first OK; from then on they follow the edits.
	submitted := false
	for !dlg.done {
		ev, ok := tui.app_poll(app)
		if !ok {
			tui.app_abort_modal(app, dlg)
			return
		}
		if submitted {
			for f in fields {
				if tui.changed(&f.edited) {
					field_validate(f)
				}
			}
		}
		if ev.kind != .Activated || ev.id != tui.ID_OK {
			continue
		}
		submitted = true
		first_invalid: ^Field
		for f in fields {
			if !field_validate(f) && first_invalid == nil {
				first_invalid = f
			}
		}
		if first_invalid == nil {
			tui.app_close_dialog(app, tui.ID_OK)
		} else {
			tui.app_focus(app, first_invalid.input)
		}
	}
	if dlg.result != tui.ID_OK {
		return
	}
	tui.app_message_box(
		app,
		"Accepted",
		fmt.tprintf(
			"name=%s\nquantity=%s",
			strings.trim_space(name.value.text),
			strings.trim_space(quantity.value.text),
		),
	)
}

field_init :: proc(f: ^Field, validate: proc(text: string) -> string) {
	tui.text_model_init(&f.value)
	tui.text_model_init(&f.error)
	f.edited = tui.watch(&f.value)
	f.validate = validate
}

field_destroy :: proc(f: ^Field) {
	tui.text_model_destroy(&f.value)
	tui.text_model_destroy(&f.error)
}

// Update the field's error message; true if the field is valid.
field_validate :: proc(f: ^Field) -> bool {
	tui.text_model_set(&f.error, f.validate(f.value.text))
	return len(f.error.text) == 0
}

// Two grid rows: label and input, then the error message under the input.
// An empty message still takes its row, so the dialog keeps its size.
add_field :: proc(app: ^tui.App, grid: ^tui.Grid, label: string, f: ^Field) {
	f.input = tui.new_text_input(&f.value)
	f.input.pref_width = 36 // wider than any error message
	tui.add(grid, tui.new_label(label, f.input))
	tui.add(grid, f.input)

	error := tui.new_label(&f.error)
	error.plain = true
	error.has_style = true
	error.style = tui.app_theme(app).error
	tui.add(grid, tui.new_label(""))
	tui.add(grid, error)
}

validate_name :: proc(text: string) -> string {
	return len(strings.trim_space(text)) == 0 ? "Enter a name" : ""
}

validate_quantity :: proc(text: string) -> string {
	s := strings.trim_space(text)
	if len(s) == 0 {
		return "Enter a number"
	}
	// Digits only: strconv would also accept signs and prefixes ("0x5").
	n := 0
	for c in s {
		if c < '0' || c > '9' {
			return "Must be a positive whole number"
		}
		// Capped just above the maximum, so long input cannot overflow.
		n = min(n * 10 + int(c - '0'), QUANTITY_MAX + 1)
	}
	if n < QUANTITY_MIN || n > QUANTITY_MAX {
		return fmt.tprintf(
			"Must be between %d and %d",
			QUANTITY_MIN,
			QUANTITY_MAX,
		)
	}
	return ""
}
