import "vela/test"

_a: addon: ".."

// _v checks the values the HelmRelease gives the chart, on Flux, the default installer.
_v: {
	_V: {...}
	expect: components: longhorn: properties: objects: [{kind: "HelmRepository"}, {kind: "HelmRelease", spec: values: _V}]
}

// --- the chart ---

"installs the longhorn chart with Flux by default, after its namespace, without a StorageClass of its own": test.#AddonRender & _a & {
	expect: components: longhorn: {
		dependsOn: ["longhorn-namespace"]
		properties: objects: [{
			kind: "HelmRepository"
			metadata: {name: "longhorn", namespace: "vela-system"}
			spec: url: "https://charts.longhorn.io"
		}, {
			kind: "HelmRelease"
			metadata: {name: "longhorn", namespace: "vela-system"}
			spec: {
				releaseName:      "longhorn"
				targetNamespace:  "longhorn-system"
				storageNamespace: "longhorn-system"
				chart: spec: {chart: "longhorn", version: "1.13.1"}
				values: {
					persistence: {createStorageClass: false, defaultClass: false} @exact()
					csi: {allowControllerSecretAccess: false} @exact()
					preUpgradeChecker: {jobEnabled: true} @exact()
					defaultSettings: {
						deletingConfirmationFlag:      false
						defaultReplicaCount:           3
						defaultDataPath:               "/var/lib/longhorn/"
						createDefaultDiskLabeledNodes: false
						v2DataEngine:                  false
					} @exact()
					metrics: {serviceMonitor: {enabled: false} @exact()} @exact()
					longhornUI: {replicas: 2} @exact()
					defaultBackupStore?:    _|_
					longhornManager?:       _|_
					longhornDriver?:        _|_
					longhornGlobalManager?: _|_
					global?:                _|_
					privateRegistry?:       _|_
					ingress?:               _|_
				} @exact()
			}
		}] @exact()
	}
}

"makes the namespace first, labelled for Longhorn's privileged pods, and keeps it on disable": test.#AddonRender & _a & {
	expect: components: "longhorn-namespace": properties: objects: [{
		apiVersion: "v1"
		kind:       "Namespace"
		metadata: {
			name: "longhorn-system"
			labels: {
				"pod-security.kubernetes.io/enforce": "privileged"
				"pod-security.kubernetes.io/audit":   "privileged"
				"pod-security.kubernetes.io/warn":    "privileged"
			} @exact()
		}
	}] @exact()
	expect: application: spec: policies: [{
		type: "garbage-collect"
		name: "longhorn-keep"
		properties: {
			order: "dependency"
			rules: [{selector: {componentNames: ["longhorn-namespace"], resourceTypes: ["Namespace"]}, strategy: "never"}] @exact()
		}
	}, {
		type: "take-over"
		name: "longhorn-take-over"
		properties: rules: [{selector: {componentNames: ["longhorn-namespace"], resourceTypes: ["Namespace"]}}] @exact()
	}] @contains()
}

"keeps Longhorn's CRDs when Flux uninstalls": test.#AddonRender & _a & {
	expect: components: longhorn: properties: objects: [_, {kind: "HelmRelease", spec: postRenderers: [{kustomize: patches: [{target: kind: "CustomResourceDefinition", patch: =~"helm.sh/resource-policy: keep"}]}]}]
}

"installs with Argo CD, without the pre-upgrade checker Argo CD would run as a PreSync hook": test.#AddonRender & _a & {
	parameter: installWith: "argo"
	expect: components: longhorn: properties: objects: [{
		kind: "Application"
		metadata: {name: "longhorn", namespace: "argocd", finalizers: ["resources-finalizer.argocd.argoproj.io"]}
		spec: {
			source: {repoURL: "https://charts.longhorn.io", chart: "longhorn", targetRevision: "1.13.1", helm: {releaseName: "longhorn", values: =~"jobEnabled: false"}}
			destination: namespace: "longhorn-system"
		}
	}] @exact()
}

"refuses the vela installer, which can't run Longhorn's uninstall": test.#AddonRender & _a & {
	parameter: installWith: "vela"
	expect: error: =~"installWith"
}

"stays on the hub by default": test.#AddonRender & _a & {
	expect: application: spec: policies: [{type: "topology", name: "deploy-longhorn", properties: clusters: ["local"]}] @contains()
}

