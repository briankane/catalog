import (
	"strings"
	"vela/builtin"
	"vela/kube"
)

parameter: {}

// Every Deployment, for one running external-snapshotter's controller under any name.
_deployments: kube.#List & {$params: resource: {apiVersion: "apps/v1", kind: "Deployment"}}

if _deployments.$returns != _|_ {
	let R = _deployments.$returns
	let Items = [if R.err == _|_ if R.values != _|_ if R.values.items != _|_ {R.values.items}, []][0]
	// The addon's own controller, which the chart names after its release.
	let Own = "\(context.controllerNamespace)/\(context.controllerName)"
	let Foreign = [for d in Items
		let Images = [if d.spec.template.spec.containers != _|_ for c in d.spec.template.spec.containers {c.image}]
		if len([for i in Images if i =~ "/snapshot-controller[:@]" {i}]) > 0
		if "\(d.metadata.namespace)/\(d.metadata.name)" != Own {
			"Deployment \(d.metadata.namespace)/\(d.metadata.name)"
		}]
	if R.err != _|_ {
		readFailed: builtin.#Fail & {$params: message: "can't list the Deployments here: \(R.err)"}
	}
	if R.err == _|_ if len(Foreign) > 0 {
		foreign: builtin.#Fail & {$params: message: "this cluster already runs a snapshot controller that the snapshot-controller addon didn't install: \(strings.Join(Foreign, ", ")). A cluster must run one. Nothing was changed. Keep the one you have and enable the storage addon with snapshotController=existing, or remove it first"}
	}
}
