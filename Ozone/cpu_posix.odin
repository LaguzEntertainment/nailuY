#+build !windows
package ozone

import "core:c/libc"

process_seconds :: proc() -> f64 {
	return f64(libc.clock()) / f64(libc.CLOCKS_PER_SEC)
}
