//go:build linux && cgo && !gtk3 && !android && !server && !purego

package main

/*
#cgo pkg-config: gtk4
#cgo LDFLAGS: -lX11

#include <string.h>
#include <gtk/gtk.h>
#include <gdk/x11/gdkx.h>
#include <X11/Xlib.h>
#include <X11/Xatom.h>

// Move a GTK window to the workspace the user is currently on before it is
// shown. Without this, re-showing a hidden window can switch the user back to
// the workspace where the window was last visible.
static void move_gtk_window_to_current_desktop(void *native) {
	if (native == NULL) {
		return;
	}

	GtkWidget *widget = GTK_WIDGET(native);
	GdkSurface *surface = gtk_native_get_surface(GTK_NATIVE(widget));
	if (surface == NULL) {
		// A hidden window may not be realized yet. Realizing creates the
		// GdkSurface without mapping the window.
		gtk_widget_realize(widget);
		surface = gtk_native_get_surface(GTK_NATIVE(widget));
	}
	if (surface == NULL || !GDK_IS_X11_SURFACE(surface)) {
		return; // Wayland: no portable way to move a window between workspaces.
	}

	GdkDisplay *display = gdk_surface_get_display(surface);
	if (display == NULL || !GDK_IS_X11_DISPLAY(display)) {
		return;
	}
	Display *xdisplay = gdk_x11_display_get_xdisplay(display);
	Window xwindow = gdk_x11_surface_get_xid(surface);
	if (xdisplay == NULL || xwindow == 0) {
		return;
	}

	Window root = DefaultRootWindow(xdisplay);
	Atom currentAtom = XInternAtom(xdisplay, "_NET_CURRENT_DESKTOP", False);
	Atom desktopAtom = XInternAtom(xdisplay, "_NET_WM_DESKTOP", False);
	if (currentAtom == None || desktopAtom == None) {
		return; // Window manager does not implement EWMH.
	}

	Atom type = None;
	int format = 0;
	unsigned long nitems = 0;
	unsigned long after = 0;
	unsigned char *data = NULL;
	if (XGetWindowProperty(xdisplay, root, currentAtom, 0, 1, False,
	                       XA_CARDINAL, &type, &format, &nitems, &after, &data) != Success
	    || data == NULL || nitems == 0) {
		if (data != NULL) {
			XFree(data);
		}
		return;
	}
	unsigned long desktop = 0;
	if (format == 32 && type == XA_CARDINAL) {
		desktop = ((unsigned long *)data)[0];
	}
	XFree(data);
	if (desktop == 0xFFFFFFFFUL) {
		return; // Sticky window: already on all desktops.
	}

	if (!gtk_widget_get_visible(widget)) {
		// For an unmapped window the property is read by the WM at map time;
		// a ClientMessage may be ignored while the window is withdrawn.
		unsigned char value[4];
		value[0] = (unsigned char)(desktop & 0xFF);
		value[1] = (unsigned char)((desktop >> 8) & 0xFF);
		value[2] = (unsigned char)((desktop >> 16) & 0xFF);
		value[3] = (unsigned char)((desktop >> 24) & 0xFF);
		XChangeProperty(xdisplay, xwindow, desktopAtom, XA_CARDINAL, 32,
		                PropModeReplace, value, 1);
	} else {
		XEvent event;
		memset(&event, 0, sizeof(event));
		event.xclient.type = ClientMessage;
		event.xclient.window = xwindow;
		event.xclient.message_type = desktopAtom;
		event.xclient.format = 32;
		event.xclient.data.l[0] = (long)desktop;
		event.xclient.data.l[1] = 1; // source: application
		XSendEvent(xdisplay, root, False,
		           SubstructureRedirectMask | SubstructureNotifyMask, &event);
	}
	XFlush(xdisplay);
}
*/
import "C"

import "github.com/wailsapp/wails/v3/pkg/application"

func moveWindowToCurrentDesktop(window application.Window) {
	if window == nil {
		return
	}
	ptr := window.NativeWindow()
	if ptr == nil {
		return
	}
	application.InvokeSync(func() {
		C.move_gtk_window_to_current_desktop(ptr)
	})
}
