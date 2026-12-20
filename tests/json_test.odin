package ovisiotui_tests

// JSON UI loader tests.

import tui ".."
import ui "../json_ui"
import "core:os"
import "core:strings"
import "core:testing"

DIALOG_JSON :: `{
  "type": "dialog",
  "title": "Test",
  "theme": "midnight",
  "content": {
    "type": "grid",
    "cols": 2,
    "children": [
      { "type": "label", "text": "~N~ame:", "target": "nameIn" },
      { "type": "textinput", "name": "nameIn", "model": "name",
        "text": "IgnoredBecausePrebound" },
      { "type": "label", "text": "Echo:" },
      { "type": "label", "model": "name" }
    ]
  },
  "buttons": [
    { "label": "~S~ave", "id": "save", "default": true, "action": "saveAct" },
    { "label": "~C~ancel", "id": "cancel" }
  ]
}`

@(test)
test_json_bindings :: proc(t: ^testing.T) {
	pre: tui.Text_Model
	tui.text_model_init(&pre, "Prebound")
	defer tui.text_model_destroy(&pre)

	doc, err := ui.parse(
		DIALOG_JSON,
		{models = {{"name", &pre}}, ids = {{"save", 250}}},
	)
	testing.expect_value(t, err, nil)
	defer ui.destroy(doc)

	testing.expect_value(t, doc.kind, ui.Kind.Dialog)
	testing.expect(t, doc.dialog != nil)
	theme, has_theme := doc.theme.?
	testing.expect(t, has_theme && theme.name == "Midnight")
	testing.expect_value(t, ui.text_model(doc, "name"), &pre)
	testing.expect_value(t, pre.text, "Prebound")
	testing.expect(t, ui.action_model(doc, "saveAct") != nil)
	save, _ := ui.id(doc, "save")
	testing.expect_value(t, save, 250)
	testing.expect_value(t, ui.id_name(doc, 250), "save")
	cancel, _ := ui.id(doc, "cancel")
	testing.expect_value(t, cancel, tui.ID_CANCEL)
	input := ui.widget_as(doc, "nameIn", tui.Text_Input)
	testing.expect(t, input != nil && input.model == &pre)
	testing.expect(t, ui.widget_as(doc, "nameIn", tui.Label) == nil)
}

@(test)
test_json_errors :: proc(t: ^testing.T) {
	BAD :: [?]string {
		"{ bad", // invalid JSON
		`{"type":"bogus"}`, // unknown widget type
		`{"type":"grid"}`, // missing grid cols
		`{"type":"vbox","children":[
			{"type":"label","text":"~A~","target":"missing"}]}`,
		`{"type":"vbox","children":[
			{"type":"textinput","model":"shared"},
			{"type":"checkbox","label":"X","model":"shared"}]}`,
		`{"type":"vbox","children":[
			{"type":"label","name":"dup","text":"a"},
			{"type":"label","name":"dup","text":"b"}]}`,
		// A failure deep inside a built subtree must not leak.
		`{"type":"vbox","children":[
			{"type":"pane","child":{"type":"hbox","children":[
				{"type":"button","label":"~O~K"},
				{"type":"split","children":[{"type":"label"}]}]}}]}`,
		`{"type":"dialog","buttons":[{"label":"x","id":true}]}`,
		`{"root":{"type":"label"},"focus":"nowhere"}`,
		`{"root":{"type":"label"},"dialogs":{"d":{"type":"pane"}}}`,
	}
	bad := BAD
	for src in bad {
		doc, err := ui.parse(src)
		msg, failed := err.?
		testing.expectf(t, failed && doc == nil, "accepted: %s", src)
		testing.expectf(t, strings.contains(msg, ":"), "message: %q", msg)
	}
	_, err := ui.parse(`{"type":"bogus"}`)
	testing.expect_value(t, err.?, `$.type: unknown widget type "bogus"`)
}

