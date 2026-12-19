import "vela/test"

_repo: "https://blob.istio.io/istio-release/charts"

// A helmchart component for one of Istio's charts.
_chart: {
	_source:  string
	_version: *"1.32.1" | string
	_ns:      *"istio-system" | string
	out: {
		type: "helmchart"
		properties: {
			chart: {source: _source, repoURL: _repo, version: _version} @exact()
			release: {namespace: _ns}
		}
	}
}

// The webhook a revision tag adds, as the istiod chart renders it for that tag, pointing at the revision's istiod.
_hook: {
	_name: string
	_rev:  string
	_ns:   *"istio-system" | string
	_namespaceSelector: {...}
	_objectSelector: {...}
	out: {
		name: _name
		clientConfig: {
			service: {name: "istiod-\(_rev)", namespace: _ns, path: "/inject", port: 443} @exact()
		}
		sideEffects: "None"
		rules: [{operations: ["CREATE"], apiGroups: [""], apiVersions: ["v1"], resources: ["pods"]}] @exact()
		failurePolicy:      "Fail"
		reinvocationPolicy: "Never"
		admissionReviewVersions: ["v1"]
		namespaceSelector: _namespaceSelector
		objectSelector:    _objectSelector
	} @exact()
}

// A revision tag: its injection webhooks and the Service it names istiod by.
_tag: {
	_tag: string
	_rev: string
	_ns:  *"istio-system" | string
	let Rev = _rev
	let NS = _ns
	let Hook = {
		_name: string
		_namespaceSelector: {...}
		_objectSelector: {...}
		let Name = _name
		let NSel = _namespaceSelector
		let OSel = _objectSelector
		out: (_hook & {_name: Name, _rev: Rev, _ns: NS, _namespaceSelector: NSel, _objectSelector: OSel}).out
	}
	let NotFalse = {key: "sidecar.istio.io/inject", operator: "NotIn", values: ["false"]}
	out: [{
		apiVersion: "admissionregistration.k8s.io/v1"
		kind:       "MutatingWebhookConfiguration"
		metadata: {
			name: "istio-revision-tag-\(_tag)"
			labels: {"istio.io/tag": _tag, "istio.io/rev": _rev, app: "sidecar-injector", "app.kubernetes.io/part-of": "istio", "operator.istio.io/component": "Pilot"} @exact()
		} @exact()
		webhooks: [
			(Hook & {
				_name: "rev.namespace.sidecar-injector.istio.io"
				_namespaceSelector: matchExpressions: [{key: "istio.io/rev", operator: "In", values: [_tag]}, {key: "istio-injection", operator: "DoesNotExist"}]
				_objectSelector: matchExpressions: [NotFalse]
			}).out,
			(Hook & {
				_name: "rev.object.sidecar-injector.istio.io"
				_namespaceSelector: matchExpressions: [{key: "istio.io/rev", operator: "DoesNotExist"}, {key: "istio-injection", operator: "DoesNotExist"}]
				_objectSelector: matchExpressions: [NotFalse, {key: "istio.io/rev", operator: "In", values: [_tag]}]
			}).out,
			if _tag == "default" {
				(Hook & {
					_name: "namespace.sidecar-injector.istio.io"
					_namespaceSelector: matchExpressions: [{key: "istio-injection", operator: "In", values: ["enabled"]}]
					_objectSelector: matchExpressions: [NotFalse]
				}).out
			},
			if _tag == "default" {
				(Hook & {
					_name: "object.sidecar-injector.istio.io"
					_namespaceSelector: matchExpressions: [{key: "istio-injection", operator: "DoesNotExist"}, {key: "istio.io/rev", operator: "DoesNotExist"}]
					_objectSelector: matchExpressions: [{key: "sidecar.istio.io/inject", operator: "In", values: ["true"]}, {key: "istio.io/rev", operator: "DoesNotExist"}]
				}).out
			},
		] @exact()
	}, {
		apiVersion: "v1"
		kind:       "Service"
		metadata: {
			name:      "istiod-revision-tag-\(_tag)"
			namespace: _ns
			labels: {"istio.io/tag": _tag, "istio.io/rev": _rev, app: "istiod", istio: "pilot", "app.kubernetes.io/part-of": "istio", "operator.istio.io/component": "Pilot"} @exact()
		} @exact()
		spec: {
			ports: [
				{port: 15010, name: "grpc-xds", protocol: "TCP"},
				{port: 15012, name: "https-dns", protocol: "TCP"},
				{port: 443, name: "https-webhook", targetPort: 15017, protocol: "TCP"},
				{port: 15014, name: "http-monitoring", protocol: "TCP"},
			] @exact()
			selector: {app: "istiod", "istio.io/rev": _rev} @exact()
		} @exact()
	}]
}

