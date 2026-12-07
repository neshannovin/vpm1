package profile

import (
	"encoding/json"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"shavix-core/internal/config"
)

func sample() Profile {
	return Profile{
		ID: "p/1", Name: "Test", Domains: []string{" T.Example.COM. "}, Key: "k", Encryption: 2,
		Resolvers: "8.8.8.8\n# comment\n1.1.1.1:53, 8.8.8.8", Preset: "auto", SocksPort: 0,
	}
}

func TestValidateNormalises(t *testing.T) {
	p := sample()
	if err := p.Validate(); err != nil {
		t.Fatal(err)
	}
	if p.Domains[0] != "t.example.com" || p.ID != "p1" || p.SocksPort != 10808 {
		t.Fatalf("unexpected %+v", p)
	}
	if got := ResolverLines(p.Resolvers); len(got) != 2 {
		t.Fatalf("resolver lines = %v", got)
	}
}

func TestValidateRejects(t *testing.T) {
	p := sample()
	p.Key = ""
	if err := p.Validate(); err == nil {
		t.Fatal("missing key must fail")
	}
	p = sample()
	p.Resolvers = "# none"
	if err := p.Validate(); err == nil {
		t.Fatal("missing resolvers must fail")
	}
}

func TestLadder(t *testing.T) {
	if l := Ladder("auto"); len(l) != 2 || l[1] != PresetSurvival {
		t.Fatalf("auto ladder = %v", l)
	}
	if l := Ladder(PresetTurbo); len(l) != 1 {
		t.Fatalf("turbo ladder = %v", l)
	}
}

func TestEngineFilesLoadAndKeepRanking(t *testing.T) {
	dir := t.TempDir()
	p := sample()
	if err := p.Validate(); err != nil {
		t.Fatal(err)
	}
	p.Advanced = map[string]any{"arq_window_size": 777.0}
	cfgPath, err := p.WriteEngineFiles(dir, PresetTurbo)
	if err != nil {
		t.Fatal(err)
	}
	raw, _ := os.ReadFile(cfgPath)
	var doc map[string]any
	if err := json.Unmarshal(raw, &doc); err != nil {
		t.Fatal(err)
	}
	if doc["ARQ_WINDOW_SIZE"].(float64) != 777 {
		t.Fatal("advanced override lost")
	}
	cfg, err := config.LoadClientConfig(cfgPath)
	if err != nil {
		t.Fatalf("engine rejected generated config: %v", err)
	}
	if cfg.ARQWindowSize != 777 || cfg.ListenPort != 10808 || len(cfg.Resolvers) != 2 {
		t.Fatalf("unexpected engine config: window=%d port=%d resolvers=%d", cfg.ARQWindowSize, cfg.ListenPort, len(cfg.Resolvers))
	}

	resolvers := filepath.Join(dir, "client_resolvers.txt")
	block := config.AutoRankedHeaderMarker + "\n1.1.1.1:53\n" + config.AutoRankedFooterMarker
	if err := os.WriteFile(resolvers, []byte(block+"\n8.8.8.8\n1.1.1.1:53\n"), 0o600); err != nil {
		t.Fatal(err)
	}
	if _, err := p.WriteEngineFiles(dir, PresetBalanced); err != nil {
		t.Fatal(err)
	}
	after, _ := os.ReadFile(resolvers)
	if !strings.Contains(string(after), config.AutoRankedHeaderMarker) {
		t.Fatal("ranked block must survive rewrites (warm start)")
	}
}

func TestUnknownAdvancedKeys(t *testing.T) {
	p := sample()
	p.Advanced = map[string]any{"ARQ_WINDOW_SIZE": 1, "NOPE_KEY": 2}
	if u := p.UnknownAdvancedKeys(); len(u) != 1 || u[0] != "NOPE_KEY" {
		t.Fatalf("unknown = %v", u)
	}
}
