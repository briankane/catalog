import "vela/test"

// The crate's install: an Application holding the v1alpha1 line's definitions, which Applications name as
// nginx/v1alpha1/<name>.
_crateDefs: properties: objects: [{
	kind: "Application"
	metadata: name: "crate-nginx"
	spec: components: [{
		properties: {
			objects: [
				for n in ["rate-limit", "ip-access", "route-settings"] {
					kind: "TraitDefinition"
					metadata: name: "nginx-v1alpha1-\(n)"
					spec: {crate: "nginx", apiVersion: "v1alpha1"}
				},
				{
					kind: "ComponentDefinition"
					metadata: name: "nginx-v1alpha1-authentication"
					spec: {crate: "nginx", apiVersion: "v1alpha1"}
				},
			] @contains()
		}
	}]
}]

// The Job applying the CRDs, before the chart, on every install and upgrade to a new version.
_crdsJob: {
	name: =~"^nginx-gateway-fabric-crds-[0-9a-f]{10}$"
	type: "task"
	dependsOn: ["nginx-gateway-fabric-crds-access"]
	properties: {
		image:   =~"^alpine/k8s:[0-9.]+@sha256:[0-9a-f]{64}$"
		restart: "OnFailure"
		cmd: ["sh", "-c", string]
	}
	traits: [{type: "service-account", properties: name: "nginx-gateway-fabric-crds"}, {type: "json-patch"}] @exact()
}

_crdsEnv: {
	properties: env: [
		{name: "HOME", value: "/tmp"},
		{name: "FIELD_MANAGER", value: "nginx-gateway-fabric-addon"},
		{name: "CRDS_URL", value: string},
	] @exact()
}

// The CRDs the chart's crds/ holds, which the Job applies in its place.
_crdNames: [for n in ["accesspolicies", "authenticationfilters", "clientsettingspolicies", "externalloadbalancers", "nginxgateways", "nginxproxies", "observabilitypolicies", "payloadprocessors", "proxysettingspolicies", "ratelimitpolicies", "snippetsfilters", "snippetspolicies", "upstreamsettingspolicies", "wafpolicies"] {"\(n).gateway.nginx.org"}]

"installs the chart from its OCI registry without its CRDs, after a Job applies them from the release": test.#AddonRender & {
	addon: ".."
	expect: {
		components: "nginx-gateway-fabric": {
			type: "helmchart"
			dependsOn: [=~"^nginx-gateway-fabric-crds-[0-9a-f]{10}$"]
			properties: {
				chart: {source: "oci://ghcr.io/nginx/charts/nginx-gateway-fabric", version: "2.9.2"}
				release: {name: "nginx-gateway-fabric", namespace: "nginx-gateway"}
				options: includeCRDs: false
				healthStatus: [
					{resource: kind: "Deployment", condition: type: "Available"},
					{resource: kind: "GatewayClass", condition: type: "Accepted"},
				] @exact()
				values: {
					nginxGateway: {
						gatewayClassName: "nginx"
						replicas:         1
						productTelemetry: enable: false
						config: logging: level: "info"
						snippets: enable:        false
						snippetsFilters: enable: false
						metrics: serviceMonitor: enable: false
						podDisruptionBudget?: _|_
						resources?:           _|_
						nodeSelector?:        _|_
						tolerations?:         _|_
						affinity?:            _|_
						priorityClassName?:   _|_
						image?:               _|_
						serviceAccount?:      _|_
					}
					nginx: {
						replicas: 1
						service: type: "LoadBalancer"
						serviceMonitor: enable: false
						podDisruptionBudget?: _|_
						container?:           _|_
						pod?:                 _|_
						image?:               _|_
						imagePullSecrets?:    _|_
					}
					gateways?: _|_
				}
			}
		}
		components: "crate-nginx": _crateDefs
		application: spec: {
			components: [_crdsJob & _crdsEnv & {properties: env: [_, _, {value: "https://raw.githubusercontent.com/nginx/nginx-gateway-fabric/v2.9.2/deploy/crds.yaml"}]}] @contains()
			policies: [
				{type: "topology", name: "deploy-nginx-gateway-fabric", properties: clusterLabelSelector: {}},
				{type: "garbage-collect", properties: rules: [{selector: {componentTypes: ["task"], resourceTypes: ["Job"]}, propagation: "cascading"}]},
			] @contains()
			workflow: steps: [{name: "install-owners", properties: crdNames: _crdNames}] @contains()
		}
		plan: dependencies: [{name: "gateway-api", version: ">=1.0.0"}] @contains()
	}
}

