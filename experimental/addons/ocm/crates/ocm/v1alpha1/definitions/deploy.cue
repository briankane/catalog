import (
	"list"
	"strings"
	"vela/builtin"
	"vela/kube"
	"vela/multicluster"
)

deploy: {
	type:        "workflow-step"
	alias:       "Deploy to Placed Clusters"
	description: "Deploys components to the clusters an Open Cluster Management Placement chose, once it has chosen, with the Application's override policies. The choice is read when the step runs: a cluster OCM adds or drops later is deployed to, or cleaned up, on the workflow's next run."
}

template: {
	let Refusal = [
		if len(parameter.components) == 0 {"components names none: name the components to deploy to the chosen clusters"},
		if list.Contains(parameter.components, parameter.placement) {"components can't include the placement \(parameter.placement): it stays on the hub, where OCM reads it"},
		"",
	][0]
	if Refusal != "" {
		refuse: builtin.#Fail & {$params: message: Refusal}
	}

	read: kube.#Read & {$params: value: {
		apiVersion: "cluster.open-cluster-management.io/v1beta1"
		kind:       "Placement"
		metadata: {name: parameter.placement, namespace: context.namespace}
	}}
	decisions: kube.#List & {$params: {
		resource: {apiVersion: "cluster.open-cluster-management.io/v1beta1", kind: "PlacementDecision"}
		filter: {
			namespace: context.namespace
			matchingLabels: "cluster.open-cluster-management.io/placement": parameter.placement
		}
	}}

	let R = read.$returns
	let ReadErr = [if R != _|_ if R.err != _|_ {R.err}, ""][0]
	let Conds = [if R != _|_ if R.value != _|_ if R.value.status != _|_ if R.value.status.conditions != _|_ {R.value.status.conditions}, []][0]
	let Satisfied = [for c in Conds if c.type == "PlacementSatisfied" {c}, {type: "", status: "", reason: ""}][0]
	let Misconfigured = [for c in Conds if c.type == "PlacementMisconfigured" && c.status == "True" {c}]

	let Listed = decisions.$returns != _|_
	let Items = [if Listed if decisions.$returns.values != _|_ if decisions.$returns.values.items != _|_ {decisions.$returns.values.items}, []][0]
	let Names = {for d in Items if d.status != _|_ if d.status.decisions != _|_ for x in d.status.decisions {(x.clusterName): true}}

	// The chosen clusters, sorted, each once: OCM splits a large decision over several PlacementDecisions.
	clusters: list.SortStrings([for n, _ in Names {n}])

	let Ready = Refusal == "" && Listed && R != _|_ && ReadErr == "" && len(Misconfigured) == 0 && Satisfied.status == "True" && len(clusters) > 0

	// Each chosen cluster must be one KubeVela can reach: the ocm addon registers those its bridge Placement selects.
	gateways: {
		if Ready for c in clusters {
			(c): kube.#Read & {$params: value: {apiVersion: "cluster.core.oam.dev/v1alpha1", kind: "ClusterGateway", metadata: name: c}}
		}
	}
	let Missing = [for c in clusters if gateways[c] != _|_ if gateways[c].$returns != _|_ if gateways[c].$returns.err != _|_ if gateways[c].$returns.err =~ "not found" {c}]
	let Checked = len([for c in clusters if gateways[c] != _|_ if gateways[c].$returns != _|_ {c}]) == len(clusters)

	let Count = "\(len(clusters)) cluster\([if len(clusters) == 1 {""}, "s"][0]) chosen so far"
	let Empty = Refusal == "" && Listed && R != _|_ && ReadErr == "" && len(Misconfigured) == 0 && Satisfied.type != "" && Satisfied.status != "True" && len(clusters) == 0

	if len(Misconfigured) > 0 {
		misconfigured: builtin.#Fail & {$params: message: "Placement \(parameter.placement) is misconfigured: \(Misconfigured[0].message)"}
	}
	if Empty && !parameter.allowEmpty {
		empty: builtin.#Fail & {$params: message: "Placement \(parameter.placement) chose no clusters (\(Satisfied.reason)): set allowEmpty to deploy nowhere"}
	}
	if Ready && Checked && len(Missing) > 0 {
		unreachable: builtin.#Fail & {$params: message: "Placement \(parameter.placement) chose \(strings.Join(Missing, ", ")), which isn't registered with KubeVela: is it in the ocm addon's bridge Placement?"}
	}

	let Waiting = [
		if Refusal != "" {""},
		if ReadErr != "" {"Waiting for Placement \(parameter.placement): \(ReadErr)"},
		if Empty && parameter.allowEmpty {""},
		if Satisfied.type == "" {"Waiting for Placement \(parameter.placement) to choose clusters"},
		if Satisfied.status != "True" {"Waiting for Placement \(parameter.placement): \(Satisfied.reason) (\(Count))"},
		"",
	][0]
	wait: builtin.#ConditionalWait & {
		$params: {
			continue: Waiting == ""
			if Waiting != "" {message: Waiting}
		}
	}

	if Ready && Checked && len(Missing) == 0 {
		apply: multicluster.#Deploy & {$params: {
			policies: [if parameter.policies != _|_ for p in parameter.policies {p}]
			parallelism:              parameter.parallelism
			ignoreTerraformComponent: true
			inlinePolicies: [{
				name: "ocm-\(parameter.placement)-components"
				type: "override"
				properties: selector: parameter.components
			}, {
				name: "ocm-\(parameter.placement)-clusters"
				type: "topology"
				properties: {
					"clusters": clusters
					if parameter.namespace != _|_ {namespace: parameter.namespace}
				}
			}]
		}}
		done: builtin.#Message & {$params: message: "Deployed \(strings.Join(parameter.components, ", ")) to \(strings.Join(clusters, ", ")), chosen by Placement \(parameter.placement)"}
	}
	if Empty && parameter.allowEmpty {
		nowhere: builtin.#Message & {$params: message: "Placement \(parameter.placement) chose no clusters: nothing deployed"}
	}

	parameter: {
		// +usage=The Placement to deploy by: an ocm/v1alpha1/placement component's name in this Application
		// +ui:label=Placement
		placement: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
		// +usage=The components to deploy to the chosen clusters. Never the placement itself, which stays on the hub
		// +ui:label=Components
		components: [...string]
		// +usage=The Application's override policies to apply on the way, by name
		// +ui:label=Override Policies
		policies?: [...string]
		// +usage=The namespace to deploy into on each cluster. Default: each component's own
		// +ui:advanced
		// +ui:label=Namespace
		namespace?: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
		// +usage=Succeed, deploying nowhere, when the Placement chooses no clusters. Default: fail
		// +ui:advanced
		// +ui:label=Allow No Clusters
		allowEmpty: *false | bool
		// +usage=How many components to deploy at once. Default: 5
		// +ui:advanced
		// +ui:label=Parallelism
		parallelism: *5 | int & >=1
	}
}