_health: {
	_rev: string
	out: [{resource: {kind: "Deployment", name: "istiod-\(_rev)"}, condition: type: "Available"}]
}

// The check step ahead of the deploy, with what this render asks it to check.
_check: {
	_props: {...}
	out: {
		name: "istio-check"
		type: "istio-check"
		properties: {
			policies: ["deploy-istio"]
			namespace: *"istio-system" | string
			removedRevisions: *[] | [...string]
			canaryRemoved: *false | bool
			toSidecar:     *false | bool
			from1x:        *false | bool
		} & _props
	}
}

_deploy: {name: "deploy", type: "deploy", properties: {
	policies: ["istio-charts", "deploy-istio"] @exact()
}}
_deployLate: {name: "deploy-mesh-config", type: "deploy", properties: {
	policies: ["istio-mesh-config", "deploy-istio"] @exact()
}}
_crate: {name: "crate-istio", type: "apply-component"}

"by default, installs ambient Istio 1.32.1 as revision 1-32, tagged default, on every cluster": test.#AddonRender & {
	addon: ".."
	expect: {
		components: {
			"istio-base": (_chart & {_source: "base"}).out & {
				properties: {
					release: name: "istio-base"
					values: {
						defaultRevision: "1-32"
						global: {istioNamespace: "istio-system"} @exact()
					} @exact()
					healthStatus?: _|_
					options?:      _|_
				}
				dependsOn?: _|_
			}
			"istiod-1-32": (_chart & {_source: "istiod"}).out & {
				dependsOn: ["istio-base"]
				properties: {
					release: name: "istiod-1-32"
					healthStatus: (_health & {_rev: "1-32"}).out
					values: {
						profile:      "ambient"
						revision:     "1-32"
						autoscaleMin: 1
						replicaCount: 1
						meshConfig: {outboundTrafficPolicy: {mode: "ALLOW_ANY"} @exact()} @exact()
						global: {
							istioNamespace: "istio-system"
							istiod: {enableAnalysis: true} @exact()
							defaultPodDisruptionBudget: {enabled: false} @exact()
						} @exact()
					} @exact()
				}
			}
			"istio-cni": (_chart & {_source: "cni"}).out & {
				dependsOn: ["istiod-1-32"]
				properties: {
					release: name: "istio-cni"
					values: {profile: "ambient", revision: "1-32", global: {istioNamespace: "istio-system"} @exact()} @exact()
				}
			}
			ztunnel: (_chart & {_source: "ztunnel"}).out & {
				dependsOn: ["istio-cni"]
				properties: {
					release: name: "ztunnel"
					values: {revision: "1-32", istioNamespace: "istio-system", global: {istioNamespace: "istio-system"} @exact()} @exact()
				}
			}
			"istio-revision-tags": {
				type: "k8s-objects"
				properties: objects: (_tag & {_tag: "default", _rev: "1-32"}).out
			}
			"istio-mesh-mtls"?:  _|_
			"istio-monitoring"?: _|_
		}
		application: spec: {
			components: [{name: "istio-base"}, {name: "istiod-1-32"}, {name: "istio-cni"}, {name: "ztunnel"}, {name: "istio-revision-tags"}, {name: "crate-istio"}] @exact()
			policies: [
				{type: "garbage-collect", name: "istio-keep-crds", properties: {
					order: "dependency"
					rules: [{selector: {componentNames: ["istio-base", "istiod-1-32", "istio-cni", "ztunnel"], resourceTypes: ["CustomResourceDefinition"]}, strategy: "never"}]
				}},
				{type: "take-over", name: "istio-take-over", properties: rules: [
					{selector: {componentNames: ["istio-base", "istiod-1-32", "istio-cni", "ztunnel"], resourceTypes: ["ConfigMap"], resourceNames: ["istio-base-helm-release", "istiod-1-32-helm-release", "istio-cni-helm-release", "ztunnel-helm-release"]} @exact()},
				] @exact()},
				{type: "topology", name: "deploy-istio", properties: {clusterLabelSelector: {}} @exact()},
				{type: "override", name: "istio-charts", properties: {
					selector: ["istio-base", "istiod-1-32", "istio-cni", "ztunnel"] @exact()
				}},
				{type: "override", name: "istio-mesh-config", properties: {
					selector: ["istio-revision-tags"] @exact()
				}},
			] @exact()
			workflow: {
				steps: [{name: "install-owners"}, (_check & {_props: {}}).out, _deploy, _deployLate, _crate] @exact()
			}
		}
		plan: {
			scenarios: {chart: true, ambient: true, flux: false, argo: false}
			dependencies: [{name: "gateway-api", version: ">=1.0.0"}]
		}
	}
}

