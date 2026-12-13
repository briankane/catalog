import "vela/test"

// What the addon always sets in the chart's values: VelaUX's config Secret, which the chart never makes, and the
// KubeVela look on Dex's sign-in page.
_look: {
	configSecret: {create: false, name: "dex-config"}
	envVars: [{name: "DEX_FRONTEND_DIR", value: "/srv/dex/web"}]
	volumeMounts: [
		{name: "logo-light", mountPath: "/srv/dex/web/themes/light/logo.png", subPath: "logo.png"},
		{name: "favicon-light", mountPath: "/srv/dex/web/themes/light/favicon.png", subPath: "favicon.png"},
		{name: "logo-dark", mountPath: "/srv/dex/web/themes/dark/logo.png", subPath: "logo.png"},
		{name: "favicon-dark", mountPath: "/srv/dex/web/themes/dark/favicon.png", subPath: "favicon.png"},
	] @exact()
	volumes: [
		{name: "logo-light", secret: {secretName: "kubevela-logo", items: [{key: "logo-light", path: "logo.png"}]}},
		{name: "favicon-light", secret: {secretName: "kubevela-logo", items: [{key: "favicon-light", path: "favicon.png"}]}},
		{name: "logo-dark", secret: {secretName: "kubevela-logo", items: [{key: "logo-dark", path: "logo.png"}]}},
		{name: "favicon-dark", secret: {secretName: "kubevela-logo", items: [{key: "favicon-dark", path: "favicon.png"}]}},
	] @exact()
}

// The Job that writes VelaUX's starting config into the config Secret, only where there is none.
_initJob: {
	#secret: *"dex-config" | string
	name:    =~"^dex-config-init-[0-9a-f]{10}$"
	type:    "task"
	dependsOn: ["dex-config-init-access"]
	properties: {
		image:   =~"^alpine/k8s:[0-9.]+@sha256:[0-9a-f]{64}$"
		restart: "OnFailure"
		// It reads first and leaves a Secret it finds as it is; it only ever creates, never applies or replaces.
		cmd: ["sh", "-c", =~#"get secret "\$SECRET" -n vela-system --ignore-not-found -o name\)" \]; then\n\techo "vela-system/\$SECRET is there: left as it is"\n\texit 0\nfi\n"# & =~"create secret generic .{1,3}SECRET.{1,3} -n vela-system" & =~"/dev/urandom" & !~"kubectl apply" & !~"kubectl replace" & !~"kubectl patch"]
		env: [
			{name: "HOME", value: "/tmp"},
			{name: "SECRET", value: #secret},
		] @exact()
	}
	traits: [{type: "service-account", properties: name: "dex-config-init"}, {
		type: "json-patch"
		properties: {
			operations: [
				{op: "add", path: "/spec/backoffLimit", value: 1000},
				{op: "add", path: "/spec/template/spec/securityContext", value: {runAsNonRoot: true, runAsUser: 65534, seccompProfile: type: "RuntimeDefault"}},
				{op: "add", path: "/spec/template/spec/containers/0/securityContext", value: {allowPrivilegeEscalation: false, readOnlyRootFilesystem: true, capabilities: drop: ["ALL"]}},
			] @contains()
		}
	}]
}

// Its access: get on the config Secret alone, and create on Secrets in vela-system, which RBAC can't narrow by name.
_initAccess: {
	#secret: *"dex-config" | string
	type:    "k8s-objects"
	properties: {
		objects: [{
			kind: "ServiceAccount"
			metadata: {name: "dex-config-init", namespace: "vela-system"}
		}, {
			kind: "Role"
			metadata: {name: "dex-config-init", namespace: "vela-system"}
			rules: [
				{apiGroups: [""], resources: ["secrets"], resourceNames: [#secret], verbs: ["get"]},
				{apiGroups: [""], resources: ["secrets"], verbs: ["create"]},
			] @exact()
		}, {
			kind: "RoleBinding"
			metadata: {name: "dex-config-init", namespace: "vela-system"}
			roleRef: {apiGroup: "rbac.authorization.k8s.io", kind: "Role", name: "dex-config-init"}
			subjects: [{kind: "ServiceAccount", name: "dex-config-init", namespace: "vela-system"}] @exact()
		}] @exact()
	}
}

// No component installs the chart.
_noChart: spec: {
	components: [{type: "helmchart"}] @contains() @not()
}

"installs the pinned chart as release dex in vela-system, where VelaUX finds it": test.#AddonRender & {
	addon: ".."
	expect: components: dex: {
		type: "helmchart"
		// The chart waits for the config Secret it mounts.
		dependsOn: [=~"^dex-config-init-[0-9a-f]{10}$"] @exact()
		properties: {
			chart: {source: "dex", repoURL: "https://charts.dexidp.io", version: "0.26.0"}
			release: {name: "dex", namespace: "vela-system"}
			// VelaUX's restart after a config change writes values.env, which the addon leaves to it.
			values: _look & {replicaCount: 1, image: tag: "v2.46.1", env?: _|_, envFrom?: _|_}
		}
	}
}

"sends nothing for a parameter left unset, so the chart's own default applies": test.#AddonRender & {
	addon: ".."
	expect: components: dex: properties: values: {
		podDisruptionBudget?: _|_
		serviceMonitor?:      _|_
		resources?:           _|_
		nodeSelector?:        _|_
		tolerations?:         _|_
		affinity?:            _|_
		priorityClassName?:   _|_
		imagePullSecrets?:    _|_
		image: repository?: _|_
	}
}

"keeps Dex on the hub, and keeps the KubeVela logo Secret 0.x made": test.#AddonRender & {
	addon: ".."
	expect: {
		application: spec: {
			policies: [{type: "topology", name: "deploy-dex", properties: clusters: ["local"]}] @contains()
		}
		components: "dex-resources": {
			type: "k8s-objects"
			properties: {
				objects: [{
					apiVersion: "v1"
					kind:       "Secret"
					metadata: {name: "kubevela-logo", namespace: "vela-system"}
					data: {
						"logo-light":    =~"^iVBORw0KGgo"
						"favicon-light": =~"^iVBORw0KGgo"
						"logo-dark":     =~"^iVBORw0KGgo"
						"favicon-dark":  =~"^iVBORw0KGgo"
					}
				}] @exact()
			}
		}
	}
}

"writes VelaUX's starting config before the chart, only where there is none": test.#AddonRender & {
	addon: ".."
	expect: {
		components: "dex-config-init-access": _initAccess
		application: spec: {
			components: [_initJob] @contains()
			policies: [{name: "dex-config-init-clean-up", type: "garbage-collect", properties: rules: [{selector: {componentTypes: ["task"], resourceTypes: ["Job"]}, propagation: "cascading"}]}] @contains()
		}
	}
}

