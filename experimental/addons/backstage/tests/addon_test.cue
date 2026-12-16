import (
	"regexp"
	"vela/test"
)

_base: addon: ".."

// No component installs the chart.
_noChart: spec: components: [{type: "helmchart"}] @contains() @not()

// The stock upstream image, split into the chart's fields.
_stockImage: {
	registry:   "ghcr.io"
	repository: "backstage/backstage"
	tag:        "1.55.2"
	digest:     "sha256:68f2025a3f2774e04d58a65a948ccd04a93ddab7b7977be850e9df6d3beae6e3"
}

// The addon's own app-config, mounted from its ConfigMap after the image's and before the appConfig parameter's.
_ourConfig: {filename: "app-config.kubevela.yaml", configMapRef: "backstage-kubevela-config"}

// Where the addon's config file lives among the chart's extra objects.
_configMap: {kind: "ConfigMap", metadata: {name: "backstage-kubevela-config", namespace: "backstage"}}
_catalogMap: {kind: "ConfigMap", metadata: {name: "backstage-kubevela-catalog", namespace: "backstage"}}

// cfg matches a line of the addon's app-config (YAML), at the start of a line.
#cfg: {
	#line: string
	out: {_configMap, data: "app-config.kubevela.yaml": =~"(?m)^\(#line)$"}
}
#noCfg: {
	#line: string
	out: {_configMap, data: "app-config.kubevela.yaml": !~"(?m)^\(#line)$"}
}

"installs the pinned chart into backstage, on the hub, with the stock image and the addon's config": test.#AddonRender & _base & {
	expect: {
		components: backstage: {
			type: "helmchart"
			properties: {
				chart: {source: "backstage", repoURL: "https://backstage.github.io/charts", version: "2.13.0"}
				release: {name: "backstage", namespace: "backstage"}
				values: {
					backstage: {
						replicas: 1
						image: _stockImage
						// The image's own config files first, as the chart's --config arguments replace its defaults.
						// Not app-config.production.yaml: its listen string clashes with the port the chart sets, and the addon's
						// config holds what it adds.
						args: ["--config", "app-config.yaml"] @exact()
						extraAppConfig: [_ourConfig] @exact()
						appConfig?: _|_
						extraEnvVars: [{
							name: "GITHUB_TOKEN"
							valueFrom: secretKeyRef: {name: "backstage-credentials", key: "GITHUB_TOKEN", optional: true}
						}] @exact()
						extraVolumes: [{name: "kubevela-catalog", configMap: name: "backstage-kubevela-catalog"}] @contains()
						// A file each, by subPath: the scaffolder refuses a skeleton under a ConfigMap volume's ..data
						// link, which it reads as outside its parent.
						extraVolumeMounts: [
							{name: "kubevela-catalog", mountPath: "/app/kubevela-catalog/org.yaml", subPath: "org.yaml", readOnly: true},
							{name: "kubevela-catalog", mountPath: "/app/kubevela-catalog/template.yaml", subPath: "template.yaml", readOnly: true},
							{name: "kubevela-catalog", mountPath: "/app/kubevela-catalog/skeleton/app.yaml", subPath: "skeleton/app.yaml", readOnly: true},
							{name: "kubevela-catalog", mountPath: "/app/kubevela-catalog/skeleton/README.md", subPath: "skeleton/README.md", readOnly: true},
						] @exact()
						// A file mounted by subPath never changes, so a change to either ConfigMap rolls the pods.
						podAnnotations: "checksum/kubevela-config": =~"^[0-9a-f]{64}$"
						resources: {requests: {cpu: "100m", memory: "512Mi"}, limits: memory: "1Gi"}
						pdb?:               _|_
						nodeSelector?:      _|_
						tolerations?:       _|_
						affinity?:          _|_
						priorityClassName?: _|_
					}
					service: type: "ClusterIP"
					serviceAccount: {create: true, name: "backstage", automountServiceAccountToken: true}
					httpRoute?: _|_
					ingress?:   _|_
					global?:    _|_
					postgresql?: _|_
					extraDeploy: [_configMap, _catalogMap, {kind: "ClusterRole", metadata: name: "backstage-kubernetes-read"}, {kind: "ClusterRoleBinding", metadata: name: "backstage-kubernetes-read"}] @exact()
				}
			}
		}
		components: "backstage-plugin-vela": {
			type: "webservice"
			properties: {
				image:      "ghcr.io/kubevela/backstage-connector:v0.5.0"
				exposeType: "ClusterIP"
				ports: [{port: 8080, protocol: "TCP", expose: true}] @exact()
				args: ["--exclude-namespaces=vela-system"] @exact()
			}
			traits: [{
				type: "service-account"
				properties: {
					name:   "vela-app-read"
					create: true
					privileges: [{scope: "cluster", apiGroups: ["core.oam.dev"], resources: ["applications"], verbs: ["list", "watch"]}] @exact()
				}
			}, {
				type: "resource"
				properties: {requests: {cpu: "10m", memory: "32Mi"}, limits: {cpu: "200m", memory: "64Mi"}}
			}] @exact()
		}
		components: "backstage-db"?: _|_
		application: spec: policies: [{type: "topology", name: "deploy-backstage", properties: clusters: ["local"]}] @contains()
		plan: {
			scenarios: {flux: false, argo: false, "cloudnative-pg": false}
			"dependencies"?: _|_
		}
	}
}

