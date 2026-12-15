package main

import (
	"encoding/json"
	"net/http"
	"reflect"
	"strings"
	"testing"

	"sigs.k8s.io/yaml"
)

func catalog(t *testing.T, s *Server, path string) map[string]Entity {
	t.Helper()
	code, ctype, body := get(t, s, path)
	if code != http.StatusOK {
		t.Fatalf("got %d: %s", code, body)
	}
	if ctype != "application/yaml" {
		t.Fatalf("content type %q", ctype)
	}
	out := map[string]Entity{}
	for _, doc := range strings.Split(body, "\n---\n") {
		if strings.TrimSpace(doc) == "" {
			continue
		}
		var e Entity
		if err := yaml.Unmarshal([]byte(doc), &e); err != nil {
			t.Fatalf("%v in %q", err, doc)
		}
		out[e.Kind+":"+e.Metadata.Namespace+"/"+e.Metadata.Name] = e
	}
	return out
}

func TestCatalogNamesComponentsByApplication(t *testing.T) {
	got := catalog(t, &Server{List: fakeLister(shopApp())}, "/catalog-info.yaml")
	var keys []string
	for k := range got {
		keys = append(keys, k)
	}
	for _, want := range []string{"System:shop/shop", "Component:shop/shop-frontend", "Component:shop/shop-api", "Component:shop/shop-org", "Location:shop/shop-org"} {
		if _, ok := got[want]; !ok {
			t.Errorf("missing %s in %v", want, keys)
		}
	}
	if len(got) != 5 {
		t.Errorf("want 5 entities, got %v", keys)
	}
	if fe := got["Component:shop/shop-frontend"]; fe.Metadata.Title != "Storefront" {
		t.Errorf("the trait's title wins: %q", fe.Metadata.Title)
	}
	if api := got["Component:shop/shop-api"]; api.Metadata.Title != "api" {
		t.Errorf("title is the component name: %q", api.Metadata.Title)
	}
}

func TestCatalogKeepsTwoApplicationsApart(t *testing.T) {
	other := shopApp()
	other.Metadata.Name = "outlet"
	got := catalog(t, &Server{List: fakeLister(shopApp(), other)}, "/catalog-info.yaml")
	for _, want := range []string{"Component:shop/shop-frontend", "Component:shop/outlet-frontend"} {
		if _, ok := got[want]; !ok {
			t.Errorf("missing %s", want)
		}
	}
}

func TestCatalogSpec(t *testing.T) {
	got := catalog(t, &Server{List: fakeLister(shopApp())}, "/catalog-info.yaml")
	fe := got["Component:shop/shop-frontend"].Spec
	want := map[string]interface{}{
		"type": "website", "lifecycle": "production", "owner": "group:default/shop-team", "system": "shop",
		"dependsOn": []interface{}{"component:shop/shop-api"},
	}
	if !reflect.DeepEqual(fe, want) {
		t.Errorf("frontend spec\n got %v\nwant %v", fe, want)
	}
	api := got["Component:shop/shop-api"].Spec
	if api["type"] != "webservice" || api["lifecycle"] != "default" || api["dependsOn"] != nil {
		t.Errorf("api spec %v", api)
	}
	sys := got["System:shop/shop"].Spec
	if sys["owner"] != "group:default/shop-team" || sys["domain"] != "domain:default/kubevela" {
		t.Errorf("system spec %v", sys)
	}
	loc := got["Location:shop/shop-org"].Spec
	if loc["type"] != "url" || !reflect.DeepEqual(loc["targets"], []interface{}{"https://example.com/group.yaml"}) {
		t.Errorf("location spec %v", loc)
	}
}

func TestCatalogDefaultsResolveToTheShippedGroupAndDomain(t *testing.T) {
	app := Application{
		Metadata: ApplicationMeta{Name: "plain", Namespace: "team-a"},
		Spec:     ApplicationSpec{Components: []ApplicationComponent{{Name: "web", Type: "webservice"}}},
	}
	got := catalog(t, &Server{List: fakeLister(app)}, "/catalog-info.yaml")
	sys := got["System:team-a/plain"].Spec
	if sys["owner"] != "group:default/kubevela" || sys["domain"] != "domain:default/kubevela" {
		t.Errorf("system spec %v", sys)
	}
	if c := got["Component:team-a/plain-web"].Spec; c["owner"] != "group:default/kubevela" || c["system"] != "plain" {
		t.Errorf("component spec %v", c)
	}
}

