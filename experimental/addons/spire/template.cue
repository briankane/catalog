package main

import (
	"list"
	"regexp"
	"strconv"
	"strings"
)

// SPIRE as its hardened charts lay it out with recommendations on: the spire-crds chart, then the spire umbrella chart
// (server and controller-manager in spire-server, agents and the SPIFFE CSI driver in spire-system), then the same
// chart again as spire-oidc, with the OIDC discovery provider alone in a namespace of its own, all released in
// spire-mgmt. Identities beyond the
// default one, and federation, are the crate's components, in Applications of their own in vela-system.
//
//   guard ◄ spire-crds ◄ spire ◄ spire-oidc, spire-in-use-guard ◄ spire-in-use
//                          ▲ verify (agents ready, the bundle published)
//
// The OIDC provider mounts the Workload API through the CSI driver, and a pod whose CSI driver has gone never finishes
// terminating. The chart's own pre-delete hook deletes the provider first, but the vela installer runs no hooks, so the
// provider is a release of its own, in a namespace that release makes: disabling deletes spire-oidc first and waits
// for that namespace to go, which it does once the provider's pods have, while spire's CSI driver still runs.
//
// Disabling deletes spire-in-use first, which an admission policy refuses while any ClusterSPIFFEID,
// ClusterFederatedTrustDomain or ClusterStaticEntry of this install's class exists that the chart didn't make.

_topology: "deploy-spire"

// The Helm release namespace, as the chart's README installs it; the chart makes spire-server and spire-system.
_namespace:       "spire-mgmt"
_serverNamespace: "spire-server"
_systemNamespace: "spire-system"
_oidcNamespace:   "spire-oidc"

// The controller-manager reconciles only the custom resources of its class, <release namespace>-<release>, and the
// chart names its own after it.
_className: "\(_namespace)-spire"

// The spire-crds chart each spire minor was released with, as the chart's upgrade notes pair them.
_crdsFor: {"31": "0.6.1"}
_major: [if parameter.version =~ "^[~^=v>]*[0-9]+" {regexp.FindSubmatch("([0-9]+)", parameter.version)[1]}, ""][0]
_minor: [if parameter.version =~ "^[~^=v>]*0\\.[0-9]+" {regexp.FindSubmatch("0\\.([0-9]+)", parameter.version)[1]}, ""][0]

_registry: [if parameter.imageRegistry != _|_ {strings.TrimSuffix(parameter.imageRegistry, "/")}, ""][0]
_clusters: [if parameter.clusters != _|_ if len(parameter.clusters) > 0 {parameter.clusters}, ["local"]][0]
_multi: len(_clusters) > 1

// Each cluster's own trust domain: the one given with one cluster, the cluster's name in front of it with more.
_trustDomain: {for c in _clusters {(c): [if _multi {"\(c).\(parameter.trustDomain)"}, parameter.trustDomain][0]}}

_datastore:   parameter.datastore
_certManager: parameter.upstreamAuthority == "certManager"

// #Seconds reads a Go duration of hours, minutes and seconds.
#Seconds: {
	in: string
	out: list.Sum([for m in regexp.FindAllSubmatch("([0-9]+)(h|m|s)", in, -1) {
		strconv.Atoi(m[1]) * {h: 3600, m: 60, s: 1}[m[2]]
	}])
}

