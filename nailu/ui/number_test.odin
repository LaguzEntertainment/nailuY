package ui

import "core:testing"

@(test)
number_editing :: proc(t: ^testing.T) {
	e := number_begin(1, 2048)
	number_replace(&e, "512")
	testing.expect_value(t, string(e.buf[:e.n]), "512")
	e.caret, e.anchor = 2, 1
	number_replace(&e, "0")
	testing.expect_value(t, string(e.buf[:e.n]), "502")
	e.caret, e.anchor = 0, e.n
	number_replace(&e, "0,45")
	testing.expect_value(t, string(e.buf[:e.n]), "0.45")
	number_replace(&e, ".")
	number_replace(&e, "bad paste")
	testing.expect_value(t, string(e.buf[:e.n]), "0.45")
	v: f32
	number_commit(&e, &v, 0, 1, 0, 1)
	testing.expect_value(t, v, f32(0.45))
	e = number_begin(2, 95)
	number_commit(&e, &v, 0, 0.2, 0.01, 100)
	testing.expect_value(t, v, f32(0.2))
	number_replace(&e, "")
	number_commit(&e, &v, 0, 1, 0, 1)
	testing.expect_value(t, v, f32(0.2))
}
