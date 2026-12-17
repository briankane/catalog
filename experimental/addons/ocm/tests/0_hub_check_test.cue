import "vela/test"

_check: {
	definition: "../definitions/ocm-hub-check"
	parameter: {
		hubInstall: *false | bool
		namespace:  *"open-cluster-management-addon" | string
	}
}

// _world answers the check's reads: what's on the hub.
_world: {
	_cma:     *true | bool
	_manager: *"other" | "none" | "ours" | "helm" | "helm-elsewhere" | "other"
	_oldHub:  *false | bool
	_oldGw:   *false | bool
	_apiNS:   *"vela-system" | string
	_fail:    *"" | string
	let NF = {err: "not found"}
	out: "vela/kube": "#Read": [
		{$params: value: kind: "CustomResourceDefinition", $returns: [if _fail != "" {err: _fail}, if _cma {value: {kind: "CustomResourceDefinition"}}, NF][0]},
		{$params: value: kind: "ClusterManager", $returns: [
			if _manager == "none" {err: "no matches for kind \"ClusterManager\" in version \"operator.open-cluster-management.io/v1\""},
			if _manager == "ours" {value: metadata: {name: "cluster-manager", labels: "app.oam.dev/name": "addon-ocm"}},
			if _manager == "helm" {value: metadata: {name: "cluster-manager", annotations: {"meta.helm.sh/release-name": "cluster-manager", "meta.helm.sh/release-namespace": "open-cluster-management-addon"}}},
			if _manager == "helm-elsewhere" {value: metadata: {name: "cluster-manager", annotations: {"meta.helm.sh/release-name": "cluster-manager", "meta.helm.sh/release-namespace": "open-cluster-management"}}},
			{value: metadata: {name: "cluster-manager", labels: "app.kubernetes.io/managed-by": "clusteradm"}},
		][0]},
		{$params: value: metadata: name: "addon-ocm-hub-control-plane", $returns: [if _oldHub {value: {kind: "Application"}}, NF][0]},
		{$params: value: metadata: name: "addon-ocm-gateway-manager-addon", $returns: [if _oldGw {value: {kind: "Application"}}, NF][0]},
		{$params: value: kind: "APIService", $returns: value: spec: service: {namespace: _apiNS, name: "kubevela-cluster-gateway-service"}},
	]
}

"uses the hub already here": test.#WorkflowStepExec & _check & {
	mocks: (_world).out
	expect: {phase: "succeeded", message: "Using the OCM hub on this cluster, with the clusters already joined"}
}

"refuses with no hub to use": test.#WorkflowStepExec & _check & {
	mocks: (_world & {_cma: false, _manager: "none"}).out
	expect: {phase: "failed", message: "no OCM hub runs on this cluster: set hubInstall to install one, or install OCM first"}
}

"hubInstall installs one where none runs": test.#WorkflowStepExec & _check & {
	parameter: hubInstall: true
	mocks: (_world & {_cma: false, _manager: "none"}).out
	expect: {phase: "succeeded", message: "Installing an OCM hub"}
}

"refuses hubInstall beside a hub it didn't install": test.#WorkflowStepExec & _check & {
	parameter: hubInstall: true
	mocks: (_world).out
	expect: {phase: "failed", message: "an OCM hub already runs on this cluster: leave hubInstall off, and the addon uses it with the clusters already joined"}
}

"refuses hubInstall beside a hub another tool installed without a ClusterManager": test.#WorkflowStepExec & _check & {
	parameter: hubInstall: true
	mocks: (_world & {_manager: "none"}).out
	expect: {phase: "failed", message: =~"an OCM hub already runs"}
}

"hubInstall again on the hub it installed": test.#WorkflowStepExec & _check & {
	parameter: hubInstall: true
	mocks: (_world & {_manager: "ours"}).out
	expect: {phase: "succeeded", message: "Installing an OCM hub"}
}

"hubInstall again on the hub its Flux or Argo CD release installed": test.#WorkflowStepExec & _check & {
	parameter: hubInstall: true
	mocks: (_world & {_manager: "helm"}).out
	expect: phase: "succeeded"
}

"refuses beside the old ocm-hub-control-plane addon": test.#WorkflowStepExec & _check & {
	mocks: (_world & {_oldHub: true}).out
	expect: {phase: "failed", message: =~"^the old ocm-hub-control-plane addon is enabled"}
}

"refuses beside the old ocm-gateway-manager-addon": test.#WorkflowStepExec & _check & {
	mocks: (_world & {_oldGw: true}).out
	expect: {phase: "failed", message: =~"^the old ocm-gateway-manager-addon is enabled: its clusters hold cluster-admin tokens"}
}

"refuses while KubeVela's cluster API is served from elsewhere": test.#WorkflowStepExec & _check & {
	mocks: (_world & {_apiNS: "open-cluster-management-addon"}).out
	expect: {phase: "failed", message: =~"served from open-cluster-management-addon/"}
}

"fails on a read it can't make, naming why": test.#WorkflowStepExec & _check & {
	mocks: (_world & {_fail: "forbidden: User cannot get resource"}).out
	expect: {phase: "failed", message: "can't check the hub: forbidden: User cannot get resource"}
}

"refuses hubInstall beside a hub someone installed with Helm themselves, under the same release name": test.#WorkflowStepExec & _check & {
	parameter: hubInstall: true
	mocks: (_world & {_manager: "helm-elsewhere"}).out
	expect: {phase: "failed", message: =~"an OCM hub already runs"}
}