"sidecar mode installs base and istiod alone, with no profile": test.#AddonRender & {
	addon: ".."
	parameter: dataPlane: "sidecar"
	expect: {
		components: {
			"istiod-1-32": properties: values: {
				profile?: _|_
				cni?:     _|_
				revision: "1-32"
			}
			"istio-cni"?: _|_
			ztunnel?:     _|_
		}
		application: spec: {
			components: [{name: "istio-base"}, {name: "istiod-1-32"}, {name: "istio-revision-tags"}, {name: "crate-istio"}] @exact()
		}
		plan: scenarios: {chart: true, ambient: false}
	}
}

"sidecar mode with cni adds the CNI agent and tells istiod to use it": test.#AddonRender & {
	addon: ".."
	parameter: {dataPlane: "sidecar", cni: true}
	expect: {
		components: {
			"istiod-1-32": properties: values: {
				cni: {enabled: true} @exact()
			}
			"istio-cni": {
				dependsOn: ["istiod-1-32"]
				properties: {
					values: {revision: "1-32", global: {istioNamespace: "istio-system"} @exact()} @exact()
				}
			}
			ztunnel?: _|_
		}
	}
}

"cni has no effect in ambient mode, which always runs the CNI agent": test.#AddonRender & {
	addon: ".."
	parameter: cni: true
	expect: components: {
		"istiod-1-32": properties: values: cni?:  _|_
		"istio-cni": properties: values: profile: "ambient"
	}
}

"k3d takes the k3s platform, as Istio's k3d profile has the wrong plugin directory for current k3s": test.#AddonRender & {
	addon: ".."
	parameter: platform: "k3d"
	expect: error: =~"platform"
}

"platform reaches every chart": test.#AddonRender & {
	addon: ".."
	parameter: platform: "k3s"
	expect: components: {
		"istio-base": properties: values: global: platform:  "k3s"
		"istiod-1-32": properties: values: global: platform: "k3s"
		"istio-cni": properties: values: global: platform:   "k3s"
		ztunnel: properties: values: global: platform:       "k3s"
	}
}

"chartInstall false installs the definitions alone": test.#AddonRender & {
	addon: ".."
	parameter: chartInstall: false
	expect: {
		application: spec: {
			components: [{name: "crate-istio"}] @exact()
			policies?: _|_
			workflow: {
				steps: [_crate] @exact()
			}
		}
		plan: {
			scenarios: {chart: false, ambient: false}
			dependencies?: _|_
		}
	}
}

