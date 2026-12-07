// Package logring is a fixed-size, sequence-numbered log buffer that lets
// GUIs poll "everything after N" cheaply. MIT License.
package logring

import (
	"strings"
	"sync"
	"time"
)

// Line is one log record.
type Line struct {
	Seq   uint64 `json:"seq"`
	Time  int64  `json:"t"`
	Level string `json:"lvl"`
	Text  string `json:"msg"`
}

// Ring stores the most recent lines.
type Ring struct {
	mu    sync.Mutex
	lines []Line
	start int
	count int
	seq   uint64
}

// New creates a ring with the given capacity (min 64).
func New(capacity int) *Ring {
	if capacity < 64 {
		capacity = 64
	}
	return &Ring{lines: make([]Line, capacity)}
}

var levelNames = [...]string{"DEBUG", "INFO", "WARN", "ERROR"}

// LevelName maps a logger level to text.
func LevelName(level int) string {
	if level >= 0 && level < len(levelNames) {
		return levelNames[level]
	}
	return "INFO"
}

// Add appends a line and returns its sequence number.
func (r *Ring) Add(level string, text string) uint64 {
	text = strings.TrimRight(text, "\r\n")
	if len(text) > 2000 {
		text = text[:2000] + "…"
	}
	r.mu.Lock()
	defer r.mu.Unlock()
	r.seq++
	idx := (r.start + r.count) % len(r.lines)
	if r.count == len(r.lines) {
		r.start = (r.start + 1) % len(r.lines)
		idx = (r.start + r.count - 1) % len(r.lines)
	} else {
		r.count++
	}
	r.lines[idx] = Line{Seq: r.seq, Time: time.Now().UnixMilli(), Level: level, Text: text}
	return r.seq
}

// After returns up to max lines with Seq > after.
func (r *Ring) After(after uint64, max int) []Line {
	r.mu.Lock()
	defer r.mu.Unlock()
	if max <= 0 || max > r.count {
		max = r.count
	}
	out := make([]Line, 0, max)
	for i := 0; i < r.count && len(out) < max; i++ {
		line := r.lines[(r.start+i)%len(r.lines)]
		if line.Seq > after {
			out = append(out, line)
		}
	}
	return out
}

// Clear removes every line but keeps the sequence counter.
func (r *Ring) Clear() {
	r.mu.Lock()
	r.start, r.count = 0, 0
	r.mu.Unlock()
}

// LastSeq returns the sequence number of the newest line.
func (r *Ring) LastSeq() uint64 {
	r.mu.Lock()
	defer r.mu.Unlock()
	return r.seq
}
