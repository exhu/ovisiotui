package ovisiotui

// Vertical scroll bar drawing and hit-testing helpers.

// Draw a vertical scroll bar in column `x`, rows y ..< y+h.
draw_vscroll :: proc(
	c: ^Canvas,
	ctx: ^Context,
	x, y, h, top, total, page: int,
) {
	g := &ctx.theme.glyphs
	st := ctx.theme.scrollbar
	if h < 2 {
		return
	}
	canvas_put(c, x, y, g.scroll_up, st)
	canvas_put(c, x, y + h - 1, g.scroll_down, st)
	for i in 1 ..< h - 1 {
		canvas_put(c, x, y + i, g.scroll_track, st)
	}
	if total > page && h > 2 {
		track := h - 2
		pos := top * (track - 1) / (total - page)
		pos = clamp(pos, 0, track - 1)
		canvas_put(c, x, y + 1 + pos, g.scroll_thumb, ctx.theme.scroll_thumb)
	}
}

// New top position after clicking (or dragging) at row `my` of a scroll bar
// spanning y0 ..< y0+h.
vscroll_click :: proc(
	y0, h, my, total, page, top: int,
	dragging: bool,
) -> int {
	max_top := max(0, total - page)
	if !dragging {
		if my <= y0 {
			return max(0, top - 1)
		}
		if my >= y0 + h - 1 {
			return min(max_top, top + 1)
		}
	}
	track := max(1, h - 3)
	t := clamp(my - y0 - 1, 0, track)
	return t * max_top / track
}
