//go:build linux && (!cgo || gtk3 || android || server || purego)

package main

import "github.com/wailsapp/wails/v3/pkg/application"

// Without CGO (or with the GTK3 backend) we cannot query the native X11
// window. Wayland is handled by recreating the window on show.
func moveWindowToCurrentDesktop(application.Window) {}
