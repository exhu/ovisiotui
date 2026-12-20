package ovisiotui

// Automatic layout containers: Box (hbox/vbox), Grid, Spacer.

import "core:math"

Align :: enum u8 {
	Start,
	Center,
	End,
}

// Distribute `avail` among items with preferred sizes `pref` and growth
// `weight`. The result is allocated with `allocator`.
distribute :: proc(
	pref, weight: []int,
	avail, gap: int,
	allocator := context.temp_allocator,
) -> []int {
	n := len(pref)
	sizes := make([]int, n, allocator)
	copy(sizes, pref)
	if n == 0 {
		return sizes
	}
	extra := avail - (math.sum(pref) + gap * (n - 1))
	if extra > 0 {
		tw := math.sum(weight)
		if tw > 0 {
			given, last := 0, -1
			for i in 0 ..< n {
				if weight[i] > 0 {
					g := extra * weight[i] / tw
					sizes[i] += g
					given += g
					last = i
				}
			}
			if last >= 0 {
				sizes[last] += extra - given
			}
		}
	} else if extra < 0 {
		deficit := -extra
		#reverse for &s in sizes {
			take := min(deficit, max(0, s - 1))
			s -= take
			deficit -= take
			if deficit == 0 {
				break
			}
		}
	}
	return sizes
}

// --------------------------------------------------------------- box --

// Lays children out in a row (hbox) or a column (vbox).
Box :: struct {
	using widget: Widget,
	kids:         [dynamic]^Widget,
	vertical:     bool,
	gap:          int,
	pad_x, pad_y: int,
	main_align:   Align,
}

new_box :: proc(
	vertical: bool,
	gap := 0,
	allocator := context.allocator,
	loc := #caller_location,
) -> ^Box {
	b := new_widget(Box, allocator, loc)
	b.kids = make([dynamic]^Widget, allocator, loc)
	b.vertical = vertical
	b.gap = gap
	return b
}

hbox :: proc(
	gap := 1,
	allocator := context.allocator,
	loc := #caller_location,
) -> ^Box {
	return new_box(false, gap, allocator, loc)
}

vbox :: proc(
	gap := 0,
	allocator := context.allocator,
	loc := #caller_location,
) -> ^Box {
	return new_box(true, gap, allocator, loc)
}

// Add a child (the box takes ownership); `weight` >= 0 sets its share of
// extra space along the main axis.
box_add :: proc(b: ^Box, w: ^$T, weight := -1) -> ^T {
	append(&b.kids, w)
	w.parent = b
	if weight >= 0 {
		if b.vertical {
			w.weight_y = weight
		} else {
			w.weight_x = weight
		}
	}
	return w
}

@(private = "file")
visible_kids :: proc(kids: []^Widget) -> []^Widget {
	out := make([dynamic]^Widget, 0, len(kids), context.temp_allocator)
	for k in kids {
		if !k.hidden {
			append(&out, k)
		}
	}
	return out[:]
}

box_measure :: proc(ctx: ^Context, b: ^Box) -> Size {
	main, cross, n := 0, 0, 0
	for k in b.kids {
		if k.hidden {
			continue
		}
		s := widget_measure(ctx, k)
		main += b.vertical ? s.h : s.w
		cross = max(cross, b.vertical ? s.w : s.h)
		n += 1
	}
	if n > 1 {
		main += b.gap * (n - 1)
	}
	if b.vertical {
		return {cross + 2 * b.pad_x, main + 2 * b.pad_y}
	}
	return {main + 2 * b.pad_x, cross + 2 * b.pad_y}
}

box_arrange :: proc(ctx: ^Context, b: ^Box) {
	inner := rect_inset(b.rect, b.pad_x, b.pad_y, b.pad_x, b.pad_y)
	ws := visible_kids(b.kids[:])
	n := len(ws)
	pref := make([]int, n, context.temp_allocator)
	weight := make([]int, n, context.temp_allocator)
	ps := make([]Size, n, context.temp_allocator)
	for k, i in ws {
		s := widget_measure(ctx, k)
		ps[i] = s
		pref[i] = b.vertical ? s.h : s.w
		weight[i] = b.vertical ? k.weight_y : k.weight_x
	}
	avail := b.vertical ? inner.h : inner.w
	sizes := distribute(pref, weight, avail, b.gap)
	used := math.sum(sizes) + (n > 1 ? b.gap * (n - 1) : 0)
	pos := b.vertical ? inner.y : inner.x
	if math.sum(weight) == 0 && used < avail {
		switch b.main_align {
		case .Start:
		case .Center:
			pos += (avail - used) / 2
		case .End:
			pos += avail - used
		}
	}
	for k, i in ws {
		cross_avail := b.vertical ? inner.w : inner.h
		cross_pref := b.vertical ? ps[i].w : ps[i].h
		cs := k.stretch ? cross_avail : min(cross_pref, cross_avail)
		if b.vertical {
			widget_arrange(ctx, k, {inner.x, pos, cs, sizes[i]})
		} else {
			widget_arrange(ctx, k, {pos, inner.y, sizes[i], cs})
		}
		pos += sizes[i] + b.gap
	}
}