"installWith flux installs the charts through HelmReleases, each waiting for the one before": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "flux"
	expect: {
		components: {
			"istio-base": {
				type:       "k8s-objects"
				dependsOn?: _|_
				properties: objects: [
					{kind: "HelmRepository", metadata: name: "istio", spec: url: _repo},
					{kind: "HelmRelease", metadata: name: "istio-base", spec: {releaseName: "istio-base", targetNamespace: "istio-system", chart: spec: {chart: "base", version: "1.32.1"}, dependsOn?: _|_}},
				] @exact()
			}
			"istiod-1-32": {
				dependsOn: ["istio-base"] @exact()
				properties: objects: [{kind: "HelmRelease", metadata: name: "istiod-1-32", spec: {releaseName: "istiod-1-32", chart: spec: {chart: "istiod", sourceRef: name: "istio"}, dependsOn: [{name: "istio-base", namespace: "vela-system"}], values: revision: "1-32"}}] @exact()
			}
			"istio-cni": {
				dependsOn: ["istiod-1-32"] @exact()
				properties: objects: [{kind: "HelmRelease", metadata: name: "istio-cni", spec: dependsOn: [{name: "istiod-1-32", namespace: "vela-system"}]}] @exact()
			}
			ztunnel: {
				dependsOn: ["istio-cni"] @exact()
				properties: objects: [{kind: "HelmRelease", metadata: name: "ztunnel", spec: dependsOn: [{name: "istio-cni", namespace: "vela-system"}]}] @exact()
			}
		}
		application: spec: {
			components: [{name: "istio-base"}, {name: "istiod-1-32"}, {name: "istio-cni"}, {name: "ztunnel"}, {name: "istio-revision-tags"}, {name: "crate-istio"}] @exact()
			// ztunnel, the CNI agent, istiod, then base, on disable.
			policies: [{name: "istio-gc-order", properties: order: "dependency"}, {name: "istio-installed-crds", type: "read-only"}, {name: "deploy-istio"}, {name: "istio-charts", properties: {
				selector: ["istio-base", "istiod-1-32", "istio-cni", "ztunnel"] @exact()
			}}, {name: "istio-mesh-config"}] @exact()
			workflow: {
				steps: [{name: "install-owners"}, {name: "istio-check"}, {name: "deploy"}, {name: "install-ready", properties: policies: ["deploy-istio"]}, _deployLate, _crate] @exact()
			}
		}
		plan: {
			dependencies: [{name: "gateway-api"}, {name: "fluxcd", version: ">=4.0.0"}] @exact()
		}
	}
}

"installWith argo installs the charts as Argo CD Applications, each with the finalizer, as Argo CD keeps only the CRDs": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "argo"
	expect: {
		components: {
			"istio-base": properties: objects: [{kind: "Application", metadata: {name: "istio-base", finalizers: ["resources-finalizer.argocd.argoproj.io"]}, spec: source: {chart: "base", targetRevision: "1.32.1"}}] @exact()
			"istiod-1-32": {
				dependsOn: ["istio-base"] @exact()
				properties: objects: [{kind: "Application", metadata: {name: "istiod-1-32", finalizers: ["resources-finalizer.argocd.argoproj.io"]}, spec: syncPolicy: retry: limit: -1}] @exact()
			}
			"istio-cni": properties: objects: [{kind: "Application", metadata: name: "istio-cni"}] @exact()
			ztunnel: properties: objects: [{kind: "Application", metadata: name: "ztunnel"}] @exact()
		}
		plan: {
			dependencies: [{name: "gateway-api"}, {name: "argocd", version: ">=1.0.0"}] @exact()
		}
	}
}

"on Argo CD, base and istiod ignore the webhook fields istiod writes, so they settle Synced": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "argo"
	let Ignore = [{
		group: "admissionregistration.k8s.io"
		kind:  "ValidatingWebhookConfiguration"
		jqPathExpressions: [".webhooks[]?.clientConfig.caBundle", ".webhooks[]?.failurePolicy"]
	}]
	expect: components: {
		"istio-base": properties: objects: [{metadata: name: "istio-base", spec: ignoreDifferences: Ignore}]
		"istiod-1-32": properties: objects: [{metadata: name: "istiod-1-32", spec: ignoreDifferences: Ignore}]
		"istio-cni": properties: objects: [{metadata: name: "istio-cni", spec: ignoreDifferences?: _|_}]
		ztunnel: properties: objects: [{metadata: name: "ztunnel", spec: ignoreDifferences?: _|_}]
	}
}

