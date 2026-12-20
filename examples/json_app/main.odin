// Loads a full desktop UI and modal dialogs from JSON and wires pull-based
// versioned models.
// Run: make run-json_app [ARGS=path/to/ui.json]
package json_app

import tui "../.."
import ui "../../json_ui"
import "core:fmt"
import "core:os"
import "core:strings"

MODE_NAMES := [3]string{"Debug", "RelWithDebInfo", "Release"}

ui_path :: proc() -> string {
	if len(os.args) > 1 {
		return os.args[1]
	}
	if os.exists("examples/json_app.json") {
		return "examples/json_app.json"
	}
	// Next to the executable's directory (build/<variant>/../..).
	dir, _ := os.split_path(os.args[0])
	near := strings.concatenate(
		{dir, "/../../examples/json_app.json"},
		context.temp_allocator,
	)
	if os.exists(near) {
		return near
	}
	return "examples/json_app.json"
}

main :: proc() {
	context.allocator = tui.memcheck_begin()

	// Pre-bind one model in code to demonstrate hybrid wiring; all other
	// models are created from JSON defaults and retrieved by name.
	status_info: tui.Text_Model
	tui.text_model_init(&status_info, "Ready ")
	defer tui.text_model_destroy(&status_info)
	bindings := ui.Bindings {
		models = {{"statusInfo", &status_info}},
	}

	doc, err := ui.load_file(ui_path(), bindings)
	if err != nil {
		fmt.eprintln("json_app:", err.?)
		os.exit(1)
	}
	defer ui.destroy(doc)

	app: tui.App
	tui.app_init(&app)
	defer tui.app_destroy(&app)
	ui.apply(doc, &app)

	// Retrieve JSON-declared models by name.
	project := ui.text_model(doc, "project")
	mode := ui.choice_model(doc, "mode")
	run_tests := ui.bool_model(doc, "runTests")
	verbose := ui.bool_model(doc, "verbose")
	strip := ui.bool_model(doc, "strip")
	presets := ui.list_model(doc, "presets")
	progress := ui.progress_model(doc, "progress")
	summary := ui.text_model(doc, "summary")
	endpoint := ui.text_model(doc, "endpoint")
	token := ui.text_model(doc, "token")
	dry_run := ui.bool_model(doc, "dryRun")
	run_action := ui.action_model(doc, "runAction")

	cmd_run, _ := ui.id(doc, "run")
	cmd_reset, _ := ui.id(doc, "reset")
	cmd_settings, _ := ui.id(doc, "settings")
	cmd_preset, _ := ui.id(doc, "applyPreset")
	cmd_about, _ := ui.id(doc, "about")
	cmd_quit, _ := ui.id(doc, "quit")

	watched := [?]tui.Watch {
		tui.watch(project),
		tui.watch(mode),
		tui.watch(run_tests),
		tui.watch(verbose),
		tui.watch(strip),
		tui.watch(endpoint),
		tui.watch(token),
		tui.watch(dry_run),
		tui.watch(run_action),
	}

	apply_preset :: proc(
		idx: int,
		mode: ^tui.Choice_Model,
		tests, verbose, strip: ^tui.Bool_Model,
	) {
		// mode, tests, verbose, strip
		PRESETS :: [4]struct {
			mode:                  int,
			tests, verbose, strip: bool,
		} {
			{0, false, false, false}, // Fast Debug
			{1, true, false, false}, // Standard Dev
			{2, true, false, true}, // Release Build
			{2, false, false, true}, // Minimal Strip
		}
		if idx < 0 || idx >= len(PRESETS) {
			return
		}
		presets := PRESETS
		p := presets[idx]
		tui.choice_model_set(mode, p.mode)
		tui.bool_model_set(tests, p.tests)
		tui.bool_model_set(verbose, p.verbose)
		tui.bool_model_set(strip, p.strip)
	}

	running := false
	ev: tui.Event
	ok := true
	for ok {
		dirty := false
		for &w in watched {
			dirty |= tui.changed(&w)
		}
		if dirty {
			opts := make([dynamic]string, context.temp_allocator)
			if run_tests.value {
				append(&opts, "tests")
			}
			if verbose.value {
				append(&opts, "verbose")
			}
			if strip.value {
				append(&opts, "strip")
			}
			mname := "?"
			if mode.selected >= 0 && mode.selected < len(MODE_NAMES) {
				mname = MODE_NAMES[mode.selected]
			}
			opt_text := "none"
			if len(opts) > 0 {
				opt_text = strings.join(opts[:], ", ", context.temp_allocator)
			}
			tui.text_model_set(
				summary,
				fmt.tprintf(
					"Project:  %s\nMode:     %s\nOptions:  %s\n" +
					"Endpoint: %s\nToken:    %d chars (%s)\nRuns:     %d",
					project.text,
					mname,
					opt_text,
					endpoint.text,
					len(token.text),
					dry_run.value ? "dry-run" : "live",
					run_action.count,
				),
			)
		}

		if ev.kind == .Key && tui.key_is_char(ev.key, 'x', {.Alt}) {
			break
		}

		if ev.kind == .Timer && running {
			next := progress.value + 0.08
			if next >= 1 {
				tui.progress_model_set(progress, 1)
				tui.progress_model_set_label(progress, "Done!")
				running = false
				tui.text_model_set(&status_info, "Build finished ")
			} else {
				tui.progress_model_set(progress, next)
				tui.progress_model_set_label(progress, "")
			}
		}

		if ev.kind == .Activated {
			switch ev.id {
			case cmd_quit:
				ok = false
				continue
			case cmd_run:
				running = true
				tui.progress_model_set(progress, 0)
				tui.progress_model_set_label(progress, "")
				tui.text_model_set(&status_info, "Building... ")
			case cmd_reset:
				running = false
				tui.text_model_set(project, "ovisiotui-demo")
				apply_preset(1, mode, run_tests, verbose, strip)
				tui.list_model_set_selected(presets, 1)
				tui.progress_model_set(progress, 0)
				tui.progress_model_set_label(progress, "Idle")
				tui.text_model_set(&status_info, "Reset defaults ")
			case cmd_preset:
				apply_preset(presets.selected, mode, run_tests, verbose, strip)
				tui.text_model_set(
					&status_info,
					fmt.tprintf(
						"Preset: %s ",
						tui.list_model_current(presets),
					),
				)
			case cmd_settings:
				settings(&app, doc, endpoint, token, dry_run, &status_info)
			case cmd_about:
				if d, derr := ui.build_dialog(doc, "about"); derr == nil {
					tui.app_run_modal(&app, d)
					tui.widget_destroy(d)
				}
			}
		}

		free_all(context.temp_allocator)
		ev, ok = tui.app_poll(&app, running ? 80 : 250)
	}
}

// Open the named "settings" dialog on local copies of the models; they are
// written back only on OK.
settings :: proc(
	app: ^tui.App,
	doc: ^ui.Document,
	endpoint, token: ^tui.Text_Model,
	dry_run: ^tui.Bool_Model,
	status_info: ^tui.Text_Model,
) {
	ep, tk: tui.Text_Model
	tui.text_model_init(&ep, endpoint.text)
	defer tui.text_model_destroy(&ep)
	tui.text_model_init(&tk, token.text)
	defer tui.text_model_destroy(&tk)
	dr: tui.Bool_Model
	tui.bool_model_init(&dr, dry_run.value)

	d, err := ui.build_dialog(
		doc,
		"settings",
		{models = {{"endpoint", &ep}, {"token", &tk}, {"dryRun", &dr}}},
	)
	if err != nil {
		tui.app_message_box(app, "Error", err.?)
		return
	}
	defer tui.widget_destroy(d)
	if tui.app_run_modal(app, d) == tui.ID_OK {
		tui.text_model_set(endpoint, ep.text)
		tui.text_model_set(token, tk.text)
		tui.bool_model_set(dry_run, dr.value)
		tui.text_model_set(status_info, "Settings saved ")
	}
}
