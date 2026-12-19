import (
	"strings"
	"vela/kube"
)

parameter: {}

// The images Bitnami moved, under either spelling of Docker Hub.
#Legacy: {
	image: string
	out:   image =~ "^(docker[.]io/)?bitnami/"
	moved: "docker.io/bitnamilegacy/" + strings.TrimPrefix(strings.TrimPrefix(image, "docker.io/"), "bitnami/")
}

#Move: {
	c: {...}
	out: {
		for k, v in c if k != "image" {(k): v}
		image: [if (#Legacy & {image: c.image}).out {(#Legacy & {image: c.image}).moved}, c.image][0]
	}
}

_clusters: kube.#List & {$params: resource: {apiVersion: "rabbitmq.com/v1beta1", kind: "RabbitmqCluster"}}

if _clusters.$returns != _|_ {
	let C = _clusters.$returns
	let Paused = [if C.err == _|_ if C.values != _|_ if C.values.items != _|_ for c in C.values.items
		let L = [if c.metadata.labels != _|_ {c.metadata.labels}, {}][0]
		if L["rabbitmq.com/pauseReconciliation"] != _|_ if L["rabbitmq.com/pauseReconciliation"] == "true" {c}]
	_sets: {for i, c in Paused {"\(i)": kube.#Read & {$params: value: {apiVersion: "apps/v1", kind: "StatefulSet", metadata: {name: "\(c.metadata.name)-server", namespace: c.metadata.namespace}}}}}
	if len([for _, r in _sets if r.$returns != _|_ {r}]) == len(Paused) {
		move: {
			for i, c in Paused let S = _sets["\(i)"].$returns if S.err == _|_
			let P = S.value.spec.template.spec
			let Init = [if P.initContainers != _|_ for k in P.initContainers {k}]
			if len([for k in P.containers if (#Legacy & {image: k.image}).out {k}])+len([for k in Init if (#Legacy & {image: k.image}).out {k}]) > 0 {
				// kube.#Patch unifies with the live object, so a changed image would conflict: the spec is rebuilt with
				// the images moved and applied, which merges containers by name.
				"\(i)": kube.#Apply & {$params: value: {
					apiVersion: "apps/v1"
					kind:       "StatefulSet"
					metadata: {name: S.value.metadata.name, namespace: S.value.metadata.namespace}
					spec: {
						for k, v in S.value.spec if k != "template" {(k): v}
						template: {
							for k, v in S.value.spec.template if k != "spec" {(k): v}
							spec: {
								for k, v in P if k != "containers" && k != "initContainers" {(k): v}
								containers: [for k in P.containers {(#Move & {c: k}).out}]
								if len(Init) > 0 {initContainers: [for k in Init {(#Move & {c: k}).out}]}
							}
						}
					}
				}}
			}
		}
	}
}
