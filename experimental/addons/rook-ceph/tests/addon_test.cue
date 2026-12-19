import "vela/test"

_a: addon: ".."

// Rook's values for the drivers chart at v1.21.5, which every install starts from.
_rookDrivers: {
	operatorConfig: {
		namespace: "rook-ceph"
		driverSpecDefaults: {
			imageSet: name:                      "rook-csi-operator-image-set-configmap"
			nodePlugin: priorityClassName:       "system-node-critical"
			controllerPlugin: priorityClassName: "system-cluster-critical"
		}
	}
	drivers: {
		rbd: {enabled: true, name: "rook-ceph.rbd.csi.ceph.com"}
		cephfs: {enabled: true, name: "rook-ceph.cephfs.csi.ceph.com"}
		nfs: {enabled: false, name: "rook-ceph.nfs.csi.ceph.com"}
		nvmeof: {enabled: false, name: "rook-ceph.nvmeof.csi.ceph.com"} @exact()
	}
}

// --- the charts ---

"installs the operator chart, then the drivers chart with Rook's values, in rook-ceph": test.#AddonRender & _a & {
	expect: components: {
		"rook-ceph": {
			dependsOn: ["rook-ceph-namespace"]
			properties: {
				chart: {source: "rook-ceph", repoURL: "https://charts.rook.io/release", version: "v1.21.5"}
				release: {name: "rook-ceph", namespace: "rook-ceph"}
				values: {
					crds: enabled: true
					csi: {installCsiOperator: true, createCsiOperatorResources: true} @exact()
					allowLoopDevices:      false
					enableDiscoveryDaemon: false
					monitoring: enabled: false
					resources?:           _|_
					nodeSelector?:        _|_
					tolerations?:         _|_
					priorityClassName?:   _|_
					imagePullSecrets?:    _|_
					image?:               _|_
					"ceph-csi-operator"?: _|_
				} @exact()
				healthStatus: [
					{resource: {kind: "Deployment", name: "rook-ceph-operator"}, condition: type: "Available"},
					{resource: {kind: "Deployment", name: "ceph-csi-controller-manager"}, condition: type: "Available"},
				] @exact()
			}
		}
		"ceph-csi-drivers": {
			dependsOn: ["rook-ceph"]
			properties: {
				chart: {source: "ceph-csi-drivers", repoURL: "https://ceph.github.io/ceph-csi-operator", version: "1.1.1"}
				release: {name: "ceph-csi-drivers", namespace: "rook-ceph"}
				values: _rookDrivers
			}
		}
	}
}

"makes the namespace first, labelled for Rook's privileged pods": test.#AddonRender & _a & {
	expect: components: "rook-ceph-namespace": properties: {
		objects: [{
			apiVersion: "v1"
			kind:       "Namespace"
			metadata: {
				name: "rook-ceph"
				labels: {
					"pod-security.kubernetes.io/enforce": "privileged"
					"pod-security.kubernetes.io/audit":   "privileged"
					"pod-security.kubernetes.io/warn":    "privileged"
				} @exact()
			}
		}] @exact()
	}
}

"names every CRD the charts install, Rook's and the CSI operator's, for the owners check": test.#AddonRender & _a & {
	expect: application: spec: workflow: {
		steps: [{
			name: "install-owners"
			properties: {
				crdNames: [
					"cephconnections.csi.ceph.io", "clientprofiles.csi.ceph.io", "clientprofilemappings.csi.ceph.io",
					"clientprofilereplications.csi.ceph.io", "drivers.csi.ceph.io", "operatorconfigs.csi.ceph.io",
					"cephblockpoolradosnamespaces.ceph.rook.io", "cephblockpools.ceph.rook.io", "cephbucketnotifications.ceph.rook.io",
					"cephbuckettopics.ceph.rook.io", "cephclients.ceph.rook.io", "cephclusters.ceph.rook.io", "cephcosidrivers.ceph.rook.io",
					"cephfilesystemmirrors.ceph.rook.io", "cephfilesystems.ceph.rook.io", "cephfilesystemsubvolumegroups.ceph.rook.io",
					"cephnfses.ceph.rook.io", "cephnvmeofgateways.ceph.rook.io", "cephobjectrealms.ceph.rook.io",
					"cephobjectstoreaccounts.ceph.rook.io", "cephobjectstores.ceph.rook.io", "cephobjectstoreusers.ceph.rook.io",
					"cephobjectzonegroups.ceph.rook.io", "cephobjectzones.ceph.rook.io", "cephrbdmirrors.ceph.rook.io",
					"objectbucketclaims.objectbucket.io", "objectbuckets.objectbucket.io",
				] @exact()
			}
		}] @contains()
	}
}

