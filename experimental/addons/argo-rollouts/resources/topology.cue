package main

import "encoding/json"

// What Argo Rollouts makes for a Rollout, which VelaUX's resource tree shows under it: the controller makes them, not
// KubeVela, so the tree finds them only through these rules. A kind whose CRD is missing is skipped.
_topology: {
	name: "argo-rollouts-topology"
	type: "k8s-objects"
	properties: objects: [{
		apiVersion: "v1"
		kind:       "ConfigMap"
		metadata: {
			name:      "argo-rollouts-topology"
			namespace: "vela-system"
			labels: {
				"rules.oam.dev/resources":       "true"
				"rules.oam.dev/resource-format": "json"
			}
		}
		data: rules: json.Marshal([{
			parentResourceType: {group: "argoproj.io", kind: "Rollout"}
			childrenResourceType: [
				{apiVersion: "apps/v1", kind: "ReplicaSet"},
				{apiVersion: "argoproj.io/v1alpha1", kind: "AnalysisRun"},
				{apiVersion: "argoproj.io/v1alpha1", kind: "Experiment"},
			]
		}, {
			parentResourceType: {group: "argoproj.io", kind: "Experiment"}
			childrenResourceType: [
				{apiVersion: "apps/v1", kind: "ReplicaSet"},
				{apiVersion: "argoproj.io/v1alpha1", kind: "AnalysisRun"},
			]
		}, {
			parentResourceType: {group: "argoproj.io", kind: "AnalysisRun"}
			childrenResourceType: [{apiVersion: "batch/v1", kind: "Job"}]
		}])
	}]
}
