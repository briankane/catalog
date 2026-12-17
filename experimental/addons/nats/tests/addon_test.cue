import "vela/test"

// The crate's install: an Application holding the v1alpha1 line's definitions, which Applications name as
// nats/v1alpha1/<name>.
_crateDefs: properties: objects: [{
	kind: "Application"
	metadata: name: "crate-nats"
	spec: components: [{
		properties: {
			objects: [
				for k, names in {
					ComponentDefinition: ["stream", "key-value", "object-store", "account"]
					TraitDefinition: ["consumer"]
					SourceDefinition: ["connection"]
				} for n in names {
					kind: k
					metadata: name: "nats-v1alpha1-\(n)"
					spec: {crate: "nats", apiVersion: "v1alpha1"}
				},
			] @contains()
		}
	}]
}]

_crds: "https://raw.githubusercontent.com/nats-io/k8s"

// The Job applying NACK's CRDs, before either chart, on every install and upgrade to a new NACK.
_crdsJob: {
	name: =~"^nats-crds-[0-9a-f]{10}$"
	type: "task"
	dependsOn: ["nats-crds-access"]
	properties: {
		image:   =~"^alpine/k8s:[0-9.]+@sha256:[0-9a-f]{64}$"
		restart: "OnFailure"
		env: [{name: "HOME", value: "/tmp"}, {name: "CRDS", value: string}, {name: "FIELD_MANAGER", value: "nats-addon"}] @exact()
	}
}

_crdURL: {
	_v: *"0.36.0" | string
	_u: *_crds | string
	out: _crdsJob & {properties: env: [_, {value: "\(_u)/nack-\(_v)/helm/charts/nack/crds/crds.yml"}, _]}
}

"installs NATS 2.15.3 with JetStream, then NACK 0.36.0 in control-loop mode against it, after a Job applies NACK's CRDs": test.#AddonRender & {
	addon: ".."
	expect: {
		components: nats: {
			type: "helmchart"
			dependsOn: [=~"^nats-crds-[0-9a-f]{10}$"] @exact()
			properties: {
				chart: {source: "nats", repoURL: "https://nats-io.github.io/k8s/helm/charts/", version: "2.15.3"}
				release: {name: "nats", namespace: "nats"}
				options: includeCRDs: false
				values: {
					config: {
						cluster: {enabled: false} @exact()
						jetstream: {
							enabled: true
							fileStore: {enabled: true, pvc: {size: "10Gi"} @exact()} @exact()
							memoryStore: {enabled: false} @exact()
						} @exact()
						websocket: {enabled: false} @exact()
					} @exact()
					natsBox: {enabled: false} @exact()
					promExporter: {enabled: false, podMonitor: enabled: false} @exact()
				} @exact()
			}
		}
		components: nack: {
			type: "helmchart"
			dependsOn: [=~"^nats-crds-[0-9a-f]{10}$", "nats"] @exact()
			properties: {
				chart: {source: "nack", repoURL: "https://nats-io.github.io/k8s/helm/charts/", version: "0.36.0"}
				release: {name: "nack", namespace: "nats"}
				options: includeCRDs: false
				healthStatus: [{resource: {kind: "Deployment", name: "nack"}, condition: type: "Available"}]
				values: {
					jetstream: {
						controlLoop: true
						nats: {url: "nats://nats.nats.svc:4222"} @exact()
					} @exact()
					useLegacyNames: true
					namespaced:     false
				} @exact()
			}
		}
		components: "crate-nats": _crateDefs
		application: spec: {
			components: [_crdURL.out] @contains()
			policies: [
				{type: "topology", name: "deploy-nats", properties: {clusterLabelSelector: {}, clusters?: _|_}},
				{name: "nats-crds-clean-up", type: "garbage-collect", properties: rules: [{selector: {componentTypes: ["task"], resourceTypes: ["Job"]}, propagation: "cascading"}]},
				// NACK goes before NATS on disable, so it can finalize what it made while NATS still runs.
				{name: "nats-keep-crds", type: "garbage-collect", properties: order: "dependency"},
			] @contains()
		}
	}
}

"the owners check reads NACK's six CRDs by name": test.#AddonRender & {
	addon: ".."
	expect: application: spec: workflow: steps: [{
		name: "install-owners"
		properties: crdNames: [
			"accounts.jetstream.nats.io",
			"consumers.jetstream.nats.io",
			"keyvalues.jetstream.nats.io",
			"objectstores.jetstream.nats.io",
			"streams.jetstream.nats.io",
			"streamtemplates.jetstream.nats.io",
		] @exact()
	}] @contains()
}