// What a user may not set through values: each lands in the Application and the ResourceTracker as written, a password,
// a root CA key or a credential for another cluster.
let V = [if parameter.values != _|_ if parameter.values.spire != _|_ {parameter.values.spire}, {}][0]
let VO = [if parameter.values != _|_ if parameter.values["spire-oidc"] != _|_ {parameter.values["spire-oidc"]}, {}][0]
let S = [if V["spire-server"] != _|_ {V["spire-server"]}, {}][0]
_valueProblems: [
	if S.dataStore != _|_ if S.dataStore.sql != _|_ if S.dataStore.sql.password != _|_ {
		"values.spire.spire-server.dataStore.sql.password would put the database password in the Application: name a Secret in datastore.postgres.passwordSecret"
	},
	if S.dataStore != _|_ if S.dataStore.sql != _|_ if S.dataStore.sql.readOnly != _|_ if S.dataStore.sql.readOnly.password != _|_ {
		"values.spire.spire-server.dataStore.sql.readOnly.password would put a database password in the Application: use the chart's readOnly.externalSecret"
	},
	if S.upstreamAuthority != _|_ if S.upstreamAuthority.disk != _|_ {
		"values.spire.spire-server.upstreamAuthority.disk would put an upstream CA's private key in the Application: use upstreamAuthority.certManager, or a KMS"
	},
	if S.upstreamAuthority != _|_ if S.upstreamAuthority.certManager != _|_ if S.upstreamAuthority.certManager.ca != _|_ if S.upstreamAuthority.certManager.ca.create != _|_ if S.upstreamAuthority.certManager.ca.create == true {
		"values.spire.spire-server.upstreamAuthority.certManager.ca.create would have cert-manager make a ten-year root CA for this install alone: name an issuer you run in upstreamAuthority.certManager"
	},
	for c in [{k: "awsKMS", f: "accessKeyID"}, {k: "awsKMS", f: "secretAccessKey"}, {k: "azureKeyVault", f: "appSecret"}]
	if S.keyManager != _|_ if S.keyManager[c.k] != _|_ if S.keyManager[c.k][c.f] != _|_ if S.keyManager[c.k][c.f] != "" {
		"values.spire.spire-server.keyManager.\(c.k).\(c.f) would put a cloud credential in the Application: use the KMS's workload identity or the chart's existingSecret"
	},
	if S.keyManager != _|_ if S.keyManager.gcpKMS != _|_ if S.keyManager.gcpKMS.serviceAccountKey != _|_ if S.keyManager.gcpKMS.serviceAccountKey.json != _|_ if len(S.keyManager.gcpKMS.serviceAccountKey.json) > 0 {
		"values.spire.spire-server.keyManager.gcpKMS.serviceAccountKey.json would put a cloud credential in the Application: use the KMS's workload identity or the chart's existingSecret"
	},
	if S.kubeConfigs != _|_ {
		"values.spire.spire-server.kubeConfigs would put another cluster's credentials in the Application: give each cluster its own SPIRE and join them with federation components"
	},
	if S.externalControllerManagers != _|_ if S.externalControllerManagers.enabled != _|_ if S.externalControllerManagers.enabled == true {
		"values.spire.spire-server.externalControllerManagers needs a kubeconfig for each other cluster on this one: give each cluster its own SPIRE and join them with federation components"
	},
	for k, _ in VO if k != "spiffe-oidc-discovery-provider" {
		"values.spire-oidc may set spiffe-oidc-discovery-provider alone: the spire-oidc release runs the OIDC discovery provider and nothing else, and \(k) belongs in values.spire"
	},
	if V.extraManifests != _|_ for m in V.extraManifests if m.kind != _|_ if m.kind == "Secret" {
		"values.spire.extraManifests holds a Secret, which would be recorded in the ResourceTracker as written: make it yourself"
	},
]

// Addon templates take no errs, so a refusal is a conflict whose path is the message.
_problems: [
	if !(parameter.trustDomain =~ "^[a-z0-9]([-a-z0-9_]*[a-z0-9])?(\\.[a-z0-9]([-a-z0-9_]*[a-z0-9])?)*$") || len(parameter.trustDomain) > 200 {
		"trustDomain \(parameter.trustDomain) is not a trust domain: a DNS name in lower case, such as prod.example.com, with no scheme, port or path"
	},
	if parameter.trustDomain == "example.org" || parameter.trustDomain == "example.com" {
		"trustDomain \(parameter.trustDomain) is the chart's placeholder: choose your own, such as prod.example.com"
	},
	if context.addon.previousParameters != _|_ if context.addon.previousParameters.trustDomain != _|_ if context.addon.previousParameters.trustDomain != parameter.trustDomain {
		"trustDomain can't change from \(context.addon.previousParameters.trustDomain) to \(parameter.trustDomain): every SPIFFE ID and every federation is issued under it. Disable the addon and enable it again to start a new trust domain"
	},
	// A version below 0.31 or off major 0 is the shared install's to refuse.
	if parameter.chartInstall if _major == "0" if _minor != "" if strconv.Atoi(_minor) > 31 if _crdsFor[_minor] == _|_ {
		"version \(parameter.version) is not a 0.31 release of the spire chart: this addon pairs the spire-crds chart with 0.31 alone. A later minor comes with a later addon"
	},
	if parameter.replicas > 1 if _datastore == "sqlite" {
		"replicas \(parameter.replicas) needs a datastore the servers share: sqlite is a file on one server's volume. Choose datastore cloudnativePG or postgres"
	},
	if _multi if parameter.installWith != "vela" {
		"clusters names \(len(_clusters)) clusters, each with its own trust domain, which only installWith vela can set per cluster: install with vela, or enable the addon once per cluster"
	},
	if _multi if parameter.migration.attach != _|_ {
		"migration.attach runs one deploy for every cluster, and clusters names \(len(_clusters)), each with its own trust domain: attach migrations with one cluster at a time"
	},
	if (#Seconds & {in: parameter.ttl.x509}).out*2 > (#Seconds & {in: parameter.ttl.ca}).out {
		"ttl.x509 \(parameter.ttl.x509) is more than half ttl.ca \(parameter.ttl.ca): SPIRE refuses an SVID that outlives the CA's renewal"
	},
	for p in _valueProblems {p},
]
if len(_problems) > 0 {
	_refuse: "\(_problems[0])": true & false
}

