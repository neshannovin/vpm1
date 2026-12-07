// ==============================================================================
// Shavix — TTL-aware DNS cache helpers
// Based on MasterDnsVPN (MIT). Shavix additions are MIT licensed as well.
// ==============================================================================
//
// The upstream cache kept an answer alive for as long as it kept being used
// (idle expiry only), which means a popular CDN name could be served with a
// days-old IP. Shavix makes the cache honour record TTLs while still being
// fast on bad links by implementing RFC 8767 "serve-stale":
//
//   fresh  (age < ttl)              -> answer from cache, TTLs decremented
//   stale  (ttl <= age < ttl+stale) -> answer instantly with TTL=30s and ask
//                                      the caller to refresh in background
//   dead   (age >= ttl+stale)       -> treat as a miss
//
// Negative answers (NXDOMAIN / NODATA) use the SOA MINIMUM per RFC 2308.

package dnscache

import (
	"encoding/binary"
	"time"
)

const (
	// StaleAnswerTTL is the TTL written into answers served from stale data
	// (RFC 8767 section 4 recommends 30 seconds).
	StaleAnswerTTL uint32 = 30

	dnsTypeSOA uint16 = 6
	dnsTypeOPT uint16 = 41

	maxNameHops = 128
)

// skipDNSName returns the offset right after a (possibly compressed) name.
func skipDNSName(b []byte, off int) (int, bool) {
	for i := 0; i < maxNameHops; i++ {
		if off >= len(b) {
			return 0, false
		}
		l := int(b[off])
		switch {
		case l == 0:
			return off + 1, true
		case l&0xC0 == 0xC0:
			if off+1 >= len(b) {
				return 0, false
			}
			return off + 2, true
		case l&0xC0 != 0:
			return 0, false
		default:
			off += 1 + l
		}
	}
	return 0, false
}

// rrVisitor is called for each resource record. section: 0=answer,
// 1=authority, 2=additional. ttlOff points at the 4-byte TTL field.
type rrVisitor func(section int, rrType uint16, ttlOff int, rdOff int, rdLen int)

// walkDNSRecords iterates all resource records of a DNS message.
func walkDNSRecords(b []byte, visit rrVisitor) bool {
	if len(b) < 12 {
		return false
	}
	qd := int(binary.BigEndian.Uint16(b[4:6]))
	counts := [3]int{
		int(binary.BigEndian.Uint16(b[6:8])),
		int(binary.BigEndian.Uint16(b[8:10])),
		int(binary.BigEndian.Uint16(b[10:12])),
	}
	off := 12
	for i := 0; i < qd; i++ {
		next, ok := skipDNSName(b, off)
		if !ok || next+4 > len(b) {
			return false
		}
		off = next + 4
	}
	for section, count := range counts {
		for j := 0; j < count; j++ {
			next, ok := skipDNSName(b, off)
			if !ok || next+10 > len(b) {
				return false
			}
			rrType := binary.BigEndian.Uint16(b[next : next+2])
			rdLen := int(binary.BigEndian.Uint16(b[next+8 : next+10]))
			rdOff := next + 10
			if rdOff+rdLen > len(b) {
				return false
			}
			if visit != nil {
				visit(section, rrType, next+4, rdOff, rdLen)
			}
			off = rdOff + rdLen
		}
	}
	return true
}

// ResponseRCode returns the RCODE of a DNS message.
func ResponseRCode(b []byte) (uint8, bool) {
	if len(b) < 4 {
		return 0, false
	}
	return b[3] & 0x0F, true
}

// ExtractTTL returns the effective cache lifetime of a DNS response in
// seconds: the minimum TTL of the answer section, or for negative answers
// min(SOA TTL, SOA MINIMUM). ok is false for unparsable payloads.
func ExtractTTL(b []byte) (ttl uint32, ok bool) {
	var (
		minAnswer   uint32
		haveAnswer  bool
		negative    uint32
		haveNegTTL  bool
	)
	parsed := walkDNSRecords(b, func(section int, rrType uint16, ttlOff int, rdOff int, rdLen int) {
		if rrType == dnsTypeOPT {
			return
		}
		value := binary.BigEndian.Uint32(b[ttlOff : ttlOff+4])
		switch section {
		case 0:
			if !haveAnswer || value < minAnswer {
				minAnswer = value
				haveAnswer = true
			}
		case 1:
			if rrType == dnsTypeSOA && rdLen >= 4 {
				soaMin := binary.BigEndian.Uint32(b[rdOff+rdLen-4 : rdOff+rdLen])
				candidate := value
				if soaMin < candidate {
					candidate = soaMin
				}
				if !haveNegTTL || candidate < negative {
					negative = candidate
					haveNegTTL = true
				}
			}
		}
	})
	if !parsed {
		return 0, false
	}
	if haveAnswer {
		return minAnswer, true
	}
	if haveNegTTL {
		return negative, true
	}
	return 0, true
}

