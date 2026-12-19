import "vela/test"

_a: addon: ".."

// --- the chart ---

"installs the kubescape-operator chart in kubescape without its crds/, after the namespace and the CRDs Job": test.#AddonRender & _a & {
	expect: components: kubescape: {
		dependsOn: [=~"^kubescape-crds-[0-9a-f]{10}$", "kubescape-namespace"] @exact()
		properties: {
			chart: {source: "kubescape-operator", repoURL: "https://kubescape.github.io/helm-charts", version: "1.43.0"}
			release: {name: "kubescape", namespace: "kubescape"}
			options: includeCRDs: false
		}
	}
}

"the CRDs Job applies the six crds/ files of the release, from GitHub": test.#AddonRender & _a & {
	expect: application: spec: {
		components: [{
			name: =~"^kubescape-crds-[0-9a-f]{10}$"
			properties: env: [{name: "HOME"}, {
				name: "CRDS"
				value: "https://raw.githubusercontent.com/kubescape/helm-charts/kubescape-operator-1.43.0/charts/kubescape-operator/crds/cluster-security-exception.crd.yaml https://raw.githubusercontent.com/kubescape/helm-charts/kubescape-operator-1.43.0/charts/kubescape-operator/crds/operator-command.crd.yaml https://raw.githubusercontent.com/kubescape/helm-charts/kubescape-operator-1.43.0/charts/kubescape-operator/crds/rules.crd.yaml https://raw.githubusercontent.com/kubescape/helm-charts/kubescape-operator-1.43.0/charts/kubescape-operator/crds/security-exception.crd.yaml https://raw.githubusercontent.com/kubescape/helm-charts/kubescape-operator-1.43.0/charts/kubescape-operator/crds/service-scan-result.crd.yaml https://raw.githubusercontent.com/kubescape/helm-charts/kubescape-operator-1.43.0/charts/dependency_chart/clustered-crds/crds/runtime-rule-binding.crd.yaml"
			}, {name: "FIELD_MANAGER", value: "kubescape-addon"}] @exact()
		}] @contains()
	}
}

"a mirror of the CRDs": test.#AddonRender & _a & {
	parameter: crdsURL: "https://mirror.example.com/kubescape/"
	expect: application: spec: {
		components: [{
			name: =~"^kubescape-crds-"
			properties: env: [{}, {value: =~"^https://mirror.example.com/kubescape/kubescape-operator-1.43.0/charts/kubescape-operator/crds/cluster-security-exception.crd.yaml "}, {}]
		}] @contains()
	}
}

"names every CRD the chart and the Job install, for the owners check": test.#AddonRender & _a & {
	expect: application: spec: workflow: {
		steps: [{
			name: "install-owners"
			properties: crdNames: [
				"clustersecurityexceptions.kubescape.io", "operatorcommands.kubescape.io", "rules.kubescape.io",
				"securityexceptions.kubescape.io", "servicesscanresults.kubescape.io", "runtimerulealertbindings.kubescape.io",
				"cloudproviderinfos.hostdata.kubescape.cloud", "cniinfos.hostdata.kubescape.cloud",
				"controlplaneinfos.hostdata.kubescape.cloud", "kernelversions.hostdata.kubescape.cloud",
				"kubeletinfos.hostdata.kubescape.cloud", "kubeproxyinfos.hostdata.kubescape.cloud",
				"linuxkernelvariables.hostdata.kubescape.cloud", "linuxsecurityhardeningstatuses.hostdata.kubescape.cloud",
				"openportslists.hostdata.kubescape.cloud", "osreleasefiles.hostdata.kubescape.cloud",
				"clustersandboxpolicies.kubescape.io", "sandboxgatewaynodestatuses.kubescape.io", "sandboxpolicies.kubescape.io",
				"sandboxpolicyclasses.kubescape.io", "sandboxpolicynodestatuses.kubescape.io", "seccompprofiles.kubescape.io",
			] @exact()
		}] @contains()
	}
}

