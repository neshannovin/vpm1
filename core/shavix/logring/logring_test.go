package logring

import "testing"

func TestRingWrap(t *testing.T) {
	r := New(64)
	for i := 0; i < 100; i++ {
		r.Add("INFO", "line")
	}
	all := r.After(0, 0)
	if len(all) != 64 || all[0].Seq != 37 || all[63].Seq != 100 {
		t.Fatalf("got %d lines, first=%d last=%d", len(all), all[0].Seq, all[len(all)-1].Seq)
	}
	if tail := r.After(98, 10); len(tail) != 2 {
		t.Fatalf("tail = %d", len(tail))
	}
	if r.LastSeq() != 100 {
		t.Fatal("last seq")
	}
}