DESKTOP_JSON :: `{
  "type": "desktop",
  "ids": { "run": 200, "quit": 201 },
  "menu": [
    { "title": "~F~ile", "items": [
      { "text": "~R~un", "id": "run", "shortcut": "F2" },
      "---",
      { "text": "E~x~it", "id": "quit" }
    ] }
  ],
  "status": {
    "items": [ { "text": "~F2~ Run", "key": "f2", "id": "run" } ],
    "info": "statusInfo"
  },
  "root": {
    "type": "split",
    "orientation": "horizontal",
    "ratio": 0.55,
    "children": [
      {
        "type": "pane",
        "title": "Form",
        "child": {
          "type": "vbox",
          "gap": 1,
          "children": [
            {
              "type": "grid",
              "cols": 2,
              "children": [
                { "type": "label", "text": "~N~ame:", "target": "nameIn" },
                { "type": "textinput", "name": "nameIn", "model": "name" },
                { "type": "label", "text": "Opt:" },
                { "type": "checkbox", "label": "~E~nabled",
                  "model": "flag", "value": false }
              ]
            },
            { "type": "radio", "model": "mode", "selected": 0,
              "items": ["~F~ast", "~S~low"] },
            { "type": "progress", "model": "prog", "value": 0.5 }
          ]
        }
      },
      {
        "type": "pane",
        "title": "Items",
        "child": {
          "type": "listbox",
          "name": "list",
          "model": "items",
          "id": "pick",
          "items": ["alpha", "beta", "gamma"]
        }
      }
    ]
  },
  "focus": "list",
  "dialogs": {
    "confirm": {
      "type": "dialog",
      "title": "Confirm",
      "content": { "type": "label", "model": "name" },
      "buttons": [
        { "label": "~O~K", "id": "ok", "default": true },
        { "label": "~C~ancel", "id": "cancel" }
      ]
    }
  }
}`

@(test)
test_json_desktop :: proc(t: ^testing.T) {
	pre: tui.Text_Model
	tui.text_model_init(&pre, "Ada")
	defer tui.text_model_destroy(&pre)
	doc, err := ui.parse(DESKTOP_JSON, {models = {{"name", &pre}}})
	testing.expect_value(t, err, nil)
	defer ui.destroy(doc)

	h: Harness
	harness_init(&h, 80, 24)
	defer harness_destroy(&h)
	app := &h.app

	ui.apply(doc, app)
	tui.text_model_set(ui.text_model(doc, "statusInfo"), "OK")
	tui.app_draw(app)
	s := screen_text(app)
	testing.expect(t, strings.contains(s, "Form"), s)
	testing.expect(t, strings.contains(s, "Items"))
	testing.expect(t, strings.contains(s, "50%"))
	testing.expect(t, strings.contains(s, "alpha"))
	testing.expect(t, strings.contains(s, "Ada"))

	// Focus starts on the list; Down moves the selection in its model.
	tui.test_backend_feed(&h.be, "\x1b[B")
	pump(app)
	testing.expect_value(t, ui.list_model(doc, "items").selected, 1)

	// Alt+N focuses nameIn through the forward-referenced label target;
	// typing changes the pre-bound model.
	tui.test_backend_feed(&h.be, "\x1bn!")
	pump(app)
	testing.expect_value(t, pre.text, "Ada!")

	// Alt+E toggles the checkbox, Alt+S selects the radio item "Slow".
	tui.test_backend_feed(&h.be, "\x1be\x1bs")
	pump(app)
	testing.expect(t, ui.bool_model(doc, "flag").value)
	testing.expect_value(t, ui.choice_model(doc, "mode").selected, 1)

	// F2 triggers the status bar item "run" (id 200).
	tui.test_backend_feed(&h.be, "\x1bOQ")
	run, _ := ui.id(doc, "run")
	testing.expect(t, saw(pump(app), .Activated, run))

	// A named dialog builds, shares the model, closes and can be re-opened.
	dlg, derr := ui.build_dialog(doc, "confirm")
	testing.expect_value(t, derr, nil)
	defer tui.widget_destroy(dlg)
	tui.app_show(app, dlg)
	tui.app_draw(app)
	testing.expect(t, strings.contains(screen_text(app), "Ada!"))
	tui.test_backend_feed(&h.be, "\r")
	pump(app)
	testing.expect(t, dlg.done && dlg.result == tui.ID_OK)

	tui.app_show(app, dlg)
	testing.expect(t, !dlg.done && dlg.result == tui.ID_NONE)
	tui.test_backend_feed(&h.be, "\x1b")
	pump(app)
	pump(app)
	testing.expect(t, dlg.done && dlg.result == tui.ID_CANCEL)
}

