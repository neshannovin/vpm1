// ==============================================================================
// Shavix — Instant DNS path
// Based on MasterDnsVPN (MIT). Shavix changes are MIT licensed.
// ==============================================================================
//
// Upstream behaviour ("fire-and-forget"): on a cache miss the query was sent
// into the tunnel but the local client got *no* reply; it had to time out and
// retry (1 s on Windows, up to 5 s on Linux/Android resolvers) to hit the now
// warm cache. Worse, a pending marker blocked re-dispatch for 300 s, so a
// lost answer could stall a hostname for minutes, and the SOCKS UDP path even
// closed the association on every miss.
//
// Shavix keeps every waiting client in a coalescing hub:
//   - first miss dispatches exactly one tunnel query, later identical
//     questions just join the group (no duplicate tunnel traffic);
//   - when the answer arrives every waiter is answered immediately with its
//     own transaction ID;
//   - a group that times out receives SERVFAIL (or a stale answer if one is
//     known) and the pending marker is cleared so the next try re-dispatches;
//   - stale answers (RFC 8767) are served instantly while a background
//     refresh runs;
//   - SERVFAIL/REFUSED from upstream never overwrite a good cached answer.

package client

import (
	"net"
	"net/netip"
	"sync"
	"time"

	dnsCache "shavix-core/internal/dnscache"
	dnsParser "shavix-core/internal/dnsparser"
	VpnProto "shavix-core/internal/vpnproto"
)

const (
	maxDNSWaitersTotal       = 8192
	maxDNSWaitersPerQuestion = 128
)

type dnsWaiter struct {
	query   []byte
	respond func([]byte)
}

type dnsWaiterGroup struct {
	waiters []dnsWaiter
	timer   *time.Timer
}

// dnsWaiterHub's mutex also serialises "cache miss -> register waiter" with
// "answer arrives -> publish + drain", so no answer can slip in between.
type dnsWaiterHub struct {
	mu     sync.Mutex
	groups map[string]*dnsWaiterGroup
	total  int
}

func (h *dnsWaiterHub) addLocked(key string, query []byte, respond func([]byte), timeout time.Duration, onTimeout func(string, *dnsWaiterGroup)) (first bool, accepted bool) {
	g := h.groups[key]
	if h.total >= maxDNSWaitersTotal || (g != nil && len(g.waiters) >= maxDNSWaitersPerQuestion) {
		return false, false
	}
	if g == nil {
		if h.groups == nil {
			h.groups = make(map[string]*dnsWaiterGroup)
		}
		g = &dnsWaiterGroup{}
		h.groups[key] = g
		first = true
		group := g
		g.timer = time.AfterFunc(timeout, func() { onTimeout(key, group) })
	}
	g.waiters = append(g.waiters, dnsWaiter{query: append([]byte(nil), query...), respond: respond})
	h.total++
	return first, true
}

func (h *dnsWaiterHub) takeLocked(key string) []dnsWaiter {
	g := h.groups[key]
	if g == nil {
		return nil
	}
	delete(h.groups, key)
	h.total -= len(g.waiters)
	if g.timer != nil {
		g.timer.Stop()
	}
	return g.waiters
}

func (h *dnsWaiterHub) dropAll() {
	h.mu.Lock()
	for key := range h.groups {
		h.takeLocked(key)
	}
	h.mu.Unlock()
}

func (h *dnsWaiterHub) pending() int {
	h.mu.Lock()
	defer h.mu.Unlock()
	return h.total
}

func answerWithServFail(w dnsWaiter) {
	if w.respond == nil {
		return
	}
	if resp, err := dnsParser.BuildServerFailureResponse(w.query); err == nil {
		w.respond(resp)
	}
}