"the namespace is privileged, for the node agent": test.#AddonRender & _a & {
	expect: components: "kubescape-namespace": properties: objects: [{
		kind: "Namespace"
		metadata: {
			name: "kubescape"
			labels: {
				"pod-security.kubernetes.io/enforce": "privileged"
				"pod-security.kubernetes.io/audit":   "privileged"
				"pod-security.kubernetes.io/warn":    "privileged"
			} @exact()
		}
	}] @exact()
}

"certificates are made at run time, never rendered": test.#AddonRender & _a & {
	expect: components: kubescape: properties: values: certificates: {strategy: "initContainer"} @exact()
}

"the scanners on by default, and what the addon keeps off": test.#AddonRender & _a & {
	expect: components: kubescape: properties: values: capabilities: {
		configurationScan:    "enable"
		vulnerabilityScan:    "enable"
		nodeScan:             "enable"
		relevancy:            "enable"
		runtimeObservability: "enable"
		networkPolicyService: "enable"
		runtimeDetection:     "disable"
		malwareDetection:     "disable"
		continuousScan:       "disable"
		riskAcceptance:       "enable"
		prometheusExporter:   "disable"
		autoUpgrading:        "disable"
		remediation:          "disable"
		manageWorkloads:      "disable"
		sandboxGateway:       "disable"
		sandboxPolicy:        "disable"
		sandboxSeccomp:       "disable"
		agentRuntimePosture:  "disable"
		syncSBOM:             "disable"
		sbomExport:           "disable"
	} @exact()
}

"every Secret in the cluster stays unread, the update check off, frameworks downloaded": test.#AddonRender & _a & {
	expect: components: kubescape: properties: values: {
		global: {enableClusterWideSecretAccess: false} @exact()
		kubescape: {skipUpdateCheck: true, downloadArtifacts: true}
		operator: env: [{name: "KS_SKIP_UPDATE_CHECK", value: "true"}] @exact()
		grypeOfflineDB: {enabled: false} @exact()
	}
}

"results stay in the cluster: no backend, no credentials": test.#AddonRender & _a & {
	expect: components: kubescape: properties: values: {
		server?:      _|_
		account?:     _|_
		accessKey?:   _|_
		credentials?: _|_
	}
	expect: components: {
		"kubescape-admin-copy-access"?: _|_
	}
}

"the scans run on their own schedules, not the chart's defaults": test.#AddonRender & _a & {
	expect: components: kubescape: properties: values: {
		kubescapeScheduler: {scanSchedule: "0 2 * * *"} @exact()
		kubevulnScheduler: {scanSchedule: "0 3 * * *"} @exact()
	}
}

"the cluster's name, frameworks, controls and namespaces": test.#AddonRender & _a & {
	parameter: {clusterName: "prod-eu", frameworks: ["nsa", "mitre"], excludeControls: ["C-0016"], includeNamespaces: ["shop", "billing"]}
	expect: components: kubescape: properties: values: {
		clusterName: "prod-eu"
		defaultFrameworks: ["nsa", "mitre"]
		excludeControls: ["C-0016"]
		includeNamespaces: "shop,billing"
		excludeNamespaces: "kubescape,kube-system,kube-public,kube-node-lease,vela-system"
	}
}

"local, scanning every framework, by default": test.#AddonRender & _a & {
	expect: components: kubescape: properties: values: {
		clusterName: "local"
		defaultFrameworks: [] @exact()
		excludeControls: [] @exact()
		includeNamespaces?: _|_
		chartDefaults: {"1.43.0": true} @exact()
	}
}