// One assertion per list: two on the same list, with different attributes, leave only one checked.
"nothing the addon applies carries the config or a client secret": test.#AddonRender & {
	addon: ".."
	expect: application: spec: {
		components: [{properties: {
			objects: [{kind: "Secret", metadata: name: "dex-config"}] @contains()
		}}] @contains() @not()
	}
}

"the starting config is VelaUX's own, with a random client secret made in the pod": test.#AddonRender & {
	addon: ".."
	expect: application: spec: {
		components: [{
			name: =~"^dex-config-init-"
			properties: cmd: [_, _, =~"issuer: http://velaux.com/dex" & =~"http: 0.0.0.0:5556" & =~"type: kubernetes" & =~"inCluster: true" & =~"id: velaux" & =~"name: VelaUX" & =~"http://velaux.com/callback" & =~"enablePasswordDB: true" & !~"velaux-secret"]
		}] @contains()
	}
}

"configSecret names the Secret Dex mounts and the Job writes": test.#AddonRender & {
	addon: ".."
	parameter: configSecret: "dex-config-hub"
	expect: {
		components: dex: properties: values: configSecret: {create: false, name: "dex-config-hub"}
		components: "dex-config-init-access": _initAccess & {#secret: "dex-config-hub"}
		application: spec: {
			components: [_initJob & {#secret: "dex-config-hub"}] @contains()
		}
	}
}

"refuses a configSecret that isn't a Secret name": test.#AddonRender & {
	addon: ".."
	parameter: configSecret: "Dex_Config"
	expect: error:           =~#"invalid value "Dex_Config""#
}

"chartInstall false installs no chart and no Job, but still ships the connector Config template": test.#AddonRender & {
	addon: ".."
	parameter: chartInstall: false
	expect: {
		application: _noChart
		components: {
			dex?:                      _|_
			"dex-config-init-access"?: _|_
		}
		configTemplates: "config-template-dex-connector": metadata: labels: "config.oam.dev/scope": "system"
	}
}

"chartInstall false makes no config Job": test.#AddonRender & {
	addon: ".."
	parameter: chartInstall: false
	expect: application: spec: {
		components: [{name: =~"^dex-config-init-"}] @contains() @not()
	}
}

"ships the dex-connector Config template for the whole system, not sensitive, as VelaUX links it": test.#AddonRender & {
	addon: ".."
	expect: configTemplates: "config-template-dex-connector": {
		metadata: {
			namespace: "vela-system"
			labels: "config.oam.dev/scope": "system"
			annotations: {"config.oam.dev/sensitive": "false", "config.oam.dev/alias": "Dex Connector"}
		}
		data: template: =~"config.oam.dev/sub-type"
	}
}

