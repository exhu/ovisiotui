package ovisiotui

// Built-in themes.

// Classic Turbo Vision palette, as in Borland Pascal 7 / Turbo C++ 3
// (`cpAppColor`, "gray dialog" entries): blue-on-grey dotted desktop, grey
// windows with white active frames, green buttons, cyan clusters and lists,
// white-on-blue input lines. Bright colours, no bold.
turbo_vision :: proc() -> Theme {
	t: Theme
	t.shadows = true
	t.double_frame_active = true
	t.name = "Turbo Vision"
	t.glyphs = UNICODE_GLYPHS
	t.desktop = st(pal(.Blue), pal(.Light_Gray)) // 0x71 with '░'
	t.window = st(pal(.Black), pal(.Light_Gray)) // 0x70 static text
	t.frame = st(pal(.Black), pal(.Light_Gray)) // 0x70 frame passive
	t.frame_active = st(pal(.White), pal(.Light_Gray)) // 0x7F frame active
	t.title = st(pal(.White), pal(.Light_Gray)) // title in active frame colour
	t.shadow = st(pal(.Dark_Gray), pal(.Black)) // 0x08
	t.button = st(pal(.Black), pal(.Green)) // 0x20
	t.button_default = st(pal(.Light_Cyan), pal(.Green)) // 0x2B
	t.button_focus = st(pal(.White), pal(.Green)) // 0x2F
	t.button_disabled = st(pal(.Dark_Gray), pal(.Light_Gray)) // 0x78
	t.button_shadow = st(pal(.Black), pal(.Light_Gray)) // 0x70
	t.button_hotkey = st(pal(.Yellow), pal(.Green)) // 0x2E
	t.hotkey = st(pal(.Yellow), pal(.Light_Gray)) // 0x7E label shortcut
	t.input = st(pal(.White), pal(.Blue)) // 0x1F
	t.input_focus = st(pal(.White), pal(.Blue)) // 0x1F
	t.input_selection = st(pal(.White), pal(.Green)) // 0x2F
	t.disabled = st(pal(.Dark_Gray), pal(.Light_Gray))
	t.check = st(pal(.Black), pal(.Cyan)) // 0x30 cluster normal
	t.check_focus = st(pal(.White), pal(.Cyan)) // 0x3F cluster selected
	t.check_hotkey = st(pal(.Yellow), pal(.Cyan)) // 0x3E cluster shortcut
	t.check_disabled = st(pal(.Dark_Gray), pal(.Cyan)) // 0x38 cluster disabled
	t.list_item = st(pal(.Black), pal(.Cyan)) // 0x30 list normal
	t.list_selected = st(pal(.Yellow), pal(.Cyan)) // 0x3E list selected
	t.list_focused = st(pal(.White), pal(.Green)) // 0x2F list focused
	t.scrollbar = st(pal(.Cyan), pal(.Blue)) // 0x13
	t.scroll_thumb = st(pal(.Cyan), pal(.Blue)) // 0x13
	t.progress = st(pal(.Cyan), pal(.Blue))
	t.progress_done = st(pal(.White), pal(.Blue))
	t.menu = st(pal(.Black), pal(.Light_Gray)) // 0x70
	t.menu_selected = st(pal(.Black), pal(.Green)) // 0x20
	t.menu_hotkey = st(pal(.Red), pal(.Light_Gray)) // 0x74
	t.menu_disabled = st(pal(.Dark_Gray), pal(.Light_Gray)) // 0x78
	t.status = st(pal(.Black), pal(.Light_Gray)) // 0x70
	t.status_hotkey = st(pal(.Red), pal(.Light_Gray)) // 0x74
	t.error = st(pal(.White), pal(.Red), {.Bold})
	return t
}

// Same colours with pure 7-bit frames and glyphs.
turbo_vision_ascii :: proc() -> Theme {
	t := turbo_vision()
	t.name = "Turbo Vision (ASCII)"
	t.glyphs = ASCII_GLYPHS
	return t
}

