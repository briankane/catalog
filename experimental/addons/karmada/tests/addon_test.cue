import "vela/test"

_a: addon: ".."

// --- the operator ---

"installs the operator chart without its CRDs, on the release's image tag, in karmada-system": test.#AddonRender & _a & {
	expect: components: "karmada-operator": {
		dependsOn: ["karmada-namespace"] @contains()
		properties: {
			chart: {source: "karmada-operator", repoURL: "https://raw.githubusercontent.com/karmada-io/karmada/master/charts", version: "v1.19.0"}
			release: {name: "karmada-operator", namespace: "karmada-system"}
			values: {
				installCRDs: false
				operator: {
					image: tag:         "v1.19.2"
					resources?:         _|_
					nodeSelector?:      _|_
					tolerations?:       _|_
					priorityClassName?: _|_
				} @exact()
				global?: _|_
			} @exact()
		}
	}
}

"applies the release's Karmada CRD in a Job, from the tag of the version": test.#AddonRender & _a & {
	parameter: version: "1.18.5"
	expect: application: spec: components: [{
		type: "task"
		properties: env: [{name: "CRDS", value: "https://raw.githubusercontent.com/karmada-io/karmada/v1.18.5/operator/config/crds/operator.karmada.io_karmadas.yaml"}] @contains()
	}] @contains()
	expect: components: "karmada-operator": properties: {
		chart: version: "v1.18.1"
		values: operator: image: tag: "v1.18.5"
	}
}

"maps the pod settings onto the operator, and a registry onto the control plane too": test.#AddonRender & _a & {
	parameter: {
		resources: requests: memory: "128Mi"
		nodeSelector: pool: "platform"
		tolerations: [{key: "platform", operator: "Exists", effect: "NoSchedule"}]
		priorityClassName: "platform-critical"
		imageRegistry:     "mirror.example.com/"
		imagePullSecrets: ["mirror"]
	}
	expect: components: "karmada-operator": properties: values: {
		operator: {
			image: {tag: "v1.19.2", registry: "mirror.example.com"} @exact()
			resources: requests: memory: "128Mi"
			nodeSelector: pool: "platform"
			tolerations: [{key: "platform", operator: "Exists", effect: "NoSchedule"}]
			priorityClassName: "platform-critical"
		}
		global: imagePullSecrets: ["mirror"]
	}
	expect: components: karmada: properties: objects: [{
		spec: {
			privateRegistry: registry: "mirror.example.com"
			components: karmadaControllerManager: {
				tolerations: [{key: "platform", operator: "Exists", effect: "NoSchedule"}]
				priorityClassName: "platform-critical"
			}
		}
	}]
	expect: components: "karmada-registrar": properties: objects: [{kind: "Deployment", spec: template: spec: {
		nodeSelector: pool: "platform"
		priorityClassName: "platform-critical"
	}}] @contains()
}

// --- the control plane ---

"runs the control plane hardened: etcd on a claim, the addon's approver alone, no estimator, its tags pinned": test.#AddonRender & _a & {
	expect: components: karmada: {
		dependsOn: ["karmada-operator-crds-access", "karmada-operator"] @contains()
		properties: objects: [{
			apiVersion: "operator.karmada.io/v1alpha1"
			kind:       "Karmada"
			metadata: {name: "karmada", namespace: "karmada-system"} @exact()
			spec: {
				privateRegistry?: _|_
				components: {
					etcd: local: {
						replicas: 1
						volumeData: volumeClaim: spec: {accessModes: ["ReadWriteOnce"], resources: requests: storage: "8Gi"} @exact()
					} @exact()
					karmadaAPIServer: {replicas: 1, serviceType: "ClusterIP"} @exact()
					karmadaAggregatedAPIServer: {replicas: 1, imageTag: "v1.19.2"} @exact()
					kubeControllerManager: {
						replicas: 1
						extraArgs: {
							controllers:                "namespace,garbagecollector,serviceaccount-token,ttl-after-finished,bootstrapsigner,tokencleaner,csrcleaner,csrsigning,clusterrole-aggregation"
							"cluster-signing-duration": "24h"
						} @exact()
					} @exact()
					karmadaControllerManager: {
						replicas: 1
						imageTag: "v1.19.2"
						extraArgs: controllers: "*,-agentcsrapproving"
						featureGates: Failover: false
					} @exact()
					karmadaScheduler: {
						replicas: 1
						imageTag: "v1.19.2"
						extraArgs: "enable-scheduler-estimator": "false"
						featureGates: Failover: false
					} @exact()
					karmadaWebhook: {replicas: 1, imageTag: "v1.19.2"} @exact()
					karmadaMetricsAdapter: {imageTag: "v1.19.2"} @exact()
				} @exact()
			} @exact()
		}] @exact()
	}
}

