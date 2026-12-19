import "vela/test"

_a: addon: ".."

"installs the chart in kube-system with its CRDs kept, two replicas and nothing else set": test.#AddonRender & _a & {
	expect: components: "snapshot-controller": properties: {
		chart: {source: "snapshot-controller", repoURL: "https://piraeus.io/helm-charts", version: "5.4.1"}
		release: {name: "snapshot-controller", namespace: "kube-system"}
		values: {
			installCRDs: true
			keepCRDs:    true
			controller: {
				replicaCount: 2
				serviceMonitor: create: false
				pdb?:               _|_
				image?:             _|_
				imagePullSecrets?:  _|_
				resources?:         _|_
				nodeSelector?:      _|_
				tolerations?:       _|_
				affinity?:          _|_
				priorityClassName?: _|_
			} @exact()
		} @exact()
	}
}

"stays on the hub by default": test.#AddonRender & _a & {
	expect: application: spec: policies: [{type: "topology", name: "deploy-snapshot-controller", properties: clusters: ["local"]}] @contains()
}

"goes to the clusters named": test.#AddonRender & _a & {
	parameter: clusters: ["local", "spoke-1"]
	expect: application: spec: policies: [{type: "topology", name: "deploy-snapshot-controller", properties: clusters: ["local", "spoke-1"]}] @contains()
}

"names every CRD the chart installs, for the owners check": test.#AddonRender & _a & {
	expect: application: spec: workflow: steps: [{
		name: "install-owners"
		properties: crdNames: [
			"volumesnapshotclasses.snapshot.storage.k8s.io",
			"volumesnapshots.snapshot.storage.k8s.io",
			"volumesnapshotcontents.snapshot.storage.k8s.io",
			"volumegroupsnapshotclasses.groupsnapshot.storage.k8s.io",
			"volumegroupsnapshotcontents.groupsnapshot.storage.k8s.io",
			"volumegroupsnapshots.groupsnapshot.storage.k8s.io",
		] @exact()
	}] @contains()
}

"checks for another snapshot controller before anything else, then deploys": test.#AddonRender & _a & {
	expect: application: spec: workflow: steps: [
		{name: "install-owners"},
		{name: "guard"},
		{name: "guard-clean-up"},
		{name: "deploy", properties: policies: ["snapshot-controller-components", "deploy-snapshot-controller"]},
	] @exact()
}

"maps replicas, high availability, monitoring and the Pods section onto the controller": test.#AddonRender & _a & {
	parameter: {
		replicas:          3
		highAvailability:  true
		monitoring:        true
		priorityClassName: "system-cluster-critical"
		imageRegistry:     "registry.example.com/"
		imagePullSecrets: ["pull"]
		resources: requests: {cpu: "50m", memory: "64Mi"}
		nodeSelector: role: "infra"
		tolerations: [{key: "infra", operator: "Exists", effect: "NoSchedule"}]
		affinity: nodeAffinity: requiredDuringSchedulingIgnoredDuringExecution: nodeSelectorTerms: [{matchExpressions: [{key: "zone", operator: "In", values: ["a"]}]}]
	}
	expect: components: "snapshot-controller": properties: values: controller: {
		replicaCount: 3
		pdb: {minAvailable: 1} @exact()
		serviceMonitor: create: true
		priorityClassName: "system-cluster-critical"
		image: {repository: "registry.example.com/sig-storage/snapshot-controller"} @exact()
		imagePullSecrets: [{name: "pull"}] @exact()
		resources: requests: {cpu: "50m", memory: "64Mi"}
		nodeSelector: {role: "infra"} @exact()
		tolerations: [{key: "infra", operator: "Exists", effect: "NoSchedule"}] @exact()
		affinity: nodeAffinity: requiredDuringSchedulingIgnoredDuringExecution: nodeSelectorTerms: [{matchExpressions: [{key: "zone", operator: "In", values: ["a"]}]}]
	}
}

"refuses high availability on one replica": test.#AddonRender & _a & {
	parameter: {replicas: 1, highAvailability: true}
	expect: error: =~"highAvailability needs replicas 2 or more"
}

"lets values win over a parameter it overrides": test.#AddonRender & _a & {
	parameter: {replicas: 3, values: controller: replicaCount: 5}
	expect: components: "snapshot-controller": properties: values: controller: replicaCount: 5
}

