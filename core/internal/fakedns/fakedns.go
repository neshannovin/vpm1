// ==============================================================================
// Shavix — Turbo FakeDNS
// MIT License.
// ==============================================================================
//
// Why: in VPN (TUN) mode every new hostname costs one full DNS-over-tunnel
// round trip *before* the TCP connection can even start, and a DNS tunnel
// round trip is often 300-1500 ms. With FakeDNS the A query is answered
// locally in microseconds with a synthetic address from a reserved range
// (198.18.0.0/15, RFC 2544 benchmarking space). When the app then connects
// to that address, the SOCKS layer maps it back to the hostname and sends a
// domain-type CONNECT through the tunnel, letting the server resolve it.
// Net effect: one tunnel RTT saved per new host, and no DNS leaks.

package fakedns

import (
	"encoding/binary"
	"errors"
	"net/netip"
	"strings"
	"sync"
)

const (
	// DefaultCIDR is the RFC 2544 benchmarking range, never routed publicly.
	DefaultCIDR = "198.18.0.0/15"
	// DefaultTTL keeps OS caches short so a restarted engine recovers fast.
	DefaultTTL uint32 = 60

	typeA     uint16 = 1
	typeAAAA  uint16 = 28
	typeHTTPS uint16 = 65
	typeSVCB  uint16 = 64
	classIN   uint16 = 1
)

// Pool allocates synthetic IPv4 addresses for hostnames (bidirectional map,
// ring allocation with eviction of the oldest mapping when wrapping).
type Pool struct {
	mu       sync.Mutex
	prefix   netip.Prefix
	base     uint32
	size     uint32
	next     uint32
	byName   map[string]uint32
	byOffset map[uint32]string
}

var (
	sharedMu   sync.Mutex
	sharedPool *Pool
)

// Shared returns a process-wide pool so mappings survive engine restarts
// (apps keep using addresses they resolved before a reconnect).
func Shared(cidr string) (*Pool, error) {
	sharedMu.Lock()
	defer sharedMu.Unlock()
	if strings.TrimSpace(cidr) == "" {
		cidr = DefaultCIDR
	}
	if sharedPool != nil && sharedPool.prefix.String() == mustCanonical(cidr) {
		return sharedPool, nil
	}
	pool, err := NewPool(cidr)
	if err != nil {
		return nil, err
	}
	sharedPool = pool
	return pool, nil
}

func mustCanonical(cidr string) string {
	p, err := netip.ParsePrefix(strings.TrimSpace(cidr))
	if err != nil {
		return ""
	}
	return p.Masked().String()
}

// NewPool creates a pool over an IPv4 CIDR (prefix length 8..30).
func NewPool(cidr string) (*Pool, error) {
	prefix, err := netip.ParsePrefix(strings.TrimSpace(cidr))
	if err != nil {
		return nil, err
	}
	prefix = prefix.Masked()
	if !prefix.Addr().Is4() || prefix.Bits() < 8 || prefix.Bits() > 30 {
		return nil, errors.New("fakedns: CIDR must be IPv4 with prefix /8../30")
	}
	raw := prefix.Addr().As4()
	size := uint32(1) << (32 - prefix.Bits())
	return &Pool{
		prefix:   prefix,
		base:     binary.BigEndian.Uint32(raw[:]),
		size:     size,
		next:     1, // skip network address
		byName:   make(map[string]uint32, 1024),
		byOffset: make(map[uint32]string, 1024),
	}, nil
}

// Contains reports whether ip belongs to the synthetic range.
func (p *Pool) Contains(ip netip.Addr) bool {
	return p != nil && ip.Is4() && p.prefix.Contains(ip)
}

// Allocate returns the synthetic address of name, creating one if needed.
func (p *Pool) Allocate(name string) netip.Addr {
	name = normalize(name)
	p.mu.Lock()
	defer p.mu.Unlock()
	if off, ok := p.byName[name]; ok {
		return p.addrFor(off)
	}
	off := p.next
	p.next++
	if p.next >= p.size-1 { // keep broadcast address unused
		p.next = 1
	}
	if old, ok := p.byOffset[off]; ok {
		delete(p.byName, old)
	}
	p.byName[name] = off
	p.byOffset[off] = name
	return p.addrFor(off)
}

