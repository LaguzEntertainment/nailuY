package ozone

import x "vendor:x11/xlib"

// Raylib already owns GLFW and its connection. A separate X client would
// consume the click instead of delivering it to the model view.
foreign {
	glfwGetPlatform :: proc "c" () -> i32 ---
	glfwGetX11Display :: proc "c" () -> ^x.Display ---
	glfwGetCurrentContext :: proc "c" () -> rawptr ---
	glfwGetX11Window :: proc "c" (window: rawptr) -> x.Window ---
}

@(private = "file")
edge_display: ^x.Display

// Some X11 desktop managers bind Alt+button to moving windows. Capture
// only while previewing with Alt in the focused model view. No confinement.
edge_alt_capture :: proc(active: bool) {
	if !active {
		if edge_display != nil {
			x.UngrabPointer(edge_display, x.CurrentTime)
			x.Flush(edge_display)
			edge_display = nil
		}
		return
	}
	GLFW_PLATFORM_X11 :: 0x00060004
	if edge_display != nil || glfwGetPlatform() != GLFW_PLATFORM_X11 do return
	display := glfwGetX11Display()
	if display == nil do return
	window := glfwGetX11Window(glfwGetCurrentContext())
	if window == 0 do return
	mask := x.EventMask{.ButtonPress, .ButtonRelease, .PointerMotion, .EnterWindow, .LeaveWindow}
	if x.GrabPointer(display, window, true, mask, .GrabModeAsync, .GrabModeAsync, 0, 0, x.CurrentTime) == 0 {
		edge_display = display
	}
}
