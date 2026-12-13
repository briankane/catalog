import "vela/test"

// The crate's install: an Application holding the v1alpha1 line's definitions, which Applications name as
// trivy-operator/v1alpha1/<name>.
_crateDefs: properties: objects: [{
	kind: "Application"
	metadata: name: "crate-trivy-operator"
	spec: components: [{
		properties: {
			objects: [
				for k, names in {
					WorkflowStepDefinition: ["scan-check", "image-check"]
					SourceDefinition: ["vulnerabilities"]
				} for n in names {
					kind: k
					metadata: name: "trivy-operator-v1alpha1-\(n)"
					spec: {crate: "trivy-operator", apiVersion: "v1alpha1"}
				},
			] @contains()
		}
	}]
}]

// The 12 CRD files the Job applies for a Trivy Operator release.
_crds: {
	_v:   string
	_url: *"https://raw.githubusercontent.com/aquasecurity/trivy-operator" | string
	let D = "\(_url)/v\(_v)/deploy/helm/crds/aquasecurity.github.io_"
	out: "\(D)clustercompliancereports.yaml \(D)clusterconfigauditreports.yaml \(D)clusterinfraassessmentreports.yaml \(D)clusterrbacassessmentreports.yaml \(D)clustersbomreports.yaml \(D)clustervulnerabilityreports.yaml \(D)configauditreports.yaml \(D)exposedsecretreports.yaml \(D)infraassessmentreports.yaml \(D)rbacassessmentreports.yaml \(D)sbomreports.yaml \(D)vulnerabilityreports.yaml"
}

// The Job applying the CRDs, before the chart, on every install and upgrade to a new version.
_crdsJob: {
	name: =~"^trivy-operator-crds-[0-9a-f]{10}$"
	type: "task"
	dependsOn: ["trivy-operator-crds-access"]
	properties: {
		image:   =~"^alpine/k8s:[0-9.]+@sha256:[0-9a-f]{64}$"
		restart: "OnFailure"
		env: [{name: "HOME", value: "/tmp"}, {name: "CRDS", value: string}, {name: "FIELD_MANAGER", value: "trivy-operator-addon"}] @exact()
	}
}

_scanners: ["vulnerabilityScannerEnabled", "exposedSecretScannerEnabled", "configAuditScannerEnabled", "rbacAssessmentScannerEnabled", "infraAssessmentScannerEnabled", "clusterComplianceEnabled", "sbomGenerationEnabled"]

"installs the trivy-operator chart 0.39.0 into trivy-system, without its CRDs, after a Job applies Trivy Operator 0.37.0's": test.#AddonRender & {
	addon: ".."
	expect: {
		components: "trivy-operator": {
			type: "helmchart"
			dependsOn: [=~"^trivy-operator-crds-[0-9a-f]{10}$"] @exact()
			properties: {
				chart: {source: "trivy-operator", repoURL: "https://aquasecurity.github.io/helm-charts", version: "0.39.0"}
				release: {name: "trivy-operator", namespace: "trivy-system"}
				options: includeCRDs: false
				values: {
					fullnameOverride:   "trivy-operator"
					targetNamespaces?:  _|_
					excludeNamespaces?: _|_
					operator: {
						for s in _scanners {"\(s)": true}
						scannerReportTTL:        "24h"
						scanJobsConcurrentLimit: 10
						scanJobTimeout:          "5m"
						builtInTrivyServer:      false
					}
					trivyOperator: {
						reportResourceLabels:        "app.oam.dev/name,app.oam.dev/component"
						excludeImages?:              _|_
						skipResourceByLabels?:       _|_
						scanJobNodeSelector?:        _|_
						scanJobTolerations?:         _|_
						scanJobAffinity?:            _|_
						scanJobPodPriorityClassName?: _|_
						scanJobPodTemplateContainerSecurityContext?: _|_
					}
					trivy: {
						command:        "image"
						ignoreUnfixed:  true
						severity:       "UNKNOWN,LOW,MEDIUM,HIGH,CRITICAL"
						existingSecret: false
						ignoreFile?:    _|_
						storageSize?:   _|_
						resources: {limits: memory: "1Gi"} @exact()
						dbRegistry?:    _|_
						image?:         _|_
					}
					compliance: {
						specs: ["k8s-cis-1.23", "k8s-nsa-1.0", "k8s-pss-baseline-0.1", "k8s-pss-restricted-0.1"] @exact()
						cron: "0 */6 * * *"
					}
					serviceMonitor: enabled: false
					global?:            _|_
					resources?:         _|_
					nodeSelector?:      _|_
					tolerations?:       _|_
					affinity?:          _|_
					priorityClassName?: _|_
					image?:             _|_
					nodeCollector?:     _|_
					policiesBundle?:    _|_
				}
			}
		}
		components: "crate-trivy-operator": _crateDefs
		application: spec: components: [_crdsJob & {properties: env: [_, {value: (_crds & {_v: "0.37.0"}).out}, _]}] @contains()
	}
}