// Black and white, no colour assumptions.
monochrome :: proc() -> Theme {
	t: Theme
	t.name = "Monochrome"
	t.glyphs = ASCII_GLYPHS
	t.shadows = false
	t.double_frame_active = false
	n := Style{}
	r := Style{COLOR_DEFAULT, COLOR_DEFAULT, {.Reverse}}
	b := Style{COLOR_DEFAULT, COLOR_DEFAULT, {.Bold}}
	t.desktop = n
	t.window = n
	t.frame = n
	t.frame_active = b
	t.title = b
	t.shadow = n
	t.button = n
	t.button_default = b
	t.button_focus = r
	t.button_disabled = Style{COLOR_DEFAULT, COLOR_DEFAULT, {.Dim}}
	t.button_shadow = n
	t.button_hotkey = Style{COLOR_DEFAULT, COLOR_DEFAULT, {.Underline}}
	t.hotkey = Style{COLOR_DEFAULT, COLOR_DEFAULT, {.Underline}}
	t.input = Style{COLOR_DEFAULT, COLOR_DEFAULT, {.Underline}}
	t.input_focus = b
	t.input_selection = r
	t.disabled = Style{COLOR_DEFAULT, COLOR_DEFAULT, {.Dim}}
	t.check = n
	t.check_focus = r
	t.check_hotkey = Style{COLOR_DEFAULT, COLOR_DEFAULT, {.Underline}}
	t.check_disabled = Style{COLOR_DEFAULT, COLOR_DEFAULT, {.Dim}}
	t.list_item = n
	t.list_selected = r
	t.list_focused = r
	t.scrollbar = n
	t.scroll_thumb = n
	t.progress = n
	t.progress_done = b
	t.menu = r
	t.menu_selected = n
	t.menu_hotkey = Style{COLOR_DEFAULT, COLOR_DEFAULT, {.Reverse, .Underline}}
	t.menu_disabled = Style{COLOR_DEFAULT, COLOR_DEFAULT, {.Reverse, .Dim}}
	t.status = r
	t.status_hotkey = Style{COLOR_DEFAULT, COLOR_DEFAULT, {.Reverse, .Bold}}
	t.error = Style{COLOR_DEFAULT, COLOR_DEFAULT, {.Reverse, .Bold}}
	return t
}

// A dark modern-ish theme using RGB colours (needs true colour; downgraded
// otherwise).
midnight :: proc() -> Theme {
	t := turbo_vision()
	t.name = "Midnight"
	bg := rgb(24, 26, 38)
	win := rgb(40, 44, 62)
	fg := rgb(205, 210, 230)
	acc := rgb(90, 140, 255)
	inp := rgb(20, 22, 32)
	t.desktop = st(rgb(70, 74, 100), bg)
	t.window = st(fg, win)
	t.frame = st(acc, win)
	t.frame_active = st(rgb(140, 180, 255), win, {.Bold})
	t.title = st(rgb(255, 220, 120), win, {.Bold})
	t.shadow = st(rgb(90, 94, 120), rgb(10, 10, 14))
	t.button = st(fg, rgb(60, 70, 110))
	t.button_default = st(pal(.White), acc, {.Bold})
	t.button_focus = st(pal(.Black), rgb(255, 220, 120), {.Bold})
	t.button_shadow = st(rgb(10, 10, 14), win)
	t.button_hotkey = st(rgb(255, 220, 120), rgb(60, 70, 110))
	t.hotkey = st(rgb(255, 150, 100), win)
	t.input = st(fg, inp)
	t.input_focus = st(pal(.White), inp)
	t.input_selection = st(pal(.Black), acc)
	t.disabled = st(rgb(110, 114, 140), win)
	t.check = st(fg, win)
	t.check_focus = st(pal(.Black), acc)
	t.check_hotkey = st(rgb(255, 150, 100), win)
	t.check_disabled = st(rgb(110, 114, 140), win)
	t.list_item = st(fg, inp)
	t.list_selected = st(pal(.White), rgb(60, 70, 110))
	t.list_focused = st(pal(.Black), acc)
	t.scrollbar = st(acc, inp)
	t.scroll_thumb = st(acc, inp)
	t.progress = st(rgb(90, 94, 120), inp)
	t.progress_done = st(acc, inp)
	t.menu = st(fg, rgb(30, 32, 48))
	t.menu_selected = st(pal(.Black), acc)
	t.menu_hotkey = st(rgb(255, 150, 100), rgb(30, 32, 48))
	t.menu_disabled = st(rgb(110, 114, 140), rgb(30, 32, 48))
	t.status = st(fg, rgb(30, 32, 48))
	t.status_hotkey = st(rgb(255, 150, 100), rgb(30, 32, 48))
	t.error = st(pal(.White), rgb(180, 45, 55), {.Bold})
	return t
}

