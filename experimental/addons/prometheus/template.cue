package main

import (
	"encoding/yaml"
	"strings"
)

// The Prometheus operator's CRDs, as the chart ships them in its crds subchart, the same ten from 60.0.0 on.
_crdFiles: ["alertmanagerconfigs", "alertmanagers", "podmonitors", "probes", "prometheusagents", "prometheuses", "prometheusrules", "scrapeconfigs", "servicemonitors", "thanosrulers"]

// The kinds Prometheus picks up, by the chart's prefix for each selector.
_selectors: ["serviceMonitor", "podMonitor", "probe", "scrapeConfig", "rule"]

// Where the operator, Prometheus, Alertmanager and the subcharts take their pod settings.
_pods: {
	if parameter.nodeSelector != _|_ {nodeSelector: *parameter.nodeSelector | _}
	if parameter.tolerations != _|_ {tolerations: *parameter.tolerations | _}
	if parameter.affinity != _|_ {affinity: *parameter.affinity | _}
	if parameter.priorityClassName != _|_ {priorityClassName: *parameter.priorityClassName | _}
}

// Thanos: a sidecar, uploading to a bucket with objectStorage, or remote write to Receive, never both.
_thanos: [if parameter.thanos != _|_ {parameter.thanos}, {}][0]
_sidecar: parameter.thanos != _|_ && _thanos.receive == _|_
if _thanos.receive != _|_ if _thanos.objectStorage != _|_ {
	_refuseThanos: "thanos.receive and thanos.objectStorage both put every sample in the bucket: Receive uploads what it is sent, so leave objectStorage out": true & false
}

// The bucket in Thanos' objstore config, without keys: the sidecar reads them from its env. It goes in a Secret of the
// addon's own, as the chart names its Secret prometheus-prometheus, which the operator overwrites with Prometheus' config.
_s3: [if _thanos.objectStorage != _|_ if _thanos.objectStorage.s3 != _|_ {_thanos.objectStorage.s3}, {}][0]
_objstoreSecret: "prometheus-thanos-objstore"
_objstoreConfig: {
	let O = _s3
	let PathStyle = [if O.pathStyle != _|_ {O.pathStyle}, O.endpoint != _|_][0]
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
}
_objstore: {
	if _thanos.objectStorage != _|_ if _thanos.objectStorage.s3 != _|_ {
		existingSecret: {name: _objstoreSecret, key: "objstore.yml"}
	}
	if _thanos.objectStorage != _|_ if _thanos.objectStorage.secret != _|_ {
		existingSecret: {name: _thanos.objectStorage.secret.name, key: _thanos.objectStorage.secret.key}
	}
}
_objstoreComponent: {
	name: _objstoreSecret
	type: "k8s-objects"
	properties: objects: [{
		apiVersion: "v1"
		kind:       "Secret"
		metadata: {name: _objstoreSecret, namespace: parameter.namespace}
		stringData: "objstore.yml": yaml.Marshal(_objstoreConfig)
	}]
}
_s3Env: [
	if _s3.secretRef != _|_ {name: "AWS_ACCESS_KEY_ID", valueFrom: secretKeyRef: {name: _s3.secretRef.name, key: _s3.secretRef.accessKeyIdKey}},
	if _s3.secretRef != _|_ {name: "AWS_SECRET_ACCESS_KEY", valueFrom: secretKeyRef: {name: _s3.secretRef.name, key: _s3.secretRef.secretAccessKeyKey}},
]

if parameter.highAvailability if parameter.replicas < 2 {
	_refuseHA: "highAvailability needs replicas of 2 or more: a PodDisruptionBudget over one Prometheus blocks every node drain": true & false
}