"an older minor runs as its own revision": test.#AddonRender & {
	addon: ".."
	parameter: version: "1.31.5"
	expect: {
		components: {
			"istio-base": properties: {chart: version: "1.31.5", values: defaultRevision: "1-31"}
			"istiod-1-31": properties: {chart: version: "1.31.5", values: revision: "1-31", healthStatus: (_health & {_rev: "1-31"}).out}
			"istio-cni": properties: values: revision: "1-31"
			ztunnel: properties: values: revision:     "1-31"
			"istio-revision-tags": properties: objects: (_tag & {_tag: "default", _rev: "1-31"}).out
		}
	}
}

"a range within one minor names its revision after the minor": test.#AddonRender & {
	addon: ".."
	parameter: version: "~1.32.0"
	expect: components: "istiod-1-32": properties: chart: version: "~1.32.0"
}

"a range written as bounds within one minor is taken": test.#AddonRender & {
	addon: ".."
	parameter: version: ">=1.32.0 <1.33.0"
	expect: components: "istiod-1-32": properties: chart: version: ">=1.32.0 <1.33.0"
}

"a range across minors is refused, since a minor moves through a canary": test.#AddonRender & {
	addon: ".."
	parameter: version: ">=1.31.0 <1.33.0"
	expect: error:      =~#"version >=1\.31\.0 <1\.33\.0 spans more than one Istio minor: keep it within one, such as ~1\.31\.0"#
}

"a caret range reaches every minor of 1.x, and is refused": test.#AddonRender & {
	addon: ".."
	parameter: version: "^1.32.0"
	expect: error:      =~#"version \^1\.32\.0 spans more than one Istio minor: keep it within one, such as ~1\.32\.0"#
}

"a version below 1.31.0 is refused": test.#AddonRender & {
	addon: ".."
	parameter: version: "1.30.9"
	expect: error:      =~#"version 1\.30\.9 is older than 1\.31\.0, the oldest this addon supports"#
}

"a minor newer than the addon knows is refused": test.#AddonRender & {
	addon: ".."
	parameter: version: "1.33.0"
	expect: error:      =~#"Istio 1\.33 is newer than this addon knows: it takes 1\.31 and 1\.32. Upgrade the addon for 1\.33"#
}

"a hub below Kubernetes 1.33 is refused": test.#AddonRender & {
	addon: ".."
	facts: kubernetes: "v1.32.4"
	expect: error:     =~"1.33.0"
}

"meshMTLS strict adds a mesh-wide PeerAuthentication once istiod is up": test.#AddonRender & {
	addon: ".."
	parameter: meshMTLS: "strict"
	expect: {
		components: "istio-mesh-mtls": {
			type: "k8s-objects"
			properties: {
				objects: [{
					apiVersion: "security.istio.io/v1"
					kind:       "PeerAuthentication"
					metadata: {name: "default", namespace: "istio-system"} @exact()
					spec: {mtls: {mode: "STRICT"} @exact()} @exact()
				}] @exact()
			}
		}
		application: spec: policies: [_, _, _, _, {name: "istio-mesh-config", properties: {
			selector: ["istio-revision-tags", "istio-mesh-mtls"] @exact()
		}}]
	}
}

"outboundTraffic, accessLogs and analysis reach istiod": test.#AddonRender & {
	addon: ".."
	parameter: {outboundTraffic: "REGISTRY_ONLY", accessLogs: true, analysis: false}
	expect: components: "istiod-1-32": properties: values: {
		meshConfig: {outboundTrafficPolicy: {mode: "REGISTRY_ONLY"} @exact(), accessLogFile: "/dev/stdout"} @exact()
		global: {
			istiod: {enableAnalysis: false} @exact()
		}
	}
}

"replicas set istiod's count and its autoscaler's least": test.#AddonRender & {
	addon: ".."
	parameter: replicas: 3
	expect: components: "istiod-1-32": properties: values: {autoscaleMin: 3, replicaCount: 3, autoscaleMax?: _|_}
}

"more replicas than the autoscaler's most raise its most": test.#AddonRender & {
	addon: ".."
	parameter: replicas: 7
	expect: components: "istiod-1-32": properties: values: {autoscaleMin: 7, replicaCount: 7, autoscaleMax: 7}
}