"the CRDs Job refuses NGINX Gateway Fabric 1.x's stored versions before applying anything, then waits for the Gateway API": test.#AddonRender & {
	addon: ".."
	expect: application: spec: {
		components: [_crdsJob & {
			properties: cmd: [_, _, =~"(?s)storedVersions.*v1alpha1.*upgrade-from-v1x-to-v2x.*exit 1.*curl -fsSL \"\\$CRDS_URL\".*kubectl apply --server-side --force-conflicts --field-manager=\"\\$FIELD_MANAGER\".*gateways[.]gateway[.]networking[.]k8s[.]io.*kubectl wait --for condition=Established"]
		}] @contains()
	}
}

"the CRDs Job's account may touch CustomResourceDefinitions only, and watch the Gateway API's it waits for": test.#AddonRender & {
	addon: ".."
	expect: components: "nginx-gateway-fabric-crds-access": properties: objects: [_, {
		kind: "ClusterRole"
		rules: [
			{apiGroups: ["apiextensions.k8s.io"], resources: ["customresourcedefinitions"], verbs: ["get", "list", "create", "patch", "update"]},
			{apiGroups: ["apiextensions.k8s.io"], resources: ["customresourcedefinitions"], resourceNames: ["gateways.gateway.networking.k8s.io"], verbs: ["watch"]},
		] @exact()
	}, _] @exact()
}

"another version fetches its own release's CRDs, under a Job name of its own": test.#AddonRender & {
	addon: ".."
	parameter: version: "2.9.1"
	expect: {
		components: "nginx-gateway-fabric": properties: chart: version: "2.9.1"
		application: spec: components: [_crdsJob & {properties: env: [_, _, {value: "https://raw.githubusercontent.com/nginx/nginx-gateway-fabric/v2.9.1/deploy/crds.yaml"}]}] @contains()
	}
}

"crdsURL points the Job at a mirror": test.#AddonRender & {
	addon: ".."
	parameter: crdsURL: "https://mirror.example.com/ngf/"
	expect: application: spec: components: [_crdsJob & {properties: env: [_, _, {value: "https://mirror.example.com/ngf/v2.9.2/deploy/crds.yaml"}]}] @contains()
}

"refuses a range on any installer, since the CRDs come from one release": test.#AddonRender & {
	addon: ".."
	parameter: {installWith: "flux", version: "^2.9.0"}
	expect: error: =~"version \\^2.9.0 is a range, and the CRDs Job applies one release's CRDs: give an exact version"
}

"refuses a release older than 2.9.0": test.#AddonRender & {
	addon: ".."
	parameter: version: "2.8.1"
	expect: error:      =~"version 2.8.1 is older than 2.9.0"
}

"refuses major 3, which the addon has no values for": test.#AddonRender & {
	addon: ".."
	parameter: version: "3.0.0"
	expect: error:      =~"version 3.0.0 is major 3"
}

"namespace moves the release": test.#AddonRender & {
	addon: ".."
	parameter: namespace: "edge"
	expect: components: "nginx-gateway-fabric": properties: release: namespace: "edge"
}

"gatewayClass names the GatewayClass the chart makes and the controller reconciles": test.#AddonRender & {
	addon: ".."
	parameter: gatewayClass: "nginx-public"
	expect: components: "nginx-gateway-fabric": properties: values: nginxGateway: gatewayClassName: "nginx-public"
}

"replicas scales the control plane, proxyReplicas every Gateway's NGINX": test.#AddonRender & {
	addon: ".."
	parameter: {replicas: 2, proxyReplicas: 3}
	expect: components: "nginx-gateway-fabric": properties: values: {nginxGateway: replicas: 2, nginx: replicas: 3}
}

