import "vela/test"

// The crate's install: an Application holding the v1alpha1 line's definitions, which Applications name as
// chaos-mesh/v1alpha1/<name>.
_crateDefs: properties: objects: [{
	kind: "Application"
	metadata: name: "crate-chaos-mesh"
	spec: components: [{
		properties: {
			objects: [
				for k, names in {
					TraitDefinition: ["schedule"]
					WorkflowStepDefinition: ["experiment"]
				} for n in names {
					kind: k
					metadata: name: "chaos-mesh-v1alpha1-\(n)"
					spec: {crate: "chaos-mesh", apiVersion: "v1alpha1"}
				},
			] @contains()
		}
	}]
}]

// The one CRD manifest Chaos Mesh publishes per release, holding all 23 CRDs.
_crds: {
	_v:   *"2.8.10" | string
	_url: *"https://raw.githubusercontent.com/chaos-mesh/chaos-mesh" | string
	out:  "\(_url)/v\(_v)/manifests/crd.yaml"
}

// The Job applying Chaos Mesh's CRDs, before the chart, on every install and upgrade.
_crdsJob: {
	name: =~"^chaos-mesh-crds-[0-9a-f]{10}$"
	type: "task"
	dependsOn: ["chaos-mesh-crds-access"]
	properties: {
		image:   =~"^alpine/k8s:[0-9.]+@sha256:[0-9a-f]{64}$"
		restart: "OnFailure"
		env: [{name: "HOME", value: "/tmp"}, {name: "CRDS", value: string}, {name: "FIELD_MANAGER", value: "chaos-mesh-addon"}] @exact()
	}
}

// What Argo CD leaves out of its diff: the certificates the chart generates on every render, the webhooks' caBundle
// that carries them, and the random rollme annotation that restarts the controller and daemon to load them.
_ignored: [
	{group: "", kind: "Secret", name: "chaos-mesh-webhook-certs", jsonPointers: ["/data"]},
	{group: "", kind: "Secret", name: "chaos-mesh-daemon-certs", jsonPointers: ["/data"]},
	{group: "", kind: "Secret", name: "chaos-mesh-daemon-client-certs", jsonPointers: ["/data"]},
	{group: "", kind: "Secret", name: "chaos-mesh-chaosd-client-certs", jsonPointers: ["/data"]},
	{group: "admissionregistration.k8s.io", kind: "MutatingWebhookConfiguration", name: "chaos-mesh-mutation", jqPathExpressions: [".webhooks[].clientConfig.caBundle"]},
	{group: "admissionregistration.k8s.io", kind: "ValidatingWebhookConfiguration", name: "chaos-mesh-validation", jqPathExpressions: [".webhooks[].clientConfig.caBundle"]},
	{group: "admissionregistration.k8s.io", kind: "ValidatingWebhookConfiguration", name: "chaos-mesh-validation-auth", jqPathExpressions: [".webhooks[].clientConfig.caBundle"]},
	{group: "apps", kind: "Deployment", name: "chaos-controller-manager", jsonPointers: ["/spec/template/metadata/annotations/rollme"]},
	{group: "apps", kind: "DaemonSet", name: "chaos-daemon", jsonPointers: ["/spec/template/metadata/annotations/rollme"]},
]

_crdNames: [
	"awschaos.chaos-mesh.org", "azurechaos.chaos-mesh.org", "blockchaos.chaos-mesh.org", "dnschaos.chaos-mesh.org",
	"gcpchaos.chaos-mesh.org", "httpchaos.chaos-mesh.org", "iochaos.chaos-mesh.org", "jvmchaos.chaos-mesh.org",
	"kernelchaos.chaos-mesh.org", "networkchaos.chaos-mesh.org", "physicalmachinechaos.chaos-mesh.org",
	"physicalmachines.chaos-mesh.org", "podchaos.chaos-mesh.org", "podhttpchaos.chaos-mesh.org",
	"podiochaos.chaos-mesh.org", "podnetworkchaos.chaos-mesh.org", "remoteclusters.chaos-mesh.org",
	"schedules.chaos-mesh.org", "statuschecks.chaos-mesh.org", "stresschaos.chaos-mesh.org", "timechaos.chaos-mesh.org",
	"workflownodes.chaos-mesh.org", "workflows.chaos-mesh.org",
]

