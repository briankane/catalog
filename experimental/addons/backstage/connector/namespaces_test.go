package main

import (
	"encoding/json"
	"reflect"
	"testing"
)

func systemApp() Application {
	app := shopApp()
	app.Metadata.Name = "addon-backstage"
	app.Metadata.Namespace = "vela-system"
	return app
}

func TestExcludedNamespacesLeftOutOfTheYAML(t *testing.T) {
	s := &Server{List: fakeLister(shopApp(), systemApp()), ExcludeNamespaces: []string{"vela-system"}}
	for k, e := range catalog(t, s, "/catalog-info.yaml") {
		if e.Metadata.Namespace == "vela-system" {
			t.Errorf("%s listed", k)
		}
	}
	if got := catalog(t, s, "/catalog-info.yaml?ns=vela-system"); len(got) != 0 {
		t.Errorf("asking for an excluded namespace lists it: %d entities", len(got))
	}
}

func TestExcludedNamespacesLeftOutOfTheJSON(t *testing.T) {
	s := &Server{List: fakeLister(shopApp(), systemApp()), ExcludeNamespaces: []string{"vela-system"}}
	_, _, body := get(t, s, "/")
	var got []Entity
	if err := json.Unmarshal([]byte(body), &got); err != nil {
		t.Fatal(err)
	}
	if len(got) == 0 {
		t.Fatal("shop left out too")
	}
	for _, e := range got {
		if e.Metadata.Namespace == "vela-system" {
			t.Errorf("%s/%s listed", e.Kind, e.Metadata.Name)
		}
	}
}

func TestNoExclusionListsEveryNamespace(t *testing.T) {
	got := catalog(t, &Server{List: fakeLister(shopApp(), systemApp())}, "/catalog-info.yaml")
	if _, ok := got["System:vela-system/addon-backstage"]; !ok {
		t.Error("vela-system left out with nothing excluded")
	}
}

func TestOptions(t *testing.T) {
	cases := map[string]struct {
		args []string
		want []string
	}{
		"vela-system by default": {nil, []string{"vela-system"}},
		"empty lists everything": {[]string{"--exclude-namespaces="}, nil},
		"a list, spaces trimmed": {[]string{"--exclude-namespaces=vela-system, flux-system,,"}, []string{"vela-system", "flux-system"}},
	}
	for name, c := range cases {
		t.Run(name, func(t *testing.T) {
			o, err := parseOptions(c.args)
			if err != nil {
				t.Fatal(err)
			}
			if !reflect.DeepEqual(o.ExcludeNamespaces, c.want) {
				t.Errorf("got %q, want %q", o.ExcludeNamespaces, c.want)
			}
		})
	}
	o, err := parseOptions([]string{"--addr=:9090", "--velaux-url=https://velaux.example.com"})
	if err != nil || o.Addr != ":9090" || o.VelaUXURL != "https://velaux.example.com" {
		t.Errorf("got %+v, %v", o, err)
	}
	if _, err := parseOptions([]string{"--nope"}); err == nil {
		t.Error("an unknown flag is accepted")
	}
}