"its app-config: the URL, an in-memory database, the connector's catalog, the shipped entities, guest sign-in and the hub's Kubernetes": test.#AddonRender & _base & {
	expect: components: backstage: properties: values: extraDeploy: [{
		_configMap
		data: "app-config.kubevela.yaml": """
			app:
			  baseUrl: http://localhost:7007
			backend:
			  baseUrl: http://localhost:7007
			  cors:
			    origin: http://localhost:7007
			  database:
			    client: better-sqlite3
			    connection: ':memory:'
			  reading:
			    allow:
			      - host: backstage-plugin-vela.vela-system:8080
			      - host: raw.githubusercontent.com
			auth:
			  providers:
			    guest:
			      dangerouslyAllowOutsideDevelopment: true
			catalog:
			  orphanStrategy: delete
			  rules:
			    - allow:
			        - Component
			        - System
			        - API
			        - Resource
			        - Location
			        - Group
			        - User
			        - Domain
			  locations:
			    - type: url
			      target: http://backstage-plugin-vela.vela-system:8080/catalog-info.yaml
			    - type: file
			      target: ./kubevela-catalog/org.yaml
			    - type: file
			      target: ./kubevela-catalog/template.yaml
			      rules:
			        - allow:
			            - Template
			kubernetes:
			  serviceLocatorMethod:
			    type: singleTenant
			  clusterLocatorMethods:
			    - type: config
			      clusters:
			        - name: local
			          url: https://kubernetes.default.svc
			          authProvider: serviceAccount
			          caFilePath: /var/run/secrets/kubernetes.io/serviceaccount/ca.crt
			  objectTypes:
			    - pods
			    - services
			    - deployments
			    - replicasets
			    - statefulsets
			    - daemonsets
			    - jobs
			    - cronjobs
			    - horizontalpodautoscalers
			    - ingresses
			    - limitranges
			    - resourcequotas

			"""
	}] @contains()
}

"the Kubernetes role reads workloads and their logs, never Secrets or ConfigMaps": test.#AddonRender & _base & {
	expect: components: backstage: properties: values: extraDeploy: [{
		kind: "ClusterRole"
		metadata: name: "backstage-kubernetes-read"
		rules: [
			{apiGroups: [""], resources: ["pods", "pods/log", "services", "limitranges", "resourcequotas"], verbs: ["get", "list", "watch"]},
			{apiGroups: ["apps"], resources: ["deployments", "replicasets", "statefulsets", "daemonsets"], verbs: ["get", "list", "watch"]},
			{apiGroups: ["batch"], resources: ["jobs", "cronjobs"], verbs: ["get", "list", "watch"]},
			{apiGroups: ["autoscaling"], resources: ["horizontalpodautoscalers"], verbs: ["get", "list", "watch"]},
			{apiGroups: ["networking.k8s.io"], resources: ["ingresses"], verbs: ["get", "list", "watch"]},
			{apiGroups: ["metrics.k8s.io"], resources: ["pods"], verbs: ["get", "list"]},
		] @exact()
	}, {
		kind: "ClusterRoleBinding"
		metadata: name: "backstage-kubernetes-read"
		roleRef: {apiGroup: "rbac.authorization.k8s.io", kind: "ClusterRole", name: "backstage-kubernetes-read"}
		subjects: [{kind: "ServiceAccount", name: "backstage", namespace: "backstage"}] @exact()
	}] @contains()
}

"the catalog ConfigMap holds the kubevela Group and Domain and the software template": test.#AddonRender & _base & {
	expect: components: backstage: properties: values: {
		extraDeploy: [{
			_catalogMap
			data: {
				"org.yaml":              =~"(?s)kind: Group\n.*name: kubevela.*kind: Domain\n.*name: kubevela"
				"template.yaml":         =~"(?s)kind: Template\n.*name: kubevela-application\n.*action: fetch:template.*url: ./skeleton"
				"skeleton-app.yaml":     =~"(?s)kind: Application\n.*name: \\$\\{\\{ \"\\{\\{\" \\}\\} values.name \\}\\}.*type: backstage"
				"skeleton-README.md":    =~"vela up -f app.yaml"
			}
		}] @contains()
		backstage: extraVolumes: [{
			name: "kubevela-catalog"
			configMap: {
				name: "backstage-kubevela-catalog"
				items: [
					{key: "org.yaml", path: "org.yaml"},
					{key: "template.yaml", path: "template.yaml"},
					{key: "skeleton-app.yaml", path: "skeleton/app.yaml"},
					{key: "skeleton-README.md", path: "skeleton/README.md"},
				] @exact()
			}
		}] @exact()
	}
}

"the template publishes to GitHub only when given a repository, and shows the Application either way": test.#AddonRender & _base & {
	expect: components: backstage: properties: values: extraDeploy: [{
		_catalogMap
		data: "template.yaml": =~"(?s)action: publish:github\n.*if: \\$\\{\\{ \"\\{\\{\" \\}\\} parameters.publish \\}\\}.*output:.*vela up -f app.yaml"
	}] @contains()
}

"the template links the new Application in VelaUX when velauxURL is set": test.#AddonRender & _base & {
	parameter: velauxURL: "https://velaux.example.com"
	expect: components: backstage: properties: values: extraDeploy: [{
		_catalogMap
		data: "template.yaml": =~#"url: https://velaux.example.com/applications/\$\{\{ "\{\{" \}\} parameters.name \}\}"#
	}] @contains()
}

// The chart passes extraDeploy through Helm's tpl, which reads {{ as a template action, so Backstage's own ${{ }}
// expressions are written for tpl to give back as they are.
"the template's expressions reach Backstage through the chart's tpl as written": test.#AddonRender & _base & {
	expect: components: backstage: properties: values: extraDeploy: [{
		_catalogMap
		data: {
			"template.yaml":      !~#"\{\{ [a-z]"#
			"skeleton-app.yaml":  !~#"\{\{ [a-z]"#
			"skeleton-README.md": !~#"\{\{ [a-z]"#
		}
	}] @contains()
}

"softwareTemplates false ships the kubevela Group and Domain alone": test.#AddonRender & _base & {
	parameter: softwareTemplates: false
	expect: components: backstage: properties: values: {
		extraDeploy: [
			(#noCfg & {#line: "      target: ./kubevela-catalog/template.yaml"}).out,
			{_catalogMap, data: {"org.yaml": =~"kind: Group", "template.yaml"?: _|_, "skeleton-app.yaml"?: _|_}},
		] @contains()
		backstage: extraVolumes: [{configMap: items: [{key: "org.yaml", path: "org.yaml"}] @exact()}] @exact()
		backstage: extraVolumeMounts: [{subPath: "org.yaml"}] @exact()
	}
}

