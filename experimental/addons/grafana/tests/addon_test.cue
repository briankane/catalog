import "vela/test"

"installs Grafana 15.0.0 into o11y-system, answering on grafana:3000 as before": test.#AddonRender & {
	addon: ".."
	expect: {
		components: grafana: {
			type: "helmchart"
			properties: {
				chart: {source: "grafana", repoURL: "https://grafana-community.github.io/helm-charts", version: "15.0.0"}
				release: {name: "grafana", namespace: "o11y-system"}
				values: {
					service: {type: "ClusterIP", port: 3000}
					admin: {existingSecret: "grafana.default", userKey: "username", passwordKey: "password"} @exact()
					image: pullPolicy: "IfNotPresent"
					persistence: enabled:    false
					serviceMonitor: enabled: false
					ingress?: _|_
					route?:   _|_
					plugins?: _|_
					global?:  _|_
				}
			}
		}
		application: spec: policies: [{type: "topology", name: "deploy-grafana", properties: clusters: ["local"]}] @contains()
	}
}

"discovery loads ConfigMaps from every namespace, with a ClusterRole that reads ConfigMaps and nothing else": test.#AddonRender & {
	addon: ".."
	expect: components: grafana: properties: values: {
		sidecar: {
			dashboards: {enabled: true, searchNamespace: "ALL", resource: "configmap", label: "grafana_dashboard", folderAnnotation: "grafana_folder", provider: foldersFromFilesStructure: true}
			datasources: {enabled: true, searchNamespace: "ALL", resource: "configmap", label: "grafana_datasource"}
		}
		rbac: useExistingClusterRole: "o11y-system-grafana-sidecar"
		extraObjects: [{
			kind: "ClusterRole"
			metadata: name: "o11y-system-grafana-sidecar"
			rules: [{apiGroups: [""], resources: ["configmaps"], verbs: ["get", "watch", "list"]}] @exact()
		}] @contains()
	}
}

"discovery false turns the sidecars off, and the KubeVela dashboard with them": test.#AddonRender & {
	addon: ".."
	parameter: discovery: false
	expect: components: grafana: properties: values: {
		sidecar: {dashboards: enabled: false, datasources: enabled: false}
		rbac?: _|_
		extraObjects: [{kind: =~"ClusterRole|ConfigMap"}] @contains() @not()
	}
}

"the KubeVela System dashboard, for the prometheus addon's Prometheus, with no Kubernetes API data source": test.#AddonRender & {
	addon: ".."
	expect: components: grafana: properties: values: extraObjects: [{
		kind: "ConfigMap"
		metadata: {name: "grafana-dashboard-kubevela-system", labels: grafana_dashboard: "1", annotations: grafana_folder: "KubeVela"}
		// Helm runs extraObjects through tpl, so a legend's {{phase}} is written as a template printing it.
		data: "kubevela-system.json": =~#"^\{"# & =~#"\{\{"\{\{"\}\}phase\}\}"# & !~"marcusolsson|prometheus_vela"
	}] @contains()
}

"kubevelaDashboard false leaves it out": test.#AddonRender & {
	addon: ".."
	parameter: kubevelaDashboard: false
	expect: components: grafana: properties: values: extraObjects: [{kind: "ConfigMap"}] @contains() @not()
}

"the admin is grafana.<grafanaName>, prism's Grafana: copied from vela-system, or generated": test.#AddonRender & {
	addon: ".."
	parameter: grafanaName: "ops"
	expect: {
		components: grafana: properties: values: {
			admin: existingSecret: "grafana.ops"
			extraObjects: [{kind: "Role", metadata: name: "grafana-admin-copy", rules: [{resourceNames: ["grafana.ops", "grafana.ops-generated"]}, ...]}] @contains()
		}
		application: spec: components: [{
			name: =~"^grafana-admin-copy-[0-9a-f]{10}$"
			type: "task"
			properties: env: [{name: "SECRET", value: "grafana.ops"}, {name: "NAMESPACE", value: "o11y-system"}] @contains()
		}] @contains()
	}
}

