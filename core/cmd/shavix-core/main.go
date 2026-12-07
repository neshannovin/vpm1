// Command shavix-core is the desktop sidecar launched by the Shavix GUI.
//
// It exposes a token-protected JSON API on 127.0.0.1 only, prints
// "SHAVIX_API_READY <port>" on stdout once listening, restores a system proxy
// left behind by a crash, and exits by itself (cleaning up) when the GUI stops
// polling — so a killed GUI never leaves a dangling proxy or engine.
//
// MIT License.
package main

import (
	"context"
	"crypto/subtle"
	"encoding/json"
	"flag"
	"fmt"
	"io"
	"net"
	"net/http"
	"os"
	"os/signal"
	"path/filepath"
	"strconv"
	"sync"
	"sync/atomic"
	"syscall"
	"time"

	"shavix-core/internal/logger"
	shavix "shavix-core/shavix/engine"
	"shavix-core/shavix/profile"
	"shavix-core/shavix/sysproxy"
)

type server struct {
	mgr        *shavix.Manager
	token      string
	backupFile string
	lastSeen   atomic.Int64

	proxyMu      sync.Mutex
	proxyEnabled bool
}

func main() {
	listen := flag.String("listen", "127.0.0.1:0", "API listen address (loopback only)")
	token := flag.String("token", "", "API token (required)")
	dataDir := flag.String("data", "", "data directory")
	idle := flag.Duration("idle-exit", 25*time.Second, "exit when the GUI stops polling (0 disables)")
	showVersion := flag.Bool("version", false, "print version")
	flag.Parse()

	if *showVersion {
		fmt.Println("shavix-core", shavix.Version)
		return
	}
	if *token == "" {
		fmt.Fprintln(os.Stderr, "-token is required")
		os.Exit(2)
	}
	if *dataDir == "" {
		base, err := os.UserConfigDir()
		if err != nil {
			base = "."
		}
		*dataDir = filepath.Join(base, "Shavix")
	}
	_ = os.MkdirAll(*dataDir, 0o700)
	logger.SetConsoleEnabled(false)

	host, _, err := net.SplitHostPort(*listen)
	if err != nil || (host != "127.0.0.1" && host != "::1" && host != "localhost") {
		fmt.Fprintln(os.Stderr, "API must listen on loopback")
		os.Exit(2)
	}

	s := &server{
		mgr:        shavix.New(shavix.Options{DataDir: *dataDir, Platform: "desktop"}),
		token:      *token,
		backupFile: filepath.Join(*dataDir, "sysproxy-backup.json"),
	}
	s.lastSeen.Store(time.Now().UnixNano())
	if sysproxy.RestoreIfStale(s.backupFile) {
		fmt.Fprintln(os.Stderr, "restored system proxy left by a previous session")
	}

	ln, err := net.Listen("tcp", *listen)
	if err != nil {
		fmt.Fprintln(os.Stderr, "listen:", err)
		os.Exit(1)
	}
	mux := http.NewServeMux()
	s.routes(mux)
	httpSrv := &http.Server{Handler: s.auth(mux), ReadHeaderTimeout: 5 * time.Second}

	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()
	quit := make(chan struct{})
	var quitOnce sync.Once
	s.routesQuit(mux, func() { quitOnce.Do(func() { close(quit) }) })

	go func() { _ = httpSrv.Serve(ln) }()
	fmt.Printf("SHAVIX_API_READY %d\n", ln.Addr().(*net.TCPAddr).Port)
	_ = os.Stdout.Sync()

	ticker := time.NewTicker(2 * time.Second)
	defer ticker.Stop()
loop:
	for {
		select {
		case <-ctx.Done():
			break loop
		case <-quit:
			break loop
		case <-ticker.C:
			if *idle > 0 && time.Since(time.Unix(0, s.lastSeen.Load())) > *idle {
				fmt.Fprintln(os.Stderr, "GUI went away; shutting down")
				break loop
			}
		}
	}
	s.shutdown()
	shutdownCtx, cancel := context.WithTimeout(context.Background(), 3*time.Second)
	defer cancel()
	_ = httpSrv.Shutdown(shutdownCtx)
}

func (s *server) shutdown() {
	s.setSystemProxy(false, "", "")
	s.mgr.Stop()
	s.mgr.StopScan()
}

func (s *server) auth(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		got := r.Header.Get("X-Shavix-Token")
		if subtle.ConstantTimeCompare([]byte(got), []byte(s.token)) != 1 {
			http.Error(w, "forbidden", http.StatusForbidden)
			return
		}
		s.lastSeen.Store(time.Now().UnixNano())
		next.ServeHTTP(w, r)
	})
}

func writeJSON(w http.ResponseWriter, v any) {
	w.Header().Set("Content-Type", "application/json")
	_ = json.NewEncoder(w).Encode(v)
}

func writeErr(w http.ResponseWriter, err error) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(http.StatusBadRequest)
	_ = json.NewEncoder(w).Encode(map[string]string{"error": err.Error()})
}