// The default config's checksum: renew it with any change to the default config.
_defaultChecksum: "389e75a6cf7e3686c947a1a805d65604d68e9f49f4db66b2da6283e53cf4a5a7"

"a change to the addon's config changes the pods' checksum": test.#AddonRender & _base & {
	parameter: allowedHosts: ["gitlab.example.com"]
	expect: components: backstage: properties: values: backstage: podAnnotations: "checksum/kubevela-config": !=_defaultChecksum
}

"podAnnotations in values sit beside the checksum": test.#AddonRender & _base & {
	parameter: values: backstage: podAnnotations: team: "platform"
	expect: components: backstage: properties: values: backstage: podAnnotations: {team: "platform", "checksum/kubevela-config": _defaultChecksum}
}

"version takes a range within major 2": test.#AddonRender & _base & {
	parameter: version: "~2.13.0"
	expect: components: backstage: properties: chart: version: "~2.13.0"
}

"refuses a chart older than 2.10.0": test.#AddonRender & _base & {
	parameter: version: "2.9.2"
	expect: error: =~"version 2.9.2 is older than 2.10.0, the oldest this addon supports"
}

"refuses major 3, whose values the addon hasn't mapped": test.#AddonRender & _base & {
	parameter: version: "3.0.0"
	expect: error: =~"version 3.0.0 is major 3: this addon has definitions for major 2"
}

"refuses a range across majors": test.#AddonRender & _base & {
	parameter: version: ">=2.10.0"
	expect: error: =~"version"
}

"image takes a tag": test.#AddonRender & _base & {
	parameter: image: "registry.example.com/platform/backstage:1.4.2"
	expect: components: backstage: properties: values: backstage: image: {registry: "registry.example.com", repository: "platform/backstage", tag: "1.4.2", digest: ""}
}

"image takes a registry with a port": test.#AddonRender & _base & {
	parameter: image: "registry.local:5000/backstage@sha256:0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"
	expect: components: backstage: properties: values: backstage: image: {registry: "registry.local:5000", repository: "backstage", tag: "latest", digest: "sha256:0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"}
}

"image on Docker Hub, as 1.2.0's default was": test.#AddonRender & _base & {
	parameter: image: "oamdev/backstage@sha256:e42e7de7c1007f456751a17fb3eb11794e6d80fb99eda0c03f7a4e34e91e6bec"
	expect: components: backstage: properties: values: backstage: image: {registry: "docker.io", repository: "oamdev/backstage", digest: "sha256:e42e7de7c1007f456751a17fb3eb11794e6d80fb99eda0c03f7a4e34e91e6bec"}
}

"refuses an image that isn't a reference": test.#AddonRender & _base & {
	parameter: image: "Not An Image"
	expect: error: =~"image Not An Image is not an image reference"
}

"imageConfigFiles are the image's own config files, loaded first": test.#AddonRender & _base & {
	parameter: imageConfigFiles: ["app-config.yaml"]
	expect: components: backstage: properties: values: backstage: args: ["--config", "app-config.yaml"] @exact()
}

"namespace is the release's and the Kubernetes role's subject's": test.#AddonRender & _base & {
	parameter: namespace: "portal"
	expect: components: backstage: properties: {
		release: namespace: "portal"
		values: extraDeploy: [
			{kind: "ConfigMap", metadata: namespace: "portal"},
			{kind: "ConfigMap", metadata: namespace: "portal"},
			_,
			{subjects: [{namespace: "portal"}]},
		]
	}
}

"url is where Backstage answers, and the only origin it takes": test.#AddonRender & _base & {
	parameter: url: "https://backstage.example.com"
	expect: components: backstage: properties: values: extraDeploy: [{
		_configMap
		data: "app-config.kubevela.yaml": =~"(?s)app:\n  baseUrl: https://backstage.example.com\nbackend:\n  baseUrl: https://backstage.example.com\n  cors:\n    origin: https://backstage.example.com\n"
	}] @contains()
}