// Gruvbox Dark warm retro theme (RGB).
gruvbox_dark :: proc() -> Theme {
	t := turbo_vision()
	t.name = "Gruvbox Dark"
	bg0h := rgb(29, 32, 33)
	bg0 := rgb(40, 40, 40)
	bg1 := rgb(60, 56, 54)
	bg2 := rgb(80, 73, 69)
	bg3 := rgb(102, 92, 84)
	gray := rgb(146, 131, 116)
	fg := rgb(235, 219, 178)
	fg0 := rgb(251, 241, 199)
	yellow := rgb(250, 189, 47)
	orange := rgb(254, 128, 25)
	green := rgb(184, 187, 38)
	aqua := rgb(142, 192, 124)
	sh := rgb(18, 18, 18)
	t.desktop = st(bg3, bg0)
	t.window = st(fg, bg1)
	t.frame = st(bg3, bg1)
	t.frame_active = st(yellow, bg1, {.Bold})
	t.title = st(yellow, bg1, {.Bold})
	t.shadow = st(bg3, sh)
	t.button = st(fg, bg2)
	t.button_default = st(bg0h, green, {.Bold})
	t.button_focus = st(bg0h, yellow, {.Bold})
	t.button_disabled = st(gray, bg1)
	t.button_shadow = st(sh, bg1)
	t.button_hotkey = st(orange, bg2)
	t.hotkey = st(orange, bg1)
	t.input = st(fg, bg0h)
	t.input_focus = st(fg0, bg0h)
	t.input_selection = st(bg0h, yellow)
	t.disabled = st(gray, bg1)
	t.check = st(fg, bg1)
	t.check_focus = st(bg0h, aqua)
	t.check_hotkey = st(orange, bg1)
	t.check_disabled = st(gray, bg1)
	t.list_item = st(fg, bg0h)
	t.list_selected = st(fg0, bg2)
	t.list_focused = st(bg0h, aqua)
	t.scrollbar = st(aqua, bg0h)
	t.scroll_thumb = st(aqua, bg0h)
	t.progress = st(bg3, bg0h)
	t.progress_done = st(green, bg0h)
	t.menu = st(fg, bg0h)
	t.menu_selected = st(bg0h, yellow)
	t.menu_hotkey = st(orange, bg0h)
	t.menu_disabled = st(gray, bg0h)
	t.status = st(fg, bg0h)
	t.status_hotkey = st(orange, bg0h)
	t.error = st(fg0, rgb(204, 36, 29), {.Bold})
	return t
}

// Catppuccin Mocha pastel dark theme (RGB).
catppuccin_mocha :: proc() -> Theme {
	t := turbo_vision()
	t.name = "Catppuccin Mocha"
	crust := rgb(17, 17, 27)
	mantle := rgb(24, 24, 37)
	base := rgb(30, 30, 46)
	s0 := rgb(49, 50, 68)
	s1 := rgb(69, 71, 90)
	s2 := rgb(88, 91, 112)
	ov0 := rgb(108, 112, 134)
	text := rgb(205, 214, 244)
	mauve := rgb(203, 166, 247)
	lavender := rgb(180, 190, 254)
	peach := rgb(250, 179, 135)
	yellow := rgb(249, 226, 175)
	blue := rgb(137, 180, 250)
	t.desktop = st(s2, base)
	t.window = st(text, s0)
	t.frame = st(s2, s0)
	t.frame_active = st(mauve, s0, {.Bold})
	t.title = st(yellow, s0, {.Bold})
	t.shadow = st(s2, crust)
	t.button = st(text, s1)
	t.button_default = st(crust, blue, {.Bold})
	t.button_focus = st(crust, yellow, {.Bold})
	t.button_disabled = st(ov0, s0)
	t.button_shadow = st(crust, s0)
	t.button_hotkey = st(peach, s1)
	t.hotkey = st(peach, s0)
	t.input = st(text, mantle)
	t.input_focus = st(lavender, mantle)
	t.input_selection = st(crust, mauve)
	t.disabled = st(ov0, s0)
	t.check = st(text, s0)
	t.check_focus = st(crust, lavender)
	t.check_hotkey = st(peach, s0)
	t.check_disabled = st(ov0, s0)
	t.list_item = st(text, mantle)
	t.list_selected = st(lavender, s1)
	t.list_focused = st(crust, blue)
	t.scrollbar = st(lavender, mantle)
	t.scroll_thumb = st(lavender, mantle)
	t.progress = st(s1, mantle)
	t.progress_done = st(blue, mantle)
	t.menu = st(text, mantle)
	t.menu_selected = st(crust, blue)
	t.menu_hotkey = st(peach, mantle)
	t.menu_disabled = st(ov0, mantle)
	t.status = st(text, mantle)
	t.status_hotkey = st(peach, mantle)
	t.error = st(crust, rgb(243, 139, 168), {.Bold})
	return t
}