MENU_CHECKED_JSON :: `{
  "type": "desktop",
  "models": { "wrap": { "type": "bool", "value": true } },
  "menu": [
    { "title": "~O~ptions", "items": [
      { "text": "~W~rap", "id": 300, "checked": "wrap" }
    ] }
  ],
  "root": {
    "type": "pane",
    "title": "Doc",
    "child": { "type": "checkbox", "label": "Wrap lines", "model": "wrap" }
  }
}`

// A menu item's "checked" shares the named Bool_Model with a checkbox.
@(test)
test_json_menu_checked :: proc(t: ^testing.T) {
	doc, err := ui.parse(MENU_CHECKED_JSON)
	testing.expect_value(t, err, nil)
	defer ui.destroy(doc)

	h: Harness
	harness_init(&h, 60, 20)
	defer harness_destroy(&h)
	app := &h.app
	ui.apply(doc, app)
	tui.app_draw(app)
	testing.expect(t, ui.bool_model(doc, "wrap").value)
	testing.expect(t, strings.contains(screen_text(app), "[X] Wrap lines"))

	tui.test_backend_feed(&h.be, "\x1bo") // Alt+O, Enter: menu toggles
	pump(app)
	tui.test_backend_feed(&h.be, "\r")
	pump(app)
	testing.expect(t, !ui.bool_model(doc, "wrap").value)
	tui.app_draw(app)
	testing.expect(t, strings.contains(screen_text(app), "[ ] Wrap lines"))
}

// The example JSON files load and render headlessly.
@(test)
test_json_example_files :: proc(t: ^testing.T) {
	if os.exists("examples/json_app.json") {
		doc, err := ui.load_file("examples/json_app.json")
		testing.expect_value(t, err, nil)
		defer ui.destroy(doc)
		h: Harness
		harness_init(&h, 90, 28)
		defer harness_destroy(&h)
		ui.apply(doc, &h.app)
		tui.app_draw(&h.app)
		s := screen_text(&h.app)
		testing.expect(t, strings.contains(s, "Build Configuration"), s)
		testing.expect(t, strings.contains(s, "Presets"))
		dlg, derr := ui.build_dialog(doc, "settings")
		testing.expect_value(t, derr, nil)
		defer tui.widget_destroy(dlg)
		tui.app_show(&h.app, dlg)
		tui.app_draw(&h.app)
		s = screen_text(&h.app)
		testing.expect(t, strings.contains(s, "Remote Settings"))
	}
	if os.exists("examples/json_dialog.json") {
		doc, err := ui.load_file("examples/json_dialog.json")
		testing.expect_value(t, err, nil)
		defer ui.destroy(doc)
		testing.expect_value(t, doc.kind, ui.Kind.Dialog)
		h: Harness
		harness_init(&h, 80, 24)
		defer harness_destroy(&h)
		ui.apply(doc, &h.app)
		tui.app_draw(&h.app)
		s := screen_text(&h.app)
		testing.expect(t, strings.contains(s, "User Profile"), s)
		testing.expect(t, strings.contains(s, "Ada Lovelace"))
	}
}

COMBO_JSON :: `{
  "type": "dialog",
  "title": "Pick",
  "content": {
    "type": "combobox", "name": "pick", "model": "colors",
    "items": ["Red", "Green"], "selected": 1,
    "editable": true, "textModel": "pickText", "maxRows": 4
  },
  "buttons": [ { "label": "~O~K", "id": "ok" } ]
}`

@(test)
test_json_combobox :: proc(t: ^testing.T) {
	doc, err := ui.parse(COMBO_JSON)
	testing.expect_value(t, err, nil)
	defer ui.destroy(doc)

	cb := ui.widget_as(doc, "pick", tui.Combo_Box)
	testing.expect(t, cb != nil)
	if cb == nil {
		return
	}
	testing.expect(t, cb.editable)
	testing.expect_value(t, cb.max_rows, 4)
	testing.expect_value(t, cb.model.selected, 1)
	testing.expect_value(t, tui.list_model_current(cb.model), "Green")
	testing.expect_value(t, ui.text_model(doc, "pickText"), cb.text)
	// Not given: the editable field starts as the selected item.
	testing.expect_value(t, cb.text.text, "Green")
}