// expireDNSWaiters answers a timed-out group and clears the pending marker.
func (c *Client) expireDNSWaiters(key string, expected *dnsWaiterGroup) {
	h := &c.dnsWaiters
	h.mu.Lock()
	if h.groups[key] != expected {
		h.mu.Unlock()
		return
	}
	waiters := h.takeLocked(key)
	var stale []byte
	if c.localDNSCache != nil {
		if entry, ok := c.localDNSCache.Snapshot(key); ok && entry.Status == dnsCache.StatusReady && len(entry.Response) > 0 {
			stale = dnsCache.RewriteTTLs(entry.Response, func(uint32) uint32 { return dnsCache.StaleAnswerTTL })
		} else {
			c.localDNSCache.ClearPendingKey(key)
		}
	}
	h.mu.Unlock()

	for _, w := range waiters {
		if stale != nil && w.respond != nil {
			w.respond(dnsCache.PatchResponseForQuery(stale, w.query))
			continue
		}
		answerWithServFail(w)
	}
	if c.log != nil && len(waiters) > 0 {
		c.log.Debugf("<yellow>DNS waiters timed out (%d client(s))</yellow>", len(waiters))
	}
}

// fakeDNSAnswer serves A/AAAA/HTTPS queries locally when Turbo FakeDNS is on.
func (c *Client) fakeDNSAnswer(query []byte) ([]byte, bool) {
	if c == nil || c.fakeDNS == nil {
		return nil, false
	}
	return c.fakeDNS.Answer(query, uint32(c.cfg.FakeDNSTTLSeconds))
}

// resolveFakeTarget maps a synthetic FakeDNS address back to its hostname.
// mapped=false with isFake=true means the address is synthetic but unknown
// (e.g. issued before a process restart) and must not be sent upstream.
func (c *Client) resolveFakeTarget(addr string) (host string, isFake bool, mapped bool) {
	if c == nil || c.fakeDNS == nil {
		return "", false, false
	}
	ip, err := netip.ParseAddr(addr)
	if err != nil {
		return "", false, false
	}
	ip = ip.Unmap()
	if !c.fakeDNS.Contains(ip) {
		return "", false, false
	}
	name, ok := c.fakeDNS.Lookup(ip)
	return name, true, ok
}

// ProcessDNSQuery answers from FakeDNS or cache immediately (returns true),
// otherwise registers respond as a waiter and dispatches one tunnel query.
// When respond is nil the legacy fire-and-forget behaviour is kept.
func (c *Client) ProcessDNSQuery(query []byte, addr net.Addr, respond func([]byte)) bool {
	if c == nil {
		return false
	}

	if respond != nil {
		if resp, ok := c.fakeDNSAnswer(query); ok {
			respond(dnsCache.PatchResponseForQuery(resp, query))
			return true
		}
	}

	if !c.SessionReady() {
		if respond != nil {
			// Answer quickly instead of letting the OS stall on retries.
			if resp, err := dnsParser.BuildServerFailureResponse(query); err == nil {
				respond(resp)
			}
		}
		return false
	}

	lite, err := dnsParser.ParseDNSRequestLite(query)
	if err != nil || !lite.HasQuestion {
		return false
	}
	question := lite.FirstQuestion
	key := dnsCache.BuildKey(question.Name, question.Type, question.Class)

	h := &c.dnsWaiters
	h.mu.Lock()
	dispatch := c.localDNSCache == nil
	if c.localDNSCache != nil {
		res := c.localDNSCache.LookupOrCreatePending(key, question.Name, question.Type, question.Class, time.Now())
		if res.Status == dnsCache.StatusReady && len(res.Response) > 0 {
			h.mu.Unlock()
			if respond != nil {
				respond(dnsCache.PatchResponseForQuery(res.Response, query))
			}
			if res.RefreshNeeded {
				if c.log != nil {
					c.log.Debugf("<cyan>DNS serve-stale refresh: %s (%d)</cyan>", question.Name, question.Type)
				}
				c.dispatchDNSQueryToTunnel(query)
			} else if c.log != nil {
				c.log.Debugf("<green>DNS Cache Hit: %s (%d)</green>", question.Name, question.Type)
			}
			return true
		}
		dispatch = res.DispatchNeeded
	}
	if respond != nil {
		first, accepted := h.addLocked(key, query, respond, c.cfg.LocalDNSWaiterTimeout(), c.expireDNSWaiters)
		if !accepted {
			h.mu.Unlock()
			answerWithServFail(dnsWaiter{query: query, respond: respond})
			return false
		}
		// A previous group may have timed out while the cache still
		// marks the question pending: allow a fresh attempt.
		dispatch = dispatch || first
	}
	h.mu.Unlock()

	if dispatch {
		if c.log != nil {
			c.log.Infof("<yellow>DNS Query Request: %s (%d)</yellow>", question.Name, question.Type)
		}
		c.dispatchDNSQueryToTunnel(query)
	}
	return false
}

