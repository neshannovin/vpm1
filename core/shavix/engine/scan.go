package engine

import (
	"context"
	"fmt"
	"os"
	"path/filepath"
	"sort"
	"strings"
	"sync"
	"time"

	"shavix-core/internal/client"
	"shavix-core/internal/config"
	"shavix-core/shavix/profile"
)

// ScanResult is one tested resolver. Unlike a plain ping, Shavix validates
// that the resolver really carries the tunnel (real MTU discovery against
// the profile's server), so "OK" means "usable for this profile".
type ScanResult struct {
	Resolver    string  `json:"resolver"`
	Domain      string  `json:"domain"`
	OK          bool    `json:"ok"`
	Standby     bool    `json:"standby"`
	UploadMTU   int     `json:"upMtu"`
	DownloadMTU int     `json:"downMtu"`
	LatencyMs   float64 `json:"latencyMs"`
}

// ScanStatus is polled by the GUI.
type ScanStatus struct {
	Running    bool         `json:"running"`
	StartedAt  int64        `json:"startedAt"`
	FinishedAt int64        `json:"finishedAt"`
	Total      int          `json:"total"`
	Error      string       `json:"error"`
	Results    []ScanResult `json:"results"`
}

type scanState struct {
	mu     sync.Mutex
	status ScanStatus
	cancel context.CancelFunc
}

// StartScan tests every resolver of p in the background.
func (m *Manager) StartScan(p profile.Profile) error {
	if err := p.Validate(); err != nil {
		return err
	}
	m.StopScan()
	ctx, cancel := context.WithTimeout(context.Background(), 15*time.Minute)
	m.scan.mu.Lock()
	m.scan.cancel = cancel
	m.scan.status = ScanStatus{Running: true, StartedAt: time.Now().UnixMilli(), Total: len(profile.ResolverLines(p.Resolvers))}
	m.scan.mu.Unlock()

	go func() {
		defer cancel()
		results, err := m.runScan(ctx, p)
		m.scan.mu.Lock()
		m.scan.status.Running = false
		m.scan.status.FinishedAt = time.Now().UnixMilli()
		m.scan.status.Results = results
		if err != nil {
			m.scan.status.Error = err.Error()
		}
		m.scan.cancel = nil
		m.scan.mu.Unlock()
		ok := 0
		for _, r := range results {
			if r.OK {
				ok++
			}
		}
		m.logf("INFO", "scan finished: %d/%d resolvers carry the tunnel", ok, len(results))
	}()
	return nil
}

// StopScan cancels a running scan.
func (m *Manager) StopScan() {
	m.scan.mu.Lock()
	cancel := m.scan.cancel
	m.scan.mu.Unlock()
	if cancel != nil {
		cancel()
	}
}

// ScanStatus returns the scan progress/results.
func (m *Manager) ScanStatus() ScanStatus {
	m.scan.mu.Lock()
	defer m.scan.mu.Unlock()
	st := m.scan.status
	st.Results = append([]ScanResult(nil), st.Results...)
	return st
}

func (m *Manager) runScan(ctx context.Context, p profile.Profile) ([]ScanResult, error) {
	dir := filepath.Join(m.opts.DataDir, "scan", p.ID)
	_ = os.RemoveAll(dir)
	scanProfile := p
	scanProfile.LocalDNS = false
	scanProfile.HTTPPort = 0
	adv := map[string]any{}
	for k, v := range p.Advanced {
		adv[k] = v
	}
	// Test everything (FastStart off), activate all passing resolvers,
	// never write rankings into the user's profile.
	adv["RECHECK_INACTIVE_SERVERS_ENABLED"] = false
	adv["AUTO_SAVE_RANKED_RESOLVERS"] = false
	adv["MAX_ACTIVE_RESOLVERS"] = 0
	adv["AUTO_REMOVE_LOW_MTU_SERVERS"] = false
	adv["LOCAL_DNS_CACHE_PERSIST_TO_FILE"] = false
	scanProfile.Advanced = adv

	cfgPath, err := scanProfile.WriteEngineFiles(dir, profile.PresetBalanced)
	if err != nil {
		return nil, err
	}
	cli, err := client.Bootstrap(cfgPath, "", config.ClientConfigOverrides{})
	if err != nil {
		return nil, err
	}
	defer cli.ReleaseScanResources()

	m.logf("INFO", "scanning %d resolver(s) against %s", len(profile.ResolverLines(p.Resolvers)), strings.Join(p.Domains, ","))
	scanErr := func() (err error) {
		defer func() {
			if r := recover(); r != nil {
				err = fmt.Errorf("scanner panic: %v", r)
			}
		}()
		return cli.RunInitialMTUTests(ctx)
	}()

	conns := cli.AllConnectionsForScan()
	results := make([]ScanResult, 0, len(conns))
	for _, c := range conns {
		results = append(results, ScanResult{
			Resolver:    c.ResolverLabel,
			Domain:      c.Domain,
			OK:          c.IsValid,
			Standby:     !c.IsValid && c.StandbyEligible,
			UploadMTU:   c.UploadMTUBytes,
			DownloadMTU: c.DownloadMTUBytes,
			LatencyMs:   float64(c.MTUResolveTime) / float64(time.Millisecond),
		})
	}
	sort.SliceStable(results, func(i, j int) bool {
		if results[i].OK != results[j].OK {
			return results[i].OK
		}
		if results[i].DownloadMTU != results[j].DownloadMTU {
			return results[i].DownloadMTU > results[j].DownloadMTU
		}
		return results[i].LatencyMs < results[j].LatencyMs
	})
	if scanErr != nil && ctx.Err() == nil {
		hasOK := false
		for _, r := range results {
			hasOK = hasOK || r.OK
		}
		if !hasOK {
			return results, scanErr
		}
	}
	return results, nil
}
