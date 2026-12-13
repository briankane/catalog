import (
	"list"
	"strings"
	"vela/builtin"
	"vela/kube"
	"vela/multicluster"
)

"linkerd-check": {
	type: "workflow-step"
	labels: "custom.definition.oam.dev/ui-hidden": "true"
	description: "Refuses a linkerd addon install that would fight a Linkerd already there, before anything changes: one the CLI installed, Buoyant Enterprise for Linkerd, or a Helm release of another name. Waits for cert-manager's CRDs on each cluster."
}
template: {
	// Every cluster the policies place Linkerd on; none is the hub.
	_at: multicluster.#GetPlacementsFromTopologyPolicies & {$params: policies: parameter.policies}
	let Placed = [if _at.$returns != _|_ for p in _at.$returns.placements {p.cluster}]
	_clusters: [if len(parameter.policies) == 0 {"local"}, for i, c in Placed if !list.Contains(list.Slice(Placed, 0, i), c) {c}]

	// The hub reads as no cluster.
	#On: {
		c: string
		out: [if c == "local" {""}, c][0]
	}

	read: {for c in _clusters {
		(c): {
			identity: kube.#Read & {$params: {
				cluster: (#On & {"c": c}).out
				value: {apiVersion: "apps/v1", kind: "Deployment", metadata: {name: "linkerd-identity", namespace: "linkerd"}}
			}}
			certManager: kube.#Read & {$params: {
				cluster: (#On & {"c": c}).out
				value: {apiVersion: "apiextensions.k8s.io/v1", kind: "CustomResourceDefinition", metadata: name: "certificates.cert-manager.io"}
			}}
		}
	}}

	#NotFound: {
		r: {...}
		out: [if r.$returns.err != _|_ if r.$returns.err =~ "not found" {true}, false][0]
	}

	// Each cluster's first problem, or the empty string, and whether cert-manager is there; done once every read has
	// answered.
	_found: [for c in _clusters {
		let R = read[c]
		done: R.identity.$returns != _|_ && R.certManager.$returns != _|_
		cluster: c
		if done {
			let IdGone = (#NotFound & {r: R.identity}).out
			let IdErr = [if R.identity.$returns.err != _|_ if !IdGone {R.identity.$returns.err}, ""][0]
			let CMGone = (#NotFound & {r: R.certManager}).out
			let CMErr = [if R.certManager.$returns.err != _|_ if !CMGone {R.certManager.$returns.err}, ""][0]
			let D = [if !IdGone if IdErr == "" {R.identity.$returns.value}, {}][0]
			let A = *D.metadata.annotations | {}
			let By = *A["linkerd.io/created-by"] | ""
			let Release = *A["meta.helm.sh/release-name"] | ""
			let ReleaseNS = *A["meta.helm.sh/release-namespace"] | ""
			let Running = !IdGone && IdErr == ""
			certManager: !CMGone
			problem: [
				if IdErr != "" {"can't read cluster \(c)'s Linkerd identity Deployment: \(IdErr)"},
				if CMErr != "" {"can't read cluster \(c)'s cert-manager CRDs: \(CMErr)"},
				if Running if By =~ "enterprise" {
					"cluster \(c) already runs Buoyant Enterprise for Linkerd (\(By)), which the addon doesn't install: use it with chartInstall=false, which installs the definitions alone"
				},
				if Running if By =~ "^linkerd/cli" {
					"cluster \(c) already runs Linkerd, installed by the linkerd CLI (\(By)), which the addon can't take over: use it with chartInstall=false, which installs the definitions alone, or remove it with linkerd uninstall first"
				},
				if Running if Release != "" if (Release != "linkerd-control-plane" || ReleaseNS != "linkerd") {
					"cluster \(c) already runs Linkerd from Helm release \(ReleaseNS)/\(Release), and the addon installs it as linkerd/linkerd-control-plane: use it with chartInstall=false, which installs the definitions alone, or remove it first"
				},
				if Running if Release == "" {
					"cluster \(c) already runs Linkerd, applied by hand: use it with chartInstall=false, which installs the definitions alone, or remove it first"
				},
				"",
			][0]
		}
	}]
	let Done = [for f in _found if f.done {f}]
	let Problems = [for f in Done if f.problem != "" {f.problem}]
	let Waiting = [for f in Done if f.problem == "" if !f.certManager {f.cluster}]

	if _at.$returns != _|_ if len(Done) == len(_clusters) {
		if len(Problems) > 0 {
			fail: builtin.#Fail & {$params: message: Problems[0]}
		}
		if len(Problems) == 0 {
			// cert-manager is enabled first as a dependency, and its CRDs come with its chart a little later.
			wait: builtin.#ConditionalWait & {$params: {
				continue: len(Waiting) == 0
				if len(Waiting) > 0 {
					let W = strings.Join(Waiting, ",")
					message: "waiting for cert-manager's CRDs on \(strings.Join(Waiting, ", ")): Linkerd's certificates come from cert-manager, so the cert-manager addon must run on every cluster Linkerd does (vela addon enable cert-manager --clusters=\(W))"
				}
			}}
			if len(Waiting) == 0 {
				message: builtin.#Message & {$params: message: "Nothing in Linkerd's way on \(strings.Join(_clusters, ", "))"}
			}
		}
	}

	parameter: {
		// +usage=The topology policies placing Linkerd; none is the hub alone
		policies: [...string]
	}
}
