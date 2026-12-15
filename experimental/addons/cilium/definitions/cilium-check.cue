import (
	"regexp"
	"strconv"
	"strings"
	"vela/builtin"
	"vela/kube"
)

"cilium-check": {
	type: "workflow-step"
	labels: "custom.definition.oam.dev/ui-hidden": "true"
	description: "Waits until each cluster the cilium addon checks runs Cilium 1.18 or later: its policy CRDs and its agent DaemonSet. The addon's definitions are held back until it passes."
}
template: {
	let CRDs = ["ciliumnetworkpolicies.cilium.io", "ciliumclusterwidenetworkpolicies.cilium.io"]
	let Min = strings.Split(parameter.minVersion, ".")
	let MinMajor = strconv.Atoi(Min[0])
	let MinMinor = strconv.Atoi(Min[1])
	// A tag such as v1.20.5, perhaps pinned by digest after it, from any registry.
	let Tag = ":v?([0-9]+)\\.([0-9]+)\\.([0-9]+)(@sha256:[0-9a-f]+)?$"

	// The hub reads as no cluster.
	#On: {
		c: string
		out: [if c == "local" {""}, c][0]
	}

	read: {for c in parameter.clusters {
		(c): {
			for n in CRDs {
				(n): kube.#Read & {$params: {
					cluster: (#On & {"c": c}).out
					value: {apiVersion: "apiextensions.k8s.io/v1", kind: "CustomResourceDefinition", metadata: name: n}
				}}
			}
			agent: kube.#Read & {$params: {
				cluster: (#On & {"c": c}).out
				value: {apiVersion: "apps/v1", kind: "DaemonSet", metadata: {name: "cilium", namespace: parameter.namespace}}
			}}
		}
	}}

	// Each cluster's first problem, or the empty string, and the Cilium version it runs; done once every read answered.
	_found: [for c in parameter.clusters {
		let R = read[c]
		done: len([for k, r in R if r.$returns == _|_ {k}]) == 0
		if done {
			let Err = {
				r: {...}
				out: *r.$returns.err | ""
			}
			let Missing = {
				r: {...}
				out: (Err & {"r": r}).out =~ "not found"
			}
			let Unread = [for k, r in R if (Err & {"r": r}).out != "" if !(Missing & {"r": r}).out {
				"Can't read cluster \(c)'s \([if k == "agent" {"cilium DaemonSet"}, k][0]): \((Err & {"r": r}).out)"
			}]
			let Agent = R.agent.$returns.value
			let Images = [if (Err & {r: R.agent}).out == "" for x in *Agent.spec.template.spec.containers | [] if x.name == "cilium-agent" {x.image}]
			let V = [for i in Images if i =~ Tag {regexp.FindSubmatch(Tag, i)}]
			version: [for m in V {"\(m[1]).\(m[2]).\(m[3])"}, ""][0]
			let Old = [for m in V if strconv.Atoi(m[1]) < MinMajor || (strconv.Atoi(m[1]) == MinMajor && strconv.Atoi(m[2]) < MinMinor) {m}]
			cluster: c
			problem: [
				for u in Unread {u},
				for n in CRDs if (Missing & {r: R[n]}).out {
					"Waiting for Cilium on cluster \(c): \(n) isn't there. This addon adds definitions over a Cilium the cluster already runs as its CNI: install Cilium with the cluster, as https://kubevela.io/addons/catalog/cilium/guide shows, and the addon finishes by itself"
				},
				if (Missing & {r: R.agent}).out {
					"Waiting for Cilium on cluster \(c): its CRDs are there but no cilium agent DaemonSet runs in \(parameter.namespace). Set the addon's ciliumNamespace to where Cilium runs"
				},
				if len(Old) > 0 {
					"Waiting for Cilium on cluster \(c): it runs Cilium \(version), past upstream support, and the addon needs \(parameter.minVersion) or later. Upgrade Cilium, and the addon finishes by itself"
				},
				"",
			][0]
		}
	}]
	let Done = [for f in _found if f.done {f}]
	let Problems = [for f in Done if f.problem != "" {f.problem}]
	let Versions = [for f in Done {[if f.version != "" {"\(f.version) on \(f.cluster)"}, "of an unknown version on \(f.cluster)"][0]}]

	// A cluster without Cilium may be getting it: wait, and pass once it's there.
	if len(Done) == len(parameter.clusters) {
		wait: builtin.#ConditionalWait & {$params: {
			continue: len(Problems) == 0
			if len(Problems) > 0 {message: Problems[0]}
		}}
		if len(Problems) == 0 {
			message: builtin.#Message & {$params: message: "Cilium \(strings.Join(Versions, ", "))"}
		}
	}

	parameter: {
		// +usage=The clusters to check, local for the hub
		clusters: [...string]
		// +usage=The namespace Cilium's agent DaemonSet runs in
		namespace: string
		// +usage=The oldest Cilium minor the addon takes, as 1.18
		minVersion: string
	}
}
