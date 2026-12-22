package ovisiotui_tests

import tui ".."
import "core:strings"
import "core:testing"

@(test)
test_rect :: proc(t: ^testing.T) {
	r := tui.Rect{2, 2, 10, 5}
	testing.expect(t, tui.rect_contains(r, 2, 2))
	testing.expect(t, !tui.rect_contains(r, 12, 2))
	testing.expect_value(
		t,
		tui.rect_intersect(r, {5, 0, 3, 4}),
		tui.Rect{5, 2, 3, 2},
	)
	testing.expect(t, tui.rect_empty(tui.rect_intersect(r, {20, 0, 3, 4})))
	testing.expect_value(t, tui.rect_inset(r, 1), tui.Rect{3, 3, 8, 3})
}

@(test)
test_canvas_and_flusher :: proc(t: ^testing.T) {
	c: tui.Canvas
	tui.canvas_init(&c, 10, 3)
	defer tui.canvas_destroy(&c)
	tui.canvas_text(&c, 1, 1, "héllo", {})
	testing.expect_value(t, tui.canvas_row_text(&c, 1), " héllo    ")
	tui.canvas_push_clip(&c, {0, 0, 3, 3})
	tui.canvas_text(&c, 0, 2, "abcdef", {})
	tui.canvas_pop_clip(&c)
	testing.expect_value(t, tui.canvas_row_text(&c, 2), "abc       ")

	f: tui.Flusher
	tui.flusher_init(&f)
	defer tui.flusher_destroy(&f)
	b := strings.builder_make()
	defer strings.builder_destroy(&b)
	tui.flusher_flush(&f, &c, &b)
	testing.expect(t, strings.builder_len(b) > 0)
	strings.builder_reset(&b)
	tui.flusher_flush(&f, &c, &b)
	testing.expect_value(t, strings.builder_len(b), 0)
	tui.canvas_put(&c, 0, 0, 'X', {})
	tui.flusher_flush(&f, &c, &b)
	n := strings.builder_len(b)
	testing.expect(t, n > 0 && n < 30)
}

@(test)
test_wide_chars :: proc(t: ^testing.T) {
	c: tui.Canvas
	tui.canvas_init(&c, 6, 1)
	defer tui.canvas_destroy(&c)
	testing.expect_value(t, tui.canvas_text(&c, 0, 0, "日本", {}), 4)
	testing.expect_value(t, tui.canvas_row_text(&c, 0), "日本  ")
	testing.expect_value(t, tui.text_width("a日e\u0301"), 4)
}

@(test)
test_palette_mapping :: proc(t: ^testing.T) {
	// DOS palette indices must map to the matching ANSI colours.
	c: tui.Canvas
	tui.canvas_init(&c, 3, 1)
	defer tui.canvas_destroy(&c)
	tui.canvas_put(&c, 0, 0, 'a', tui.st(.Red, .Blue))
	tui.canvas_put(&c, 1, 0, 'b', tui.st(.Yellow, .Cyan))
	tui.canvas_put(&c, 2, 0, 'c', tui.st(.Light_Red, .Brown))
	f: tui.Flusher
	tui.flusher_init(&f)
	defer tui.flusher_destroy(&f)
	b := strings.builder_make()
	defer strings.builder_destroy(&b)
	tui.flusher_flush(&f, &c, &b)
	s := strings.to_string(b)
	testing.expect(t, strings.contains(s, "\x1b[0;31;44ma"))
	testing.expect(t, strings.contains(s, "\x1b[0;93;46mb"))
	testing.expect(t, strings.contains(s, "\x1b[0;91;43mc"))

	f.true_color = false
	tui.flusher_invalidate(&f)
	tui.canvas_put(&c, 0, 0, 'd', tui.st(tui.rgb(255, 0, 0), tui.rgb(0, 0, 0)))
	strings.builder_reset(&b)
	tui.flusher_flush(&f, &c, &b)
	testing.expect(t, strings.contains(strings.to_string(b), "38;5;196"))
}

feed :: proc(p: ^tui.Input_Parser, s: string, out: ^[dynamic]tui.Event) {
	clear(out)
	tui.parser_feed(p, transmute([]u8)s, out)
}

