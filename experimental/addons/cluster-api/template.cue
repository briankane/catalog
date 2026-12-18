package main

import "strings"

// The cluster-api-operator chart installs the operator alone, with none of the chart's provider values: the chart
// renders those as Helm hooks, which no uninstall deletes. The addon writes each provider as a custom resource of its
// own instead, and the operator fetches and installs its components.
//
//   guard ◄ cluster-api-operator (chart) + cluster-api-namespaces ◄ provider-core, provider-bootstrap-kubeadm, ...
//
// The workload clusters themselves are the crate's cluster component, in Applications of their own.

_topology: "deploy-cluster-api"

// The namespace Clusters go in by default, made by the addon and never deleted with it.
_clusters: "capi-clusters"

_registry: [if parameter.imageRegistry != _|_ {strings.TrimSuffix(parameter.imageRegistry, "/")}, ""][0]

// Cluster API's version, as {minor, ok}: the operator in this chart runs the v1.14 line, and nothing older supports
// KubeVela's Kubernetes floor.
_capi: {
	let Parts = strings.Split(strings.TrimPrefix(parameter.capiVersion, "v"), ".")
	minor: [if len(Parts) == 3 if Parts[0] == "1" {Parts[1]}, ""][0]
	problems: [if minor != "14" {"capiVersion \(parameter.capiVersion) is not a v1.14 release: the cluster-api-operator chart \(parameter.version) runs Cluster API 1.14, the line that supports KubeVela's Kubernetes floor. A later line comes with a later addon"}]
}

// Addon templates take no errs, so a refusal is a conflict whose path is the message.
_problems: [
	for p in _capi.problems {p},
	if parameter.extraProviders != _|_ for i, p in parameter.extraProviders for j, q in parameter.extraProviders if j > i if p.type == q.type && p.name == q.name {
		"extraProviders lists the \(p.type) provider \(p.name) twice"
	},
]
if len(_problems) > 0 {
	_refuse: "\(_problems[0])": true & false
}

// #Provider is one provider custom resource, as the operator reads it.
#Provider: {
	// kind is the operator's kind: CoreProvider, BootstrapProvider, ...
	kind: string
	// name is the provider's clusterctl name.
	name:      string
	namespace: string
	version:   string
	// image is the controller's image path under its registry, for imageRegistry.
	image?: string
	// topology turns on ClusterTopology, on the providers whose manifests know the gate.
	topology: *false | bool
	gates: *{} | {[string]: bool}
	configSecret?: string
	// fetchURL is where to fetch a provider clusterctl doesn't know; a mirror in providerMirrors wins.
	fetchURL?: string

	let Secret = [if configSecret != _|_ {configSecret}, if parameter.githubTokenSecret != _|_ {parameter.githubTokenSecret}, ""][0]
	let Mirror = [if parameter.providerMirrors != _|_ if parameter.providerMirrors[name] != _|_ {parameter.providerMirrors[name]}, if fetchURL != _|_ {url: fetchURL}, {}][0]
	let Gates = {
		for k, v in gates {(k): v}
		if topology {ClusterTopology: true}
	}
	let Container = {
		if _registry != "" if image != _|_ {imageUrl: "\(_registry)/\(image):\(version)"}
		if parameter.resources != _|_ {resources: parameter.resources}
	}
	object: {
		apiVersion: "operator.cluster.x-k8s.io/v1alpha2"
		"kind":     kind
		metadata: {"name": name, "namespace": namespace}
		spec: {
			"version": version
			if len(Gates) > 0 {manager: featureGates: Gates}
			if Secret != "" {configSecret: {name: Secret, "namespace": "vela-system"}}
			if len(Mirror) > 0 {fetchConfig: Mirror}
			deployment: {
				replicas: parameter.replicas
				if parameter.nodeSelector != _|_ {nodeSelector: parameter.nodeSelector}
				if parameter.tolerations != _|_ {tolerations: parameter.tolerations}
				if parameter.affinity != _|_ {affinity: parameter.affinity}
				if len(Container) > 0 {containers: [{name: "manager", Container}]}
			}
		}
	}
}

let V = parameter.capiVersion
let Infra = parameter.infrastructure
let K3s = parameter.bootstrap.k3s

