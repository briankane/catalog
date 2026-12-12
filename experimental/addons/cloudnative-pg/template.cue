package main

import "strings"

// The Postgres images of CloudNativePG's official trixie catalogs (cloudnative-pg/artifacts, image-catalogs, dated
// 20261207), pinned by digest. A new addon release refreshes them.
_postgres: {
	standard: {
		"15": "15.20-202612070809-standard-trixie@sha256:4f2948e980c0dd8d52ee6668ccdb5468a082d08f0aaaac7573ef504632d4575d"
		"16": "16.16-202612070809-standard-trixie@sha256:2826260e4d4183ea9040b75a81d8771fe0609c4d24011a3c2702c9727aa50446"
		"17": "17.12-202612070809-standard-trixie@sha256:034bc0737e924b25221dacf499905f5775f4a5bcfc97e39558180bfad345b758"
		"18": "18.7-202612070809-standard-trixie@sha256:1c9eaa2c2ac01df8deb789cd992f50d5814fa5b47e97e9ee83849638bd62c93f"
		"19": "19.0-202612070809-standard-trixie@sha256:1bc76135bc5d85412cac6b921aa18999a65fc95ffb5e7232b4c60046c94f52ff"
	}
	minimal: {
		"15": "15.20-202612070809-minimal-trixie@sha256:06f76b558aab22d8500b09e5e3c04f0b748c8a84570ac4f3ffde3d2810bf6e1f"
		"16": "16.16-202612070809-minimal-trixie@sha256:7476a580f4d3ba287256d572cef52061d1579d9c2c77f77865f96b0fae080364"
		"17": "17.12-202612070809-minimal-trixie@sha256:46ba69bb6b160e48bb5faaffa172d3025200e65737cf5c9196750206eaa4be1b"
		"18": "18.7-202612070809-minimal-trixie@sha256:549fb90bb0f5ec531b2e26fb3181f94f616e57d3e9661437522f0532860672c9"
		"19": "19.0-202612070809-minimal-trixie@sha256:e0e62f175db53e4aa6b019b83c3999bb3db6ff04feb9325b7e311b59873c0c23"
	}
}

// The PgBouncer image CloudNativePG 1.31 runs by default, for the poolers that pick it from the catalog.
_pgbouncer: "1.26.1@sha256:9f648625e11f67f5171f1edd31648c7d02a1a4a5e1b8adf7d4a9db30dce8c22b"

_registry: [if parameter.imageRegistry != _|_ {strings.TrimSuffix(parameter.imageRegistry, "/")}, "ghcr.io"][0]

// Where the operator and the plugin take their pod settings.
_pods: {
	if parameter.resources != _|_ {resources: *parameter.resources | _}
	if parameter.nodeSelector != _|_ {nodeSelector: *parameter.nodeSelector | _}
	if parameter.tolerations != _|_ {tolerations: *parameter.tolerations | _}
	if parameter.affinity != _|_ {affinity: *parameter.affinity | _}
	if parameter.priorityClassName != _|_ {priorityClassName: *parameter.priorityClassName | _}
	if parameter.imagePullSecrets != _|_ {imagePullSecrets: *[for n in parameter.imagePullSecrets {name: n}] | _}
	replicaCount: *parameter.replicas | _
}

if parameter.highAvailability if parameter.replicas < 2 {
	_refuseHA: "highAvailability needs replicas of 2 or more: a PodDisruptionBudget over one operator blocks every node drain": true & false
}

