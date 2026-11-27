//go:build windows

package main

import (
	"syscall"
	"unsafe"

	"github.com/wailsapp/wails/v3/pkg/application"
)

// IVirtualDesktopManager is available on Windows 10+. It lets us move the
// window to the desktop the user is currently on before showing it.
type virtualDesktopManagerVtbl struct {
	QueryInterface                  uintptr
	AddRef                          uintptr
	Release                         uintptr
	IsWindowOnCurrentVirtualDesktop uintptr
	GetWindowDesktopId              uintptr
	MoveWindowToDesktop             uintptr
}

type virtualDesktopManager struct {
	vtbl *virtualDesktopManagerVtbl
}

var (
	ole32  = syscall.NewLazyDLL("ole32.dll")
	user32 = syscall.NewLazyDLL("user32.dll")

	procCoInitializeEx      = ole32.NewProc("CoInitializeEx")
	procCoUninitialize      = ole32.NewProc("CoUninitialize")
	procCoCreateInstance    = ole32.NewProc("CoCreateInstance")
	procGetForegroundWindow = user32.NewProc("GetForegroundWindow")
	procFindWindowW         = user32.NewProc("FindWindowW")
)

var (
	clsidVirtualDesktopManager = syscall.GUID{
		Data1: 0xaa509086,
		Data2: 0x5ca9,
		Data3: 0x4c25,
		Data4: [8]byte{0x8f, 0x95, 0x58, 0x9d, 0x3c, 0x07, 0xb4, 0x8a},
	}
	iidVirtualDesktopManager = syscall.GUID{
		Data1: 0xa5cd92ff,
		Data2: 0x29be,
		Data3: 0x454c,
		Data4: [8]byte{0x8d, 0x04, 0xd8, 0x28, 0x79, 0xfb, 0x3f, 0x1b},
	}
)

func moveWindowToCurrentDesktop(window application.Window) {
	if window == nil {
		return
	}
	hwnd := uintptr(window.NativeWindow())
	if hwnd == 0 {
		return
	}
	application.InvokeSync(func() {
		moveHwndToCurrentVirtualDesktop(hwnd)
	})
}

func moveHwndToCurrentVirtualDesktop(hwnd uintptr) {
	// CoInitializeEx returns S_OK/S_FALSE when COM is ready on this thread,
	// or RPC_E_CHANGED_MODE when it is already initialized in another mode.
	// Only a successful call needs a matching CoUninitialize.
	hrInit, _, _ := procCoInitializeEx.Call(0, 2) // COINIT_APARTMENTTHREADED
	if int32(hrInit) >= 0 {
		defer procCoUninitialize.Call()
	}

	var unknown unsafe.Pointer
	hr, _, _ := procCoCreateInstance.Call(
		uintptr(unsafe.Pointer(&clsidVirtualDesktopManager)),
		0,
		23, // CLSCTX_ALL
		uintptr(unsafe.Pointer(&iidVirtualDesktopManager)),
		uintptr(unsafe.Pointer(&unknown)),
	)
	if int32(hr) < 0 || unknown == nil {
		return
	}
	vdm := (*virtualDesktopManager)(unknown)
	defer syscall.SyscallN(vdm.vtbl.Release, uintptr(unsafe.Pointer(vdm)))

	var onCurrent int32
	hr, _, _ = syscall.SyscallN(vdm.vtbl.IsWindowOnCurrentVirtualDesktop,
		uintptr(unsafe.Pointer(vdm)), hwnd, uintptr(unsafe.Pointer(&onCurrent)))
	if int32(hr) >= 0 && onCurrent != 0 {
		return
	}

	current, ok := currentVirtualDesktopID(vdm)
	if !ok {
		return
	}
	syscall.SyscallN(vdm.vtbl.MoveWindowToDesktop,
		uintptr(unsafe.Pointer(vdm)), hwnd, uintptr(unsafe.Pointer(&current)))
}

// currentVirtualDesktopID uses a window that is already on the active desktop
// (the foreground window, or the taskbar as a fallback) to learn its GUID.
func currentVirtualDesktopID(vdm *virtualDesktopManager) (syscall.GUID, bool) {
	var id syscall.GUID

	hwnd, _, _ := procGetForegroundWindow.Call()
	if hwnd == 0 {
		name, err := syscall.UTF16PtrFromString("Shell_TrayWnd")
		if err != nil {
			return id, false
		}
		hwnd, _, _ = procFindWindowW.Call(uintptr(unsafe.Pointer(name)), 0)
	}
	if hwnd == 0 {
		return id, false
	}

	hr, _, _ := syscall.SyscallN(vdm.vtbl.GetWindowDesktopId,
		uintptr(unsafe.Pointer(vdm)), hwnd, uintptr(unsafe.Pointer(&id)))
	return id, int32(hr) >= 0
}
