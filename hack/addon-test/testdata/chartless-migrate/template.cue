package main

// An addon with no chart whose 1.x installed the operator through a chart: its guard runs on every install, and on an
// upgrade from 1.x the runner runs its migrations around the deploy, with the version it installs as the target.
_crdJob: #CRDJob & {
	name: "gadget"
	urls: ["https://gadgets.example.com/releases/v2.0.0/crds.yaml"]
}

_migrate: {
	chartless: true
	install: {name: "gadget", namespace: "gadget-system", version: "2.0.0", on: parameter.installOperator}
	topology: "deploy-gadget"
	from: major: 1
	access: [{apiGroups: ["helm.toolkit.fluxcd.io"], resources: ["helmreleases"], resourceNames: ["gadget"], verbs: ["get", "delete"]}]
	deploy: [for c in _components {c.name}]
	guard: {
		access: [{apiGroups: ["apps"], resources: ["deployments"], resourceNames: ["gadget-operator"], verbs: ["get"]}]
		context: operator: "gadget-operator"
	}
}

_components: [for c in _crdJob.components {c}, {
	name: "gadget-operator"
	type: "k8s-objects"
	dependsOn: [_crdJob.job.name]
	properties: objects: [{
		apiVersion: "apps/v1"
		kind:       "Deployment"
		metadata: {name: "gadget-operator", namespace: "gadget-system"}
	}]
}]

output: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	spec: {
		components: [
			if parameter.installOperator for c in _components {c},
			for c in _migrate.components {c},
		]
		policies: [{
			type: "topology"
			name: "deploy-gadget"
			properties: clusters: [if parameter.clusters != _|_ {parameter.clusters}, ["local"]][0]
		}, {
			type: "override"
			name: "gadget-components"
			properties: selector: [if parameter.installOperator for c in _components {c.name}]
		}, if parameter.installOperator for p in _crdJob.policies {p}, for p in _migrate.policies {p}]
		workflow: steps: [
			if _migrate.run for s in _migrate.steps {s},
			if !_migrate.run for s in _migrate.guardSteps {s},
			if !_migrate.run {
				name: "deploy"
				type: "deploy"
				properties: policies: ["deploy-gadget", "gadget-components"]
			},
		]
	}
}
