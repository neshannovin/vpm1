package dnscache

import (
	"encoding/binary"
	"testing"
	"time"
)

// buildResponse builds "example.com A" with one answer of the given TTL.
func buildResponse(ttl uint32, rcode uint8) []byte {
	b := []byte{0x00, 0x00, 0x81, 0x80 | rcode, 0, 1, 0, 1, 0, 0, 0, 0}
	b = append(b, 7, 'e', 'x', 'a', 'm', 'p', 'l', 'e', 3, 'c', 'o', 'm', 0, 0, 1, 0, 1)
	b = append(b, 0xC0, 0x0C, 0, 1, 0, 1)
	b = binary.BigEndian.AppendUint32(b, ttl)
	b = append(b, 0, 4, 93, 184, 216, 34)
	return b
}

func buildNXDomain(soaTTL, soaMin uint32) []byte {
	b := []byte{0x00, 0x00, 0x81, 0x83, 0, 1, 0, 0, 0, 1, 0, 0}
	b = append(b, 7, 'e', 'x', 'a', 'm', 'p', 'l', 'e', 3, 'c', 'o', 'm', 0, 0, 1, 0, 1)
	rdata := []byte{0xC0, 0x0C, 0xC0, 0x0C}
	for i := 0; i < 4; i++ {
		rdata = binary.BigEndian.AppendUint32(rdata, 100)
	}
	rdata = binary.BigEndian.AppendUint32(rdata, soaMin)
	b = append(b, 0xC0, 0x0C, 0, 6, 0, 1)
	b = binary.BigEndian.AppendUint32(b, soaTTL)
	b = binary.BigEndian.AppendUint16(b, uint16(len(rdata)))
	return append(b, rdata...)
}

func TestExtractTTL(t *testing.T) {
	if ttl, ok := ExtractTTL(buildResponse(300, 0)); !ok || ttl != 300 {
		t.Fatalf("answer ttl = %d, %v", ttl, ok)
	}
	if ttl, ok := ExtractTTL(buildNXDomain(900, 120)); !ok || ttl != 120 {
		t.Fatalf("negative ttl = %d, %v", ttl, ok)
	}
	if _, ok := ExtractTTL([]byte("\x00\x00answer")); ok {
		t.Fatal("garbage must not parse")
	}
}

func TestRewriteTTLs(t *testing.T) {
	out := RewriteTTLs(buildResponse(300, 0), func(v uint32) uint32 { return v - 100 })
	if ttl, _ := ExtractTTL(out); ttl != 200 {
		t.Fatalf("rewritten ttl = %d", ttl)
	}
}

func TestServeStaleLifecycle(t *testing.T) {
	s := New(100, 24*time.Hour, time.Minute)
	s.SetTTLPolicy(10*time.Second, time.Hour, time.Hour)
	key := BuildKey("example.com", 1, 1)
	now := time.Now()
	s.SetReady(key, "example.com", 1, 1, buildResponse(60, 0), now)

	fresh := s.LookupOrCreatePending(key, "example.com", 1, 1, now.Add(20*time.Second))
	if fresh.Status != StatusReady || fresh.Stale || fresh.RefreshNeeded {
		t.Fatalf("expected fresh hit, got %+v", fresh)
	}
	if ttl, _ := ExtractTTL(fresh.Response); ttl != 40 {
		t.Fatalf("expected decremented ttl 40, got %d", ttl)
	}

	stale := s.LookupOrCreatePending(key, "example.com", 1, 1, now.Add(2*time.Minute))
	if stale.Status != StatusReady || !stale.Stale || !stale.RefreshNeeded {
		t.Fatalf("expected stale hit with refresh, got %+v", stale)
	}
	if ttl, _ := ExtractTTL(stale.Response); ttl != StaleAnswerTTL {
		t.Fatalf("stale ttl = %d", ttl)
	}
	again := s.LookupOrCreatePending(key, "example.com", 1, 1, now.Add(2*time.Minute+time.Second))
	if again.RefreshNeeded {
		t.Fatal("refresh must be rate limited")
	}

	dead := s.LookupOrCreatePending(key, "example.com", 1, 1, now.Add(3*time.Hour))
	if dead.Status != StatusPending || !dead.DispatchNeeded {
		t.Fatalf("expected miss after stale window, got %+v", dead)
	}
}

func TestClampMinTTL(t *testing.T) {
	s := New(100, 24*time.Hour, time.Minute)
	s.SetTTLPolicy(60*time.Second, time.Hour, 0)
	key := BuildKey("example.com", 1, 1)
	now := time.Now()
	s.SetReady(key, "example.com", 1, 1, buildResponse(5, 0), now)
	res := s.LookupOrCreatePending(key, "example.com", 1, 1, now.Add(30*time.Second))
	if res.Status != StatusReady {
		t.Fatalf("min TTL clamp not applied: %+v", res)
	}
}

func TestClearPendingKey(t *testing.T) {
	s := New(100, time.Hour, time.Hour)
	key := BuildKey("example.com", 1, 1)
	now := time.Now()
	s.LookupOrCreatePending(key, "example.com", 1, 1, now)
	if res := s.LookupOrCreatePending(key, "example.com", 1, 1, now); res.DispatchNeeded {
		t.Fatal("second lookup should coalesce")
	}
	s.ClearPendingKey(key)
	if res := s.LookupOrCreatePending(key, "example.com", 1, 1, now); !res.DispatchNeeded {
		t.Fatal("cleared key must dispatch again")
	}
}
