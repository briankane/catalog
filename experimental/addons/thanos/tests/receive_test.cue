import "vela/test"

_bucket: s3: {
	endpoint: "http://shared-s3.storage:8333"
	bucket:   "metrics"
	secretRef: name: "metrics-s3"
}

"receive runs Receive on the bucket, inside the hub, one pod keeping each sample": test.#AddonRender & {
	addon: ".."
	parameter: {objectStorage: _bucket, receive: {}}
	expect: components: thanos: properties: values: receive: {
		enabled:      true
		replicaCount: 1
		vpa: enabled: false
		persistence: size: "10Gi"
		service: {type: "ClusterIP", remoteWriteNodePort?: _|_}
		extraArgs: ["--receive.replication-factor=1"] @exact()
		extraVolumes?:      _|_
		extraVolumeMounts?: _|_
	}
}

"receive.tls serves remote write over TLS and takes only clients its CA signed, from the Secret by reference": test.#AddonRender & {
	addon: ".."
	parameter: {objectStorage: _bucket, receive: {service: "LoadBalancer", tls: secret: "thanos-receive-tls"}}
	expect: components: thanos: properties: values: receive: {
		service: type: "LoadBalancer"
		extraArgs: [
			"--receive.replication-factor=1",
			"--remote-write.server-tls-cert=/etc/thanos/receive-tls/tls.crt",
			"--remote-write.server-tls-key=/etc/thanos/receive-tls/tls.key",
			"--remote-write.server-tls-client-ca=/etc/thanos/receive-tls/ca.crt",
		] @exact()
		extraVolumes: [{name: "receive-tls", secret: {secretName: "thanos-receive-tls"} @exact()}] @exact()
		extraVolumeMounts: [{name: "receive-tls", mountPath: "/etc/thanos/receive-tls", readOnly: true}] @exact()
	}
}

"a NodePort takes the port asked for": test.#AddonRender & {
	addon: ".."
	parameter: {objectStorage: _bucket, receive: {service: "NodePort", nodePort: 30908, tls: secret: "thanos-receive-tls"}}
	expect: components: thanos: properties: values: receive: service: {type: "NodePort", remoteWriteNodePort: 30908}
}

"replicas and replicationFactor spread and copy the samples": test.#AddonRender & {
	addon: ".."
	parameter: {objectStorage: _bucket, receive: {replicas: 3, replicationFactor: 3}}
	expect: components: thanos: properties: values: receive: {
		replicaCount: 3
		extraArgs: ["--receive.replication-factor=3"]
	}
}

"refuses receive without object storage": test.#AddonRender & {
	addon: ".."
	parameter: receive: {}
	expect: error: =~"receive needs objectStorage"
}

"refuses Receive exposed outside the cluster without tls": test.#AddonRender & {
	addon: ".."
	parameter: {objectStorage: _bucket, receive: service: "LoadBalancer"}
	expect: error: =~"receive.service LoadBalancer needs receive.tls"
}

"refuses a replication factor above the replicas": test.#AddonRender & {
	addon: ".."
	parameter: {objectStorage: _bucket, receive: replicationFactor: 2}
	expect: error: =~"receive.replicationFactor of 2 needs as many receive.replicas"
}

"refuses Receive on two clusters, on one bucket": test.#AddonRender & {
	addon: ".."
	parameter: {clusters: ["local", "eu-west"], objectStorage: _bucket, receive: {}}
	expect: error: =~"one Compactor per bucket"
}

"values reach Receive where no parameter goes": test.#AddonRender & {
	addon: ".."
	parameter: {objectStorage: _bucket, receive: {}, values: receive: tenancyHeader: "X-Tenant"}
	expect: components: thanos: properties: values: receive: {tenancyHeader: "X-Tenant", replicaCount: 1}
}