@(test)
test_input_parser :: proc(t: ^testing.T) {
	p: tui.Input_Parser
	tui.parser_init(&p)
	defer tui.parser_destroy(&p)
	ev: [dynamic]tui.Event
	defer delete(ev)

	feed(&p, "a\x1b[A\x1b[1;5C\r\x03", &ev)
	testing.expect_value(t, len(ev), 5)
	testing.expect(t, tui.key_printable(ev[0].key) && ev[0].key.ch == 'a')
	testing.expect_value(t, ev[1].key.key, tui.Key.Up)
	testing.expect(t, ev[2].key.key == .Right && .Ctrl in ev[2].key.mods)
	testing.expect_value(t, ev[3].key.key, tui.Key.Enter)
	testing.expect(t, tui.key_is_char(ev[4].key, 'c', {.Ctrl}))

	// partial escape
	feed(&p, "\x1b", &ev)
	testing.expect_value(t, len(ev), 0)
	testing.expect(t, tui.parser_pending(&p))
	clear(&ev)
	tui.parser_flush_pending(&p, &ev)
	testing.expect(t, len(ev) == 1 && ev[0].key.key == .Escape)

	// alt + char, F-keys, utf-8
	feed(&p, "\x1bx\x1b[15~\x1bOQ\xc3\xa9", &ev)
	testing.expect_value(t, len(ev), 4)
	testing.expect(t, .Alt in ev[0].key.mods && ev[0].key.ch == 'x')
	testing.expect_value(t, ev[1].key.key, tui.Key.F5)
	testing.expect_value(t, ev[2].key.key, tui.Key.F2)
	testing.expect_value(t, ev[3].key.ch, 'é')

	// split sequence
	feed(&p, "\x1b[", &ev)
	testing.expect_value(t, len(ev), 0)
	feed(&p, "B", &ev)
	testing.expect(t, len(ev) == 1 && ev[0].key.key == .Down)

	// shift-tab, ctrl-home
	feed(&p, "\x1b[Z\x1b[1;5H", &ev)
	testing.expect(t, ev[0].key.key == .Backtab && .Shift in ev[0].key.mods)
	testing.expect(t, ev[1].key.key == .Home && ev[1].key.mods == {.Ctrl})

	// SGR mouse
	feed(&p, "\x1b[<0;10;5M\x1b[<0;10;5m\x1b[<64;3;3M\x1b[<32;11;5M", &ev)
	testing.expect_value(t, len(ev), 4)
	m := ev[0].mouse
	testing.expect(t, m.kind == .Press && m.x == 9 && m.y == 4)
	testing.expect_value(t, ev[1].mouse.kind, tui.Mouse_Kind.Release)
	testing.expect_value(t, ev[2].mouse.kind, tui.Mouse_Kind.Wheel_Up)
	testing.expect_value(t, ev[3].mouse.kind, tui.Mouse_Kind.Drag)
}

@(test)
test_event_queue :: proc(t: ^testing.T) {
	q: tui.Event_Queue
	tui.queue_init(&q)
	defer tui.queue_destroy(&q)
	tui.queue_post(&q, tui.event_of(.Timer))
	tui.queue_post(&q, tui.event_of(.Activated, 7))
	testing.expect_value(t, tui.queue_len(&q), 2)
	testing.expect_value(t, tui.queue_pop(&q).kind, tui.Event_Kind.Timer)
	testing.expect_value(t, tui.queue_pop(&q).id, 7)
	testing.expect(t, tui.queue_empty(&q))
}

@(test)
test_models :: proc(t: ^testing.T) {
	m: tui.Bool_Model
	w := tui.watch(&m)
	testing.expect(t, tui.changed(&w))
	testing.expect(t, !tui.changed(&w))
	tui.bool_model_toggle(&m)
	testing.expect(t, tui.changed(&w) && m.value)
	tui.bool_model_set(&m, true) // no change
	testing.expect(t, !tui.changed(&w))

	l: tui.List_Model
	tui.list_model_init(&l, {"a", "b"})
	defer tui.list_model_destroy(&l)
	tui.list_model_set_selected(&l, 5)
	testing.expect_value(t, l.selected, 1)
	testing.expect_value(t, tui.list_model_current(&l), "b")
	tui.list_model_set_items(&l, {"x"})
	testing.expect_value(t, l.selected, 0)
	tui.list_model_add(&l, "y")
	testing.expect_value(t, tui.list_model_len(&l), 2)

	tm: tui.Text_Model
	tui.text_model_init(&tm, "Ada")
	defer tui.text_model_destroy(&tm)
	v := tm.version
	tui.text_model_set(&tm, tm.text) // aliasing, no change
	testing.expect_value(t, tm.version, v)
	tui.text_model_set(&tm, "Grace")
	testing.expect(t, tm.text == "Grace" && tm.version == v + 1)

	pm: tui.Progress_Model
	tui.progress_model_init(&pm)
	defer tui.progress_model_destroy(&pm)
	tui.progress_model_set(&pm, 1.5)
	testing.expect_value(t, pm.value, 1.0)
	tui.progress_model_set_label(&pm, "done")
	testing.expect_value(t, pm.label, "done")
}