"the endpoint Job annotates the admin Secret for prism and writes the VelaUX Config": test.#AddonRender & {
	addon: ".."
	expect: {
		components: "grafana-endpoint-access": properties: objects: [{
			kind: "ServiceAccount"
			metadata: {name: "grafana-endpoint", namespace: "vela-system"}
		}, {
			kind: "Role"
			metadata: {name: "grafana-endpoint", namespace: "vela-system"}
			rules: [
				{apiGroups: [""], resources: ["secrets"], resourceNames: ["grafana-vela"], verbs: ["get", "patch"]},
				{apiGroups: [""], resources: ["secrets"], verbs: ["create"]},
				{apiGroups: [""], resources: ["serviceaccounts"], resourceNames: ["grafana-endpoint"], verbs: ["get"]},
			] @exact()
		}, {kind: "RoleBinding"}] @exact()
		components: grafana: properties: values: extraObjects: [{
			kind: "Role"
			metadata: name: "grafana-endpoint"
			rules: [
				{apiGroups: [""], resources: ["services"], resourceNames: ["grafana"], verbs: ["get"]},
				{apiGroups: [""], resources: ["secrets"], resourceNames: ["grafana.default"], verbs: ["get", "patch"]},
			] @exact()
		}] @contains()
		application: spec: components: [{
			name: =~"^grafana-endpoint-[0-9a-f]{10}$"
			type: "task"
			properties: {
				env: [
					{name: "CONFIG", value: "grafana-vela"},
					{name: "SECRET", value: "grafana.default"},
					{name: "NAMESPACE", value: "o11y-system"},
					{name: "SERVICE", value: "grafana"},
					{name: "SERVICE_TYPE", value: "ClusterIP"},
					{name: "INTERNAL", value: "http://grafana.o11y-system:3000"},
					{name: "URL", value: ""},
				] @contains()
				cmd: ["sh", "-c", =~"o11y.oam.dev/grafana-endpoint" & =~"config.oam.dev/type" & =~"input-properties"]
			}
		}] @contains()
	}
}

"a LoadBalancer without url: the Config gets its address, read once it has one": test.#AddonRender & {
	addon: ".."
	parameter: serviceType: "LoadBalancer"
	expect: {
		components: grafana: properties: values: service: type: "LoadBalancer"
		application: spec: components: [{name: =~"^grafana-endpoint-", properties: env: [{name: "SERVICE_TYPE", value: "LoadBalancer"}] @contains()}] @contains()
	}
}

"a NodePort reads the nodes' addresses, by a ClusterRole for that alone": test.#AddonRender & {
	addon: ".."
	parameter: serviceType: "NodePort"
	expect: components: "grafana-endpoint-access": properties: objects: [{
		kind: "ClusterRole"
		metadata: name: "vela-system-grafana-endpoint-nodes"
		rules: [{apiGroups: [""], resources: ["nodes"], verbs: ["list"]}] @exact()
	}] @contains()
}

"url is Grafana's root URL and the Config's endpoint": test.#AddonRender & {
	addon: ".."
	parameter: url: "https://grafana.example.com"
	expect: {
		components: grafana: properties: values: "grafana.ini": server: root_url: "https://grafana.example.com"
		application: spec: components: [{name: =~"^grafana-endpoint-", properties: env: [{name: "URL", value: "https://grafana.example.com"}] @contains()}] @contains()
	}
}

"refuses a url that isn't http": test.#AddonRender & {
	addon: ".."
	parameter: url: "grafana.example.com"
	expect: error: =~"url"
}

"an ingress, with its host as the root URL when url is unset": test.#AddonRender & {
	addon: ".."
	parameter: ingress: {host: "grafana.example.com", className: "nginx", tlsSecret: "grafana-tls"}
	expect: components: grafana: properties: values: {
		ingress: {
			enabled:          true
			ingressClassName: "nginx"
			hosts: ["grafana.example.com"]
			tls: [{secretName: "grafana-tls", hosts: ["grafana.example.com"]}]
		}
		"grafana.ini": server: root_url: "https://grafana.example.com"
	}
}

