package main

import (
	"encoding/yaml"
	"strings"
)

_store: parameter.objectStorage != _|_
_receive: parameter.receive != _|_

// Two Compactors on one bucket corrupt it, and Receive uploads to it too.
if _store if len(parameter.clusters) != 1 {
	_refuseClusters: "objectStorage runs a Compactor, and there is one Compactor per bucket: give clusters a single cluster, the hub": true & false
}
if _receive if !_store {
	_refuseReceiveStore: "receive needs objectStorage: Receive uploads what it is sent to the bucket, and keeps it only a day without one": true & false
}
if _receive if parameter.receive.service != "ClusterIP" if parameter.receive.tls == _|_ {
	_refuseReceiveTLS: "receive.service \(parameter.receive.service) needs receive.tls: an open remote-write port lets anyone who reaches it write any series": true & false
}
if _receive if parameter.receive.replicationFactor > parameter.receive.replicas {
	_refuseReplication: "receive.replicationFactor of \(parameter.receive.replicationFactor) needs as many receive.replicas: each sample is kept on that many pods": true & false
}
if parameter.highAvailability if parameter.replicas < 2 {
	_refuseHA: "highAvailability needs replicas of 2 or more: a PodDisruptionBudget over one pod blocks every node drain": true & false
}

// The bucket in Thanos' objstore config, without keys: every Thanos container reads them from its env.
_s3: [if _store if parameter.objectStorage.s3 != _|_ {parameter.objectStorage.s3}, {}][0]
_objstore: {
	if _store if parameter.objectStorage.s3 != _|_ {
		let O = _s3
		let PathStyle = [if O.pathStyle != _|_ {O.pathStyle}, O.endpoint != _|_][0]
		createSecret: true
		secretName:   "thanos-objstore"
		secretKey:    "objstore.yml"
		config: yaml.Marshal({
			type: "S3"
			config: {
				bucket: O.bucket
				if O.endpoint != _|_ {endpoint: strings.TrimPrefix(strings.TrimPrefix(O.endpoint, "https://"), "http://")}
				if O.endpoint == _|_ {endpoint: [if O.region != _|_ {"s3.\(O.region).amazonaws.com"}, "s3.amazonaws.com"][0]}
				if O.region != _|_ {region: O.region}
				if O.region == _|_ if O.endpoint != _|_ {region: "us-east-1"}
				// Thanos' insecure is plain HTTP; the parameter's is a certificate left unchecked.
				insecure: [if O.endpoint != _|_ if strings.HasPrefix(O.endpoint, "http://") {true}, false][0]
				bucket_lookup_type: [if PathStyle {"path"}, "virtual-hosted"][0]
				http_config: insecure_skip_verify: O.insecure
			}
		})
	}
	if _store if parameter.objectStorage.secret != _|_ {
		createSecret: false
		secretName:   parameter.objectStorage.secret.name
		secretKey:    parameter.objectStorage.secret.key
	}
}
_s3Env: [
	if _s3.secretRef != _|_ {name: "AWS_ACCESS_KEY_ID", valueFrom: secretKeyRef: {name: _s3.secretRef.name, key: _s3.secretRef.accessKeyIdKey}},
	if _s3.secretRef != _|_ {name: "AWS_SECRET_ACCESS_KEY", valueFrom: secretKeyRef: {name: _s3.secretRef.name, key: _s3.secretRef.secretAccessKeyKey}},
]

_persistence: {
	size: *parameter.storage.size | _
	if parameter.storage.storageClassName != _|_ {storageClass: *parameter.storage.storageClassName | _}
}

// Receive's remote-write port serves TLS from this mount, and takes only clients its CA signed.
_receiveTLS: "/etc/thanos/receive-tls"
_receiveArgs: [
	if _receive {"--receive.replication-factor=\(parameter.receive.replicationFactor)"},
	if _receive if parameter.receive.tls != _|_ for f in [["cert", "tls.crt"], ["key", "tls.key"], ["client-ca", "ca.crt"]] {
		"--remote-write.server-tls-\(f[0])=\(_receiveTLS)/\(f[1])"
	},
]

// Query reads the hub's Prometheus through the sidecar Service the prometheus addon makes with thanos on.
_endpoints: [
	if parameter.hubPrometheus {"dnssrv+_grpc._tcp.prometheus-thanos-discovery.\(parameter.namespace).svc.cluster.local"},
	for e in *parameter.endpoints | [] {e},
]

