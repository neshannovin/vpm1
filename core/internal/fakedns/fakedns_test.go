package fakedns

import (
	"encoding/binary"
	"net/netip"
	"testing"
)

func query(name string, qType uint16) []byte {
	b := []byte{0x12, 0x34, 0x01, 0x00, 0, 1, 0, 0, 0, 0, 0, 0}
	start := 0
	for i := 0; i <= len(name); i++ {
		if i == len(name) || name[i] == '.' {
			b = append(b, byte(i-start))
			b = append(b, name[start:i]...)
			start = i + 1
		}
	}
	b = append(b, 0)
	b = binary.BigEndian.AppendUint16(b, qType)
	return binary.BigEndian.AppendUint16(b, 1)
}

func TestAnswerA(t *testing.T) {
	p, err := NewPool(DefaultCIDR)
	if err != nil {
		t.Fatal(err)
	}
	resp, ok := p.Answer(query("www.Example.com", 1), 60)
	if !ok {
		t.Fatal("expected synthetic answer")
	}
	if resp[0] != 0x12 || resp[1] != 0x34 || resp[2]&0x80 == 0 {
		t.Fatal("bad header")
	}
	if binary.BigEndian.Uint16(resp[6:8]) != 1 {
		t.Fatal("expected one answer")
	}
	ip := netip.AddrFrom4([4]byte(resp[len(resp)-4:]))
	if !p.Contains(ip) {
		t.Fatalf("ip %s outside pool", ip)
	}
	name, ok := p.Lookup(ip)
	if !ok || name != "www.example.com" {
		t.Fatalf("reverse lookup = %q %v", name, ok)
	}
	again := p.Allocate("WWW.example.com.")
	if again != ip {
		t.Fatal("allocation must be stable")
	}
}

func TestAnswerAAAAEmptyAndBypass(t *testing.T) {
	p, _ := NewPool(DefaultCIDR)
	resp, ok := p.Answer(query("example.com", 28), 60)
	if !ok || binary.BigEndian.Uint16(resp[6:8]) != 0 {
		t.Fatal("AAAA must be empty NOERROR")
	}
	if _, ok := p.Answer(query("printer.local", 1), 60); ok {
		t.Fatal(".local must bypass")
	}
	if _, ok := p.Answer(query("example.com", 16), 60); ok {
		t.Fatal("TXT must go to the tunnel")
	}
}

func TestRingEviction(t *testing.T) {
	p, _ := NewPool("10.0.0.0/30")
	a := p.Allocate("a.com")
	p.Allocate("b.com")
	c := p.Allocate("c.com") // wraps and evicts a.com
	if a != c {
		t.Fatalf("expected reuse of %s, got %s", a, c)
	}
	if _, ok := p.Lookup(a); !ok {
		t.Fatal("reused address must map to the newest name")
	}
	if name, _ := p.Lookup(a); name != "c.com" {
		t.Fatalf("got %s", name)
	}
}