"each scanner switch": test.#AddonRender & _a & {
	parameter: scanners: {posture: false, vulnerabilities: false, nodes: false, relevancy: false, runtimeObservability: true, networkPolicies: false, runtimeDetection: true, malware: true, continuous: true}
	expect: components: kubescape: properties: values: capabilities: {
		configurationScan:    "disable"
		vulnerabilityScan:    "disable"
		nodeScan:             "disable"
		relevancy:            "disable"
		runtimeObservability: "enable"
		networkPolicyService: "disable"
		runtimeDetection:     "enable"
		malwareDetection:     "enable"
		continuousScan:       "enable"
	}
}

"refuses runtime detection without runtime observability": test.#AddonRender & _a & {
	parameter: scanners: {runtimeObservability: false, runtimeDetection: true}
	expect: error: =~"scanners.runtimeDetection alerts on behaviour outside what the node agent learned, and needs scanners.runtimeObservability on"
}

"refuses an unknown scanner": test.#AddonRender & _a & {
	parameter: scanners: sandbox: true
	expect: error: =~"sandbox"
}

"refuses a namespace both included and excluded": test.#AddonRender & _a & {
	parameter: {includeNamespaces: ["shop", "kube-system"]}
	expect: error: =~"includeNamespaces and excludeNamespaces both name kube-system"
}

"exceptions off: SecurityExceptions are not read": test.#AddonRender & _a & {
	parameter: exceptions: false
	expect: components: kubescape: properties: values: capabilities: riskAcceptance: "disable"
}

"registryCredentials lets the scanner read every Secret": test.#AddonRender & _a & {
	parameter: registryCredentials: true
	expect: components: kubescape: properties: values: global: enableClusterWideSecretAccess: true
}

"offline: no frameworks downloaded, the update check on, a database in the cluster": test.#AddonRender & _a & {
	parameter: offline: {updateCheck: true, downloadFrameworks: false, grypeOfflineDB: true}
	expect: components: kubescape: properties: values: {
		kubescape: {skipUpdateCheck: false, downloadArtifacts: false}
		operator: env?: _|_
		grypeOfflineDB: enabled: true
	}
}

"storage size and class": test.#AddonRender & _a & {
	parameter: storage: {size: "20Gi", storageClass: "fast"}
	expect: components: kubescape: properties: values: persistence: {size: {backingStorage: "20Gi"} @exact(), storageClass: "fast"} @exact()
}

"monitoring: ServiceMonitors and the exporter": test.#AddonRender & _a & {
	parameter: monitoring: true
	expect: components: kubescape: properties: values: {
		capabilities: prometheusExporter: "enable"
		kubescape: serviceMonitor: enabled: true
		nodeAgent: serviceMonitor: enabled: true
	}
}

// --- the backend ---

"a backend: the server, and the chart reading the credentials from the Secret the copy makes": test.#AddonRender & _a & {
	parameter: backend: server: "api.armosec.io"
	expect: {
		components: kubescape: properties: values: {
			server: "api.armosec.io"
			credentials: {cloudSecret: "kubescape-backend"} @exact()
			account?:   _|_
			accessKey?: _|_
		}
		components: "kubescape-namespace": properties: objects: [{kind: "Namespace"}, {
			kind: "Role"
			metadata: {name: "kubescape-admin-copy", namespace: "kubescape"}
			rules: [{resources: ["secrets"], resourceNames: ["kubescape-backend"], verbs: ["get", "update", "patch"]}, {}, {}]
		}, {kind: "RoleBinding", metadata: namespace: "kubescape"}] @exact()
		components: "kubescape-admin-copy-access": properties: objects: [{kind: "ServiceAccount"}, {
			kind: "Role"
			metadata: namespace: "vela-system"
			rules: [{resources: ["secrets"], resourceNames: ["kubescape-backend"], verbs: ["get"]}] @exact()
		}, {kind: "RoleBinding"}]
	}
}