"installWith flux renders a HelmRelease dex in vela-system, the name 0.x's had": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "flux"
	expect: components: dex: {
		type: "k8s-objects"
		dependsOn: [=~"^dex-config-init-[0-9a-f]{10}$"] @exact()
		properties: objects: [{
			kind: "HelmRepository"
			metadata: {name: "dex", namespace: "vela-system"}
			spec: url: "https://charts.dexidp.io"
		}, {
			apiVersion: "helm.toolkit.fluxcd.io/v2"
			kind:       "HelmRelease"
			metadata: {name: "dex", namespace: "vela-system"}
			spec: {
				releaseName:      "dex"
				targetNamespace:  "vela-system"
				storageNamespace: "vela-system"
				chart: spec: {chart: "dex", version: "0.26.0"}
				values: _look & {image: tag: "v2.46.1"}
				// The chart installs no CRDs, so nothing is kept.
				postRenderers?: _|_
			}
		}]
	}
}

"installWith argo renders an Argo CD Application dex": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "argo"
	expect: components: dex: {
		type: "k8s-objects"
		properties: objects: [{
			apiVersion: "argoproj.io/v1alpha1"
			kind:       "Application"
			metadata: {name: "dex", namespace: "argocd"}
			spec: {
				source: {
					repoURL:        "https://charts.dexidp.io"
					chart:          "dex"
					targetRevision: "0.26.0"
					helm: {releaseName: "dex", values: =~"name: dex-config" & =~"DEX_FRONTEND_DIR"}
				}
				destination: {server: "https://kubernetes.default.svc", namespace: "vela-system"}
			}
		}]
	}
}

"the vela installer keeps no CRDs, as the chart has none": test.#AddonRender & {
	addon: ".."
	expect: application: spec: {
		policies: [{name: "dex-keep-crds"}] @contains() @not()
	}
}

"a range within one 0.x minor installs the newest chart in it, on Dex's own image": test.#AddonRender & {
	addon: ".."
	parameter: version: "~0.26.0"
	expect: components: dex: properties: {
		chart: version: "~0.26.0"
		values: image?: _|_
	}
}

"a version other than 0.26.0 runs the chart's own Dex": test.#AddonRender & {
	addon: ".."
	parameter: version: "0.25.2"
	expect: components: dex: properties: {
		chart: version: "0.25.2"
		values: image?: _|_
	}
}

"refuses a chart older than 0.15.3, the oldest whose values the addon sets": test.#AddonRender & {
	addon: ".."
	parameter: version: "0.14.0"
	expect: error:      =~"version 0.14.0 is older than 0.15.3"
}

"a caret range on 0.x stays within its minor, as Helm reads it": test.#AddonRender & {
	addon: ".."
	parameter: version: "^0.26.0"
	expect: components: dex: properties: {
		chart: version: "^0.26.0"
		values: image?: _|_
	}
}

"refuses a range across 0.x minors": test.#AddonRender & {
	addon: ".."
	parameter: version: ">=0.25.0 <0.27.0"
	expect: error:      =~"spans more than one 0.x minor"
}

"refuses an unbounded range": test.#AddonRender & {
	addon: ".."
	parameter: version: ">=0.26.0"
	expect: error:      =~"no upper bound"
}

"accepts a major 1 chart, should one be published": test.#AddonRender & {
	addon: ".."
	parameter: version: "1.0.0"
	expect: components: dex: properties: chart: version: "1.0.0"
}

"replicas sets the Deployment's": test.#AddonRender & {
	addon: ".."
	parameter: replicas: 3
	expect: components: dex: properties: values: replicaCount: 3
}

"highAvailability adds a PodDisruptionBudget keeping one pod up": test.#AddonRender & {
	addon: ".."
	parameter: {replicas: 2, highAvailability: true}
	expect: components: dex: properties: values: podDisruptionBudget: {enabled: true, minAvailable: 1}
}

"refuses highAvailability with one replica": test.#AddonRender & {
	addon: ".."
	parameter: highAvailability: true
	expect: error:               =~"highAvailability needs replicas of 2 or more"
}

"monitoring adds a ServiceMonitor": test.#AddonRender & {
	addon: ".."
	parameter: monitoring: true
	expect: components: dex: properties: values: serviceMonitor: enabled: true
}

"connectorSecrets become environment variables from Secrets, after the frontend's": test.#AddonRender & {
	addon: ".."
	parameter: connectorSecrets: [
		{env: "GITHUB_CLIENT_SECRET", secret: "github-oauth", key: "clientSecret"},
		{env: "LDAP_BIND_PW", secret: "ldap", key: "password"},
	]
	expect: components: dex: properties: values: {
		envVars: [
			{name: "DEX_FRONTEND_DIR", value: "/srv/dex/web"},
			{name: "GITHUB_CLIENT_SECRET", valueFrom: secretKeyRef: {name: "github-oauth", key: "clientSecret"}},
			{name: "LDAP_BIND_PW", valueFrom: secretKeyRef: {name: "ldap", key: "password"}},
		] @exact()
	}
}