"goes to the clusters named": test.#AddonRender & _a & {
	parameter: clusters: ["storage-1"]
	expect: application: spec: policies: [{type: "topology", name: "deploy-longhorn", properties: clusters: ["storage-1"]}] @contains()
}

"checks first, deploys everything in one step, waits for Flux, then for every node, then the crate": test.#AddonRender & _a & {
	expect: application: spec: workflow: steps: [
		{name: "install-owners"},
		{name: "guard"},
		{name: "guard-clean-up"},
		{name: "deploy", properties: policies: ["deploy-longhorn", "longhorn-install"]},
		{name: "install-ready"},
		{name: "verify"},
		{name: "verify-clean-up"},
		{name: "crate-longhorn"},
	] @exact()
	expect: application: spec: policies: [{
		type: "override"
		name: "longhorn-install"
		properties: selector: ["longhorn-namespace", "longhorn", "longhorn-in-use-guard", "longhorn-in-use"] @exact()
	}] @contains()
}

"installs the definitions alone with chartInstall false, without the namespace or the in-use guard": test.#AddonRender & _a & {
	parameter: chartInstall: false
	expect: components: {
		longhorn?:                _|_
		"longhorn-namespace"?:    _|_
		"longhorn-in-use-guard"?: _|_
		"longhorn-in-use"?:       _|_
		"crate-longhorn":         _
	}
}

// --- versions ---

"takes a 1.12 release for Kubernetes 1.33": test.#AddonRender & _a & {
	parameter: version: "~1.12.2"
	expect: components: longhorn: properties: objects: [_, {spec: chart: spec: version: "~1.12.2"}]
}

"refuses a version older than 1.12.2": test.#AddonRender & _a & {
	parameter: version: "1.12.1"
	expect: error: =~"older than 1.12.2"
}

"refuses Longhorn 1.11": test.#AddonRender & _a & {
	parameter: version: "1.11.3"
	expect: error: =~"older than 1.12.2"
}

"refuses a range with no upper bound": test.#AddonRender & _a & {
	parameter: version: ">=1.13.0"
	expect: error: =~"has no upper bound"
}

"refuses Longhorn 2": test.#AddonRender & _a & {
	parameter: version: "2.0.0"
	expect: error: =~"major 2"
}

"needs Kubernetes 1.34 for Longhorn 1.13": test.#AddonRender & _a & {
	expect: plan: scenarios: "longhorn-1-13-chart": true
}

"Longhorn 1.12 doesn't carry the 1.34 floor": test.#AddonRender & _a & {
	parameter: version: "1.12.2"
	expect: plan: scenarios: "longhorn-1-13-chart": false
}

"brings fluxcd 4.0.0 or later on flux": test.#AddonRender & _a & {
	expect: plan: dependencies: [{name: "fluxcd", version: ">=4.0.0"}] @contains()
}

"brings argocd 1.0.0 or later on argo": test.#AddonRender & _a & {
	parameter: installWith: "argo"
	expect: plan: dependencies: [{name: "argocd", version: ">=1.0.0"}] @contains()
}

// --- upgrades ---

"upgrades one minor, 1.12.2 to 1.13.1": test.#AddonRender & _a & {
	previousVersion: "1.0.0"
	previousParameters: version: "1.12.2"
	expect: components: longhorn: _
}

// vela addon upgrade applies metadata.cue's rules (a skipped minor, a major) before any render; the template refuses
// going back, which the chart's own checker would, and which on Argo CD nothing else does.

"refuses a downgrade, 1.13.1 to 1.12.2": test.#AddonRender & _a & {
	previousVersion: "1.0.0"
	previousParameters: version: "1.13.1"
	parameter: version: "1.12.2"
	expect: error: =~"version can't go back from 1.13.1 to 1.12.2"
}

"refuses a patch downgrade on Argo CD, 1.13.1 to 1.13.0": test.#AddonRender & _a & {
	previousVersion: "1.0.0"
	previousParameters: {version: "1.13.1", installWith: "argo"}
	parameter: {version: "1.13.0", installWith: "argo"}
	expect: error: =~"version can't go back from 1.13.1 to 1.13.0"
}

"a parameter change on the same version is allowed": test.#AddonRender & _a & {
	previousVersion: "1.0.0"
	previousParameters: version: "1.13.1"
	parameter: replicaCount: 2
	expect: components: longhorn: _
}

// --- parameters onto the chart ---