"highAvailability turns on istiod's PodDisruptionBudget": test.#AddonRender & {
	addon: ".."
	parameter: {replicas: 2, highAvailability: true}
	expect: components: "istiod-1-32": properties: values: global: {
		defaultPodDisruptionBudget: {enabled: true} @exact()
	}
}

"highAvailability with one replica is refused": test.#AddonRender & {
	addon: ".."
	parameter: highAvailability: true
	expect: error:               =~"highAvailability needs replicas of 2 or more: a PodDisruptionBudget over one pod blocks every node drain"
}

"monitoring adds a ServiceMonitor for istiod and PodMonitors for the proxies and ztunnel": test.#AddonRender & {
	addon: ".."
	parameter: monitoring: true
	expect: {
		components: "istio-monitoring": {
			type: "k8s-objects"
			properties: {
				objects: [{
					apiVersion: "monitoring.coreos.com/v1"
					kind:       "ServiceMonitor"
					metadata: {name: "istiod", namespace: "istio-system"} @exact()
					spec: {
						namespaceSelector: matchNames: ["istio-system"]
						selector: {
							matchLabels: {app: "istiod"} @exact()
						}
						endpoints: [{port: "http-monitoring"}] @exact()
					} @exact()
				}, {
					apiVersion: "monitoring.coreos.com/v1"
					kind:       "PodMonitor"
					metadata: {name: "istio-proxies", namespace: "istio-system"} @exact()
					spec: {
						namespaceSelector: any: true
						selector: matchExpressions: [{key: "istio-prometheus-ignore", operator: "DoesNotExist"}]
						podMetricsEndpoints: [{port: "http-envoy-prom", path: "/stats/prometheus"}] @exact()
					} @exact()
				}, {
					apiVersion: "monitoring.coreos.com/v1"
					kind:       "PodMonitor"
					metadata: {name: "ztunnel", namespace: "istio-system"} @exact()
					spec: {
						namespaceSelector: matchNames: ["istio-system"]
						selector: {
							matchLabels: {app: "ztunnel"} @exact()
						}
						podMetricsEndpoints: [{port: "ztunnel-stats", path: "/stats/prometheus"}] @exact()
					} @exact()
				}] @exact()
			}
		}
		application: spec: policies: [_, _, _, _, {name: "istio-mesh-config", properties: {
			selector: ["istio-revision-tags", "istio-monitoring"] @exact()
		}}]
	}
}

"monitoring in sidecar mode has no ztunnel to watch": test.#AddonRender & {
	addon: ".."
	parameter: {monitoring: true, dataPlane: "sidecar"}
	expect: components: "istio-monitoring": properties: {
		objects: [{kind: "ServiceMonitor"}, {kind: "PodMonitor", metadata: name: "istio-proxies"}] @exact()
	}
}

"keepCRDs false lets the CRDs go on disable, the charts still uninstalled in reverse": test.#AddonRender & {
	addon: ".."
	parameter: keepCRDs: false
	expect: application: spec: {
		policies: [{type: "garbage-collect", name: "istio-gc-order", properties: {order: "dependency", rules?: _|_}}, _, _, _, _] @exact()
	}
}

"resources go to istiod, proxyResources to every proxy, the pod settings to istiod alone": test.#AddonRender & {
	addon: ".."
	parameter: {
		resources: requests: {cpu: "100m", memory: "256Mi"}
		proxyResources: limits: memory: "256Mi"
		nodeSelector: role: "mesh"
		tolerations: [{key: "mesh", operator: "Exists", effect: "NoSchedule"}]
		affinity: nodeAffinity: preferredDuringSchedulingIgnoredDuringExecution: [{weight: 10, preference: matchExpressions: [{key: "zone", operator: "In", values: ["a"]}]}]
		priorityClassName: "mesh-critical"
	}
	expect: components: {
		"istiod-1-32": properties: values: {
			resources: {requests: {cpu: "100m", memory: "256Mi"} @exact()} @exact()
			nodeSelector: {role: "mesh"} @exact()
			tolerations: [{key: "mesh", operator: "Exists", effect: "NoSchedule"}] @exact()
			affinity: nodeAffinity: preferredDuringSchedulingIgnoredDuringExecution: [{weight: 10}]
			global: {
				priorityClassName: "mesh-critical"
				proxy: {resources: {limits: {memory: "256Mi"} @exact()} @exact()} @exact()
			}
		}
		"istio-cni": properties: values: {nodeSelector?: _|_, tolerations?: _|_, affinity?: _|_, resources?: _|_, global: priorityClassName?: _|_}
		ztunnel: properties: values: {nodeSelector?: _|_, tolerations?: _|_, resources?: _|_}
	}
}

