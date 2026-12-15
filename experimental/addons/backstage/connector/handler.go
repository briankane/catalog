package main

import (
	"encoding/json"
	"fmt"
	"log"
	"net/http"
	"strings"
)

const (
	BackstageComponent = "backstage-component"
	BackstageLocation  = "backstage-location"
)

// Server serves the catalog built from the cluster's Applications.
type Server struct {
	List Lister
	// Relay, when set, serves the catalog from VelaUX instead of from List.
	Relay     *Relay
	VelaUXURL string
	// ExcludeNamespaces are left out of both endpoints, even when asked for by ns.
	ExcludeNamespaces []string
}

// Handler routes the connector's endpoints.
func (s *Server) Handler() http.Handler {
	mux := http.NewServeMux()
	mux.HandleFunc("/healthz", func(w http.ResponseWriter, _ *http.Request) {
		_, _ = w.Write([]byte("ok"))
	})
	if s.Relay != nil {
		mux.HandleFunc("/{$}", legacyJSON)
		mux.HandleFunc("/", s.relay)
		return mux
	}
	mux.HandleFunc("/catalog-info.yaml", s.CatalogInfo)
	mux.HandleFunc("/", s.SyncEntity)
	return mux
}

// SyncEntity serves the entities as a JSON array, as the entity provider module reads them.
func (s *Server) SyncEntity(w http.ResponseWriter, r *http.Request) {
	var err error

	defer func() {
		if err != nil {
			log.Println(err)
		}
		return
	}()

	log.Println("API requested", r.RemoteAddr, r.Method, r.RequestURI)

	if r.Method != "GET" {
		w.WriteHeader(http.StatusMethodNotAllowed)
		fmt.Fprintf(w, "Only GET method supported.")
		return
	}
	err = r.ParseForm()
	if err != nil {
		return
	}
	var ns = r.Form.Get("ns")
	apps, err := s.List(r.Context(), ns)
	if err != nil {
		w.WriteHeader(http.StatusInternalServerError)
		return
	}
	var res []Entity
	for _, app := range apps {
		if !s.listed(app) {
			continue
		}
		ann := app.Metadata.Annotations
		if ann == nil {
			ann = map[string]string{}
		}

		if ann[AnnOwner] == "" {
			ann[AnnOwner] = "kubevela"
		}
		if ann[AnnDomain] == "" {
			ann[AnnDomain] = "kubevela"
		}
		if ann[AnnSystem] == "" {
			ann[AnnSystem] = app.Metadata.Name
			res = append(res, ConvertBackstageSystem(ann, app))
		}

		for _, comp := range app.Spec.Components {
			res = append(res, ConvertBackstageComponent(ann, app, comp))
			l := ConvertBackstageLocation(app, comp)
			if l.Kind != "" {
				res = append(res, l)
			}
		}
	}
	j, err := json.Marshal(res)
	if err != nil {
		return
	}
	w.Header().Set("Content-Type", "application/json")
	_, err = w.Write(j)
	return
}

func fillNecessaryAnnotation(ann map[string]string, app Application) map[string]string {
	if ann[managedByLocation] == "" {
		ann[managedByLocation] = "vela-app:" + app.Metadata.Namespace + ":" + app.Metadata.Name
	}
	if ann[managedByOriginLocation] == "" {
		ann[managedByOriginLocation] = ann[managedByLocation]
	}
	return ann
}

func getTagsFromAnn(ann map[string]string) []string {
	rawtags := ann[AnnTags]
	tags := strings.Split(rawtags, ",")
	if len(tags) == 1 && tags[0] == "" {
		tags = []string{}
	}
	for i, v := range tags {
		tags[i] = strings.TrimSpace(v)
	}
	return tags
}

