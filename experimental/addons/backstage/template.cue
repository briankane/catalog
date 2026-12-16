package main

import (
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"encoding/yaml"
	"regexp"
	"strings"
)

// pluginOnly is 1.2.0's chartInstall false.
if parameter.pluginOnly {
	parameter: chartInstall: false
}

// An image reference: an optional registry (a first segment with a dot or a port, or localhost), the repository, then
// a tag, a digest or both.
#ImageRef: {
	ref: string
	let RE = "^(?:((?:[a-zA-Z0-9-]+\\.)+[a-zA-Z0-9-]+(?::[0-9]+)?|[a-zA-Z0-9-]+:[0-9]+|localhost)/)?([a-z0-9]+(?:[._-][a-z0-9]+)*(?:/[a-z0-9]+(?:[._-][a-z0-9]+)*)*)(?::([A-Za-z0-9_][A-Za-z0-9_.-]{0,127}))?(?:@(sha256:[a-f0-9]{64}))?$"
	ok: regexp.Match(RE, ref)
	if ok {
		let M = regexp.FindSubmatch(RE, ref)
		registry: [if M[1] != "" {M[1]}, "docker.io"][0]
		repository: M[2]
		tag: [if M[3] != "" {M[3]}, "latest"][0]
		digest: M[4]
		// The reference under another registry, as the chart's global.imageRegistry does it.
		#under: {
			#registry: string
			out: "\(#registry)/\(repository)" + [if M[3] != "" {":\(M[3])"}, ""][0] + [if M[4] != "" {"@\(M[4])"}, ""][0]
		}
	}
}