// HandleDNSQueryRes reassembles a tunnelled DNS answer, publishes it to the
// cache and wakes every waiter of that question.
func (c *Client) HandleDNSQueryRes(packet VpnProto.Packet) error {
	key := dnsFragmentKey{
		SessionID:   c.sessionID,
		SequenceNum: packet.SequenceNum,
	}

	assembled, ready, _ := c.dnsResponses.Collect(key, packet.Payload, packet.FragmentID, packet.TotalFragments, time.Now(), c.cfg.DNSResponseFragmentTimeout())
	if !ready {
		return nil
	}

	lite, err := dnsParser.ParsePacketLite(assembled)
	if err != nil || lite.Header.QR != 1 || !lite.HasQuestion {
		return nil
	}
	question := lite.FirstQuestion
	cacheKey := dnsCache.BuildKey(question.Name, question.Type, question.Class)
	rcode, _ := dnsCache.ResponseRCode(assembled)
	failure := rcode == 2 || rcode == 5 // SERVFAIL / REFUSED

	h := &c.dnsWaiters
	h.mu.Lock()
	deliver := assembled
	if c.localDNSCache != nil {
		if failure {
			// Never replace a good answer with a transient failure (RFC 8767).
			if entry, ok := c.localDNSCache.Snapshot(cacheKey); ok && entry.Status == dnsCache.StatusReady && len(entry.Response) > 0 {
				deliver = dnsCache.RewriteTTLs(entry.Response, func(uint32) uint32 { return dnsCache.StaleAnswerTTL })
			} else {
				c.localDNSCache.ClearPendingKey(cacheKey)
			}
		} else {
			c.localDNSCache.SetReady(cacheKey, question.Name, question.Type, question.Class, assembled, time.Now())
		}
	}
	waiters := h.takeLocked(cacheKey)
	h.mu.Unlock()

	// Network writes happen outside every lock.
	for _, w := range waiters {
		if w.respond != nil {
			w.respond(dnsCache.PatchResponseForQuery(deliver, w.query))
		}
	}
	return nil
}

// DNSTurboStats exposes DNS acceleration counters for the GUI.
type DNSTurboStats struct {
	CacheHits      uint64 `json:"cacheHits"`
	CacheStaleHits uint64 `json:"cacheStaleHits"`
	CacheMisses    uint64 `json:"cacheMisses"`
	Waiting        int    `json:"waiting"`
	FakeMappings   int    `json:"fakeMappings"`
}

// DNSTurboStats returns a snapshot of the instant-DNS subsystem.
func (c *Client) DNSTurboStats() DNSTurboStats {
	if c == nil {
		return DNSTurboStats{}
	}
	out := DNSTurboStats{Waiting: c.dnsWaiters.pending()}
	if c.localDNSCache != nil {
		counters := c.localDNSCache.Counters()
		out.CacheHits = counters.Hits
		out.CacheStaleHits = counters.StaleHits
		out.CacheMisses = counters.Misses
	}
	if c.fakeDNS != nil {
		out.FakeMappings = c.fakeDNS.Len()
	}
	return out
}
