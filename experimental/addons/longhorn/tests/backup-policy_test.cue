import "vela/test"

_bp: {
	definition: "longhorn/v1alpha1/backup-policy"
	context: {name: "db", appName: "shop", namespace: "shop", appNamespace: "shop"}
	_workload: *_sts | {...}
	workload: _workload
}

_sts: {
	apiVersion: "apps/v1"
	kind:       "StatefulSet"
	metadata: name: "db"
	spec: {
		replicas: 3
		template: spec: containers: [{name: "db", image: "postgres:17"}]
		volumeClaimTemplates: [{metadata: name: "data", spec: {storageClassName: "longhorn", resources: requests: storage: "20Gi"}}]
	}
}

"labels a StatefulSet's claim templates for a job and a group": test.#TraitRender & _bp & {
	parameter: recurringJobs: [{name: "nightly-backup"}, {name: "critical", group: true}]
	expect: output: spec: volumeClaimTemplates: [{
		metadata: {
			name: "data"
			labels: {
				"recurring-job.longhorn.io/source":         "enabled"
				"recurring-job.longhorn.io/nightly-backup": "enabled"
				"recurring-job-group.longhorn.io/critical": "enabled"
			} @exact()
		}
		spec: storageClassName: "longhorn"
	}]
}

"labels claims a volume trait makes, by name": test.#TraitRender & _bp & {
	_workload: {apiVersion: "apps/v1", kind: "Deployment", metadata: name: "db", spec: template: spec: containers: [{name: "db"}]}
	parameter: {recurringJobs: [{name: "nightly-backup"}], claims: ["data"]}
	expect: output: spec: volumeClaimTemplates?: _|_
}

"refuses a workload with no claim templates when no claims are named": test.#TraitRender & _bp & {
	_workload: {apiVersion: "apps/v1", kind: "Deployment", metadata: name: "db", spec: template: spec: containers: [{name: "db"}]}
	parameter: recurringJobs: [{name: "nightly-backup"}]
	expect: error: =~"the component's Deployment has no claim templates"
}

"refuses no recurring jobs": test.#TraitRender & _bp & {
	parameter: recurringJobs: []
	expect: error: _
}

"refuses a job listed twice": test.#TraitRender & _bp & {
	parameter: recurringJobs: [{name: "nightly"}, {name: "nightly"}]
	expect: error: =~"recurringJobs lists nightly twice"
}

// #TraitStatus needs a trait that renders outputs, so the status goes through a component carrying the trait.
_carrying: {
	definition: "fixtures/statefulset"
	context: {name: "db", namespace: "shop", appNamespace: "shop"}
}

"says which jobs it labels for": test.#ComponentStatus & _carrying & {
	traits: [{definition: "longhorn/v1alpha1/backup-policy", parameter: recurringJobs: [{name: "nightly-backup"}, {name: "critical", group: true}]}]
	expect: traits: "longhorn-v1alpha1-backup-policy": {
		message: "Labelled for 2 recurring jobs or groups, first nightly-backup"
		details: {jobs: "2", first: "nightly-backup"}
	}
}

"says the one job it labels for": test.#ComponentStatus & _carrying & {
	traits: [{definition: "longhorn/v1alpha1/backup-policy", parameter: recurringJobs: [{name: "nightly-backup"}]}]
	expect: traits: "longhorn-v1alpha1-backup-policy": message: "Labelled for recurring job nightly-backup"
}

_deployment: {
	definition: "fixtures/deployment"
	context: {name: "web", namespace: "shop", appNamespace: "shop"}
}

"labels a claim the volume trait makes, named in claims, after it": test.#ComponentRender & _deployment & {
	traits: [
		{definition: "longhorn/v1alpha1/volume", parameter: volumes: [{name: "web-data", mountPath: "/data", storageClass: "longhorn"}]},
		{definition: "longhorn/v1alpha1/backup-policy", parameter: {recurringJobs: [{name: "nightly-backup"}], claims: ["web-data"]}},
	]
	expect: traits: "longhorn-v1alpha1-volume": outputs: "pvc-web-data": metadata: labels: {
		"recurring-job.longhorn.io/source":         "enabled"
		"recurring-job.longhorn.io/nightly-backup": "enabled"
	}
}
