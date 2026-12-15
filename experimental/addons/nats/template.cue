package main

import (
	"strconv"
	"strings"
)

// NACK's CRDs gained the NATS 2.14 fields the definitions write in 0.34.0.
_nackMin: [0, 34, 0]
_nackParts: [for x in strings.Split(parameter.nackVersion, ".") {strconv.Atoi(x)}]

_problems: [
	if parameter.replicas > 1 if mod(parameter.replicas, 2) == 0 {
		"replicas \(parameter.replicas): JetStream needs a majority of its servers up, so an even number loses its quorum as soon as an odd one would: run 1, 3 or 5"
	},
	if _nackParts[0] == _nackMin[0] if _nackParts[1] < _nackMin[1] {
		"nackVersion \(parameter.nackVersion) is older than 0.34.0, the oldest whose CRDs carry the fields the definitions write"
	},
	if !parameter.server if parameter.natsURL == _|_ {
		"server false runs NACK alone, which needs natsURL: the NATS it manages streams on"
	},
	if parameter.server if parameter.natsURL != _|_ {
		"natsURL is for server false: with the addon's own server, NACK connects to it"
	},
	if parameter.storage.type == "memory" if parameter.storage.storageClassName != _|_ {
		"storageClassName is for file storage: memory storage takes no volume"
	},
]
if len(_problems) > 0 {
	_refuse: "\(_problems[0])": true & false
}

_registry: [if parameter.imageRegistry != _|_ {strings.TrimSuffix(parameter.imageRegistry, "/")}, ""][0]
_scheme: [if parameter.tls != _|_ {"tls"}, "nats"][0]
_url: [if parameter.natsURL != _|_ {parameter.natsURL}, "\(_scheme)://nats.\(parameter.namespace).svc:4222"][0]

// Where the servers' pods go, merged into the chart's pod template.
_placement: {
	if parameter.nodeSelector != _|_ {nodeSelector: parameter.nodeSelector}
	if parameter.tolerations != _|_ {tolerations: parameter.tolerations}
	if parameter.affinity != _|_ {affinity: parameter.affinity}
	if parameter.priorityClassName != _|_ {priorityClassName: parameter.priorityClassName}
}

_install: {
	// The CRDs the CRDs Job applies, for the owners check to read by name.
	crdNames: [
		"accounts.jetstream.nats.io",
		"consumers.jetstream.nats.io",
		"keyvalues.jetstream.nats.io",
		"objectstores.jetstream.nats.io",
		"streams.jetstream.nats.io",
		"streamtemplates.jetstream.nats.io",
	]

	name:      "nats"
	namespace: parameter.namespace
	chart: {
		// The chart the upgrade rules and a version range read: NACK's, when it runs alone.
		source:  [if parameter.server {"nats"}, "nack"][0]
		repoURL: "https://nats-io.github.io/k8s/helm/charts/"
		version: parameter.version
		// The chart has carried the server's version since 2.12.1, the first server to take newer streams offline
		// after a downgrade rather than run them.
		minVersion: "2.12.1"
		majors: [2]
	}
	// The CRDs sit in NACK's crds/, which no installer upgrades: the Job applies those of the NACK release on every
	// installer, and both charts install after it.
	crdJob: urls: ["\(strings.TrimSuffix(parameter.crdsURL, "/"))/nack-\(parameter.nackVersion)/helm/charts/nack/crds/crds.yml"]
	charts: [if parameter.server {
		name: "nats"
		// Each parameter becomes a default, so the same key in parameter.values wins.
		values: {
			config: {
				cluster: {
					enabled: *(parameter.replicas > 1) | _
					if parameter.replicas > 1 {replicas: *parameter.replicas | _}
				}
				jetstream: {
					enabled: *true | _
					if parameter.storage.type == "file" {
						fileStore: {
							enabled: *true | _
							pvc: {
								size: *[if parameter.storage.size != _|_ {parameter.storage.size}, "10Gi"][0] | _
								if parameter.storage.storageClassName != _|_ {storageClassName: *parameter.storage.storageClassName | _}
							}
						}
						memoryStore: enabled: *false | _
					}
					if parameter.storage.type == "memory" {
						fileStore: enabled: *false | _
						memoryStore: {
							enabled: *true | _
							maxSize: *[if parameter.storage.size != _|_ {parameter.storage.size}, "1Gi"][0] | _
						}
					}
				}
				websocket: enabled: *parameter.websocket | _
				if parameter.tls != _|_ {
					nats: tls: {
						enabled:    *true | _
						secretName: *parameter.tls.secret | _
					}
				}
				// The auth Secret is mounted beside the config, and included from it so the reloader follows it.
				if parameter.auth != _|_ {
					merge: "00$include": *"../nats-auth/auth.conf" | _
				}
			}
			natsBox: enabled: *parameter.natsBox | _
			promExporter: {
				enabled: *parameter.monitoring | _
				podMonitor: enabled: *parameter.monitoring | _
			}
			if parameter.auth != _|_ || len(_placement) > 0 {
				podTemplate: {
					if len(_placement) > 0 {merge: spec: *_placement | _}
					if parameter.auth != _|_ {
						patch: *[{op: "add", path: "/spec/volumes/-", value: {name: "nats-auth", secret: secretName: parameter.auth.secret}}] | _
					}
				}
			}
			if parameter.auth != _|_ || parameter.resources != _|_ {
				container: {
					if parameter.resources != _|_ {resources: *parameter.resources | _}
					if parameter.auth != _|_ {
						patch: *[{op: "add", path: "/volumeMounts/-", value: {name: "nats-auth", mountPath: "/etc/nats-auth", readOnly: true}}] | _
					}
				}
			}
			if parameter.imageRegistry != _|_ || parameter.imagePullSecrets != _|_ {
				global: image: {
					if parameter.imageRegistry != _|_ {registry: *_registry | _}
					if parameter.imagePullSecrets != _|_ {pullSecretNames: *parameter.imagePullSecrets | _}
				}
			}
		}
	}, {
		name:    "nack"
		version: parameter.nackVersion
		if parameter.server {after: ["nats"]}
		health: [{resource: {kind: "Deployment", name: "nack"}, condition: type: "Available"}]
		values: {
			jetstream: {
				// Key-value and object stores, and accounts, are served in control-loop mode alone.
				controlLoop: true
				nats: url: *_url | _
				if parameter.tls != _|_ {
					tls: {
						enabled:    *true | _
						secretName: *parameter.tls.secret | _
					}
				}
				if parameter.imageRegistry != _|_ {image: registry: *_registry | _}
			}
			// Deployment nack, as NATS's own Helm instructions name it.
			useLegacyNames: *true | _
			// Accounts, and the Secrets they name, sit in the Applications' namespaces.
			namespaced: *false | _
			if parameter.controllerResources != _|_ {resources: *parameter.controllerResources | _}
			for k, v in _placement {(k): *v | _}
			if parameter.imagePullSecrets != _|_ {imagePullSecrets: *[for n in parameter.imagePullSecrets {name: n}] | _}
		}
	}]
}

output: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	spec: {
		components: [for c in _install.components {c}]
		policies: [for p in _install.policies {p}, {
			type: "topology"
			name: "deploy-nats"
			properties: {
				if parameter.clusters != _|_ {clusters: parameter.clusters}
				if parameter.clusters == _|_ {clusterLabelSelector: {}}
			}
		}]
	}
}
