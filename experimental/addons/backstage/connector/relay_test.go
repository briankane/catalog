package main

import (
	"context"
	"io"
	"net/http"
	"net/http/httptest"
	"net/url"
	"strings"
	"sync"
	"testing"
	"time"
)

// fakeVelaUX answers the catalog paths for one key, recording what it was asked.
type fakeVelaUX struct {
	*httptest.Server
	mu    sync.Mutex
	asked []*http.Request
}

func newFakeVelaUX(t *testing.T, key string) *fakeVelaUX {
	t.Helper()
	f := &fakeVelaUX{}
	f.Server = httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		f.mu.Lock()
		f.asked = append(f.asked, r.Clone(context.Background()))
		f.mu.Unlock()
		switch {
		case r.Header.Get("Authorization") != "Bearer "+key:
			w.WriteHeader(http.StatusUnauthorized)
			_, _ = w.Write([]byte(`{"BusinessCode":12002,"Message":"the key is not valid"}`))
		case r.URL.Path == "/api/v1/catalog/backstage/hubs/us/catalog-info.yaml":
			w.Header().Set("Retry-After", "30")
			w.WriteHeader(http.StatusServiceUnavailable)
			_, _ = w.Write([]byte(`{"BusinessCode":33002,"Message":"hub us is busy"}`))
		case r.URL.Path == "/api/v1/catalog/backstage/hubs/eu/catalog-info.yaml" && r.Header.Get("If-None-Match") == `"abc"`:
			w.Header().Set("ETag", `"abc"`)
			w.WriteHeader(http.StatusNotModified)
		case strings.HasPrefix(r.URL.Path, "/api/v1/catalog/backstage/"):
			w.Header().Set("ETag", `"abc"`)
			w.Header().Set("Content-Type", "application/yaml")
			_, _ = w.Write([]byte("---\nkind: System\n"))
		default:
			w.WriteHeader(http.StatusNotFound)
		}
	}))
	t.Cleanup(f.Close)
	return f
}

func (f *fakeVelaUX) last() *http.Request {
	f.mu.Lock()
	defer f.mu.Unlock()
	return f.asked[len(f.asked)-1]
}

func (f *fakeVelaUX) calls() int {
	f.mu.Lock()
	defer f.mu.Unlock()
	return len(f.asked)
}

// secretOf is a Secret reader returning data, or err.
type secretOf struct {
	mu    sync.Mutex
	data  map[string][]byte
	err   error
	reads int
}

func (s *secretOf) read(context.Context) (map[string][]byte, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	s.reads++
	return s.data, s.err
}

func relayTo(t *testing.T, f *fakeVelaUX, secret *secretOf) (*Server, *time.Time) {
	t.Helper()
	now := time.Date(2026, 12, 15, 9, 0, 0, 0, time.UTC)
	r := &Relay{API: f.URL, SecretName: "vela-system/backstage-velaux-key", ReadSecret: secret.read, now: func() time.Time { return now }}
	return &Server{Relay: r, VelaUXURL: "https://velaux.example.com", ExcludeNamespaces: []string{"vela-system"}}, &now
}

func relayGet(t *testing.T, s *Server, path string, header map[string]string) *http.Response {
	t.Helper()
	req := httptest.NewRequest(http.MethodGet, path, nil)
	for k, v := range header {
		req.Header.Set(k, v)
	}
	rec := httptest.NewRecorder()
	s.Handler().ServeHTTP(rec, req)
	return rec.Result()
}

func body(t *testing.T, res *http.Response) string {
	t.Helper()
	b, _ := io.ReadAll(res.Body)
	return string(b)
}

func TestTheRelayPassesThePathToVelaUXWithTheKey(t *testing.T) {
	f := newFakeVelaUX(t, "vsk_one")
	s, _ := relayTo(t, f, &secretOf{data: map[string][]byte{"key": []byte("vsk_one\n")}})
	for path, want := range map[string]string{
		"/catalog-info.yaml":             "/api/v1/catalog/backstage/catalog-info.yaml",
		"/hubs/eu/catalog-info.yaml?x=1": "/api/v1/catalog/backstage/hubs/eu/catalog-info.yaml",
	} {
		res := relayGet(t, s, path, nil)
		if res.StatusCode != http.StatusOK || body(t, res) != "---\nkind: System\n" {
			t.Errorf("%s: %d", path, res.StatusCode)
		}
		if got := f.last().URL.Path; got != want {
			t.Errorf("%s went to %s, want %s", path, got, want)
		}
	}
}

// The addon's own settings shape the read, unless the read already carries
// them, as each hub's target in a portal's index does.
func TestTheRelayAddsItsOwnQueryWhereAbsent(t *testing.T) {
	f := newFakeVelaUX(t, "k")
	s, _ := relayTo(t, f, &secretOf{data: map[string][]byte{"key": []byte("k")}})
	relayGet(t, s, "/catalog-info.yaml", nil)
	q := f.last().URL.Query()
	if q.Get("excludeNamespaces") != "vela-system" || q.Get("linkBase") != "https://velaux.example.com" {
		t.Errorf("query %v", q)
	}
	relayGet(t, s, "/hubs/eu/catalog-info.yaml?excludeNamespaces=&linkBase="+url.QueryEscape("https://portal.example.com"), nil)
	q = f.last().URL.Query()
	if _, ok := q["excludeNamespaces"]; !ok || q.Get("excludeNamespaces") != "" || q.Get("linkBase") != "https://portal.example.com" {
		t.Errorf("the read's own query is kept: %v", q)
	}
}

