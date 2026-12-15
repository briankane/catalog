package main

import (
	"context"
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"net/http/httptest"
	"testing"
)

func fakeLister(apps ...Application) Lister {
	return func(_ context.Context, ns string) ([]Application, error) {
		var out []Application
		for _, a := range apps {
			if ns == "" || a.Metadata.Namespace == ns {
				out = append(out, a)
			}
		}
		return out, nil
	}
}

func shopApp() Application {
	return Application{
		Metadata: ApplicationMeta{
			Name:      "shop",
			Namespace: "shop",
			Labels:    map[string]string{"team": "shop"},
			Annotations: map[string]string{
				"backstage.oam.dev/owner":                          "group:default/shop-team",
				"backstage.oam.dev/description":                    "The shop.",
				"backstage.oam.dev/tags":                           "shop, demo",
				"github.com/project-slug":                          "acme/shop",
				"kubectl.kubernetes.io/last-applied-configuration": `{"spec":{}}`,
				"app.oam.dev/publishVersion":                       "v1",
			},
		},
		Spec: ApplicationSpec{Components: []ApplicationComponent{
			{
				Name: "frontend",
				Type: "webservice",
				Traits: []ApplicationTrait{{
					Type:       "backstage",
					Properties: json.RawMessage(`{"type":"website","lifecycle":"production","title":"Storefront","links":[{"url":"https://shop.example.com","title":"Shop"}]}`),
				}},
				DependsOn: []string{"api"},
			},
			{Name: "api", Type: "webservice"},
			{
				Name: "org",
				Type: "webservice",
				Traits: []ApplicationTrait{{
					Type:       "backstage-location",
					Properties: json.RawMessage(`{"targets":["https://example.com/group.yaml"]}`),
				}},
			},
		}},
	}
}

func get(t *testing.T, s *Server, path string) (int, string, string) {
	t.Helper()
	rec := httptest.NewRecorder()
	s.Handler().ServeHTTP(rec, httptest.NewRequest(http.MethodGet, path, nil))
	body, _ := io.ReadAll(rec.Body)
	return rec.Code, rec.Header().Get("Content-Type"), string(body)
}

func TestJSONKeepsItsShape(t *testing.T) {
	s := &Server{List: fakeLister(shopApp())}
	code, ctype, body := get(t, s, "/")
	if code != http.StatusOK || ctype != "application/json" {
		t.Fatalf("got %d %q", code, ctype)
	}
	var got []Entity
	if err := json.Unmarshal([]byte(body), &got); err != nil {
		t.Fatal(err)
	}
	if len(got) != 5 {
		t.Fatalf("want System, three Components and a Location, got %d", len(got))
	}
	sys := got[0]
	if sys.Kind != "System" || sys.Metadata.Name != "shop" || sys.Spec["owner"] != "group:default/shop-team" || sys.Spec["domain"] != "kubevela" {
		t.Errorf("system: %+v %+v", sys.Metadata, sys.Spec)
	}
	if sys.Metadata.Annotations[managedByLocation] != "vela-app:shop:shop" {
		t.Errorf("system keeps its managed-by-location: %v", sys.Metadata.Annotations)
	}
	fe := got[1]
	if fe.Kind != "Component" || fe.Metadata.Name != "frontend" || fe.Metadata.Title != "Storefront" || fe.Spec["type"] != "website" || fe.Spec["lifecycle"] != "production" || fe.Spec["system"] != "shop" {
		t.Errorf("frontend: %+v %+v", fe.Metadata, fe.Spec)
	}
	if len(fe.Relations) != 0 {
		t.Errorf("frontend relations: %+v", fe.Relations)
	}
	api := got[2]
	if api.Metadata.Name != "api" || api.Spec["type"] != "webservice" || api.Spec["lifecycle"] != "default" {
		t.Errorf("api: %+v %+v", api.Metadata, api.Spec)
	}
	loc := got[4]
	if loc.Kind != "Location" || loc.Metadata.Name != "org" {
		t.Errorf("location: %+v", loc)
	}
}

func TestJSONFiltersByNamespace(t *testing.T) {
	other := shopApp()
	other.Metadata.Namespace = "other"
	s := &Server{List: fakeLister(shopApp(), other)}
	_, _, body := get(t, s, "/?ns=other")
	var got []Entity
	if err := json.Unmarshal([]byte(body), &got); err != nil {
		t.Fatal(err)
	}
	for _, e := range got {
		if e.Metadata.Namespace != "other" {
			t.Errorf("%s/%s is not in other", e.Metadata.Namespace, e.Metadata.Name)
		}
	}
}

func TestRefusesOtherMethods(t *testing.T) {
	s := &Server{List: fakeLister()}
	rec := httptest.NewRecorder()
	s.Handler().ServeHTTP(rec, httptest.NewRequest(http.MethodPost, "/", nil))
	if rec.Code != http.StatusMethodNotAllowed {
		t.Fatalf("got %d", rec.Code)
	}
}

func TestListErrorIsAServerError(t *testing.T) {
	s := &Server{List: func(context.Context, string) ([]Application, error) { return nil, errors.New("forbidden") }}
	if code, _, _ := get(t, s, "/"); code != http.StatusInternalServerError {
		t.Fatalf("got %d", code)
	}
}

func TestHealthz(t *testing.T) {
	s := &Server{List: fakeLister()}
	if code, _, body := get(t, s, "/healthz"); code != http.StatusOK || body != "ok" {
		t.Fatalf("got %d %q", code, body)
	}
}