// Lookup maps a synthetic address back to its hostname.
func (p *Pool) Lookup(ip netip.Addr) (string, bool) {
	if !p.Contains(ip) {
		return "", false
	}
	raw := ip.As4()
	off := binary.BigEndian.Uint32(raw[:]) - p.base
	p.mu.Lock()
	defer p.mu.Unlock()
	name, ok := p.byOffset[off]
	return name, ok
}

// Len returns the number of live mappings.
func (p *Pool) Len() int {
	p.mu.Lock()
	defer p.mu.Unlock()
	return len(p.byName)
}

func (p *Pool) addrFor(off uint32) netip.Addr {
	var b [4]byte
	binary.BigEndian.PutUint32(b[:], p.base+off)
	return netip.AddrFrom4(b)
}

func normalize(name string) string {
	return strings.TrimSuffix(strings.ToLower(strings.TrimSpace(name)), ".")
}

// shouldBypass lists names that must never get synthetic answers.
func shouldBypass(name string) bool {
	n := normalize(name)
	if n == "" || n == "localhost" || !strings.Contains(n, ".") {
		return true
	}
	for _, suffix := range []string{".local", ".localhost", ".lan", ".home.arpa", ".in-addr.arpa", ".ip6.arpa", ".internal"} {
		if strings.HasSuffix(n, suffix) {
			return true
		}
	}
	return false
}

// questionEnd parses the single question of a query and returns
// (name, qtype, qclass, end offset).
func questionEnd(query []byte) (string, uint16, uint16, int, bool) {
	if len(query) < 12 || binary.BigEndian.Uint16(query[4:6]) != 1 {
		return "", 0, 0, 0, false
	}
	if query[2]&0x80 != 0 { // QR set: not a query
		return "", 0, 0, 0, false
	}
	var sb strings.Builder
	off := 12
	for hops := 0; hops < 128; hops++ {
		if off >= len(query) {
			return "", 0, 0, 0, false
		}
		l := int(query[off])
		if l == 0 {
			off++
			break
		}
		if l&0xC0 != 0 || off+1+l > len(query) {
			return "", 0, 0, 0, false
		}
		if sb.Len() > 0 {
			sb.WriteByte('.')
		}
		sb.Write(query[off+1 : off+1+l])
		off += 1 + l
	}
	if off+4 > len(query) {
		return "", 0, 0, 0, false
	}
	qType := binary.BigEndian.Uint16(query[off : off+2])
	qClass := binary.BigEndian.Uint16(query[off+2 : off+4])
	return sb.String(), qType, qClass, off + 4, true
}

func responseHeader(query []byte, end int, answers uint16) []byte {
	resp := make([]byte, end, end+16)
	copy(resp, query[:end])
	flags := binary.BigEndian.Uint16(query[2:4])
	// QR=1, keep OPCODE and RD, set RA, RCODE=0.
	flags = 0x8000 | (flags & 0x7900) | 0x0080
	binary.BigEndian.PutUint16(resp[2:4], flags)
	binary.BigEndian.PutUint16(resp[4:6], 1)
	binary.BigEndian.PutUint16(resp[6:8], answers)
	binary.BigEndian.PutUint16(resp[8:10], 0)
	binary.BigEndian.PutUint16(resp[10:12], 0)
	return resp
}

// Answer synthesises a local answer for query when FakeDNS applies.
// A -> synthetic IPv4; AAAA/HTTPS/SVCB -> empty NOERROR (forces IPv4 + TCP
// through the tunnel). Other types return ok=false and go to the tunnel.
func (p *Pool) Answer(query []byte, ttl uint32) ([]byte, bool) {
	if p == nil {
		return nil, false
	}
	name, qType, qClass, end, ok := questionEnd(query)
	if !ok || qClass != classIN || shouldBypass(name) {
		return nil, false
	}
	if ttl == 0 {
		ttl = DefaultTTL
	}
	switch qType {
	case typeA:
		ip := p.Allocate(name).As4()
		resp := responseHeader(query, end, 1)
		resp = append(resp, 0xC0, 0x0C) // pointer to question name
		resp = binary.BigEndian.AppendUint16(resp, typeA)
		resp = binary.BigEndian.AppendUint16(resp, classIN)
		resp = binary.BigEndian.AppendUint32(resp, ttl)
		resp = binary.BigEndian.AppendUint16(resp, 4)
		resp = append(resp, ip[:]...)
		return resp, true
	case typeAAAA, typeHTTPS, typeSVCB:
		return responseHeader(query, end, 0), true
	default:
		return nil, false
	}
}