"keeps every CRD of both charts on disable, and the namespace, deleting in dependency order": test.#AddonRender & _a & {
	expect: application: spec: {
		policies: [{
			type: "garbage-collect"
			name: "rook-ceph-keep-crds"
			properties: {
				order: "dependency"
				rules: [{selector: {componentNames: ["rook-ceph", "ceph-csi-drivers"], resourceTypes: ["CustomResourceDefinition"]}, strategy: "never"}] @exact()
			}
		}, {
			type: "garbage-collect"
			name: "rook-ceph-keep"
			properties: {
				order: "dependency"
				rules: [{selector: {componentNames: ["rook-ceph-namespace"], resourceTypes: ["Namespace"]}, strategy: "never"}] @exact()
			}
		}, {
			type: "take-over"
			name: "rook-ceph-take-over"
			properties: {
				rules: [{selector: {componentNames: ["rook-ceph-namespace"], resourceTypes: ["Namespace"]}}] @exact()
			}
		}] @contains()
	}
}

"stays on the hub by default": test.#AddonRender & _a & {
	expect: application: spec: {
		policies: [{type: "topology", name: "deploy-rook-ceph", properties: clusters: ["local"]}] @contains()
	}
}

"goes to the clusters named": test.#AddonRender & _a & {
	parameter: clusters: ["storage-1"]
	expect: application: spec: {
		policies: [{type: "topology", name: "deploy-rook-ceph", properties: clusters: ["storage-1"]}] @contains()
	}
}

"checks for another operator, deploys everything in one step, then waits for the drivers, then the crate": test.#AddonRender & _a & {
	expect: application: spec: workflow: {
		steps: [
			{name: "install-owners"},
			{name: "guard"},
			{name: "guard-clean-up"},
			{name: "deploy", properties: policies: ["deploy-rook-ceph", "rook-ceph-install"]},
			{name: "verify"},
			{name: "verify-clean-up"},
			{name: "crate-rook-ceph"},
		] @exact()
	}
	expect: application: spec: {
		policies: [{
			type: "override"
			name: "rook-ceph-install"
			properties: {
				selector: ["rook-ceph-namespace", "rook-ceph", "ceph-csi-drivers", "rook-ceph-in-use-guard", "rook-ceph-in-use"] @exact()
			}
		}] @contains()
	}
}

// --- parameters onto the charts ---

"turns the drivers on and off": test.#AddonRender & _a & {
	parameter: drivers: {rbd: false, cephfs: true, nfs: true}
	expect: components: "ceph-csi-drivers": properties: values: drivers: {
		rbd: enabled:    false
		cephfs: enabled: true
		nfs: enabled:    true
		nvmeof: enabled: false
	}
}

"refuses every driver off": test.#AddonRender & _a & {
	parameter: drivers: {rbd: false, cephfs: false}
	expect: error: =~"drivers turns every CSI driver off"
}

"turns the snapshotter on for rbd and cephfs by default, and installs the snapshot-controller addon first": test.#AddonRender & _a & {
	expect: {
		components: "ceph-csi-drivers": properties: values: drivers: {
			rbd: snapshotPolicy:    "volumeSnapshot"
			cephfs: snapshotPolicy: "volumeSnapshot"
			nfs: snapshotPolicy?:   _|_
		}
		plan: {
			scenarios: snapshots: true
			dependencies: [{name: "snapshot-controller", version: ">=1.0.0"}] @contains()
		}
	}
}

"snapshots off leaves the snapshotter out, and the snapshot-controller addon": test.#AddonRender & _a & {
	parameter: snapshots: false
	expect: {
		components: "ceph-csi-drivers": properties: values: drivers: rbd: snapshotPolicy: "none"
		plan: scenarios: snapshots: false
		plan: {
			dependencies: [{name: "snapshot-controller"}] @contains() @not()
		}
	}
}

"snapshotController existing keeps the snapshotter and drops the dependency": test.#AddonRender & _a & {
	parameter: snapshotController: "existing"
	expect: {
		components: "ceph-csi-drivers": properties: values: drivers: rbd: snapshotPolicy: "volumeSnapshot"
		plan: scenarios: snapshots: false
		plan: {
			dependencies: [{name: "snapshot-controller"}] @contains() @not()
		}
	}
}

"allows loop devices only when asked": test.#AddonRender & _a & {
	parameter: allowLoopDevices: true
	expect: components: "rook-ceph": properties: values: allowLoopDevices: true
}

"runs the discovery daemon only when asked": test.#AddonRender & _a & {
	parameter: discoveryDaemon: true
	expect: components: "rook-ceph": properties: values: enableDiscoveryDaemon: true
}

"turns on monitoring": test.#AddonRender & _a & {
	parameter: monitoring: true
	expect: components: "rook-ceph": properties: values: monitoring: enabled: true
}

