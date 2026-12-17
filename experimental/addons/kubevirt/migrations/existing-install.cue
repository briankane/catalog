import (
	"strings"
	"vela/builtin"
	"vela/kube"
)

parameter: {}

// The operators and custom resources an install of KubeVirt and CDI makes, by name, as upstream's manifests name them.
_objects: [
	{apiVersion: "apps/v1", kind: "Deployment", metadata: {name: "virt-operator", namespace: "kubevirt"}},
	{apiVersion: "kubevirt.io/v1", kind: "KubeVirt", metadata: {name: "kubevirt", namespace: "kubevirt"}},
	if context.cdi {apiVersion: "apps/v1", kind: "Deployment", metadata: {name: "cdi-operator", namespace: "cdi"}},
	if context.cdi {apiVersion: "cdi.kubevirt.io/v1beta1", kind: "CDI", metadata: name: "cdi"},
]

_read: {for i, o in _objects {"\(i)": kube.#Read & {$params: value: o}}}

// Every read has run.
if len([for _, r in _read if r.$returns != _|_ {r}]) == len(_objects) {
	// A kind the cluster doesn't serve yet has nothing of it: KubeVirt's and CDI's CRDs come with their operators.
	let Absent = "not found|no matches for kind|could not find the requested resource"
	let Failed = [for i, o in _objects let R = _read["\(i)"].$returns if R.err != _|_ if R.err !~ Absent {"\(o.kind) \(o.metadata.name): \(R.err)"}]
	let Foreign = [for i, o in _objects let R = _read["\(i)"].$returns if R.err == _|_
		let Owner = [if R.value.metadata.labels != _|_ if R.value.metadata.labels["app.oam.dev/name"] != _|_ {R.value.metadata.labels["app.oam.dev/name"]}, ""][0]
		if Owner != "addon-kubevirt" {
			[if o.metadata.namespace != _|_ {"\(o.kind) \(o.metadata.namespace)/\(o.metadata.name)"}, "\(o.kind) \(o.metadata.name)"][0]
		}]
	if len(Failed) > 0 {
		readFailed: builtin.#Fail & {$params: message: "can't read what KubeVirt or CDI runs here: \(Failed[0])"}
	}
	if len(Failed) == 0 if len(Foreign) > 0 {
		foreign: builtin.#Fail & {$params: message: "this cluster already runs KubeVirt or CDI that the kubevirt addon didn't install: \(strings.Join(Foreign, ", ")). Nothing was changed. Enable the addon with installOperators=false to use it, or remove it first"}
	}
}