"installs the chaos-mesh chart 2.8.10 into chaos-mesh on the hub, without its CRDs, after a Job applies them": test.#AddonRender & {
	addon: ".."
	expect: {
		components: "chaos-mesh": {
			type: "helmchart"
			dependsOn: [=~"^chaos-mesh-crds-[0-9a-f]{10}$"] @exact()
			properties: {
				chart: {source: "chaos-mesh", repoURL: "https://charts.chaos-mesh.org", version: "2.8.10"}
				release: {name: "chaos-mesh", namespace: "chaos-mesh"}
				options: includeCRDs: false
				values: {
					timezone:        "UTC"
					enableProfiling: false
					controllerManager: {
						replicaCount:          1
						targetNamespace:       "chaos-mesh"
						enableFilterNamespace: true
						podChaos: podFailure: pauseImage: "registry.k8s.io/pause:3.10"
					} @exact()
					chaosDaemon: {runtime: "containerd", socketPath: "/run/containerd/containerd.sock"} @exact()
					dashboard: {
						create:       true
						securityMode: true
						service: type:             "ClusterIP"
						persistentVolume: enabled: false
					} @exact()
					dnsServer: targetNamespace: "chaos-mesh"
					webhook: certManager: enabled: false
				} @exact()
			}
		}
		components: "chaos-mesh-extras"?: _|_
		components: "crate-chaos-mesh":   _crateDefs
		application: spec: {
			components: [_crdsJob & {properties: env: [_, {value: _crds.out}, _]}] @contains()
			policies: [
				{type: "topology", name: "deploy-chaos-mesh", properties: {clusters: ["local"]} @exact()},
				{name: "chaos-mesh-crds-clean-up", type: "garbage-collect"},
			] @contains()
		}
		plan: scenarios: {flux: false, argo: false, "cert-manager": false, "chaos-mesh-chart": true}
	}
}

"names all 23 CRDs for the owners check": test.#AddonRender & {
	addon: ".."
	expect: application: spec: workflow: {
		steps: [{name: "install-owners", properties: crdNames: _crdNames}] @contains()
	}
}

"the CRDs Job's account may touch CustomResourceDefinitions only": test.#AddonRender & {
	addon: ".."
	expect: components: "chaos-mesh-crds-access": properties: objects: [_, {
		kind: "ClusterRole"
		rules: [{apiGroups: ["apiextensions.k8s.io"], resources: ["customresourcedefinitions"]}] @exact()
	}, ...]
}

"crdsURL points the Job at a mirror in GitHub's layout": test.#AddonRender & {
	addon: ".."
	parameter: crdsURL: "https://mirror.example.com/chaos-mesh/"
	expect: application: spec: {
		components: [_crdsJob & {properties: env: [_, {value: (_crds & {_url: "https://mirror.example.com/chaos-mesh"}).out}, _]}] @contains()
	}
}

"version moves the chart and the CRDs together": test.#AddonRender & {
	addon: ".."
	parameter: version: "2.8.8"
	expect: {
		components: "chaos-mesh": properties: chart: version: "2.8.8"
		application: spec: {
			components: [_crdsJob & {properties: env: [_, {value: (_crds & {_v: "2.8.8"}).out}, _]}] @contains()
		}
	}
}

"refuses a range, since the CRDs Job applies one release's CRDs": test.#AddonRender & {
	addon: ".."
	parameter: version: "~2.8.0"
	expect: error:      =~"version ~2\\.8\\.0 is a range, and the CRDs Job applies one release's CRDs: give an exact version"
}

"refuses 2.7, whose supported Kubernetes ends at 1.28": test.#AddonRender & {
	addon: ".."
	parameter: version: "2.7.4"
	expect: error:      =~"version 2\\.7\\.4 is older than 2\\.8\\.0"
}

"refuses a chart major other than 2": test.#AddonRender & {
	addon: ".."
	parameter: version: "3.0.0"
	expect: error:      =~"version 3\\.0\\.0 is major 3: this addon has definitions for major 2"
}

// vela def test applies no upgrades: rules (kubevela#7969): the refused downgrade is proved on k3d.

"takes the chart forward a patch": test.#AddonRender & {
	addon: ".."
	previousParameters: version: "2.8.9"
	parameter: version:          "2.8.10"
	expect: components: "chaos-mesh": properties: chart: version: "2.8.10"
}

"namespace moves the release and the controller's target namespace": test.#AddonRender & {
	addon: ".."
	parameter: namespace: "chaos"
	expect: components: "chaos-mesh": properties: {
		release: namespace: "chaos"
		values: {
			controllerManager: targetNamespace: "chaos"
			dnsServer: targetNamespace:         "chaos"
		}
	}
}