"refuses disabling while a snapshot exists, through a policy over its marker ConfigMap": test.#AddonRender & _a & {
	expect: components: {
		"snapshot-controller-in-use-guard": {
			dependsOn: ["snapshot-controller"]
			properties: objects: [{
				apiVersion: "admissionregistration.k8s.io/v1"
				kind:       "ValidatingAdmissionPolicy"
				metadata: name: "snapshot-controller-in-use"
				spec: {
					failurePolicy: "Fail"
					paramKind: {apiVersion: "snapshot.storage.k8s.io/v1", kind: "VolumeSnapshotContent"}
					matchConstraints: resourceRules: [{apiGroups: [""], apiVersions: ["v1"], resources: ["configmaps"], operations: ["DELETE"], resourceNames: ["snapshot-controller-in-use"]}] @exact()
					validations: [{expression: "false", messageExpression: =~"VolumeSnapshotContent ' \\+ params.metadata.name"}]
				}
			}, {
				kind: "ValidatingAdmissionPolicyBinding"
				spec: {
					policyName: "snapshot-controller-in-use"
					validationActions: ["Deny"]
					paramRef: {selector: {}, parameterNotFoundAction: "Allow"} @exact()
					matchResources: namespaceSelector: matchLabels: {"kubernetes.io/metadata.name": "kube-system"} @exact()
				}
			}] @exact()
		}
		"snapshot-controller-in-use": {
			dependsOn: ["snapshot-controller-in-use-guard", "snapshot-controller"]
			properties: objects: [{kind: "ConfigMap", metadata: {name: "snapshot-controller-in-use", namespace: "kube-system"}}] @exact()
		}
	}
	expect: application: spec: policies: [{type: "garbage-collect", name: "snapshot-controller-gc-order", properties: order: "dependency"}] @contains()
}

"puts the marker in the controller's namespace": test.#AddonRender & _a & {
	parameter: namespace: "snapshots"
	expect: components: "snapshot-controller-in-use": properties: objects: [{metadata: namespace: "snapshots"}]
	expect: components: "snapshot-controller": properties: release: namespace: "snapshots"
}

"deploys the guard and marker with the chart": test.#AddonRender & _a & {
	expect: application: spec: policies: [{
		type: "override"
		name: "snapshot-controller-components"
		properties: selector: ["snapshot-controller", "snapshot-controller-in-use-guard", "snapshot-controller-in-use"] @exact()
	}] @contains()
}

"installs nothing with chartInstall false, not even the in-use guard": test.#AddonRender & _a & {
	parameter: chartInstall: false
	expect: components: {
		"snapshot-controller"?:              _|_
		"snapshot-controller-in-use-guard"?: _|_
		"snapshot-controller-in-use"?:       _|_
	}
}

"installs with Flux, keeping the CRDs": test.#AddonRender & _a & {
	parameter: installWith: "flux"
	expect: components: "snapshot-controller": properties: objects: [_, {
		kind: "HelmRelease"
		spec: {
			releaseName:     "snapshot-controller"
			targetNamespace: "kube-system"
			chart: spec: {chart: "snapshot-controller", version: "5.4.1"}
			values: controller: replicaCount: 2
			postRenderers: [{kustomize: patches: [{target: kind: "CustomResourceDefinition"}]}]
		}
	}]
}

"installs with Argo CD": test.#AddonRender & _a & {
	parameter: installWith: "argo"
	expect: components: "snapshot-controller": properties: objects: [{
		kind: "Application"
		spec: source: {repoURL: "https://piraeus.io/helm-charts", chart: "snapshot-controller", targetRevision: "5.4.1"}
	}]
}

"takes a range within one major": test.#AddonRender & _a & {
	parameter: version: "^5.4.0"
	expect: components: "snapshot-controller": properties: chart: version: "^5.4.0"
}

"refuses a version below 5.0.0": test.#AddonRender & _a & {
	parameter: version: "4.2.0"
	expect: error: =~"version 4.2.0 is major 4: this addon has definitions for major 5"
}

"refuses a range with no upper bound": test.#AddonRender & _a & {
	parameter: version: ">=5.0.0"
	expect: error: =~"has no upper bound"
}