"gateway routes the host to Backstage, which then answers at https and the host": test.#AddonRender & _base & {
	parameter: gateway: {host: "backstage.example.com", parentRef: {name: "public", namespace: "gateway-infra", sectionName: "https"}}
	expect: components: backstage: properties: values: {
		httpRoute: {
			enabled: true
			hostnames: ["backstage.example.com"] @exact()
			parentRefs: [{name: "public", namespace: "gateway-infra", sectionName: "https"}] @exact()
		}
		extraDeploy: [(#cfg & {#line: "  baseUrl: https://backstage.example.com"}).out] @contains()
	}
}

"ingress with TLS answers at https, without at http": test.#AddonRender & _base & {
	parameter: ingress: {host: "backstage.example.com", className: "traefik", tlsSecret: "backstage-tls"}
	expect: components: backstage: properties: values: {
		ingress: {enabled: true, host: "backstage.example.com", className: "traefik", tls: {enabled: true, secretName: "backstage-tls"}}
		extraDeploy: [(#cfg & {#line: "  baseUrl: https://backstage.example.com"}).out] @contains()
	}
}

"ingress without TLS answers at http": test.#AddonRender & _base & {
	parameter: ingress: host: "backstage.example.com"
	expect: components: backstage: properties: values: {
		ingress: {enabled: true, host: "backstage.example.com", tls?: _|_, className?: _|_}
		extraDeploy: [(#cfg & {#line: "  baseUrl: http://backstage.example.com"}).out] @contains()
	}
}

"url wins over the host's": test.#AddonRender & _base & {
	parameter: {url: "http://backstage.example.com:8080", ingress: host: "backstage.example.com"}
	expect: components: backstage: properties: values: extraDeploy: [(#cfg & {#line: "  baseUrl: http://backstage.example.com:8080"}).out] @contains()
}

"refuses gateway and ingress together": test.#AddonRender & _base & {
	parameter: {gateway: {host: "a.example.com", parentRef: name: "public"}, ingress: host: "b.example.com"}
	expect: error: =~"gateway and ingress both expose Backstage: set one"
}

"serviceType is Backstage's Service, with the connector's kept inside": test.#AddonRender & _base & {
	parameter: serviceType: "NodePort"
	expect: {
		components: backstage: properties: values: service: type: "NodePort"
		components: "backstage-plugin-vela": properties: exposeType: "ClusterIP"
	}
}

_cnpgEnv: [
	{name: "GITHUB_TOKEN", valueFrom: secretKeyRef: {name: "backstage-credentials", key: "GITHUB_TOKEN", optional: true}},
	{name: "POSTGRES_HOST", valueFrom: secretKeyRef: {name: "backstage-db-app", key: "host"}},
	{name: "POSTGRES_PORT", valueFrom: secretKeyRef: {name: "backstage-db-app", key: "port"}},
	{name: "POSTGRES_DB", valueFrom: secretKeyRef: {name: "backstage-db-app", key: "dbname"}},
	{name: "POSTGRES_USER", valueFrom: secretKeyRef: {name: "backstage-db-app", key: "username"}},
	{name: "POSTGRES_PASSWORD", valueFrom: secretKeyRef: {name: "backstage-db-app", key: "password"}},
]

// ensureExists false: the database is there already, and checking means connecting to the postgres database, which
// CloudNativePG's app user may not. The schemas are made all the same.
_pgConfig: """
	  database:
	    client: pg
	    pluginDivisionMode: schema
	    ensureExists: false
	    ensureSchemaExists: true
	    connection:
	      host: ${POSTGRES_HOST}
	      port: ${POSTGRES_PORT}
	      user: ${POSTGRES_USER}
	      password: ${POSTGRES_PASSWORD}
	      database: ${POSTGRES_DB}
	"""

"database cloudnativePG makes a Postgres cluster beside Backstage and connects through its Secret, one schema per plugin": test.#AddonRender & _base & {
	parameter: database: "cloudnativePG"
	expect: {
		components: "backstage-db": {
			type: "cloudnative-pg/v1alpha1/cluster"
			properties: {instances: 1, storage: size: "5Gi"}
		}
		components: backstage: properties: values: {
			backstage: extraEnvVars: _cnpgEnv @exact()
			extraDeploy: [{_configMap, data: "app-config.kubevela.yaml": =~"(?s)\n\(regexp.QuoteMeta(_pgConfig))"}] @contains()
		}
		// The database goes first, in Backstage's namespace, then Backstage and the connector.
		application: spec: {
			policies: [
				{type: "topology", name: "backstage-database", properties: {clusters: ["local"], namespace: "backstage"}},
				{type: "override", name: "backstage-database-only", properties: selector: ["backstage-db"]},
				{type: "override", name: "backstage-components", properties: selector: ["backstage", "backstage-plugin-vela"]},
			] @contains()
			workflow: steps: [
				{name: "install-owners"},
				{name: "deploy-database", type: "deploy", properties: policies: ["backstage-database-only", "backstage-database"]},
				{name: "deploy-backstage", type: "deploy", properties: policies: ["backstage-components", "deploy-backstage"]},
			] @exact()
		}
		plan: {
			scenarios: "cloudnative-pg": true
			dependencies: [{name: "cloudnative-pg", version: ">=1.0.0"}] @exact()
		}
	}
}

"cloudnativePG takes the cluster's name, instances and storage": test.#AddonRender & _base & {
	parameter: {replicas: 2, database: "cloudnativePG", cloudnativePG: {cluster: "portal-db", instances: 3, storage: "20Gi"}}
	expect: {
		components: "portal-db": properties: {instances: 3, storage: size: "20Gi"}
		components: backstage: properties: values: backstage: extraEnvVars: [_, {valueFrom: secretKeyRef: name: "portal-db-app"}, ...]
	}
}

"database external reads the user and password from a Secret, the rest as given": test.#AddonRender & _base & {
	parameter: {database: "external", external: {host: "pg.example.com", secret: "backstage-pg"}}
	expect: {
		components: backstage: properties: values: {
			backstage: extraEnvVars: [
				_,
				{name: "POSTGRES_HOST", value: "pg.example.com"},
				{name: "POSTGRES_PORT", value: "5432"},
				{name: "POSTGRES_DB", value: "backstage"},
				{name: "POSTGRES_USER", valueFrom: secretKeyRef: {name: "backstage-pg", key: "username"}},
				{name: "POSTGRES_PASSWORD", valueFrom: secretKeyRef: {name: "backstage-pg", key: "password"}},
			] @exact()
			extraDeploy: [{_configMap, data: "app-config.kubevela.yaml": =~"(?s)\n\(regexp.QuoteMeta(_pgConfig))"}] @contains()
		}
		components: "backstage-db"?: _|_
		plan: "dependencies"?: _|_
	}
}

"external takes the port, database and key names": test.#AddonRender & _base & {
	parameter: {database: "external", external: {host: "pg", port: 6432, database: "portal", secret: "pg", usernameKey: "user", passwordKey: "pass"}}
	expect: components: backstage: properties: values: backstage: extraEnvVars: [
		_,
		_,
		{value: "6432"},
		{value: "portal"},
		{valueFrom: secretKeyRef: key: "user"},
		{valueFrom: secretKeyRef: key: "pass"},
	]
}

"refuses external settings on another database": test.#AddonRender & _base & {
	parameter: {database: "cloudnativePG", external: {host: "pg", secret: "pg"}}
	expect: error: =~"external is for database external: set database to external, or leave external unset"
}

"refuses cloudnativePG settings on another database": test.#AddonRender & _base & {
	parameter: cloudnativePG: instances: 3
	expect: error: =~"cloudnativePG is for database cloudnativePG"
}

"refuses database external without a host or Secret": test.#AddonRender & _base & {
	parameter: {database: "external", external: host: "pg"}
	expect: error: =~"database external needs external.host and external.secret"
}

