package main

import (
	"fmt"
	"log"
	"runtime"
	"sync/atomic"
	"time"

	"github.com/mvkvl/2fa/gui/internal/desktop"
	"github.com/mvkvl/2fa/internal/core"
	"github.com/mvkvl/2fa/internal/service"
	"github.com/wailsapp/wails/v3/pkg/application"
	"github.com/wailsapp/wails/v3/pkg/events"
)

type App struct {
	wails        *application.App
	window       *application.WebviewWindow
	service      *service.Service
	desktop      *desktop.Desktop
	tray         *application.SystemTray
	trayUnlocked []byte
	trayLocked   []byte
	watcher      *vaultWatcher
	// ready is set once Wails has a main loop. Before that, InvokeSync would
	// block forever, so platform window tweaks must be skipped.
	ready atomic.Bool
}

func (a *App) startVaultWatcher() {
	path := a.service.VaultPath()
	if path == "" {
		return
	}
	watcher, err := startVaultWatcher(path, a.handleVaultFileChange)
	if err != nil {
		log.Printf("2fa: не удалось запустить наблюдение за хранилищем: %v", err)
		return
	}
	a.watcher = watcher
}

func (a *App) stopVaultWatcher() {
	if a.watcher == nil {
		return
	}
	a.watcher.Close()
	a.watcher = nil
}

func (a *App) handleVaultFileChange() {
	if _, err := a.service.Reload(); err != nil {
		// The vault may have been rekeyed or replaced by another process.
		// Drop the cached key so the user is asked to unlock again.
		log.Printf("2fa: не удалось перечитать хранилище: %v", err)
		a.service.Lock()
	}
	a.rebuildTray()
	if a.wails != nil {
		a.wails.Event.Emit("vault-changed")
	}
}

func (a *App) setupTray() {
	a.tray = a.wails.SystemTray.New()
	a.rebuildTray()
}

func (a *App) showWindow() {
	// На Wayland у приложения нет API для переноса окна между рабочими
	// столами. Вместо этого окно уничтожается при закрытии и создаётся
	// заново при открытии — композитор размещает новое окно на текущем столе.
	if windowNeedsRecreateOnHide() && a.window == nil {
		a.window = a.createWindow(false)
		if a.desktop != nil {
			a.desktop.SetWindow(a.window)
		}
	}
	if a.window == nil {
		return
	}
	if a.ready.Load() {
		moveWindowToCurrentDesktop(a.window)
	}
	setMacOSActivationPolicy(true)
	a.window.Show()
	a.window.Focus()
}

func (a *App) createWindow(hidden bool) *application.WebviewWindow {
	window := a.wails.Window.NewWithOptions(application.WebviewWindowOptions{
		Name:          "main",
		Title:         "2fa",
		Width:         660,
		Height:        780,
		MinWidth:      560,
		MinHeight:     600,
		DisableResize: true,
		// The frontend draws its own title bar and close button.
		Frameless:        true,
		Hidden:           hidden,
		URL:              "/",
		BackgroundColour: application.NewRGB(15, 21, 28),
	})

	window.RegisterHook(events.Common.WindowClosing, func(e *application.WindowEvent) {
		if windowNeedsRecreateOnHide() {
			a.forgetWindow()
			return // не отменяем закрытие: Wails уничтожит окно
		}
		e.Cancel()
		window.Hide()
		setMacOSActivationPolicy(false)
	})

	return window
}

func (a *App) forgetWindow() {
	a.window = nil
	if a.desktop != nil {
		a.desktop.SetWindow(nil)
	}
}

func (a *App) updateTrayIcon(status service.Status) {
	if a.tray == nil {
		return
	}
	icon := a.trayUnlocked
	tooltip := "2fa"
	if !status.Exists || status.Locked {
		icon = a.trayLocked
		tooltip = "2fa — заблокирован"
	} else {
		tooltip = fmt.Sprintf("2fa — аккаунтов: %d", status.AccountCount)
	}
	if runtime.GOOS == "darwin" {
		a.tray.SetTemplateIcon(icon)
	} else {
		a.tray.SetIcon(icon)
	}
	a.tray.SetTooltip(tooltip)
}

func (a *App) rebuildTray() {
	if a.wails == nil || a.tray == nil {
		return
	}
	status := a.service.Status()
	menu := a.wails.NewMenu()

	if !status.Exists {
		menu.Add("Создать хранилище…").OnClick(func(*application.Context) {
			a.showWindow()
		})
	} else if status.Locked {
		menu.Add("Разблокировать…").OnClick(func(*application.Context) {
			if status.Provider == core.ProviderKeyring && core.KeyringAvailable() {
				if _, err := a.service.Unlock(""); err == nil {
					a.rebuildTray()
					a.wails.Event.Emit("vault-changed")
					return
				}
			}
			a.showWindow()
		})
	} else {
		favorites, err := a.service.Favorites()
		if err == nil {
			for _, account := range favorites {
				name := account.Name
				menu.Add(name).OnClick(func(*application.Context) {
					a.copyFavorite(name)
				})
			}
		}
		menu.AddSeparator()
		menu.Add("Заблокировать").OnClick(func(*application.Context) {
			a.service.Lock()
			a.rebuildTray()
			a.wails.Event.Emit("vault-changed")
		})
	}

	menu.AddSeparator()
	menu.Add("Открыть").OnClick(func(*application.Context) {
		a.showWindow()
	})
	menu.Add("Выход").OnClick(func(*application.Context) {
		a.wails.Quit()
	})

	a.tray.SetMenu(menu)
	a.updateTrayIcon(status)
}

func (a *App) copyFavorite(name string) {
	if a.desktop == nil {
		return
	}
	if _, err := a.desktop.CopyCode(name); err != nil {
		a.flashTray("!")
		return
	}
	a.flashTray("✓")
}

func (a *App) flashTray(text string) {
	if a.tray == nil {
		return
	}
	a.tray.SetLabel(text)
	time.AfterFunc(1500*time.Millisecond, func() {
		a.tray.SetLabel("")
	})
}