"imageRegistry and imagePullSecrets reach every chart, and ztunnel's own": test.#AddonRender & {
	addon: ".."
	parameter: {imageRegistry: "registry.example.com/istio/", imagePullSecrets: ["pull"]}
	expect: components: {
		"istio-base": properties: values: global: {hub: "registry.example.com/istio", imagePullSecrets: ["pull"]}
		"istiod-1-32": properties: values: global: {hub: "registry.example.com/istio", imagePullSecrets: ["pull"]}
		"istio-cni": properties: values: global: {hub: "registry.example.com/istio", imagePullSecrets: ["pull"]}
		ztunnel: properties: values: {hub: "registry.example.com/istio", imagePullSecrets: ["pull"], global: {hub: "registry.example.com/istio", imagePullSecrets: ["pull"]}}
	}
}

"namespace moves every release, Istio's own idea of its namespace, and the tags": test.#AddonRender & {
	addon: ".."
	parameter: namespace: "mesh"
	expect: {
		components: {
			"istio-base": (_chart & {_source: "base", _ns: "mesh"}).out & {properties: values: global: istioNamespace: "mesh"}
			"istiod-1-32": (_chart & {_source: "istiod", _ns: "mesh"}).out & {properties: values: global: istioNamespace: "mesh"}
			"istio-cni": (_chart & {_source: "cni", _ns: "mesh"}).out
			ztunnel: (_chart & {_source: "ztunnel", _ns: "mesh"}).out & {properties: values: istioNamespace: "mesh"}
			"istio-revision-tags": properties: objects: (_tag & {_tag: "default", _rev: "1-32", _ns: "mesh"}).out
		}
		application: spec: workflow: steps: [_, (_check & {_props: namespace: "mesh"}).out, ...]
	}
}

"values are keyed by chart, and win over the parameters": test.#AddonRender & {
	addon: ".."
	parameter: {replicas: 2, values: "istiod-1-32": {autoscaleMin: 4, pilot: traceSampling: 5}}
	expect: components: "istiod-1-32": properties: values: {autoscaleMin: 4, replicaCount: 2, pilot: traceSampling: 5, revision: "1-32"}
}

"values under a key that's no chart are refused, naming the charts": test.#AddonRender & {
	addon: ".."
	parameter: values: istiod: autoscaleMin: 4
	expect: error: =~"values is keyed by chart on this addon: istiod is not one of istio-base, istiod-1-32, istio-cni, ztunnel"
}

"releaseName is refused, as the addon installs several charts": test.#AddonRender & {
	addon: ".."
	parameter: releaseName: "istio"
	expect: error:          =~"releaseName names one release"
}

"clusters place Istio on those clusters alone": test.#AddonRender & {
	addon: ".."
	parameter: clusters: ["eu-1"]
	expect: application: spec: policies: [_, _, {type: "topology", name: "deploy-istio", properties: {clusters: ["eu-1"]} @exact()}, _, _]
}

"ships 1.0.2's traits deprecated, beside the check steps": test.#AddonRender & {
	addon: ".."
	expect: definitions: {
		TraitDefinition: {
			"istio-gateway": metadata: labels: "custom.definition.oam.dev/deprecated":  "true"
			"istio-vs": metadata: labels: "custom.definition.oam.dev/deprecated":       "true"
			"canary-traffic": metadata: labels: "custom.definition.oam.dev/deprecated": "true"
		}
		WorkflowStepDefinition: {
			"istio-check": metadata: labels: "custom.definition.oam.dev/ui-hidden":         "true"
			"istio-install-check": metadata: labels: "custom.definition.oam.dev/ui-hidden": "true"
		}
	}
}
