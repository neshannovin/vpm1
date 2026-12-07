// Package mobile is the gomobile binding used by the Shavix Android app.
//
// Build: gomobile bind -target=android -androidapi 24 -javapkg=app.shavix.core -o shavix.aar ./mobile
// Java/Kotlin: app.shavix.core.mobile.Mobile.start(...)
//
// VPN mode wires Android's TUN fd into tun2socks (gVisor netstack), which
// forwards every TCP flow and DNS datagram to the engine's local SOCKS5
// listener. The app itself is excluded from the VPN (addDisallowedApplication)
// so the engine's resolver sockets never loop back into the tunnel.
//
// MIT License.
package mobile

import (
	"encoding/json"
	"errors"
	"fmt"
	"net"
	"strconv"
	"sync"
	"time"

	"github.com/xjasonlyu/tun2socks/v2/engine"

	"shavix-core/internal/logger"
	shavix "shavix-core/shavix/engine"
	"shavix-core/shavix/profile"
)

var (
	mu        sync.Mutex
	mgr       *shavix.Manager
	tunActive bool
)

// Init prepares the engine with the app's private files directory.
func Init(dataDir string) error {
	mu.Lock()
	defer mu.Unlock()
	if dataDir == "" {
		return errors.New("empty data dir")
	}
	if mgr == nil {
		logger.SetConsoleEnabled(false)
		mgr = shavix.New(shavix.Options{DataDir: dataDir, Platform: "android"})
	}
	return nil
}

func manager() (*shavix.Manager, error) {
	mu.Lock()
	defer mu.Unlock()
	if mgr == nil {
		return nil, errors.New("mobile.Init was not called")
	}
	return mgr, nil
}

// StartProxy runs the tunnel as a local SOCKS5/HTTP proxy only.
func StartProxy(profileJSON string) error {
	m, err := manager()
	if err != nil {
		return err
	}
	p, err := profile.Parse([]byte(profileJSON))
	if err != nil {
		return err
	}
	stopTun()
	return m.Start(p)
}

// StartVPN runs the tunnel and routes the whole device through it.
// tunFd must be a detached TUN file descriptor (Go takes ownership).
func StartVPN(profileJSON string, tunFd int, mtu int) error {
	m, err := manager()
	if err != nil {
		return err
	}
	if tunFd <= 0 {
		return errors.New("invalid TUN file descriptor")
	}
	if mtu <= 0 {
		mtu = 1500
	}
	p, err := profile.Parse([]byte(profileJSON))
	if err != nil {
		return err
	}
	// The engine must listen on loopback for tun2socks.
	p.ListenIP = "127.0.0.1"
	if err := m.Start(p); err != nil {
		return err
	}

	stopTun()
	key := &engine.Key{
		MTU:        mtu,
		Proxy:      "socks5://" + net.JoinHostPort("127.0.0.1", strconv.Itoa(p.SocksPort)),
		Device:     fmt.Sprintf("fd://%d", tunFd),
		LogLevel:   "warn",
		UDPTimeout: 60 * time.Second,
		// Larger windows keep the DNS tunnel's long RTT from throttling TCP.
		TCPModerateReceiveBuffer: true,
	}
	if err := startTun(key); err != nil {
		m.Stop()
		return err
	}
	return nil
}

func startTun(key *engine.Key) (err error) {
	mu.Lock()
	defer mu.Unlock()
	defer func() {
		if r := recover(); r != nil {
			err = fmt.Errorf("tun2socks failed: %v", r)
		}
	}()
	engine.Insert(key)
	engine.Start()
	tunActive = true
	return nil
}

func stopTun() {
	mu.Lock()
	defer mu.Unlock()
	if !tunActive {
		return
	}
	func() {
		defer func() { _ = recover() }()
		engine.Stop()
	}()
	tunActive = false
}

// Stop stops the tunnel (and the TUN bridge, if any).
func Stop() {
	stopTun()
	if m, err := manager(); err == nil {
		m.Stop()
	}
}

// NetworkChanged must be called from a ConnectivityManager callback.
func NetworkChanged() {
	if m, err := manager(); err == nil {
		m.NetworkChanged()
	}
}

// Status returns the live status JSON.
func Status() string {
	m, err := manager()
	if err != nil {
		return `{"state":"idle"}`
	}
	raw, _ := json.Marshal(m.Status())
	return string(raw)
}

// Logs returns log lines with seq > after as a JSON array.
func Logs(after int64, max int) string {
	m, err := manager()
	if err != nil || after < 0 {
		return "[]"
	}
	raw, _ := json.Marshal(m.Logs(uint64(after), max))
	return string(raw)
}

// ClearLogs empties the log buffer.
func ClearLogs() {
	if m, err := manager(); err == nil {
		m.ClearLogs()
	}
}

// ScanStart tests the profile's resolvers in the background.
func ScanStart(profileJSON string) error {
	m, err := manager()
	if err != nil {
		return err
	}
	p, err := profile.Parse([]byte(profileJSON))
	if err != nil {
		return err
	}
	return m.StartScan(p)
}

// ScanStatus returns the scan JSON.
func ScanStatus() string {
	m, err := manager()
	if err != nil {
		return `{"running":false}`
	}
	raw, _ := json.Marshal(m.ScanStatus())
	return string(raw)
}

// ScanStop cancels a scan.
func ScanStop() {
	if m, err := manager(); err == nil {
		m.StopScan()
	}
}

// Version returns the Shavix layer version.
func Version() string { return shavix.Version }