"refuses a namespace name Kubernetes can't take": test.#AddonRender & {
	addon: ".."
	parameter: namespace: "Chaos_Mesh"
	expect: error:        =~"Chaos_Mesh"
}

// Upstream's socket for each runtime, from its Helm install guide.
_runtimes: {
	containerd: {runtime: "containerd", socketPath: "/run/containerd/containerd.sock"}
	k3s: {runtime: "containerd", socketPath: "/run/k3s/containerd/containerd.sock"}
	microk8s: {runtime: "containerd", socketPath: "/var/snap/microk8s/common/run/containerd.sock"}
	crio: {runtime: "crio", socketPath: "/var/run/crio/crio.sock"}
}

for r, want in _runtimes {
	"runtime \(r) points the daemon at its socket": test.#AddonRender & {
		addon: ".."
		parameter: runtime: r
		expect: components: "chaos-mesh": properties: values: chaosDaemon: want
	}
}

"refuses docker, which no supported Kubernetes runs": test.#AddonRender & {
	addon: ".."
	parameter: runtime: "docker"
	expect: error:      =~"docker"
}

"socketPath replaces the preset's socket, keeping its runtime": test.#AddonRender & {
	addon: ".."
	parameter: {runtime: "k3s", socketPath: "/run/custom/containerd.sock"}
	expect: components: "chaos-mesh": properties: values: chaosDaemon: {runtime: "containerd", socketPath: "/run/custom/containerd.sock"}
}

"refuses a socketPath that isn't absolute": test.#AddonRender & {
	addon: ".."
	parameter: socketPath: "run/containerd.sock"
	expect: error:         =~"run/containerd\\.sock"
}

"filterNamespaces false injects into every namespace": test.#AddonRender & {
	addon: ".."
	parameter: filterNamespaces: false
	expect: components: "chaos-mesh": properties: values: controllerManager: enableFilterNamespace: false
}

"timezone sets the zone Schedules run in": test.#AddonRender & {
	addon: ".."
	parameter: timezone: "Europe/Dublin"
	expect: components: "chaos-mesh": properties: values: timezone: "Europe/Dublin"
}

"dashboard false leaves the dashboard out": test.#AddonRender & {
	addon: ".."
	parameter: dashboard: enabled: false
	expect: components: "chaos-mesh": properties: values: dashboard: {create: false, securityMode: true, persistentVolume?: _|_}
}

"dashboard persistence keeps its history on a claim": test.#AddonRender & {
	addon: ".."
	parameter: dashboard: {persistence: true, size: "2Gi", storageClass: "local-path"}
	expect: components: "chaos-mesh": properties: values: dashboard: {
		persistentVolume: {enabled: true, size: "2Gi", storageClassName: "local-path"} @exact()
	}
}

"dashboard persistence with the cluster's default storage class": test.#AddonRender & {
	addon: ".."
	parameter: dashboard: persistence: true
	expect: components: "chaos-mesh": properties: values: dashboard: {
		persistentVolume: {enabled: true, size: "8Gi", storageClassName: ""} @exact()
	}
}

"refuses a dashboard size Kubernetes can't read": test.#AddonRender & {
	addon: ".."
	parameter: dashboard: {persistence: true, size: "eight gigs"}
	expect: error: =~"eight gigs"
}

"certManager has cert-manager issue the webhook and daemon certificates, and needs the cert-manager addon": test.#AddonRender & {
	addon: ".."
	parameter: certManager: true
	expect: {
		components: "chaos-mesh": properties: values: webhook: certManager: enabled: true
		plan: {
			scenarios: "cert-manager": true
			dependencies: [{name: "cert-manager", version: ">=3.0.0"}] @contains()
		}
	}
}

"certManager with chartInstall false needs nothing of cert-manager": test.#AddonRender & {
	addon: ".."
	parameter: {certManager: true, chartInstall: false}
	expect: plan: scenarios: "cert-manager": false
}

"monitoring adds PodMonitors for the controller and daemon, and for the dashboard": test.#AddonRender & {
	addon: ".."
	parameter: monitoring: true
	expect: components: "chaos-mesh-extras": {
		type: "k8s-objects"
		dependsOn: ["chaos-mesh"]
		properties: {
			objects: [{
				apiVersion: "monitoring.coreos.com/v1"
				kind:       "PodMonitor"
				metadata: {name: "chaos-mesh", namespace: "chaos-mesh"}
				spec: {
					selector: {
						matchLabels: "app.kubernetes.io/name": "chaos-mesh"
						matchExpressions: [{key: "app.kubernetes.io/component", operator: "In", values: ["controller-manager", "chaos-daemon"]}]
					}
					podMetricsEndpoints: [{port: "http", path: "/metrics"}] @exact()
				}
			}, {
				apiVersion: "monitoring.coreos.com/v1"
				kind:       "PodMonitor"
				metadata: {name: "chaos-dashboard", namespace: "chaos-mesh"}
				spec: {
					selector: matchLabels: {"app.kubernetes.io/name": "chaos-mesh", "app.kubernetes.io/component": "chaos-dashboard"}
					podMetricsEndpoints: [{port: "metric", path: "/metrics"}] @exact()
				}
			}] @exact()
		}
	}
}