@(test)
test_versioned_model :: proc(t: ^testing.T) {
	vm: tui.Versioned_Model
	tui.versioned_model_init(&vm)
	testing.expect_value(t, vm.version, tui.Model_Version(1))
	testing.expect(t, !vm.edit_started)

	tui.versioned_model_edit(&vm)
	testing.expect(t, vm.edit_started)
	tui.versioned_model_commit(&vm)
	testing.expect_value(t, vm.version, tui.Model_Version(2))
	testing.expect(t, !vm.edit_started)

	tui.versioned_model_edit(&vm)
	tui.versioned_model_commit_no_change(&vm)
	testing.expect_value(t, vm.version, tui.Model_Version(2))
	testing.expect(t, !vm.edit_started)

	tm: tui.Text_Model
	tui.text_model_init(&tm, "hi")
	defer tui.text_model_destroy(&tm)
	testing.expect_value(t, tm.version, tui.Model_Version(1))
	tui.text_model_set(&tm, "hi")
	testing.expect_value(t, tm.version, tui.Model_Version(1))
	testing.expect(t, !tm.edit_started)
	tui.text_model_set(&tm, "bye")
	testing.expect_value(t, tm.version, tui.Model_Version(2))

	bm: tui.Bool_Model
	tui.bool_model_init(&bm, true)
	testing.expect_value(t, bm.version, tui.Model_Version(1))
	tui.bool_model_set(&bm, true)
	testing.expect_value(t, bm.version, tui.Model_Version(1))
	tui.bool_model_set(&bm, false)
	testing.expect_value(t, bm.version, tui.Model_Version(2))

	cm: tui.Choice_Model
	tui.choice_model_init(&cm, 2)
	testing.expect_value(t, cm.version, tui.Model_Version(1))
	tui.choice_model_set(&cm, 2)
	testing.expect_value(t, cm.version, tui.Model_Version(1))
	tui.choice_model_set(&cm, 0)
	testing.expect_value(t, cm.version, tui.Model_Version(2))

	lm: tui.List_Model
	tui.list_model_init(&lm, {"a", "b"})
	defer tui.list_model_destroy(&lm)
	testing.expect_value(t, lm.version, tui.Model_Version(1))
	tui.list_model_set_selected(&lm, 0)
	testing.expect_value(t, lm.version, tui.Model_Version(1))
	tui.list_model_set_top(&lm, 0)
	testing.expect_value(t, lm.version, tui.Model_Version(1))
	tui.list_model_set_top(&lm, 1)
	testing.expect_value(t, lm.version, tui.Model_Version(2))
	tui.list_model_clear(&lm)
	testing.expect_value(t, lm.version, tui.Model_Version(3))

	pm: tui.Progress_Model
	tui.progress_model_init(&pm)
	defer tui.progress_model_destroy(&pm)
	testing.expect_value(t, pm.version, tui.Model_Version(1))
	tui.progress_model_set(&pm, 0)
	testing.expect_value(t, pm.version, tui.Model_Version(1))
	tui.progress_model_set_label(&pm, "")
	testing.expect_value(t, pm.version, tui.Model_Version(1))
	tui.progress_model_set(&pm, 0.5)
	testing.expect_value(t, pm.version, tui.Model_Version(2))

	am: tui.Action_Model
	tui.action_model_init(&am)
	testing.expect_value(t, am.version, tui.Model_Version(1))
	w := tui.watch(&am)
	testing.expect(t, tui.changed(&w))
	tui.action_model_trigger(&am)
	testing.expect_value(t, am.count, 1)
	testing.expect_value(t, am.version, tui.Model_Version(2))
	testing.expect(t, tui.changed(&w))

	testing.expect_value(t, tui.model_version(nil), tui.Model_Version(0))
	testing.expect_value(t, tui.model_version(&tm), tm.version)
	testing.expect_value(t, tui.model_version(&bm), bm.version)
	testing.expect_value(t, tui.model_version(&cm), cm.version)
	testing.expect_value(t, tui.model_version(&lm), lm.version)
	testing.expect_value(t, tui.model_version(&pm), pm.version)
	testing.expect_value(t, tui.model_version(&am), am.version)
}

@(test)
test_theme_by_name :: proc(t: ^testing.T) {
	names := []string {
		"Turbo Vision",
		"turbo_vision_ascii",
		"Turbo Vision (ASCII)",
		"mono",
		"midnight",
		"Gruvbox-Dark",
		"mocha",
		"nord",
		"solarized",
		"AMBER CRT",
	}
	for n in names {
		_, ok := tui.theme_by_name(n)
		testing.expectf(t, ok, "theme %q not found", n)
	}
	_, ok := tui.theme_by_name("nope")
	testing.expect(t, !ok)
	for make_theme in tui.BUILTIN_THEMES {
		th := make_theme()
		found, found_ok := tui.theme_by_name(th.name)
		testing.expect(t, found_ok && found.name == th.name)
	}
}

