package main

import (
	"list"
	"strings"
)

// Every chart installs in ate-system: kagent's controller reaches the API server, router and IdP there by name.
_namespace: "ate-system"

// Pinned by digest: kubectl, helm, curl, jq and yq.
_toolsImage: "alpine/k8s:1.35.10@sha256:6b9b607247ab8f0d0bd2d6173a0b842b4d173c652475c9a715eec0c7ef27eac5"

// Lists are optional parameters, so their defaults live here: a list's default doesn't reach the parameter schema,
// and VelaUX requires any field the schema lists as required.
_clients: [if parameter.clients != _|_ {parameter.clients}, [{namespace: "kagent", serviceAccount: "kagent-controller", owner: true, ingress: true}]][0]
_credentialAccess: [if parameter.credentialAccess != _|_ {parameter.credentialAccess}, [{atespace: "kagent", namespaces: ["kagent"]}]][0]
_preview: [if parameter.preview != _|_ {parameter.preview}, ["PerTemplateSnapshotLocation", "GoldenEgressPolicy"]][0]

_spiffe: {
	for i, c in _clients {"\(i)": "spiffe://\(parameter.trustDomain)/ns/\(c.namespace)/sa/\(c.serviceAccount)"}
}
_owners: [
	for i, c in _clients if c.owner {_spiffe["\(i)"]},
	if parameter.cliAccess {"system:serviceaccount:\(_namespace):ate-client"},
]
_ingress: [for i, c in _clients if c.ingress {_spiffe["\(i)"]}]
_databaseClients: [for c in _clients if c.databaseUsers != _|_ if len(c.databaseUsers) > 0 {"\(c.namespace)/\(c.serviceAccount)=\(strings.Join(c.databaseUsers, ","))"}]

// The bundled RustFS, by the name the substrate chart gives it.
_rustfs: "http://rustfs.\(_namespace).svc:9000"

// The user's values for each chart, read for what is refused below.
_userValues: [if parameter.values != _|_ {parameter.values}, {}][0]
_userSubstrate: [if _userValues.substrate != _|_ {_userValues.substrate}, {}][0]

_problems: [
	for k in ["accessKey", "secretKey"] if _userSubstrate.rustfs != _|_ if _userSubstrate.rustfs[k] != _|_ {
		"values.substrate.rustfs.\(k) would sit in the addon's Application and Helm release: the bundled RustFS is for trying Agent Substrate with the chart's development keys; for your own keys, use objectStore s3 with a credentialsSecret"
	},
	if _userSubstrate.atelet != _|_ if _userSubstrate.atelet.enabled != _|_ if (_userSubstrate.atelet.enabled & true) != _|_ {
		"values.substrate.atelet.enabled: the addon installs atelet as a release of its own, substrate-atelet, which must upgrade ahead of the API server; the substrate chart's own atelet is deprecated"
	},
	for c in _clients if !c.owner && !c.ingress && len(*c.databaseUsers | []) == 0 {
		"clients: \(c.namespace)/\(c.serviceAccount) is given nothing: set owner, ingress or databaseUsers, or leave it out"
	},
	if parameter.database.provider == "cloudnative-pg" for k in ["ownerSecret", "readWriteSecret", "clientCertificates"] if parameter.database[k] != _|_ {
		"database.\(k) is for an external database: with provider cloudnative-pg, the addon makes the database and its Secrets; set provider external to bring your own"
	},
	for i, c in _clients for j, d in _clients if j > i if c.namespace == d.namespace && c.serviceAccount == d.serviceAccount {
		"clients: \(c.namespace)/\(c.serviceAccount) is listed twice"
	},
]

_podcertValues: {
	if len(_databaseClients) > 0 {postgresClients: *_databaseClients | _}
}

// Shared by the atelet and substrate charts, as their values name them alike.
_common: {
	preview: *_preview | _
	if parameter.otlpEndpoint != _|_ {otel: endpoint: *parameter.otlpEndpoint | _}
}

_ateletValues: {
	_common
	objectStore: {
		if parameter.objectStore == "bundled" {
			backend:           *"s3" | _
			endpoint:          *_rustfs | _
			region:            *"us-east-1" | _
			pathStyle:         *true | _
			credentialsSecret: *"rustfs-credentials" | _
		}
		if parameter.objectStore == "s3" {
			backend: *"s3" | _
			region:  *parameter.s3.region | _
			if parameter.s3.endpoint != _|_ {endpoint: *parameter.s3.endpoint | _}
			pathStyle: *parameter.s3.pathStyle | _
			if parameter.s3.credentialsSecret != _|_ {credentialsSecret: *parameter.s3.credentialsSecret | _}
		}
		if parameter.objectStore == "gcs" {
			backend: *"gcs" | _
		}
	}
	if parameter.objectStore == "gcs" {
		objectStorePlugin: transferServiceAccount: *parameter.gcs.transferServiceAccount | _
	}
	if parameter.imageCredentialProvider != _|_ {
		atelet: {
			imageCredentialProviderConfig: *parameter.imageCredentialProvider.configPath | _
			imageCredentialProviderBinDir: *parameter.imageCredentialProvider.binDir | _
		}
	}
}