let Td = _trustDomain[_clusters[0]]
let Org = [if parameter.caSubject.organization != _|_ {parameter.caSubject.organization}, parameter.trustDomain][0]

// Where the server keeps what keepDataOnDisable keeps: Helm leaves an object with this annotation at uninstall, and
// Argo CD with this sync option.
let Keep = {
	"helm.sh/resource-policy":         "keep"
	"argocd.argoproj.io/sync-options": "Delete=false"
}
let Pg = [
	if _datastore == "cloudnativePG" {
		host: "spire-db-rw.\(_serverNamespace).svc", port: 5432, database: "spire", user: "spire"
		passwordSecret: {name: "spire-db-app", key: "password"}
		sslMode: "verify-full"
		rootCASecret: {name: "spire-db-ca", key: "ca.crt"}
	},
	if _datastore == "postgres" {parameter.postgres},
	{},
][0]
let Tolerations = [if parameter.agentTolerations != _|_ {parameter.agentTolerations}, []][0]

_spire: {
	global: {
		spire: {
			trustDomain: *Td | _
			clusterName: *_clusters[0] | _
			caSubject: {
				country:      *parameter.caSubject.country | _
				organization: *Org | _
				commonName:   *Td | _
			}
			recommendations: enabled: true
			namespaces: {
				create: true
				if parameter.keepDataOnDisable {server: annotations: Keep}
			}
			if parameter.persistence.storageClass != _|_ {persistence: storageClass: *parameter.persistence.storageClass | _}
			if _registry != "" {image: registry: *_registry | _}
		}
		if parameter.imagePullSecrets != _|_ {imagePullSecrets: *[for n in parameter.imagePullSecrets {name: n}] | _}
	}
	"spire-server": {
		replicaCount:       *parameter.replicas | _
		caTTL:              *parameter.ttl.ca | _
		defaultX509SvidTTL: *parameter.ttl.x509 | _
		defaultJwtSvidTTL:  *parameter.ttl.jwt | _
		persistence: size: *parameter.persistence.size | _
		// Each would need another cluster's kubeconfig on this one.
		externalControllerManagers: enabled: false
		keyManager: {
			disk: enabled:   *(parameter.keyManager == "disk") | _
			memory: enabled: *(parameter.keyManager == "memory") | _
		}
		if _certManager {
			upstreamAuthority: certManager: {
				enabled:    true
				issuerName: *parameter.certManager.issuer | _
				issuerKind: *parameter.certManager.kind | _
				rbac: create: true
				ca: create:   false
			}
		}
		federation: {
			enabled: *parameter.federation.enabled | _
			bundleEndpoint: port: *parameter.federation.port | _
		}
		if _datastore != "sqlite" {
			dataStore: sql: {
				databaseType: "postgres"
				host:         *Pg.host | _
				port:         *Pg.port | _
				databaseName: *Pg.database | _
				username:     *Pg.user | _
				// The password stays in its Secret: the server reads it into its environment.
				externalSecret: {enabled: true, name: Pg.passwordSecret.name, key: Pg.passwordSecret.key}
				options: *[{sslmode: Pg.sslMode}] | _
				if Pg.rootCASecret != _|_ {rootCAPath: "/run/spire/db-ca/\(Pg.rootCASecret.key)"}
			}
			if Pg.rootCASecret != _|_ {
				extraVolumes: *[{name: "db-ca", secret: {secretName: Pg.rootCASecret.name, items: [{key: Pg.rootCASecret.key, path: Pg.rootCASecret.key}]}}] | _
				extraVolumeMounts: *[{name: "db-ca", mountPath: "/run/spire/db-ca", readOnly: true}] | _
			}
		}
		controllerManager: {
			identities: clusterSPIFFEIDs: {
				if parameter.defaultIdentity == "labelled" {
					default: podSelector: matchLabels: "spire.oam.dev/workload-api": "true"
				}
				if parameter.defaultIdentity == "none" {
					default: enabled: false
				}
				"test-keys": enabled: false
				// The provider runs in the spire-oidc release, in a namespace the oidc type's own selector leaves
				// out, so this one is raw: the same rule, selecting the release's pods in spire-oidc.
				"oidc-discovery-provider": {
					enabled: *parameter.oidcDiscovery | _
					type:    "raw"
					podSelector: matchLabels: {release: "spire-oidc", "release-namespace": _namespace, component: "oidc-discovery-provider"}
					namespaceSelector: matchExpressions: [{key: "kubernetes.io/metadata.name", operator: "In", values: [_oidcNamespace]}]
				}
			}
			validatingWebhookConfiguration: failurePolicy: "Fail"
		}
		telemetry: prometheus: podMonitor: enabled: *parameter.monitoring | _
		if parameter.resources != _|_ {resources: *parameter.resources | _}
		if parameter.nodeSelector != _|_ {nodeSelector: *parameter.nodeSelector | _}
		if parameter.tolerations != _|_ {tolerations: *parameter.tolerations | _}
		if parameter.affinity != _|_ {affinity: *parameter.affinity | _}
		if parameter.priorityClassName != _|_ {priorityClassName: *parameter.priorityClassName | _}
	}
	"spire-agent": {
		workloadAttestors: k8s: verification: type: *parameter.kubeletVerification | _
		telemetry: prometheus: podMonitor: enabled: *parameter.monitoring | _
		if parameter.agentTolerations != _|_ {tolerations: *Tolerations | _}
	}
	"spiffe-csi-driver": {
		if parameter.agentTolerations != _|_ {tolerations: *Tolerations | _}
	}
	// In the spire-oidc release instead.
	"spiffe-oidc-discovery-provider": enabled: false
	// Off, as the plan for this addon has them: a nested upstream server, Tornjak's UI, SPIKE, the identity exchange
	// and spiffefs are each a product of their own.
	upstream: enabled:                  false
	"tornjak-frontend": enabled:        false
	"spike-keeper": enabled:            false
	"spike-nexus": enabled:             false
	"spike-pilot": enabled:             false
	"spire-identity-exchange": enabled: false
	spiffefs: enabled:                  false
	// The PostgreSQL cluster, released with the chart so it comes up beside the server that waits for it.
	if _datastore == "cloudnativePG" {
		extraManifests: [{
			apiVersion: "postgresql.cnpg.io/v1"
			kind:       "Cluster"
			metadata: {
				name:      "spire-db"
				namespace: _serverNamespace
				if parameter.keepDataOnDisable {annotations: Keep}
			}
			spec: {
				instances: parameter.cloudnativePG.instances
				storage: {
					size: parameter.cloudnativePG.size
					if parameter.cloudnativePG.storageClass != _|_ {storageClass: parameter.cloudnativePG.storageClass}
				}
				bootstrap: initdb: {database: "spire", owner: "spire"}
			}
		}]
	}
}