// Nord arctic dark theme (RGB).
nord :: proc() -> Theme {
	t := turbo_vision()
	t.name = "Nord"
	n0 := rgb(46, 52, 64)
	n1 := rgb(59, 66, 82)
	n2 := rgb(67, 76, 94)
	n3 := rgb(76, 86, 106)
	dim := rgb(97, 110, 136)
	n4 := rgb(216, 222, 233)
	n6 := rgb(236, 239, 244)
	n7 := rgb(143, 188, 187)
	n8 := rgb(136, 192, 208)
	n9 := rgb(129, 161, 193)
	n13 := rgb(235, 203, 139)
	sh := rgb(30, 34, 42)
	t.desktop = st(n3, n0)
	t.window = st(n4, n1)
	t.frame = st(n3, n1)
	t.frame_active = st(n8, n1, {.Bold})
	t.title = st(n8, n1, {.Bold})
	t.shadow = st(dim, sh)
	t.button = st(n4, n2)
	t.button_default = st(n0, n9, {.Bold})
	t.button_focus = st(n0, n13, {.Bold})
	t.button_disabled = st(dim, n1)
	t.button_shadow = st(sh, n1)
	t.button_hotkey = st(n13, n2)
	t.hotkey = st(n13, n1)
	t.input = st(n4, n0)
	t.input_focus = st(n6, n0)
	t.input_selection = st(n0, n8)
	t.disabled = st(dim, n1)
	t.check = st(n4, n1)
	t.check_focus = st(n0, n8)
	t.check_hotkey = st(n13, n1)
	t.check_disabled = st(dim, n1)
	t.list_item = st(n4, n0)
	t.list_selected = st(n6, n2)
	t.list_focused = st(n0, n8)
	t.scrollbar = st(n7, n0)
	t.scroll_thumb = st(n7, n0)
	t.progress = st(n3, n0)
	t.progress_done = st(n8, n0)
	t.menu = st(n4, n1)
	t.menu_selected = st(n0, n8)
	t.menu_hotkey = st(n13, n1)
	t.menu_disabled = st(dim, n1)
	t.status = st(n4, n1)
	t.status_hotkey = st(n13, n1)
	t.error = st(n6, rgb(191, 97, 106), {.Bold})
	return t
}

// Solarized Light theme (RGB).
solarized_light :: proc() -> Theme {
	t := turbo_vision()
	t.name = "Solarized Light"
	base3 := rgb(253, 246, 227)
	base2 := rgb(238, 232, 213)
	base1 := rgb(147, 161, 161)
	base0 := rgb(131, 148, 150)
	base00 := rgb(101, 123, 131)
	base01 := rgb(88, 110, 117)
	base02 := rgb(7, 54, 66)
	blue := rgb(38, 139, 210)
	cyan := rgb(42, 161, 152)
	orange := rgb(203, 75, 22)
	t.desktop = st(base1, base2)
	t.window = st(base00, base3)
	t.frame = st(base0, base3)
	t.frame_active = st(blue, base3, {.Bold})
	t.title = st(cyan, base3, {.Bold})
	t.shadow = st(base00, base1)
	t.button = st(base01, base2)
	t.button_default = st(base3, blue, {.Bold})
	t.button_focus = st(base3, base02, {.Bold})
	t.button_disabled = st(base1, base3)
	t.button_shadow = st(base0, base3)
	t.button_hotkey = st(orange, base2)
	t.hotkey = st(orange, base3)
	t.input = st(base01, base2)
	t.input_focus = st(base02, base2)
	t.input_selection = st(base3, blue)
	t.disabled = st(base1, base3)
	t.check = st(base00, base3)
	t.check_focus = st(base3, blue)
	t.check_hotkey = st(orange, base3)
	t.check_disabled = st(base1, base3)
	t.list_item = st(base01, base2)
	t.list_selected = st(base02, base1)
	t.list_focused = st(base3, blue)
	t.scrollbar = st(cyan, base2)
	t.scroll_thumb = st(blue, base2)
	t.progress = st(base1, base2)
	t.progress_done = st(blue, base2)
	t.menu = st(base01, base2)
	t.menu_selected = st(base3, blue)
	t.menu_hotkey = st(orange, base2)
	t.menu_disabled = st(base1, base2)
	t.status = st(base01, base2)
	t.status_hotkey = st(orange, base2)
	t.error = st(base3, rgb(220, 50, 47), {.Bold})
	return t
}

