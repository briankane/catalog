package main

import (
	"list"
	"regexp"
	"strconv"
	"strings"
)

_with: parameter.installWith

_registry: [if parameter.imageRegistry != _|_ {strings.TrimSuffix(parameter.imageRegistry, "/")}, "quay.io/open-cluster-management"][0]

// _hubValues install a hub with what OCM's own clusteradm init installs, less the placement debug server.
_hubValues: {
	replicaCount: *parameter.replicas | _
	images: registry: *_registry | _
	createBootstrapToken: *false | _
	createBootstrapSA:    *false | _
	// Helm merges maps, so the chart's PlacementDebugServer gate is switched off by name rather than left out.
	clusterManager: placementConfiguration: featureGates: *[{feature: "PlacementDebugServer", mode: "Disable"}] | _
}

_msaValues: {
	image: *"\(_registry)/managed-serviceaccount" | _
	replicas: *parameter.replicas | _
	// The bridge installs the agent on the clusters it registers, and nowhere else.
	agentInstallAll: *false | _
	hubDeployMode: *"Deployment" | _
}

_proxyValues: {
	registry:         *_registry | _
	proxyServerImage: *"\(_registry)/cluster-proxy" | _
	proxyAgentImage:  *"\(_registry)/cluster-proxy" | _
	replicas:         *parameter.replicas | _
	// Agents on the clusters the bridge registers, and nowhere else.
	installByPlacement: {placementName: *"kubevela-bridge" | _, placementNamespace: *parameter.namespace | _}
	// Only the tunnel to each cluster's API server: no service proxy, and none of its hub users and groups.
	enableServiceProxy:  *false | _
	enableImpersonation: *false | _
	userServer: enabled: *false | _
	networkPolicies: enabled: *false | _
}

_version: {
	_v: string
	out: [for x in strings.Split(_v, ".") {strconv.Atoi(x)}]
}
_atLeast: {
	_v: string
	_min: [int, int, int]
	let Given = _v
	let V = (_version & {_v: Given}).out
	out: V[0] > _min[0] || (V[0] == _min[0] && (V[1] > _min[1] || (V[1] == _min[1] && V[2] >= _min[2])))
}

// The token's lifetime in minutes.
_validity: {
	let M = regexp.FindSubmatch("^(([0-9]+)h)?(([0-9]+)m)?$", parameter.bridge.tokenValidity)
	out: [if M[2] != "" {strconv.Atoi(M[2]) * 60}, 0][0] + [if M[4] != "" {strconv.Atoi(M[4])}, 0][0]
}

_tenants: [if parameter.bridge.tenants != _|_ for t in parameter.bridge.tenants {t}]
_tenantNames: [for t in _tenants {t.name}]
_problems: [
	if parameter.chartInstall && !parameter.bridge.kubevelaAuthentication {
		"bridge.kubevelaAuthentication: the bridge needs KubeVela running with authentication.enabled=true, so each request reaches a cluster as its tenant: set it once KubeVela runs so"
	},
	if parameter.bridge.tokenValidity == "" || _validity.out < 10 || _validity.out > 24*60 {
		"bridge.tokenValidity \(parameter.bridge.tokenValidity) is outside 10m to 24h"
	},
	if !(_atLeast & {_v: parameter.hubVersion, _min: [1, 4, 0]}).out {"hubVersion \(parameter.hubVersion) is older than 1.4.0, the first OCM this addon supports"},
	if !(_atLeast & {_v: parameter.managedServiceAccountVersion, _min: [0, 12, 0]}).out {"managedServiceAccountVersion \(parameter.managedServiceAccountVersion) is older than 0.12.0, the first with the v1beta1 API the bridge uses"},
	for i, n in _tenantNames if list.Contains(list.Slice(_tenantNames, 0, i), n) {"bridge.tenants: \(n) is listed twice"},
	if list.Contains(_tenantNames, "kubevela") {"bridge.tenants: kubevela is the name KubeVela's own identity takes on the clusters: name the tenant something else"},
	for t in _tenants for ns in t.namespaces if ns =~ _protected {
		"bridge.tenants: \(t.name) can't be given \(ns), a namespace a cluster keeps for itself or OCM"
	},
	for t in _tenants if t.users == _|_ && t.groups == _|_ && t.serviceAccountNamespaces == _|_ {
		"bridge.tenants: \(t.name) names no users, groups or serviceAccountNamespaces, so nobody acts as it"
	},
]
if len(_problems) > 0 {
	_refuse: "\(_problems[0])": true & false
}

