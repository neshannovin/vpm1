// ==============================================================================
// Shavix — read-only engine API used by the GUI supervisor.
// MIT License.
// ==============================================================================

package client

import (
	"sort"
	"time"
)

// ResolverView is a GUI-friendly snapshot of one tunnel path.
type ResolverView struct {
	Label          string  `json:"label"`
	Domain         string  `json:"domain"`
	Sent           uint64  `json:"sent"`
	Acked          uint64  `json:"acked"`
	Lost           uint64  `json:"lost"`
	LossPct        float64 `json:"lossPct"`
	RTTMs          float64 `json:"rttMs"`
	Score          float64 `json:"score"`
	Tier           string  `json:"tier"`
	ThroughputKBps float64 `json:"kbps"`
	Active         bool    `json:"active"`
	Standby        bool    `json:"standby"`
	Streams        int     `json:"streams"`
	UploadMTU      int     `json:"upMtu"`
	DownloadMTU    int     `json:"downMtu"`
}

// EngineSnapshot summarises the runtime state.
type EngineSnapshot struct {
	SessionReady    bool `json:"sessionReady"`
	UploadMTU       int  `json:"uploadMtu"`
	DownloadMTU     int  `json:"downloadMtu"`
	ActiveResolvers int  `json:"activeResolvers"`
	TotalResolvers  int  `json:"totalResolvers"`
}

// Snapshot returns the current engine summary (safe to call concurrently).
func (c *Client) Snapshot() EngineSnapshot {
	if c == nil {
		return EngineSnapshot{}
	}
	out := EngineSnapshot{SessionReady: c.SessionReady()}
	if b := c.Balancer(); b != nil {
		out.UploadMTU, out.DownloadMTU = b.SessionSynchronizedMTU()
		out.ActiveResolvers = b.ActiveCount()
		out.TotalResolvers = b.TotalCount()
	}
	return out
}

// ResolverViews returns up to limit paths, active ones first, best score first.
func (c *Client) ResolverViews(limit int) []ResolverView {
	if c == nil || c.balancer == nil {
		return nil
	}
	snapshots := c.balancer.GetStatsSnapshot()
	views := make([]ResolverView, 0, len(snapshots))
	for _, s := range snapshots {
		if !s.IsValid && !s.StandbyEligible && s.Sent == 0 {
			continue
		}
		ev := EvaluateCandidateObservation(CandidateObservationInput{
			UploadMTUBytes:      s.Connection.UploadMTUBytes,
			DownloadMTUBytes:    s.Connection.DownloadMTUBytes,
			MTUResolveTime:      s.Connection.MTUResolveTime,
			BurstThroughputKBps: s.BurstThroughputKBps,
			LiveRTT:             s.AverageRTT,
			LiveLossRatio:       s.LossRatio,
			LiveSentCount:       s.Sent,
			LiveLostCount:       s.Lost,
		})
		if s.Evaluation != nil {
			ev = *s.Evaluation
		}
		rtt := s.AverageRTT
		if rtt <= 0 {
			rtt = s.Connection.MTUResolveTime
		}
		views = append(views, ResolverView{
			Label:          s.Connection.ResolverLabel,
			Domain:         s.Connection.Domain,
			Sent:           s.Sent,
			Acked:          s.Acked,
			Lost:           s.Lost,
			LossPct:        s.LossRatio * 100,
			RTTMs:          float64(rtt) / float64(time.Millisecond),
			Score:          ev.CompositeScore,
			Tier:           ev.Tier,
			ThroughputKBps: ev.ThroughputKBps,
			Active:         s.IsValid,
			Standby:        !s.IsValid && s.StandbyEligible,
			Streams:        s.ActiveStreams,
			UploadMTU:      s.Connection.UploadMTUBytes,
			DownloadMTU:    s.Connection.DownloadMTUBytes,
		})
	}
	sort.SliceStable(views, func(i, j int) bool {
		if views[i].Active != views[j].Active {
			return views[i].Active
		}
		return views[i].Score > views[j].Score
	})
	if limit > 0 && len(views) > limit {
		views = views[:limit]
	}
	return views
}

// AllConnectionsForScan exposes discovery results (used by the scanner).
func (c *Client) AllConnectionsForScan() []Connection {
	if c == nil || c.balancer == nil {
		return nil
	}
	return c.balancer.AllConnections()
}

// NudgeNetworkChange drops pooled resolver sockets after the OS switched
// networks (Wi-Fi <-> cellular) so new queries use fresh routes at once.
func (c *Client) NudgeNetworkChange() {
	if c == nil {
		return
	}
	c.closeResolverConnPools()
	if c.log != nil {
		c.log.Infof("<cyan>Network change detected: resolver sockets refreshed</cyan>")
	}
}

// ReleaseScanResources closes sockets opened by a discovery-only client.
func (c *Client) ReleaseScanResources() {
	if c == nil {
		return
	}
	c.closeResolverConnPools()
	c.Close()
}