"gives every driver's node plugin the tolerations": test.#AddonRender & _a & {
	parameter: nodePluginTolerations: [{key: "storage", operator: "Exists", effect: "NoSchedule"}]
	expect: components: "ceph-csi-drivers": properties: values: drivers: {
		rbd: nodePlugin: {
			tolerations: [{key: "storage", operator: "Exists", effect: "NoSchedule"}] @exact()
		}
		cephfs: nodePlugin: {
			tolerations: [{key: "storage", operator: "Exists", effect: "NoSchedule"}] @exact()
		}
		nfs: nodePlugin: {
			tolerations: [{key: "storage", operator: "Exists", effect: "NoSchedule"}] @exact()
		}
	}
}

"maps the Pods section onto the operator, and a registry onto both operators' images": test.#AddonRender & _a & {
	parameter: {
		resources: {requests: {cpu: "100m", memory: "256Mi"}, limits: memory: "1Gi"}
		nodeSelector: role: "infra"
		tolerations: [{key: "infra", operator: "Exists"}]
		priorityClassName: "system-cluster-critical"
		imageRegistry:     "registry.example.com/"
		imagePullSecrets: ["pull"]
	}
	expect: components: "rook-ceph": properties: values: {
		resources: {requests: {cpu: "100m", memory: "256Mi"}, limits: memory: "1Gi"}
		nodeSelector: {role: "infra"} @exact()
		tolerations: [{key: "infra", operator: "Exists"}] @exact()
		priorityClassName: "system-cluster-critical"
		imagePullSecrets: [{name: "pull"}] @exact()
		image: {repository: "registry.example.com/rook/ceph"} @exact()
		"ceph-csi-operator": controllerManager: manager: {
			image: {repository: "registry.example.com/cephcsi/ceph-csi-operator"} @exact()
		}
	}
}

"lets values, keyed by chart, win over what the parameters set": test.#AddonRender & _a & {
	parameter: {
		allowLoopDevices: true
		values: {
			"rook-ceph": allowLoopDevices: false
			"ceph-csi-drivers": drivers: rbd: snapshotPolicy: "volumeGroupSnapshot"
		}
	}
	expect: components: {
		"rook-ceph": properties: values: allowLoopDevices: false
		"ceph-csi-drivers": properties: values: drivers: rbd: snapshotPolicy: "volumeGroupSnapshot"
	}
}

"refuses values for a chart the addon doesn't install": test.#AddonRender & _a & {
	parameter: values: "rook-ceph-cluster": {}
	expect: error: =~"values is keyed by chart on this addon: rook-ceph-cluster"
}

// --- versions ---

"pairs the drivers chart with a version range in Rook 1.21": test.#AddonRender & _a & {
	parameter: version: "~v1.21.4"
	expect: components: {
		"rook-ceph": properties: chart: version:        "~v1.21.4"
		"ceph-csi-drivers": properties: chart: version: "1.1.1"
	}
}

"takes the version without its v too": test.#AddonRender & _a & {
	parameter: version: "1.21.5"
	expect: components: "ceph-csi-drivers": properties: chart: version: "1.1.1"
}

"refuses a Rook minor it has no drivers chart for": test.#AddonRender & _a & {
	parameter: version: "v1.22.0"
	expect: error:      =~"version v1.22.0 is not a Rook 1.21 release"
}

"refuses a version below 1.21": test.#AddonRender & _a & {
	parameter: version: "v1.20.11"
	expect: error:      =~"v1.20.11 is not a Rook 1.21 release|older than v1.21.0"
}

"refuses a range with no upper bound": test.#AddonRender & _a & {
	parameter: version: ">=v1.21.0"
	expect: error:      =~"has no upper bound"
}

// --- disable refused while Ceph holds data ---