"deploys the chart to every cluster, and the resource tree rules to the hub": test.#AddonRender & {
	addon: ".."
	expect: application: spec: {
		policies: [{
			name: "deploy-trivy-operator"
			type: "topology"
			properties: {clusterLabelSelector: {}, clusters?: _|_}
		}, {
			name: "deploy-trivy-operator-hub"
			type: "topology"
			properties: clusters: ["local"]
		}, {
			name: "trivy-operator-chart"
			type: "override"
			properties: selector: ["trivy-operator", "trivy-operator-crds-access", =~"^trivy-operator-crds-[0-9a-f]{10}$"]
		}, {
			name: "trivy-operator-hub"
			type: "override"
			properties: selector: ["trivy-operator-relation"]
		}, {
			name: "trivy-operator-crds-clean-up"
			type: "garbage-collect"
		}] @contains()
		workflow: steps: [{
			name: "install-owners"
			type: "trivy-operator-install-check"
		}, {
			name: "deploy"
			type: "deploy"
			properties: policies: ["deploy-trivy-operator", "trivy-operator-chart"]
		}, {
			name: "deploy-hub"
			type: "deploy"
			properties: policies: ["deploy-trivy-operator-hub", "trivy-operator-hub"]
		}, {
			name: "crate-trivy-operator"
			type: "apply-component"
		}]
	}
}

"the resource tree rules show trivy's reports under what it scanned": test.#AddonRender & {
	addon: ".."
	expect: components: "trivy-operator-relation": {
		type: "k8s-objects"
		properties: objects: [{
			apiVersion: "v1"
			kind:       "ConfigMap"
			metadata: {
				name:      "trivy-operator-relation"
				namespace: "vela-system"
				labels: {"rules.oam.dev/resources": "true", "rules.oam.dev/resource-format": "json"}
			}
			data: rules: #"[{"parentResourceType":{"group":"apps","kind":"ReplicaSet"},"childrenResourceType":[{"apiVersion":"aquasecurity.github.io/v1alpha1","kind":"VulnerabilityReport"},{"apiVersion":"aquasecurity.github.io/v1alpha1","kind":"ExposedSecretReport"},{"apiVersion":"aquasecurity.github.io/v1alpha1","kind":"ConfigAuditReport"}]},{"parentResourceType":{"group":"apps","kind":"StatefulSet"},"childrenResourceType":[{"apiVersion":"aquasecurity.github.io/v1alpha1","kind":"VulnerabilityReport"},{"apiVersion":"aquasecurity.github.io/v1alpha1","kind":"ExposedSecretReport"},{"apiVersion":"aquasecurity.github.io/v1alpha1","kind":"ConfigAuditReport"}]},{"parentResourceType":{"group":"apps","kind":"DaemonSet"},"childrenResourceType":[{"apiVersion":"aquasecurity.github.io/v1alpha1","kind":"VulnerabilityReport"},{"apiVersion":"aquasecurity.github.io/v1alpha1","kind":"ExposedSecretReport"},{"apiVersion":"aquasecurity.github.io/v1alpha1","kind":"ConfigAuditReport"}]},{"parentResourceType":{"group":"","kind":"Pod"},"childrenResourceType":[{"apiVersion":"aquasecurity.github.io/v1alpha1","kind":"VulnerabilityReport"},{"apiVersion":"aquasecurity.github.io/v1alpha1","kind":"ExposedSecretReport"},{"apiVersion":"aquasecurity.github.io/v1alpha1","kind":"ConfigAuditReport"}]}]"#
		}] @exact()
	}
}

"the CRDs Job's account may touch CustomResourceDefinitions only": test.#AddonRender & {
	addon: ".."
	expect: components: "trivy-operator-crds-access": properties: objects: [_, {
		kind: "ClusterRole"
		rules: [{apiGroups: ["apiextensions.k8s.io"], resources: ["customresourcedefinitions"]}] @exact()
	}, _] @exact()
}

