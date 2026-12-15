package main

import (
	"strconv"
	"strings"
)

_providers: *parameter.providers | {}
_registry: [if parameter.imageRegistry != _|_ {strings.TrimSuffix(parameter.imageRegistry, "/")}, ""][0]
_pullSecrets: [if parameter.imagePullSecrets != _|_ {[for n in parameter.imagePullSecrets {name: n}]}, []][0]

// Each provider chart's version must be exact, in the major this addon's values are written for, and no older than
// the first it was checked against.
_providerCharts: {
	openbao: {major: 0, floor: [0, 30, 0], what: "an OpenBao chart"}
	azure: {major: 1, floor: [1, 8, 0], what: "a 1.x chart at 1.8.0 or later"}
	aws: {major: 3, floor: [3, 0, 0], what: "a 3.x chart at 3.0.0 or later"}
}
_providerProblems: [for k, p in _providerCharts if _providers[k] != _|_ {
	let V = _providers[k].version
	let Exact = V =~ "^[0-9]+\\.[0-9]+\\.[0-9]+$"
	let N = [if Exact {[for x in strings.Split(V, ".") {strconv.Atoi(x)}]}, [0, 0, 0]][0]
	let Older = N[0] < p.floor[0] || (N[0] == p.floor[0] && (N[1] < p.floor[1] || (N[1] == p.floor[1] && N[2] < p.floor[2])))
	[
		if !Exact {"providers.\(k).version \(V) is not an exact version: each provider chart is pinned to one"},
		if Exact if k == "openbao" if N[0] != 0 || Older {"providers.\(k).version \(V) is older than 0.30.0, the oldest OpenBao chart this addon supports"},
		if Exact if k != "openbao" if N[0] != p.major || Older {"providers.\(k).version \(V) is not \(p.what), which this addon's values are for"},
		"",
	][0]
}]
_problems: [for p in _providerProblems if p != "" {p}]
if parameter.chartInstall if len(_problems) > 0 {
	_refuseProviders: "\(_problems[0])": true & false
}

// The driver's place on every node, which each provider takes too: a provider serves the driver on its own node.
_placement: {
	if parameter.nodeSelector != _|_ {nodeSelector: *parameter.nodeSelector | _}
	if parameter.affinity != _|_ {affinity: *parameter.affinity | _}
	if parameter.priorityClassName != _|_ {priorityClassName: *parameter.priorityClassName | _}
}
// The driver tolerates every taint; those providers whose charts tolerate none are given the same.
_tolerations: [if parameter.tolerations != _|_ {parameter.tolerations}, [{operator: "Exists"}]][0]

// The audiences each provider signs in with, for which the driver passes the pod a service account token.
_audiences: {
	azure: ["api://AzureADTokenExchange", "api://AKSIdentityBinding"]
	aws: ["sts.amazonaws.com", "pods.eks.amazonaws.com"]
}

_driver: {
	name: "secrets-store-csi-driver"
	values: {
		linux: {
			// The CRDs Job applies the CRDs, so the chart's own CRD hook Jobs never run.
			crds: enabled: *false | _
			kubeletRootDir: *parameter.kubeletRootDir | _
			if _registry != "" {
				image: repository:              *"\(_registry)/csi-secrets-store/driver" | _
				registrarImage: repository:     *"\(_registry)/sig-storage/csi-node-driver-registrar" | _
				livenessProbeImage: repository: *"\(_registry)/sig-storage/livenessprobe" | _
			}
			if parameter.resources != _|_ {driver: resources: *parameter.resources | _}
			if parameter.tolerations != _|_ {tolerations: *parameter.tolerations | _}
			_placement
		}
		rbac: install:          *true | _
		syncSecret: enabled:    *parameter.syncSecret | _
		enableSecretRotation:   *parameter.rotation | _
		if parameter.rotation {rotationPollInterval: *parameter.rotationInterval | _}
		tokenRequests: *[for k in ["azure", "aws"] if _providers[k] != _|_ for a in _audiences[k] {audience: a}] | _
		if len(_pullSecrets) > 0 {imagePullSecrets: *_pullSecrets | _}
	}
}