"refuses replicas above 1 on the in-memory database": test.#AddonRender & _base & {
	parameter: replicas: 2
	expect: error: =~"replicas 2 needs a Postgres database: in memory, each pod would keep a catalog of its own"
}

"replicas and highAvailability: two pods and a disruption budget": test.#AddonRender & _base & {
	parameter: {replicas: 2, highAvailability: true, database: "external", external: {host: "pg", secret: "pg"}}
	expect: components: backstage: properties: values: backstage: {replicas: 2, pdb: {create: true, minAvailable: 1}}
}

"refuses highAvailability with one replica": test.#AddonRender & _base & {
	parameter: highAvailability: true
	expect: error: =~"highAvailability needs replicas of 2 or more"
}

"connector false: no connector, nothing reads it": test.#AddonRender & _base & {
	parameter: connector: false
	expect: {
		components: "backstage-plugin-vela"?: _|_
		components: backstage: properties: values: extraDeploy: [{
			_configMap
			data: "app-config.kubevela.yaml": !~"backstage-plugin-vela"
		}] @contains()
	}
}

"velauxURL is the connector's link to each Application": test.#AddonRender & _base & {
	parameter: velauxURL: "https://velaux.example.com"
	expect: components: "backstage-plugin-vela": properties: args: ["--velaux-url=https://velaux.example.com", "--exclude-namespaces=vela-system"] @exact()
}

"systemApplications lists the Applications in vela-system too": test.#AddonRender & _base & {
	parameter: systemApplications: true
	expect: components: "backstage-plugin-vela": properties: args: ["--exclude-namespaces="] @exact()
}

"kubernetes false: no plugin config, no role, no token": test.#AddonRender & _base & {
	parameter: kubernetes: false
	expect: components: backstage: properties: values: {
		serviceAccount: automountServiceAccountToken: false
		extraDeploy: [(#noCfg & {#line: "kubernetes:"}).out, _catalogMap] @exact()
	}
}

"guestSignIn false leaves sign-in to the image": test.#AddonRender & _base & {
	parameter: guestSignIn: false
	expect: components: backstage: properties: values: extraDeploy: [(#cfg & {#line: "      dangerouslyAllowOutsideDevelopment: false"}).out] @contains()
}

"credentialsSecret and credentialKeys: each key an optional variable from the Secret": test.#AddonRender & _base & {
	parameter: {credentialsSecret: "portal-creds", credentialKeys: ["GITHUB_TOKEN", "AUTH_OIDC_CLIENT_SECRET"]}
	expect: components: backstage: properties: values: backstage: extraEnvVars: [
		{name: "GITHUB_TOKEN", valueFrom: secretKeyRef: {name: "portal-creds", key: "GITHUB_TOKEN", optional: true}},
		{name: "AUTH_OIDC_CLIENT_SECRET", valueFrom: secretKeyRef: {name: "portal-creds", key: "AUTH_OIDC_CLIENT_SECRET", optional: true}},
	] @exact()
}

"appConfig goes in the chart's own config file, loaded last, so it wins over the addon's": test.#AddonRender & _base & {
	parameter: appConfig: {organization: name: "Acme", app: title: "Acme Portal"}
	expect: components: backstage: properties: values: backstage: {
		appConfig: {organization: name: "Acme", app: title: "Acme Portal"} @exact()
		extraAppConfig: [_ourConfig] @exact()
	}
}

"allowedHosts are the hosts Backstage may read catalog files from, beside the connector": test.#AddonRender & _base & {
	parameter: allowedHosts: ["github.com", "gitlab.example.com"]
	expect: components: backstage: properties: values: extraDeploy: [{
		_configMap
		data: "app-config.kubevela.yaml": =~"(?s)  reading:\n    allow:\n      - host: backstage-plugin-vela.vela-system:8080\n      - host: github.com\n      - host: gitlab.example.com\n"
	}] @contains()
}

"resources replace the default": test.#AddonRender & _base & {
	parameter: resources: requests: {cpu: "1", memory: "2Gi"}
	expect: components: backstage: properties: values: backstage: resources: {requests: {cpu: "1", memory: "2Gi"}} @exact()
}

"connectorResources replace the connector's default": test.#AddonRender & _base & {
	parameter: connectorResources: {requests: {cpu: "50m", memory: "64Mi"}, limits: {cpu: "1", memory: "128Mi"}}
	expect: components: "backstage-plugin-vela": traits: [_, {type: "resource", properties: {requests: {cpu: "50m", memory: "64Mi"}, limits: {cpu: "1", memory: "128Mi"}}}]
}

_tolerations: [{key: "dedicated", operator: "Equal", value: "portal", effect: "NoSchedule"}]
_affinity: nodeAffinity: requiredDuringSchedulingIgnoredDuringExecution: nodeSelectorTerms: [{matchExpressions: [{key: "zone", operator: "In", values: ["a"]}]}]

"the Pods fields reach Backstage's pod and the connector's": test.#AddonRender & _base & {
	parameter: {nodeSelector: pool: "portal", tolerations: _tolerations, affinity: _affinity, priorityClassName: "platform"}
	expect: {
		components: backstage: properties: values: backstage: {
			nodeSelector: pool: "portal"
			tolerations:       _tolerations
			affinity:          _affinity
			priorityClassName: "platform"
		}
		components: "backstage-plugin-vela": traits: [_, _, {
			type: "json-merge-patch"
			properties: spec: template: spec: {nodeSelector: pool: "portal", tolerations: _tolerations, affinity: _affinity, priorityClassName: "platform"}
		}] @exact()
	}
}

"imageRegistry and imagePullSecrets reach both images": test.#AddonRender & _base & {
	parameter: {imageRegistry: "mirror.example.com/hub/", imagePullSecrets: ["mirror-creds"]}
	expect: {
		components: backstage: properties: values: global: {imageRegistry: "mirror.example.com/hub", imagePullSecrets: ["mirror-creds"]}
		components: "backstage-plugin-vela": properties: {
			image: "mirror.example.com/hub/kubevela/backstage-connector:v0.5.0"
			imagePullSecrets: ["mirror-creds"]
		}
	}
}