func TestCatalogNamedSystem(t *testing.T) {
	app := shopApp()
	app.Metadata.Annotations["backstage.oam.dev/system"] = "retail"
	got := catalog(t, &Server{List: fakeLister(app)}, "/catalog-info.yaml")
	if _, ok := got["System:shop/shop"]; ok {
		t.Error("an Application naming another system makes no System of its own")
	}
	if c := got["Component:shop/shop-api"].Spec; c["system"] != "retail" {
		t.Errorf("component spec %v", c)
	}
}

func TestCatalogAnnotations(t *testing.T) {
	got := catalog(t, &Server{List: fakeLister(shopApp())}, "/catalog-info.yaml")
	for key, e := range got {
		a := e.Metadata.Annotations
		for _, k := range []string{managedByLocation, managedByOriginLocation, "kubectl.kubernetes.io/last-applied-configuration", "app.oam.dev/publishVersion", "backstage.oam.dev/owner"} {
			if _, ok := a[k]; ok {
				t.Errorf("%s carries %s", key, k)
			}
		}
	}
	if a := got["System:shop/shop"].Metadata.Annotations; a["github.com/project-slug"] != "acme/shop" {
		t.Errorf("system keeps the integration annotation: %v", a)
	}
	api := got["Component:shop/shop-api"].Metadata.Annotations
	want := map[string]string{
		"github.com/project-slug":                "acme/shop",
		"backstage.io/kubernetes-label-selector": "app.oam.dev/name=shop,app.oam.dev/component=api",
		"backstage.io/kubernetes-namespace":      "shop",
	}
	if !reflect.DeepEqual(api, want) {
		t.Errorf("api annotations\n got %v\nwant %v", api, want)
	}
}

func TestCatalogTraitAnnotationsWin(t *testing.T) {
	app := shopApp()
	app.Spec.Components[1].Traits = []ApplicationTrait{{
		Type:       "backstage",
		Properties: json.RawMessage(`{"annotations":{"backstage.io/kubernetes-id":"api","backstage.io/kubernetes-namespace":"payments","example.com/x":"y"}}`),
	}}
	got := catalog(t, &Server{List: fakeLister(app)}, "/catalog-info.yaml")
	a := got["Component:shop/shop-api"].Metadata.Annotations
	if a["backstage.io/kubernetes-namespace"] != "payments" || a["backstage.io/kubernetes-id"] != "api" || a["example.com/x"] != "y" || a["github.com/project-slug"] != "acme/shop" {
		t.Errorf("annotations %v", a)
	}
}

func TestCatalogLinksToVelaUX(t *testing.T) {
	app := shopApp()
	got := catalog(t, &Server{List: fakeLister(app), VelaUXURL: "https://velaux.example.com/"}, "/catalog-info.yaml")
	link := EntityLink{Url: "https://velaux.example.com/applications/shop", Title: "Open in VelaUX", Icon: "dashboard"}
	if l := got["System:shop/shop"].Metadata.Links; !reflect.DeepEqual(l, []EntityLink{link}) {
		t.Errorf("system links %v", l)
	}
	fe := got["Component:shop/shop-frontend"].Metadata.Links
	if !reflect.DeepEqual(fe, []EntityLink{{Url: "https://shop.example.com", Title: "Shop"}, link}) {
		t.Errorf("frontend links %v", fe)
	}

	app.Metadata.Annotations["app.oam.dev/appName"] = "shop-prod"
	got = catalog(t, &Server{List: fakeLister(app), VelaUXURL: "https://velaux.example.com"}, "/catalog-info.yaml")
	if l := got["System:shop/shop"].Metadata.Links; len(l) != 1 || l[0].Url != "https://velaux.example.com/applications/shop-prod" {
		t.Errorf("an Application made in VelaUX links by its VelaUX name: %v", l)
	}

	got = catalog(t, &Server{List: fakeLister(app)}, "/catalog-info.yaml")
	if l := got["System:shop/shop"].Metadata.Links; len(l) != 0 {
		t.Errorf("no VelaUX link without --velaux-url: %v", l)
	}
}