// Retro monochrome amber phosphor CRT theme (RGB).
amber_crt :: proc() -> Theme {
	t := turbo_vision()
	t.name = "Amber CRT"
	bg := rgb(16, 10, 0)
	win := rgb(26, 16, 0)
	inp := rgb(10, 6, 0)
	dim := rgb(110, 66, 0)
	mid := rgb(184, 112, 0)
	amber := rgb(255, 176, 0)
	bright := rgb(255, 220, 115)
	sh := rgb(0, 0, 0)
	t.desktop = st(dim, bg)
	t.window = st(amber, win)
	t.frame = st(mid, win)
	t.frame_active = st(bright, win, {.Bold})
	t.title = st(bright, win, {.Bold})
	t.shadow = st(dim, sh)
	t.button = st(amber, win)
	t.button_default = st(inp, amber, {.Bold})
	t.button_focus = st(inp, bright, {.Bold})
	t.button_disabled = st(dim, win)
	t.button_shadow = st(sh, win)
	t.button_hotkey = st(bright, win, {.Underline})
	t.hotkey = st(bright, win, {.Underline})
	t.input = st(amber, inp)
	t.input_focus = st(bright, inp)
	t.input_selection = st(inp, amber)
	t.disabled = st(dim, win)
	t.check = st(amber, win)
	t.check_focus = st(inp, amber)
	t.check_hotkey = st(bright, win, {.Underline})
	t.check_disabled = st(dim, win)
	t.list_item = st(amber, inp)
	t.list_selected = st(bright, dim)
	t.list_focused = st(inp, amber)
	t.scrollbar = st(mid, inp)
	t.scroll_thumb = st(amber, inp)
	t.progress = st(dim, inp)
	t.progress_done = st(amber, inp)
	t.menu = st(amber, bg)
	t.menu_selected = st(inp, amber)
	t.menu_hotkey = st(bright, bg, {.Underline})
	t.menu_disabled = st(dim, bg)
	t.status = st(amber, bg)
	t.status_hotkey = st(bright, bg, {.Underline})
	t.error = st(inp, bright, {.Bold})
	return t
}


// All built-in themes in display order.
BUILTIN_THEMES :: [?]proc() -> Theme {
	turbo_vision,
	turbo_vision_ascii,
	monochrome,
	midnight,
	gruvbox_dark,
	catppuccin_mocha,
	nord,
	solarized_light,
	amber_crt,
}

// Look up a built-in theme by canonical or display name, ignoring case and
// the separators ' ', '-' and '_' ("Gruvbox Dark", "gruvbox_dark", ...).
// Short aliases: ascii, mono, gruvbox, catppuccin, mocha, solarized, amber.
theme_by_name :: proc(name: string) -> (t: Theme, ok: bool) {
	buf: [64]u8
	n := 0
	for c in transmute([]u8)name {
		switch c {
		case ' ', '-', '_':
			continue
		case 'A' ..= 'Z':
			if n < len(buf) {
				buf[n] = c + ('a' - 'A')
			}
		case:
			if n < len(buf) {
				buf[n] = c
			}
		}
		n += 1
	}
	if n > len(buf) {
		return {}, false
	}
	switch string(buf[:n]) {
	case "turbovision":
		return turbo_vision(), true
	case "turbovisionascii", "turbovision(ascii)", "ascii":
		return turbo_vision_ascii(), true
	case "monochrome", "mono":
		return monochrome(), true
	case "midnight":
		return midnight(), true
	case "gruvboxdark", "gruvbox":
		return gruvbox_dark(), true
	case "catppuccinmocha", "catppuccin", "mocha":
		return catppuccin_mocha(), true
	case "nord":
		return nord(), true
	case "solarizedlight", "solarized":
		return solarized_light(), true
	case "ambercrt", "amber":
		return amber_crt(), true
	}
	return {}, false
}