_openbao: {
	name:    "openbao-csi-provider"
	source:  "openbao"
	repoURL: "https://openbao.github.io/openbao-helm"
	version: _providers.openbao.version
	values: {
		// Names the DaemonSet openbao-csi-provider, as the openbao addon's own chart would.
		fullnameOverride: *"openbao" | _
		global: {
			externalBaoAddr: *_providers.openbao.address | _
			if len(_pullSecrets) > 0 {imagePullSecrets: *_pullSecrets | _}
		}
		server: {enabled: *false | _, serviceAccount: create: *false | _, authDelegator: enabled: *false | _}
		injector: enabled: *false | _
		csi: {
			enabled: *true | _
			daemonSet: kubeletRootDir: *parameter.kubeletRootDir | _
			pod: {
				if parameter.nodeSelector != _|_ {nodeSelector: *parameter.nodeSelector | _}
				tolerations: *_tolerations | _
				if parameter.affinity != _|_ {affinity: *parameter.affinity | _}
			}
			if parameter.priorityClassName != _|_ {priorityClassName: *parameter.priorityClassName | _}
			if _registry != "" {
				image: registry:        *_registry | _
				agent: image: registry: *_registry | _
			}
		}
	}
}

_azure: {
	name:    "csi-secrets-store-provider-azure"
	repoURL: "https://azure.github.io/secrets-store-csi-driver-provider-azure/charts"
	version: _providers.azure.version
	values: {
		"secrets-store-csi-driver": install: *false | _
		linux: {
			kubeletRootDir: *parameter.kubeletRootDir | _
			if parameter.tolerations != _|_ {tolerations: *parameter.tolerations | _}
			_placement
			if _registry != "" {image: repository: *"\(_registry)/oss/v2/azure/secrets-store/provider-azure" | _}
		}
		if len(_pullSecrets) > 0 {imagePullSecrets: *_pullSecrets | _}
	}
}

_aws: {
	name:    "secrets-store-csi-driver-provider-aws"
	repoURL: "https://aws.github.io/secrets-store-csi-driver-provider-aws"
	version: _providers.aws.version
	values: {
		"secrets-store-csi-driver": install: *false | _
		kubeletPath: *parameter.kubeletRootDir | _
		if _providers.aws.region != _|_ {awsRegion: *_providers.aws.region | _}
		tolerations: *_tolerations | _
		_placement
		if _registry != "" {image: repository: *"\(_registry)/aws-secrets-manager/secrets-store-csi-driver-provider-aws" | _}
		if len(_pullSecrets) > 0 {imagePullSecrets: *_pullSecrets | _}
	}
}

_install: {
	name:      "secrets-store-csi-driver"
	namespace: parameter.namespace
	chart: {
		source:  "secrets-store-csi-driver"
		repoURL: "https://kubernetes-sigs.github.io/secrets-store-csi-driver/charts"
		version: parameter.version
		// The first minor that rotates through the CSI driver's republish, with no rotation controller or its RBAC.
		minVersion: "1.6.0"
		majors: [1]
	}
	// The chart's crds/ never install: the CRDs Job applies them on every installer.
	keepCRDs: true
	crdJob: urls: [for p in ["secretproviderclasses", "secretproviderclasspodstatuses"] {
		"\(strings.TrimSuffix(parameter.crdsURL, "/"))/v\(parameter.version)/secrets-store.csi.x-k8s.io_\(p).yaml"
	}]
	crdNames: ["secretproviderclasses.secrets-store.csi.x-k8s.io", "secretproviderclasspodstatuses.secrets-store.csi.x-k8s.io"]
	// The driver, and a chart from its own repository for each provider: each serves the driver over a socket on
	// its node, so none waits for another.
	charts: [
		_driver,
		if _providers.openbao != _|_ {_openbao},
		if _providers.azure != _|_ {_azure},
		if _providers.aws != _|_ {_aws},
	]
}

_monitoring: {
	name: "secrets-store-csi-driver-metrics"
	type: "k8s-objects"
	dependsOn: [_install.name]
	properties: objects: [{
		apiVersion: "monitoring.coreos.com/v1"
		kind:       "PodMonitor"
		metadata: {name: "secrets-store-csi-driver", namespace: parameter.namespace}
		spec: {
			selector: matchLabels: app: "secrets-store-csi-driver"
			podMetricsEndpoints: [{port: "metrics"}]
		}
	}]
}

output: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	spec: {
		components: [
			for c in _install.components {c},
			if parameter.chartInstall if parameter.monitoring {_monitoring},
		]
		policies: [for p in _install.policies {p}, {
			// Every cluster, or those clusters names: a pod mounts secrets only where the driver runs.
			type: "topology"
			name: "deploy-secrets-store-csi-driver"
			properties: {
				if parameter.clusters != _|_ {clusters: parameter.clusters}
				if parameter.clusters == _|_ {clusterLabelSelector: {}}
			}
		}]
	}
}
