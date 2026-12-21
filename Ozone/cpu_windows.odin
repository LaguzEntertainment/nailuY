package ozone

import win "core:sys/windows"

process_seconds :: proc() -> f64 {
	a, b, k, u: win.FILETIME
	if !win.GetProcessTimes(win.GetCurrentProcess(), &a, &b, &k, &u) do return -1
	return f64(transmute(u64)k + transmute(u64)u) / 1e7
}