"a Gateway API route on the named Gateway": test.#AddonRender & {
	addon: ".."
	parameter: gateway: {host: "grafana.example.com", parentRef: {name: "public", namespace: "gateways", sectionName: "https"}}
	expect: components: grafana: properties: values: {
		route: main: {
			enabled: true
			hostnames: ["grafana.example.com"]
			parentRefs: [{name: "public", namespace: "gateways", sectionName: "https"}] @exact()
		}
		"grafana.ini": server: root_url: "http://grafana.example.com"
	}
}

"refuses an ingress and a gateway together": test.#AddonRender & {
	addon: ".."
	parameter: {ingress: host: "a.example.com", gateway: {host: "b.example.com", parentRef: name: "public"}}
	expect: error: =~"set ingress or gateway, not both"
}

"storage keeps Grafana's database on a claim": test.#AddonRender & {
	addon: ".."
	parameter: {storage: "5Gi", storageClassName: "fast"}
	expect: components: grafana: properties: values: persistence: {enabled: true, size: "5Gi", storageClassName: "fast"}
}

"refuses a storage size Kubernetes can't read": test.#AddonRender & {
	addon: ".."
	parameter: storage: "5 gigs"
	expect: error: =~"5 gigs"
}

"plugins are installed at start": test.#AddonRender & {
	addon: ".."
	parameter: plugins: ["grafana-clock-panel"]
	expect: components: grafana: properties: values: plugins: ["grafana-clock-panel"] @exact()
}

"monitoring adds the ServiceMonitor": test.#AddonRender & {
	addon: ".."
	parameter: monitoring: true
	expect: components: grafana: properties: values: serviceMonitor: enabled: true
}

"pod settings reach Grafana": test.#AddonRender & {
	addon: ".."
	parameter: {
		resources: {requests: {cpu: "100m", memory: "256Mi"}, limits: memory: "1Gi"}
		nodeSelector: pool: "infra"
		tolerations: [{key: "infra", operator: "Exists", effect: "NoSchedule"}]
		priorityClassName: "system-cluster-critical"
		imagePullPolicy:   "Always"
	}
	expect: components: grafana: properties: values: {
		resources: {requests: {cpu: "100m", memory: "256Mi"}, limits: memory: "1Gi"} @exact()
		nodeSelector: pool: "infra"
		tolerations: [{key: "infra", operator: "Exists", effect: "NoSchedule"}]
		priorityClassName: "system-cluster-critical"
		image: pullPolicy: "Always"
		sidecar: imagePullPolicy: "Always"
	}
}

"imageRegistry and imagePullSecrets reach every image": test.#AddonRender & {
	addon: ".."
	parameter: {imageRegistry: "registry.example.com/", imagePullSecrets: ["pull"]}
	expect: components: grafana: properties: values: global: {imageRegistry: "registry.example.com", imagePullSecrets: ["pull"]} @exact()
}

"values win over a parameter's mapping": test.#AddonRender & {
	addon: ".."
	parameter: {serviceType: "NodePort", values: service: type: "LoadBalancer"}
	expect: components: grafana: properties: values: service: type: "LoadBalancer"
}

"operator: the grafana addon's Grafana as an external Grafana CR, labelled for the definitions": test.#AddonRender & {
	addon: ".."
	expect: {
		components: grafana: properties: values: extraObjects: [{
			apiVersion: "grafana.integreatly.org/v1beta1"
			kind:       "Grafana"
			metadata: {name: "grafana", labels: {"addons.oam.dev/grafana": "true"} @exact()}
			spec: external: {
				url: "http://grafana.o11y-system:3000"
				adminUser: {name: "grafana.default", key: "username"} @exact()
				adminPassword: {name: "grafana.default", key: "password"} @exact()
			} @exact()
		}] @contains()
		plan: dependencies: [{name: "grafana-operator", version: ">=1.0.0"}] @contains()
	}
}

"operator false: no Grafana CR, no grafana-operator": test.#AddonRender & {
	addon: ".."
	parameter: operator: false
	expect: {
		components: grafana: properties: values: extraObjects: [{kind: "Grafana"}] @contains() @not()
		plan: dependencies: [{name: "grafana-operator"}] @contains() @not()
	}
}