"crdsURL points the Job at a mirror of the repository": test.#AddonRender & {
	addon: ".."
	parameter: crdsURL: "https://mirror.example.com/trivy-operator/"
	expect: application: spec: components: [_crdsJob & {properties: env: [_, {value: (_crds & {_v: "0.37.0", _url: "https://mirror.example.com/trivy-operator"}).out}, _]}] @contains()
}

// Chart 0.N.p carries Trivy Operator 0.(N-2).p, for every chart from 0.25.0 to 0.39.0.
_pairs: {
	"0.25.0": "0.23.0"
	"0.27.0": "0.25.0"
	"0.29.3": "0.27.3"
	"0.33.2": "0.31.2"
	"0.37.0": "0.35.0"
	"0.38.1": "0.36.1"
	"0.39.0": "0.37.0"
}

for c, a in _pairs {
	"chart \(c) applies Trivy Operator \(a)'s CRDs": test.#AddonRender & {
		addon: ".."
		parameter: version: c
		expect: {
			components: "trivy-operator": properties: chart: version: c
			application: spec: components: [_crdsJob & {properties: env: [_, {value: (_crds & {_v: a}).out}, _]}] @contains()
		}
	}
}

"refuses a chart older than 0.25.0": test.#AddonRender & {
	addon: ".."
	parameter: version: "0.24.1"
	expect: error:      =~"version 0\\.24\\.1 is older than 0\\.25\\.0"
}

"refuses a range on any installer, since the CRDs come from one release": test.#AddonRender & {
	addon: ".."
	parameter: {installWith: "flux", version: "~0.39.0"}
	expect: error: =~"version ~0\\.39\\.0 is a range, and the CRDs Job applies one release's CRDs: give an exact version"
}

"namespace moves the release": test.#AddonRender & {
	addon: ".."
	parameter: namespace: "security"
	expect: components: "trivy-operator": properties: release: namespace: "security"
}

"refuses a namespace name Kubernetes can't take": test.#AddonRender & {
	addon: ".."
	parameter: namespace: "Trivy_System"
	expect: error:        =~"Trivy_System"
}

"targetNamespaces and excludeNamespaces reach the chart joined": test.#AddonRender & {
	addon: ".."
	parameter: {targetNamespaces: ["shop", "payments"], excludeNamespaces: ["kube-*", "vela-system"]}
	expect: components: "trivy-operator": properties: values: {targetNamespaces: "shop,payments", excludeNamespaces: "kube-*,vela-system"}
}

for p, k in {
	vulnerabilities:   "vulnerabilityScannerEnabled"
	exposedSecrets:    "exposedSecretScannerEnabled"
	configAudit:       "configAuditScannerEnabled"
	rbacAssessment:    "rbacAssessmentScannerEnabled"
	infraAssessment:   "infraAssessmentScannerEnabled"
	clusterCompliance: "clusterComplianceEnabled"
	sbom:              "sbomGenerationEnabled"
} {
	"scanners.\(p) false turns \(k) off alone": test.#AddonRender & {
		addon: ".."
		parameter: scanners: "\(p)": false
		expect: components: "trivy-operator": properties: values: operator: {
			for s in _scanners {"\(s)": s != k}
		}
	}
}

"refuses a scanner trivy doesn't have": test.#AddonRender & {
	addon: ".."
	parameter: scanners: licenses: true
	expect: error: =~"licenses"
}

"minSeverity keeps that severity and above": test.#AddonRender & {
	addon: ".."
	parameter: minSeverity: "HIGH"
	expect: components: "trivy-operator": properties: values: trivy: severity: "HIGH,CRITICAL"
}

"refuses a severity trivy doesn't have": test.#AddonRender & {
	addon: ".."
	parameter: minSeverity: "SEVERE"
	expect: error:          =~"SEVERE"
}

"ignoreUnfixed false reports what has no fix too": test.#AddonRender & {
	addon: ".."
	parameter: ignoreUnfixed: false
	expect: components: "trivy-operator": properties: values: trivy: ignoreUnfixed: false
}

"ignoreVulnerabilities becomes trivy's ignore file": test.#AddonRender & {
	addon: ".."
	parameter: ignoreVulnerabilities: ["CVE-2024-3094", "AVD-KSV-0014"]
	expect: components: "trivy-operator": properties: values: trivy: ignoreFile: ["CVE-2024-3094", "AVD-KSV-0014"] @exact()
}

