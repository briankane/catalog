import (
	"strings"
	"vela/builtin"
	"vela/kube"
)

parameter: {}

// Every StatefulSet and DaemonSet the SPIRE charts label as a server or an agent, in any namespace, and SPIRE's CSI
// driver.
_servers: kube.#List & {$params: {
	resource: {apiVersion: "apps/v1", kind: "StatefulSet"}
	filter: matchingLabels: "app.kubernetes.io/name": "server"
}}
_agents: kube.#List & {$params: {
	resource: {apiVersion: "apps/v1", kind: "DaemonSet"}
	filter: matchingLabels: "app.kubernetes.io/name": "agent"
}}
_driver: kube.#Read & {$params: value: {apiVersion: "storage.k8s.io/v1", kind: "CSIDriver", metadata: name: "csi.spiffe.io"}}

if _servers.$returns != _|_ if _agents.$returns != _|_ if _driver.$returns != _|_ {
	let Lists = [_servers.$returns, _agents.$returns]
	let Failed = [for r in Lists if r.err != _|_ {r.err}]
	let Items = [for r in Lists if r.err == _|_ if r.values != _|_ if r.values.items != _|_ for o in r.values.items {o}]
	let D = _driver.$returns
	let Objects = [for o in Items {o}, if D.err == _|_ if D.value != _|_ {D.value}]
	// The addon's own objects, by its Application's label or, installed with Argo CD, by the Application's tracking
	// annotation; and what a plain helm install of the spire release in its namespace left, which the shared install
	// takes over in place.
	let Foreign = [for o in Objects
		let A = [if o.metadata.annotations != _|_ {o.metadata.annotations}, {}][0]
		let L = [if o.metadata.labels != _|_ {o.metadata.labels}, {}][0]
		let Ours = [if L["app.oam.dev/name"] != _|_ {L["app.oam.dev/name"] == "addon-spire"}, false][0]
		let Argo = [if A["argocd.argoproj.io/tracking-id"] != _|_ {strings.HasPrefix(A["argocd.argoproj.io/tracking-id"], "spire:")}, false][0]
		let Release = [if A["meta.helm.sh/release-name"] != _|_ {A["meta.helm.sh/release-name"]}, ""][0]
		let ReleaseNS = [if A["meta.helm.sh/release-namespace"] != _|_ {A["meta.helm.sh/release-namespace"]}, ""][0]
		let Where = [if o.metadata.namespace != _|_ {"\(o.metadata.namespace)/"}, ""][0]
		if !Ours && !Argo
		if Release != context.release || ReleaseNS != context.releaseNamespace {
			"\(strings.ToLower(o.kind)) \(Where)\(o.metadata.name)\([if Release != "" {" (Helm release \(ReleaseNS)/\(Release))"}, ""][0])"
		}]
	if len(Failed) > 0 {
		readFailed: builtin.#Fail & {$params: message: "can't list the StatefulSets and DaemonSets here: \(Failed[0])"}
	}
	if len(Failed) == 0 if len(Foreign) > 0 {
		foreign: builtin.#Fail & {$params: message: "this cluster already runs SPIRE that the spire addon didn't install: \(strings.Join(Foreign, ", ")). Nothing was changed. Enable the addon with chartInstall=false to use it with the crate's definitions, or remove it first"}
	}
}
