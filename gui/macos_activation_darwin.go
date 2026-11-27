//go:build darwin

package main

/*
#cgo CFLAGS: -x objective-c
#cgo LDFLAGS: -framework Cocoa
#import <Cocoa/Cocoa.h>

static void set2FAActivationPolicy(int regular) {
	[NSApplication sharedApplication];
	NSApplicationActivationPolicy policy = regular
		? NSApplicationActivationPolicyRegular
		: NSApplicationActivationPolicyAccessory;
	[NSApp setActivationPolicy:policy];
	if (regular) {
		[NSApp activateIgnoringOtherApps:YES];
	}
}

// Make the window follow the user instead of dragging the user to the Space
// where the window was last shown. Wails 3.1 exposes this option in its
// options struct but never applies it, so we do it here.
static void set2FAWindowCollectionBehavior(void *window) {
	if (window == NULL) {
		return;
	}
	NSWindow *w = (NSWindow *)window;
	w.collectionBehavior |= NSWindowCollectionBehaviorMoveToActiveSpace;
}
*/
import "C"

import "github.com/wailsapp/wails/v3/pkg/application"

func setMacOSActivationPolicy(regular bool) {
	value := C.int(0)
	if regular {
		value = 1
	}
	C.set2FAActivationPolicy(value)
}

func moveWindowToCurrentDesktop(window application.Window) {
	if window == nil {
		return
	}
	ptr := window.NativeWindow()
	if ptr == nil {
		return
	}
	application.InvokeSync(func() {
		C.set2FAWindowCollectionBehavior(ptr)
	})
}