_install: {
	// The CRDs the charts install, for the owners check to read by name.
	crdNames: [
		"alertmanagerconfigs.monitoring.coreos.com",
		"alertmanagers.monitoring.coreos.com",
		"podmonitors.monitoring.coreos.com",
		"probes.monitoring.coreos.com",
		"prometheusagents.monitoring.coreos.com",
		"prometheuses.monitoring.coreos.com",
		"prometheusrules.monitoring.coreos.com",
		"scrapeconfigs.monitoring.coreos.com",
		"servicemonitors.monitoring.coreos.com",
		"thanosrulers.monitoring.coreos.com",
	]

	name:      "prometheus"
	namespace: parameter.namespace
	chart: {
		source:  "kube-prometheus-stack"
		repoURL: "https://prometheus-community.github.io/helm-charts"
		version: parameter.version
		// The first chart with prometheusOperator.featureGates, which turns on the status the definitions' health reads.
		minVersion: "88.0.0"
	}
	// The chart's crds/ never install: the CRDs Job applies them on every installer.
	keepCRDs: true
	// Each cluster's name goes into a ConfigMap there once the deploy has made the namespace, which Prometheus waits for,
	// and ahead of the wait for Flux or Argo CD, which wait for Prometheus.
	ready: {
		wait: false
		after: [{
			name: "prometheus-cluster-name"
			type: "prometheus-cluster-name"
			properties: {namespace: parameter.namespace, policies: ["deploy-prometheus"]}
		}, for s in (_install.ready.waitOn & {policies: _install.topologies}).steps {s}]
	}
	crdJob: urls: [for f in _crdFiles {"\(strings.TrimSuffix(parameter.crdsURL, "/"))/kube-prometheus-stack-\(parameter.version)/charts/kube-prometheus-stack/charts/crds/crds/crd-\(f).yaml"}]
	// Each parameter becomes a default, so the same key in parameter.values wins.
	values: {
		// Names the objects prometheus-operator, prometheus-prometheus and prometheus-alertmanager, which the endpoint
		// source reads.
		fullnameOverride:                   *"prometheus" | _
		cleanPrometheusOperatorObjectNames: *true | _
		crds: enabled: *false | _
		global: {
			if parameter.imageRegistry != _|_ {imageRegistry: *strings.TrimSuffix(parameter.imageRegistry, "/") | _}
			if parameter.imagePullSecrets != _|_ {imagePullSecrets: *[for n in parameter.imagePullSecrets {name: n}] | _}
		}
		prometheusOperator: {
			// Gives every monitor and rule a status saying which Prometheus took it, which the definitions' health reads.
			featureGates: StatusForConfigurationResources: *true | _
			podDisruptionBudget: enabled: *parameter.highAvailability | _
			_pods
		}
		prometheus: {
			podDisruptionBudget: enabled: *parameter.highAvailability | _
			if _sidecar {
				thanosService: enabled:        *true | _
				thanosServiceMonitor: enabled: *true | _
			}
			prometheusSpec: {
				// Prometheus expands ${VELA_CLUSTER} from its env, read from the ConfigMap prometheus-cluster-name writes.
				externalLabels: cluster: *"${VELA_CLUSTER}" | _
				// The operator merges these into its own containers by name.
				containers: *[
					{name: "prometheus", env: [{name: "VELA_CLUSTER", valueFrom: configMapKeyRef: {name: "prometheus-cluster", key: "name"}}]},
					if _sidecar if len(_s3Env) > 0 {name: "thanos-sidecar", env: _s3Env},
				] | _
				if _sidecar {
					thanos: {
						blockSize: *"2h" | _
						if _thanos.objectStorage != _|_ {objectStorageConfig: *_objstore | _}
					}
				}
				if _thanos.receive != _|_ {
					let R = _thanos.receive
					remoteWrite: *[{
						url: R.url
						if R.tls != _|_ {
							tlsConfig: {
								ca: secret: {name: R.tls.secret, key: "ca.crt"}
								cert: secret: {name: R.tls.secret, key: "tls.crt"}
								keySecret: {name: R.tls.secret, key: "tls.key"}
								if R.tls.serverName != _|_ {serverName: R.tls.serverName}
							}
						}
					}] | _
				}
				replicas:  *parameter.replicas | _
				retention: *parameter.retention | _
				if parameter.retentionSize != _|_ {retentionSize: *parameter.retentionSize | _}
				if parameter.storage != _|_ {
					storageSpec: *{volumeClaimTemplate: spec: {
						accessModes: ["ReadWriteOnce"]
						resources: requests: storage: parameter.storage.size
						if parameter.storage.storageClassName != _|_ {storageClassName: parameter.storage.storageClassName}
					}} | _
				}
				if parameter.resources != _|_ {resources: *parameter.resources | _}
				_pods
				// Without monitorLabels, every monitor and rule in every namespace, not only those labelled for the release.
				for s in _selectors {
					"\(s)SelectorNilUsesHelmValues": *false | _
					if parameter.monitorLabels != _|_ {"\(s)Selector": *{matchLabels: parameter.monitorLabels} | _}
				}
			}
		}
		alertmanager: {
			enabled: *parameter.alertmanager | _
			podDisruptionBudget: enabled: *parameter.highAvailability | _
			alertmanagerSpec: {
				if parameter.highAvailability {replicas: *2 | _}
				_pods
			}
		}
		grafana: {
			enabled: *parameter.grafana | _
			// Ships the data source and dashboards as labelled ConfigMaps even with the chart's Grafana off, so the
			// grafana addon's sidecars load them.
			forceDeployDatasources: *true | _
			forceDeployDashboards:  *true | _
			// The chart ships the Alertmanager data source whether or not Alertmanager runs.
			sidecar: datasources: alertmanager: enabled: *parameter.alertmanager | _
			_pods
		}
		nodeExporter: enabled: *parameter.nodeExporter | _
		kubeStateMetrics: enabled: *parameter.kubeStateMetrics | _
		"kube-state-metrics": _pods
		kubeEtcd: enabled:              *parameter.controlPlane | _
		kubeScheduler: enabled:         *parameter.controlPlane | _
		kubeControllerManager: enabled: *parameter.controlPlane | _
		kubeProxy: enabled:             *parameter.controlPlane | _
		defaultRules: create:           *parameter.defaultRules | _
	}
}

output: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	spec: {
		components: [for c in _install.components {c}, if parameter.chartInstall if _sidecar if _s3.bucket != _|_ {_objstoreComponent}]
		policies: [for p in _install.policies {p}, {
			type: "topology"
			name: "deploy-prometheus"
			properties: {
				if parameter.clusters != _|_ {clusters: parameter.clusters}
				if parameter.clusters == _|_ {clusterLabelSelector: {}}
			}
		}]
	}
}
