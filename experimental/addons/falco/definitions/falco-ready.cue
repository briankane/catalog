// Waits until the Falco the addon writes is available on each cluster that runs it, as a workflow step of the
// addon's, so the addon is healthy only once Falco is watching. A step definition, the one kind applied ahead of the
// Application.
import (
	"list"
	"vela/builtin"
	"vela/kube"
	"vela/multicluster"
)

"falco-ready": {
	type: "workflow-step"
	labels: "custom.definition.oam.dev/ui-hidden": "true"
	description: "Waits until the falco addon's Falco is available on each cluster it runs on."
}
template: {
	_at: {
		if len(parameter.policies) > 0 {
			placements: multicluster.#GetPlacementsFromTopologyPolicies & {$params: policies: parameter.policies}
		}
	}
	_placed: [if _at.placements != _|_ if _at.placements.$returns != _|_ for p in _at.placements.$returns.placements {p.cluster}]
	_clusters: [if len(parameter.policies) == 0 {"local"}, for i, c in _placed if !list.Contains(list.Slice(_placed, 0, i), c) {c}]

	reads: {
		for cl in _clusters {
			(cl): kube.#Read & {$params: {
				// The hub reads as no cluster.
				cluster: [if cl == "local" {""}, cl][0]
				value: {apiVersion: "instance.falcosecurity.dev/v1alpha1", kind: "Falco", metadata: {name: "falco", namespace: parameter.namespace}}
			}}
		}
	}
	_waiting: [for cl in _clusters
		let At = [if len(_clusters) > 1 || cl != "local" {" on cluster \(cl)"}, ""][0]
		let Name = "Falco \(parameter.namespace)/falco\(At)"
		let Live = [if reads[cl].$returns != _|_ if reads[cl].$returns.err == _|_ {reads[cl].$returns.value}, {}][0]
		let Available = [for c in *Live.status.conditions | [] if c.type == "Available" {c}, {status: "Unknown"}][0]
		// The operator records the generation on each condition, not on the status.
		let Current = (*Available.observedGeneration | -1) == (*Live.metadata.generation | 0) || Live.metadata.generation == _|_
		if Live.status == _|_ || !Current || Available.status != "True" {[
			if Live.status == _|_ || Available.reason == _|_ {"Waiting for the Falco Operator to report on \(Name)"},
			if !Current {"Waiting for the Falco Operator to take up the latest change to \(Name)"},
			if Available.message != _|_ {"\(Name) isn't available yet: \(Available.message)"},
			"\(Name) isn't available yet",
		][0]}]
	_versions: [for cl in _clusters if reads[cl].$returns != _|_ if reads[cl].$returns.err == _|_ if reads[cl].$returns.value.status.version != _|_ {reads[cl].$returns.value.status.version}]

	wait: builtin.#ConditionalWait & {$params: {
		continue: len(_waiting) == 0
		if len(_waiting) > 0 {message: _waiting[0]}
	}}
	done: {
		if len(_waiting) == 0 {
			do: builtin.#Message & {$params: message: [if len(_versions) > 0 {"Falco \(_versions[0]) is up"}, "Falco is up"][0]}
		}
	}

	parameter: {
		// +usage=Namespace the Falco runs in
		namespace: *"falco" | string
		// +usage=The topology policies that place Falco; none reads the hub
		policies: [...string]
	}
}
