import (
	"vela/builtin"
	"vela/kube"
)

"ocm-hub-check": {
	type: "workflow-step"
	labels: "custom.definition.oam.dev/ui-hidden": "true"
	description: "Refuses the ocm addon beside the old OCM addons, and checks for an OCM hub: there to use, or absent before installing one."
}
template: {
	let Read = {
		_v: {...}
		r: kube.#Read & {$params: value: _v}
	}
	cma: (Read & {_v: {apiVersion: "apiextensions.k8s.io/v1", kind: "CustomResourceDefinition", metadata: name: "clustermanagementaddons.addon.open-cluster-management.io"}}).r
	manager: (Read & {_v: {apiVersion: "operator.open-cluster-management.io/v1", kind: "ClusterManager", metadata: name: "cluster-manager"}}).r
	oldHub: (Read & {_v: {apiVersion: "core.oam.dev/v1beta1", kind: "Application", metadata: {name: "addon-ocm-hub-control-plane", namespace: "vela-system"}}}).r
	oldGateway: (Read & {_v: {apiVersion: "core.oam.dev/v1beta1", kind: "Application", metadata: {name: "addon-ocm-gateway-manager-addon", namespace: "vela-system"}}}).r
	apiService: (Read & {_v: {apiVersion: "apiregistration.k8s.io/v1", kind: "APIService", metadata: name: "v1alpha1.cluster.core.oam.dev"}}).r

	// Each read: found, not there (no such object, or no such kind), or failed.
	let State = {
		_r: _
		let E = [if _r.$returns != _|_ if _r.$returns.err != _|_ {_r.$returns.err}, ""][0]
		done:    _r.$returns != _|_
		found:   done && E == ""
		missing: done && (E =~ "not found" || E =~ "no matches for kind")
		err:     [if done && !found && !missing {E}, ""][0]
	}
	let Cma = State & {_r: cma}
	let Mgr = State & {_r: manager}
	let OldHub = State & {_r: oldHub}
	let OldGw = State & {_r: oldGateway}
	let Api = State & {_r: apiService}
	// The addon's own hub: applied by its Application, or by Helm as its cluster-manager release in the addon's
	// namespace on Flux or Argo CD.
	let M = [if Mgr.found {manager.$returns.value.metadata}, {}][0]
	let Annotation = {
		_k: string
		out: [if M.annotations != _|_ if M.annotations[_k] != _|_ {M.annotations[_k]}, ""][0]
	}
	let Ours = Mgr.found && ([if M.labels != _|_ if M.labels["app.oam.dev/name"] != _|_ {M.labels["app.oam.dev/name"] == "addon-ocm"}, false][0] ||
		((Annotation & {_k: "meta.helm.sh/release-name"}).out == "cluster-manager" && (Annotation & {_k: "meta.helm.sh/release-namespace"}).out == parameter.namespace))
	let ApiSvc = [if Api.found if apiService.$returns.value.spec.service != _|_ {apiService.$returns.value.spec.service}, {namespace: "", name: ""}][0]

	let Problem = [
		for s in [Cma, Mgr, OldHub, OldGw, Api] if s.err != "" {"can't check the hub: \(s.err)"},
		if OldHub.found {"the old ocm-hub-control-plane addon is enabled: move off it first, as the ocm addon's upgrading guide sets out"},
		if OldGw.found {"the old ocm-gateway-manager-addon is enabled: its clusters hold cluster-admin tokens and it serves KubeVela's cluster API itself. Disable it first, and the ocm addon registers the clusters again, without them"},
		if Api.found && ApiSvc.namespace != "vela-system" {"KubeVela's cluster API (APIService v1alpha1.cluster.core.oam.dev) is served from \(ApiSvc.namespace)/\(ApiSvc.name), not KubeVela's own cluster-gateway: is the old ocm-gateway-manager-addon still installed?"},
		if !parameter.hubInstall && Cma.missing {"no OCM hub runs on this cluster: set hubInstall to install one, or install OCM first"},
		if parameter.hubInstall && Cma.found && !Ours {"an OCM hub already runs on this cluster: leave hubInstall off, and the addon uses it with the clusters already joined"},
	]
	let Done = Cma.done && Mgr.done && OldHub.done && OldGw.done && Api.done

	if Done && len(Problem) > 0 {
		fail: builtin.#Fail & {$params: message: Problem[0]}
	}
	if Done && len(Problem) == 0 {
		message: builtin.#Message & {$params: message: [
			if parameter.hubInstall {"Installing an OCM hub"},
			"Using the OCM hub on this cluster, with the clusters already joined",
		][0]}
	}

	parameter: {
		// +usage=The addon's hubInstall
		hubInstall: *false | bool
		// +usage=The addon's namespace
		namespace: *"open-cluster-management-addon" | string
	}
}