"refuses a connector secret variable that isn't a variable name": test.#AddonRender & {
	addon: ".."
	parameter: connectorSecrets: [{env: "GITHUB-SECRET", secret: "github-oauth", key: "clientSecret"}]
	expect: error: =~#"invalid value "GITHUB-SECRET""#
}

"refuses a connector secret variable given twice": test.#AddonRender & {
	addon: ".."
	parameter: connectorSecrets: [
		{env: "CLIENT_SECRET", secret: "github-oauth", key: "clientSecret"},
		{env: "CLIENT_SECRET", secret: "gitlab-oauth", key: "clientSecret"},
	]
	expect: error: =~"connectorSecrets sets CLIENT_SECRET twice"
}

"refuses a connector secret over the addon's own variable": test.#AddonRender & {
	addon: ".."
	parameter: connectorSecrets: [{env: "DEX_FRONTEND_DIR", secret: "web", key: "dir"}]
	expect: error: =~"connectorSecrets can't set DEX_FRONTEND_DIR"
}

"resources apply to the Dex container": test.#AddonRender & {
	addon: ".."
	parameter: resources: {requests: {cpu: "50m", memory: "64Mi"}, limits: memory: "256Mi"}
	expect: components: dex: properties: values: resources: {requests: {cpu: "50m", memory: "64Mi"}, limits: memory: "256Mi"}
}

"refuses cpu that is not a quantity": test.#AddonRender & {
	addon: ".."
	parameter: resources: requests: cpu: "lots"
	expect: error: =~"resources.requests.cpu: conflicting values \"lots\""
}

"placement reaches the Dex pod": test.#AddonRender & {
	addon: ".."
	parameter: {
		nodeSelector: pool: "system"
		tolerations: [{key: "dedicated", value: "system", effect: "NoSchedule"}]
		affinity: podAntiAffinity: preferredDuringSchedulingIgnoredDuringExecution: [{
			weight: 100
			podAffinityTerm: {topologyKey: "kubernetes.io/hostname", labelSelector: matchLabels: "app.kubernetes.io/name": "dex"}
		}]
		priorityClassName: "system-cluster-critical"
	}
	expect: components: dex: properties: values: {
		nodeSelector: pool: "system"
		tolerations: [{key: "dedicated", operator: "Equal", value: "system", effect: "NoSchedule"}]
		affinity: podAntiAffinity: preferredDuringSchedulingIgnoredDuringExecution: [{
			weight: 100
			podAffinityTerm: {topologyKey: "kubernetes.io/hostname", labelSelector: matchLabels: "app.kubernetes.io/name": "dex"}
		}]
		priorityClassName: "system-cluster-critical"
	}
}

"refuses a toleration effect Kubernetes does not have": test.#AddonRender & {
	addon: ".."
	parameter: tolerations: [{key: "dedicated", effect: "NoRun"}]
	expect: error: =~"tolerations.0.effect: conflicting values .*\"NoRun\""
}

"pulls Dex from a mirror with pull secrets, keeping the pinned tag": test.#AddonRender & {
	addon: ".."
	parameter: {imageRegistry: "registry.example.com/", imagePullSecrets: ["mirror-creds"]}
	expect: components: dex: properties: values: {
		image: {repository: "registry.example.com/dexidp/dex", tag: "v2.46.1"}
		imagePullSecrets: [{name: "mirror-creds"}]
	}
}

"values override what the parameters set": test.#AddonRender & {
	addon: ".."
	parameter: {replicas: 2, values: {replicaCount: 3, image: tag: "v2.46.0"}}
	expect: components: dex: properties: values: _look & {replicaCount: 3, image: tag: "v2.46.0"}
}

"values replace a whole list, connector secrets included": test.#AddonRender & {
	addon: ".."
	parameter: {
		connectorSecrets: [{env: "GITHUB_CLIENT_SECRET", secret: "github-oauth", key: "clientSecret"}]
		values: envVars: [{name: "EXTRA", value: "1"}]
	}
	expect: components: dex: properties: values: {
		envVars: [{name: "EXTRA", value: "1"}] @exact()
	}
}

"refuses an unknown installer": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "kustomize"
	expect: error:          =~"installWith"
}

"a releaseName renames the release": test.#AddonRender & {
	addon: ".."
	parameter: releaseName: "dex-hub"
	expect: components: dex: properties: release: name: "dex-hub"
}
