import "vela/test"

_base: {
	definition: "trust-manager/v1alpha1/trust"
	context: {name: "storefront", namespace: "shop"}
}

_deploy: _base & {
	workload: {
		apiVersion: "apps/v1"
		kind:       "Deployment"
		metadata: name: "storefront"
		spec: template: spec: {
			initContainers: [{name: "migrate", image: "shop-migrate"}]
			containers: [{name: "storefront", image: "shop"}, {name: "proxy", image: "envoy"}]
		}
	}
}

_mount: {name: "trust-bundle", mountPath: "/etc/trust-bundle", readOnly: true}

"mounts the bundle's ConfigMap in every container and points SSL_CERT_FILE at it": test.#TraitRender & _deploy & {
	parameter: bundle: "org-roots"
	expect: output: spec: template: spec: {
		volumes: [{name: "trust-bundle", configMap: {name: "org-roots"} @exact()}] @contains()
		containers: [{
			name: "storefront"
			volumeMounts: [_mount] @contains()
			env: [{name: "SSL_CERT_FILE", value: "/etc/trust-bundle/trust-bundle.pem"}] @contains()
		}, {
			name: "proxy"
			volumeMounts: [_mount] @contains()
			env: [{name: "SSL_CERT_FILE", value: "/etc/trust-bundle/trust-bundle.pem"}] @contains()
		}] @exact()
		// No subPath: a subPath mount never sees the ConfigMap change, so a new root would never arrive.
		containers: [{volumeMounts: [{subPath?: _|_}]}, {volumeMounts: [{subPath?: _|_}]}]
		initContainers: [{name: "migrate", volumeMounts?: _|_, env?: _|_}]
	}
}

"containers names the ones that get it": test.#TraitRender & _deploy & {
	parameter: {bundle: "org-roots", containers: ["storefront"]}
	expect: output: spec: template: spec: containers: [
		{name: "storefront", volumeMounts: [_mount] @contains()},
		{name: "proxy", volumeMounts?: _|_, env?: _|_},
	]
}

"initContainers gives them it too": test.#TraitRender & _deploy & {
	parameter: {bundle: "org-roots", initContainers: true}
	expect: output: spec: template: spec: initContainers: [{
		name: "migrate"
		volumeMounts: [_mount] @contains()
		env: [{name: "SSL_CERT_FILE", value: "/etc/trust-bundle/trust-bundle.pem"}] @contains()
	}]
}

"key, mountPath and env move the file and what points at it": test.#TraitRender & _deploy & {
	parameter: {bundle: "org-roots", key: "ca.crt", mountPath: "/etc/ssl/org/", env: ["NODE_EXTRA_CA_CERTS", "REQUESTS_CA_BUNDLE"]}
	expect: output: spec: template: spec: containers: [{
		name: "storefront"
		volumeMounts: [{name: "trust-bundle", mountPath: "/etc/ssl/org", readOnly: true}] @contains()
		env: [
			{name: "NODE_EXTRA_CA_CERTS", value: "/etc/ssl/org/ca.crt"},
			{name: "REQUESTS_CA_BUNDLE", value: "/etc/ssl/org/ca.crt"},
		] @exact()
	}, {name: "proxy"}]
}

"env empty mounts the file alone": test.#TraitRender & _deploy & {
	parameter: {bundle: "org-roots", env: []}
	expect: output: spec: template: spec: containers: [{name: "storefront", env?: _|_}, {name: "proxy", env?: _|_}]
}

"from secret mounts a Secret target": test.#TraitRender & _deploy & {
	parameter: {bundle: "org-roots", from: "secret"}
	expect: output: spec: template: spec: {
		volumes: [{name: "trust-bundle", secret: {secretName: "org-roots"} @exact(), configMap?: _|_}] @contains()
	}
}

"a Job takes it too": test.#TraitRender & _base & {
	workload: {apiVersion: "batch/v1", kind: "Job", metadata: name: "report", spec: template: spec: containers: [{name: "report", image: "report"}]}
	parameter: bundle: "org-roots"
	expect: output: spec: template: spec: containers: [{name: "report", volumeMounts: [_mount] @contains()}]
}

"refuses a container the workload hasn't got": test.#TraitRender & _deploy & {
	parameter: {bundle: "org-roots", containers: ["api"]}
	expect: error: =~"containers names api, which the workload hasn't got: it has storefront, proxy"
}

"refuses a relative mountPath": test.#TraitRender & _deploy & {
	parameter: {bundle: "org-roots", mountPath: "etc/trust"}
	expect: error: =~"etc/trust"
}

"refuses a bundle name Kubernetes can't take": test.#TraitRender & _deploy & {
	parameter: bundle: "Org Roots"
	expect: error:     =~"Org Roots"
}

"refuses an env name a shell can't hold": test.#TraitRender & _deploy & {
	parameter: {bundle: "org-roots", env: ["SSL-CERT"]}
	expect: error: =~"SSL-CERT"
}

_status: test.#ComponentStatus & {
	definition: "fixtures/deployment"
	context: {name: "storefront", namespace: "shop"}
	parameter: image: "shop:1.0.0"
	_p: {...}
	traits: [{definition: "trust-manager/v1alpha1/trust", parameter: _p}]
}

// A trait's status sees only what it rendered, not the pods it patched, so it says what it set.
"says what it mounts and what points at it": _status & {
	_p: bundle: "org-roots"
	expect: traits: "trust-manager-v1alpha1-trust": {
		healthy: true
		message: "Mounts trust-bundle.pem from ConfigMap org-roots at /etc/trust-bundle; SSL_CERT_FILE points at it"
		details: {bundle: "org-roots", file: "/etc/trust-bundle/trust-bundle.pem", env: "SSL_CERT_FILE"} @exact()
	}
}

"names a Secret, and no variables": _status & {
	_p: {bundle: "org-roots", from: "secret", env: []}
	expect: traits: "trust-manager-v1alpha1-trust": {
		healthy: true
		message: "Mounts trust-bundle.pem from Secret org-roots at /etc/trust-bundle"
		details: {bundle: "org-roots", file: "/etc/trust-bundle/trust-bundle.pem"} @exact()
	}
}

"lists several variables": _status & {
	_p: {bundle: "org-roots", env: ["SSL_CERT_FILE", "NODE_EXTRA_CA_CERTS"]}
	expect: traits: "trust-manager-v1alpha1-trust": {
		message: "Mounts trust-bundle.pem from ConfigMap org-roots at /etc/trust-bundle; SSL_CERT_FILE and NODE_EXTRA_CA_CERTS point at it"
		details: env: "SSL_CERT_FILE,NODE_EXTRA_CA_CERTS"
	}
}