"excludeImages and skipLabels reach the operator joined": test.#AddonRender & {
	addon: ".."
	parameter: {excludeImages: ["docker.io/library/busybox:*", "*/pause:*"], skipLabels: ["trivy.example.com/skip", "team"]}
	expect: components: "trivy-operator": properties: values: trivyOperator: {
		excludeImages:        "docker.io/library/busybox:*,*/pause:*"
		skipResourceByLabels: "trivy.example.com/skip,team"
	}
}

"rescanInterval and concurrentScans reach the operator": test.#AddonRender & {
	addon: ".."
	parameter: {rescanInterval: "12h", concurrentScans: 3}
	expect: components: "trivy-operator": properties: values: operator: {scannerReportTTL: "12h", scanJobsConcurrentLimit: 3}
}

"refuses a rescanInterval that isn't a duration": test.#AddonRender & {
	addon: ".."
	parameter: rescanInterval: "daily"
	expect: error:             =~"daily"
}

"scanJobTimeout gives each scan Job longer before the operator kills it": test.#AddonRender & {
	addon: ".."
	parameter: scanJobTimeout: "20m"
	expect: components: "trivy-operator": properties: values: operator: scanJobTimeout: "20m"
}

"refuses a scanJobTimeout that isn't a duration": test.#AddonRender & {
	addon: ".."
	parameter: scanJobTimeout: "forever"
	expect: error:             =~"forever"
}

"scanMode filesystem scans the image on the node, as root": test.#AddonRender & {
	addon: ".."
	parameter: scanMode: "filesystem"
	expect: components: "trivy-operator": properties: values: {
		trivy: command: "filesystem"
		trivyOperator: scanJobPodTemplateContainerSecurityContext: {runAsUser: 0} @exact()
	}
}

"refuses a scanMode the addon doesn't offer": test.#AddonRender & {
	addon: ".."
	parameter: scanMode: "rootfs"
	expect: error:       =~"scanMode"
}

"values win over scanMode": test.#AddonRender & {
	addon: ".."
	parameter: {scanMode: "filesystem", values: trivyOperator: scanJobPodTemplateContainerSecurityContext: runAsUser: 1000}
	expect: components: "trivy-operator": properties: values: {
		trivy: command: "filesystem"
		trivyOperator: scanJobPodTemplateContainerSecurityContext: runAsUser: 1000
	}
}

"refuses no concurrent scans": test.#AddonRender & {
	addon: ".."
	parameter: concurrentScans: 0
	expect: error:              =~"concurrentScans"
}

"server runs the built-in Trivy server on a 5Gi claim": test.#AddonRender & {
	addon: ".."
	parameter: server: {}
	expect: components: "trivy-operator": properties: values: {
		operator: builtInTrivyServer: true
		trivy: {storageSize: "5Gi", storageClassName?: _|_}
	}
}

"server takes a size and a storage class": test.#AddonRender & {
	addon: ".."
	parameter: server: {storageSize: "20Gi", storageClassName: "fast"}
	expect: components: "trivy-operator": properties: values: trivy: {storageSize: "20Gi", storageClassName: "fast"}
}

"compliance picks the specs and when they run": test.#AddonRender & {
	addon: ".."
	parameter: compliance: {specs: ["k8s-cis-1.23", "eks-cis-1.4"], schedule: "0 2 * * *"}
	expect: components: "trivy-operator": properties: values: compliance: {specs: ["k8s-cis-1.23", "eks-cis-1.4"] @exact(), cron: "0 2 * * *"}
}

"refuses a compliance spec the chart doesn't ship": test.#AddonRender & {
	addon: ".."
	parameter: compliance: specs: ["k8s-cis-1.30"]
	expect: error: =~"k8s-cis-1\\.30"
}

"monitoring adds the chart's ServiceMonitor": test.#AddonRender & {
	addon: ".."
	parameter: monitoring: true
	expect: components: "trivy-operator": properties: values: serviceMonitor: enabled: true
}

"existingSecret leaves trivy's Secret to be made apart": test.#AddonRender & {
	addon: ".."
	parameter: existingSecret: true
	expect: components: "trivy-operator": properties: values: trivy: existingSecret: true
}

