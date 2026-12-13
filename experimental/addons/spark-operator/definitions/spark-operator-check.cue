// The spark-operator addon's check before its chart, as a workflow step of the addon's: that no other Spark operator
// runs where this one goes. A step definition, the one kind applied ahead of the Application.
import (
	"list"
	"strings"
	"vela/builtin"
	"vela/kube"
	"vela/multicluster"
)

"spark-operator-check": {
	type: "workflow-step"
	labels: "custom.definition.oam.dev/ui-hidden": "true"
	description: "Refuses to install the Spark operator where another already runs, for the spark-operator addon: the old spark-kubernetes-operator addon's, or another Helm release of either chart."
}
template: {
	// Every cluster the policies place the operator on; none is the hub.
	_at: multicluster.#GetPlacementsFromTopologyPolicies & {$params: policies: parameter.policies}
	_placed: [if _at.$returns != _|_ if _at.$returns.placements != _|_ for p in _at.$returns.placements {p.cluster}]
	_clusters: [if len(parameter.policies) == 0 {"local"}, for i, c in _placed if !list.Contains(list.Slice(_placed, 0, i), c) {c}]

	// Both the Kubeflow chart and the GoogleCloudPlatform chart before it label their Deployments with the chart's name.
	listed: {for c in _clusters {
		(c): kube.#List & {$params: {
			// The hub reads as no cluster.
			cluster: [if c == "local" {""}, c][0]
			resource: {apiVersion: "apps/v1", kind: "Deployment"}
			filter: matchingLabels: "app.kubernetes.io/name": "spark-operator"
		}}
	}}

	_found: [for c in _clusters if listed[c].$returns != _|_ {
		let R = listed[c].$returns
		let Items = *R.values.items | []
		let Foreign = [for d in Items
			let L = *d.metadata.labels | {}
			let Instance = *L["app.kubernetes.io/instance"] | ""
			if !(d.metadata.namespace == parameter.namespace && Instance == parameter.release) {
				let Images = [for x in *d.spec.template.spec.containers | [] {*x.image | ""}]

				// The old addon installed through the fluxcd addon's helm component, named spark-operator-helm, from
				// the GoogleCloudPlatform image.
				old: (*L["helm.toolkit.fluxcd.io/name"] | "") == "spark-operator-helm" || len([for i in Images if strings.Contains(i, "googlecloudplatform/spark-operator") {i}]) > 0
				text: [
					if old {"Deployment \(d.metadata.namespace)/\(d.metadata.name)"},
					"Deployment \(d.metadata.namespace)/\(d.metadata.name), from Helm release \(d.metadata.namespace)/\(Instance)",
				][0]
			}]
		cluster: c
		problem: [
			if R.err != _|_ {"can't list Deployments on \(c): \(R.err)"},
			if len(Foreign) > 0 if Foreign[0].old {
				"The spark-kubernetes-operator addon's Spark operator runs on \(c): \(Foreign[0].text). Two operators would submit every SparkApplication twice. Disable spark-kubernetes-operator first (vela addon disable spark-kubernetes-operator; the CRDs and SparkApplications outside its spark-cluster namespace stay), then enable this addon"
			},
			if len(Foreign) > 0 {
				"A Spark operator already runs on \(c): \(Foreign[0].text). Two operators would submit every SparkApplication twice. Remove it first (SparkApplications and the CRDs stay), or set chartInstall=false to keep it and install the definitions alone"
			},
			"",
		][0]
	}]
	let Problems = [for f in _found if f.problem != "" {f.problem}]

	// The placements arrive after a first pass that has none, which mustn't read as no clusters at all.
	if _at.$returns != _|_ if _at.$returns.placements != _|_ if len(_found) == len(_clusters) {
		if len(Problems) > 0 {
			fail: builtin.#Fail & {$params: message: Problems[0]}
		}
		if len(Problems) == 0 {
			message: builtin.#Message & {$params: message: "No other Spark operator on \(strings.Join(_clusters, ", "))"}
		}
	}

	parameter: {
		// +usage=The topology policies placing the operator; none is the hub alone
		policies: [...string]
		// +usage=The addon's namespace
		namespace: string
		// +usage=The addon's Helm release
		release: string
	}
}