_install: {
	// The CRDs the charts install, for the owners check to read by name.
	crdNames: [
		"backups.postgresql.cnpg.io",
		"clusterimagecatalogs.postgresql.cnpg.io",
		"clusters.postgresql.cnpg.io",
		"databaseroles.postgresql.cnpg.io",
		"databases.postgresql.cnpg.io",
		"failoverquorums.postgresql.cnpg.io",
		"imagecatalogs.postgresql.cnpg.io",
		"objectstores.barmancloud.cnpg.io",
		"poolers.postgresql.cnpg.io",
		"publications.postgresql.cnpg.io",
		"scheduledbackups.postgresql.cnpg.io",
		"subscriptions.postgresql.cnpg.io",
	]

	name:      "cloudnative-pg"
	namespace: parameter.namespace
	chart: {
		source:  "cloudnative-pg"
		repoURL: "https://cloudnative-pg.io/charts"
		version: parameter.version
		// The first chart with CloudNativePG 1.31, whose DatabaseRole generates the passwords the database component hands out.
		minVersion: "0.30.0"
	}
	// The CRDs sit in the chart's templates, so every installer upgrades them with it.
	keepCRDs: true
	charts: [{
		name: "cloudnative-pg"
		health: [{resource: {kind: "Deployment", name: "cloudnative-pg"}, condition: type: "Available"}]
		// Each parameter becomes a default, so the same key in parameter.values wins.
		values: {
			_pods
			podDisruptionBudget: enabled:  *parameter.highAvailability | _
			monitoring: podMonitorEnabled: *parameter.monitoring | _
			config: data: {
				if parameter.instanceManagerInPlaceUpdates {ENABLE_INSTANCE_MANAGER_INPLACE_UPDATES: *"true" | _}
				if parameter.imagePullSecrets != _|_ if len(parameter.imagePullSecrets) > 0 {PULL_SECRET_NAME: *parameter.imagePullSecrets[0] | _}
			}
			if parameter.imageRegistry != _|_ {image: repository: *"\(_registry)/cloudnative-pg/cloudnative-pg" | _}
		}
	}, if parameter.backups {
		// The plugin must run in the operator's namespace, which finds it there.
		name:    "plugin-barman-cloud"
		version: parameter.backupPluginVersion
		after: ["cloudnative-pg"]
		health: [{resource: {kind: "Deployment", name: "plugin-barman-cloud"}, condition: type: "Available"}]
		values: {
			_pods
			if parameter.imageRegistry != _|_ {
				image: registry:        *_registry | _
				sidecarImage: registry: *_registry | _
			}
		}
	}]
}

// Every cluster component picks its Postgres image from this catalog by major, and every pooler its PgBouncer.
_catalog: {
	name: "cloudnative-pg-images"
	type: "k8s-objects"
	if parameter.chartInstall {dependsOn: [_install.name]}
	properties: objects: [{
		apiVersion: "postgresql.cnpg.io/v1"
		kind:       "ClusterImageCatalog"
		metadata: name: "cloudnative-pg"
		spec: {
			images: [for m in [15, 16, 17, 18, 19] {
				major: m
				image: "\(_registry)/cloudnative-pg/postgresql:\(_postgres[parameter.postgresImages]["\(m)"])"
			}]
			componentImages: [{key: "pgbouncer", image: "\(_registry)/cloudnative-pg/pgbouncer:\(_pgbouncer)"}]
		}
	}]
}

output: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	spec: {
		components: [for c in _install.components {c}, _catalog]
		policies: [for p in _install.policies {p}, {
			type: "topology"
			name: "deploy-cloudnative-pg"
			properties: {
				if parameter.clusters != _|_ {clusters: parameter.clusters}
				if parameter.clusters == _|_ {clusterLabelSelector: {}}
			}
		}, {
			// Clusters keep reading the catalog after the addon goes, and a running cluster whose catalog is gone stops
			// reconciling.
			type: "garbage-collect"
			name: "cloudnative-pg-keep-images"
			properties: rules: [{selector: componentNames: [_catalog.name], strategy: "never"}]
		}, {
			// So the catalog a disabled addon left behind is taken on again.
			type: "take-over"
			name: "cloudnative-pg-adopt-images"
			properties: rules: [{selector: componentNames: [_catalog.name]}]
		}]
	}
}
