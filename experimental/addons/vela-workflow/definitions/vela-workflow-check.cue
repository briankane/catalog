// The vela-workflow addon's check before its chart, as a workflow step of the addon's: that no other vela-workflow
// controller runs where this one goes. A step definition, the one kind applied ahead of the Application.
import (
	"list"
	"strings"
	"vela/builtin"
	"vela/kube"
	"vela/multicluster"
)

"vela-workflow-check": {
	type: "workflow-step"
	labels: "custom.definition.oam.dev/ui-hidden": "true"
	description: "Refuses to install the vela-workflow controller where another one already runs, for the vela-workflow addon."
}
template: {
	// Every cluster the policies place the controller on.
	_at: multicluster.#GetPlacementsFromTopologyPolicies & {$params: policies: parameter.policies}
	_placed: [if _at.$returns != _|_ for p in _at.$returns.placements {p.cluster}]
	_clusters: [for i, c in _placed if !list.Contains(list.Slice(_placed, 0, i), c) {c}]

	// The chart labels its Deployment with its name and the release; 0.7's carried the same labels, as release
	// vela-workflow in vela-system.
	listed: {for c in _clusters {
		(c): kube.#List & {$params: {
			// The hub reads as no cluster.
			cluster: [if c == "local" {""}, c][0]
			resource: {apiVersion: "apps/v1", kind: "Deployment"}
			filter: matchingLabels: "app.kubernetes.io/name": "vela-workflow"
		}}
	}}

	_found: [for c in _clusters if listed[c].$returns != _|_ {
		let R = listed[c].$returns
		let Items = *R.values.items | []
		let Foreign = [for d in Items
			let L = *d.metadata.labels | {}
			let Instance = *L["app.kubernetes.io/instance"] | ""
			if !(d.metadata.namespace == "vela-system" && Instance == parameter.release) {
				let Where = "Deployment \(d.metadata.namespace)/\(d.metadata.name), from Helm release \(d.metadata.namespace)/\(Instance)"
				[if d.metadata.namespace == "vela-system" {
					"\(Where). A second controller would run every WorkflowRun twice. Set releaseName=\(Instance) to take that release over, or remove it first (runs and the CRDs stay)"
				}, "\(Where). A second controller would run every WorkflowRun twice. Remove it first (runs and the CRDs stay): this addon runs the controller in vela-system, where it reads its step definitions"][0]
			}]
		cluster: c
		problem: [
			if R.err != _|_ {"can't list Deployments on \(c): \(R.err)"},
			if len(Foreign) > 0 {"vela-workflow already runs on \(c): \(Foreign[0])"},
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
			message: builtin.#Message & {$params: message: "No other vela-workflow controller on \(strings.Join(_clusters, ", "))"}
		}
	}

	parameter: {
		// +usage=The topology policies placing the controller
		policies: [...string]
		// +usage=The addon's Helm release
		release: string
	}
}
