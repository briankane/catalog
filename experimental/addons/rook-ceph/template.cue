package main

import (
	"regexp"
	"strings"
)

// Rook's operator and Ceph CSI drivers, as Rook documents them since 1.20: the rook-ceph chart (the operator, the
// ceph-csi-operator subchart and every CRD), then the ceph-csi-drivers chart installed with Rook's own values. The
// Ceph cluster itself, its pools, filesystems and object stores are the crate's components, in Applications of their
// own, so disabling is refused while any of them exists.
//
//   guard ◄ rook-ceph-namespace ◄ rook-ceph ◄ ceph-csi-drivers ◄ rook-ceph-in-use-guard ◄ rook-ceph-in-use
//                                                   ▲ verify (the drivers' pods ready)
//
// Disabling deletes rook-ceph-in-use first, which an admission policy refuses while any Ceph custom resource in
// rook-ceph, or any volume of Rook's drivers, exists: the operator is what finalizes them.

_topology: "deploy-rook-ceph"

// Rook's operator namespace, which its values and every StorageClass's clusterID name: this line runs one Ceph cluster,
// in it.
_namespace: "rook-ceph"

_registry: [if parameter.imageRegistry != _|_ {strings.TrimSuffix(parameter.imageRegistry, "/")}, ""][0]

// The ceph-csi-drivers chart Rook tests each minor with, as Rook's upgrade guide pairs them.
_driversFor: {"21": "1.1.1"}
_minor: [if parameter.version =~ "1\\.[0-9]+" {regexp.FindSubmatch("1\\.([0-9]+)", parameter.version)[1]}, ""][0]

// Addon templates take no errs, so a refusal is a conflict whose path is the message.
_problems: [
	if parameter.chartInstall if _driversFor[_minor] == _|_ {
		"version \(parameter.version) is not a Rook 1.21 release: this addon pairs the ceph-csi-drivers chart with Rook 1.21 alone. A later minor comes with a later addon"
	},
	if !parameter.drivers.rbd && !parameter.drivers.cephfs && !parameter.drivers.nfs {
		"drivers turns every CSI driver off, so nothing could mount a volume: leave rbd or cephfs on"
	},
]
if len(_problems) > 0 {
	_refuse: "\(_problems[0])": true & false
}

let Snapshots = [if parameter.snapshots {"volumeSnapshot"}, "none"][0]
let Tolerations = [if parameter.nodePluginTolerations != _|_ {parameter.nodePluginTolerations}, []][0]

