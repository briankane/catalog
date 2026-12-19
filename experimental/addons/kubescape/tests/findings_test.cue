import "vela/test"

_web: {
	apiVersion: "apps/v1"
	kind:       "Deployment"
	metadata: {name: "web", namespace: "shop", labels: {"app.oam.dev/name": "shop", "app.oam.dev/component": "web"}}
	spec: {
		selector: matchLabels: app: "web"
		template: {
			metadata: labels: app: "web"
			spec: containers: [{name: "web", image: "nginx:1.21.0"}]
		}
	}
}
// Another component of the same Application, in the same namespace, whose scans are not web's.
_api: {
	apiVersion: "apps/v1"
	kind:       "Deployment"
	metadata: {name: "api", namespace: "shop", labels: {"app.oam.dev/name": "shop", "app.oam.dev/component": "api"}}
	spec: {
		selector: matchLabels: app: "api"
		template: {
			metadata: labels: app: "api"
			spec: containers: [{name: "api", image: "nginx:1.21.0"}]
		}
	}
}
_postureOf: {
	#name: string
	#severities: {...}
	#failed: [...string]
	apiVersion: "spdx.softwarecomposition.kubescape.io/v1beta1"
	kind:       "WorkloadConfigurationScanSummary"
	metadata: {
		name:      "deployment-\(#name)"
		namespace: "shop"
		labels: {"kubescape.io/workload-kind": "Deployment", "kubescape.io/workload-name": #name, "kubescape.io/workload-namespace": "shop"}
	}
	spec: {
		severities: {for s in ["critical", "high", "medium", "low", "unknown"] {(s): *#severities[s] | 0}}
		controls: {
			for c in #failed {(c): {controlID: c, status: status: "failed"}}
			"C-0999": {controlID: "C-0999", status: status: "passed"}
		}
	}
}
_vulnsOf: {
	#name:    string
	#context: *"non-filtered" | string
	#severities: {...}
	apiVersion: "spdx.softwarecomposition.kubescape.io/v1beta1"
	kind:       "VulnerabilityManifestSummary"
	metadata: {
		name:      "deployment-\(#name)-\(#name)\([if #context != "non-filtered" {"-" + #context}, ""][0])"
		namespace: "shop"
		labels: {"kubescape.io/workload-kind": "deployment", "kubescape.io/workload-name": #name, "kubescape.io/workload-container-name": #name, "kubescape.io/context": #context}
		annotations: {"kubescape.io/image-tag": "docker.io/library/nginx:1.21.0", "kubescape.io/image-id": "docker.io/library/nginx@sha256:47ae43cd"}
	}
	spec: severities: {
		for s in ["critical", "high", "medium", "low", "negligible", "unknown"] {(s): all: *#severities[s] | 0}
	}
}

// Kubescape's storage serves the summaries as an aggregated API, which envtest can't run: crds/ declares the two
// kinds as CRDs of the same group, so the source reads them as it reads the real ones.
_f: {
	definition: "kubescape/v1alpha1/findings"
	crds: ["crds"]
	context: namespace: "shop"
	parameter: {app: "shop", component: "web", ...}
	...
}

"counts the component's failed controls and vulnerabilities, and names its image": test.#SourceExec & _f & {
	resources: [_web,
		_postureOf & {#name: "web", #severities: {high: 9, medium: 10, low: 5}, #failed: ["C-0004", "C-0009"]},
		_vulnsOf & {#name: "web", #severities: {critical: 27, high: 148, medium: 190, low: 35, negligible: 118, unknown: 4}},
		_vulnsOf & {#name: "web", #context: "filtered", #severities: {critical: 1}},
		_postureOf & {#name: "other", #severities: {critical: 5}, #failed: ["C-0001"]},
		_api,
		_postureOf & {#name: "api", #severities: {critical: 3}, #failed: ["C-0002"]},
		_vulnsOf & {#name: "api", #severities: {critical: 40}},
	]
	expect: output: {
		scanned: 1
		posture: {failed: 24, critical: 0, high: 9, medium: 10, low: 5, controls: ["C-0004", "C-0009"]} @exact()
		vulnerabilities: {critical: 27, high: 148, medium: 190, low: 35, negligible: 118, unknown: 4} @exact()
		images: [{container: "web", image: "docker.io/library/nginx:1.21.0", digest: "docker.io/library/nginx@sha256:47ae43cd"}] @exact()
		clean: false
	}
}

"clean with no critical finding": test.#SourceExec & _f & {
	resources: [_web, _postureOf & {#name: "web", #severities: {high: 2}, #failed: ["C-0004"]}, _vulnsOf & {#name: "web", #severities: {high: 3}}]
	expect: output: clean: true
}

"failOn refuses a finding at or above it": test.#SourceExec & _f & {
	parameter: failOn: "high"
	resources: [_web, _postureOf & {#name: "web", #severities: {high: 2, low: 1}, #failed: ["C-0004"]}, _vulnsOf & {#name: "web", #severities: {critical: 1, medium: 4}}]
	expect: error: =~"shop/shop component web has failed posture controls: 2 high; vulnerabilities: 1 critical, at or above high"
}

"failOn passes what is below it": test.#SourceExec & _f & {
	parameter: failOn: "critical"
	resources: [_web, _postureOf & {#name: "web", #severities: {high: 2}, #failed: ["C-0004"]}, _vulnsOf & {#name: "web", #severities: {high: 1}}]
	expect: output: {clean: true, posture: high: 2}
}

"waits for a workload Kubescape hasn't scanned": test.#SourceExec & _f & {
	resources: [_web]
	expect: error: =~"Kubescape hasn't scanned shop/shop component web yet: deployment web"
}

"a component with no workload": test.#SourceExec & _f & {
	resources: []
	expect: error: =~"shop/shop component web has no Deployment, StatefulSet, DaemonSet or CronJob"
}

"another namespace": test.#SourceExec & _f & {
	parameter: namespace: "billing"
	resources: [_web, _postureOf & {#name: "web", #severities: {}, #failed: []}]
	expect: error: =~"billing/shop component web has no Deployment"
}

// Kubescape's storage lists summaries with their counts emptied and the controls null, and serves the full
// summary only to a read by name.
_emptied: {
	#of: {...}
	apiVersion: #of.apiVersion
	kind:       #of.kind
	metadata:   #of.metadata
	spec: {
		if #of.kind == "WorkloadConfigurationScanSummary" {severities: {critical: 0, high: 0, medium: 0, low: 0, unknown: 0}, controls: null}
		if #of.kind == "VulnerabilityManifestSummary" {severities: {for s in ["critical", "high", "medium", "low", "negligible", "unknown"] {(s): all: 0}}}
	}
}

"reads each summary by name, since the storage lists them emptied": test.#SourceExec & _f & {
	let P = _postureOf & {#name: "web", #severities: {high: 9, medium: 10, low: 5}, #failed: ["C-0004", "C-0009"]}
	let Vu = _vulnsOf & {#name: "web", #severities: {critical: 27, high: 148}}
	resources: [_web, P, Vu]
	mocks: "vela/kube": "#List": [
		{$params: resource: kind: "WorkloadConfigurationScanSummary", $returns: items: [_emptied & {#of: P}]},
		{$params: resource: kind: "VulnerabilityManifestSummary", $returns: items: [_emptied & {#of: Vu}]},
	]
	expect: output: {
		scanned: 1
		posture: {failed: 24, high: 9, controls: ["C-0004", "C-0009"]}
		vulnerabilities: {critical: 27, high: 148}
		clean: false
	}
}