"a version range within one major is taken": test.#AddonRender & {
	addon: ".."
	parameter: version: "~15.0.0"
	expect: components: grafana: properties: chart: version: "~15.0.0"
}

"refuses a chart older than 15.0.0, whose sidecars leak the admin": test.#AddonRender & {
	addon: ".."
	parameter: version: "14.2.0"
	expect: error: =~"version 14\\.2\\.0 is older than 15\\.0\\.0"
}

"flux: a HelmRelease, needing fluxcd 4": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "flux"
	expect: {
		components: grafana: {
			type: "k8s-objects"
			properties: objects: [{kind: "HelmRepository", spec: url: "https://grafana-community.github.io/helm-charts"}, {
				kind: "HelmRelease"
				spec: {targetNamespace: "o11y-system", chart: spec: {chart: "grafana", version: "15.0.0"}, values: admin: existingSecret: "grafana.default"}
			}] @exact()
		}
		plan: dependencies: [{name: "fluxcd", version: ">=4.0.0"}] @contains()
	}
}

"argo: an Argo CD Application, needing argocd 1": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "argo"
	expect: {
		components: grafana: properties: objects: [{
			kind: "Application"
			spec: source: {repoURL: "https://grafana-community.github.io/helm-charts", chart: "grafana", targetRevision: "15.0.0", helm: values: =~"existingSecret: grafana.default"}
		}] @exact()
		plan: dependencies: [{name: "argocd", version: ">=1.0.0"}] @contains()
	}
}

"chartInstall false: no Grafana, no copy, no Config, the definitions through grafana-operator alone": test.#AddonRender & {
	addon: ".."
	parameter: chartInstall: false
	expect: {
		components: grafana?:                   _|_
		components: "grafana-endpoint-access"?: _|_
		application: spec: components: [{name: =~"^grafana-(admin-copy|endpoint)"}] @contains() @not()
		plan: dependencies: [{name: "grafana-operator"}] @contains()
	}
}

"named clusters replace the hub": test.#AddonRender & {
	addon: ".."
	parameter: clusters: ["edge-1"]
	expect: application: spec: policies: [{type: "topology", name: "deploy-grafana", properties: clusters: ["edge-1"]}] @contains()
}

"the chart is refused below Kubernetes 1.25": test.#AddonRender & {
	addon: ".."
	facts: {vela: "v1.12.0", kubernetes: "v1.24.9"}
	expect: error: =~"Kubernetes >=1\\.25\\.0; the cluster is v1\\.24\\.9"
}

"no password anywhere in what KubeVela applies": test.#AddonRender & {
	addon: ".."
	parameter: {adminUser: "root", adminPassword: "hunter2-secret"}
	expect: components: grafana: properties: values: {
		adminUser?:     _|_
		adminPassword?: _|_
		admin: {existingSecret: "grafana.default", password?: _|_}
		env?: _|_
	}
}

// 0.4.4's parameters, still accepted from a stored install.

"install false, from 0.4.4, is chartInstall false": test.#AddonRender & {
	addon: ".."
	parameter: install: false
	expect: components: grafana?: _|_
}

"cpu and memory, from 0.4.4, set requests and limits when resources is unset": test.#AddonRender & {
	addon: ".."
	parameter: {cpu: 0.5, memory: "1024Mi"}
	expect: components: grafana: properties: values: resources: {requests: {cpu: 0.5, memory: "1024Mi"}, limits: {cpu: 0.5, memory: "1024Mi"}} @exact()
}

"resources win over 0.4.4's cpu and memory": test.#AddonRender & {
	addon: ".."
	parameter: {cpu: 0.5, memory: "1024Mi", resources: requests: cpu: "100m"}
	expect: components: grafana: properties: values: resources: {requests: cpu: "100m"} @exact()
}

"kubeEndpoint and image, from 0.4.4, are accepted and ignored": test.#AddonRender & {
	addon: ".."
	parameter: {kubeEndpoint: "https://10.0.0.1:6443", image: "grafana/grafana:8.5.3"}
	expect: components: grafana: properties: values: {
		image: {repository?: _|_, tag?: _|_}
		datasources?: _|_
	}
}