_install: {
	crdNames: [
		for n in ["cephconnections", "clientprofiles", "clientprofilemappings", "clientprofilereplications", "drivers", "operatorconfigs"] {"\(n).csi.ceph.io"},
		for n in ["cephblockpoolradosnamespaces", "cephblockpools", "cephbucketnotifications", "cephbuckettopics", "cephclients", "cephclusters", "cephcosidrivers", "cephfilesystemmirrors", "cephfilesystems", "cephfilesystemsubvolumegroups", "cephnfses", "cephnvmeofgateways", "cephobjectrealms", "cephobjectstoreaccounts", "cephobjectstores", "cephobjectstoreusers", "cephobjectzonegroups", "cephobjectzones", "cephrbdmirrors"] {"\(n).ceph.rook.io"},
		"objectbucketclaims.objectbucket.io",
		"objectbuckets.objectbucket.io",
	]
	name:      "rook-ceph"
	namespace: _namespace
	chart: {
		source:  "rook-ceph"
		repoURL: "https://charts.rook.io/release"
		version: parameter.version
		// 1.21 is the first Rook whose CSI drivers this addon pairs.
		minVersion: "v1.21.0"
		majors: [1]
	}
	// The namespace, labelled for Rook's privileged pods, comes first.
	chartsAfter: [_ns.name]
	charts: [{
		name: "rook-ceph"
		// The operator and the CSI operator, each a Deployment the drivers chart's resources need.
		health: [
			{resource: {kind: "Deployment", name: "rook-ceph-operator"}, condition: type: "Available"},
			{resource: {kind: "Deployment", name: "ceph-csi-controller-manager"}, condition: type: "Available"},
		]
		values: {
			crds: enabled: true
			csi: {
				installCsiOperator:         true
				createCsiOperatorResources: true
			}
			allowLoopDevices:      *parameter.allowLoopDevices | _
			enableDiscoveryDaemon: *parameter.discoveryDaemon | _
			monitoring: enabled:   *parameter.monitoring | _
			if parameter.resources != _|_ {resources: *parameter.resources | _}
			if parameter.nodeSelector != _|_ {nodeSelector: *parameter.nodeSelector | _}
			if parameter.tolerations != _|_ {tolerations: *parameter.tolerations | _}
			if parameter.priorityClassName != _|_ {priorityClassName: *parameter.priorityClassName | _}
			if parameter.imagePullSecrets != _|_ {imagePullSecrets: *[for n in parameter.imagePullSecrets {name: n}] | _}
			if _registry != "" {
				image: repository: *"\(_registry)/rook/ceph" | _
				"ceph-csi-operator": controllerManager: manager: image: repository: *"\(_registry)/cephcsi/ceph-csi-operator" | _
			}
		}
	}, {
		name:    "ceph-csi-drivers"
		after:   ["rook-ceph"]
		repoURL: "https://ceph.github.io/ceph-csi-operator"
		version: [if _driversFor[_minor] != _|_ {_driversFor[_minor]}, "1.1.1"][0]
		// Rook's values for the drivers chart at v1.21.5 (deploy/charts/ceph-csi-drivers/values.yaml): driver names
		// prefixed with the operator's namespace, and the image set its chart writes. On the chart's own defaults the
		// drivers fail.
		values: {
			operatorConfig: {
				namespace: _namespace
				driverSpecDefaults: {
					imageSet: name: "rook-csi-operator-image-set-configmap"
					nodePlugin: priorityClassName:       *"system-node-critical" | _
					controllerPlugin: priorityClassName: *"system-cluster-critical" | _
				}
			}
			drivers: {
				rbd: {
					enabled: *parameter.drivers.rbd | _
					name:    "\(_namespace).rbd.csi.ceph.com"
					snapshotPolicy: *Snapshots | _
					nodePlugin: tolerations: *Tolerations | _
				}
				cephfs: {
					enabled: *parameter.drivers.cephfs | _
					name:    "\(_namespace).cephfs.csi.ceph.com"
					snapshotPolicy: *Snapshots | _
					nodePlugin: tolerations: *Tolerations | _
				}
				nfs: {
					enabled: *parameter.drivers.nfs | _
					name:    "\(_namespace).nfs.csi.ceph.com"
					nodePlugin: tolerations: *Tolerations | _
				}
				nvmeof: {
					enabled: false
					name:    "\(_namespace).nvmeof.csi.ceph.com"
				}
			}
		}
	}]
	topologies: [_topology]
	// The guard first; then the namespace, the charts and the in-use guard, in one step.
	if !_migrate.run {
		deploySteps: [for s in _migrate.guardSteps {s}, {
			name: "deploy"
			type: "deploy"
			properties: policies: [_topology, "rook-ceph-install"]
		}]
	}
	// The verify Job then waits for every driver the parameters turn on to have its pods ready.
	ready: after: [for s in _migrate.verifySteps {s}]
}

// The operator's namespace. Rook's OSDs and CSI node plugins run privileged, so Pod Security must allow it. Kept on
// disable, with the mon keys and the cluster's identity Rook leaves in it.
_ns: {
	name: "rook-ceph-namespace"
	type: "k8s-objects"
	properties: objects: [{
		apiVersion: "v1"
		kind:       "Namespace"
		metadata: {
			name: _namespace
			labels: {
				"pod-security.kubernetes.io/enforce": "privileged"
				"pod-security.kubernetes.io/audit":   "privileged"
				"pod-security.kubernetes.io/warn":    "privileged"
			}
		}
	}]
}

_migrate: {
	topology: _topology
	// No earlier version of this addon exists, so no upgrade migrates anything.
	from: major: 0
	access: []
	// existing-install lists Deployments in every namespace, for a Rook operator under any name.
	guard: {
		access: [{apiGroups: ["apps"], resources: ["deployments"], verbs: ["list"]}]
		context: operatorNamespace: _namespace
	}
	// csi-ready reads each driver the parameters turn on, and the Deployments and DaemonSets the CSI operator makes
	// for it, by name.
	verify: {
		let D = [for k in ["rbd", "cephfs", "nfs"] if parameter.drivers[k] {"\(_namespace).\(k).csi.ceph.com"}]
		access: [
			{apiGroups: ["csi.ceph.io"], resources: ["drivers"], resourceNames: D, verbs: ["get"]},
			{apiGroups: ["apps"], resources: ["deployments"], resourceNames: [for d in D {"\(d)-ctrlplugin"}], verbs: ["get"]},
			{apiGroups: ["apps"], resources: ["daemonsets"], resourceNames: [for d in D {"\(d)-nodeplugin"}], verbs: ["get"]},
		]
		context: {operatorNamespace: _namespace, drivers: D}
	}
	deploy: [_ns.name, for c in _install.components {c.name}, for c in _inUse {c.name}]
}

