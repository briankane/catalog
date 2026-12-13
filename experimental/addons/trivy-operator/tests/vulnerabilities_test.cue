import "vela/test"

// The source reads the Application shop's component web in namespace staging, from an Application in prod.
_source: {
	definition: "trivy-operator/v1alpha1/vulnerabilities"
	crds: ["crds"]
	context: namespace: "prod"
	parameter: {app: "shop", component: "web", namespace: "staging", ...}
	...
}

_owner: {apiVersion: "apps/v1", kind: "ReplicaSet", name: "web-7d9f", uid: "6a4c0e1e-0000-4000-8000-000000000001", controller: true}

_pod: {
	apiVersion: "v1"
	kind:       "Pod"
	metadata: {
		name:      "web-7d9f-x2k4p"
		namespace: "staging"
		labels: {"app.oam.dev/name": "shop", "app.oam.dev/component": "web"}
		ownerReferences: [_owner]
	}
	spec: containers: [{name: "web", image: "nginx:1.27.3"}]
}

_digest: "sha256:2bcabc23b45489fb0885d69a06ba1d648aeda973fae7bb981bafbb884165e514"

_report: {
	_critical: *0 | int
	_high:     *0 | int
	_medium:   *0 | int
	_updated:  *"2026-12-13T10:00:00Z" | string
	out: {
		apiVersion: "aquasecurity.github.io/v1alpha1"
		kind:       "VulnerabilityReport"
		metadata: {
			name:      "replicaset-web-7d9f-web"
			namespace: "staging"
			labels: "trivy-operator.container.name": "web"
			ownerReferences: [_owner]
		}
		report: {
			artifact: {repository: "library/nginx", tag: "1.27.3", digest: _digest}
			os: family: "debian"
			registry: server: "index.docker.io"
			scanner: {name: "Trivy", vendor: "Aqua Security", version: "0.67.2"}
			summary: {criticalCount: _critical, highCount: _high, mediumCount: _medium, lowCount: 5, unknownCount: 1}
			updateTimestamp: _updated
			vulnerabilities: []
		}
	}
}

_secretReport: {
	apiVersion: "aquasecurity.github.io/v1alpha1"
	kind:       "ExposedSecretReport"
	metadata: {
		name:      "replicaset-web-7d9f-web"
		namespace: "staging"
		labels: "trivy-operator.container.name": "web"
		ownerReferences: [_owner]
	}
	report: {
		artifact: {repository: "library/nginx", tag: "1.27.3"}
		scanner: {name: "Trivy", vendor: "Aqua Security", version: "0.67.2"}
		summary: {criticalCount: 0, highCount: 1, mediumCount: 0, lowCount: 0}
		updateTimestamp: "2026-12-13T09:00:00Z"
		secrets: [{ruleID: "private-key", severity: "HIGH", category: "AsymmetricPrivateKey", title: "Asymmetric Private Key", target: "/etc/key.pem", match: "-----BEGIN RSA PRIVATE KEY-----*****"}]
	}
}

"gives the counts, the images by digest and when they were scanned": test.#SourceExec & _source & {
	resources: [_pod, (_report & {_high: 2, _medium: 3}).out, _secretReport]
	expect: output: {
		scanned:  1
		critical: 0
		high:     2
		medium:   3
		low:      5
		unknown:  1
		secrets:  1
		images: [{
			container:  "web"
			image:      "nginx:1.27.3"
			repository: "index.docker.io/library/nginx"
			digest:     _digest
		}] @exact()
		clean:   true
		updated: "2026-12-13T10:00:00Z"
	}
}

"with no failOn, a CRITICAL finding makes it unclean, and nothing is refused": test.#SourceExec & _source & {
	resources: [_pod, (_report & {_critical: 1}).out]
	expect: output: {critical: 1, clean: false}
}

"failOn refuses a component with findings at or above it, naming them": test.#SourceExec & _source & {
	parameter: failOn: "HIGH"
	resources: [_pod, (_report & {_high: 2}).out]
	expect: error: user: ["staging/shop component web has 2 HIGH, at or above HIGH, in nginx:1.27.3"]
}

"failOn passes a component with findings below it": test.#SourceExec & _source & {
	parameter: failOn: "HIGH"
	resources: [_pod, (_report & {_medium: 4}).out]
	expect: output: {medium: 4, clean: true}
}

"failOn counts exposed secrets too": test.#SourceExec & _source & {
	parameter: failOn: "HIGH"
	resources: [_pod, (_report).out, _secretReport]
	expect: error: user: ["staging/shop component web has 1 HIGH secret, at or above HIGH, in nginx:1.27.3"]
}

"a component not scanned yet is refused": test.#SourceExec & _source & {
	resources: [_pod]
	expect: error: user: ["trivy hasn't scanned staging/shop component web yet: ReplicaSet web-7d9f, container web"]
}

"a component with no Pods is refused": test.#SourceExec & _source & {
	expect: error: user: ["staging/shop component web has no Pods"]
}

"namespace defaults to the reading Application's": test.#SourceExec & {
	definition: "trivy-operator/v1alpha1/vulnerabilities"
	crds: ["crds"]
	context: namespace: "staging"
	parameter: {app: "shop", component: "web"}
	resources: [_pod, (_report).out]
	expect: output: scanned: 1
}

"the newest scan gives updated": test.#SourceExec & _source & {
	resources: [_pod, (_report & {_updated: "2026-12-13T11:30:00Z"}).out, _secretReport]
	expect: output: updated: "2026-12-13T11:30:00Z"
}

"caches for five minutes, serving the last answer when a read fails": test.#SourceExec & _source & {
	resources: [_pod, (_report).out]
	expect: storage: {ttl: "5m", onStaleFailure: "use-stale"}
}
