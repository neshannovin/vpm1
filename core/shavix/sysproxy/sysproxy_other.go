//go:build !windows

// Package sysproxy manages the operating system proxy (Windows only for now).
package sysproxy

import "errors"

// DefaultBypass keeps LAN and loopback traffic direct.
const DefaultBypass = "localhost;127.*;10.*;192.168.*;<local>"

// Supported reports whether system proxy control is available.
func Supported() bool { return false }

// Enable is unsupported on this platform.
func Enable(httpAddr, socksAddr, backupFile string) error {
	return errors.New("system proxy control is not supported on this platform")
}

// Disable is a no-op on this platform.
func Disable(backupFile string) error { return nil }

// RestoreIfStale is a no-op on this platform.
func RestoreIfStale(backupFile string) bool { return false }