// The spire-oidc release: the chart again with the OIDC discovery provider alone, under the name spire would give it,
// in spire-oidc, which it makes.
_oidc: {
	global: {
		spire: {
			trustDomain: *_spire.global.spire.trustDomain | _
			clusterName: *_spire.global.spire.clusterName | _
			recommendations: enabled: true
			namespaces: {
				create: false
				server: {name: _oidcNamespace, create: true}
				system: create: false
			}
			if _registry != "" {image: registry: *_registry | _}
		}
		if parameter.imagePullSecrets != _|_ {imagePullSecrets: *_spire.global.imagePullSecrets | _}
	}
	"spire-server": enabled:      false
	"spire-agent": enabled:       false
	"spiffe-csi-driver": enabled: false
	"spiffe-oidc-discovery-provider": {
		enabled:          true
		fullnameOverride: "spire-spiffe-oidc-discovery-provider"
	}
}

_install: {
	crdNames: ["clusterfederatedtrustdomains.spire.spiffe.io", "clusterspiffeids.spire.spiffe.io", "clusterstaticentries.spire.spiffe.io"]
	name:      "spire"
	namespace: _namespace
	chart: {
		source:  "spire"
		repoURL: "https://spiffe.github.io/helm-charts-hardened"
		version: parameter.version
		// 0.31 is the first chart whose values this addon maps.
		minVersion: "0.31.0"
		majors: [0]
	}
	charts: [{
		name: "spire-crds"
		version: [if _crdsFor[_minor] != _|_ {_crdsFor[_minor]}, "0.6.1"][0]
		crds: true
		values: {}
	}, {
		name: "spire"
		after: ["spire-crds"]
		values: _spire
	}, if parameter.oidcDiscovery {
		name:   "spire-oidc"
		source: "spire"
		after: ["spire"]
		values: _oidc
	}]
	topologies: [_topology]
	// The guard first; then the charts and the in-use guard, in one step per cluster.
	if !_migrate.run {
		deploySteps: [for s in _migrate.guardSteps {s},
			if !_multi {name: "deploy", type: "deploy", properties: policies: [_topology, "spire-install"]},
			for c in _clusters if _multi {name: "deploy-\(c)", type: "deploy", properties: policies: ["\(_topology)-\(c)", "spire-install", "spire-values-\(c)"]},
		]
	}

	// The verify Job then waits for the server, every agent and the trust bundle.
	ready: after: [for s in _migrate.verifySteps {s}]
}