"resources reach the operator, scanJobResources each scan Job": test.#AddonRender & {
	addon: ".."
	parameter: {
		resources: {requests: {cpu: "50m", memory: "128Mi"}, limits: memory: "512Mi"}
		scanJobResources: {requests: {cpu: "200m", memory: "256M"}, limits: {cpu: 1, memory: "1Gi"}}
	}
	expect: components: "trivy-operator": properties: values: {
		resources: {requests: {cpu: "50m", memory: "128Mi"}, limits: memory: "512Mi"} @exact()
		trivy: resources: {requests: {cpu: "200m", memory: "256M"}, limits: {cpu: 1, memory: "1Gi"}} @exact()
	}
}

"each scan Job may use 1Gi by default, over the chart's 500M, which Trivy's database download goes past": test.#AddonRender & {
	addon: ".."
	expect: components: "trivy-operator": properties: values: trivy: resources: {limits: memory: "1Gi"} @exact()
}

"a scan Job memory limit given replaces the 1Gi": test.#AddonRender & {
	addon: ".."
	parameter: scanJobResources: limits: memory: "2Gi"
	expect: components: "trivy-operator": properties: values: trivy: resources: {limits: memory: "2Gi"} @exact()
}

"scan Job requests given keep the 1Gi limit": test.#AddonRender & {
	addon: ".."
	parameter: scanJobResources: {requests: memory: "256M", limits: cpu: "1"}
	expect: components: "trivy-operator": properties: values: trivy: resources: {requests: memory: "256M", limits: {cpu: "1", memory: "1Gi"}} @exact()
}

"values set the scan Job memory over the default": test.#AddonRender & {
	addon: ".."
	parameter: values: trivy: resources: limits: memory: "750M"
	expect: components: "trivy-operator": properties: values: trivy: resources: limits: memory: "750M"
}

"refuses a memory amount that isn't one": test.#AddonRender & {
	addon: ".."
	parameter: scanJobResources: limits: memory: "lots"
	expect: error: =~"lots"
}

"pod settings reach the operator and the scan Jobs, never the node collector": test.#AddonRender & {
	addon: ".."
	parameter: {
		nodeSelector: pool: "security"
		tolerations: [{key: "dedicated", value: "security", effect: "NoSchedule"}]
		priorityClassName: "low"
		affinity: nodeAffinity: requiredDuringSchedulingIgnoredDuringExecution: nodeSelectorTerms: [{matchExpressions: [{key: "pool", operator: "In", values: ["security"]}]}]
	}
	expect: components: "trivy-operator": properties: values: {
		nodeSelector: pool: "security"
		tolerations: [{key: "dedicated", operator: "Equal", value: "security", effect: "NoSchedule"}]
		priorityClassName: "low"
		affinity: nodeAffinity: requiredDuringSchedulingIgnoredDuringExecution: nodeSelectorTerms: [{matchExpressions: [{key: "pool"}]}]
		trivyOperator: {
			scanJobNodeSelector: pool: "security"
			scanJobTolerations: [{key: "dedicated", operator: "Equal", value: "security", effect: "NoSchedule"}]
			scanJobPodPriorityClassName: "low"
			scanJobAffinity: nodeAffinity: requiredDuringSchedulingIgnoredDuringExecution: nodeSelectorTerms: [{matchExpressions: [{key: "pool"}]}]
		}
		nodeCollector?: _|_
	}
}

"refuses an affinity term with no topology key": test.#AddonRender & {
	addon: ".."
	parameter: affinity: podAntiAffinity: requiredDuringSchedulingIgnoredDuringExecution: [{labelSelector: matchLabels: app: "trivy-operator"}]
	expect: error: =~"topologyKey"
}

"imageRegistry reaches every image, databaseRegistry the databases and checks": test.#AddonRender & {
	addon: ".."
	parameter: {imageRegistry: "registry.example.com/", databaseRegistry: "mirror.example.com"}
	expect: components: "trivy-operator": properties: values: {
		global: image: registry: "registry.example.com"
		trivy: {dbRegistry: "mirror.example.com", javaDbRegistry: "mirror.example.com"}
		policiesBundle: registry: "mirror.example.com"
	}
}

"imagePullSecrets reach the operator, and the first the Trivy and node collector images": test.#AddonRender & {
	addon: ".."
	parameter: imagePullSecrets: ["pull", "other"]
	expect: components: "trivy-operator": properties: values: {
		image: pullSecrets: [{name: "pull"}, {name: "other"}] @exact()
		trivy: image: imagePullSecret: "pull"
		nodeCollector: imagePullSecret: "pull"
	}
}

