import "vela/test"

_a: addon: ".."
_up: _a & {previousVersion: "1.0.0", parameter: migration: enabled: true}

"ships two guards for every install, the check, and the 1.x entries": test.#AddonRender & _a & {
	expect: components: "rabbitmq-operator-migrations": properties: objects: [{
		kind: "ConfigMap"
		metadata: {name: "rabbitmq-operator-migrations", namespace: "vela-system", labels: "addons.oam.dev/migrations-for": "rabbitmq-operator"}
		data: {
			"existing-install":  =~"phase: guard"
			"namespaces-exist":  =~"phase: guard"
			"namespaces-covered": =~"phase: guard"
			"operators-ready":   =~"phase: verify"
			"detect-1x":         =~"kind: detect"
			"clusters-covered":  =~"(?s)phase: pre.*major: 1"
			"legacy-clusters":   =~"(?s)phase: pre.*major: 1"
			"pause-legacy":      =~"(?s)kind: migration.*phase: pre"
			"legacy-images":     =~"(?s)kind: migration.*after: pause-legacy"
			"retire-1x":         =~"(?s)kind: migration.*after: legacy-images"
		} @exact()
	}]
}

"a fresh install runs no runner": test.#AddonRender & _a & {
	expect: {
		components: "rabbitmq-operator-migrate-access"?: _|_
		application: spec: components: [{name: =~"^migrate-"}] @contains() @not()
	}
}

"the guard may list Deployments, HelmReleases and RabbitmqClusters, get StatefulSets, and get the cluster-wide objects upstream's manifests make, by name": test.#AddonRender & _a & {
	expect: components: "rabbitmq-operator-guard-access": properties: objects: [{
		kind: "ClusterRole"
		metadata: name: "rabbitmq-operator-guard"
		rules: [
			{apiGroups: ["apps"], resources: ["deployments"], verbs: ["list"]},
			{apiGroups: ["helm.toolkit.fluxcd.io"], resources: ["helmreleases"], verbs: ["list"]},
			{apiGroups: ["rbac.authorization.k8s.io"], resources: ["clusterroles"], resourceNames: ["rabbitmq-cluster-operator-role", "messaging-topology-manager-role"], verbs: ["get"]},
			{apiGroups: ["admissionregistration.k8s.io"], resources: ["validatingwebhookconfigurations"], resourceNames: ["cluster-operator-validating-webhook-configuration", "messaging-topology-validating-webhook-configuration"], verbs: ["get"]},
			{apiGroups: ["rabbitmq.com"], resources: ["rabbitmqclusters"], verbs: ["list"]},
			{apiGroups: ["apps"], resources: ["statefulsets"], verbs: ["get"]},
		] @exact()
	}] @contains()
}

"the guard may get each listed namespace the addon doesn't make, by name": test.#AddonRender & _a & {
	parameter: namespaces: ["orders", "rabbitmq"]
	expect: components: "rabbitmq-operator-guard-access": properties: objects: [{
		kind: "ClusterRole"
		rules: [_, _, _, _, {apiGroups: [""], resources: ["namespaces"], resourceNames: ["orders"] @exact(), verbs: ["get"]}, _, _] @exact()
	}] @contains()
}

"the check may get the CRDs, operators, leases, certificates and webhook configurations by name, and list pods": test.#AddonRender & _a & {
	expect: components: "rabbitmq-operator-verify-access": properties: objects: [{
		kind: "ClusterRole"
		metadata: name: "rabbitmq-operator-verify"
		rules: [
			{apiGroups: ["apiextensions.k8s.io"], resources: ["customresourcedefinitions"], resourceNames: [
				"rabbitmqclusters.rabbitmq.com", "bindings.rabbitmq.com", "exchanges.rabbitmq.com", "federations.rabbitmq.com",
				"operatorpolicies.rabbitmq.com", "permissions.rabbitmq.com", "policies.rabbitmq.com", "queues.rabbitmq.com",
				"schemareplications.rabbitmq.com", "shovels.rabbitmq.com", "superstreams.rabbitmq.com", "topicpermissions.rabbitmq.com",
				"users.rabbitmq.com", "vhosts.rabbitmq.com",
			] @exact(), verbs: ["get"]},
			{apiGroups: ["apps"], resources: ["deployments"], resourceNames: ["rabbitmq-cluster-operator", "messaging-topology-operator"], verbs: ["get"]},
			{apiGroups: ["coordination.k8s.io"], resources: ["leases"], resourceNames: ["rabbitmq-cluster-operator-leader-election", "messaging-topology-operator-leader-election"], verbs: ["get"]},
			{apiGroups: ["cert-manager.io"], resources: ["certificates"], resourceNames: ["cluster-operator-serving-cert", "messaging-topology-serving-cert"], verbs: ["get"]},
			{apiGroups: ["admissionregistration.k8s.io"], resources: ["mutatingwebhookconfigurations"]},
			{apiGroups: ["admissionregistration.k8s.io"], resources: ["validatingwebhookconfigurations"]},
			{apiGroups: [""], resources: ["pods"], verbs: ["list"]},
		] @exact()
	}] @contains()
}

"from 1.x the runner may delete only 1.x's HelmRelease by name, and patch RabbitmqClusters and StatefulSets, which it can't know the names of": test.#AddonRender & _up & {
	expect: components: "rabbitmq-operator-migrate-access": properties: objects: [_, _, _, {
		kind: "ClusterRole"
		metadata: name: "rabbitmq-operator-migrate"
		rules: [
			{apiGroups: ["helm.toolkit.fluxcd.io"], resources: ["helmreleases"], verbs: ["list"]},
			{apiGroups: ["helm.toolkit.fluxcd.io"], resources: ["helmreleases"], resourceNames: ["rabbitmq-operator"], verbs: ["get", "delete"]},
			{apiGroups: ["apps"], resources: ["deployments"], verbs: ["list"]},
			{apiGroups: ["core.oam.dev"], resources: ["resourcetrackers"], verbs: ["list"]},
			{apiGroups: ["core.oam.dev"], resources: ["applications"], resourceNames: ["addon-rabbitmq-operator"], verbs: ["get"]},
			{apiGroups: ["rabbitmq.com"], resources: ["rabbitmqclusters"], verbs: ["get", "list", "patch", "update"]},
			{apiGroups: ["apps"], resources: ["statefulsets"], verbs: ["get", "patch", "update"]},
		] @exact()
	}, _] @exact()
}

"1.x's namespace and the rabbitmq namespace are never collected": test.#AddonRender & _up & {
	expect: application: spec: policies: [{
		type: "garbage-collect"
		name: "rabbitmq-gc"
		properties: rules: [{selector: {componentNames: ["rabbitmq-namespace", "ns-rabbitmq-operator"], resourceTypes: ["Namespace"]}, strategy: "never"}] @exact()
	}] @contains()
}