"monitoring without the dashboard scrapes the controller and daemon alone": test.#AddonRender & {
	addon: ".."
	parameter: {monitoring: true, dashboard: enabled: false}
	expect: components: "chaos-mesh-extras": properties: {
		objects: [{metadata: name: "chaos-mesh"}] @exact()
	}
}

"replicas reach the controller manager": test.#AddonRender & {
	addon: ".."
	parameter: replicas: 3
	expect: components: "chaos-mesh": properties: values: controllerManager: replicaCount: 3
}

"refuses no replicas": test.#AddonRender & {
	addon: ".."
	parameter: replicas: 0
	expect: error:       =~"replicas"
}

"highAvailability adds a PodDisruptionBudget for the controller manager": test.#AddonRender & {
	addon: ".."
	parameter: {replicas: 2, highAvailability: true}
	expect: components: "chaos-mesh-extras": properties: {
		objects: [{
			apiVersion: "policy/v1"
			kind:       "PodDisruptionBudget"
			metadata: {name: "chaos-controller-manager", namespace: "chaos-mesh"}
			spec: {
				minAvailable: 1
				selector: {
					matchLabels: {"app.kubernetes.io/name": "chaos-mesh", "app.kubernetes.io/component": "controller-manager"} @exact()
				}
			} @exact()
		}] @exact()
	}
}

"refuses highAvailability with one replica": test.#AddonRender & {
	addon: ".."
	parameter: highAvailability: true
	expect: error:               =~"highAvailability needs replicas of 2 or more"
}

"resources reach the controller manager alone": test.#AddonRender & {
	addon: ".."
	parameter: resources: {requests: {cpu: "100m", memory: "512Mi"}, limits: memory: "1Gi"}
	expect: components: "chaos-mesh": properties: values: {
		controllerManager: {
			resources: {requests: {cpu: "100m", memory: "512Mi"}, limits: memory: "1Gi"} @exact()
		}
		dashboard: resources?:   _|_
		chaosDaemon: resources?: _|_
	}
}

"refuses a memory amount Kubernetes can't read": test.#AddonRender & {
	addon: ".."
	parameter: resources: requests: memory: "lots"
	expect: error: =~"lots"
}

"pod settings reach the controller, dashboard and DNS server, and tolerations the daemon too": test.#AddonRender & {
	addon: ".."
	parameter: {
		nodeSelector: pool: "system"
		tolerations: [{key: "dedicated", value: "system", effect: "NoSchedule"}]
		priorityClassName: "system-cluster-critical"
		affinity: nodeAffinity: requiredDuringSchedulingIgnoredDuringExecution: nodeSelectorTerms: [{matchExpressions: [{key: "pool", operator: "In", values: ["system"]}]}]
	}
	expect: components: "chaos-mesh": properties: values: {
		for c in ["controllerManager", "dashboard", "dnsServer"] {
			"\(c)": {
				nodeSelector: pool: "system"
				tolerations: [{key: "dedicated", operator: "Equal", value: "system", effect: "NoSchedule"}]
				priorityClassName: "system-cluster-critical"
				affinity: nodeAffinity: requiredDuringSchedulingIgnoredDuringExecution: nodeSelectorTerms: [{matchExpressions: [{key: "pool"}]}]
			}
		}
		chaosDaemon: {
			tolerations: [{key: "dedicated", operator: "Equal", value: "system", effect: "NoSchedule"}]
			nodeSelector?:      _|_
			affinity?:          _|_
			priorityClassName?: _|_
		}
	}
}

"refuses an affinity term with no topology key": test.#AddonRender & {
	addon: ".."
	parameter: affinity: podAntiAffinity: requiredDuringSchedulingIgnoredDuringExecution: [{labelSelector: matchLabels: app: "chaos"}]
	expect: error: =~"topologyKey"
}