"values win over a parameter's mapping": test.#AddonRender & {
	addon: ".."
	parameter: {minSeverity: "HIGH", values: trivy: severity: "CRITICAL"}
	expect: components: "trivy-operator": properties: values: trivy: {severity: "CRITICAL", ignoreUnfixed: true}
}

"values win over what the addon always sets": test.#AddonRender & {
	addon: ".."
	parameter: values: trivyOperator: reportResourceLabels: "team"
	expect: components: "trivy-operator": properties: values: trivyOperator: reportResourceLabels: "team"
}

"values reach the chart where no parameter goes": test.#AddonRender & {
	addon: ".."
	parameter: values: operator: webhookBroadcastURL: "https://hooks.example.com/trivy"
	expect: components: "trivy-operator": properties: values: operator: {webhookBroadcastURL: "https://hooks.example.com/trivy", scannerReportTTL: "24h"}
}

"releaseName takes over a release of another name": test.#AddonRender & {
	addon: ".."
	parameter: releaseName: "my-trivy"
	expect: components: "trivy-operator": properties: release: name: "my-trivy"
}

"flux: a HelmRelease that skips the CRDs, after the Job, needing fluxcd 4": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "flux"
	expect: {
		components: "trivy-operator": {
			type: "k8s-objects"
			dependsOn: [=~"^trivy-operator-crds-[0-9a-f]{10}$"] @exact()
			properties: objects: [{
				kind: "HelmRepository"
				spec: url: "https://aquasecurity.github.io/helm-charts"
			}, {
				kind: "HelmRelease"
				metadata: name: "trivy-operator"
				spec: {
					targetNamespace: "trivy-system"
					releaseName:     "trivy-operator"
					chart: spec: {chart: "trivy-operator", version: "0.39.0"}
					install: crds: "Skip"
					values: trivy: ignoreUnfixed: true
				}
			}] @exact()
		}
		application: spec: components: [_crdsJob] @contains()
		plan: dependencies: [{name: "fluxcd", version: ">=4.0.0"}] @contains()
	}
}

"argo: an Argo CD Application that skips the CRDs, after the Job, needing argocd 1": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "argo"
	expect: {
		components: "trivy-operator": {
			dependsOn: [=~"^trivy-operator-crds-[0-9a-f]{10}$"] @exact()
			properties: objects: [{
				kind: "Application"
				metadata: name: "trivy-operator"
				spec: {
					source: {repoURL: "https://aquasecurity.github.io/helm-charts", chart: "trivy-operator", targetRevision: "0.39.0", helm: {skipCrds: true, values: =~"ignoreUnfixed: true"}}
					destination: namespace: "trivy-system"
				}
			}] @exact()
		}
		application: spec: components: [_crdsJob] @contains()
		plan: dependencies: [{name: "argocd", version: ">=1.0.0"}] @contains()
	}
}

"chartInstall false installs the definitions and the tree rules alone": test.#AddonRender & {
	addon: ".."
	parameter: chartInstall: false
	expect: {
		components: {
			"trivy-operator"?:             _|_
			"trivy-operator-crds-access"?: _|_
			"trivy-operator-relation": type: "k8s-objects"
			"crate-trivy-operator":        _crateDefs
		}
		application: spec: {
			components: [{type: "helmchart" | "task"}] @contains() @not()
			policies: [{name: "trivy-operator-crds-clean-up" | "trivy-operator-chart"}] @contains() @not()
			workflow: steps: [{name: "deploy-hub"}, {name: "crate-trivy-operator"}]
		}
	}
}

"named clusters replace every cluster, and the tree rules stay on the hub": test.#AddonRender & {
	addon: ".."
	parameter: clusters: ["prod-east", "local"]
	expect: application: spec: policies: [{
		name: "deploy-trivy-operator"
		properties: {clusters: ["prod-east", "local"], clusterLabelSelector?: _|_}
	}, {
		name: "deploy-trivy-operator-hub"
		properties: clusters: ["local"]
	}] @contains()
}

// 3.1.2's upgradeCRD: the CRDs Job applies the CRDs on every install and upgrade, whatever it says.
for v in [true, false] {
	"upgradeCRD \(v), carried from 3.1.2, is accepted and changes nothing": test.#AddonRender & {
		addon: ".."
		parameter: upgradeCRD: v
		expect: {
			components: "trivy-operator": properties: values: {upgradeCRD?: _|_, trivy: ignoreUnfixed: true}
			application: spec: components: [_crdsJob & {properties: env: [_, {value: (_crds & {_v: "0.37.0"}).out}, _]}] @contains()
		}
	}
}