"exposes the control plane to members, its certificate naming the host": test.#AddonRender & _a & {
	parameter: controlPlane: expose: {type: "LoadBalancer", host: "172.18.0.2"}
	expect: components: karmada: properties: objects: [{spec: components: karmadaAPIServer: {serviceType: "LoadBalancer", certSANs: ["172.18.0.2"]}}]
	expect: components: "karmada-registrar": properties: objects: [{kind: "Deployment", spec: template: spec: containers: [{
		args: ["karmada-registrar", "-namespace=karmada-system", "-control-plane=karmada", "-cluster=karmada", "-member-host=172.18.0.2", "-kubevela-token-ttl=1h", "-agent-certificate-ttl=24h", "-applications=false"] @exact()
	}]}] @contains()
}

"keeps etcd in emptyDir for tests, three members, and scales the control plane": test.#AddonRender & _a & {
	parameter: controlPlane: {etcd: {storage: "emptyDir", replicas: 3}, replicas: 2, clusterFailover: true}
	expect: components: karmada: properties: objects: [{spec: components: {
		etcd: local: {replicas: 3, volumeData: emptyDir: {}} @exact()
		karmadaWebhook: replicas: 2
		karmadaControllerManager: featureGates: Failover: true
		karmadaScheduler: featureGates: Failover:         true
	}}]
}

"puts etcd on the storage class given": test.#AddonRender & _a & {
	parameter: controlPlane: etcd: {size: "20Gi", storageClass: "fast"}
	expect: components: karmada: properties: objects: [{spec: components: etcd: local: volumeData: volumeClaim: spec: {
		accessModes: ["ReadWriteOnce"]
		resources: requests: storage: "20Gi"
		storageClassName: "fast"
	} @exact()}]
}

"caps the agents' certificates at the TTL given": test.#AddonRender & _a & {
	parameter: agentCertificateTTL: "10m"
	expect: components: karmada: properties: objects: [{spec: components: kubeControllerManager: extraArgs: "cluster-signing-duration": "10m"}]
}

"names the operator's objects after a control plane called otherwise": test.#AddonRender & _a & {
	parameter: controlPlane: name: "fleet"
	expect: components: fleet: properties: objects: [{metadata: name: "fleet"}]
	expect: components: "karmada-registrar": properties: objects: [{
		kind: "Role"
		metadata: namespace: "karmada-system"
		rules: [
			{resources: ["secrets"], resourceNames: ["fleet-karmada-admin-config"]},
			{resources: ["services"], resourceNames: ["fleet-karmada-apiserver"]},
		] @contains()
	}, {kind: "Secret", metadata: {name: "fleet", namespace: "vela-system"}}] @contains()
}

// --- the registrar ---