_install: {
	name:      "ocm"
	namespace: parameter.namespace
	chart: {
		source:     "cluster-proxy"
		repoURL:    "https://open-cluster-management.io/helm-charts"
		version:    parameter.version
		minVersion: "0.13.0"
	}
	crdNames: [
		"managedserviceaccounts.authentication.open-cluster-management.io",
		"managedproxyconfigurations.proxy.open-cluster-management.io",
		if parameter.hubInstall {"clustermanagers.operator.open-cluster-management.io"},
	]
	// The charts never install their crds/: the CRDs Job applies them, and keeps them up to date on an upgrade.
	crdJob: urls: [
		if parameter.hubInstall {"https://raw.githubusercontent.com/open-cluster-management-io/ocm/v\(parameter.hubVersion)/deploy/cluster-manager/chart/cluster-manager/crds/0000_01_operator.open-cluster-management.io_clustermanagers.crd.yaml"},
		"https://raw.githubusercontent.com/open-cluster-management-io/managed-serviceaccount/v\(parameter.managedServiceAccountVersion)/charts/managed-serviceaccount/crds/authentication.open-cluster-management.io_managedserviceaccounts.yaml",
		"https://raw.githubusercontent.com/open-cluster-management-io/cluster-proxy/v\(parameter.version)/charts/cluster-proxy/crds/managedproxyconfigurations.yaml",
	]
	charts: [
		if parameter.hubInstall {
			name: "cluster-manager"
			version: parameter.hubVersion
			values: _hubValues
			// The hub's own CRDs and controllers come up from the ClusterManager, which the next charts need.
			health: [{resource: {kind: "ClusterManager", name: "cluster-manager"}, condition: type: "Applied"}]
		},
		{
			name: "managed-serviceaccount"
			version: parameter.managedServiceAccountVersion
			values: _msaValues
			if parameter.hubInstall {after: ["cluster-manager"]}
		},
		{
			name: "cluster-proxy"
			values: _proxyValues
			if parameter.hubInstall {after: ["cluster-manager"]}
			// Its agents install where the bridge's Placement chooses.
			waitFor: ["ocm-bridge-placement"]
		},
	]
	topologies: ["ocm-hub"]
	deploySteps: [
		{name: "hub-check", type: "ocm-hub-check", properties: {hubInstall: parameter.hubInstall, namespace: parameter.namespace}},
		// An installed hub goes first, alone: the charts' ClusterManagementAddOns convert through its webhook, so they
		// render and apply only once it has rolled out.
		if parameter.hubInstall {name: "hub", type: "deploy", properties: policies: ["ocm-hub-components", "ocm-hub"]},
		if parameter.hubInstall {name: "hub-ready", type: "ocm-hub-ready"},
		{name: "deploy", type: "deploy", properties: policies: ["ocm-components", "ocm-hub"]},
	]
}

// The namespace the bridge's Placement and the proxy locks go in, ahead of the charts. It may be there already, made by
// another install of OCM's addons, so it is taken over or shared, and never deleted with the addon.
_namespace: {
	name: "ocm-namespace"
	type: "k8s-objects"
	properties: objects: [{apiVersion: "v1", kind: "Namespace", metadata: name: parameter.namespace}]
}

// The bridge's Placement chooses the clusters KubeVela registers; cluster-proxy's agents go to the same ones.
_placement: {
	name: "ocm-bridge-placement"
	type: "k8s-objects"
	dependsOn: ["ocm-namespace", if parameter.hubInstall {"cluster-manager"}]
	properties: objects: [
		for o in _decisionReader {o},
		for s in parameter.placement.clusterSets {
			apiVersion: "cluster.open-cluster-management.io/v1beta2"
			kind:       "ManagedClusterSetBinding"
			metadata: {name: s, namespace: parameter.namespace}
			spec: clusterSet: s
		},
		{
			apiVersion: "cluster.open-cluster-management.io/v1beta1"
			kind:       "Placement"
			metadata: {name: "kubevela-bridge", namespace: parameter.namespace}
			spec: {
				clusterSets: parameter.placement.clusterSets
				if parameter.placement.labels != _|_ {
					predicates: [{requiredClusterSelector: labelSelector: matchLabels: parameter.placement.labels}]
				}
			}
		},
	]
}

