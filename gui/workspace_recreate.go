package main

import (
	"os"
	"runtime"
)

// windowNeedsRecreateOnHide reports whether the platform has no way to move
// an existing window to the active workspace. Wayland has no protocol for
// that, so there we destroy the window on close and create a new one on show.
func windowNeedsRecreateOnHide() bool {
	if runtime.GOOS != "linux" {
		return false
	}
	if os.Getenv("XDG_SESSION_TYPE") == "wayland" {
		return true
	}
	return os.Getenv("WAYLAND_DISPLAY") != "" && os.Getenv("DISPLAY") == ""
}
