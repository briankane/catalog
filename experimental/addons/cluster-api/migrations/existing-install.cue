import (
	"strings"
	"vela/builtin"
	"vela/kube"
)

parameter: {}

// Cluster API's own controller, where clusterctl and the operator both put it.
_core: kube.#Read & {$params: value: {apiVersion: "apps/v1", kind: "Deployment", metadata: {name: "capi-controller-manager", namespace: "capi-system"}}}
// Every operator's core provider, in any namespace.
_providers: kube.#List & {$params: resource: {apiVersion: "operator.cluster.x-k8s.io/v1alpha2", kind: "CoreProvider"}}

// Both reads have run.
if _core.$returns != _|_ if _providers.$returns != _|_ {
	// A kind the cluster doesn't serve yet has nothing of it: the operator's CRDs come with the addon's chart.
	let Absent = "not found|no matches for kind|could not find the requested resource"
	let C = _core.$returns
	let P = _providers.$returns
	let Failed = [
		if C.err != _|_ if C.err !~ Absent {"Deployment capi-system/capi-controller-manager: \(C.err)"},
		if P.err != _|_ if P.err !~ Absent {"CoreProviders: \(P.err)"},
	]
	let Items = [if P.err == _|_ if P.values != _|_ if P.values.items != _|_ {P.values.items}, []][0]
	// A provider is the addon's while its Application owns it, and after a disable that kept it, which leaves only the
	// addon's label.
	let Owner = {
		for p in Items {
			let L = [if p.metadata.labels != _|_ {p.metadata.labels}, {}][0]
			"\(p.metadata.namespace)/\(p.metadata.name)": [
				if L["app.oam.dev/name"] != _|_ {L["app.oam.dev/name"]},
				if L["addons.oam.dev/name"] != _|_ {"addon-\(L["addons.oam.dev/name"])"},
				"",
			][0]
		}
	}
	let Foreign = [for k, o in Owner if o != "addon-cluster-api" {"CoreProvider \(k)"}]
	let Ours = len([for _, o in Owner if o == "addon-cluster-api" {o}]) > 0
	// The core controller with no core provider of the addon's behind it was installed some other way, by clusterctl
	// or by hand.
	let Unmanaged = [if C.err == _|_ if !Ours {"Deployment capi-system/capi-controller-manager"}]
	let Found = [for f in Foreign {f}, for u in Unmanaged {u}]
	if len(Failed) > 0 {
		readFailed: builtin.#Fail & {$params: message: "can't read what Cluster API runs here: \(Failed[0])"}
	}
	if len(Failed) == 0 if len(Found) > 0 {
		foreign: builtin.#Fail & {$params: message: "this cluster already runs Cluster API that the cluster-api addon didn't install: \(strings.Join(Found, ", ")). Nothing was changed. Enable the addon with chartInstall=false to use it, or remove it first"}
	}
}