// Hub-side locks on cluster-proxy: only cluster-gateway reaches the proxy server's frontend, and the agents' hub
// identity may port-forward to it, never write pods.
_proxyLocks: {
	name: "ocm-proxy-locks"
	type: "k8s-objects"
	dependsOn: ["ocm-namespace"]
	properties: objects: [{
		apiVersion: "networking.k8s.io/v1"
		kind:       "NetworkPolicy"
		metadata: {name: "kubevela-proxy-server-frontend", namespace: parameter.namespace}
		spec: {
			podSelector: matchLabels: "proxy.open-cluster-management.io/component-name": "proxy-server"
			policyTypes: ["Ingress"]
			// The agents arrive by port-forward, through the kubelet, which no NetworkPolicy sees.
			ingress: [{
				from: [{
					namespaceSelector: matchLabels: "kubernetes.io/metadata.name": "vela-system"
					podSelector: matchLabels: "app.kubernetes.io/name": "vela-core-cluster-gateway"
				}]
				ports: [{protocol: "TCP", port: 8090}]
			}]
		}
	}, {
		apiVersion: "admissionregistration.k8s.io/v1"
		kind:       "ValidatingAdmissionPolicy"
		metadata: name: "kubevela-ocm-proxy-agents"
		spec: {
			failurePolicy: "Fail"
			matchConstraints: {
				namespaceSelector: matchLabels: "kubernetes.io/metadata.name": parameter.namespace
				resourceRules: [{apiGroups: [""], apiVersions: ["v1"], operations: ["CREATE", "UPDATE", "DELETE"], resources: ["pods", "pods/*"]}]
			}
			matchConditions: [{name: "agents", expression: "'open-cluster-management:cluster-proxy' in request.userInfo.groups"}]
			validations: [{
				expression: "false"
				message:    "cluster-proxy's agents may port-forward to the proxy server, and nothing more"
			}]
		}
	}, {
		apiVersion: "admissionregistration.k8s.io/v1"
		kind:       "ValidatingAdmissionPolicyBinding"
		metadata: name: "kubevela-ocm-proxy-agents"
		spec: {policyName: "kubevela-ocm-proxy-agents", validationActions: ["Deny"]}
	}]
}

_bridge: {
	name: "ocm-bridge"
	type: "k8s-objects"
	dependsOn: ["ocm-bridge-placement"]
	properties: objects: _bridgeObjects
}

_own: [if parameter.chartInstall for c in [_namespace, _placement, _proxyLocks, _bridge] {c}]

output: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	spec: {
		components: [for c in _install.components {c}, for c in _own {c}]
		policies: [
			for p in _install.policies {p},
			{type: "topology", name: "ocm-hub", properties: clusters: ["local"]},
			{type: "override", name: "ocm-components", properties: selector: [for c in output.spec.components {c.name}]},
			if parameter.hubInstall {
				type: "override"
				name: "ocm-hub-components"
				properties: selector: [for c in _install.components if strings.HasPrefix(c.name, "ocm-crds-") || c.name == "cluster-manager" {c.name}]
			},
			for p in [{type: "take-over", name: "ocm-namespace-take-over"}, {type: "shared-resource", name: "ocm-namespace-shared"}] if parameter.chartInstall {
				p
				properties: rules: [{selector: componentNames: ["ocm-namespace"]}]
			},
			// cluster-proxy's controller makes a ServiceAccount for the proxy server under the name of the chart's own, in
			// the same namespace, and rewrites it without KubeVela's labels: KubeVela takes it back on each deploy.
			if parameter.chartInstall && _with == "vela" {
				type: "take-over"
				name: "ocm-proxy-serviceaccount"
				properties: rules: [{selector: {componentNames: ["cluster-proxy"], resourceTypes: ["ServiceAccount"], resourceNames: ["cluster-proxy"]}}]
			},
			if parameter.chartInstall {
				type: "garbage-collect"
				name: "ocm-namespace-keep"
				properties: rules: [{selector: componentNames: ["ocm-namespace"], strategy: "never"}]
			},
		]
	}
}
