package ui

import "core:fmt"
import "core:math"
import "core:strconv"
import "core:strings"
import rl "vendor:raylib"

// Only store the text across frames. Many panel values are stack locals
// converted from integers, so a saved pointer would expire after drawing.
Number_Edit :: struct {
	id: u64,
	buf: [24]u8,
	n, caret, anchor, first: int,
	drag: bool,
}

@(private)
number_begin :: proc(id: u64, value: f32) -> (e: Number_Edit) {
	e.id = id
	e.n = len(fmt.bprintf(e.buf[:], "%.6g", value))
	e.caret = e.n // first click selects the whole value
	return
}

@(private)
number_replace :: proc(e: ^Number_Edit, text: string) {
	a, b := min(e.caret, e.anchor), max(e.caret, e.anchor)
	if e.n - (b-a) + len(text) > len(e.buf) do return
	tmp := e.buf
	for c, i in text {
		if c == ',' do tmp[a+i] = '.'
		else if c >= '0' && c <= '9' || c == '-' || c == '.' do tmp[a+i] = u8(c)
		else do return
	}
	copy(tmp[a+len(text):], e.buf[b:e.n])
	n := e.n - (b-a) + len(text)
	dot := false
	for c, i in tmp[:n] {
		if c == '-' && i != 0 || c == '.' && dot do return
		if c == '.' do dot = true
	}
	e.buf, e.n = tmp, n
	e.anchor, e.caret = a+len(text), a+len(text)
}

@(private)
number_keys :: proc(e: ^Number_Edit) {
	key :: proc(k: rl.KeyboardKey) -> bool { return rl.IsKeyPressed(k) || rl.IsKeyPressedRepeat(k) }
	ctrl := rl.IsKeyDown(.LEFT_CONTROL) || rl.IsKeyDown(.RIGHT_CONTROL)
	when ODIN_OS == .Darwin { ctrl = ctrl || rl.IsKeyDown(.LEFT_SUPER) || rl.IsKeyDown(.RIGHT_SUPER) }
	shift := rl.IsKeyDown(.LEFT_SHIFT) || rl.IsKeyDown(.RIGHT_SHIFT)
	if ctrl && rl.IsKeyPressed(.A) do e.anchor, e.caret = 0, e.n
	a, b := min(e.anchor, e.caret), max(e.anchor, e.caret)
	if ctrl && a < b && (rl.IsKeyPressed(.C) || rl.IsKeyPressed(.X)) {
		rl.SetClipboardText(strings.clone_to_cstring(string(e.buf[a:b]), context.temp_allocator))
		if rl.IsKeyPressed(.X) do number_replace(e, "")
	}
	if ctrl && rl.IsKeyPressed(.V) {
		if s := rl.GetClipboardText(); s != nil do number_replace(e, strings.trim_space(string(s)))
	}
	pos := -1
	switch {
	case key(.HOME): pos = 0
	case key(.END): pos = e.n
	case key(.LEFT): pos = !shift && a < b ? a : max(0, e.caret-1)
	case key(.RIGHT): pos = !shift && a < b ? b : min(e.n, e.caret+1)
	case key(.BACKSPACE):
		if e.anchor == e.caret do e.anchor = max(0, e.caret-1)
		number_replace(e, "")
	case key(.DELETE):
		if e.anchor == e.caret do e.anchor = min(e.n, e.caret+1)
		number_replace(e, "")
	}
	if pos >= 0 {
		e.caret = pos
		if !shift do e.anchor = pos
	}
	for c := rl.GetCharPressed(); c != 0; c = rl.GetCharPressed() {
		if !ctrl && c < 128 { ch := [1]u8{u8(c)}; number_replace(e, string(ch[:])) }
	}
}

@(private)
number_draw :: proc(e: ^Number_Edit, box: rl.Rectangle, ty: f32, unit: string, m: [2]f32, clicked: bool) {
	s := string(e.buf[:e.n])
	x := box.x + 6
	width := box.width - 14
	if unit != "" && text_width(s) + text_width(unit) + 6 <= width {
		draw_text(unit, box.x + box.width - 8 - text_width(unit), ty, FONT_SIZE, ACCENT_DIM)
	}
	e.first = min(e.first, e.caret)
	if clicked do e.drag = true
	if !rl.IsMouseButtonDown(.LEFT) do e.drag = false
	if e.drag {
		i := e.first
		for i < e.n && x + text_width(s[e.first:i]) + text_width(s[i:i+1])/2 < m.x do i += 1
		if m.x < x do i = max(0, i-1)
		e.caret = i
		if clicked do e.anchor = i
	}
	e.first = min(e.first, e.caret)
	for e.first < e.caret && text_width(s[e.first:e.caret]) > width do e.first += 1
	for e.first > 0 && text_width(s[e.first-1:e.n]) <= width do e.first -= 1
	end := e.n
	for end > e.caret && text_width(s[e.first:end]) > width do end -= 1
	a := clamp(min(e.caret, e.anchor), e.first, end)
	b := clamp(max(e.caret, e.anchor), a, end)
	if a < b {
		left := x + text_width(s[e.first:a])
		rl.DrawRectangleRec({left, ty, x+text_width(s[e.first:b])-left, FONT_SIZE}, ACCENT_MID)
	}
	draw_text(s[e.first:end], x, ty, FONT_SIZE, ACCENT_BRIGHT)
	if a == b && int(rl.GetTime()*2.5)%2 == 0 do rl.DrawRectangleRec({x+text_width(s[e.first:e.caret]), ty+1, 2, FONT_SIZE-2}, ACCENT_BRIGHT)
}

@(private)
number_commit :: proc(e: ^Number_Edit, value: ^f32, lo, hi, step, scale: f32) {
	n, ok := strconv.parse_f32(string(e.buf[:e.n]))
	if !ok || scale == 0 do return
	v := n / scale
	if step > 0 do v = math.round(v / step) * step
	value^ = clamp(v, lo, hi)
}
