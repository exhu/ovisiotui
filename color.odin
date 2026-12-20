package ovisiotui

// Colours and text styles.

Color_Kind :: enum u8 {
	Default, // terminal default colour
	Palette, // one of the 16 DOS/ANSI colours, index in `r`
	Rgb, // 24-bit colour
}

// A terminal colour: default, one of 16 palette colours, or 24-bit RGB.
Color :: struct {
	kind:    Color_Kind,
	r, g, b: u8,
}

// The 16 DOS/ANSI palette colours, in DOS/VGA order.
Palette :: enum u8 {
	Black,
	Blue,
	Green,
	Cyan,
	Red,
	Magenta,
	Brown,
	Light_Gray,
	Dark_Gray,
	Light_Blue,
	Light_Green,
	Light_Cyan,
	Light_Red,
	Light_Magenta,
	Yellow,
	White,
}

COLOR_DEFAULT :: Color{}

pal :: #force_inline proc "contextless" (p: Palette) -> Color {
	return {.Palette, u8(p), 0, 0}
}

rgb :: #force_inline proc "contextless" (r, g, b: u8) -> Color {
	return {.Rgb, r, g, b}
}

Attr :: enum u8 {
	Bold,
	Underline,
	Reverse,
	Dim,
}

Attrs :: bit_set[Attr;u8]

Style :: struct {
	fg, bg: Color,
	attrs:  Attrs,
}

style_colors :: proc "contextless" (
	fg, bg: Color,
	attrs := Attrs{},
) -> Style {
	return {fg, bg, attrs}
}

style_palette :: proc "contextless" (
	fg, bg: Palette,
	attrs := Attrs{},
) -> Style {
	return {pal(fg), pal(bg), attrs}
}

// Turbo Vision style helper: `fg` on `bg`.
st :: proc {
	style_colors,
	style_palette,
}
