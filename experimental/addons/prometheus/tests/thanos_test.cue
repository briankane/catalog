import "vela/test"

// The cluster's name, from the ConfigMap the prometheus-cluster-name component writes on each cluster.
_clusterEnv: {name: "VELA_CLUSTER", valueFrom: configMapKeyRef: {name: "prometheus-cluster", key: "name"}}

_s3: {
	endpoint: "http://shared-s3.storage:8333"
	bucket:   "metrics"
	secretRef: name: "metrics-s3"
}

"every Prometheus carries its cluster's name as the cluster external label": test.#AddonRender & {
	addon: ".."
	expect: {
		components: "prometheus-cluster-name": {
			type: "prometheus-cluster-name"
			properties: {namespace: "monitoring"} @exact()
		}
		components: prometheus: {
			dependsOn: [=~"^prometheus-crds-[0-9a-f]{10}$", "prometheus-cluster-name"] @exact()
			properties: values: prometheus: {
				thanosService?:        _|_
				thanosServiceMonitor?: _|_
				prometheusSpec: {
					externalLabels: {cluster: "${VELA_CLUSTER}"} @exact()
					containers: [{name: "prometheus", env: [_clusterEnv] @exact()}] @exact()
					thanos?:      _|_
					remoteWrite?: _|_
				}
			}
		}
	}
}

"the cluster name follows the namespace": test.#AddonRender & {
	addon: ".."
	parameter: namespace: "observability"
	expect: components: "prometheus-cluster-name": properties: namespace: "observability"
}

"values can set the cluster label to something else": test.#AddonRender & {
	addon: ".."
	parameter: values: prometheus: prometheusSpec: externalLabels: cluster: "same"
	expect: components: prometheus: properties: values: prometheus: prometheusSpec: externalLabels: {cluster: "same"} @exact()
}

"chartInstall false writes no cluster name": test.#AddonRender & {
	addon: ".."
	parameter: chartInstall: false
	expect: components: "prometheus-cluster-name"?: _|_
}

"thanos alone runs the sidecar for Query to read, uploading nothing, and Prometheus scrapes it": test.#AddonRender & {
	addon: ".."
	parameter: thanos: {}
	expect: components: prometheus: properties: values: prometheus: {
		thanosService: enabled:        true
		thanosServiceMonitor: enabled: true
		prometheusSpec: {
			thanos: {blockSize: "2h"} @exact()
			containers: [{name: "prometheus"}] @exact()
			remoteWrite?: _|_
		}
	}
}

"thanos.objectStorage.s3 uploads blocks, with the keys from the Secret into the sidecar's env and none in its config": test.#AddonRender & {
	addon: ".."
	parameter: thanos: objectStorage: s3: _s3
	expect: components: prometheus: properties: values: prometheus: prometheusSpec: {
		thanos: {
			blockSize: "2h"
			objectStorageConfig: secret: {
				type: "S3"
				config: {
					bucket:             "metrics"
					endpoint:           "shared-s3.storage:8333"
					region:             "us-east-1"
					insecure:           true
					bucket_lookup_type: "path"
					http_config: insecure_skip_verify: false
				} @exact()
			} @exact()
		} @exact()
		containers: [{name: "prometheus"}, {
			name: "thanos-sidecar"
			env: [
				{name: "AWS_ACCESS_KEY_ID", valueFrom: secretKeyRef: {name: "metrics-s3", key: "accessKey"}},
				{name: "AWS_SECRET_ACCESS_KEY", valueFrom: secretKeyRef: {name: "metrics-s3", key: "secretKey"}},
			] @exact()
		}] @exact()
	}
}

"s3 without an endpoint is AWS, addressed by host, on the pod's own identity": test.#AddonRender & {
	addon: ".."
	parameter: thanos: objectStorage: s3: {bucket: "metrics", region: "eu-west-1"}
	expect: components: prometheus: properties: values: prometheus: prometheusSpec: {
		thanos: objectStorageConfig: secret: config: {
			bucket:             "metrics"
			endpoint:           "s3.eu-west-1.amazonaws.com"
			region:             "eu-west-1"
			insecure:           false
			bucket_lookup_type: "virtual-hosted"
			http_config: insecure_skip_verify: false
		} @exact()
		containers: [{name: "prometheus"}] @exact()
	}
}