func TestCatalogLeavesOutOptedOutApplications(t *testing.T) {
	out := shopApp()
	out.Metadata.Name = "hidden"
	out.Metadata.Annotations["backstage.oam.dev/catalog"] = "false"
	s := &Server{List: fakeLister(shopApp(), out)}
	for k := range catalog(t, s, "/catalog-info.yaml") {
		if strings.Contains(k, "hidden") {
			t.Errorf("%s is listed", k)
		}
	}
	_, _, body := get(t, s, "/")
	if strings.Contains(body, "hidden") {
		t.Error("the JSON lists it too")
	}
}

func TestCatalogFiltersByNamespace(t *testing.T) {
	other := shopApp()
	other.Metadata.Namespace = "other"
	for k := range catalog(t, &Server{List: fakeLister(shopApp(), other)}, "/catalog-info.yaml?ns=other") {
		if !strings.Contains(k, ":other/") {
			t.Errorf("%s is not in other", k)
		}
	}
}

func TestCatalogNamesFitBackstage(t *testing.T) {
	app := Application{
		Metadata: ApplicationMeta{Name: strings.Repeat("a", 40), Namespace: "x"},
		Spec:     ApplicationSpec{Components: []ApplicationComponent{{Name: strings.Repeat("b", 40), Type: "worker"}}},
	}
	got := catalog(t, &Server{List: fakeLister(app)}, "/catalog-info.yaml")
	for k, e := range got {
		if e.Kind == "Component" {
			if len(e.Metadata.Name) > 63 {
				t.Errorf("%s is %d characters", k, len(e.Metadata.Name))
			}
			if e.Metadata.Title != strings.Repeat("b", 40) {
				t.Errorf("title %q", e.Metadata.Title)
			}
		}
	}
}

func TestCatalogTagsFitBackstage(t *testing.T) {
	app := shopApp()
	app.Metadata.Annotations["backstage.oam.dev/tags"] = "Shop, Demo App"
	got := catalog(t, &Server{List: fakeLister(app)}, "/catalog-info.yaml")
	want := []string{"shop", "demo-app", "vela-app"}
	if tags := got["System:shop/shop"].Metadata.Tags; !reflect.DeepEqual(tags, want) {
		t.Errorf("tags %v, want %v", tags, want)
	}
}

func TestTheCatalogCarriesHealth(t *testing.T) {
	app := shopApp()
	app.Status = ApplicationStatus{
		Phase:    "running",
		Workflow: &WorkflowStatus{Phase: "succeeded"},
		Services: []ServiceStatus{{Name: "frontend", Healthy: true}, {Name: "api", Healthy: false}, {Name: "api", Healthy: true}},
	}
	got := catalog(t, &Server{List: fakeLister(app)}, "/catalog-info.yaml")
	sys := got["System:shop/shop"].Metadata.Annotations
	if sys["kubevela.io/health"] != "unhealthy" || sys["kubevela.io/workflow-phase"] != "succeeded" {
		t.Errorf("an unhealthy component makes the Application unhealthy: %v", sys)
	}
	if h := got["Component:shop/shop-frontend"].Metadata.Annotations["kubevela.io/health"]; h != "healthy" {
		t.Errorf("frontend %q", h)
	}
	if h := got["Component:shop/shop-api"].Metadata.Annotations["kubevela.io/health"]; h != "unhealthy" {
		t.Errorf("api is unhealthy anywhere it runs: %q", h)
	}
	if _, ok := got["Component:shop/shop-org"].Metadata.Annotations["kubevela.io/health"]; ok {
		t.Errorf("a component with no status has no health")
	}
	for phase, want := range map[string]string{"": "progressing", "workflowFailed": "failed", "workflowTerminated": "failed", "workflowSuspending": "suspended", "unhealthy": "unhealthy", "runningWorkflow": "progressing"} {
		if got := appHealth(ApplicationStatus{Phase: phase}); got != want {
			t.Errorf("%q is %q, want %q", phase, got, want)
		}
	}
}
