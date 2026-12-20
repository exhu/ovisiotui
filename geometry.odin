package ovisiotui

// Basic integer geometry types.

Point :: struct {
	x, y: int,
}

Size :: struct {
	w, h: int,
}

Rect :: struct {
	x, y, w, h: int,
}

rect_right :: #force_inline proc "contextless" (r: Rect) -> int {
	return r.x + r.w
}

rect_bottom :: #force_inline proc "contextless" (r: Rect) -> int {
	return r.y + r.h
}

rect_empty :: #force_inline proc "contextless" (r: Rect) -> bool {
	return r.w <= 0 || r.h <= 0
}

rect_size :: #force_inline proc "contextless" (r: Rect) -> Size {
	return {r.w, r.h}
}

rect_contains_xy :: proc "contextless" (r: Rect, px, py: int) -> bool {
	return px >= r.x && py >= r.y && px < r.x + r.w && py < r.y + r.h
}

rect_contains_point :: proc "contextless" (r: Rect, p: Point) -> bool {
	return rect_contains_xy(r, p.x, p.y)
}

rect_contains :: proc {
	rect_contains_xy,
	rect_contains_point,
}

rect_intersect :: proc "contextless" (a, b: Rect) -> Rect {
	x0, y0 := max(a.x, b.x), max(a.y, b.y)
	x1 := min(rect_right(a), rect_right(b))
	y1 := min(rect_bottom(a), rect_bottom(b))
	if x1 <= x0 || y1 <= y0 {
		return {x0, y0, 0, 0}
	}
	return {x0, y0, x1 - x0, y1 - y0}
}

// Shrink on all sides.
rect_inset_sides :: proc "contextless" (r: Rect, l, t, rr, b: int) -> Rect {
	return {r.x + l, r.y + t, max(0, r.w - l - rr), max(0, r.h - t - b)}
}

rect_inset_all :: proc "contextless" (r: Rect, n: int) -> Rect {
	return rect_inset_sides(r, n, n, n, n)
}

rect_inset :: proc {
	rect_inset_sides,
	rect_inset_all,
}