// ConvertBackstageSystem will handle OAM Application as Backstage System
func ConvertBackstageSystem(ann map[string]string, app Application) Entity {
	tags := getTagsFromAnn(ann)
	tags = append(tags, "vela-app", app.Metadata.Namespace)
	return Entity{
		ApiVersion: "backstage.io/v1alpha1",
		Kind:       "System",
		Metadata: &EntityMeta{
			Name:      app.Metadata.Name,
			Namespace: app.Metadata.Namespace,

			Tags:        tags,
			Description: ann[AnnDescription],
			Title:       ann[AnnTitle],

			Annotations: fillNecessaryAnnotation(ann, app),
			Labels:      app.Metadata.Labels,

			//TODO: handle links for system
		},
		Spec: map[string]interface{}{
			"owner":  ann[AnnOwner],
			"domain": ann[AnnDomain],
		},
	}
}

func fillDefaultSpec(bt *VelaBackstageTrait, appAnn map[string]string, app Application, comp ApplicationComponent) {
	if bt.System == "" {
		bt.System = appAnn[AnnSystem]
	}
	if bt.Type == "" {
		bt.Type = comp.Type
	}
	if bt.LifeCycle == "" {
		bt.LifeCycle = "default"
	}
	if bt.Owner == "" {
		bt.Owner = appAnn[AnnOwner]
	}
	if len(bt.Annotations) == 0 {
		bt.Annotations = appAnn
	}
	if len(bt.Labels) == 0 {
		bt.Labels = app.Metadata.Labels
	}
	if len(bt.Tags) == 0 {
		bt.Tags = getTagsFromAnn(appAnn)
	}
}

// ConvertBackstageComponent will handle OAM Application Component as Backstage Component
func ConvertBackstageComponent(appAnn map[string]string, app Application, comp ApplicationComponent) Entity {
	var bt VelaBackstageTrait
	for _, tr := range comp.Traits {
		if tr.Type == "backstage" || tr.Type == BackstageComponent {
			err := json.Unmarshal(propertiesOrEmpty(tr.Properties), &bt)
			if err != nil {
				log.Println("unmarshal backstage trait failed", err)
				break
			}
			break
		}
	}
	fillDefaultSpec(&bt, appAnn, app, comp)
	tags := append(bt.Tags, "vela-component", app.Metadata.Namespace)
	return Entity{
		ApiVersion: "backstage.io/v1beta1",
		Kind:       "Component",
		Metadata: &EntityMeta{
			Name:      comp.Name,
			Namespace: app.Metadata.Namespace,

			Tags:        tags,
			Description: bt.Description,
			Title:       bt.Title,

			Annotations: fillNecessaryAnnotation(bt.Annotations, app),
			Labels:      bt.Labels,
			Links:       bt.Links,
		},
		Spec: map[string]interface{}{
			"type":      bt.Type,
			"lifecycle": bt.LifeCycle,
			"owner":     bt.Owner,
			"system":    bt.System,
		},
	}
}

// ConvertBackstageLocation will handle OAM Trait as Backstage Location Entity
func ConvertBackstageLocation(app Application, comp ApplicationComponent) Entity {
	var bt VelaBackstageTrait
	var found bool
	for _, tr := range comp.Traits {
		if tr.Type == BackstageLocation {
			err := json.Unmarshal(propertiesOrEmpty(tr.Properties), &bt)
			if err != nil {
				log.Println("unmarshal backstage trait failed", err)
				break
			}
			found = true
			break
		}
	}
	if !found {
		return Entity{}
	}
	if bt.Annotations == nil {
		bt.Annotations = map[string]string{}
	}
	return Entity{
		ApiVersion: "backstage.io/v1alpha1",
		Kind:       "Location",
		Metadata: &EntityMeta{
			Name:        comp.Name,
			Namespace:   app.Metadata.Namespace,
			Annotations: fillNecessaryAnnotation(bt.Annotations, app),
		},
		Spec: map[string]interface{}{
			"type":    bt.Type,
			"targets": bt.Targets,
		},
	}
}

func propertiesOrEmpty(p json.RawMessage) []byte {
	if len(p) == 0 {
		return []byte("{}")
	}
	return p
}