"allowUninstall sets Longhorn's deleting confirmation flag": test.#AddonRender & _a & _v & {
	parameter: allowUninstall: true
	_V: defaultSettings: deletingConfirmationFlag: true
}

"replicaCount sets the default replica count": test.#AddonRender & _a & _v & {
	parameter: replicaCount: 2
	_V: defaultSettings: defaultReplicaCount: 2
}

"refuses no replicas": test.#AddonRender & _a & {
	parameter: replicaCount: 0
	expect: error: _
}

"dataPath sets the default data path": test.#AddonRender & _a & _v & {
	parameter: dataPath: "/mnt/longhorn/"
	_V: defaultSettings: defaultDataPath: "/mnt/longhorn/"
}

"refuses a relative data path": test.#AddonRender & _a & {
	parameter: dataPath: "longhorn"
	expect: error: _
}

"createDefaultDiskLabeledNodes sets the same setting": test.#AddonRender & _a & _v & {
	parameter: createDefaultDiskLabeledNodes: true
	_V: defaultSettings: createDefaultDiskLabeledNodes: true
}

"backupTarget sets the default backup store, its Secret by name": test.#AddonRender & _a & _v & {
	parameter: backupTarget: {url: "s3://backups@us-east-1/longhorn", credentialSecret: "longhorn-backup-credentials", pollInterval: 600}
	_V: defaultBackupStore: {
		backupTarget:                 "s3://backups@us-east-1/longhorn"
		backupTargetCredentialSecret: "longhorn-backup-credentials"
		pollInterval:                 "600"
	} @exact()
}

"refuses a backup target that isn't a Longhorn URL": test.#AddonRender & _a & {
	parameter: backupTarget: url: "https://backups.example.com"
	expect: error: _
}

"v2DataEngine turns on the V2 engine": test.#AddonRender & _a & _v & {
	parameter: v2DataEngine: true
	_V: defaultSettings: v2DataEngine: true
}

"csiControllerSecretAccess gives the CSI controller Secret read back": test.#AddonRender & _a & _v & {
	parameter: csiControllerSecretAccess: true
	_V: csi: allowControllerSecretAccess: true
}

"monitoring makes the ServiceMonitor": test.#AddonRender & _a & _v & {
	parameter: monitoring: true
	_V: metrics: serviceMonitor: enabled: true
}

"kubeletRootDir reaches the CSI driver": test.#AddonRender & _a & _v & {
	parameter: kubeletRootDir: "/var/lib/k0s/kubelet"
	_V: csi: kubeletRootDir: "/var/lib/k0s/kubelet"
}

"ui.replicas sets the UI's": test.#AddonRender & _a & _v & {
	parameter: ui: replicas: 1
	_V: longhornUI: replicas: 1
}

"resources go to the manager": test.#AddonRender & _a & _v & {
	parameter: resources: requests: {cpu: "100m", memory: "256Mi"}
	_V: longhornManager: resources: requests: {cpu: "100m", memory: "256Mi"}
}

"tolerations go to Longhorn's own pods and, as text, to those it starts": test.#AddonRender & _a & _v & {
	parameter: tolerations: [{key: "storage", operator: "Equal", value: "true", effect: "NoSchedule"}, {key: "dedicated", operator: "Exists"}]
	_V: {
		global: tolerations: [{key: "storage", operator: "Equal", value: "true", effect: "NoSchedule"}, {key: "dedicated", operator: "Exists"}]
		defaultSettings: taintToleration: "storage=true:NoSchedule;dedicated"
	}
}

"nodeSelector goes to Longhorn's own pods and, as text, to those it starts": test.#AddonRender & _a & _v & {
	parameter: nodeSelector: {"storage": "true", "kubernetes.io/os": "linux"}
	_V: {
		global: nodeSelector: {"storage": "true", "kubernetes.io/os": "linux"}
		defaultSettings: systemManagedComponentsNodeSelector: "kubernetes.io/os:linux;storage:true"
	}
}

"priorityClassName goes to every Longhorn pod": test.#AddonRender & _a & _v & {
	parameter: priorityClassName: "storage-critical"
	_V: {
		defaultSettings: priorityClass:       "storage-critical"
		longhornManager: priorityClass:       "storage-critical"
		longhornDriver: priorityClass:        "storage-critical"
		longhornGlobalManager: priorityClass: "storage-critical"
		longhornUI: priorityClass:            "storage-critical"
	}
}