_substrateValues: {
	_common

	// The addon installs atelet as a release of its own, which upgrades ahead of the API server.
	atelet: enabled: *false | _
	postgres: {
		readWriteConnectionStringSecretRef: {name: *_database.readWrite.secret | _, key: *_database.readWrite.key | _}
		ownerConnectionStringSecretRef: {name: *_database.owner.secret | _, key: *_database.owner.key | _}
		readWriteRole: *parameter.database.readWriteRole | _
		ownerRole:     *parameter.database.ownerRole | _
		schema:        *parameter.database.schema | _
		if parameter.database.clientCertificates != _|_ if parameter.database.clientCertificates {clientCertificates: enabled: *true | _}
	}
	if parameter.objectStore == "bundled" {
		rustfs: storageSize: *parameter.bundledStorage | _
	}
	if parameter.objectStore != "bundled" {
		rustfs: enabled: *false | _
		ateApi: snapshotLocation: *[if parameter.objectStore == "s3" {"s3://\(parameter.s3.bucket)/"}, "gs://\(parameter.gcs.bucket)/"][0] | _
	}
	if parameter.objectStore == "gcs" {
		objectStorePlugin: transferServiceAccount: *parameter.gcs.transferServiceAccount | _
	}
	ateApi: {
		logLevel: *parameter.logLevel | _
		authorization: bootstrapOwners: *_owners | _
	}
	atenetRouter: ingressAllowedSPIFFEIDs: *_ingress | _
	credentialProvider: namespacePolicies: *[for a in _credentialAccess {atespace: a.atespace, allowedNamespaces: a.namespaces}] | _
}

// The image settings every chart takes alike.
_images: {
	if parameter.imageRegistry != _|_ {global: imageRegistry: *strings.TrimSuffix(parameter.imageRegistry, "/") | _}
	if parameter.imagePullSecrets != _|_ {global: imagePullSecrets: *[for n in parameter.imagePullSecrets {name: n}] | _}
}

_databaseNames: [for c in *_database.components | [] {c.name}]

_install: {
	name:      "agent-substrate"
	namespace: _namespace
	chart: {
		source:     "substrate"
		repoURL:    "oci://ghcr.io/kagent-dev/substrate/helm"
		version:    parameter.version
		minVersion: "1.0.0"
		majors: [1]
	}
	keepCRDs: parameter.keepCRDs
	// The CRDs the charts install, for the owners check to read by name.
	crdNames: ["csidriverconfigs.ate.dev", "sandboxconfigs.ate.dev", "workerpools.ate.dev"]
	// Every chart waits for the CA pools, keys and database Secrets the bootstrap Job makes or checks.
	chartsAfter: [_bootstrap.job.name]
	charts: [{
		name: "substrate-crds"
		crds: true
	}, {
		// The pod-certificate signer, which needs its CA pools before it starts.
		name: "substrate-podcert"
		after: ["substrate-crds"]
		health: [{resource: {kind: "Deployment", name: "podcertificate-controller"}, condition: type: "Available"}]
		values: {_images, _podcertValues}
	}, {
		// atelet upgrades ahead of the API server, as Agent Substrate's version skew policy asks.
		name: "substrate-atelet"
		after: ["substrate-podcert"]
		values: {_images, _ateletValues}
	}, {
		name: "substrate"
		after: ["substrate-atelet"]
		health: [{resource: {kind: "Deployment", name: "ate-api-server"}, condition: type: "Available"}]
		values: {_images, _substrateValues}
	}]

	// The preflight runs ahead of the deploy, which applies the addon's own components alone: KubeVela adds the
	// crate's, and their steps.
	deploySteps: [
		if parameter.chartInstall {
			name: "preflight"
			type: "agent-substrate-preflight"
			properties: {
				clusters: [if parameter.clusters != _|_ {parameter.clusters}, ["local"]][0]
				image: _toolsImage
			}
		},
		// The database comes up ahead of the charts, in ate-system, which it needs made first.
		if _database.components != _|_ {
			name: "namespace"
			type: "deploy"
			properties: policies: ["agent-substrate-namespace", "deploy-agent-substrate"]
		},
		if _database.components != _|_ {
			name: "database"
			type: "deploy"
			properties: policies: ["agent-substrate-database", "deploy-agent-substrate-database"]
		},
		{name: "deploy", type: "deploy", properties: policies: ["agent-substrate-components", "deploy-agent-substrate"]},
	]

	if len(_problems) > 0 {
		_refuseSubstrate: "\(_problems[0])": true & false
	}
}

output: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	spec: {
		components: [
			for c in _install.components {c},
			if parameter.chartInstall {_bootstrap.namespace},
			if parameter.chartInstall {_bootstrap.access},
			if parameter.chartInstall {_bootstrap.job},
			for c in *_database.components | [] {c},
		]
		policies: [
			for p in _install.policies {p},
			if parameter.chartInstall for p in _bootstrap.policies {p},
			{
				// The hub alone unless clusters are named: each cluster runs its own Agent Substrate and database.
				type: "topology"
				name: "deploy-agent-substrate"
				properties: clusters: [if parameter.clusters != _|_ {parameter.clusters}, ["local"]][0]
			},
			if parameter.chartInstall {
				type: "override"
				name: "agent-substrate-components"
				properties: selector: [for c in output.spec.components if !list.Contains(_databaseNames, c.name) {c.name}]
			},
			if _database.components != _|_ {
				type: "override"
				name: "agent-substrate-namespace"
				properties: selector: [_bootstrap.namespace.name]
			},
			for p in *_database.policies | [] {p},
		]
	}
}