@(test)
test_markup_escaping :: proc(t: ^testing.T) {
	Case :: struct {
		raw, plain: string,
		hot:        rune,
		hot_col:    int,
		width:      int,
	}
	cases := [?]Case {
		{"~O~K", "OK", 'o', 0, 2},
		{"~~/file", "~/file", 0, -1, 6},
		{"Open ~~/~f~ile", "Open ~/file", 'f', 7, 11},
		{"~a~~~b", "a~b", 'a', 0, 3},
		{"~~~b~", "~b", 'b', 1, 2},
		{"~~~~", "~~", 0, -1, 2},
	}
	c: tui.Canvas
	tui.canvas_init(&c, 20, 1)
	defer tui.canvas_destroy(&c)
	normal := tui.st(.White, .Blue)
	hot_st := tui.st(.Yellow, .Blue)
	for tc in cases {
		mk := tui.parse_markup(tc.raw)
		testing.expect_value(t, mk.hot, tc.hot)
		testing.expect_value(t, mk.hot_col, tc.hot_col)
		testing.expect_value(t, mk.width, tc.width)
		testing.expect_value(t, tui.markup_plain(mk), tc.plain)

		tui.canvas_fill(&c, {0, 0, 20, 1}, ' ', normal)
		w := tui.draw_markup(&c, 0, 0, mk, normal, hot_st)
		testing.expect_value(t, w, tc.width)
		row := strings.trim_right(tui.canvas_row_text(&c, 0), " ")
		testing.expect_value(t, row, tc.plain)
		if tc.hot_col >= 0 {
			got := tui.canvas_get(&c, tc.hot_col, 0).style
			testing.expect_value(t, got, hot_st)
		}
	}
}

@(test)
test_text_model_wipe_and_list_keep_scroll :: proc(t: ^testing.T) {
	tm: tui.Text_Model
	tui.text_model_init(&tm, "secret")
	defer tui.text_model_destroy(&tm)
	v := tm.version
	tui.text_model_wipe(&tm)
	testing.expect_value(t, tm.text, "")
	testing.expect(t, tm.version > v)
	v2 := tm.version
	tui.text_model_wipe(&tm) // no-op when already empty
	testing.expect_value(t, tm.version, v2)

	lm: tui.List_Model
	tui.list_model_init(&lm, {"a", "b", "c", "d", "e"})
	defer tui.list_model_destroy(&lm)
	tui.list_model_set_top(&lm, 3)
	tui.list_model_set_items(
		&lm,
		{"a", "b", "c", "d", "e"},
		keep_scroll = true,
	)
	testing.expect_value(t, lm.top, 3)
	tui.list_model_set_items(&lm, {"a", "b"})
	testing.expect_value(t, lm.top, 0)
}

@(test)
test_shadow_styles_and_canvas_shadow :: proc(t: ^testing.T) {
	for make_theme in tui.BUILTIN_THEMES {
		th := make_theme()
		if !th.shadows {
			continue
		}
		testing.expectf(
			t,
			th.shadow.fg != th.shadow.bg,
			"%s: shadow fg and bg must differ",
			th.name,
		)
		if th.shadow.fg.kind == .Rgb && th.shadow.bg.kind == .Rgb {
			fg256 := tui.rgb_to_256(th.shadow.fg)
			bg256 := tui.rgb_to_256(th.shadow.bg)
			testing.expectf(
				t,
				fg256 != bg256,
				"%s: 256-colour shadow fg (%d) and bg (%d) must differ",
				th.name,
				fg256,
				bg256,
			)
		}
	}

	c: tui.Canvas
	tui.canvas_init(&c, 12, 6)
	defer tui.canvas_destroy(&c)
	base := tui.st(.White, .Blue)
	sh := tui.st(.Dark_Gray, .Black)
	for y in 0 ..< c.height {
		tui.canvas_text(&c, 0, y, "abcdefghijkl", base)
	}
	r := tui.Rect{2, 1, 5, 3}
	tui.canvas_shadow(&c, r, sh)
	for y in 0 ..< c.height {
		for x in 0 ..< c.width {
			in_right :=
				x >= tui.rect_right(r) &&
				x < tui.rect_right(r) + 2 &&
				y >= r.y + 1 &&
				y < tui.rect_bottom(r) + 1
			in_bottom :=
				x >= r.x + 2 &&
				x < tui.rect_right(r) + 2 &&
				y == tui.rect_bottom(r)
			cell := tui.canvas_get(&c, x, y)
			testing.expect_value(t, cell.ch, rune('a' + x))
			want := in_right || in_bottom ? sh : base
			testing.expect_value(t, cell.style, want)
		}
	}
}
