import (
	"list"
	"strings"
	"vela/builtin"
	"vela/kube"
	"vela/multicluster"
)

"istio-check": {
	type: "workflow-step"
	labels: "custom.definition.oam.dev/ui-hidden": "true"
	description: "Refuses an istio addon change that would break the mesh, before anything changes: another istiod on a cluster, a revision being removed with pods still on it, a switch to sidecar mode with workloads still in ambient, or 1.0.2's Istio still there."
}
template: {
	// Every cluster the policies place Istio on; none is the hub.
	_at: multicluster.#GetPlacementsFromTopologyPolicies & {$params: policies: parameter.policies}
	let Placed = [if _at.$returns != _|_ for p in _at.$returns.placements {p.cluster}]
	_clusters: [if len(parameter.policies) == 0 {"local"}, for i, c in Placed if !list.Contains(list.Slice(Placed, 0, i), c) {c}]

	// The hub reads as no cluster.
	#On: {
		c: string
		out: [if c == "local" {""}, c][0]
	}
	#List: {
		c:    string
		kind: string
		labels: {...}
		let API = {Pod: "v1", Namespace: "v1", Deployment: "apps/v1"}
		list: kube.#List & {$params: {
			cluster: (#On & {"c": c}).out
			resource: {apiVersion: API[kind], "kind": kind}
			filter: matchingLabels: labels
		}}
	}

	read: {for c in _clusters {
		(c): {
			istiods: #List & {"c": c, kind: "Deployment", labels: app: "istiod"}
			// Every pod with a sidecar; the revision it came from is in its sidecar.istio.io/status, as its istio.io/rev
			// label may name a tag instead.
			if len(parameter.removedRevisions) > 0 {
				sidecars: #List & {"c": c, kind: "Pod", labels: "security.istio.io/tlsMode": "istio"}
			}
			for r in parameter.removedRevisions {
				"namespaces-\(r)": #List & {"c": c, kind: "Namespace", labels: "istio.io/rev": r}
			}
			if parameter.canaryRemoved {
				"namespaces-canary": #List & {"c": c, kind: "Namespace", labels: "istio.io/rev": "canary"}
			}
			if parameter.toSidecar {
				"ambient-namespaces": #List & {"c": c, kind: "Namespace", labels: "istio.io/dataplane-mode": "ambient"}
				"ambient-pods": #List & {"c": c, kind: "Pod", labels: "istio.io/dataplane-mode": "ambient"}
			}

			// 1.0.2 installed Istio 1.11 through the fluxcd addon's HelmRelease, on whichever Flux API it ran.
			if parameter.from1x {
				for v in ["v2", "v2beta1"] {
					"helmrelease-\(v)": kube.#Read & {$params: {
						cluster: (#On & {"c": c}).out
						value: {apiVersion: "helm.toolkit.fluxcd.io/\(v)", kind: "HelmRelease", metadata: {name: "istio", namespace: "vela-system"}}
					}}
				}
			}
		}
	}}

	// Each cluster's first problem, or the empty string; done once every read has answered.
	_found: [for c in _clusters {
		let R = read[c]
		let Lists = [for k, v in R if v.list != _|_ {v.list}]
		let Reads = [for k, v in R if v.list == _|_ {v}]
		done: len([for l in Lists if l.$returns == _|_ {l}]) == 0 && len([for r in Reads if r.$returns == _|_ {r}]) == 0
		if done {
			let Items = {
				k: string
				out: [if R[k] != _|_ if R[k].list.$returns.err == _|_ if R[k].list.$returns.values.items != _|_ for i in R[k].list.$returns.values.items {i}]
			}
			let Err = [if R.istiods.list.$returns.err != _|_ {R.istiods.list.$returns.err}, ""][0]
			let Others = [for d in (Items & {k: "istiods"}).out if !(d.metadata.namespace == parameter.namespace && d.metadata.name =~ "^istiod-1-[0-9]+$") {d}]
			let Who = {
				d: {...}
				let A = *d.metadata.annotations | {}
				let L = *d.metadata.labels | {}
				out: [
					if A["meta.helm.sh/release-name"] != _|_ {"from Helm release \(*A["meta.helm.sh/release-namespace"] | d.metadata.namespace)/\(A["meta.helm.sh/release-name"])"},
					if L["install.operator.istio.io/owning-resource"] != _|_ if L["install.operator.istio.io/owning-resource"] != "unknown" {"from istioctl or the Istio operator"},
					"applied by hand",
				][0]
			}
			let Old = [if parameter.from1x for v in ["v2", "v2beta1"] if R["helmrelease-\(v)"].$returns.err == _|_ if R["helmrelease-\(v)"].$returns.value != _|_ {v}]
			let Removed = [for r in parameter.removedRevisions {
				rev: r
				pods: [for p in (Items & {k: "sidecars"}).out if p.metadata.namespace != parameter.namespace if (*p.metadata.annotations["sidecar.istio.io/status"] | "") =~ "\"revision\":\"\(r)\"" {p}]
				namespaces: [for n in (Items & {k: "namespaces-\(r)"}).out {n.metadata.name}]
			}]
			let Where = {
				pods: [...{...}]
				let All = [for p in pods {p.metadata.namespace}]
				out: list.SortStrings([for i, n in All if !list.Contains(list.Slice(All, 0, i), n) {n}])
			}
			let Canary = [for n in (Items & {k: "namespaces-canary"}).out {n.metadata.name}]
			let AmbientNS = [for n in (Items & {k: "ambient-namespaces"}).out {n.metadata.name}]
			let AmbientPods = (Where & {pods: (Items & {k: "ambient-pods"}).out}).out
			let ListErrs = [for k, v in R if v.list != _|_ if v.list.$returns.err != _|_ if k != "istiods" {"can't read cluster \(c)'s \(k): \(v.list.$returns.err)"}]
			cluster: c
			problem: [
				if Err != "" {"can't read cluster \(c)'s istiod Deployments: \(Err)"},
				for e in ListErrs {e},
				if len(Old) > 0 {
					"cluster \(c) still runs the Istio the istio addon 1.0.2 installed (HelmRelease vela-system/istio). No upgrade reaches 2.0.0 from it: reinstall as https://kubevela.io/addons/catalog/istio/upgrading#upgrading-from-102 says, then upgrade again"
				},
				for d in Others {
					"cluster \(c) already runs istiod \(d.metadata.namespace)/\(d.metadata.name), \((Who & {"d": d}).out). Two control planes would both inject and validate: use the one there with chartInstall=false, which installs the definitions alone, or remove it first"
				},
				for r in Removed if len(r.pods) > 0 {
					let NS = (Where & {pods: r.pods}).out
					"cluster \(c) still runs \(len(r.pods)) \([if len(r.pods) == 1 {"pod"}, "pods"][0]) on Istio revision \(r.rev) (in \(strings.Join(NS, ", "))), which is going: move their workloads to the revision that stays (the mesh trait's revision default, or no istio.io/rev=canary on the namespace) and restart them, such as kubectl rollout restart deployment -n \(NS[len(NS)-1]), then upgrade again"
				},
				for r in Removed if len(r.namespaces) > 0 {
					"cluster \(c) has namespaces labelled istio.io/rev=\(r.rev) (\(strings.Join(r.namespaces, ", "))), which is going: label them istio.io/rev=default first, as their new pods would get no sidecar"
				},
				if len(Canary) > 0 {
					"cluster \(c) has namespaces labelled istio.io/rev=canary (\(strings.Join(Canary, ", "))), which is going: label them istio.io/rev=default first, as their new pods would get no sidecar"
				},
				if len(AmbientNS) > 0 || len(AmbientPods) > 0 {
					let Parts = [if len(AmbientNS) > 0 {"namespaces \(strings.Join(AmbientNS, ", "))"}, if len(AmbientPods) > 0 {"pods in \(strings.Join(AmbientPods, ", "))"}]
					"cluster \(c) still has workloads in the ambient mesh (\(strings.Join(Parts, "; "))): take the istio.io/dataplane-mode label off them and restart them before switching to sidecar, or their traffic goes to a ztunnel that is no longer there"
				},
				"",
			][0]
		}
	}]
	let Done = [for f in _found if f.done {f}]
	let Problems = [for f in Done if f.problem != "" {f.problem}]

	if _at.$returns != _|_ if len(Done) == len(_clusters) {
		if len(Problems) > 0 {
			fail: builtin.#Fail & {$params: message: Problems[0]}
		}
		if len(Problems) == 0 {
			message: builtin.#Message & {$params: message: "Nothing in Istio's way on \(strings.Join(_clusters, ", "))"}
		}
	}

	parameter: {
		// +usage=The topology policies placing Istio; none is the hub alone
		policies: [...string]
		// +usage=Istio's namespace
		namespace: string
		// +usage=Revisions this change uninstalls
		removedRevisions: [...string]
		// +usage=Whether this change removes the canary revision tag
		canaryRemoved: bool
		// +usage=Whether this change switches the data plane from ambient to sidecar
		toSidecar: bool
		// +usage=Whether this is an upgrade from the istio addon 1.0.2
		from1x: bool
	}
}