"the copy Job copies the account and access key, and never sees them in its spec": test.#AddonRender & _a & {
	parameter: backend: {server: "api.armosec.io", secret: "armo"}
	expect: application: spec: {
		components: [{
			name: =~"^kubescape-admin-copy-[0-9a-f]{10}$"
			type: "task"
			properties: env: [{name: "HOME"}, {name: "SECRET", value: "armo"}, {name: "NAMESPACE", value: "kubescape"}, {name: "ROLE", value: "kubescape-admin-copy"}, {name: "KEYS", value: "account accessKey"}] @exact()
		}] @contains()
	}
}

"a backend whose credentials External Secrets keeps": test.#AddonRender & _a & {
	parameter: {
		backend: {server: "api.armosec.io", credentials: key: "kubescape/backend"}
		secretSource: "external-secrets"
		secretStore: name: "platform"
	}
	expect: {
		components: "kubescape-backend-secret-source": {
			dependsOn: ["kubescape-namespace"]
			properties: objects: [{
				kind: "ExternalSecret"
				metadata: {name: "kubescape-backend", namespace: "kubescape"}
				spec: data: [
					{secretKey: "account", remoteRef: {key: "kubescape/backend", property: "account"}},
					{secretKey: "accessKey", remoteRef: {key: "kubescape/backend", property: "accessKey"}},
				] @exact()
			}]
		}
		components: kubescape: dependsOn: [=~"^kubescape-crds-", "kubescape-namespace", "kubescape-backend-secret-source"] @exact()
		components: "kubescape-admin-copy-access"?: _|_
		plan: {
			scenarios: "external-secrets": true
			dependencies: [{name: "external-secrets", version: ">=1.0.0"}] @contains()
		}
	}
}

"refuses a backend address with a scheme": test.#AddonRender & _a & {
	parameter: backend: server: "https://api.armosec.io"
	expect: error: =~"https://api.armosec.io"
}

"refuses a backend server in values": test.#AddonRender & _a & {
	parameter: values: server: "api.armosec.io"
	expect: error: =~"values.server would turn on sending results to a backend"
}

"refuses an account in values": test.#AddonRender & _a & {
	parameter: values: account: "1234"
	expect: error: =~"values.account would put the backend's credentials in the Application"
}

"refuses an access key in values": test.#AddonRender & _a & {
	parameter: values: accessKey: "s3cr3t-key"
	expect: error: =~"values.accessKey would put the backend's credentials in the Application"
}

"refuses the credentials Secret in values": test.#AddonRender & _a & {
	parameter: values: credentials: cloudSecret: "mine"
	expect: error: =~"values.credentials.cloudSecret is the addon's to set"
}

"refuses a pull Secret's password in values": test.#AddonRender & _a & {
	parameter: values: imagePullSecret: {server: "r.example.com", username: "u", password: "p"}
	expect: error: =~"values.imagePullSecret.password would put a registry password in the Application"
}

"refuses a private registry's password in values": test.#AddonRender & _a & {
	parameter: values: imageScanning: privateRegistries: credentials: [{registry: "r.example.com", username: "u", password: "p"}]
	expect: error: =~"values.imageScanning.privateRegistries.credentials would put a registry password"
}

"refuses rendered certificates": test.#AddonRender & _a & {
	parameter: values: certificates: strategy: "template"
	expect: error: =~"values.certificates.strategy template would render the storage and webhook CA keys"
}

"refuses Kubescape's own upgrader": test.#AddonRender & _a & {
	parameter: values: capabilities: autoUpgrading: "enable"
	expect: error: =~"values.capabilities.autoUpgrading would run Kubescape's own Helm upgrader"
}

"refuses remediation": test.#AddonRender & _a & {
	parameter: values: capabilities: remediation: "enable"
	expect: error: =~"values.capabilities.remediation would give the operator write access to workloads"
}

"refuses managed workloads": test.#AddonRender & _a & {
	parameter: values: capabilities: manageWorkloads: "enable"
	expect: error: =~"values.capabilities.manageWorkloads would give the operator write access"
}

"takes empty backend values, as the chart's own defaults": test.#AddonRender & _a & {
	parameter: values: {server: "", account: "", accessKey: ""}
	expect: components: kubescape: properties: values: server: ""
}