"values win over a parameter": test.#AddonRender & _base & {
	parameter: {replicas: 1, values: backstage: {replicas: 3, podAnnotations: team: "portal"}}
	expect: components: backstage: properties: values: backstage: {replicas: 3, podAnnotations: team: "portal", image: _stockImage}
}

"chartInstall false: the connector and the traits, no chart": test.#AddonRender & _base & {
	parameter: chartInstall: false
	expect: {
		application: _noChart
		components: "backstage-plugin-vela": type: "webservice"
		components: "backstage-db"?: _|_
	}
}

"installWith flux writes a HelmRelease with the same values": test.#AddonRender & _base & {
	parameter: installWith: "flux"
	expect: {
		application: _noChart
		components: backstage: {
			type: "k8s-objects"
			properties: objects: [{kind: "HelmRepository", spec: url: "https://backstage.github.io/charts"}, {
				kind: "HelmRelease"
				spec: {
					releaseName:     "backstage"
					targetNamespace: "backstage"
					chart: spec: {chart: "backstage", version: "2.13.0"}
					values: backstage: {image: _stockImage, extraAppConfig: [_ourConfig]}
				}
			}]
		}
		components: "backstage-plugin-vela": type: "webservice"
		plan: {
			scenarios: flux: true
			dependencies: [{name: "fluxcd", version: ">=4.0.0"}] @exact()
		}
	}
}

"installWith argo writes an Argo CD Application with the same values": test.#AddonRender & _base & {
	parameter: installWith: "argo"
	expect: {
		application: _noChart
		components: backstage: properties: objects: [{
			kind: "Application"
			spec: source: {repoURL: "https://backstage.github.io/charts", chart: "backstage", targetRevision: "2.13.0", helm: values: =~"repository: backstage/backstage"}
		}]
		plan: {
			scenarios: argo: true
			dependencies: [{name: "argocd", version: ">=1.0.0"}] @exact()
		}
	}
}

"nothing secret in the render: no password, token or client secret": test.#AddonRender & _base & {
	parameter: {database: "external", external: {host: "pg", secret: "pg"}}
	expect: components: backstage: properties: values: {
		// Every credential is a reference to a Secret.
		backstage: extraEnvVars: [
			{name: "GITHUB_TOKEN", value?: _|_, valueFrom: secretKeyRef: name: "backstage-credentials"},
			{name: "POSTGRES_HOST", value: "pg"},
			{name: "POSTGRES_PORT", value: "5432"},
			{name: "POSTGRES_DB", value: "backstage"},
			{name: "POSTGRES_USER", value?: _|_, valueFrom: secretKeyRef: name: "pg"},
			{name: "POSTGRES_PASSWORD", value?: _|_, valueFrom: secretKeyRef: name: "pg"},
		] @exact()
		// A key naming a secret holds a variable, never a value.
		extraDeploy: [{_configMap, data: "app-config.kubevela.yaml": !~"(?im)^\\s*[a-z_]*(password|token|secret)[a-z_]*: [^$]"}] @contains()
	}
}

// 1.2.0's parameters, each kept or mapped.

"1.2.0 name and clusters are accepted and ignored: everything runs on the hub": test.#AddonRender & _base & {
	parameter: {name: "addon-backstage", clusters: ["local", "edge"]}
	expect: application: spec: policies: [{type: "topology", name: "deploy-backstage", properties: clusters: ["local"]}] @contains()
}

"1.2.0 pluginOnly: the connector alone, on a Service of serviceType": test.#AddonRender & _base & {
	parameter: {pluginOnly: true, serviceType: "NodePort"}
	expect: {
		application: _noChart
		components: "backstage-plugin-vela": properties: exposeType: "NodePort"
		plan: scenarios: {flux: false, argo: false, "cloudnative-pg": false}
	}
}

"chartInstall false exposes the connector on serviceType too, for a Backstage elsewhere": test.#AddonRender & _base & {
	parameter: {chartInstall: false, serviceType: "LoadBalancer"}
	expect: components: "backstage-plugin-vela": properties: exposeType: "LoadBalancer"
}

"1.2.0 cpu and memory size the connector, requests and limits both": test.#AddonRender & _base & {
	parameter: {cpu: 0.2, memory: "300Mi"}
	expect: components: "backstage-plugin-vela": traits: [_, {type: "resource", properties: {requests: {cpu: 0.2, memory: "300Mi"}, limits: {cpu: 0.2, memory: "300Mi"}}}, ...]
}

"1.2.0 cpu alone keeps 1.2.0's memory": test.#AddonRender & _base & {
	parameter: cpu: 0.2
	expect: components: "backstage-plugin-vela": traits: [_, {properties: {requests: {cpu: 0.2, memory: "200Mi"}}}, ...]
}

"1.2.0 backstageapp sizes Backstage, requests and limits both": test.#AddonRender & _base & {
	parameter: backstageapp: {cpu: 1, memory: "1Gi"}
	expect: components: backstage: properties: values: backstage: resources: {requests: {cpu: 1, memory: "1Gi"}, limits: {cpu: 1, memory: "1Gi"}} @exact()
}

"resources win over 1.2.0's backstageapp": test.#AddonRender & _base & {
	parameter: {backstageapp: {cpu: 1}, resources: requests: memory: "768Mi"}
	expect: components: backstage: properties: values: backstage: resources: {requests: memory: "768Mi"} @exact()
}

"1.2.0 image is kept: someone's own image carries over": test.#AddonRender & _base & {
	previousVersion: "1.2.0"
	previousParameters: image: "registry.example.com/acme/backstage:2.1.0"
	parameter: image:          "registry.example.com/acme/backstage:2.1.0"
	expect: components: backstage: properties: values: backstage: image: {registry: "registry.example.com", repository: "acme/backstage", tag: "2.1.0"}
}