"the CRDs Job's account may touch CustomResourceDefinitions only": test.#AddonRender & {
	addon: ".."
	expect: components: "nats-crds-access": properties: objects: [{
		kind: "ServiceAccount"
		metadata: {name: "nats-crds", namespace: "vela-system"}
	}, {
		kind: "ClusterRole"
		rules: [{apiGroups: ["apiextensions.k8s.io"], resources: ["customresourcedefinitions"], verbs: ["get", "list", "create", "patch", "update"]}] @exact()
	}, {
		kind: "ClusterRoleBinding"
		subjects: [{kind: "ServiceAccount", name: "nats-crds", namespace: "vela-system"}]
	}] @exact()
}

"nackVersion moves NACK and the CRDs the Job applies": test.#AddonRender & {
	addon: ".."
	parameter: nackVersion: "0.35.0"
	expect: {
		components: nack: properties: chart: version: "0.35.0"
		components: nats: properties: chart: version: "2.15.3"
		application: spec: components: [(_crdURL & {_v: "0.35.0"}).out] @contains()
	}
}

"crdsURL points the Job at a mirror": test.#AddonRender & {
	addon: ".."
	parameter: crdsURL: "https://mirror.example.com/nats-k8s/"
	expect: application: spec: components: [(_crdURL & {_u: "https://mirror.example.com/nats-k8s"}).out] @contains()
}

"refuses a NACK older than 0.34.0, whose CRDs lack the 2.14 fields": test.#AddonRender & {
	addon: ".."
	parameter: nackVersion: "0.33.2"
	expect: error: =~"nackVersion 0\\.33\\.2 is older than 0\\.34\\.0"
}

"refuses a NACK version range, since the Job applies one release's CRDs": test.#AddonRender & {
	addon: ".."
	parameter: nackVersion: "~0.36.0"
	expect: error: =~"~0\\.36\\.0"
}

"an older 2.x server": test.#AddonRender & {
	addon: ".."
	parameter: version: "2.14.6"
	expect: components: nats: properties: chart: version: "2.14.6"
}

"refuses a server version range, since the CRDs Job needs one exact install": test.#AddonRender & {
	addon: ".."
	parameter: version: "~2.15.0"
	expect: error: =~"version ~2\\.15\\.0 is a range, and the CRDs Job applies one release's CRDs: give an exact version"
}

"refuses a chart older than 2.12.1": test.#AddonRender & {
	addon: ".."
	parameter: version: "2.12.0"
	expect: error: =~"version 2\\.12\\.0 is older than 2\\.12\\.1, the oldest this addon supports"
}

"refuses the 1.x chart line": test.#AddonRender & {
	addon: ".."
	parameter: version: "1.3.16"
	expect: error: =~"version 1\\.3\\.16 is major 1: this addon has definitions for major 2"
}

"namespace moves both releases, and NACK's URL with them": test.#AddonRender & {
	addon: ".."
	parameter: namespace: "messaging"
	expect: {
		components: nats: properties: release: namespace: "messaging"
		components: nack: properties: {
			release: namespace: "messaging"
			values: jetstream: nats: url: "nats://nats.messaging.svc:4222"
		}
	}
}

"replicas 3 clusters the servers": test.#AddonRender & {
	addon: ".."
	parameter: replicas: 3
	expect: components: nats: properties: values: config: cluster: {enabled: true, replicas: 3} @exact()
}

"replicas 1 leaves clustering off": test.#AddonRender & {
	addon: ".."
	parameter: replicas: 1
	expect: components: nats: properties: values: config: cluster: {enabled: false} @exact()
}

"refuses two servers, which lose JetStream's quorum with either": test.#AddonRender & {
	addon: ".."
	parameter: replicas: 2
	expect: error: =~"replicas 2: JetStream needs a majority of its servers up"
}

"refuses four servers too": test.#AddonRender & {
	addon: ".."
	parameter: replicas: 4
	expect: error: =~"replicas 4: JetStream needs a majority of its servers up"
}

"values win over replicas' cluster size": test.#AddonRender & {
	addon: ".."
	parameter: {replicas: 3, values: nats: config: cluster: replicas: 5}
	expect: components: nats: properties: values: config: cluster: {enabled: true, replicas: 5}
}

