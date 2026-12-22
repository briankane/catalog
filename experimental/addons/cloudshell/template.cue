package main

import (
	"regexp"
	"strconv"
	"strings"
)

// cloudtty's operator from its chart, on the hub alone, in vela-system, with the CloudShell CRD from a Job: VelaUX
// makes a CloudShell there for each user who opens a terminal, and the operator runs it as a Job of its own.
//
//   guard ◄ cloudshell-crds-<hash> ◄ cloudshell ◄ verify
//
// The chart's objects keep the 0.0.x addon's names, so an upgrade from it takes the same objects over in place. The
// CRD stays on disable, and every user's CloudShell with it.

_topology: "deploy-cloudshell"

_registry: [if parameter.imageRegistry != _|_ {strings.TrimSuffix(parameter.imageRegistry, "/")}, ""][0]

// The operator's objects, named as the 0.0.x addon's release cloudshell-operator named them.
_fullname:   "cloudshell-operator-cloudtty"
_deployment: "\(_fullname)-controller-manager"
_crd:        "cloudshells.cloudshell.cloudtty.io"

// The terminal image, split as the chart takes it. With imageRegistry, a registry host the image names gives way.
_terminal: {
	let M = regexp.FindSubmatch("^(.*):([^:/]+)$", parameter.terminalImage)
	let Name = M[1]
	let Parts = strings.Split(Name, "/")
	let Host = len(Parts) > 1 && (strings.Contains(Parts[0], ".") || strings.Contains(Parts[0], ":") || Parts[0] == "localhost")
	tag: M[2]
	repository: [if _registry != "" && Host {strings.Join(Parts[1:], "/")}, Name][0]
}

// _mm is the version's major and minor, where it has them.
_mm: [if parameter.version =~ "^[0-9]+\\.[0-9]+\\." {[for x in strings.Split(parameter.version, ".")[0:2] {strconv.Atoi(x)}]}, [0, 0]][0]

// Addon templates take no errs, so a refusal is a conflict whose path is the message.
_problems: [
	if parameter.chartInstall if _mm[0] == 0 if _mm[1] > 5 {
		"cloudtty \(parameter.version) drops the CloudShell's configmapName, which VelaUX writes each user's kubeconfig through: stay on 0.5 until VelaUX moves to secretRef, with a later version of this addon"
	},
]
if len(_problems) > 0 {
	_refuse: "\(_problems[0])": true & false
}

_install: {
	name:      "cloudshell-operator"
	namespace: "vela-system"
	chart: {
		source:  "cloudtty"
		repoURL: "https://cloudtty.github.io/cloudtty"
		version: parameter.version
		// The first chart whose job template matches its own operator.
		minVersion: "0.5.0"
		majors: [0]
	}
	keepCRDs: true
	crdJob: {
		urls: ["\(strings.TrimSuffix(parameter.crdsURL, "/"))/v\(parameter.version)/charts/cloudtty/_crds/cloudshell.cloudtty.io_cloudshells.yaml"]
		// The 0.0.x addon rendered the CRD from the chart, so its Helm release and its Application both hold it, and
		// each deletes it, every CloudShell with it, once the upgrade stops rendering it: Helm leaves an object marked
		// keep, and KubeVela's garbage collection one that names no owner. A fresh install's CRD has neither mark.
		script: """
			kubectl annotate customresourcedefinition \(_crd) helm.sh/resource-policy=keep --overwrite
			kubectl label customresourcedefinition \(_crd) app.oam.dev/name- app.oam.dev/namespace- owner.oam.dev/kind- owner.oam.dev/name- owner.oam.dev/namespace-
			"""
	}
	crdNames: [_crd]
	// Each parameter becomes a default, so the same key in parameter.values wins.
	values: {
		fullnameOverride: *_fullname | _
		// The CRD is the Job's: the chart's copy is a template, deleted on uninstall and on every installer switch.
		installCRDs: *false | _
		// The chart and its operator move together: the chart's job template reads fields only its own operator renders.
		image: tag: *"v\(parameter.version)" | _
		jobTemplate: image: {
			// The chart's image helper writes the registry ahead of the repository when one is set.
			registry:   *"" | _
			repository: *_terminal.repository | _
			tag:        *_terminal.tag | _
		}
		if _registry != "" {global: imageRegistry: *_registry | _}
		if parameter.imagePullSecrets != _|_ {global: imagePullSecrets: *parameter.imagePullSecrets | _}
		if parameter.resources != _|_ {resources: *parameter.resources | _}
		if parameter.nodeSelector != _|_ {nodeSelector: *parameter.nodeSelector | _}
		if parameter.tolerations != _|_ {tolerations: *parameter.tolerations | _}
	}
	topologies: [_topology]
	if !_migrate.run {
		deploySteps: [for s in _migrate.guardSteps {s}, {
			name: "deploy"
			type: "deploy"
			properties: policies: [_topology, "cloudshell-deploy"]
		}]
	}
	ready: after: [for s in _migrate.verifySteps {s}]
}

_migrate: {
	topology: _topology
	// No version has a migration: the 0.0.x addon's objects carry the chart's names.
	from: major: -1
	access: []
	// existing-install lists Deployments in every namespace, for a cloudtty operator under any name.
	guard: {
		access: [{apiGroups: ["apps"], resources: ["deployments"], verbs: ["list"]}]
		context: {
			deployment: _deployment
			release: [if parameter.releaseName != _|_ {parameter.releaseName}, _install.name][0]
		}
	}
	// operator-ready reads the CRD and the operator's Deployment by name, and lists its pods.
	verify: {
		access: [
			{apiGroups: ["apiextensions.k8s.io"], resources: ["customresourcedefinitions"], resourceNames: [_crd], verbs: ["get"]},
			{apiGroups: ["apps"], resources: ["deployments"], resourceNames: [_deployment], verbs: ["get"]},
			{apiGroups: [""], resources: ["pods"], verbs: ["list"]},
		]
		context: {crd: _crd, deployment: _deployment}
	}
	deploy: [for c in _install.components {c.name}]
}

output: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	spec: {
		components: [
			for c in _install.components {c},
			for c in _migrate.components {c},
		]
		policies: [
			for p in _install.policies {p},
			for p in _migrate.policies {p},
			{
				type: "topology"
				name: _topology
				properties: clusters: ["local"]
			},
			if parameter.chartInstall {
				type: "override"
				name: "cloudshell-deploy"
				// The chart reads its release from the migrations' record, so the record deploys with it.
				properties: selector: [for c in _install.components {c.name}, if _migrate.record {"\(_install.name)-migrate"}]
			},
		]
	}
}