"highAvailability puts a PodDisruptionBudget on both planes": test.#AddonRender & {
	addon: ".."
	parameter: {replicas: 2, proxyReplicas: 2, highAvailability: true}
	expect: components: "nginx-gateway-fabric": properties: values: {
		nginxGateway: podDisruptionBudget: {enable: true, minAvailable: 1}
		nginx: podDisruptionBudget: {enable: true, minAvailable: 1}
	}
}

"refuses highAvailability with one control plane replica": test.#AddonRender & {
	addon: ".."
	parameter: {proxyReplicas: 2, highAvailability: true}
	expect: error: =~"highAvailability needs replicas of 2 or more"
}

"refuses highAvailability with one NGINX replica per Gateway": test.#AddonRender & {
	addon: ".."
	parameter: {replicas: 2, highAvailability: true}
	expect: error: =~"highAvailability needs proxyReplicas of 2 or more"
}

"serviceType sets every Gateway's Service": test.#AddonRender & {
	addon: ".."
	parameter: serviceType: "NodePort"
	expect: components: "nginx-gateway-fabric": properties: values: nginx: service: type: "NodePort"
}

"proxyResources reach the NGINX container, resources the control plane": test.#AddonRender & {
	addon: ".."
	parameter: {
		proxyResources: {requests: {cpu: "500m", memory: "256Mi"}, limits: memory: "1Gi"}
		resources: requests: {cpu: "100m", memory: "128Mi"}
	}
	expect: components: "nginx-gateway-fabric": properties: values: {
		nginx: container: resources: {requests: {cpu: "500m", memory: "256Mi"}, limits: memory: "1Gi"}
		nginxGateway: resources: requests: {cpu: "100m", memory: "128Mi"}
	}
}

"placement reaches both planes": test.#AddonRender & {
	addon: ".."
	parameter: {
		nodeSelector: pool: "edge"
		tolerations: [{key: "edge", operator: "Exists", effect: "NoSchedule"}]
		affinity: podAntiAffinity: preferredDuringSchedulingIgnoredDuringExecution: [{weight: 100, podAffinityTerm: topologyKey: "kubernetes.io/hostname"}]
	}
	expect: components: "nginx-gateway-fabric": properties: values: {
		nginxGateway: {
			nodeSelector: pool: "edge"
			tolerations: [{key: "edge", operator: "Exists", effect: "NoSchedule"}]
			affinity: podAntiAffinity: preferredDuringSchedulingIgnoredDuringExecution: [{weight: 100}]
		}
		nginx: pod: {
			nodeSelector: pool: "edge"
			tolerations: [{key: "edge", operator: "Exists", effect: "NoSchedule"}]
			affinity: podAntiAffinity: preferredDuringSchedulingIgnoredDuringExecution: [{weight: 100}]
		}
	}
}

"priorityClassName reaches the control plane": test.#AddonRender & {
	addon: ".."
	parameter: priorityClassName: "system-cluster-critical"
	expect: components: "nginx-gateway-fabric": properties: values: {nginxGateway: priorityClassName: "system-cluster-critical", nginx: pod?: _|_}
}

"logLevel sets the control plane's": test.#AddonRender & {
	addon: ".."
	parameter: logLevel: "debug"
	expect: components: "nginx-gateway-fabric": properties: values: nginxGateway: config: logging: level: "debug"
}

"monitoring makes a ServiceMonitor for both planes": test.#AddonRender & {
	addon: ".."
	parameter: monitoring: true
	expect: components: "nginx-gateway-fabric": properties: values: {
		nginxGateway: metrics: serviceMonitor: enable: true
		nginx: serviceMonitor: enable: true
	}
}

"productTelemetry turns F5's daily report on": test.#AddonRender & {
	addon: ".."
	parameter: productTelemetry: true
	expect: components: "nginx-gateway-fabric": properties: values: nginxGateway: productTelemetry: enable: true
}