"values reach a chart where no parameter goes, and nothing else changes": test.#AddonRender & {
	addon: ".."
	parameter: values: nats: config: merge: max_payload: "<< 8MB >>"
	expect: components: nats: properties: values: {
		config: {
			merge: {max_payload: "<< 8MB >>"} @exact()
			cluster: {enabled: false} @exact()
		}
		natsBox: {enabled: false} @exact()
	}
}

"refuses values keyed by a chart the addon doesn't install": test.#AddonRender & {
	addon: ".."
	parameter: values: jetstream: enabled: true
	expect: error: =~"values is keyed by chart on this addon: jetstream is not one of nats, nack"
}

"storage sizes the file store and picks its class": test.#AddonRender & {
	addon: ".."
	parameter: storage: {size: "50Gi", storageClassName: "fast"}
	expect: components: nats: properties: values: config: jetstream: fileStore: {enabled: true, pvc: {size: "50Gi", storageClassName: "fast"} @exact()} @exact()
}

"memory storage turns the file store off, at 1Gi unless sized": test.#AddonRender & {
	addon: ".."
	parameter: storage: type: "memory"
	expect: components: nats: properties: values: config: jetstream: {
		enabled: true
		fileStore: {enabled: false} @exact()
		memoryStore: {enabled: true, maxSize: "1Gi"} @exact()
	} @exact()
}

"memory storage sized": test.#AddonRender & {
	addon: ".."
	parameter: storage: {type: "memory", size: "2Gi"}
	expect: components: nats: properties: values: config: jetstream: memoryStore: {enabled: true, maxSize: "2Gi"} @exact()
}

"refuses a storage class on memory storage": test.#AddonRender & {
	addon: ".."
	parameter: storage: {type: "memory", storageClassName: "fast"}
	expect: error: =~"storageClassName is for file storage"
}

"refuses a size Kubernetes can't read": test.#AddonRender & {
	addon: ".."
	parameter: storage: size: "lots"
	expect: error: =~"lots"
}

"auth mounts the Secret into the server and includes its auth.conf, and nothing else": test.#AddonRender & {
	addon: ".."
	parameter: auth: secret: "nats-auth"
	expect: {
		components: nats: properties: values: {
			config: merge: {"00$include": "../nats-auth/auth.conf"} @exact()
			podTemplate: {patch: [{op: "add", path: "/spec/volumes/-", value: {name: "nats-auth", secret: secretName: "nats-auth"}}] @exact()} @exact()
			container: {patch: [{op: "add", path: "/volumeMounts/-", value: {name: "nats-auth", mountPath: "/etc/nats-auth", readOnly: true}}] @exact()} @exact()
		}
		components: nack: properties: values: jetstream: nats: {url: "nats://nats.nats.svc:4222"} @exact()
	}
}

"refuses an auth Secret name Kubernetes can't use": test.#AddonRender & {
	addon: ".."
	parameter: auth: secret: "Nats_Auth"
	expect: error: =~"Nats_Auth"
}

"tls serves clients over TLS, and NACK connects with it": test.#AddonRender & {
	addon: ".."
	parameter: tls: secret: "nats-tls"
	expect: {
		components: nats: properties: values: config: nats: {tls: {enabled: true, secretName: "nats-tls"} @exact()} @exact()
		components: nack: properties: values: jetstream: {
			nats: url: "tls://nats.nats.svc:4222"
			tls: {enabled: true, secretName: "nats-tls"} @exact()
		}
	}
}

"websocket opens the WebSocket port for browser clients": test.#AddonRender & {
	addon: ".."
	parameter: websocket: true
	expect: components: nats: properties: values: config: websocket: {enabled: true} @exact()
}

"monitoring runs the exporter with a PodMonitor": test.#AddonRender & {
	addon: ".."
	parameter: monitoring: true
	expect: components: nats: properties: values: promExporter: {enabled: true, podMonitor: enabled: true} @exact()
}

"natsBox runs the CLI pod": test.#AddonRender & {
	addon: ".."
	parameter: natsBox: true
	expect: components: nats: properties: values: natsBox: {enabled: true} @exact()
}

"resources reach the servers, controllerResources NACK": test.#AddonRender & {
	addon: ".."
	parameter: {
		resources: {requests: {cpu: "500m", memory: "1Gi"}, limits: memory: "2Gi"}
		controllerResources: requests: {cpu: "50m", memory: "64Mi"}
	}
	expect: {
		components: nats: properties: values: container: {resources: {requests: {cpu: "500m", memory: "1Gi"}, limits: memory: "2Gi"}} @exact()
		components: nack: properties: values: resources: {requests: {cpu: "50m", memory: "64Mi"}} @exact()
	}
}