// _inUse refuses the disable while Ceph holds data: an admission policy over deleting its marker ConfigMap, one per
// kind, with every object of that kind as a parameter, so it fails once per object found and passes when there are
// none. KubeVela deletes the marker first, and nothing it depends on until the marker is gone.
_guardName: "rook-ceph-in-use"
_guarded: [
	{kind: "CephCluster", plural: "cephclusters"},
	{kind: "CephBlockPool", plural: "cephblockpools"},
	{kind: "CephFilesystem", plural: "cephfilesystems"},
	{kind: "CephObjectStore", plural: "cephobjectstores"},
	{kind: "CephObjectStoreUser", plural: "cephobjectstoreusers"},
]
#Policy: {
	name: string
	param: {...}
	paramRef: {...}
	expression: string
	message:    string
	objects: [{
		apiVersion: "admissionregistration.k8s.io/v1"
		kind:       "ValidatingAdmissionPolicy"
		metadata: "name": name
		spec: {
			failurePolicy: "Fail"
			paramKind:     param
			matchConstraints: resourceRules: [{
				apiGroups: [""]
				apiVersions: ["v1"]
				resources: ["configmaps"]
				operations: ["DELETE"]
				resourceNames: [_guardName]
			}]
			validations: [{"expression": expression, messageExpression: message}]
		}
	}, {
		apiVersion: "admissionregistration.k8s.io/v1"
		kind:       "ValidatingAdmissionPolicyBinding"
		metadata: "name": name
		spec: {
			policyName: name
			validationActions: ["Deny"]
			"paramRef": paramRef
			matchResources: namespaceSelector: matchLabels: "kubernetes.io/metadata.name": _namespace
		}
	}]
}
// Why goes inside a CEL string in single quotes, so it holds none itself.
let Why = "the rook-ceph addon is still needed: only its operator finalizes the Ceph objects, and only its drivers unmount Ceph volumes. Delete the Ceph components and every volume on Ceph first, then disable again"
_policies: [for g in _guarded {
	#Policy & {
		name: "\(_guardName)-\(g.plural)"
		param: {apiVersion: "ceph.rook.io/v1", kind: g.kind}
		paramRef: {namespace: _namespace, selector: {}, parameterNotFoundAction: "Allow"}
		expression: "false"
		message:    "'\(g.kind) \(_namespace)/' + params.metadata.name + ' exists: \(Why)'"
	}
}, #Policy & {
	name: "\(_guardName)-persistentvolumes"
	param: {apiVersion: "v1", kind: "PersistentVolume"}
	paramRef: {selector: {}, parameterNotFoundAction: "Allow"}
	expression: "!(has(params.spec.csi) && params.spec.csi.driver.startsWith('\(_namespace).'))"
	message:    "'PersistentVolume ' + params.metadata.name + ' is on Ceph (' + params.spec.csi.driver + '): \(Why)'"
}]
_inUse: [if parameter.chartInstall {
	name: "\(_guardName)-guard"
	type: "k8s-objects"
	dependsOn: [for c in _install.components {c.name}]
	properties: objects: [for p in _policies for o in p.objects {o}]
}, if parameter.chartInstall {
	name: _guardName
	type: "k8s-objects"
	dependsOn: ["\(_guardName)-guard", for c in _install.components {c.name}]
	properties: objects: [{
		apiVersion: "v1"
		kind:       "ConfigMap"
		metadata: {name: _guardName, namespace: _namespace}
		data: reason: "Deleting this ConfigMap is refused while Ceph objects or Ceph volumes exist: the rook-ceph addon's disable deletes it before the operator and the drivers"
	}]
}]

output: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	spec: {
		components: [
			if parameter.chartInstall {_ns},
			for c in _install.components {c},
			for c in _inUse {c},
			for c in _migrate.components {c},
		]
		policies: [
			for p in _install.policies {p},
			for p in _migrate.policies {p},
			{
				type: "topology"
				name: _topology
				properties: {
					if parameter.clusters != _|_ {clusters: parameter.clusters}
					if parameter.clusters == _|_ {clusters: ["local"]}
				}
			},
			if parameter.chartInstall {
				type: "override"
				name: "rook-ceph-install"
				properties: selector: [_ns.name, for c in _install.components {c.name}, for c in _inUse {c.name}]
			},
			if parameter.chartInstall {
				// The namespace stays on disable, with what Rook keeps in it to bring a cluster back.
				type: "garbage-collect"
				name: "rook-ceph-keep"
				properties: {
					order: "dependency"
					rules: [{
						selector: {componentNames: [_ns.name], resourceTypes: ["Namespace"]}
						strategy: "never"
					}]
				}
			},
			if parameter.chartInstall {
				// What an earlier disable kept is owned by no Application, and KubeVela applies over such an object only
				// when told to.
				type: "take-over"
				name: "rook-ceph-take-over"
				properties: rules: [{selector: {componentNames: [_ns.name], resourceTypes: ["Namespace"]}}]
			},
		]
	}
}