func readProfile(r *http.Request) (profile.Profile, error) {
	raw, err := io.ReadAll(io.LimitReader(r.Body, 4<<20))
	if err != nil {
		return profile.Profile{}, err
	}
	return profile.Parse(raw)
}

func (s *server) setSystemProxy(enable bool, httpAddr, socksAddr string) error {
	s.proxyMu.Lock()
	defer s.proxyMu.Unlock()
	if !sysproxy.Supported() {
		if enable {
			return fmt.Errorf("system proxy is not supported on this OS")
		}
		return nil
	}
	if enable {
		if err := sysproxy.Enable(httpAddr, socksAddr, s.backupFile); err != nil {
			return err
		}
		s.proxyEnabled = true
		return nil
	}
	if !s.proxyEnabled {
		sysproxy.RestoreIfStale(s.backupFile)
		return nil
	}
	s.proxyEnabled = false
	return sysproxy.Disable(s.backupFile)
}

func (s *server) routes(mux *http.ServeMux) {
	mux.HandleFunc("/v1/version", func(w http.ResponseWriter, r *http.Request) {
		writeJSON(w, map[string]any{"shavix": shavix.Version, "sysproxy": sysproxy.Supported()})
	})
	mux.HandleFunc("/v1/status", func(w http.ResponseWriter, r *http.Request) {
		st := s.mgr.Status()
		s.proxyMu.Lock()
		enabled := s.proxyEnabled
		s.proxyMu.Unlock()
		writeJSON(w, map[string]any{"status": st, "systemProxy": enabled})
	})
	mux.HandleFunc("/v1/start", func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodPost {
			http.Error(w, "POST only", http.StatusMethodNotAllowed)
			return
		}
		p, err := readProfile(r)
		if err != nil {
			writeErr(w, err)
			return
		}
		if err := s.mgr.Start(p); err != nil {
			writeErr(w, err)
			return
		}
		if r.URL.Query().Get("sysproxy") == "1" {
			httpAddr := ""
			if p.HTTPPort > 0 {
				httpAddr = net.JoinHostPort("127.0.0.1", strconv.Itoa(p.HTTPPort))
			}
			socks := net.JoinHostPort("127.0.0.1", strconv.Itoa(p.SocksPort))
			if err := s.setSystemProxy(true, httpAddr, socks); err != nil {
				writeJSON(w, map[string]any{"ok": true, "warning": "system proxy: " + err.Error()})
				return
			}
		}
		writeJSON(w, map[string]any{"ok": true})
	})
	mux.HandleFunc("/v1/stop", func(w http.ResponseWriter, r *http.Request) {
		_ = s.setSystemProxy(false, "", "")
		s.mgr.Stop()
		writeJSON(w, map[string]any{"ok": true})
	})
	mux.HandleFunc("/v1/sysproxy", func(w http.ResponseWriter, r *http.Request) {
		var body struct {
			Enable    bool   `json:"enable"`
			HTTPAddr  string `json:"httpAddr"`
			SocksAddr string `json:"socksAddr"`
		}
		if err := json.NewDecoder(io.LimitReader(r.Body, 1<<16)).Decode(&body); err != nil {
			writeErr(w, err)
			return
		}
		if err := s.setSystemProxy(body.Enable, body.HTTPAddr, body.SocksAddr); err != nil {
			writeErr(w, err)
			return
		}
		writeJSON(w, map[string]any{"ok": true})
	})
	mux.HandleFunc("/v1/logs", func(w http.ResponseWriter, r *http.Request) {
		if r.Method == http.MethodDelete {
			s.mgr.ClearLogs()
			writeJSON(w, map[string]any{"ok": true})
			return
		}
		after, _ := strconv.ParseUint(r.URL.Query().Get("after"), 10, 64)
		max, _ := strconv.Atoi(r.URL.Query().Get("max"))
		if max <= 0 || max > 2000 {
			max = 500
		}
		writeJSON(w, s.mgr.Logs(after, max))
	})
	mux.HandleFunc("/v1/scan", func(w http.ResponseWriter, r *http.Request) {
		switch r.Method {
		case http.MethodPost:
			p, err := readProfile(r)
			if err != nil {
				writeErr(w, err)
				return
			}
			if err := s.mgr.StartScan(p); err != nil {
				writeErr(w, err)
				return
			}
			writeJSON(w, map[string]any{"ok": true})
		case http.MethodDelete:
			s.mgr.StopScan()
			writeJSON(w, map[string]any{"ok": true})
		default:
			writeJSON(w, s.mgr.ScanStatus())
		}
	})
	mux.HandleFunc("/v1/network-changed", func(w http.ResponseWriter, r *http.Request) {
		s.mgr.NetworkChanged()
		writeJSON(w, map[string]any{"ok": true})
	})
}

func (s *server) routesQuit(mux *http.ServeMux, quit func()) {
	mux.HandleFunc("/v1/quit", func(w http.ResponseWriter, r *http.Request) {
		writeJSON(w, map[string]any{"ok": true})
		go quit()
	})
}
