package main

import (
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"log"
	"net/http"
	"regexp"
	"strings"

	"sigs.k8s.io/yaml"
)

const (
	// AnnCatalog set to "false" leaves an Application out of the catalog.
	AnnCatalog = "backstage.oam.dev/catalog"
	// AnnVelaUXName is the name VelaUX knows an Application by, when it was made there.
	AnnVelaUXName = "app.oam.dev/appName"
	// AnnHealth is the Application's health on its System, a component's on its Component, in VelaUX's words.
	AnnHealth = "kubevela.io/health"
	// AnnWorkflowPhase is the Application's workflow phase, on its System.
	AnnWorkflowPhase = "kubevela.io/workflow-phase"

	defaultOwner  = "group:default/kubevela"
	defaultDomain = "domain:default/kubevela"
	maxNameLength = 63
)

// integrationPrefixes are the Application annotations copied onto its entities: Backstage's own and the
// well-known integration annotations. The rest (kubectl's last-applied-configuration, KubeVela's own) stay out.
var integrationPrefixes = []string{
	"backstage.io/",
	"github.com/",
	"gitlab.com/",
	"dev.azure.com/",
	"jenkins.io/",
	"circleci.com/",
	"buildkite.com/",
	"sonarqube.org/",
	"snyk.io/",
	"pagerduty.com/",
	"opsgenie.com/",
	"sentry.io/",
	"rollbar.com/",
	"lighthouse.com/",
	"datadoghq.com/",
	"grafana/",
	"argocd/",
	"jira/",
	"vault.io/",
}

// ownLabelDomains are label prefixes Kubernetes and KubeVela write, left off the entities.
var ownLabelDomains = []string{"oam.dev", "kubernetes.io", "k8s.io"}

var tagInvalid = regexp.MustCompile(`[^a-z0-9:+#]+`)

// CatalogInfo serves the entities as multi-document YAML, for Backstage to read as a url Location.
func (s *Server) CatalogInfo(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodGet {
		w.WriteHeader(http.StatusMethodNotAllowed)
		return
	}
	apps, err := s.List(r.Context(), r.URL.Query().Get("ns"))
	if err != nil {
		log.Println(err)
		w.WriteHeader(http.StatusInternalServerError)
		return
	}
	var out []byte
	for _, app := range apps {
		if !s.listed(app) {
			continue
		}
		for _, e := range s.catalogEntities(app) {
			doc, err := yaml.Marshal(e)
			if err != nil {
				log.Println(err)
				w.WriteHeader(http.StatusInternalServerError)
				return
			}
			out = append(out, "---\n"...)
			out = append(out, doc...)
		}
	}
	w.Header().Set("Content-Type", "application/yaml")
	_, _ = w.Write(out)
}

// listed is false for an Application annotated out of the catalog or in an excluded namespace.
func (s *Server) listed(app Application) bool {
	for _, ns := range s.ExcludeNamespaces {
		if app.Metadata.Namespace == ns {
			return false
		}
	}
	return app.Metadata.Annotations[AnnCatalog] != "false"
}

func (s *Server) catalogEntities(app Application) []Entity {
	meta := app.Metadata
	ann := meta.Annotations
	owner := firstOf(ann[AnnOwner], defaultOwner)
	system := ann[AnnSystem]
	appAnnotations := integrationAnnotations(ann)
	appLabels := ownLabelsDropped(meta.Labels)
	appTags := sanitizeTags(getTagsFromAnn(ann))
	link := s.velauxLink(app)
	health := componentHealth(app.Status.Services)

	var out []Entity
	if system == "" {
		system = meta.Name
		sysAnnotations := map[string]string{AnnHealth: appHealth(app.Status)}
		for k, v := range appAnnotations {
			sysAnnotations[k] = v
		}
		if app.Status.Workflow != nil && app.Status.Workflow.Phase != "" {
			sysAnnotations[AnnWorkflowPhase] = app.Status.Workflow.Phase
		}
		out = append(out, Entity{
			ApiVersion: "backstage.io/v1alpha1",
			Kind:       "System",
			Metadata: &EntityMeta{
				Name:        meta.Name,
				Namespace:   meta.Namespace,
				Title:       ann[AnnTitle],
				Description: ann[AnnDescription],
				Tags:        sanitizeTags(append(appTags, "vela-app", meta.Namespace)),
				Annotations: sysAnnotations,
				Labels:      appLabels,
				Links:       link,
			},
			Spec: map[string]interface{}{
				"owner":  owner,
				"domain": firstOf(ann[AnnDomain], defaultDomain),
			},
		})
	}

	for _, comp := range app.Spec.Components {
		bt, _ := traitProperties(comp, "backstage", BackstageComponent)
		annotations := map[string]string{
			"backstage.io/kubernetes-label-selector": "app.oam.dev/name=" + meta.Name + ",app.oam.dev/component=" + comp.Name,
			"backstage.io/kubernetes-namespace":      meta.Namespace,
		}
		for k, v := range appAnnotations {
			annotations[k] = v
		}
		for k, v := range bt.Annotations {
			annotations[k] = v
		}
		if h := health[comp.Name]; h != "" {
			annotations[AnnHealth] = h
		}
		labels := appLabels
		if len(bt.Labels) > 0 {
			labels = bt.Labels
		}
		tags := appTags
		if len(bt.Tags) > 0 {
			tags = bt.Tags
		}
		spec := map[string]interface{}{
			"type":      firstOf(bt.Type, comp.Type),
			"lifecycle": firstOf(bt.LifeCycle, "default"),
			"owner":     firstOf(bt.Owner, owner),
			"system":    firstOf(bt.System, system),
		}
		if len(comp.DependsOn) > 0 {
			var deps []string
			for _, d := range comp.DependsOn {
				deps = append(deps, "component:"+meta.Namespace+"/"+entityName(meta.Name, d))
			}
			spec["dependsOn"] = deps
		}
		out = append(out, Entity{
			ApiVersion: "backstage.io/v1alpha1",
			Kind:       "Component",
			Metadata: &EntityMeta{
				Name:        entityName(meta.Name, comp.Name),
				Namespace:   meta.Namespace,
				Title:       firstOf(bt.Title, comp.Name),
				Description: bt.Description,
				Tags:        sanitizeTags(append(append([]string{}, tags...), "vela-component", meta.Namespace)),
				Annotations: annotations,
				Labels:      labels,
				Links:       append(append([]EntityLink{}, bt.Links...), link...),
			},
			Spec: spec,
		})

		if loc, ok := traitProperties(comp, BackstageLocation); ok {
			out = append(out, Entity{
				ApiVersion: "backstage.io/v1alpha1",
				Kind:       "Location",
				Metadata: &EntityMeta{
					Name:      entityName(meta.Name, comp.Name),
					Namespace: meta.Namespace,
				},
				Spec: map[string]interface{}{
					"type":    firstOf(loc.Type, "url"),
					"targets": loc.Targets,
				},
			})
		}
	}
	return out
}