"refuses disabling while Ceph objects or Ceph volumes exist, through policies over a marker ConfigMap": test.#AddonRender & _a & {
	expect: components: {
		"rook-ceph-in-use-guard": {
			dependsOn: ["rook-ceph", "ceph-csi-drivers"]
			properties: {
				objects: [
					{kind: "ValidatingAdmissionPolicy", metadata: name: "rook-ceph-in-use-cephclusters", spec: {
						failurePolicy: "Fail"
						paramKind: {apiVersion: "ceph.rook.io/v1", kind: "CephCluster"}
						matchConstraints: {
							resourceRules: [{apiGroups: [""], apiVersions: ["v1"], resources: ["configmaps"], operations: ["DELETE"], resourceNames: ["rook-ceph-in-use"]}] @exact()
						}
						validations: [{expression: "false", messageExpression: =~"^'CephCluster rook-ceph/' \\+ params.metadata.name \\+ ' exists: the rook-ceph addon is still needed"}] @exact()
					}},
					{kind: "ValidatingAdmissionPolicyBinding", metadata: name: "rook-ceph-in-use-cephclusters", spec: {
						policyName: "rook-ceph-in-use-cephclusters"
						validationActions: ["Deny"]
						paramRef: {namespace: "rook-ceph", selector: {}, parameterNotFoundAction: "Allow"} @exact()
						matchResources: namespaceSelector: {
							matchLabels: {"kubernetes.io/metadata.name": "rook-ceph"} @exact()
						}
					}},
					{metadata: name: "rook-ceph-in-use-cephblockpools", spec: paramKind: kind: "CephBlockPool"}, _,
					{metadata: name: "rook-ceph-in-use-cephfilesystems", spec: paramKind: kind: "CephFilesystem"}, _,
					{metadata: name: "rook-ceph-in-use-cephobjectstores", spec: paramKind: kind: "CephObjectStore"}, _,
					{metadata: name: "rook-ceph-in-use-cephobjectstoreusers", spec: paramKind: kind: "CephObjectStoreUser"}, _,
					{kind: "ValidatingAdmissionPolicy", metadata: name: "rook-ceph-in-use-persistentvolumes", spec: {
						paramKind: {apiVersion: "v1", kind: "PersistentVolume"}
						validations: [{expression: "!(has(params.spec.csi) && params.spec.csi.driver.startsWith('rook-ceph.'))"}]
					}},
					{kind: "ValidatingAdmissionPolicyBinding", spec: {
						paramRef: {selector: {}, parameterNotFoundAction: "Allow"} @exact()
					}},
				] @exact()
			}
		}
		"rook-ceph-in-use": {
			dependsOn: ["rook-ceph-in-use-guard", "rook-ceph", "ceph-csi-drivers"]
			properties: {
				objects: [{kind: "ConfigMap", metadata: {name: "rook-ceph-in-use", namespace: "rook-ceph"}}] @exact()
			}
		}
	}
}

// Each message is CEL: quoted strings joined by fields, so a quote inside the text breaks the policy.
_cel: {spec: validations: [{messageExpression: =~#"^'[^']*'( \+ [a-zA-Z.]+ \+ '[^']*')*$"#}]}

"writes every refusal as CEL strings with no quote inside them": test.#AddonRender & _a & {
	expect: components: "rook-ceph-in-use-guard": properties: objects: [_cel, _, _cel, _, _cel, _, _cel, _, _cel, _, _cel, _] @exact()
}

// --- other installers, and none ---

"installs with Flux, each chart from its own repository, the drivers after the operator": test.#AddonRender & _a & {
	parameter: installWith: "flux"
	expect: components: {
		"rook-ceph": properties: objects: [
			{kind: "HelmRepository", metadata: name: "rook-ceph", spec: url: "https://charts.rook.io/release"},
			{kind: "HelmRelease", spec: {releaseName: "rook-ceph", targetNamespace: "rook-ceph", chart: spec: {chart: "rook-ceph", version: "v1.21.5"}}},
		]
		"ceph-csi-drivers": properties: objects: [
			{kind: "HelmRepository", metadata: name: "ceph-csi-drivers", spec: url: "https://ceph.github.io/ceph-csi-operator"},
			{kind: "HelmRelease", spec: {dependsOn: [{name: "rook-ceph"}], chart: spec: {chart: "ceph-csi-drivers", version: "1.1.1", sourceRef: name: "ceph-csi-drivers"}, values: _rookDrivers}},
		]
	}
}

"installs with Argo CD, the drivers retrying until the operator's CRDs are there": test.#AddonRender & _a & {
	parameter: installWith: "argo"
	expect: components: {
		"rook-ceph": properties: objects: [{kind: "Application", spec: source: {repoURL: "https://charts.rook.io/release", chart: "rook-ceph", targetRevision: "v1.21.5"}}]
		"ceph-csi-drivers": properties: objects: [{kind: "Application", spec: {
			source: {repoURL: "https://ceph.github.io/ceph-csi-operator", chart: "ceph-csi-drivers", targetRevision: "1.1.1"}
			syncPolicy: retry: limit: -1
		}}]
	}
}

"installs the definitions alone with chartInstall false, without the namespace or the in-use guard": test.#AddonRender & _a & {
	parameter: chartInstall: false
	expect: components: {
		"rook-ceph"?:              _|_
		"ceph-csi-drivers"?:       _|_
		"rook-ceph-namespace"?:    _|_
		"rook-ceph-in-use-guard"?: _|_
		"rook-ceph-in-use"?:       _|_
		"crate-rook-ceph":         _
	}
	expect: plan: scenarios: snapshots: false
}