"runs the registrar as nobody, with reach on the hub by name": test.#AddonRender & _a & {
	expect: components: "karmada-registrar": {
		dependsOn: ["karmada"]
		properties: objects: [{
			kind: "ServiceAccount"
			metadata: {name: "karmada-registrar", namespace: "karmada-system"}
		}, {
			kind: "Role"
			metadata: {name: "karmada-registrar", namespace: "karmada-system"}
			rules: [
				{apiGroups: [""], resources: ["secrets"], resourceNames: ["karmada-admin-config"], verbs: ["get"]},
				{apiGroups: [""], resources: ["services"], resourceNames: ["karmada-apiserver"], verbs: ["get"]},
				{apiGroups: [""], resources: ["configmaps"], resourceNames: ["karmada-guardrails"], verbs: ["get"]},
				{apiGroups: [""], resources: ["configmaps"], resourceNames: ["karmada-registrar"], verbs: ["get", "patch"]},
				{apiGroups: [""], resources: ["configmaps"], verbs: ["list"]},
			] @exact()
		}, {
			kind: "RoleBinding"
		}, {
			kind: "Role"
			metadata: {name: "karmada-registrar", namespace: "vela-system"}
			rules: [{apiGroups: [""], resources: ["secrets"], resourceNames: ["karmada"], verbs: ["get", "patch"]}] @exact()
		}, {
			kind: "RoleBinding"
		}, {
			kind: "ConfigMap"
			metadata: {name: "karmada-registrar", namespace: "karmada-system"}
			data?: _|_
		}, {
			kind: "ConfigMap"
			metadata: {name: "karmada-guardrails", namespace: "karmada-system"}
		}, {
			// KubeVela records the cluster Secret's name, never a credential.
			kind: "Secret"
			metadata: {name: "karmada", namespace: "vela-system", annotations: "karmada.oam.dev/control-plane": "karmada-system/karmada"}
			type:        "Opaque"
			data?:       _|_
			stringData?: _|_
		}, {
			kind: "Deployment"
			spec: template: spec: {
				serviceAccountName: "karmada-registrar"
				securityContext: {runAsNonRoot: true, runAsUser: 65532}
				containers: [{
					image: "ghcr.io/kubevela/addon-migrate:latest"
					args: ["karmada-registrar", "-namespace=karmada-system", "-control-plane=karmada", "-cluster=karmada", "-kubevela-token-ttl=1h", "-agent-certificate-ttl=24h", "-applications=false"] @exact()
					securityContext: {allowPrivilegeEscalation: false, readOnlyRootFilesystem: true, capabilities: drop: ["ALL"]}
				}]
			}
		}] @exact()
	}
}

"lets the registrar read the hub's Application CRD to propagate Applications": test.#AddonRender & _a & {
	parameter: propagateApplications: true
	expect: components: "karmada-registrar": properties: objects: [{
		kind: "ClusterRole"
		rules: [{apiGroups: ["apiextensions.k8s.io"], resources: ["customresourcedefinitions"], resourceNames: ["applications.core.oam.dev"], verbs: ["get"]}] @exact()
	}, {kind: "ClusterRoleBinding"}, {kind: "Deployment", spec: template: spec: containers: [{args: ["karmada-registrar", "-namespace=karmada-system", "-control-plane=karmada", "-cluster=karmada", "-kubevela-token-ttl=1h", "-agent-certificate-ttl=24h", "-applications=true"]}]}] @contains()
}

"takes the runner from the migration image": test.#AddonRender & _a & {
	parameter: migration: image: "registry.example.com/addon-migrate:karmada"
	expect: components: "karmada-registrar": properties: objects: [{kind: "Deployment", spec: template: spec: containers: [{image: "registry.example.com/addon-migrate:karmada"}]}] @contains()
}

// --- the in-use guard ---

"refuses deleting the marker while any member-grant exists": test.#AddonRender & _a & {
	expect: components: {
		"karmada-in-use-guard": {
			dependsOn: ["karmada-registrar"]
			properties: objects: [{
				kind: "ValidatingAdmissionPolicy"
				spec: {
					failurePolicy: "Fail"
					paramKind: {apiVersion: "v1", kind: "ConfigMap"}
					matchConstraints: resourceRules: [{resources: ["configmaps"], operations: ["DELETE"], resourceNames: ["karmada-in-use"]}]
					validations: [{expression: "false"}]
				}
			}, {
				kind: "ValidatingAdmissionPolicyBinding"
				spec: {
					paramRef: {namespace: "karmada-system", selector: matchLabels: "karmada.oam.dev/member-grant": "true", parameterNotFoundAction: "Allow"} @exact()
					matchResources: namespaceSelector: matchLabels: "kubernetes.io/metadata.name": "karmada-system"
				}
			}]
		}
		"karmada-in-use": {
			dependsOn: ["karmada-in-use-guard"]
			properties: objects: [{kind: "ConfigMap", metadata: {name: "karmada-in-use", namespace: "karmada-system"}}]
		}
	}
}