// -------------------------------------------------------------- grid --

// Table layout: children are added row-major into `cols` columns.
Grid :: struct {
	using widget: Widget,
	kids:         [dynamic]^Widget,
	cols:         int,
	gap_x, gap_y: int,
}

new_grid :: proc(
	cols: int,
	allocator := context.allocator,
	loc := #caller_location,
) -> ^Grid {
	g := new_widget(Grid, allocator, loc)
	g.kids = make([dynamic]^Widget, allocator, loc)
	g.cols = max(cols, 1)
	g.gap_x = 1
	return g
}

// Add the next cell (the grid takes ownership).
grid_add :: proc(g: ^Grid, w: ^$T) -> ^T {
	append(&g.kids, w)
	w.parent = g
	return w
}

// Add a child to a box or grid.
add :: proc {
	box_add,
	grid_add,
}

@(private = "file")
Grid_Table :: struct {
	cw, rh, wx, wy: []int,
	ps:             []Size,
}

@(private = "file")
grid_table :: proc(ctx: ^Context, g: ^Grid) -> (t: Grid_Table) {
	n := len(g.kids)
	rows := (n + g.cols - 1) / g.cols
	t.cw = make([]int, g.cols, context.temp_allocator)
	t.wx = make([]int, g.cols, context.temp_allocator)
	t.rh = make([]int, rows, context.temp_allocator)
	t.wy = make([]int, rows, context.temp_allocator)
	t.ps = make([]Size, n, context.temp_allocator)
	for k, i in g.kids {
		s := k.hidden ? Size{} : widget_measure(ctx, k)
		t.ps[i] = s
		c, r := i % g.cols, i / g.cols
		t.cw[c] = max(t.cw[c], s.w)
		t.rh[r] = max(t.rh[r], s.h)
		if !k.hidden {
			t.wx[c] = max(t.wx[c], k.weight_x)
			t.wy[r] = max(t.wy[r], k.weight_y)
		}
	}
	return
}

grid_measure :: proc(ctx: ^Context, g: ^Grid) -> Size {
	t := grid_table(ctx, g)
	return {
		math.sum(t.cw) + g.gap_x * max(0, len(t.cw) - 1),
		math.sum(t.rh) + g.gap_y * max(0, len(t.rh) - 1),
	}
}

grid_arrange :: proc(ctx: ^Context, g: ^Grid) {
	r := g.rect
	t := grid_table(ctx, g)
	cw := distribute(t.cw, t.wx, r.w, g.gap_x)
	rh := distribute(t.rh, t.wy, r.h, g.gap_y)
	y := r.y
	for row in 0 ..< len(rh) {
		x := r.x
		for col in 0 ..< g.cols {
			i := row * g.cols + col
			if i < len(g.kids) && !g.kids[i].hidden {
				k := g.kids[i]
				w := k.stretch ? cw[col] : min(t.ps[i].w, cw[col])
				h := k.stretch ? rh[row] : min(t.ps[i].h, rh[row])
				widget_arrange(ctx, k, {x, y, w, h})
			}
			x += cw[col] + g.gap_x
		}
		y += rh[row] + g.gap_y
	}
}

// ------------------------------------------------------------ spacer --

// Empty flexible space.
Spacer :: struct {
	using widget: Widget,
	w, h:         int,
}

new_spacer :: proc(
	w := 0,
	h := 0,
	weight := 0,
	allocator := context.allocator,
	loc := #caller_location,
) -> ^Spacer {
	s := new_widget(Spacer, allocator, loc)
	s.w, s.h = w, h
	s.weight_x, s.weight_y = weight, weight
	s.stretch = false
	return s
}