_migrate: {
	topology: _topology
	// No earlier version of this addon exists, so no upgrade migrates anything.
	from: major: 0
	access: []
	// existing-install lists StatefulSets and DaemonSets in every namespace, for a SPIRE server or agent under any
	// name, and reads SPIRE's CSI driver by name.
	guard: {
		access: [
			{apiGroups: ["apps"], resources: ["statefulsets", "daemonsets"], verbs: ["list"]},
			{apiGroups: ["storage.k8s.io"], resources: ["csidrivers"], resourceNames: ["csi.spiffe.io"], verbs: ["get"]},
		]
		context: {releaseNamespace: _namespace, release: "spire"}
	}
	// agents-ready reads the server's StatefulSet, the agents' DaemonSet and the bundle ConfigMap, by name.
	verify: {
		access: [
			{apiGroups: ["apps"], resources: ["statefulsets"], resourceNames: ["spire-server"], verbs: ["get"]},
			{apiGroups: ["apps"], resources: ["daemonsets"], resourceNames: ["spire-agent"], verbs: ["get"]},
			{apiGroups: [""], resources: ["configmaps"], resourceNames: ["spire-bundle"], verbs: ["get"]},
		]
		context: {serverNamespace: _serverNamespace, systemNamespace: _systemNamespace}
	}
	deploy: [for c in _install.components {c.name}, for c in _inUse {c.name}]
}