_install: {
	name:      "thanos"
	namespace: parameter.namespace
	chart: {
		source:  "thanos"
		repoURL: "https://thanos-community.github.io/helm-charts"
		version: parameter.version
		// 0.55.0 changed every selector, which Deployments and StatefulSets can't change in place.
		minVersion: "0.55.0"
	}
	// Each parameter becomes a default, so the same key in parameter.values wins.
	values: {
		// Names the objects thanos-query, thanos-storegateway, thanos-compactor and thanos-receive, which the endpoint
		// source and the Grafana data source read.
		fullnameOverride: *"thanos" | _
		"kube-prometheus-stack": enabled: *false | _
		rustfs: enabled:                  *false | _
		// The bucket group renders the objstore Secret; its web UI stays off.
		bucket: {
			enabled: *_store | _
			if _store {bucketweb: enabled: *false | _}
		}
		global: {
			if _store {objstore: _objstore}
			if len(_s3Env) > 0 {extraEnv: *_s3Env | _}
			// The chart's rules are a PrometheusRule, which needs the Prometheus operator's CRDs.
			thanosRules: enabled:    *parameter.monitoring | _
			serviceMonitor: enabled: *parameter.monitoring | _
			pdb: {
				enabled: *parameter.highAvailability | _
				if parameter.highAvailability {maxUnavailable: *1 | _}
			}
			if parameter.resources != _|_ {resources: *parameter.resources | _}
			if parameter.nodeSelector != _|_ {nodeSelector: *parameter.nodeSelector | _}
			if parameter.tolerations != _|_ {tolerations: *parameter.tolerations | _}
			if parameter.affinity != _|_ {affinity: *parameter.affinity | _}
			if parameter.priorityClassName != _|_ {priorityClassName: *parameter.priorityClassName | _}
			if parameter.imageRegistry != _|_ {image: registry: *strings.TrimSuffix(parameter.imageRegistry, "/") | _}
			if parameter.imagePullSecrets != _|_ {imagePullSecrets: *[for n in parameter.imagePullSecrets {name: n}] | _}
		}
		query: {
			replicaCount: *parameter.replicas | _
			endpoints: static: *_endpoints | _
		}
		queryFrontend: {
			enabled: *parameter.queryFrontend | _
			if parameter.queryFrontend {replicaCount: *parameter.replicas | _}
		}
		storegateway: {
			enabled: *_store | _
			if _store {
				replicaCount: *parameter.replicas | _
				persistence:  _persistence
			}
		}
		compactor: {
			enabled: *_store | _
			if _store {
				// One per bucket.
				replicaCount: *1 | _
				// The chart turns a VerticalPodAutoscaler on wherever the API is served, which evicts pods to resize them.
				vpa: enabled: *false | _
				persistence: _persistence
				retention: {
					resolutionRaw: *parameter.retention.raw | _
					resolution5m:  *parameter.retention.fiveMinutes | _
					resolution1h:  *parameter.retention.oneHour | _
				}
			}
		}
		receive: {
			enabled: *_receive | _
			if _receive {
				replicaCount: *parameter.receive.replicas | _
				vpa: enabled: *false | _
				persistence: _persistence
				service: {
					type: *parameter.receive.service | _
					if parameter.receive.nodePort != _|_ {remoteWriteNodePort: *parameter.receive.nodePort | _}
				}
				extraArgs: *_receiveArgs | _
				if parameter.receive.tls != _|_ {
					extraVolumes: *[{name: "receive-tls", secret: secretName: parameter.receive.tls.secret}] | _
					extraVolumeMounts: *[{name: "receive-tls", mountPath: _receiveTLS, readOnly: true}] | _
				}
			}
		}
	}
}

// A Thanos data source for the grafana addon's sidecar, which loads every ConfigMap labelled grafana_datasource.
_datasource: {
	name: "thanos-grafana-datasource"
	type: "k8s-objects"
	properties: objects: [{
		apiVersion: "v1"
		kind:       "ConfigMap"
		metadata: {
			name:      "thanos-grafana-datasource"
			namespace: parameter.namespace
			labels: grafana_datasource: "1"
		}
		data: "thanos-datasource.yaml": yaml.Marshal({
			apiVersion: 1
			datasources: [{
				name:      "Thanos"
				type:      "prometheus"
				uid:       "thanos"
				access:    "proxy"
				url:       "http://thanos-query.\(parameter.namespace):9090"
				isDefault: false
			}]
		})
	}]
}

output: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	spec: {
		components: [for c in _install.components {c}, if parameter.chartInstall && parameter.grafanaDatasource {_datasource}]
		policies: [for p in _install.policies {p}, {
			type: "topology"
			name: "deploy-thanos"
			properties: clusters: parameter.clusters
		}]
	}
}
