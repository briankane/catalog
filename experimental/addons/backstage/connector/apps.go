package main

import (
	"context"
	"encoding/json"

	"k8s.io/apimachinery/pkg/apis/meta/v1"
	"k8s.io/apimachinery/pkg/runtime/schema"
	"k8s.io/client-go/dynamic"
)

// Application holds the parts of a KubeVela Application the connector reads.
type Application struct {
	Metadata ApplicationMeta   `json:"metadata"`
	Spec     ApplicationSpec   `json:"spec"`
	Status   ApplicationStatus `json:"status"`
}

// ApplicationStatus is the parts of the Application's status its health is read from.
type ApplicationStatus struct {
	Phase    string          `json:"status,omitempty"`
	Workflow *WorkflowStatus `json:"workflow,omitempty"`
	Services []ServiceStatus `json:"services,omitempty"`
}

// WorkflowStatus is the Application's workflow phase.
type WorkflowStatus struct {
	Phase string `json:"status,omitempty"`
}

// ServiceStatus is one component's health, on one cluster.
type ServiceStatus struct {
	Name    string `json:"name"`
	Healthy bool   `json:"healthy"`
}

// ApplicationMeta is the Application's object metadata.
type ApplicationMeta struct {
	Name        string            `json:"name"`
	Namespace   string            `json:"namespace"`
	Labels      map[string]string `json:"labels,omitempty"`
	Annotations map[string]string `json:"annotations,omitempty"`
}

// ApplicationSpec lists the Application's components.
type ApplicationSpec struct {
	Components []ApplicationComponent `json:"components"`
}

// ApplicationComponent is one component of an Application.
type ApplicationComponent struct {
	Name      string             `json:"name"`
	Type      string             `json:"type"`
	DependsOn []string           `json:"dependsOn,omitempty"`
	Traits    []ApplicationTrait `json:"traits,omitempty"`
}

// ApplicationTrait is a trait attached to a component.
type ApplicationTrait struct {
	Type       string          `json:"type"`
	Properties json.RawMessage `json:"properties,omitempty"`
}

// Lister lists the Applications in a namespace, or in every namespace when ns is empty.
type Lister func(ctx context.Context, ns string) ([]Application, error)

var applicationsResource = schema.GroupVersionResource{Group: "core.oam.dev", Version: "v1beta1", Resource: "applications"}

// NewDynamicLister lists Applications through the Kubernetes API.
func NewDynamicLister(client dynamic.Interface) Lister {
	return func(ctx context.Context, ns string) ([]Application, error) {
		list, err := client.Resource(applicationsResource).Namespace(ns).List(ctx, v1.ListOptions{})
		if err != nil {
			return nil, err
		}
		apps := make([]Application, 0, len(list.Items))
		for _, item := range list.Items {
			data, err := json.Marshal(item.Object)
			if err != nil {
				return nil, err
			}
			var app Application
			if err := json.Unmarshal(data, &app); err != nil {
				return nil, err
			}
			apps = append(apps, app)
		}
		return apps, nil
	}
}