func TestTheRelayKeepsHeadersBothWays(t *testing.T) {
	f := newFakeVelaUX(t, "k")
	s, _ := relayTo(t, f, &secretOf{data: map[string][]byte{"key": []byte("k")}})
	res := relayGet(t, s, "/hubs/eu/catalog-info.yaml", map[string]string{"If-None-Match": `"abc"`, "Authorization": "Bearer someone-elses"})
	if res.StatusCode != http.StatusNotModified || res.Header.Get("ETag") != `"abc"` {
		t.Errorf("304 and its ETag kept: %d %q", res.StatusCode, res.Header.Get("ETag"))
	}
	if f.last().Header.Get("Authorization") != "Bearer k" {
		t.Errorf("only the relay's key goes to VelaUX")
	}
	res = relayGet(t, s, "/catalog-info.yaml", nil)
	if res.Header.Get("ETag") != `"abc"` || res.Header.Get("Content-Type") != "application/yaml" {
		t.Errorf("headers %v", res.Header)
	}
}

func TestTheRelayKeepsVelaUXsRefusals(t *testing.T) {
	f := newFakeVelaUX(t, "k")
	s, _ := relayTo(t, f, &secretOf{data: map[string][]byte{"key": []byte("wrong")}})
	res := relayGet(t, s, "/catalog-info.yaml", nil)
	if res.StatusCode != http.StatusUnauthorized || !strings.Contains(body(t, res), "the key is not valid") {
		t.Errorf("401 with VelaUX's message: %d", res.StatusCode)
	}
	s, _ = relayTo(t, f, &secretOf{data: map[string][]byte{"key": []byte("k")}})
	res = relayGet(t, s, "/hubs/us/catalog-info.yaml", nil)
	if res.StatusCode != http.StatusServiceUnavailable || res.Header.Get("Retry-After") != "30" || !strings.Contains(body(t, res), "hub us is busy") {
		t.Errorf("503 with Retry-After: %d %v", res.StatusCode, res.Header)
	}
}

// A missing Secret is a 503, so Backstage keeps what it has and the enable never waits on it.
func TestAMissingSecretIsUnavailable(t *testing.T) {
	f := newFakeVelaUX(t, "k")
	s, _ := relayTo(t, f, &secretOf{err: errSecretNotFound})
	res := relayGet(t, s, "/catalog-info.yaml", nil)
	if res.StatusCode != http.StatusServiceUnavailable || !strings.Contains(body(t, res), "Secret vela-system/backstage-velaux-key not found") {
		t.Errorf("%d", res.StatusCode)
	}
	s, _ = relayTo(t, f, &secretOf{data: map[string][]byte{"token": []byte("k")}})
	if res := relayGet(t, s, "/catalog-info.yaml", nil); res.StatusCode != http.StatusServiceUnavailable {
		t.Errorf("a Secret with no key: %d", res.StatusCode)
	}
	if f.calls() != 0 {
		t.Errorf("VelaUX was called with no key")
	}
}

func TestARotatedKeyIsReadWithinAMinute(t *testing.T) {
	f := newFakeVelaUX(t, "two")
	secret := &secretOf{data: map[string][]byte{"key": []byte("one")}}
	s, now := relayTo(t, f, secret)
	relayGet(t, s, "/catalog-info.yaml", nil)
	secret.mu.Lock()
	secret.data = map[string][]byte{"key": []byte("two")}
	secret.mu.Unlock()
	if res := relayGet(t, s, "/catalog-info.yaml", nil); res.StatusCode != http.StatusUnauthorized {
		t.Errorf("the key is kept for a minute: %d", res.StatusCode)
	}
	if secret.reads != 1 {
		t.Errorf("read %d times", secret.reads)
	}
	*now = now.Add(61 * time.Second)
	if res := relayGet(t, s, "/catalog-info.yaml", nil); res.StatusCode != http.StatusOK {
		t.Errorf("the new key after a minute: %d", res.StatusCode)
	}
}

func TestTheRelayServesNoLegacyJSON(t *testing.T) {
	f := newFakeVelaUX(t, "k")
	s, _ := relayTo(t, f, &secretOf{data: map[string][]byte{"key": []byte("k")}})
	res := relayGet(t, s, "/", nil)
	if res.StatusCode != http.StatusNotFound || !strings.Contains(body(t, res), "connector") {
		t.Errorf("%d", res.StatusCode)
	}
	if res := relayGet(t, s, "/healthz", nil); res.StatusCode != http.StatusOK {
		t.Errorf("healthz %d", res.StatusCode)
	}
	if f.calls() != 0 {
		t.Errorf("neither reached VelaUX")
	}
}

func TestTheSourceFlagsGoTogether(t *testing.T) {
	for _, args := range [][]string{
		{"--source=velaux"},
		{"--source=velaux", "--velaux-api=https://velaux"},
		{"--source=other"},
		{"--velaux-api=https://velaux", "--velaux-key-secret=k"},
	} {
		if _, err := parseOptions(args); err == nil {
			t.Errorf("%v accepted", args)
		}
	}
	o, err := parseOptions([]string{"--source=velaux", "--velaux-api=https://velaux", "--velaux-key-secret=backstage-velaux-key"})
	if err != nil || o.Source != "velaux" || o.VelaUXKeySecret != "backstage-velaux-key" {
		t.Errorf("%+v %v", o, err)
	}
}