"an upgrade from 1.2.0 refuses namespace vela-system, where 1.2.0's Backstage still runs": test.#AddonRender & _base & {
	previousVersion: "1.2.0"
	parameter: namespace: "vela-system"
	expect: error: =~"namespace vela-system on an upgrade from 1.2.0 would install over 1.2.0's own backstage Deployment"
}

"a fresh install may use vela-system": test.#AddonRender & _base & {
	parameter: namespace: "vela-system"
	expect: components: backstage: properties: release: namespace: "vela-system"
}

"an upgrade from 1.2.0 installs into backstage and keeps the connector's name and account": test.#AddonRender & _base & {
	previousVersion: "1.2.0"
	expect: {
		components: backstage: properties: release: namespace: "backstage"
		components: "backstage-plugin-vela": traits: [{type: "service-account", properties: name: "vela-app-read"}, ...]
	}
}

"refuses a connectorImage that isn't a reference": test.#AddonRender & _base & {
	parameter: connectorImage: "not an image"
	expect: error: =~"connectorImage not an image is not an image reference"
}

// catalog.source velaux: the connector relays VelaUX's catalog with a service key.

"catalog.source velaux: the connector relays VelaUX's catalog, reading only its key's Secret": test.#AddonRender & _base & {
	parameter: catalog: {source: "velaux", velaux: url: "https://velaux-portal-server.vela-system.svc:8443"}
	expect: components: "backstage-plugin-vela": {
		properties: args: [
			"--exclude-namespaces=vela-system",
			"--source=velaux",
			"--velaux-api=https://velaux-portal-server.vela-system.svc:8443",
			"--velaux-key-secret=backstage-velaux-key",
		] @exact()
		traits: [{
			type: "service-account"
			properties: {
				name:   "vela-app-read"
				create: true
				privileges: [{scope: "namespace", apiGroups: [""], resources: ["secrets"], resourceNames: ["backstage-velaux-key"], verbs: ["get"]}] @exact()
			}
		}, ...]
	}
}

"catalog.source velaux keeps Backstage's Location, so nothing is orphaned by the switch": test.#AddonRender & _base & {
	parameter: catalog: {source: "velaux", velaux: url: "https://velaux.example.com"}
	expect: components: backstage: properties: values: extraDeploy: [(#cfg & {#line: "      target: http://backstage-plugin-vela.vela-system:8080/catalog-info.yaml"}).out] @contains()
}

"catalog.velaux.keySecret names the key's Secret": test.#AddonRender & _base & {
	parameter: catalog: {source: "velaux", velaux: {url: "https://velaux.example.com", keySecret: "portal-key"}}
	expect: components: "backstage-plugin-vela": {
		properties: args: [_, _, _, "--velaux-key-secret=portal-key"] @exact()
		traits: [{properties: privileges: [{resourceNames: ["portal-key"]}]}, ...]
	}
}

"velauxURL is the link base in velaux mode too": test.#AddonRender & _base & {
	parameter: {velauxURL: "https://portal.example.com", catalog: {source: "velaux", velaux: url: "https://velaux.example.com"}}
	expect: components: "backstage-plugin-vela": properties: args: ["--velaux-url=https://portal.example.com", ...]
}

"refuses catalog.source velaux without catalog.velaux.url": test.#AddonRender & _base & {
	parameter: catalog: source: "velaux"
	expect: error: =~"catalog.source velaux needs catalog.velaux.url"
}

"refuses catalog.velaux with catalog.source connector": test.#AddonRender & _base & {
	parameter: catalog: velaux: url: "https://velaux.example.com"
	expect: error: =~"catalog.velaux is for catalog.source velaux"
}

"refuses catalog.source velaux with connector false: the relay is the connector": test.#AddonRender & _base & {
	parameter: {connector: false, catalog: {source: "velaux", velaux: url: "https://velaux.example.com"}}
	expect: error: =~"catalog.source velaux needs connector"
}

"nothing secret in the render in velaux mode: no service key": test.#AddonRender & _base & {
	parameter: {velauxURL: "https://velaux.example.com", catalog: {source: "velaux", velaux: url: "https://velaux.example.com"}}
	expect: {
		components: "backstage-plugin-vela": properties: {
			args: [=~"vsk_"] @contains() @not()
			env?: _|_
		}
		components: backstage: properties: values: extraDeploy: [{_configMap, data: "app-config.kubevela.yaml": !~"vsk_"}] @contains()
	}
}

// The Kubernetes tab across hubs: each hub a cluster Backstage knows, by the hub's name.

"kubernetesClusters: each hub a cluster, its token from its Secret by reference and its CA as a file": test.#AddonRender & _base & {
	parameter: {
		kubernetesLocalName: "eu"
		kubernetesClusters: [{name: "us", url: "https://us.example.com:6443", secret: "backstage-cluster-us"}]
	}
	expect: components: backstage: properties: values: {
		backstage: {
			extraEnvVars: [_, {
				name: "K8S_CLUSTER_US_TOKEN"
				value?: _|_
				valueFrom: secretKeyRef: {name: "backstage-cluster-us", key: "token", optional: true}
			}] @exact()
			extraVolumes: [_, {name: "cluster-us", secret: {secretName: "backstage-cluster-us", optional: true, items: [{key: "ca.crt", path: "ca.crt"}]}}] @exact()
			extraVolumeMounts: [{name: "cluster-us", mountPath: "/app/kubevela-clusters/us", readOnly: true}] @contains()
		}
		extraDeploy: [{
			_configMap
			data: "app-config.kubevela.yaml": =~"""
				      clusters:
				        - name: eu
				          url: https://kubernetes.default.svc
				          authProvider: serviceAccount
				          caFilePath: /var/run/secrets/kubernetes.io/serviceaccount/ca.crt
				        - name: us
				          url: https://us.example.com:6443
				          authProvider: serviceAccount
				          serviceAccountToken: \\$\\{K8S_CLUSTER_US_TOKEN\\}
				          caFile: /app/kubevela-clusters/us/ca.crt
				"""
		}] @contains()
	}
}