_image: #ImageRef & {ref: parameter.image}
_connectorRef: #ImageRef & {ref: parameter.connectorImage}
_registry: [if parameter.imageRegistry != _|_ {strings.TrimSuffix(parameter.imageRegistry, "/")}, ""][0]
_connectorImage: [
	if _registry != "" if _connectorRef.ok {(_connectorRef.#under & {#registry: _registry}).out},
	parameter.connectorImage,
][0]

// Backstage answers only at the address it is told.
_url: [
	if parameter.url != _|_ {strings.TrimSuffix(parameter.url, "/")},
	if parameter.gateway != _|_ {"https://\(parameter.gateway.host)"},
	if parameter.ingress != _|_ if parameter.ingress.tlsSecret != _|_ {"https://\(parameter.ingress.host)"},
	if parameter.ingress != _|_ {"http://\(parameter.ingress.host)"},
	"http://localhost:7007",
][0]

// The connector keeps 1.2.0's name, namespace and account, so an upgrade updates it in place, and images built on
// the old provider module still find it.
_connector: "backstage-plugin-vela"
_connectorHost: "\(_connector).vela-system:8080"

_memory: parameter.database == "memory"
_cnpg: [if parameter.database == "cloudnativePG" {parameter.cloudnativePG}, {}][0]
_external: [if parameter.database == "external" if parameter.external.host != _|_ if parameter.external.secret != _|_ {parameter.external}, {}][0]
_dbSecret: "\(_cnpg.cluster)-app"

_env: [
	for k in parameter.credentialKeys {
		name: k
		valueFrom: secretKeyRef: {name: parameter.credentialsSecret, key: k, optional: true}
	},
	if _cnpg.cluster != _|_ for v in [["POSTGRES_HOST", "host"], ["POSTGRES_PORT", "port"], ["POSTGRES_DB", "dbname"], ["POSTGRES_USER", "username"], ["POSTGRES_PASSWORD", "password"]] {
		name: v[0]
		valueFrom: secretKeyRef: {name: _dbSecret, key: v[1]}
	},
	if _external.host != _|_ {name: "POSTGRES_HOST", value: _external.host},
	if _external.host != _|_ {name: "POSTGRES_PORT", value: "\(_external.port)"},
	if _external.host != _|_ {name: "POSTGRES_DB", value: _external.database},
	if _external.host != _|_ {name: "POSTGRES_USER", valueFrom: secretKeyRef: {name: _external.secret, key: _external.usernameKey}},
	if _external.host != _|_ {name: "POSTGRES_PASSWORD", valueFrom: secretKeyRef: {name: _external.secret, key: _external.passwordKey}},
	for c in _clusters {name: c.tokenVar, valueFrom: secretKeyRef: {name: c.secret, key: "token", optional: true}},
]

// The other clusters the Kubernetes tab reads: each token by reference into a variable, each CA as a file from
// the same Secret, both optional so Backstage starts before the Secret is made.
_clusters: [if parameter.kubernetes for c in parameter.kubernetesClusters {
	c
	tokenVar: "K8S_CLUSTER_\(strings.Replace(strings.ToUpper(c.name), "-", "_", -1))_TOKEN"
	dir:      "/app/kubevela-clusters/\(c.name)"
}]

// The workload kinds the Kubernetes tab shows, and its role reads. No ConfigMaps or Secrets.
_objectTypes: ["pods", "services", "deployments", "replicasets", "statefulsets", "daemonsets", "jobs", "cronjobs", "horizontalpodautoscalers", "ingresses", "limitranges", "resourcequotas"]

// The addon's app-config, loaded after the image's own files and before appConfig, which wins over it.
_appConfig: {
	app: baseUrl: _url
	backend: {
		baseUrl: _url
		cors: origin: _url
		database: [
			if _memory {client: "better-sqlite3", connection: ":memory:"},
			// One database, a schema per plugin, so the user needs no right to create databases.
			{
				client:             "pg"
				pluginDivisionMode: "schema"
				// The database exists already; checking means connecting to the postgres database, which
				// CloudNativePG's app user may not. Each plugin's schema is made all the same.
				ensureExists:       false
				ensureSchemaExists: true
				connection: {
					host:     "${POSTGRES_HOST}"
					port:     "${POSTGRES_PORT}"
					user:     "${POSTGRES_USER}"
					password: "${POSTGRES_PASSWORD}"
					database: "${POSTGRES_DB}"
				}
			},
		][0]
		reading: allow: [
			if parameter.connector {host: _connectorHost},
			for h in parameter.allowedHosts {host: h},
		]
	}
	// The stock image signs in as a guest, which production mode refuses unless told otherwise.
	auth: providers: guest: dangerouslyAllowOutsideDevelopment: parameter.guestSignIn
	catalog: {
		// An Application's entities go when it does.
		orphanStrategy: "delete"
		rules: [
			{allow: ["Component", "System", "API", "Resource", "Location", "Group", "User", "Domain"]},
			// A Global Portal's templates index is Locations, one per hub, whose own reads only the global rules cover.
			if _generated {
				allow: ["Template"]
				locations: [{type: "url", pattern: "http://\(_connectorHost)/hubs/*/templates.yaml*"}]
			},
		]
		// These replace the image's example locations.
		locations: [
			if parameter.connector {type: "url", target: "http://\(_connectorHost)/catalog-info.yaml"},
			{type: "file", target: "./kubevela-catalog/org.yaml"},
			if _shipped {
				type:   "file"
				target: "./kubevela-catalog/template.yaml"
				rules: [{allow: ["Template"]}]
			},
			if _generated {
				type:   "url"
				target: "http://\(_connectorHost)/templates.yaml?components=\(strings.Join(parameter.templates.components, ","))&traits=\(strings.Join(parameter.templates.traits, ","))"
				rules: [{allow: ["Template", "Location"]}]
			},
		]
	}
	if parameter.kubernetes {
		// The hub, read with the pod's own ServiceAccount token.
		kubernetes: {
			// Each entity naming its cluster in backstage.io/kubernetes-cluster is looked up there alone; one naming
			// none, on every cluster, as multiTenant does.
			serviceLocatorMethod: type: "singleTenant"
			clusterLocatorMethods: [{
				type: "config"
				clusters: [{
					name:         parameter.kubernetesLocalName
					url:          "https://kubernetes.default.svc"
					authProvider: "serviceAccount"
					caFilePath:   "/var/run/secrets/kubernetes.io/serviceaccount/ca.crt"
				}, for c in _clusters {
					name:                c.name
					url:                 c.url
					authProvider:        "serviceAccount"
					serviceAccountToken: "${\(c.tokenVar)}"
					caFile:              "\(c.dir)/ca.crt"
				}]
			}]
			objectTypes: _objectTypes
		}
	}
}

_kubernetesRole: "backstage-kubernetes-read"
_read: ["get", "list", "watch"]

_configData: "app-config.kubevela.yaml": yaml.Marshal(_appConfig)

_catalogData: {
	"org.yaml": _orgYAML
	if _shipped {
		"template.yaml":      (#TplLiteral & {in: _templateYAML}).out
		"skeleton-app.yaml":  (#TplLiteral & {in: (#AppYAML & {#v: "values"}).out}).out
		"skeleton-README.md": (#TplLiteral & {in: _skeletonReadme}).out
	}
}

// The catalog files are mounted by subPath, which never sees a change, so the pods carry a checksum of both
// ConfigMaps and roll when either changes.
_checksum: hex.Encode(sha256.Sum256(json.Marshal([_configData, _catalogData])))

_objects: [
	{
		apiVersion: "v1"
		kind:       "ConfigMap"
		metadata: {name: "backstage-kubevela-config", namespace: parameter.namespace}
		data: _configData
	},
	{
		apiVersion: "v1"
		kind:       "ConfigMap"
		metadata: {name: "backstage-kubevela-catalog", namespace: parameter.namespace}
		data: _catalogData
	},
	if parameter.kubernetes {
		apiVersion: "rbac.authorization.k8s.io/v1"
		kind:       "ClusterRole"
		metadata: name: _kubernetesRole
		rules: [
			{apiGroups: [""], resources: ["pods", "pods/log", "services", "limitranges", "resourcequotas"], verbs: _read},
			{apiGroups: ["apps"], resources: ["deployments", "replicasets", "statefulsets", "daemonsets"], verbs: _read},
			{apiGroups: ["batch"], resources: ["jobs", "cronjobs"], verbs: _read},
			{apiGroups: ["autoscaling"], resources: ["horizontalpodautoscalers"], verbs: _read},
			{apiGroups: ["networking.k8s.io"], resources: ["ingresses"], verbs: _read},
			{apiGroups: ["metrics.k8s.io"], resources: ["pods"], verbs: ["get", "list"]},
		]
	},
	if parameter.kubernetes {
		apiVersion: "rbac.authorization.k8s.io/v1"
		kind:       "ClusterRoleBinding"
		metadata: name: _kubernetesRole
		roleRef: {apiGroup: "rbac.authorization.k8s.io", kind: "ClusterRole", name: _kubernetesRole}
		subjects: [{kind: "ServiceAccount", name: "backstage", namespace: parameter.namespace}]
	},
]

// The chart renders extraDeploy through Helm's tpl, which reads {{ as the start of an action, so each one in
// Backstage's ${{ }} expressions is written as an action giving {{ back.
#TplLiteral: {
	in:  string
	out: strings.Replace(in, "{{", "{{ \"{{\" }}", -1)
}

// The catalog files go in one directory, the skeleton beneath it, as fetch:template reads it relative to the template.
_catalogItems: [
	{key: "org.yaml", path: "org.yaml"},
	if _shipped for k in ["template.yaml", "skeleton-app.yaml", "skeleton-README.md"] {
		key: k
		path: [if k == "template.yaml" {k}, strings.Replace(k, "skeleton-", "skeleton/", 1)][0]
	},
]

// 1.2.0's resource parameters apply only where the new ones are unset, with 1.2.0's defaults for the half not given.
_resources: [
	if parameter.resources != _|_ {parameter.resources},
	if parameter.backstageapp != _|_ {
		let R = {cpu: *parameter.backstageapp.cpu | 0.5, memory: *parameter.backstageapp.memory | "500Mi"}
		{requests: R, limits: R}
	},
	{requests: {cpu: "100m", memory: "512Mi"}, limits: memory: "1Gi"},
][0]
_connectorResources: [
	if parameter.connectorResources != _|_ {parameter.connectorResources},
	if parameter.cpu != _|_ || parameter.memory != _|_ {
		let R = {cpu: *parameter.cpu | 0.1, memory: *parameter.memory | "200Mi"}
		{requests: R, limits: R}
	},
	{requests: {cpu: "10m", memory: "32Mi"}, limits: {cpu: "200m", memory: "64Mi"}},
][0]

_scheduling: {
	if parameter.nodeSelector != _|_ {nodeSelector: parameter.nodeSelector}
	if parameter.tolerations != _|_ {tolerations: parameter.tolerations}
	if parameter.affinity != _|_ {affinity: parameter.affinity}
	if parameter.priorityClassName != _|_ {priorityClassName: parameter.priorityClassName}
}

_install: {
	// The chart installs no CRDs, so the owners check reads none.
	crdNames: []
	keepCRDs: false

	name:      "backstage"
	namespace: parameter.namespace
	chart: {
		source:  "backstage"
		repoURL: "https://backstage.github.io/charts"
		version: parameter.version
		// The first chart with backstage.priorityClassName.
		minVersion: "2.10.0"
		majors: [2]
	}
	// Each parameter becomes a default, so the same key in parameter.values wins.
	values: {
		backstage: {
			replicas: *parameter.replicas | _
			if _image.ok {
				image: {
					registry:   *_image.registry | _
					repository: *_image.repository | _
					tag:        *_image.tag | _
					digest:     *_image.digest | _
				}
			}
			// The chart's --config arguments replace the image's default list, so its own files come first.
			args: *[for f in parameter.imageConfigFiles for a in ["--config", f] {a}] | _
			extraAppConfig: *[{filename: "app-config.kubevela.yaml", configMapRef: "backstage-kubevela-config"}] | _
			// The chart loads its own config file last.
			if parameter.appConfig != _|_ {appConfig: *parameter.appConfig | _}
			extraEnvVars: *_env | _
			extraVolumes: *[
				{name: "kubevela-catalog", configMap: {name: "backstage-kubevela-catalog", items: _catalogItems}},
				for c in _clusters {name: "cluster-\(c.name)", secret: {secretName: c.secret, optional: true, items: [{key: "ca.crt", path: "ca.crt"}]}},
			] | _
			// A file each, by subPath: the scaffolder reads a path under a ConfigMap volume's ..data link as outside
			// its parent and refuses the skeleton.
			extraVolumeMounts: *[for i in _catalogItems {
				name:      "kubevela-catalog"
				mountPath: "/app/kubevela-catalog/\(i.path)"
				subPath:   i.path
				readOnly:  true
			}, for c in _clusters {name: "cluster-\(c.name)", mountPath: c.dir, readOnly: true}] | _
			podAnnotations: "checksum/kubevela-config": *_checksum | _
			resources: *_resources | _
			if parameter.highAvailability {pdb: {create: *true | _, minAvailable: *1 | _}}
			if parameter.nodeSelector != _|_ {nodeSelector: *parameter.nodeSelector | _}
			if parameter.tolerations != _|_ {tolerations: *parameter.tolerations | _}
			if parameter.affinity != _|_ {affinity: *parameter.affinity | _}
			if parameter.priorityClassName != _|_ {priorityClassName: *parameter.priorityClassName | _}
		}
		service: type: *parameter.serviceType | _
		serviceAccount: {
			create:                       *true | _
			name:                         *"backstage" | _
			automountServiceAccountToken: *parameter.kubernetes | _
		}
		if parameter.gateway != _|_ {
			httpRoute: {
				enabled: *true | _
				hostnames: *[parameter.gateway.host] | _
				parentRefs: *[parameter.gateway.parentRef] | _
			}
		}
		if parameter.ingress != _|_ {
			ingress: {
				enabled: *true | _
				host:    *parameter.ingress.host | _
				if parameter.ingress.className != _|_ {className: *parameter.ingress.className | _}
				if parameter.ingress.tlsSecret != _|_ {tls: {enabled: *true | _, secretName: *parameter.ingress.tlsSecret | _}}
			}
		}
		if _registry != "" || parameter.imagePullSecrets != _|_ {
			global: {
				if _registry != "" {imageRegistry: *_registry | _}
				if parameter.imagePullSecrets != _|_ {imagePullSecrets: *parameter.imagePullSecrets | _}
			}
		}
		extraDeploy: *_objects | _
	}
	// Topology: the hub alone, where the Applications the connector reads live.
	if _cnpg.cluster != _|_ {
		topologies: ["deploy-backstage"]
		// The database first, in Backstage's namespace, so Backstage starts with it there.
		deploySteps: [
			{name: "deploy-database", type: "deploy", properties: policies: ["backstage-database-only", "backstage-database"]},
			{name: "deploy-backstage", type: "deploy", properties: policies: ["backstage-components", "deploy-backstage"]},
		]
	}
}

// With catalog.source velaux the connector relays VelaUX's catalog, reading its service key from a Secret through
// the API: the key never passes through a parameter or a rendered object, so it is never in a ResourceTracker.
_relay: parameter.catalog.source == "velaux"
// The shipped template, or one per component type that VelaUX makes from its definitions, read through the relay.
_shipped:   parameter.softwareTemplates && parameter.templates.source == "shipped"
_generated: parameter.softwareTemplates && parameter.templates.source == "velaux" && _relay && parameter.connector

_keySecret: [if parameter.catalog.velaux != _|_ {parameter.catalog.velaux.keySecret}, "backstage-velaux-key"][0]

_connectorComponent: {
	name: _connector
	type: "webservice"
	properties: {
		image: _connectorImage
		// With no Backstage beside it, the connector is what a Backstage elsewhere reaches.
		exposeType: [if !parameter.chartInstall {parameter.serviceType}, "ClusterIP"][0]
		ports: [{port: 8080, protocol: "TCP", expose: true}]
		args: [
			if parameter.velauxURL != _|_ {"--velaux-url=\(parameter.velauxURL)"},
			// Set either way, so the addon decides what is listed rather than the connector's default.
			[if parameter.systemApplications {"--exclude-namespaces="}, "--exclude-namespaces=vela-system"][0],
			if _relay {"--source=velaux"},
			if _relay if parameter.catalog.velaux.url != _|_ {"--velaux-api=\(parameter.catalog.velaux.url)"},
			if _relay {"--velaux-key-secret=\(_keySecret)"},
		]
		if parameter.imagePullSecrets != _|_ {imagePullSecrets: parameter.imagePullSecrets}
		readinessProbe: httpGet: {path: "/healthz", port: 8080}
		livenessProbe: httpGet: {path: "/healthz", port: 8080}
	}
	traits: [{
		type: "service-account"
		properties: {
			name:   "vela-app-read"
			create: true
			// As a relay it reads nothing in the cluster but its key's Secret, never the Applications.
			privileges: [
				if !_relay {scope: "cluster", apiGroups: ["core.oam.dev"], resources: ["applications"], verbs: ["list", "watch"]},
				if _relay {scope: "namespace", apiGroups: [""], resources: ["secrets"], resourceNames: [_keySecret], verbs: ["get"]},
			]
		}
	}, {
		type:       "resource"
		properties: _connectorResources
	}, if len(_scheduling) > 0 {
		type: "json-merge-patch"
		properties: spec: template: spec: _scheduling
	}]
}

_database: {
	name: _cnpg.cluster
	type: "cloudnative-pg/v1alpha1/cluster"
	properties: {instances: _cnpg.instances, storage: size: _cnpg.storage}
}

_fromOne: [if context.addon.previousVersion != _|_ if context.addon.previousVersion.major == 1 {true}, false][0]

// Addon templates take no errs, so a refusal is a conflict whose path is the message.
_problems: [
	if !_image.ok {"image \(parameter.image) is not an image reference, such as registry.example.com/platform/backstage:1.4.2"},
	if !_connectorRef.ok {"connectorImage \(parameter.connectorImage) is not an image reference"},
	if _relay if parameter.catalog.velaux == _|_ || parameter.catalog.velaux.url == _|_ {
		"catalog.source velaux needs catalog.velaux.url, the VelaUX or Global Portal the connector reads"
	},
	if !_relay if parameter.catalog.velaux != _|_ {"catalog.velaux is for catalog.source velaux: set source velaux, or leave velaux unset"},
	if !parameter.kubernetes && len(parameter.kubernetesClusters) > 0 {"kubernetesClusters needs kubernetes: the clusters are for the Kubernetes tab"},
	for i, c in parameter.kubernetesClusters if c.name == parameter.kubernetesLocalName || len([for j, d in parameter.kubernetesClusters if j < i && d.name == c.name {d}]) > 0 {
		"kubernetesClusters names \(c.name) twice: each cluster, the local one among them, needs a name of its own"
	},
	if parameter.templates.source == "velaux" && !_relay {
		"templates.source velaux needs catalog.source velaux: the templates are read from VelaUX through the connector's relay, with its service key"
	},
	if parameter.templates.source == "velaux" && len(parameter.templates.components) == 0 {
		"templates.components is empty: name the component types that get a template, or \"*\" for every one"
	},
	if _relay && !parameter.connector {"catalog.source velaux needs connector: the connector is what relays VelaUX's catalog to Backstage"},
	if parameter.gateway != _|_ && parameter.ingress != _|_ {"gateway and ingress both expose Backstage: set one"},
	if parameter.database == "external" if parameter.external.host == _|_ || parameter.external.secret == _|_ {
		"database external needs external.host and external.secret, the Secret holding the user and password"
	},
	for d in ["cloudnativePG", "external"] if parameter.database != d if parameter[d] != _|_ {
		"\(d) is for database \(d): set database to \(d), or leave \(d) unset"
	},
	if _memory && parameter.replicas > 1 {
		"replicas \(parameter.replicas) needs a Postgres database: in memory, each pod would keep a catalog of its own. Set database cloudnativePG or external"
	},
	if parameter.highAvailability && parameter.replicas < 2 {
		"highAvailability needs replicas of 2 or more: a disruption budget over one pod blocks every node drain"
	},
	if _fromOne && parameter.chartInstall && parameter.namespace == "vela-system" {
		"namespace vela-system on an upgrade from 1.2.0 would install over 1.2.0's own backstage Deployment and Service, which Helm refuses: upgrade with the default namespace, backstage, first"
	},
]
if len(_problems) > 0 {
	_refuse: "\(_problems[0])": true & false
}

output: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	spec: {
		components: [
			for c in _install.components {c},
			if parameter.connector {_connectorComponent},
			if parameter.chartInstall if _cnpg.cluster != _|_ {_database},
		]
		policies: [
			for p in _install.policies {p},
			{type: "topology", name: "deploy-backstage", properties: clusters: ["local"]},
			if parameter.chartInstall if _cnpg.cluster != _|_ {
				type: "topology"
				name: "backstage-database"
				properties: {clusters: ["local"], namespace: parameter.namespace}
			},
			if parameter.chartInstall if _cnpg.cluster != _|_ {
				type: "override"
				name: "backstage-database-only"
				properties: selector: [_cnpg.cluster]
			},
			if parameter.chartInstall if _cnpg.cluster != _|_ {
				type: "override"
				name: "backstage-components"
				properties: selector: [for c in _install.components {c.name}, if parameter.connector {_connector}]
			},
		]
	}
}