"refuses a memory request Kubernetes can't read": test.#AddonRender & {
	addon: ".."
	parameter: resources: requests: memory: "lots"
	expect: error: =~"lots"
}

"pod placement reaches the servers and NACK": test.#AddonRender & {
	addon: ".."
	parameter: {
		nodeSelector: pool: "platform"
		tolerations: [{key: "platform", operator: "Exists"}]
		affinity: podAntiAffinity: requiredDuringSchedulingIgnoredDuringExecution: [{labelSelector: matchLabels: app: "nats", topologyKey: "kubernetes.io/hostname"}]
		priorityClassName: "system-cluster-critical"
	}
	expect: {
		components: nats: properties: values: podTemplate: {merge: spec: {
			nodeSelector: pool: "platform"
			tolerations: [{key: "platform", operator: "Exists"}]
			affinity: podAntiAffinity: requiredDuringSchedulingIgnoredDuringExecution: [{topologyKey: "kubernetes.io/hostname"}]
			priorityClassName: "system-cluster-critical"
		}} @exact()
		components: nack: properties: values: {
			nodeSelector: pool: "platform"
			tolerations: [{key: "platform", operator: "Exists"}]
			affinity: podAntiAffinity: requiredDuringSchedulingIgnoredDuringExecution: [{topologyKey: "kubernetes.io/hostname"}]
			priorityClassName: "system-cluster-critical"
		}
	}
}

"pod placement and auth share the server's pod template": test.#AddonRender & {
	addon: ".."
	parameter: {auth: secret: "nats-auth", nodeSelector: pool: "platform"}
	expect: components: nats: properties: values: podTemplate: {
		merge: spec: nodeSelector: pool: "platform"
		patch: [{op: "add", path: "/spec/volumes/-"}]
	} @exact()
}

"refuses an affinity term with no topology key": test.#AddonRender & {
	addon: ".."
	parameter: affinity: podAntiAffinity: requiredDuringSchedulingIgnoredDuringExecution: [{labelSelector: matchLabels: app: "x"}]
	expect: error: =~"topologyKey"
}

"imageRegistry and imagePullSecrets reach every image: server, reloader, exporter, nats-box and NACK": test.#AddonRender & {
	addon: ".."
	parameter: {imageRegistry: "registry.example.com/", imagePullSecrets: ["mirror-creds"]}
	expect: {
		components: nats: properties: values: global: {image: {registry: "registry.example.com", pullSecretNames: ["mirror-creds"]} @exact()} @exact()
		components: nack: properties: values: {
			jetstream: image: {registry: "registry.example.com"} @exact()
			imagePullSecrets: [{name: "mirror-creds"}] @exact()
		}
	}
}

"server false installs NACK alone, against natsURL": test.#AddonRender & {
	addon: ".."
	parameter: {server: false, natsURL: "nats://nats.messaging.svc:4222"}
	expect: {
		components: nats?: _|_
		components: nack: {
			dependsOn: [=~"^nats-crds-[0-9a-f]{10}$"] @exact()
			properties: values: jetstream: nats: {url: "nats://nats.messaging.svc:4222"} @exact()
		}
	}
}

"server false takes a releaseName, with one chart": test.#AddonRender & {
	addon: ".."
	parameter: {server: false, natsURL: "nats://nats.messaging.svc:4222", releaseName: "jetstream-controller"}
	expect: components: nack: properties: release: name: "jetstream-controller"
}

"refuses releaseName with both charts": test.#AddonRender & {
	addon: ".."
	parameter: releaseName: "my-nats"
	expect: error: =~"releaseName names one release, and this addon installs 2 charts \\(nats, nack\\): leave it unset"
}

"refuses server false without natsURL": test.#AddonRender & {
	addon: ".."
	parameter: server: false
	expect: error: =~"server false runs NACK alone, which needs natsURL: the NATS it manages streams on"
}

"refuses natsURL beside the addon's own server": test.#AddonRender & {
	addon: ".."
	parameter: natsURL: "nats://elsewhere:4222"
	expect: error: =~"natsURL is for server false: with the addon's own server, NACK connects to it"
}

"refuses a natsURL that isn't a NATS URL": test.#AddonRender & {
	addon: ".."
	parameter: {server: false, natsURL: "http://nats:4222"}
	expect: error: =~"http://nats:4222"
}