// Every provider the parameters turn on, keyed by its component's name.
_providers: {
	"provider-core": #Provider & {
		kind: "CoreProvider", name: "cluster-api", namespace: "capi-system", version: V
		image: "cluster-api/cluster-api-controller", topology: true
		if parameter.featureGates != _|_ {gates: {for k, v in parameter.featureGates if k != "ClusterTopology" {(k): v}}}
	}
	if parameter.bootstrap.kubeadm {
		"provider-bootstrap-kubeadm": #Provider & {
			kind: "BootstrapProvider", name: "kubeadm", namespace: "capi-kubeadm-bootstrap-system", version: V
			image: "cluster-api/kubeadm-bootstrap-controller"
		}
		"provider-control-plane-kubeadm": #Provider & {
			kind: "ControlPlaneProvider", name: "kubeadm", namespace: "capi-kubeadm-control-plane-system", version: V
			image: "cluster-api/kubeadm-control-plane-controller", topology: true
		}
	}
	if K3s.enabled {
		// The operator doesn't know k3s by name, so it fetches each components file from its release.
		"provider-bootstrap-k3s": #Provider & {
			kind: "BootstrapProvider", name: "k3s", namespace: "capi-k3s-bootstrap-system", version: K3s.version
			image: "k3s-io/cluster-api-k3s/bootstrap-controller", fetchURL: "https://github.com/k3s-io/cluster-api-k3s/releases/\(K3s.version)/bootstrap-components.yaml"
		}
		"provider-control-plane-k3s": #Provider & {
			kind: "ControlPlaneProvider", name: "k3s", namespace: "capi-k3s-control-plane-system", version: K3s.version
			image: "k3s-io/cluster-api-k3s/controlplane-controller", fetchURL: "https://github.com/k3s-io/cluster-api-k3s/releases/\(K3s.version)/control-plane-components.yaml"
		}
	}
	if Infra.docker {
		"provider-infrastructure-docker": #Provider & {
			kind: "InfrastructureProvider", name: "docker", namespace: "capd-system", version: V
			image: "k8s-staging-cluster-api/capd-manager", topology: true
		}
	}
	for n, p in {aws: {ns: "capa-system", image: "cluster-api-aws/cluster-api-aws-controller"}, azure: {ns: "capz-system", image: "cluster-api-azure/cluster-api-azure-controller"}, gcp: {ns: "capg-system", image: "cluster-api-gcp/cluster-api-gcp-controller"}} if Infra[n].enabled {
		"provider-infrastructure-\(n)": #Provider & {
			kind: "InfrastructureProvider", name: n, namespace: p.ns, version: Infra[n].version, image: p.image
			if Infra[n].configSecret != _|_ {configSecret: Infra[n].configSecret}
		}
	}
	if parameter.extraProviders != _|_ for p in parameter.extraProviders {
		let Kind = {
			infrastructure:   "InfrastructureProvider"
			bootstrap:        "BootstrapProvider"
			controlPlane:     "ControlPlaneProvider"
			addon:            "AddonProvider"
			ipam:             "IPAMProvider"
			runtimeExtension: "RuntimeExtensionProvider"
		}[p.type]
		"provider-\(p.type)-\(p.name)": #Provider & {
			kind: Kind, name: p.name, version: p.version
			namespace: [if p.namespace != _|_ {p.namespace}, "\(p.name)-system"][0]
			if p.configSecret != _|_ {configSecret: p.configSecret}
			if p.fetchURL != _|_ {fetchURL: p.fetchURL}
		}
	}
}

// The providers' namespaces and the Clusters' own, made ahead of the providers: KubeVela's dry run refuses an object
// whose namespace the same component makes.
_namespaces: {
	name: "cluster-api-namespaces"
	type: "k8s-objects"
	properties: objects: [for n in [_clusters, if parameter.chartInstall for _, p in _providers {p.namespace}] {
		apiVersion: "v1"
		kind:       "Namespace"
		metadata: name: n
	}]
}

// Each provider is a component of its own, after the operator, whose CRDs bring its kind, and the namespaces. A
// provider kept on disable sits in the root ResourceTracker, and KubeVela's deploy skips a healthy component whose
// every object the trackers already hold, so each carries a ConfigMap of the revision's own: a changed provider is
// then applied.
_providerComponents: [for k, p in _providers {
	name: k
	type: "k8s-objects"
	dependsOn: ["cluster-api-operator", _namespaces.name]
	properties: {
		objects: [p.object, {
			apiVersion: "v1"
			kind:       "ConfigMap"
			metadata: {name: "cluster-api-addon-\(k)", namespace: p.namespace}
			data: {provider: "\(p.kind)/\(p.name)", version: p.version}
		}]
		kstatus: {enabled: true, strict: true}
	}
}]