"s3 keys, an https endpoint, path style off and insecure": test.#AddonRender & {
	addon: ".."
	parameter: thanos: objectStorage: s3: {
		endpoint:  "https://s3.example.com"
		bucket:    "metrics"
		region:    "eu-1"
		pathStyle: false
		insecure:  true
		secretRef: {name: "store", accessKeyIdKey: "id", secretAccessKeyKey: "key"}
	}
	expect: components: prometheus: properties: values: prometheus: prometheusSpec: {
		thanos: objectStorageConfig: secret: config: {
			endpoint:           "s3.example.com"
			region:             "eu-1"
			insecure:           false
			bucket_lookup_type: "virtual-hosted"
			http_config: insecure_skip_verify: true
		}
		containers: [_, {env: [{valueFrom: secretKeyRef: {name: "store", key: "id"}}, {valueFrom: secretKeyRef: {name: "store", key: "key"}}]}]
	}
}

"thanos.objectStorage.secret names a Secret holding the whole objstore config": test.#AddonRender & {
	addon: ".."
	parameter: thanos: objectStorage: secret: name: "thanos-objstore"
	expect: components: prometheus: properties: values: prometheus: prometheusSpec: {
		thanos: {
			blockSize: "2h"
			objectStorageConfig: {existingSecret: {name: "thanos-objstore", key: "objstore.yml"} @exact()} @exact()
		} @exact()
		containers: [{name: "prometheus"}] @exact()
	}
}

"refuses s3 and a Secret at once": test.#AddonRender & {
	addon: ".."
	parameter: thanos: objectStorage: {s3: _s3, secret: name: "thanos-objstore"}
	expect: error: =~"objectStorage"
}

"refuses a bucket name S3 can't hold": test.#AddonRender & {
	addon: ".."
	parameter: thanos: objectStorage: s3: {bucket: "Metrics_2"}
	expect: error: =~"Metrics_2"
}

_receiveTLS: {
	ca: secret: {name: "receive-client", key: "ca.crt"}
	cert: secret: {name: "receive-client", key: "tls.crt"}
	keySecret: {name: "receive-client", key: "tls.key"}
}

"thanos.receive remote-writes every sample to Receive over mutual TLS, keys by Secret reference, with no sidecar": test.#AddonRender & {
	addon: ".."
	parameter: thanos: receive: {
		url: "https://receive.example.com:10908/api/v1/receive"
		tls: secret: "receive-client"
	}
	expect: components: prometheus: properties: values: prometheus: {
		thanosService?:        _|_
		thanosServiceMonitor?: _|_
		prometheusSpec: {
			thanos?: _|_
			remoteWrite: [{
				url: "https://receive.example.com:10908/api/v1/receive"
				tlsConfig: _receiveTLS @exact()
			}] @exact()
			externalLabels: cluster: "${VELA_CLUSTER}"
		}
	}
}

"receive tls takes a server name when the URL's host isn't on the certificate": test.#AddonRender & {
	addon: ".."
	parameter: thanos: receive: {
		url: "https://172.18.0.3:30908/api/v1/receive"
		tls: {secret: "receive-client", serverName: "thanos-receive.monitoring.svc"}
	}
	expect: components: prometheus: properties: values: prometheus: prometheusSpec: remoteWrite: [{
		tlsConfig: _receiveTLS & {serverName: "thanos-receive.monitoring.svc"} @exact()
	}]
}

"receive without tls writes in the clear, for a Receive in the same cluster": test.#AddonRender & {
	addon: ".."
	parameter: thanos: receive: url: "http://thanos-receive.monitoring.svc:10908/api/v1/receive"
	expect: components: prometheus: properties: values: prometheus: prometheusSpec: remoteWrite: [{url: "http://thanos-receive.monitoring.svc:10908/api/v1/receive", tlsConfig?: _|_}] @exact()
}

"refuses receive with object storage: every sample would land in the bucket twice": test.#AddonRender & {
	addon: ".."
	parameter: thanos: {
		receive: url: "https://receive.example.com:10908/api/v1/receive"
		objectStorage: s3: _s3
	}
	expect: error: =~"thanos.receive and thanos.objectStorage both put every sample in the bucket"
}

"refuses a receive URL that isn't http or https": test.#AddonRender & {
	addon: ".."
	parameter: thanos: receive: url: "receive.example.com:10908"
	expect: error: =~"receive.example.com:10908"
}
