package main

import "strings"

// The piraeus snapshot-controller chart: the VolumeSnapshot CRDs and one snapshot controller for the cluster, which
// every CSI driver's snapshotter sidecar relies on. A cluster must run one controller, so the guard refuses where
// another already does.
//
//   guard ◄ snapshot-controller (chart) ◄ snapshot-controller-in-use-guard ◄ snapshot-controller-in-use
//
// Disabling deletes snapshot-controller-in-use first, which an admission policy refuses while any
// VolumeSnapshotContent exists: the controller is what clears their finalizers, so the chart stays until they are gone.

_topology: "deploy-snapshot-controller"

_registry: [if parameter.imageRegistry != _|_ {strings.TrimSuffix(parameter.imageRegistry, "/")}, ""][0]

// Addon templates take no errs, so a refusal is a conflict whose path is the message.
_problems: [
	if parameter.highAvailability if parameter.replicas < 2 {
		"highAvailability needs replicas 2 or more: a disruption budget over one controller blocks every node drain"
	},
]
if len(_problems) > 0 {
	_refuse: "\(_problems[0])": true & false
}

_install: {
	crdNames: [
		"volumesnapshotclasses.snapshot.storage.k8s.io",
		"volumesnapshots.snapshot.storage.k8s.io",
		"volumesnapshotcontents.snapshot.storage.k8s.io",
		"volumegroupsnapshotclasses.groupsnapshot.storage.k8s.io",
		"volumegroupsnapshotcontents.groupsnapshot.storage.k8s.io",
		"volumegroupsnapshots.groupsnapshot.storage.k8s.io",
	]
	name:      "snapshot-controller"
	namespace: parameter.namespace
	chart: {
		source:  "snapshot-controller"
		repoURL: "https://piraeus.io/helm-charts"
		version: parameter.version
		// 5.x runs external-snapshotter 8, whose v1 snapshot APIs every current CSI driver uses.
		minVersion: "5.0.0"
		majors: [5]
	}
	// Each parameter becomes a default, so the same key in parameter.values wins.
	values: {
		installCRDs: *true | _
		// The chart's own keep annotation, so Helm leaves the CRDs, and every snapshot in them, on uninstall.
		keepCRDs: *true | _
		controller: {
			replicaCount: *parameter.replicas | _
			if parameter.highAvailability {pdb: *{minAvailable: 1} | _}
			serviceMonitor: create: *parameter.monitoring | _
			if _registry != "" {image: repository: *"\(_registry)/sig-storage/snapshot-controller" | _}
			if parameter.imagePullSecrets != _|_ {imagePullSecrets: *[for n in parameter.imagePullSecrets {name: n}] | _}
			if parameter.resources != _|_ {resources: *parameter.resources | _}
			if parameter.nodeSelector != _|_ {nodeSelector: *parameter.nodeSelector | _}
			if parameter.tolerations != _|_ {tolerations: *parameter.tolerations | _}
			if parameter.affinity != _|_ {affinity: *parameter.affinity | _}
			if parameter.priorityClassName != _|_ {priorityClassName: *parameter.priorityClassName | _}
		}
	}
	topologies: [_topology]
}

// The guard goes first on every install.
if !_migrate.run {
	_install: deploySteps: [for s in _migrate.guardSteps {s}, {
		name: "deploy"
		type: "deploy"
		properties: policies: ["snapshot-controller-components", _topology]
	}]
}

_migrate: {
	topology: _topology
	// No earlier version of this addon exists, so no upgrade migrates anything.
	from: major: 0
	access: []
	// existing-controller lists Deployments in every namespace, for one running a snapshot controller.
	guard: {
		access: [{apiGroups: ["apps"], resources: ["deployments"], verbs: ["list"]}]
		context: {controllerNamespace: parameter.namespace, controllerName: "snapshot-controller"}
	}
	deploy: [for c in _install.components {c.name}, for c in _inUse {c.name}]
}

// _inUse refuses the disable while a snapshot exists: an admission policy over deleting its marker ConfigMap, with
// every VolumeSnapshotContent as a parameter, so the policy fails once per content found and passes when there are
// none. KubeVela deletes the marker first, and nothing it depends on until the marker is gone.
_guardName: "snapshot-controller-in-use"
_inUse: [if parameter.chartInstall {
	name: "\(_guardName)-guard"
	type: "k8s-objects"
	dependsOn: [for c in _install.components {c.name}]
	properties: objects: [{
		apiVersion: "admissionregistration.k8s.io/v1"
		kind:       "ValidatingAdmissionPolicy"
		metadata: name: _guardName
		spec: {
			failurePolicy: "Fail"
			paramKind: {apiVersion: "snapshot.storage.k8s.io/v1", kind: "VolumeSnapshotContent"}
			matchConstraints: resourceRules: [{
				apiGroups: [""]
				apiVersions: ["v1"]
				resources: ["configmaps"]
				operations: ["DELETE"]
				resourceNames: [_guardName]
			}]
			validations: [{
				expression:        "false"
				messageExpression: "'the snapshot-controller addon is still needed: VolumeSnapshotContent ' + params.metadata.name + ' exists, and only the snapshot controller clears its finalizer. Delete the VolumeSnapshots first (kubectl get volumesnapshotcontents), then disable again'"
			}]
		}
	}, {
		apiVersion: "admissionregistration.k8s.io/v1"
		kind:       "ValidatingAdmissionPolicyBinding"
		metadata: name: _guardName
		spec: {
			policyName: _guardName
			validationActions: ["Deny"]
			paramRef: {selector: {}, parameterNotFoundAction: "Allow"}
			matchResources: namespaceSelector: matchLabels: "kubernetes.io/metadata.name": parameter.namespace
		}
	}]
}, if parameter.chartInstall {
	name: _guardName
	type: "k8s-objects"
	dependsOn: ["\(_guardName)-guard", for c in _install.components {c.name}]
	properties: objects: [{
		apiVersion: "v1"
		kind:       "ConfigMap"
		metadata: {name: _guardName, namespace: parameter.namespace}
		data: reason: "Deleting this ConfigMap is refused while any VolumeSnapshotContent exists: the snapshot-controller addon's disable deletes it before the controller"
	}]
}]

output: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	spec: {
		components: [for c in _install.components {c}, for c in _inUse {c}, for c in _migrate.components {c}]
		if _migrate.run {
			workflow: steps: _migrate.steps
		}
		policies: [for p in _install.policies {p}, for p in _migrate.policies {p}, {
			type: "topology"
			name: _topology
			properties: {
				if parameter.clusters != _|_ {clusters: parameter.clusters}
				if parameter.clusters == _|_ {clusters: ["local"]}
			}
		}, if parameter.chartInstall && !_migrate.run {
			type: "override"
			name: "snapshot-controller-components"
			properties: selector: [for c in _install.components {c.name}, for c in _inUse {c.name}]
		}, if parameter.chartInstall {
			// The marker goes before the policy guarding it and the chart, and each waits for the one before it to go.
			type: "garbage-collect"
			name: "snapshot-controller-gc-order"
			properties: order: "dependency"
		}]
	}
}