// The operator's own pods. Each parameter becomes a default, so the same key in parameter.values wins.
_install: {
	crdNames: [for n in ["addon", "bootstrap", "controlplane", "core", "infrastructure", "ipam", "runtimeextension"] {"\(n)providers.operator.cluster.x-k8s.io"}]
	name:      "cluster-api-operator"
	namespace: "capi-operator-system"
	chart: {
		source:  "cluster-api-operator"
		repoURL: "https://kubernetes-sigs.github.io/cluster-api-operator"
		version: parameter.version
		// 0.30 is the first to run Cluster API 1.14, and the providers are written for its v1alpha2 API.
		minVersion: "0.30.0"
		majors: [0]
	}
	values: {
		replicaCount: *parameter.replicas | _
		if parameter.resources != _|_ {resources: manager: *parameter.resources | _}
		if parameter.nodeSelector != _|_ {nodeSelector: *parameter.nodeSelector | _}
		if parameter.tolerations != _|_ {tolerations: *parameter.tolerations | _}
		if parameter.affinity != _|_ {affinity: *parameter.affinity | _}
		if _registry != "" {image: manager: repository: *"\(_registry)/capi-operator/cluster-api-operator" | _}
	}
	topologies: [_topology]
	// The guard first; then the operator, the namespaces and the providers, in one step so the providers can wait on
	// the operator.
	if !_migrate.run {
		deploySteps: [for s in _migrate.guardSteps {s}, {
			name: "deploy"
			type: "deploy"
			properties: policies: [_topology, "cluster-api-install"]
		}]
	}
	// The verify Job then waits for the operator to report each provider Ready.
	ready: after: [for s in _migrate.verifySteps {s}]
}

_migrate: {
	topology: _topology
	// No earlier version of this addon exists, so no upgrade migrates anything.
	from: major: 0
	access: []
	// existing-install reads Cluster API's core controller by name, and lists the operator's core providers.
	guard: {
		access: [
			{apiGroups: ["apps"], resources: ["deployments"], resourceNames: ["capi-controller-manager"], verbs: ["get"]},
			{apiGroups: ["operator.cluster.x-k8s.io"], resources: ["coreproviders"], verbs: ["list"]},
		]
		context: {}
	}
	// providers-ready reads each provider the parameters turn on, by name.
	verify: {
		access: [{
			apiGroups: ["operator.cluster.x-k8s.io"]
			resources: [for k in ["addon", "bootstrap", "controlplane", "core", "infrastructure", "ipam", "runtimeextension"] {"\(k)providers"}]
			verbs: ["get"]
		}]
		context: providers: [for _, p in _providers {kind: p.kind, namespace: p.namespace, name: p.name}]
	}
}

// What disabling leaves: always the Clusters' namespace, and by default every provider and the namespaces, so a
// Cluster made by hand keeps its controllers, which the providers own. The operator goes: it only installs them.
_providerKinds: ["CoreProvider", "BootstrapProvider", "ControlPlaneProvider", "InfrastructureProvider", "AddonProvider", "IPAMProvider", "RuntimeExtensionProvider"]

output: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	spec: {
		components: [
			if parameter.chartInstall for c in _install.components {c},
			_namespaces,
			if parameter.chartInstall for c in _providerComponents {c},
			for c in _migrate.components {c},
		]
		policies: [
			for p in _install.policies {p},
			for p in _migrate.policies {p},
			{
				// The hub alone: registering a workload cluster reads its admin kubeconfig, which must not leave the hub.
				type: "topology"
				name: _topology
				properties: clusters: ["local"]
			},
			if parameter.chartInstall {
				type: "override"
				name: "cluster-api-install"
				properties: selector: [for c in _install.components {c.name}, _namespaces.name, for c in _providerComponents {c.name}]
			},
			{
				// Providers go before the operator, so it removes what each installed while it still runs.
				type: "garbage-collect"
				name: "cluster-api-keep"
				properties: {
					order: "dependency"
					rules: [{
						selector: {componentNames: [_namespaces.name], resourceTypes: ["Namespace"], resourceNames: [_clusters]}
						strategy: "never"
					}, if !parameter.removeProvidersOnDisable {
						selector: {componentNames: [_namespaces.name, for c in _providerComponents {c.name}], resourceTypes: ["Namespace", for k in _providerKinds {k}]}
						strategy: "never"
					}]
				}
			},
			{
				// What an earlier disable kept is owned by no Application, and KubeVela applies over such an object only
				// when told to.
				type: "take-over"
				name: "cluster-api-take-over"
				properties: rules: [{
					selector: {componentNames: [_namespaces.name, for c in _providerComponents {c.name}], resourceTypes: ["Namespace", for k in _providerKinds {k}]}
				}]
			},
		]
	}
}
