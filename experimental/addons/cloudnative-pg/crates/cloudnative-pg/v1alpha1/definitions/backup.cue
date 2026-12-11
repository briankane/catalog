import (
	"vela/builtin"
	"vela/kube"
)

backup: {
	type:        "workflow-step"
	alias:       "Back Up Postgres"
	description: "Backs a Postgres cluster up now, through the Barman Cloud Plugin, and waits until the backup completes: before a schema migration, say. The cluster needs backup set, and the backup stays in its object store when the Application goes."
}

template: {
	_ns:   *parameter.namespace | context.namespace
	_name: *parameter.name | "\(parameter.cluster)-\(context.stepSessionID)"

	// One Backup per run of the step: the same name while it waits, a new one each run.
	apply: kube.#Apply & {
		$params: {
			if parameter.targetCluster != "" {cluster: parameter.targetCluster}
			value: {
				apiVersion: "postgresql.cnpg.io/v1"
				kind:       "Backup"
				metadata: {name: _name, namespace: _ns}
				spec: {
					cluster: name: parameter.cluster
					method: "plugin"
					pluginConfiguration: name: "barman-cloud.cloudnative-pg.io"
					if parameter.target != _|_ {target: parameter.target}
				}
			}
		}
	}

	_s: *apply.$returns.value.status | {}
	_phase:  *_s.phase | ""
	_failed: _phase == "failed" || _phase == "walArchivingFailing" || _phase == "invalid backup definition"

	if apply.$returns.err == _|_ if _failed {
		fail: builtin.#Fail & {
			$params: message: "Backup \(_name) of \(parameter.cluster) failed: \([if _s.error != _|_ {_s.error}, _phase][0])"
		}
	}

	_waiting: [
		if apply.$returns.err != _|_ {"Waiting to make backup \(_name): \(apply.$returns.err)"},
		if _phase == "completed" {""},
		"Waiting for backup \(_name) of \(parameter.cluster): \([if _phase != "" {_phase}, "pending"][0])",
	][0]

	wait: builtin.#ConditionalWait & {
		$params: {
			continue: _waiting == ""
			if _waiting != "" {message: _waiting}
		}
	}

	parameter: {
		// +usage=The Postgres cluster to back up: a cluster component's name, with backup set
		// +ui:label=Cluster
		cluster: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
		// +usage=The Backup's name. Default: the cluster's, then the run's id, so each run takes a backup of its own
		// +ui:advanced
		// +ui:label=Name
		name?: =~"^[a-z0-9]([-a-z0-9.]*[a-z0-9])?$"
		// +usage=The cluster's namespace. Default: the Application's
		// +ui:advanced
		// +ui:label=Namespace
		namespace?: string
		// +usage=Which instance takes the backup: prefer-standby, a replica where there is one, or primary. Default: the cluster's own choice, prefer-standby unless it says otherwise
		// +ui:advanced
		// +ui:label=Target
		target?: "prefer-standby" | "primary"
		// +usage=The Kubernetes cluster the Postgres cluster runs on. Default: the hub
		// +ui:advanced
		// +ui:label=Kubernetes Cluster
		// +ui:type=ClusterSelect
		targetCluster: *"" | string
	}
}