// RewriteTTLs returns a copy of b with every record TTL transformed by fn
// (OPT pseudo-records are left untouched). Unparsable input is returned as
// an unmodified copy.
func RewriteTTLs(b []byte, fn func(uint32) uint32) []byte {
	out := append([]byte(nil), b...)
	if fn == nil {
		return out
	}
	type patch struct{ off int }
	patches := make([]patch, 0, 8)
	if !walkDNSRecords(out, func(section int, rrType uint16, ttlOff int, rdOff int, rdLen int) {
		if rrType == dnsTypeOPT {
			return
		}
		patches = append(patches, patch{off: ttlOff})
	}) {
		return out
	}
	for _, p := range patches {
		current := binary.BigEndian.Uint32(out[p.off : p.off+4])
		binary.BigEndian.PutUint32(out[p.off:p.off+4], fn(current))
	}
	return out
}

// ttlPolicy is the optional TTL-aware behaviour of a Store.
type ttlPolicy struct {
	enabled     bool
	minTTL      time.Duration
	maxTTL      time.Duration
	staleWindow time.Duration
	refreshGap  time.Duration
}

// SetTTLPolicy enables record-TTL aware caching. minTTL/maxTTL clamp the
// lifetime taken from the answer; staleWindow is how long an expired answer
// may still be served (while being refreshed). Passing maxTTL <= 0 disables
// the policy and restores the legacy idle-expiry behaviour.
func (s *Store) SetTTLPolicy(minTTL, maxTTL, staleWindow time.Duration) {
	if s == nil {
		return
	}
	if maxTTL <= 0 {
		s.ttl = ttlPolicy{}
		return
	}
	if minTTL < 0 {
		minTTL = 0
	}
	if minTTL > maxTTL {
		minTTL = maxTTL
	}
	if staleWindow < 0 {
		staleWindow = 0
	}
	s.ttl = ttlPolicy{
		enabled:     true,
		minTTL:      minTTL,
		maxTTL:      maxTTL,
		staleWindow: staleWindow,
		refreshGap:  5 * time.Second,
	}
}

// TTLPolicyEnabled reports whether TTL-aware caching is active.
func (s *Store) TTLPolicyEnabled() bool {
	return s != nil && s.ttl.enabled
}

func (s *Store) lifetimeFor(response []byte) time.Duration {
	ttl, ok := ExtractTTL(response)
	lifetime := s.ttl.maxTTL
	if ok {
		lifetime = time.Duration(ttl) * time.Second
	}
	if lifetime < s.ttl.minTTL {
		lifetime = s.ttl.minTTL
	}
	if lifetime > s.ttl.maxTTL {
		lifetime = s.ttl.maxTTL
	}
	return lifetime
}

func (s *Store) ensureLifetimeLocked(entry *Entry) {
	if entry.RefreshedAt.IsZero() {
		entry.RefreshedAt = entry.CreatedAt
	}
	if entry.TTL <= 0 && len(entry.Response) > 0 {
		entry.TTL = s.lifetimeFor(entry.Response)
	}
}

// freshnessLocked classifies a ready entry: 0=fresh, 1=stale(servable), 2=dead.
func (s *Store) freshnessLocked(entry *Entry, now time.Time) (int, time.Duration) {
	s.ensureLifetimeLocked(entry)
	age := now.Sub(entry.RefreshedAt)
	if age < 0 {
		age = 0
	}
	switch {
	case age < entry.TTL:
		return 0, age
	case age < entry.TTL+s.ttl.staleWindow:
		return 1, age
	default:
		return 2, age
	}
}

func decrementTTL(age time.Duration) func(uint32) uint32 {
	ageSec := uint32(age / time.Second)
	return func(v uint32) uint32 {
		if v <= ageSec {
			return 1
		}
		return v - ageSec
	}
}

func staleTTL(uint32) uint32 { return StaleAnswerTTL }
