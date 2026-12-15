package main

import (
	"context"
	"crypto/tls"
	"crypto/x509"
	"encoding/base64"
	"errors"
	"fmt"
	"io"
	"log"
	"net/http"
	"strings"
	"sync"
	"time"

	kerrors "k8s.io/apimachinery/pkg/api/errors"
	v1 "k8s.io/apimachinery/pkg/apis/meta/v1"
	"k8s.io/apimachinery/pkg/runtime/schema"
	"k8s.io/client-go/dynamic"
)

const (
	// catalogAPI is where VelaUX serves its Backstage catalog; the relay maps /<path> onto it.
	catalogAPI = "/api/v1/catalog/backstage"
	// keyRereadAfter is how long a key read from the Secret is used before it is read again.
	keyRereadAfter = time.Minute
	// relayTimeout bounds one read of VelaUX, which may itself be waiting on a hub.
	relayTimeout = 60 * time.Second
)

var errSecretNotFound = errors.New("not found")

// passedToVelaUX are the request headers the relay hands on; the caller's own Authorization never is.
var passedToVelaUX = []string{"Accept", "Accept-Encoding", "If-None-Match", "If-Modified-Since"}

// passedBack are VelaUX's response headers the relay hands back.
var passedBack = []string{"Content-Type", "Content-Encoding", "ETag", "Last-Modified", "Cache-Control", "Vary", "Retry-After"}

// Relay reads the catalog from VelaUX with a service key, for a Backstage that cannot send one.
type Relay struct {
	// API is VelaUX's address, a hub's or a Global Portal's.
	API string
	// SecretName is the key's Secret as namespace/name, for messages.
	SecretName string
	// ReadSecret reads the Secret's data: key, and optionally ca.crt for VelaUX's certificate.
	ReadSecret func(ctx context.Context) (map[string][]byte, error)

	now      func() time.Time
	mu       sync.Mutex
	key      string
	ca       string
	client   *http.Client
	readAt   time.Time
	keyError error
}

// credentials is the key and a client trusting the Secret's CA, read again once keyRereadAfter has passed.
func (r *Relay) credentials(ctx context.Context) (string, *http.Client, error) {
	r.mu.Lock()
	defer r.mu.Unlock()
	now := time.Now
	if r.now != nil {
		now = r.now
	}
	if !r.readAt.IsZero() && now().Sub(r.readAt) < keyRereadAfter {
		return r.key, r.client, r.keyError
	}
	r.readAt = now()
	data, err := r.ReadSecret(ctx)
	switch {
	case errors.Is(err, errSecretNotFound):
		r.keyError = fmt.Errorf("Secret %s not found", r.SecretName)
	case err != nil:
		r.keyError = fmt.Errorf("Secret %s could not be read: %w", r.SecretName, err)
	case strings.TrimSpace(string(data["key"])) == "":
		r.keyError = fmt.Errorf("Secret %s has no key", r.SecretName)
	default:
		r.keyError = nil
		r.key = strings.TrimSpace(string(data["key"]))
		if ca := string(data["ca.crt"]); r.client == nil || ca != r.ca {
			client, err := clientTrusting(ca)
			if err != nil {
				r.keyError = fmt.Errorf("Secret %s ca.crt: %w", r.SecretName, err)
				break
			}
			r.ca, r.client = ca, client
		}
	}
	return r.key, r.client, r.keyError
}

// clientTrusting is an HTTP client trusting the system's CAs and ca, if any.
func clientTrusting(ca string) (*http.Client, error) {
	transport := http.DefaultTransport.(*http.Transport).Clone()
	transport.DisableCompression = true
	if ca != "" {
		pool, err := x509.SystemCertPool()
		if err != nil {
			pool = x509.NewCertPool()
		}
		if !pool.AppendCertsFromPEM([]byte(ca)) {
			return nil, errors.New("no certificate in it")
		}
		transport.TLSClientConfig = &tls.Config{RootCAs: pool, MinVersion: tls.VersionTLS12}
	}
	return &http.Client{Transport: transport, Timeout: relayTimeout}, nil
}

// relay passes the read to VelaUX's catalog with the key, adding the
// addon's own query where the read does not carry it, and hands back VelaUX's
// status, headers and body as they are.
func (s *Server) relay(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodGet {
		w.WriteHeader(http.StatusMethodNotAllowed)
		return
	}
	key, client, err := s.Relay.credentials(r.Context())
	if err != nil {
		log.Println(err)
		http.Error(w, err.Error(), http.StatusServiceUnavailable)
		return
	}
	q := r.URL.Query()
	if _, ok := q["excludeNamespaces"]; !ok {
		q.Set("excludeNamespaces", strings.Join(s.ExcludeNamespaces, ","))
	}
	if _, ok := q["linkBase"]; !ok && s.VelaUXURL != "" {
		q.Set("linkBase", strings.TrimSuffix(s.VelaUXURL, "/"))
	}
	target := strings.TrimSuffix(s.Relay.API, "/") + catalogAPI + r.URL.EscapedPath() + "?" + q.Encode()
	req, err := http.NewRequestWithContext(r.Context(), http.MethodGet, target, nil)
	if err != nil {
		http.Error(w, err.Error(), http.StatusInternalServerError)
		return
	}
	for _, h := range passedToVelaUX {
		if v := r.Header.Get(h); v != "" {
			req.Header.Set(h, v)
		}
	}
	req.Header.Set("Authorization", "Bearer "+key)
	res, err := client.Do(req)
	if err != nil {
		log.Println("reading VelaUX's catalog:", err)
		http.Error(w, "VelaUX could not be reached: "+err.Error(), http.StatusServiceUnavailable)
		return
	}
	defer res.Body.Close()
	for _, h := range passedBack {
		if v := res.Header.Get(h); v != "" {
			w.Header().Set(h, v)
		}
	}
	if res.StatusCode >= 400 {
		log.Println("VelaUX answered", res.Status, "for", r.URL.Path)
	}
	w.WriteHeader(res.StatusCode)
	_, _ = io.Copy(w, res.Body)
}

// legacyJSON answers the old provider module's path, which has no VelaUX counterpart.
func legacyJSON(w http.ResponseWriter, _ *http.Request) {
	http.Error(w, "the entity JSON is served only with --source=connector; read /catalog-info.yaml", http.StatusNotFound)
}

var secretsResource = schema.GroupVersionResource{Version: "v1", Resource: "secrets"}

// SecretReader reads one Secret's data through the Kubernetes API.
func SecretReader(client dynamic.Interface, namespace, name string) func(ctx context.Context) (map[string][]byte, error) {
	return func(ctx context.Context) (map[string][]byte, error) {
		obj, err := client.Resource(secretsResource).Namespace(namespace).Get(ctx, name, v1.GetOptions{})
		if kerrors.IsNotFound(err) {
			return nil, errSecretNotFound
		}
		if err != nil {
			return nil, err
		}
		raw, _ := obj.Object["data"].(map[string]interface{})
		out := map[string][]byte{}
		for k, v := range raw {
			s, _ := v.(string)
			b, err := decodeBase64(s)
			if err != nil {
				return nil, fmt.Errorf("%s: %w", k, err)
			}
			out[k] = b
		}
		return out, nil
	}
}

func decodeBase64(s string) ([]byte, error) {
	return base64.StdEncoding.DecodeString(s)
}