"values win over a parameter they override": test.#AddonRender & _a & {
	parameter: values: kubescapeScheduler: scanSchedule: "30 1 * * *"
	expect: components: kubescape: properties: values: kubescapeScheduler: scanSchedule: "30 1 * * *"
}

// --- results, disable, checks ---

"whoever can view a namespace can view its scan summaries, and nothing more": test.#AddonRender & _a & {
	expect: components: "kubescape-results-view": {
		dependsOn: ["kubescape"] @contains()
		properties: objects: [{
			kind: "ClusterRole"
			metadata: {name: "kubescape-results-view", labels: {"rbac.authorization.k8s.io/aggregate-to-view": "true"} @exact()}
			rules: [{
				apiGroups: ["spdx.softwarecomposition.kubescape.io"]
				resources: ["workloadconfigurationscansummaries", "vulnerabilitymanifestsummaries"] @exact()
				verbs: ["get", "list", "watch"] @exact()
			}] @exact()
		}] @exact()
	}
}

"refuses deleting the in-use marker while a ClusterSecurityException exists": test.#AddonRender & _a & {
	expect: components: "kubescape-in-use-guard": {
		dependsOn: ["kubescape"] @contains()
		properties: objects: [{
			kind: "ValidatingAdmissionPolicy"
			metadata: name: "kubescape-in-use-clustersecurityexceptions"
			spec: {
				failurePolicy: "Fail"
				paramKind: {apiVersion: "kubescape.io/v1beta1", kind: "ClusterSecurityException"}
				matchConstraints: resourceRules: [{resources: ["configmaps"], operations: ["DELETE"], resourceNames: ["kubescape-in-use"]}]
				validations: [{
					expression:        "false"
					messageExpression: =~"^'ClusterSecurityException ' \\+ params\\.metadata\\.name \\+ ' exists: [^']*'$"
				}] @exact()
			}
		}, {
			kind: "ValidatingAdmissionPolicyBinding"
			spec: {
				validationActions: ["Deny"]
				paramRef: {selector: {}, parameterNotFoundAction: "Allow"} @exact()
				matchResources: namespaceSelector: matchLabels: "kubernetes.io/metadata.name": "kubescape"
			}
		}] @exact()
	}
}

"the marker goes first on disable": test.#AddonRender & _a & {
	expect: components: "kubescape-in-use": {
		dependsOn: ["kubescape-in-use-guard", "kubescape"] @contains()
		properties: objects: [{kind: "ConfigMap", metadata: {name: "kubescape-in-use", namespace: "kubescape"} @exact()}]
	}
}

"checks for another Kubescape, deploys in one step, waits for the storage, then the crate": test.#AddonRender & _a & {
	expect: application: spec: workflow: steps: [
		{name: "install-owners"},
		{name: "guard"},
		{name: "guard-clean-up"},
		{name: "deploy", properties: policies: ["deploy-kubescape", "kubescape-install"]},
		{name: "verify"},
		{name: "verify-clean-up"},
		{name: "crate-kubescape"},
	] @exact()
}

"the CRDs, chart's and Job's, stay on disable": test.#AddonRender & _a & {
	expect: application: spec: {
		policies: [{type: "garbage-collect", name: "kubescape-keep-crds", properties: {order: "dependency", rules: [{strategy: "never"}]}}] @contains()
	}
}

// --- clusters ---

"more than one cluster: each scanned under its own name, one cluster at a time": test.#AddonRender & _a & {
	parameter: clusters: ["local", "edge-1"]
	expect: application: spec: {
		policies: [
			{type: "topology", name: "deploy-kubescape", properties: clusters: ["local", "edge-1"]},
			{type: "override", name: "kubescape-values-edge-1", properties: components: [{name: "kubescape", properties: values: clusterName: "edge-1"}]},
		] @contains()
		workflow: steps: [{}, {}, {}, {name: "deploy-local"}, {name: "deploy-edge-1", properties: policies: ["deploy-kubescape-edge-1", "kubescape-install", "kubescape-values-edge-1"]}, {}, {}, {}] @exact()
	}
}

