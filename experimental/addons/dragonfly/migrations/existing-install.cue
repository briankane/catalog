import (
	"strings"
	"vela/builtin"
	"vela/kube"
)

parameter: {}

// Every DaemonSet, StatefulSet and Deployment in any namespace, to find Dragonfly's by its images.
_lists: [for k in ["DaemonSet", "StatefulSet", "Deployment"] {
	kube.#List & {$params: resource: {apiVersion: "apps/v1", kind: k}}
}]

if len([for l in _lists if l.$returns != _|_ {l}]) == len(_lists) {
	let Failed = [for l in _lists if l.$returns.err != _|_ {l.$returns.err}]
	let Items = [for l in _lists if l.$returns.err == _|_ if l.$returns.values != _|_ if l.$returns.values.items != _|_ for o in l.$returns.values.items {o}]
	// Dragonfly's own images: the client (dfdaemon), the scheduler and the manager, by repository under any registry.
	let Ours = ["dragonflyoss/client", "dragonflyoss/dfdaemon", "dragonflyoss/scheduler", "dragonflyoss/manager"]
	let Dragonflies = [for o in Items
		let Containers = [if o.spec.template.spec.containers != _|_ {o.spec.template.spec.containers}, []][0]
		if len([for c in Containers for r in Ours if strings.Contains(c.image, r) {c}]) > 0 {o}]
	// The addon's own, by its Application's label or, installed with Argo CD, by the Application's tracking
	// annotation; and what a plain helm install of the dragonfly release in its namespace left, which the shared
	// install takes over in place.
	let Foreign = [for o in Dragonflies
		let A = [if o.metadata.annotations != _|_ {o.metadata.annotations}, {}][0]
		let L = [if o.metadata.labels != _|_ {o.metadata.labels}, {}][0]
		let Mine = [if L["app.oam.dev/name"] != _|_ {L["app.oam.dev/name"] == "addon-dragonfly"}, false][0]
		let Argo = [if A["argocd.argoproj.io/tracking-id"] != _|_ {strings.HasPrefix(A["argocd.argoproj.io/tracking-id"], "dragonfly:")}, false][0]
		let Release = [if A["meta.helm.sh/release-name"] != _|_ {A["meta.helm.sh/release-name"]}, ""][0]
		let ReleaseNS = [if A["meta.helm.sh/release-namespace"] != _|_ {A["meta.helm.sh/release-namespace"]}, ""][0]
		if !Mine && !Argo
		if Release != context.release || ReleaseNS != context.releaseNamespace {
			"\(strings.ToLower(o.kind)) \(o.metadata.namespace)/\(o.metadata.name)\([if Release != "" {" (Helm release \(ReleaseNS)/\(Release))"}, ""][0])"
		}]
	if len(Failed) > 0 {
		readFailed: builtin.#Fail & {$params: message: "can't list the DaemonSets, StatefulSets and Deployments here: \(Failed[0])"}
	}
	if len(Failed) == 0 if len(Foreign) > 0 {
		foreign: builtin.#Fail & {$params: message: "this cluster already runs Dragonfly that the dragonfly addon didn't install: \(strings.Join(Foreign, ", ")). Nothing was changed. Remove it first, or install it as the Helm release dragonfly in dragonfly-system for the addon to take over"}
	}
}
