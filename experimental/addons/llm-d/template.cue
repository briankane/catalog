package main

import "strings"

// llm-d has no controller to install: its router and model servers are the crate's components, rendered per pool in
// each team's Application. The addon installs the CRDs those pools need, from the Inference Extension's and llm-d
// router's release manifests, and checks them:
//
//   guard (whose CRDs are these) ◄ llm-d-crds Job ◄ verify (established, serving what the router writes)
//
// With crds=existing the Job is left out and the checks read the CRDs another tool installed. Disabling leaves the
// CRDs, and every pool in them.

_topology: "deploy-llm-d"

// What each llm-d release pins: the Inference Extension release its InferencePool CRD comes from, and the router's.
_releases: {
	"1.1.0": {inferenceExtension: "1.6.2", router: "1.1.0"}
	"1.0.0": {inferenceExtension: "1.6.2", router: "1.0.0"}
}
_release: _releases[parameter.version]

// Each CRD a pool needs, the version the router chart writes, and the bundle annotation its release stamps.
_crds: [
	{name: "inferencepools.inference.networking.k8s.io", version: "v1", bundle: {annotation: "inference.networking.k8s.io/bundle-version", value: "v\(_release.inferenceExtension)"}},
	{name: "inferenceobjectives.llm-d.ai", version: "v1alpha2", bundle: {annotation: "llm-d.ai/bundle-version", value: "v\(_release.router)"}},
	{name: "inferencemodelrewrites.llm-d.ai", version: "v1alpha2", bundle: {annotation: "llm-d.ai/bundle-version", value: "v\(_release.router)"}},
]

let IE = strings.TrimSuffix(parameter.crdsURL.inferenceExtension, "/")
let Router = strings.TrimSuffix(parameter.crdsURL.router, "/")

// The Job applies InferencePool alone from the Inference Extension (its v1 manifest), and llm-d's two from the
// router's, then labels the three as this addon's, which the guard reads on the next install.
_crdJob: #CRDJob & {
	name: "llm-d"
	urls: [
		"\(IE)/v\(_release.inferenceExtension)/v1-manifests.yaml",
		"\(Router)/v\(_release.router)/manifests.yaml",
	]
	script: "kubectl label crd \(strings.Join([for c in _crds {c.name}], " ")) addons.oam.dev/llm-d=llm-d --overwrite"
}

_installCRDs: parameter.crds == "install"

_migrate: {
	chartless: true
	install: {name: "llm-d", namespace: "vela-system", on: true}
	topology: _topology
	access: []
	// existing-install reads the three CRDs, by name, to see whose they are.
	guard: {
		access: [{apiGroups: ["apiextensions.k8s.io"], resources: ["customresourcedefinitions"], resourceNames: [for c in _crds {c.name}], verbs: ["get"]}]
		context: {mode: parameter.crds, crds: [for c in _crds {c.name}]}
	}
	// crds-ready reads them again after the deploy, for the versions they serve and, when the addon installed them,
	// the release they came from.
	verify: {
		access: [{apiGroups: ["apiextensions.k8s.io"], resources: ["customresourcedefinitions"], resourceNames: [for c in _crds {c.name}], verbs: ["get"]}]
		context: served: [for c in _crds {
			name:    c.name
			version: c.version
			if _installCRDs {bundle: c.bundle}
		}]
	}
}

output: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	spec: {
		components: [
			if _installCRDs for c in _crdJob.components {c},
			for c in _migrate.components {c},
		]
		policies: [{
			type: "topology"
			name: _topology
			properties: clusters: [if parameter.clusters != _|_ {parameter.clusters}, ["local"]][0]
		}, if _installCRDs {
			type: "override"
			name: "llm-d-crds"
			properties: selector: [for c in _crdJob.components {c.name}]
		}, if _installCRDs for p in _crdJob.policies {p}, for p in _migrate.policies {p}]
		workflow: steps: [
			for s in _migrate.guardSteps {s},
			if _installCRDs {
				name: "deploy"
				type: "deploy"
				properties: policies: [_topology, "llm-d-crds"]
			},
			for s in _migrate.verifySteps {s},
		]
	}
}