"imageRegistry keeps both images' paths under the mirror": test.#AddonRender & {
	addon: ".."
	parameter: imageRegistry: "registry.example.com/mirror/"
	expect: components: "nginx-gateway-fabric": properties: values: {
		nginxGateway: image: repository: "registry.example.com/mirror/nginx/nginx-gateway-fabric"
		nginx: image: repository: "registry.example.com/mirror/nginx/nginx-gateway-fabric/nginx"
	}
}

"imagePullSecrets reach both planes": test.#AddonRender & {
	addon: ".."
	parameter: imagePullSecrets: ["mirror-creds"]
	expect: components: "nginx-gateway-fabric": properties: values: {
		nginxGateway: serviceAccount: imagePullSecrets: ["mirror-creds"]
		nginx: imagePullSecrets: ["mirror-creds"]
	}
}

"values win over a parameter's mapping": test.#AddonRender & {
	addon: ".."
	parameter: {serviceType: "ClusterIP", values: nginx: service: type: "NodePort"}
	expect: components: "nginx-gateway-fabric": properties: values: nginx: {service: type: "NodePort", replicas: 1}
}

"releaseName takes over a release of another name, as upstream's ngf": test.#AddonRender & {
	addon: ".."
	parameter: releaseName: "ngf"
	expect: components: "nginx-gateway-fabric": properties: release: name: "ngf"
}

"flux: an OCI HelmRepository and a HelmRelease that skips the CRDs, after the Job": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "flux"
	expect: {
		components: "nginx-gateway-fabric": {
			type: "k8s-objects"
			dependsOn: [=~"^nginx-gateway-fabric-crds-"]
			properties: objects: [{
				kind: "HelmRepository"
				spec: {url: "oci://ghcr.io/nginx/charts", type: "oci"}
			}, {
				kind: "HelmRelease"
				metadata: name: "nginx-gateway-fabric"
				spec: {
					chart: spec: {chart: "nginx-gateway-fabric", version: "2.9.2"}
					install: crds: "Skip"
					upgrade: crds: "Skip"
					values: nginxGateway: productTelemetry: enable: false
				}
			}] @exact()
		}
		application: spec: components: [_crdsJob] @contains()
		plan: dependencies: [{name: "fluxcd", version: ">=4.0.0"}, {name: "gateway-api", version: ">=1.0.0"}] @contains()
	}
}

"argo: the chart by its oci:// URL, skipping its CRDs, after the Job": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "argo"
	expect: {
		components: "nginx-gateway-fabric": {
			dependsOn: [=~"^nginx-gateway-fabric-crds-"]
			properties: objects: [{
				kind: "Application"
				metadata: {name: "nginx-gateway-fabric", finalizers: ["resources-finalizer.argocd.argoproj.io"]}
				spec: source: {
					repoURL:        "oci://ghcr.io/nginx/charts/nginx-gateway-fabric"
					targetRevision: "2.9.2"
					helm: {skipCrds: true, values: =~"productTelemetry:\n    enable: false\n"}
				}
			}] @exact()
		}
		application: spec: components: [_crdsJob] @contains()
		plan: dependencies: [{name: "argocd", version: ">=1.0.0"}, {name: "gateway-api", version: ">=1.0.0"}] @contains()
	}
}

"chartInstall false ships the definitions alone: no chart, no Job, no gateway-api": test.#AddonRender & {
	addon: ".."
	parameter: chartInstall: false
	expect: {
		components: "crate-nginx":                         _crateDefs
		components: "nginx-gateway-fabric"?:               _|_
		components: "nginx-gateway-fabric-crds-access"?: _|_
		application: spec: components: [{type: "helmchart" | "task"}] @contains() @not()
		plan: dependencies: [{name: "gateway-api"}] @contains() @not()
	}
}

"named clusters replace every cluster": test.#AddonRender & {
	addon: ".."
	parameter: clusters: ["local"]
	expect: application: spec: policies: [{type: "topology", name: "deploy-nginx-gateway-fabric", properties: {clusters: ["local"], clusterLabelSelector?: _|_}}] @contains()
}