"imageRegistry and imagePullSecret reach the chart and the pods Longhorn starts": test.#AddonRender & _a & _v & {
	parameter: {imageRegistry: "registry.example.com/", imagePullSecret: "mirror"}
	_V: {
		global: {imageRegistry: "registry.example.com", imagePullSecrets: ["mirror"]}
		privateRegistry: {registryUrl: "registry.example.com", registrySecret: "mirror"} @exact()
	}
}

"values win over a parameter": test.#AddonRender & _a & _v & {
	parameter: {replicaCount: 2, values: defaultSettings: defaultReplicaCount: 5}
	_V: defaultSettings: defaultReplicaCount: 5
}

// --- the UI's Ingress ---

"no Ingress by default": test.#AddonRender & _a & {
	expect: components: "longhorn-ui-auth"?: _|_
}

"refuses an Ingress with no sign-in": test.#AddonRender & _a & {
	parameter: ui: ingress: host: "longhorn.example.com"
	expect: error: =~"has no sign-in of its own"
}

"refuses an Ingress with an empty sign-in": test.#AddonRender & _a & {
	parameter: ui: ingress: {host: "longhorn.example.com", auth: {}}
	expect: error: =~"has no sign-in of its own"
}

"refuses both basic auth and oauth2-proxy": test.#AddonRender & _a & {
	parameter: ui: ingress: {host: "longhorn.example.com", auth: {basicAuthSecret: "users", oauth2Proxy: url: "http://oauth2-proxy.auth.svc/oauth2/auth"}}
	expect: error: =~"sets both basicAuthSecret and oauth2Proxy"
}

"publishes the UI through Traefik with basic auth from a Middleware": test.#AddonRender & _a & _v & {
	parameter: ui: ingress: {host: "longhorn.example.com", tlsSecret: "longhorn-tls", auth: basicAuthSecret: "longhorn-ui-users"}
	_V: ingress: {
		enabled:   true
		host:      "longhorn.example.com"
		tls:       true
		tlsSecret: "longhorn-tls"
		annotations: {"traefik.ingress.kubernetes.io/router.middlewares": "longhorn-system-longhorn-ui-auth@kubernetescrd"} @exact()
	} @exact()
	expect: components: "longhorn-ui-auth": {
		dependsOn: ["longhorn-namespace"]
		properties: objects: [{
			apiVersion: "traefik.io/v1alpha1"
			kind:       "Middleware"
			metadata: {name: "longhorn-ui-auth", namespace: "longhorn-system"}
			spec: {basicAuth: {secret: "longhorn-ui-users", realm: "Longhorn"}} @exact()
		}] @exact()
	}
	expect: application: spec: policies: [{name: "longhorn-install", properties: selector: ["longhorn-namespace", "longhorn", "longhorn-ui-auth", "longhorn-in-use-guard", "longhorn-in-use"] @exact()}] @contains()
}

"publishes the UI through Traefik behind oauth2-proxy": test.#AddonRender & _a & {
	parameter: ui: ingress: {host: "longhorn.example.com", auth: oauth2Proxy: url: "http://oauth2-proxy.auth.svc/oauth2/auth"}
	expect: components: "longhorn-ui-auth": properties: objects: [{
		spec: {forwardAuth: {
			address:            "http://oauth2-proxy.auth.svc/oauth2/auth"
			trustForwardHeader: true
			authResponseHeaders: ["X-Auth-Request-User", "X-Auth-Request-Email"]
		}} @exact()
	}]
}

"refuses a sign-in URL on Traefik": test.#AddonRender & _a & {
	parameter: ui: ingress: {host: "longhorn.example.com", auth: oauth2Proxy: {url: "http://oauth2-proxy.auth.svc/oauth2/auth", signinURL: "https://auth.example.com/oauth2/start"}}
	expect: error: =~"signinURL is ingress-nginx's"
}

"publishes the UI through ingress-nginx with basic auth": test.#AddonRender & _a & _v & {
	parameter: ui: ingress: {host: "longhorn.example.com", controller: "nginx", className: "nginx", auth: basicAuthSecret: "longhorn-ui-users"}
	_V: ingress: {
		ingressClassName: "nginx"
		annotations: {
			"nginx.ingress.kubernetes.io/auth-type":   "basic"
			"nginx.ingress.kubernetes.io/auth-secret": "longhorn-ui-users"
			"nginx.ingress.kubernetes.io/auth-realm":  "Longhorn"
		} @exact()
		tls?: _|_
	}
	expect: components: "longhorn-ui-auth"?: _|_
}