// _inUse refuses the disable while identities this install serves are written by hand or by other Applications: an
// admission policy over deleting its marker ConfigMap, one per kind, with every object of that kind as a parameter, so
// it fails once per object found and passes when there are none. KubeVela deletes the marker first, and nothing it
// depends on until the marker is gone.
_guardName: "spire-in-use"
_guarded: [
	{kind: "ClusterSPIFFEID", plural: "clusterspiffeids"},
	{kind: "ClusterFederatedTrustDomain", plural: "clusterfederatedtrustdomains"},
	{kind: "ClusterStaticEntry", plural: "clusterstaticentries"},
]
// Why goes inside a CEL string in single quotes, so it holds none itself.
let Why = "the spire addon still serves it: the workloads it names lose their identity when SPIRE goes. Delete it first, then disable again"
_policies: [for g in _guarded {
	let Name = "\(_guardName)-\(g.plural)"
	objects: [{
		apiVersion: "admissionregistration.k8s.io/v1"
		kind:       "ValidatingAdmissionPolicy"
		metadata: name: Name
		spec: {
			failurePolicy: "Fail"
			paramKind: {apiVersion: "spire.spiffe.io/v1alpha1", kind: g.kind}
			matchConstraints: resourceRules: [{
				apiGroups: [""]
				apiVersions: ["v1"]
				resources: ["configmaps"]
				operations: ["DELETE"]
				resourceNames: [_guardName]
			}]
			// The chart's own are named after the class and go with it.
			validations: [{
				expression:        "!(has(params.spec.className) && params.spec.className == '\(_className)') || params.metadata.name.startsWith('\(_className)-')"
				messageExpression: "'\(g.kind) ' + params.metadata.name + ' exists: \(Why)'"
			}]
		}
	}, {
		apiVersion: "admissionregistration.k8s.io/v1"
		kind:       "ValidatingAdmissionPolicyBinding"
		metadata: name: Name
		spec: {
			policyName: Name
			validationActions: ["Deny"]
			paramRef: {selector: {}, parameterNotFoundAction: "Allow"}
			matchResources: namespaceSelector: matchLabels: "kubernetes.io/metadata.name": _serverNamespace
		}
	}]
}]
_inUse: [if parameter.chartInstall {
	name: "\(_guardName)-guard"
	type: "k8s-objects"
	dependsOn: [for c in _install.components {c.name}]
	properties: objects: [for p in _policies for o in p.objects {o}]
}, if parameter.chartInstall {
	name: _guardName
	type: "k8s-objects"
	dependsOn: ["\(_guardName)-guard", for c in _install.components {c.name}]
	properties: objects: [{
		apiVersion: "v1"
		kind:       "ConfigMap"
		metadata: {name: _guardName, namespace: _serverNamespace}
		data: reason: "Deleting this ConfigMap is refused while ClusterSPIFFEIDs, ClusterFederatedTrustDomains or ClusterStaticEntries of class \(_className) exist that the chart didn't make: the spire addon's disable deletes it before SPIRE"
	}]
}]

output: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	spec: {
		components: [
			for c in _install.components {c},
			for c in _inUse {c},
			for c in _migrate.components {c},
		]
		policies: [
			for p in _install.policies {p},
			for p in _migrate.policies {p},
			{
				type: "topology"
				name: _topology
				properties: clusters: _clusters
			},
			for c in _clusters if _multi {
				type: "topology"
				name: "\(_topology)-\(c)"
				properties: clusters: [c]
			},
			for c in _clusters if _multi if parameter.chartInstall {
				type: "override"
				name: "spire-values-\(c)"
				properties: components: [{
					name: "spire"
					properties: values: global: spire: {
						trustDomain: _trustDomain[c]
						clusterName: c
						caSubject: commonName: _trustDomain[c]
					}
				}, if parameter.oidcDiscovery {
					name: "spire-oidc"
					properties: values: global: spire: {
						trustDomain: _trustDomain[c]
						clusterName: c
					}
				}]
			},
			if parameter.chartInstall {
				type: "override"
				name: "spire-install"
				properties: selector: [for c in _install.components {c.name}, for c in _inUse {c.name}]
			},
			if parameter.chartInstall && parameter.installWith == "vela" && parameter.keepDataOnDisable {
				// The vela installer's clean-up deletes what the chart applied itself, so what Helm and Argo CD keep
				// by annotation, this keeps by rule.
				type: "garbage-collect"
				name: "spire-keep-data"
				properties: {
					order: "dependency"
					rules: [{
						selector: {componentNames: ["spire"], resourceTypes: ["Namespace"], resourceNames: [_serverNamespace]}
						strategy: "never"
					}, if _datastore == "cloudnativePG" {
						selector: {componentNames: ["spire"], resourceTypes: ["Cluster"], resourceNames: ["spire-db"]}
						strategy: "never"
					}]
				}
			},
			if parameter.chartInstall && parameter.installWith == "vela" {
				// What an earlier disable kept is owned by no Application, and KubeVela applies over such an object only
				// when told to.
				type: "take-over"
				name: "spire-take-over-kept"
				properties: rules: [{selector: {componentNames: ["spire"], resourceTypes: ["Namespace", "Cluster"]}}]
			},
		]
	}
}