"deletes in dependency order, keeping the namespace and its etcd claims": test.#AddonRender & _a & {
	expect: application: spec: policies: [{
		type: "garbage-collect"
		name: "karmada-keep"
		properties: {
			order: "dependency"
			rules: [{selector: {componentNames: ["karmada-namespace"], resourceTypes: ["Namespace"]}, strategy: "never"}] @exact()
		}
	}, {
		type: "take-over"
		name: "karmada-take-over"
	}] @contains()
}

// --- the workflow ---

"checks for another Karmada, deploys everything in one step, then waits for the control plane, then the crate": test.#AddonRender & _a & {
	expect: application: spec: workflow: steps: [
		{name: "install-owners", properties: crdNames: ["karmadas.operator.karmada.io"]},
		{name: "guard"},
		{name: "guard-clean-up"},
		{name: "deploy", properties: policies: ["deploy-karmada", "karmada-install"]},
		{name: "verify"},
		{name: "verify-clean-up"},
		{name: "crate-karmada"},
	] @exact()
	expect: application: spec: policies: [{
		type: "override"
		name: "karmada-install"
		properties: selector: ["karmada-namespace", "karmada-operator-crds-access", "karmada-operator", "karmada", "karmada-registrar", "karmada-in-use-guard", "karmada-in-use"] @contains()
	}, {type: "topology", name: "deploy-karmada", properties: clusters: ["local"]}] @contains()
}

"waits for the Argo CD install of the chart before the verify": test.#AddonRender & _a & {
	parameter: installWith: "argo"
	expect: application: spec: workflow: steps: [
		{name: "install-owners"},
		{name: "guard"},
		{name: "guard-clean-up"},
		{name: "deploy"},
		{name: "install-ready"},
		{name: "verify"},
		{name: "verify-clean-up"},
		{name: "crate-karmada"},
	] @exact()
}

"installs the operator alone, with no control plane, registrar or verify": test.#AddonRender & _a & {
	parameter: controlPlane: enabled: false
	expect: components: {
		"karmada-operator":     _
		karmada?:               _|_
		"karmada-registrar"?:   _|_
		"karmada-in-use"?:      _|_
		"karmada-in-use-guard"?: _|_
	}
	expect: application: spec: workflow: steps: [{name: "install-owners"}, {name: "guard"}, {name: "guard-clean-up"}, {name: "deploy"}, {name: "crate-karmada"}] @exact()
}

"installs the crate alone, with no chart": test.#AddonRender & _a & {
	parameter: chartInstall: false
	expect: components: {
		"karmada-namespace"?: _|_
		"karmada-operator"?:  _|_
		karmada?:             _|_
		"crate-karmada":      _
	}
}

// --- refusals ---

"refuses a Karmada minor it has no chart for": test.#AddonRender & _a & {
	parameter: version: "1.20.0"
	expect: error:      =~"version 1.20.0 is not a Karmada 1.17, 1.18 or 1.19 release"
}

"refuses a version range": test.#AddonRender & _a & {
	parameter: version: "~1.19.2"
	expect: error:      _
}

"refuses an agent certificate under ten minutes": test.#AddonRender & _a & {
	parameter: agentCertificateTTL: "5m"
	expect: error:                  =~"agentCertificateTTL 5m is outside 10m to 720h"
}

"refuses an agent certificate over a month": test.#AddonRender & _a & {
	parameter: agentCertificateTTL: "721h"
	expect: error:                  =~"agentCertificateTTL 721h is outside"
}

"refuses a KubeVela token over a day": test.#AddonRender & _a & {
	parameter: kubevelaTokenTTL: "25h"
	expect: error:               =~"kubevelaTokenTTL 25h is outside 10m to 24h"
}

"refuses a NodePort with no host for members to reach": test.#AddonRender & _a & {
	parameter: controlPlane: expose: type: "NodePort"
	expect: error: =~"controlPlane.expose.type NodePort needs controlPlane.expose.host"
}

"refuses propagating Applications with no control plane": test.#AddonRender & _a & {
	parameter: {propagateApplications: true, controlPlane: enabled: false}
	expect: error: =~"propagateApplications needs the addon's control plane"
}

"refuses two etcd members": test.#AddonRender & _a & {
	parameter: controlPlane: etcd: replicas: 2
	expect: error: _
}

"refuses a control plane name the operator can't take": test.#AddonRender & _a & {
	parameter: controlPlane: name: "Fleet_1"
	expect: error: _
}
