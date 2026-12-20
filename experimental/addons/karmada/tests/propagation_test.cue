import "vela/test"

_web: {
	apiVersion: "apps/v1"
	kind:       "Deployment"
	metadata: name: "web"
	spec: replicas: 6
}

_p: {
	definition: "karmada/v1alpha1/propagation"
	context: {name: "web", namespace: "team-a", appName: "shop", appNamespace: "team-a"}
	_workload: *_web | {...}
	workload: _workload
}

"places the workload by label, duplicated, with its dependencies": test.#TraitRender & _p & {
	parameter: labelSelector: region: "eu"
	expect: outputs: "karmada-propagation": {
		apiVersion: "policy.karmada.io/v1alpha1"
		kind:       "PropagationPolicy"
		metadata: name: "web"
		spec: {
			resourceSelectors: [{apiVersion: "apps/v1", kind: "Deployment", name: "web"}] @exact()
			propagateDeps:      true
			conflictResolution: "Abort"
			placement: {
				clusterAffinity: {labelSelector: matchLabels: region: "eu"} @exact()
				replicaScheduling: {replicaSchedulingType: "Duplicated"} @exact()
			} @exact()
		} @exact()
	}
}

// A component's own outputs go with its workload; a Karmada policy among them doesn't.
"places every object the component renders": test.#ComponentRender & {
	definition: "karmada/v1alpha1/member-grant"
	context: {name: "grant-eu", namespace: "vela-system", appName: "members", appNamespace: "vela-system"}
	parameter: {name: "eu-west", namespaces: ["team-a"]}
	traits: [{definition: "karmada/v1alpha1/propagation", parameter: clusters: ["m1"]}]
	expect: traits: "karmada-v1alpha1-propagation": outputs: "karmada-propagation": spec: resourceSelectors: [
		{apiVersion: "v1", kind: "ConfigMap", name: "karmada-member-eu-west"},
		{apiVersion: "v1", kind: "Secret", name: "karmada-join-eu-west"},
		{apiVersion: "rbac.authorization.k8s.io/v1", kind: "Role", name: "karmada-member-eu-west"},
		{apiVersion: "rbac.authorization.k8s.io/v1", kind: "RoleBinding", name: "karmada-member-eu-west"},
	] @contains()
}

"divides the replicas by what each member has room for, with failover": test.#TraitRender & _p & {
	parameter: {
		labelSelector: region: "eu"
		replicas: mode: "divided"
		failover: tolerationSeconds: 120
	}
	expect: outputs: "karmada-propagation": spec: {
		placement: replicaScheduling: {
			replicaSchedulingType:     "Divided"
			replicaDivisionPreference: "Weighted"
			weightPreference: {dynamicWeight: "AvailableReplicas"} @exact()
		} @exact()
		failover: application: {decisionConditions: tolerationSeconds: 120, purgeMode: "Gracefully"} @exact()
	}
}

"divides the replicas by the weights given, onto the members named": test.#TraitRender & _p & {
	parameter: {
		clusters: ["m1", "m2"]
		exclude: ["m3"]
		replicas: {mode: "divided", weights: [{cluster: "m1", weight: 2}, {cluster: "m2", weight: 1}]}
		spread: [{by: "cluster", min: 2}, {by: "region", min: 1, max: 2}]
	}
	expect: outputs: "karmada-propagation": spec: placement: {
		clusterAffinity: {clusterNames: ["m1", "m2"], exclude: ["m3"]} @exact()
		spreadConstraints: [{spreadByField: "cluster", minGroups: 2}, {spreadByField: "region", minGroups: 1, maxGroups: 2}] @exact()
		replicaScheduling: weightPreference: staticWeightList: [
			{targetCluster: clusterNames: ["m1"], weight: 2},
			{targetCluster: clusterNames: ["m2"], weight: 1},
		] @exact()
	}
}

"places an Application, duplicated": test.#TraitRender & _p & {
	_workload: {apiVersion: "core.oam.dev/v1beta1", kind: "Application", metadata: name: "shop"}
	parameter: clusters: ["m1", "m2"]
	expect: outputs: "karmada-propagation": spec: resourceSelectors: [{apiVersion: "core.oam.dev/v1beta1", kind: "Application", name: "shop"}] @exact()
}

"refuses dividing an Application": test.#TraitRender & _p & {
	_workload: {apiVersion: "core.oam.dev/v1beta1", kind: "Application", metadata: name: "shop"}
	parameter: {clusters: ["m1"], replicas: mode: "divided"}
	expect: error: =~"an Application isn't divided"
}

"refuses placing onto every member": test.#TraitRender & _p & {
	parameter: {}
	expect: error: =~"propagation needs clusters or labelSelector"
}

"refuses weights on duplicated replicas": test.#TraitRender & _p & {
	parameter: {clusters: ["m1"], replicas: weights: [{cluster: "m1", weight: 1}]}
	expect: error: =~"replicas.weights needs replicas.mode divided"
}

"refuses spreading by region with no spread by cluster": test.#TraitRender & _p & {
	parameter: {clusters: ["m1"], spread: [{by: "region"}]}
	expect: error: =~"needs a spread by cluster beside it"
}

"says where it placed": test.#TraitStatus & _p & {
	parameter: labelSelector: region: "eu"
	expect: message: "Placed through Karmada onto members labelled region=eu, duplicated"
}

"says where it placed by name, divided": test.#TraitStatus & _p & {
	parameter: {clusters: ["m1", "m2"], replicas: mode: "divided"}
	expect: message: "Placed through Karmada onto m1, m2, divided"
}

// webservice leaves its Deployment's name for KubeVela to set, as the component's.
"places a workload its component renders unnamed, by the component's name": test.#TraitRender & _p & {
	_workload: {apiVersion: "apps/v1", kind: "Deployment", spec: replicas: 1}
	parameter: clusters: ["m1"]
	expect: outputs: "karmada-propagation": spec: resourceSelectors: [{apiVersion: "apps/v1", kind: "Deployment", name: "web"}] @exact()
}