"a hub's cluster name with a hyphen makes a variable Backstage reads": test.#AddonRender & _base & {
	parameter: kubernetesClusters: [{name: "us-east", url: "https://us-east.example.com", secret: "us-east"}]
	expect: components: backstage: properties: values: backstage: extraEnvVars: [_, {name: "K8S_CLUSTER_US_EAST_TOKEN"}] @exact()
}

"kubernetesLocalName names the cluster Backstage runs on": test.#AddonRender & _base & {
	parameter: kubernetesLocalName: "eu"
	expect: components: backstage: properties: values: extraDeploy: [(#cfg & {#line: "        - name: eu"}).out] @contains()
}

"refuses kubernetesClusters with kubernetes false": test.#AddonRender & _base & {
	parameter: {kubernetes: false, kubernetesClusters: [{name: "us", url: "https://us.example.com", secret: "us"}]}
	expect: error: =~"kubernetesClusters needs kubernetes"
}

"refuses a cluster named as the local one, or twice": test.#AddonRender & _base & {
	parameter: kubernetesClusters: [{name: "local", url: "https://us.example.com", secret: "us"}]
	expect: error: =~"kubernetesClusters names local twice"
}

"nothing secret in the render with other clusters: no token": test.#AddonRender & _base & {
	parameter: kubernetesClusters: [{name: "us", url: "https://us.example.com", secret: "us"}]
	expect: components: backstage: properties: values: extraDeploy: [{_configMap, data: "app-config.kubevela.yaml": !~"(?im)^\\s*serviceAccountToken: [^$]"}] @contains()
}

"refuses two clusters of one name": test.#AddonRender & _base & {
	parameter: kubernetesClusters: [{name: "us", url: "https://a.example.com", secret: "a"}, {name: "us", url: "https://b.example.com", secret: "b"}]
	expect: error: =~"kubernetesClusters names us twice"
}

// templates: the shipped template, or VelaUX's, one per component type.

_velaux: catalog: {source: "velaux", velaux: url: "https://velaux.example.com"}

"with defaults the config and catalog files are 2.1.0's, byte for byte": test.#AddonRender & _base & {
	expect: components: backstage: properties: values: backstage: podAnnotations: "checksum/kubevela-config": _defaultChecksum
}

"templates.source velaux reads VelaUX's templates through the relay, in place of the shipped one": test.#AddonRender & _base & {
	parameter: {_velaux, templates: source: "velaux"}
	expect: components: backstage: properties: values: {
		extraDeploy: [
			{_configMap, data: "app-config.kubevela.yaml": =~"(?m)^      target: http://backstage-plugin-vela.vela-system:8080/templates.yaml\\?components=webservice,worker,task,cron-task,daemon,statefulset&traits=scaler,gateway,resource,env,labels,annotations,storage,hpa,backstage$" & !~"(?m)^      target: ./kubevela-catalog/template.yaml$"},
			{_catalogMap, data: {"org.yaml": =~"kind: Group", "template.yaml"?: _|_, "skeleton-app.yaml"?: _|_}},
		] @contains()
		backstage: extraVolumeMounts: [{subPath: "org.yaml"}] @exact()
	}
}

"the templates Location takes Templates and the portal's per-hub Locations": test.#AddonRender & _base & {
	parameter: {_velaux, templates: source: "velaux"}
	expect: components: backstage: properties: values: extraDeploy: [{
		_configMap
		data: "app-config.kubevela.yaml": =~"(?m)templates\\.yaml\\?components=[^\\n]*\\n      rules:\\n        - allow:\\n            - Template\\n            - Location\\n"
	}] @contains()
}

"a Global Portal's per-hub template Locations are allowed Templates by a global rule": test.#AddonRender & _base & {
	parameter: {_velaux, templates: source: "velaux"}
	expect: components: backstage: properties: values: extraDeploy: [{
		_configMap
		data: "app-config.kubevela.yaml": =~"(?m)^    - allow:\\n        - Template\\n      locations:\\n        - type: url\\n          pattern: http://backstage-plugin-vela.vela-system:8080/hubs/\\*/templates.yaml\\*\\n"
	}] @contains()
}

"templates.components and traits shape the templates read": test.#AddonRender & _base & {
	parameter: {_velaux, templates: {source: "velaux", components: ["*"], traits: ["scaler", "backstage"]}}
	expect: components: backstage: properties: values: extraDeploy: [
		(#cfg & {#line: "      target: http://backstage-plugin-vela.vela-system:8080/templates.yaml\\?components=\\*&traits=scaler,backstage"}).out,
	] @contains()
}

"templates.source shipped ignores components and traits": test.#AddonRender & _base & {
	parameter: templates: components: ["webservice"]
	expect: components: backstage: properties: values: backstage: podAnnotations: "checksum/kubevela-config": _defaultChecksum
}

"softwareTemplates false turns VelaUX's templates off too": test.#AddonRender & _base & {
	parameter: {_velaux, softwareTemplates: false, templates: source: "velaux"}
	expect: components: backstage: properties: values: extraDeploy: [
		{_configMap, data: "app-config.kubevela.yaml": !~"templates\\.yaml" & !~"(?m)^ *- Template$"},
	] @contains()
}

"refuses templates.source velaux without catalog.source velaux": test.#AddonRender & _base & {
	parameter: templates: source: "velaux"
	expect: error: =~"templates.source velaux needs catalog.source velaux"
}

"refuses templates.source velaux with connector false: the relay is the connector": test.#AddonRender & _base & {
	parameter: {_velaux, connector: false, templates: source: "velaux"}
	expect: error: =~"catalog.source velaux needs connector"
}

"refuses templates.source velaux with no components": test.#AddonRender & _base & {
	parameter: {_velaux, templates: {source: "velaux", components: []}}
	expect: error: =~"templates.components is empty"
}

"refuses a component that isn't a name": test.#AddonRender & _base & {
	parameter: {_velaux, templates: {source: "velaux", components: ["Web Service"]}}
	expect: error: =~"components"
}