"imageRegistry and imagePullSecrets reach every image": test.#AddonRender & {
	addon: ".."
	parameter: {imageRegistry: "registry.example.com/", imagePullSecrets: ["pull"]}
	expect: components: "chaos-mesh": properties: values: {
		images: registry: "registry.example.com"
		imagePullSecrets: [{name: "pull"}]
	}
}

"values win over a parameter's mapping": test.#AddonRender & {
	addon: ".."
	parameter: {replicas: 2, values: {controllerManager: replicaCount: 3, dashboard: service: type: "LoadBalancer"}}
	expect: components: "chaos-mesh": properties: values: {
		controllerManager: replicaCount: 3
		dashboard: service: type: "LoadBalancer"
	}
}

"values reach the chart where no parameter goes": test.#AddonRender & {
	addon: ".."
	parameter: values: dnsServer: create: false
	expect: components: "chaos-mesh": properties: values: dnsServer: create: false
}

"releaseName takes over a release of another name": test.#AddonRender & {
	addon: ".."
	parameter: releaseName: "chaos"
	expect: components: "chaos-mesh": properties: release: name: "chaos"
}

"flux: a HelmRelease that skips the CRDs, after the Job, needing fluxcd 4": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "flux"
	expect: {
		components: "chaos-mesh": {
			type: "k8s-objects"
			dependsOn: [=~"^chaos-mesh-crds-[0-9a-f]{10}$"] @exact()
			properties: {
				objects: [{
					kind: "HelmRepository"
					spec: url: "https://charts.chaos-mesh.org"
				}, {
					kind: "HelmRelease"
					metadata: name: "chaos-mesh"
					spec: {
						targetNamespace: "chaos-mesh"
						chart: spec: {chart: "chaos-mesh", version: "2.8.10"}
						install: crds: "Skip"
						values: chaosDaemon: runtime: "containerd"
					}
				}] @exact()
			}
		}
		application: spec: {
			components: [_crdsJob] @contains()
		}
		plan: {
			scenarios: flux: true
			dependencies: [{name: "fluxcd", version: ">=4.0.0"}] @contains()
		}
	}
}

"argo: an Argo CD Application that skips the CRDs and leaves the generated certificates out of its diff": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "argo"
	expect: {
		components: "chaos-mesh": {
			dependsOn: [=~"^chaos-mesh-crds-[0-9a-f]{10}$"] @exact()
			properties: {
				objects: [{
					kind: "Application"
					metadata: name: "chaos-mesh"
					spec: {
						source: {repoURL: "https://charts.chaos-mesh.org", chart: "chaos-mesh", targetRevision: "2.8.10", helm: {skipCrds: true, values: =~"socketPath: /run/containerd/containerd.sock"}}
						destination: namespace: "chaos-mesh"
						ignoreDifferences: _ignored
						syncPolicy: {
							syncOptions: ["RespectIgnoreDifferences=true"] @contains()
						}
					}
				}] @exact()
			}
		}
		plan: {
			scenarios: argo: true
			dependencies: [{name: "argocd", version: ">=1.0.0"}] @contains()
		}
	}
}

"chartInstall false ships the definitions alone, for a cluster already running Chaos Mesh": test.#AddonRender & {
	addon: ".."
	parameter: {chartInstall: false, monitoring: true}
	expect: {
		components: "crate-chaos-mesh": _crateDefs
		application: spec: {
			components: [{type: "helmchart" | "task"}] @contains() @not()
			policies: [{name: "chaos-mesh-crds-clean-up"}] @contains() @not()
		}
		components: "chaos-mesh-crds-access"?: _|_
		components: "chaos-mesh"?:             _|_
		components: "chaos-mesh-extras"?:      _|_
	}
}

"named clusters replace the hub": test.#AddonRender & {
	addon: ".."
	parameter: clusters: ["staging", "perf"]
	expect: application: spec: {
		policies: [{type: "topology", name: "deploy-chaos-mesh", properties: clusters: ["staging", "perf"]}] @contains()
	}
}

"the chart is refused below Kubernetes 1.33": test.#AddonRender & {
	addon: ".."
	facts: {vela: "v1.12.0", kubernetes: "v1.32.4"}
	expect: error: =~"Kubernetes >=1\\.33\\.0; the cluster is v1\\.32\\.4"
}

"chartInstall false installs the definitions alone below Kubernetes 1.33": test.#AddonRender & {
	addon: ".."
	parameter: chartInstall: false
	facts: {vela: "v1.12.0", kubernetes: "v1.32.4"}
	expect: plan: scenarios: "chaos-mesh-chart": false
}
