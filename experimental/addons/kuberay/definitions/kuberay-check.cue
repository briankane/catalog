// The kuberay addon's check before its chart, as a workflow step of the addon's: that no other KubeRay operator runs
// where this one goes. A step definition, the one kind applied ahead of the Application.
import (
	"list"
	"strings"
	"vela/builtin"
	"vela/kube"
	"vela/multicluster"
)

"kuberay-check": {
	type: "workflow-step"
	labels: "custom.definition.oam.dev/ui-hidden": "true"
	description: "Refuses to install KubeRay where another operator already runs, for the kuberay addon: another Helm release of the chart, or one from upstream's kustomize."
}
template: {
	// Every cluster the policies place KubeRay on; none is the hub.
	_at: multicluster.#GetPlacementsFromTopologyPolicies & {$params: policies: parameter.policies}
	_placed: [if _at.$returns != _|_ for p in _at.$returns.placements {p.cluster}]
	_clusters: [if len(parameter.policies) == 0 {"local"}, for i, c in _placed if !list.Contains(list.Slice(_placed, 0, i), c) {c}]

	// The chart and upstream's kustomize both label the operator's pods with this component; only kustomize labels its
	// Deployment too.
	operators: {for c in _clusters {
		(c): kube.#List & {$params: {
			// The hub reads as no cluster.
			cluster: [if c == "local" {""}, c][0]
			resource: {apiVersion: "v1", kind: "Pod"}
			filter: matchingLabels: "app.kubernetes.io/component": "kuberay-operator"
		}}
	}}

	_found: [for c in _clusters if operators[c].$returns != _|_ {
		let R = operators[c].$returns
		let Items = *R.values.items | []
		let Foreign = [for p in Items
			let L = *p.metadata.labels | {}
			let Instance = *L["app.kubernetes.io/instance"] | ""
			let Owner = *p.metadata.ownerReferences[0].name | p.metadata.name
			let Hash = *L["pod-template-hash"] | ""
			if !(p.metadata.namespace == parameter.namespace && Instance == parameter.release) {
				namespace: p.metadata.namespace
				// A Deployment's ReplicaSet is the Deployment's name and the pod template's hash.
				name:    [if Hash != "" {strings.TrimSuffix(Owner, "-"+Hash)}, Owner][0]
				release: Instance
			}]
		let F = Foreign[0]
		cluster: c
		problem: [
			if R.err != _|_ {"can't list pods on \(c): \(R.err)"},
			if len(Foreign) > 0 if F.release != "" {
				"KubeRay already runs on \(c): Deployment \(F.namespace)/\(F.name), from Helm release \(F.namespace)/\(F.release). Two operators would reconcile every RayCluster twice. Remove it first (RayClusters, RayJobs, RayServices and the CRDs stay), set namespace=\(F.namespace)\([if F.release != parameter.release {" releaseName=\(F.release)"}, ""][0]) to take that release over in place, or set chartInstall=false to keep it and install the definitions alone"
			},
			if len(Foreign) > 0 {
				"KubeRay already runs on \(c): Deployment \(F.namespace)/\(F.name), applied outside Helm. Two operators would reconcile every RayCluster twice. Remove it first (RayClusters, RayJobs, RayServices and the CRDs stay), or set chartInstall=false to keep it and install the definitions alone"
			},
			"",
		][0]
	}]
	let Problems = [for f in _found if f.problem != "" {f.problem}]

	// The placements arrive after a first pass that has none, which mustn't read as no clusters at all.
	if _at.$returns != _|_ if len(_found) == len(_clusters) {
		if len(Problems) > 0 {
			fail: builtin.#Fail & {$params: message: Problems[0]}
		}
		if len(Problems) == 0 {
			message: builtin.#Message & {$params: message: "No other KubeRay operator on \(strings.Join(_clusters, ", "))"}
		}
	}

	parameter: {
		// +usage=The topology policies placing KubeRay; none is the hub alone
		policies: [...string]
		// +usage=The addon's namespace
		namespace: string
		// +usage=The addon's Helm release
		release: string
	}
}