"refuses a namespace Kubernetes can't use": test.#AddonRender & {
	addon: ".."
	parameter: namespace: "NATS"
	expect: error: =~"NATS"
}

"flux: a HelmRelease per chart, NACK's waiting on NATS's, after the Job, needing fluxcd 4": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "flux"
	expect: {
		components: nats: {
			type: "k8s-objects"
			dependsOn: [=~"^nats-crds-[0-9a-f]{10}$"] @exact()
			properties: objects: [{
				kind: "HelmRepository"
				spec: url: "https://nats-io.github.io/k8s/helm/charts/"
			}, {
				kind: "HelmRelease"
				metadata: name: "nats"
				spec: {
					releaseName:     "nats"
					targetNamespace: "nats"
					chart: spec: {chart: "nats", version: "2.15.3"}
					install: crds: "Skip"
					values: config: jetstream: enabled: true
				}
			}] @exact()
		}
		components: nack: {
			type: "k8s-objects"
			dependsOn: [=~"^nats-crds-[0-9a-f]{10}$", "nats"] @exact()
			properties: objects: [{
				kind: "HelmRelease"
				metadata: name: "nack"
				spec: {
					releaseName:     "nack"
					targetNamespace: "nats"
					chart: spec: {chart: "nack", version: "0.36.0"}
					dependsOn: [{name: "nats", namespace: "vela-system"}]
					install: crds: "Skip"
					values: jetstream: controlLoop: true
				}
			}] @exact()
		}
		application: spec: components: [_crdsJob] @contains()
		// NACK goes before the NATS servers it manages streams on, on disable.
		application: spec: policies: [{name: "nats-gc-order", type: "garbage-collect", properties: order: "dependency"}] @contains()
		plan: dependencies: [{name: "fluxcd", version: ">=4.0.0"}] @contains()
	}
}

"argo: an Argo CD Application per chart, after the Job, needing argocd 1": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "argo"
	expect: {
		components: nats: {
			dependsOn: [=~"^nats-crds-[0-9a-f]{10}$"] @exact()
			properties: objects: [{
				kind: "Application"
				metadata: name: "nats"
				spec: {
					source: {repoURL: "https://nats-io.github.io/k8s/helm/charts/", chart: "nats", targetRevision: "2.15.3", helm: {releaseName: "nats", skipCrds: true, values: =~"enabled: true"}}
					destination: namespace: "nats"
				}
			}] @exact()
		}
		components: nack: {
			dependsOn: [=~"^nats-crds-[0-9a-f]{10}$", "nats"] @exact()
			properties: objects: [{
				kind: "Application"
				metadata: name: "nack"
				spec: {
					source: {chart: "nack", targetRevision: "0.36.0", helm: {releaseName: "nack", skipCrds: true, values: =~"controlLoop: true"}}
					destination: namespace: "nats"
				}
			}] @exact()
		}
		application: spec: components: [_crdsJob] @contains()
		plan: dependencies: [{name: "argocd", version: ">=1.0.0"}] @contains()
	}
}

"chartInstall false ships the definitions alone": test.#AddonRender & {
	addon: ".."
	parameter: chartInstall: false
	expect: {
		components: "crate-nats": _crateDefs
		application: spec: {
			components: [{type: "helmchart" | "task"}] @contains() @not()
			policies: [{name: "nats-crds-clean-up"}] @contains() @not()
		}
		components: "nats-crds-access"?: _|_
		components: nats?:               _|_
		components: nack?:               _|_
	}
}

"named clusters replace every cluster": test.#AddonRender & {
	addon: ".."
	parameter: clusters: ["local"]
	expect: application: spec: policies: [{type: "topology", name: "deploy-nats", properties: {clusters: ["local"], clusterLabelSelector?: _|_}}] @contains()
}

"refused below Kubernetes 1.33": test.#AddonRender & {
	addon: ".."
	facts: {vela: "v1.12.0", kubernetes: "v1.32.4"}
	expect: error: =~"1\\.33"
}

"flux without the servers: NACK's component holds the repository and its HelmRelease": test.#AddonRender & {
	addon: ".."
	parameter: {installWith: "flux", server: false, natsURL: "nats://nats.messaging.svc:4222"}
	expect: components: {
		nats?: _|_
		nack: properties: objects: [{kind: "HelmRepository", metadata: name: "nats"}, {kind: "HelmRelease", metadata: name: "nack", spec: chart: spec: sourceRef: name: "nats"}] @exact()
	}
}