"publishes the UI through ingress-nginx behind oauth2-proxy": test.#AddonRender & _a & _v & {
	parameter: ui: ingress: {host: "longhorn.example.com", controller: "nginx", auth: oauth2Proxy: {url: "http://oauth2-proxy.auth.svc/oauth2/auth", signinURL: "https://auth.example.com/oauth2/start"}}
	_V: ingress: annotations: {
		"nginx.ingress.kubernetes.io/auth-url":              "http://oauth2-proxy.auth.svc/oauth2/auth"
		"nginx.ingress.kubernetes.io/auth-signin":           "https://auth.example.com/oauth2/start"
		"nginx.ingress.kubernetes.io/auth-response-headers": "X-Auth-Request-User,X-Auth-Request-Email"
	} @exact()
}

// --- disable refused while Longhorn holds data, or would refuse to uninstall ---

"refuses disabling while Longhorn volumes exist, or allowUninstall is off, through policies over a marker ConfigMap": test.#AddonRender & _a & {
	expect: components: {
		"longhorn-in-use-guard": {
			dependsOn: ["longhorn"]
			properties: objects: [
				{kind: "ValidatingAdmissionPolicy", metadata: name: "longhorn-in-use-volumes", spec: {
					failurePolicy: "Fail"
					paramKind: {apiVersion: "longhorn.io/v1beta2", kind: "Volume"}
					matchConstraints: resourceRules: [{apiGroups: [""], apiVersions: ["v1"], resources: ["configmaps"], operations: ["DELETE"], resourceNames: ["longhorn-in-use"]}] @exact()
					validations: [{expression: "false", messageExpression: =~"^'Longhorn volume longhorn-system/' \\+ params.metadata.name \\+ ' exists: "}] @exact()
				}},
				{kind: "ValidatingAdmissionPolicyBinding", metadata: name: "longhorn-in-use-volumes", spec: {
					policyName: "longhorn-in-use-volumes"
					validationActions: ["Deny"]
					paramRef: {namespace: "longhorn-system", selector: {}, parameterNotFoundAction: "Allow"} @exact()
					matchResources: namespaceSelector: matchLabels: {"kubernetes.io/metadata.name": "longhorn-system"} @exact()
				}},
				{kind: "ValidatingAdmissionPolicy", metadata: name: "longhorn-in-use-persistentvolumes", spec: {
					paramKind: {apiVersion: "v1", kind: "PersistentVolume"}
					validations: [{expression: "!(has(params.spec.csi) && params.spec.csi.driver == 'driver.longhorn.io')"}]
				}},
				{kind: "ValidatingAdmissionPolicyBinding", spec: paramRef: {selector: {}, parameterNotFoundAction: "Allow"} @exact()},
				{kind: "ValidatingAdmissionPolicy", metadata: name: "longhorn-in-use-uninstall", spec: {
					failurePolicy: "Fail"
					paramKind?:    _|_
					validations: [{expression: "has(oldObject.data) && 'allowUninstall' in oldObject.data && oldObject.data.allowUninstall == 'true'"}]
				}},
				{kind: "ValidatingAdmissionPolicyBinding", metadata: name: "longhorn-in-use-uninstall", spec: paramRef?: _|_},
			] @exact()
		}
		"longhorn-in-use": {
			dependsOn: ["longhorn-in-use-guard", "longhorn"]
			properties: objects: [{kind: "ConfigMap", metadata: {name: "longhorn-in-use", namespace: "longhorn-system"}, data: allowUninstall: "false"}] @exact()
		}
	}
}

"the marker carries allowUninstall": test.#AddonRender & _a & {
	parameter: allowUninstall: true
	expect: components: "longhorn-in-use": properties: objects: [{data: allowUninstall: "true"}]
}

// Each message is CEL: quoted strings joined by fields, so a quote inside the text breaks the policy.
_cel: {spec: validations: [{messageExpression: =~#"^'[^']*'( \+ [a-zA-Z.]+ \+ '[^']*')*$"#}]}

"writes every refusal as CEL strings with no quote inside them": test.#AddonRender & _a & {
	expect: components: "longhorn-in-use-guard": properties: objects: [_cel, _, _cel, _, _cel, _] @exact()
}