"one cluster named is scanned under its name": test.#AddonRender & _a & {
	parameter: clusters: ["edge-1"]
	expect: components: kubescape: properties: values: clusterName: "edge-1"
}

"refuses more than one cluster off vela": test.#AddonRender & _a & {
	parameter: {clusters: ["a", "b"], installWith: "argo"}
	expect: error: =~"clusters names 2 clusters, each scanned under its own name, which only installWith vela can set per cluster"
}

"refuses one clusterName for several clusters": test.#AddonRender & _a & {
	parameter: {clusters: ["a", "b"], clusterName: "x"}
	expect: error: =~"clusterName names one cluster, and clusters names 2"
}

"refuses attached migrations with several clusters": test.#AddonRender & _a & {
	parameter: {clusters: ["a", "b"], migration: attach: ["mine"]}
	expect: error: =~"migration.attach runs one deploy for every cluster"
}

// --- pods ---

"places the operator, scanners and storage, keeping the chart's linux selector": test.#AddonRender & _a & {
	parameter: {
		nodeSelector: pool: "system"
		tolerations: [{key: "system", operator: "Exists"}]
		priorityClassName: "platform"
		resources: kubevuln: {requests: {cpu: "300m", memory: "1000Mi"}, limits: memory: "3Gi"}
		imagePullSecrets: ["mirror"]
	}
	expect: components: kubescape: properties: values: {
		for c in ["kubescape", "operator", "kubevuln", "storage"] {
			(c): nodeSelector: {"kubernetes.io/os": "linux", pool: "system"} @exact()
		}
		customScheduling: {tolerations: [{key: "system", operator: "Exists"}], priorityClassName: "platform"} @exact()
		kubevuln: resources: {requests: {cpu: "300m", memory: "1000Mi"}, limits: memory: "3Gi"}
		imagePullSecrets: ["mirror"]
	}
}

// --- installers ---

"flux: a HelmRelease, and the fluxcd addon first": test.#AddonRender & _a & {
	parameter: installWith: "flux"
	expect: plan: {
		scenarios: flux: true
		dependencies: [{name: "fluxcd", version: ">=4.0.0"}] @contains()
	}
}

"argo: an Argo CD Application, and the argocd addon first": test.#AddonRender & _a & {
	parameter: installWith: "argo"
	expect: plan: {
		scenarios: argo: true
		dependencies: [{name: "argocd", version: ">=1.0.0"}] @contains()
	}
}

"chartInstall false installs the definitions alone": test.#AddonRender & _a & {
	parameter: chartInstall: false
	expect: components: {
		kubescape?:                _|_
		"kubescape-namespace"?:    _|_
		"kubescape-results-view"?: _|_
		"kubescape-in-use"?:       _|_
	}
}

// --- version ---

"another known minor, its CRDs from its own tag": test.#AddonRender & _a & {
	parameter: version: "1.42.0"
	expect: application: spec: {
		components: [{name: =~"^kubescape-crds-", properties: env: [{}, {value: =~"kubescape-operator-1.42.0/charts/kubescape-operator/crds/"}, {}]}] @contains()
	}
}

"refuses a version range": test.#AddonRender & _a & {
	parameter: version: "~1.43.0"
	expect: error: =~"1.43.0"
}

"refuses a minor this addon doesn't know the CRDs of": test.#AddonRender & _a & {
	parameter: version: "1.44.0"
	expect: error: =~"version 1.44.0 is not a kubescape-operator release this addon knows the CRDs of"
}

"refuses a version below 1.40": test.#AddonRender & _a & {
	parameter: version: "1.39.0"
	expect: error: =~"1.39.0"
}
