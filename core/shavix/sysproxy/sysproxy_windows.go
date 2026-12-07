//go:build windows

// Package sysproxy manages the Windows (WinINet) system proxy. The previous
// settings are backed up to disk before changing them, so they are restored
// even after a crash or forced kill (RestoreIfStale runs on next launch).
// MIT License.
package sysproxy

import (
	"encoding/json"
	"errors"
	"os"
	"strings"

	"golang.org/x/sys/windows"
	"golang.org/x/sys/windows/registry"
)

const internetSettings = `Software\Microsoft\Windows\CurrentVersion\Internet Settings`

const (
	optionSettingsChanged = 39
	optionRefresh         = 37
)

var (
	wininet             = windows.NewLazySystemDLL("wininet.dll")
	procInternetSetOpts = wininet.NewProc("InternetSetOptionW")
)

type backup struct {
	Enable      uint32 `json:"enable"`
	Server      string `json:"server"`
	HasServer   bool   `json:"hasServer"`
	Override    string `json:"override"`
	HasOverride bool   `json:"hasOverride"`
}

// DefaultBypass keeps LAN and loopback traffic direct.
const DefaultBypass = "localhost;127.*;10.*;172.16.*;172.17.*;172.18.*;172.19.*;172.20.*;172.21.*;172.22.*;172.23.*;172.24.*;172.25.*;172.26.*;172.27.*;172.28.*;172.29.*;172.30.*;172.31.*;192.168.*;<local>"

// Supported reports whether system proxy control is available.
func Supported() bool { return true }

func notify() {
	if err := procInternetSetOpts.Find(); err != nil {
		return
	}
	_, _, _ = procInternetSetOpts.Call(0, optionSettingsChanged, 0, 0)
	_, _, _ = procInternetSetOpts.Call(0, optionRefresh, 0, 0)
}

// Enable points the system proxy at Shavix. httpAddr may be empty (SOCKS only).
func Enable(httpAddr, socksAddr, backupFile string) error {
	k, err := registry.OpenKey(registry.CURRENT_USER, internetSettings, registry.QUERY_VALUE|registry.SET_VALUE)
	if err != nil {
		return err
	}
	defer k.Close()

	if _, statErr := os.Stat(backupFile); errors.Is(statErr, os.ErrNotExist) {
		var b backup
		if v, _, err := k.GetIntegerValue("ProxyEnable"); err == nil {
			b.Enable = uint32(v)
		}
		if v, _, err := k.GetStringValue("ProxyServer"); err == nil {
			b.Server, b.HasServer = v, true
		}
		if v, _, err := k.GetStringValue("ProxyOverride"); err == nil {
			b.Override, b.HasOverride = v, true
		}
		raw, _ := json.Marshal(b)
		if err := os.WriteFile(backupFile, raw, 0o600); err != nil {
			return err
		}
	}

	parts := []string{}
	if httpAddr != "" {
		parts = append(parts, "http="+httpAddr, "https="+httpAddr)
	}
	if socksAddr != "" {
		parts = append(parts, "socks="+socksAddr)
	}
	if len(parts) == 0 {
		return errors.New("no proxy address")
	}
	if err := k.SetStringValue("ProxyServer", strings.Join(parts, ";")); err != nil {
		return err
	}
	if err := k.SetStringValue("ProxyOverride", DefaultBypass); err != nil {
		return err
	}
	if err := k.SetDWordValue("ProxyEnable", 1); err != nil {
		return err
	}
	notify()
	return nil
}

// Disable restores the settings captured by Enable (or just turns the proxy
// off when no backup exists).
func Disable(backupFile string) error {
	k, err := registry.OpenKey(registry.CURRENT_USER, internetSettings, registry.QUERY_VALUE|registry.SET_VALUE)
	if err != nil {
		return err
	}
	defer k.Close()

	raw, readErr := os.ReadFile(backupFile)
	if readErr != nil {
		_ = k.SetDWordValue("ProxyEnable", 0)
		notify()
		return nil
	}
	var b backup
	if err := json.Unmarshal(raw, &b); err != nil {
		_ = k.SetDWordValue("ProxyEnable", 0)
	} else {
		_ = k.SetDWordValue("ProxyEnable", b.Enable)
		if b.HasServer {
			_ = k.SetStringValue("ProxyServer", b.Server)
		} else {
			_ = k.DeleteValue("ProxyServer")
		}
		if b.HasOverride {
			_ = k.SetStringValue("ProxyOverride", b.Override)
		} else {
			_ = k.DeleteValue("ProxyOverride")
		}
	}
	_ = os.Remove(backupFile)
	notify()
	return nil
}

// RestoreIfStale restores settings left behind by a crashed session.
func RestoreIfStale(backupFile string) bool {
	if _, err := os.Stat(backupFile); err != nil {
		return false
	}
	return Disable(backupFile) == nil
}