// appHealth is the Application's health as VelaUX words it: an unhealthy
// component makes a running Application unhealthy.
func appHealth(status ApplicationStatus) string {
	switch status.Phase {
	case "workflowFailed", "workflowTerminated":
		return "failed"
	case "workflowSuspending":
		return "suspended"
	case "unhealthy":
		return "unhealthy"
	case "running":
		for _, svc := range status.Services {
			if !svc.Healthy {
				return "unhealthy"
			}
		}
		return "healthy"
	}
	return "progressing"
}

// componentHealth is each component's health: unhealthy on any cluster it runs on is unhealthy.
func componentHealth(services []ServiceStatus) map[string]string {
	out := map[string]string{}
	for _, svc := range services {
		switch {
		case !svc.Healthy:
			out[svc.Name] = "unhealthy"
		case out[svc.Name] == "":
			out[svc.Name] = "healthy"
		}
	}
	return out
}

// traitProperties reads the first trait of one of the given types on the component.
func traitProperties(comp ApplicationComponent, types ...string) (VelaBackstageTrait, bool) {
	var bt VelaBackstageTrait
	for _, tr := range comp.Traits {
		for _, t := range types {
			if tr.Type != t {
				continue
			}
			if err := json.Unmarshal(propertiesOrEmpty(tr.Properties), &bt); err != nil {
				log.Println("unmarshal", t, "trait failed", err)
				return VelaBackstageTrait{}, false
			}
			return bt, true
		}
	}
	return bt, false
}

func (s *Server) velauxLink(app Application) []EntityLink {
	if s.VelaUXURL == "" {
		return nil
	}
	name := firstOf(app.Metadata.Annotations[AnnVelaUXName], app.Metadata.Name)
	return []EntityLink{{
		Url:   strings.TrimSuffix(s.VelaUXURL, "/") + "/applications/" + name,
		Title: "Open in VelaUX",
		Icon:  "dashboard",
	}}
}

// entityName names a component's entity after its Application, as two Applications in a namespace may
// each have a component of the same name. A name past Backstage's 63 characters is cut and given a hash.
func entityName(app, component string) string {
	name := app + "-" + component
	if len(name) <= maxNameLength {
		return name
	}
	sum := sha256.Sum256([]byte(name))
	return strings.TrimRight(name[:maxNameLength-9], "-_.") + "-" + hex.EncodeToString(sum[:])[:8]
}

func integrationAnnotations(ann map[string]string) map[string]string {
	out := map[string]string{}
	for k, v := range ann {
		for _, p := range integrationPrefixes {
			if strings.HasPrefix(k, p) {
				out[k] = v
				break
			}
		}
	}
	return out
}

func ownLabelsDropped(labels map[string]string) map[string]string {
	if len(labels) == 0 {
		return nil
	}
	out := map[string]string{}
	for k, v := range labels {
		if !ownLabel(k) {
			out[k] = v
		}
	}
	return out
}

func ownLabel(key string) bool {
	i := strings.Index(key, "/")
	if i < 0 {
		return false
	}
	domain := key[:i]
	for _, d := range ownLabelDomains {
		if domain == d || strings.HasSuffix(domain, "."+d) {
			return true
		}
	}
	return false
}

// sanitizeTags lowercases tags into Backstage's form (words of [a-z0-9:+#] joined by "-"), dropping empty and
// repeated ones.
func sanitizeTags(tags []string) []string {
	seen := map[string]bool{}
	out := []string{}
	for _, t := range tags {
		t = strings.Trim(tagInvalid.ReplaceAllString(strings.ToLower(strings.TrimSpace(t)), "-"), "-")
		if len(t) > maxNameLength {
			t = strings.TrimRight(t[:maxNameLength], "-")
		}
		if t == "" || seen[t] {
			continue
		}
		seen[t] = true
		out = append(out, t)
	}
	return out
}

func firstOf(values ...string) string {
	for _, v := range values {
		if v != "" {
			return v
		}
	}
	return ""
}
