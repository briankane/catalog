package main

import (
	"encoding/json"
	"strings"
)

_registry: [if parameter.imageRegistry != _|_ {"\(strings.TrimSuffix(parameter.imageRegistry, "/"))/"}, ""][0]

// The runner images, pinned by digest, in the order a runner may move: Terraform state is only promised to read in the
// same release or a newer one.
_runners: [
	{name: "terraform-1.1", image: "oamdev/docker-terraform:1.1.6@sha256:92a21948dfb27dd2e842077adcc769dd85bcf8b1e0785eb0abcf24895858b881"},
	{name: "terraform-1.5", image: "oamdev/docker-terraform:1.2.1@sha256:8054ece3519c4752767583b3d6c4395afeb19d35a96ecc849104cf4aaff67065"},
	{name: "opentofu", image: "oamdev/docker-terraform:1.3.0-alpha.1@sha256:e91120e1277061f441a74f09516fcbfe674c2a2a1626c2112166a09473aaba81"},
]
_rank: {for i, r in _runners {(r.name): i}}
_runnerImage: [
	if parameter.runnerImage != _|_ {parameter.runnerImage},
	for r in _runners if r.name == parameter.runner {"\(_registry)\(r.image)"},
][0]

// What the installed addon was set to, read on an upgrade or a parameter change.
_previous: [if context.addon.previousParameters != _|_ {context.addon.previousParameters}, {}][0]

// The runner never moves back on its own: runnerImage, never compared, is the deliberate way past.
if parameter.runnerImage == _|_ if _previous.runner != _|_ if _rank[_previous.runner] != _|_ if _rank[_previous.runner] > _rank[parameter.runner] {
	_refuseRunner: "runner can't go back from \(_previous.runner) to \(parameter.runner): an older release isn't promised to read the state a newer one wrote. Set runnerImage to run an older runner anyway": true & false
}

// With a controller namespace, terraform-controller keys each Configuration's state by its UID, and has no way back to
// keying it by name.
if _previous.jobNamespace != _|_ if parameter.jobNamespace == _|_ {
	_refuseJobNamespace: "jobNamespace can't be unset once set: terraform-controller would lose track of every Configuration's state. Keep it, or move it to another namespace": true & false
}

// The chart writes each into a container's env unquoted, so each is quoted for YAML to read it as text.
_quote: {
	in:  string | number
	out: "'\(in)'"
}

_install: {
	// The CRDs the chart installs, for the owners check to read by name.
	crdNames: ["configurations.terraform.core.oam.dev", "providers.terraform.core.oam.dev"]

	name: "terraform-controller"
	// Where 1.1.3's release is.
	namespace: "vela-system"
	chart: {
		source:  "terraform-controller"
		repoURL: "https://kubevela.github.io/charts"
		version: parameter.version
		// The first with Configuration's gitRef and the connection Secret ownership check.
		minVersion: "0.9.0"
	}
	// The chart's crds/ never upgrade: the CRDs Job applies one release's on every installer.
	keepCRDs: true
	crdJob: urls: [for p in ["configurations", "providers"] {"\(strings.TrimSuffix(parameter.crdsURL, "/"))/v\(parameter.version)/chart/crds/terraform.core.oam.dev_\(p).yaml"}]
	// Each parameter becomes a default, so the same key in parameter.values wins.
	values: {
		image: {
			// The chart pulls a fixed tag Always.
			pullPolicy: *"IfNotPresent" | _
			if _registry != "" {repository: *"\(_registry)oamdev/terraform-controller" | _}
		}
		if _registry != "" {
			// The 0.9 charts' own, with the mirror in front.
			gitImage:     *"\(_registry)alpine/git:2.54.0@sha256:6a1fdb962814ca11508ca8d1bab94375b5b7ac4e4a9a40981c29fc32c02f095d" | _
			busyboxImage: *"\(_registry)busybox:1.38.0@sha256:a46257e06c82ad85242d0d38077d0a52d9896389ca60a1a59d3463db586e5fa4" | _
		}
		terraformImage: *_runnerImage | _
		// Every state Secret is here, 1.1.3's included: moving it loses them.
		backend: namespace: *"vela-system" | _
		featureGates: AllowDeleteProvisioningResource: *true | _
		if parameter.jobNamespace != _|_ {controllerNamespace: *parameter.jobNamespace | _}
		// The 0.7 charts read a JSON string only; every chart reads one.
		if parameter.jobNodeSelector != _|_ {jobNodeSelector: *json.Marshal(parameter.jobNodeSelector) | _}
		if parameter.jobBackoffLimit != _|_ {jobBackoffLimit: *(_quote & {in: parameter.jobBackoffLimit}).out | _}
		if parameter.jobResources != _|_ {
			resources: {
				for k in ["requests", "limits"] if parameter.jobResources[k] != _|_ {
					(k): {
						for r, v in parameter.jobResources[k] {(r): *(_quote & {in: v}).out | _}
					}
				}
			}
		}
	}
}

_migrate: {
	topology: "deploy-terraform"
	// The migrations are for an upgrade from 1.x, which installed the chart through the fluxcd addon on the hub.
	from: major: 1
	takeover: {
		version:     "1.1.3"
		helmRelease: "vela-system/terraform-controller"
		release:     "terraform-controller"
	}
	// The 1.x addon's HelmRelease.
	access: [{
		apiGroups: ["helm.toolkit.fluxcd.io"]
		resources: ["helmreleases"]
		resourceNames: ["terraform-controller"]
		verbs: ["get", "patch"]
	}]
}

output: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	spec: {
		components: [for c in _install.components {c}, for c in _migrate.components {c}]
		if _migrate.run {
			workflow: steps: _migrate.steps
		}
		policies: [for p in _install.policies {p}, for p in _migrate.policies {p}, {
			type: "topology"
			name: "deploy-terraform"
			properties: clusters: [if parameter.clusters != _|_ for c in parameter.clusters {c}, if parameter.clusters == _|_ {"local"}]
		}]
	}
}
