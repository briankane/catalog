import (
	"strings"
	"vela/builtin"
	"vela/kube"
)

parameter: {}

// Every Deployment the kubescape-operator chart makes, in any namespace, and the storage's APIService.
_deployments: kube.#List & {$params: {
	resource: {apiVersion: "apps/v1", kind: "Deployment"}
	filter: matchingLabels: "app.kubernetes.io/name": "kubescape-operator"
}}
_apiService: kube.#Read & {$params: value: {apiVersion: "apiregistration.k8s.io/v1", kind: "APIService", metadata: name: context.apiService}}

if _deployments.$returns != _|_ if _apiService.$returns != _|_ {
	let L = _deployments.$returns
	let A = _apiService.$returns
	let Items = [if L.err == _|_ if L.values != _|_ if L.values.items != _|_ for o in L.values.items if o.metadata.labels.app == "operator" || o.metadata.labels.app == "storage" {o}]
	let Objects = [for o in Items {o}, if A.err == _|_ if A.value != _|_ {A.value}]
	// The addon's own objects, by its Application's label or, installed with Argo CD, by the Application's tracking
	// annotation; and what a plain helm install of the kubescape release in its namespace left, which the shared
	// install takes over in place.
	let Foreign = [for o in Objects
		let An = [if o.metadata.annotations != _|_ {o.metadata.annotations}, {}][0]
		let Lb = [if o.metadata.labels != _|_ {o.metadata.labels}, {}][0]
		let Ours = [if Lb["app.oam.dev/name"] != _|_ {Lb["app.oam.dev/name"] == "addon-kubescape"}, false][0]
		let Argo = [if An["argocd.argoproj.io/tracking-id"] != _|_ {strings.HasPrefix(An["argocd.argoproj.io/tracking-id"], "kubescape:")}, false][0]
		let Release = [if An["meta.helm.sh/release-name"] != _|_ {An["meta.helm.sh/release-name"]}, ""][0]
		let ReleaseNS = [if An["meta.helm.sh/release-namespace"] != _|_ {An["meta.helm.sh/release-namespace"]}, ""][0]
		let Where = [if o.metadata.namespace != _|_ {"\(o.metadata.namespace)/"}, ""][0]
		if !Ours && !Argo
		if Release != context.release || ReleaseNS != context.releaseNamespace {
			"\(strings.ToLower(o.kind)) \(Where)\(o.metadata.name)\([if Release != "" {" (Helm release \(ReleaseNS)/\(Release))"}, ""][0])"
		}]
	if L.err != _|_ {
		readFailed: builtin.#Fail & {$params: message: "can't list the Deployments here: \(L.err)"}
	}
	if L.err == _|_ if len(Foreign) > 0 {
		foreign: builtin.#Fail & {$params: message: "this cluster already runs Kubescape that the kubescape addon didn't install: \(strings.Join(Foreign, ", ")). Nothing was changed. Enable the addon with chartInstall=false to use it with the crate's definitions, or remove it first"}
	}
}
