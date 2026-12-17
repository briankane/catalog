import "vela/test"

_tenant: {
	definition: "../crates/capsule/v1alpha1/definitions/tenant"
	context: {name: "payments", namespace: "platform"}
}

_devs: {kind: "Group", name: "payments-devs"}

"one owner group: a cluster-scoped Tenant named for the component, guarded against deletion": test.#ComponentRender & _tenant & {
	parameter: owners: [_devs]
	expect: output: {
		apiVersion: "capsule.clastix.io/v1beta2"
		kind:       "Tenant"
		metadata: name: "payments"
		spec: {
			owners: [{kind: "Group", name: "payments-devs", clusterRoles?: _|_}] @exact()
			preventDeletion: true
			cordoned:        false
		} @exact()
	}
}

"preventDeletion false lets the Tenant, and every namespace in it, be deleted with the component": test.#ComponentRender & _tenant & {
	parameter: {owners: [_devs], preventDeletion: false}
	expect: output: spec: preventDeletion: false
}

"an owner's cluster roles replace Capsule's admin and namespace deleter": test.#ComponentRender & _tenant & {
	parameter: owners: [{kind: "User", name: "alice", clusterRoles: ["edit"]}, {kind: "ServiceAccount", name: "system:serviceaccount:ci:deployer"}]
	expect: output: spec: {
		owners: [
			{kind: "User", name: "alice", clusterRoles: ["edit"]},
			{kind: "ServiceAccount", name: "system:serviceaccount:ci:deployer"},
		] @exact()
	}
}

"refuses a ServiceAccount owner not written as Kubernetes names it": test.#ComponentRender & _tenant & {
	parameter: owners: [{kind: "ServiceAccount", name: "deployer"}]
	expect: error: =~"deployer"
}

"refuses a tenant with no owner and no TenantOwner labels": test.#ComponentRender & _tenant & {
	parameter: {}
	expect: error: =~"owners: name at least one owner, or ownerLabels to take them from TenantOwners"
}

"ownerLabels takes owners from the TenantOwners carrying them": test.#ComponentRender & _tenant & {
	parameter: ownerLabels: team: "payments"
	expect: output: spec: {
		owners?: _|_
		permissions: {
			matchOwners: [{matchLabels: {team: "payments"} @exact()}] @exact()
		}
	}
}

"every typed field reaches its Tenant path": test.#ComponentRender & _tenant & {
	parameter: {
		owners: [_devs]
		namespaceQuota: 5
		storageClasses: {allowed: ["standard", "fast"], default: "standard"}
		priorityClasses: allowed: ["batch"]
		runtimeClasses: {allowed: ["gvisor"], default: "gvisor"}
		ingressClasses: allowed: ["traefik"]
		gatewayClasses: allowed: ["envoy"]
		nodeSelector: pool: "payments"
		forceTenantPrefix: true
		additionalRoleBindings: [{
			clusterRole: "view"
			subjects: [{kind: "Group", name: "auditors"}, {kind: "ServiceAccount", name: "reader", namespace: "monitoring"}]
		}]
		cordoned: true
	}
	expect: output: {
		spec: {
			owners: [_devs] @exact()
			namespaceOptions: {quota: 5} @exact()
			storageClasses: {allowed: ["standard", "fast"], default: "standard"} @exact()
			priorityClasses: {allowed: ["batch"]} @exact()
			runtimeClasses: {allowed: ["gvisor"], default: "gvisor"} @exact()
			ingressOptions: {allowedClasses: {allowed: ["traefik"]} @exact()} @exact()
			gatewayOptions: {allowedClasses: {allowed: ["envoy"]} @exact()} @exact()
			nodeSelector: {pool: "payments"} @exact()
			forceTenantPrefix: true
			additionalRoleBindings: [{
				clusterRoleName: "view"
				subjects: [
					{kind: "Group", name: "auditors", apiGroup: "rbac.authorization.k8s.io"},
					{kind: "ServiceAccount", name: "reader", namespace: "monitoring"},
				] @exact()
			}] @exact()
			cordoned:        true
			preventDeletion: true
			rules?:          _|_
		} @exact()
	}
}

"refuses a ServiceAccount in a role binding with no namespace": test.#ComponentRender & _tenant & {
	parameter: {owners: [_devs], additionalRoleBindings: [{clusterRole: "view", subjects: [{kind: "ServiceAccount", name: "reader"}]}]}
	expect: error: =~"additionalRoleBindings: ServiceAccount reader needs its namespace"
}

"refuses a namespace quota below one": test.#ComponentRender & _tenant & {
	parameter: {owners: [_devs], namespaceQuota: 0}
	expect: error: =~"namespaceQuota"
}

"quotas become one rule's quotas, shared across the tenant's namespaces, names kept": test.#ComponentRender & _tenant & {
	parameter: {
		owners: [_devs]
		quotas: [
			{name: "compute", hard: {"requests.cpu": "8", "requests.memory": "16Gi", "limits.memory": "32Gi"}},
			{name: "objects", hard: pods: 50},
		]
	}
	expect: output: spec: {
		rules: [{
			quota: [
				{name: "compute", hard: {"requests.cpu": "8", "requests.memory": "16Gi", "limits.memory": "32Gi"} @exact()},
				{name: "objects", hard: {pods: 50} @exact()},
			] @exact()
			enforce?: _|_
		}] @exact()
	}
}

"refuses two quotas of one name": test.#ComponentRender & _tenant & {
	parameter: {owners: [_devs], quotas: [{name: "compute", hard: pods: 1}, {name: "compute", hard: pods: 2}]}
	expect: error: =~"quotas: compute is listed twice"
}

"registries allow only images under the given prefixes, each matched as written": test.#ComponentRender & _tenant & {
	parameter: {owners: [_devs], registries: ["ghcr.io/acme", "registry.example.com:5000/team.a"]}
	expect: output: spec: {
		rules: [{
			enforce: {
				action: "allow"
				workloads: {
					registries: [
						{exp: "^ghcr\\.io/acme([/:@]|$)"},
						{exp: "^registry\\.example\\.com:5000/team\\.a([/:@]|$)"},
					] @exact()
				}
			} @exact()
			quota?: _|_
		}] @exact()
	}
}

"raw rules follow the typed ones": test.#ComponentRender & _tenant & {
	parameter: {
		owners: [_devs]
		quotas: [{name: "compute", hard: "requests.cpu": "4"}]
		registries: ["ghcr.io/acme"]
		rules: [{enforce: services: types: ["ClusterIP"]}]
	}
	expect: output: spec: {
		rules: [
			{quota: [{name: "compute"}]},
			{enforce: action: "allow"},
			{enforce: {services: types: ["ClusterIP"]} @exact(), quota?: _|_},
		] @exact()
	}
}

_ready: {type: "Ready", status: "True", reason: "Succeeded", message: "reconciled", lastTransitionTime: "2026-12-17T12:00:00Z"}

"healthy once Capsule reports it Ready, counting namespaces against the quota": test.#ComponentStatus & _tenant & {
	parameter: {owners: [_devs, {kind: "User", name: "alice"}], namespaceQuota: 5}
	observed: output: status: {conditions: [_ready], size: 3, state: "Active", namespaces: ["payments-dev", "payments-qa", "payments-prod"]}
	expect: {
		healthy: true
		message: "Ready, 3 of 5 namespaces"
		details: {owners: "payments-devs,alice", namespaces: "3", state: "Active"}
	}
}

"healthy with no quota counts namespaces alone, and says when it is cordoned": test.#ComponentStatus & _tenant & {
	parameter: {owners: [_devs], cordoned: true}
	observed: output: status: {conditions: [_ready], size: 1, state: "Cordoned"}
	expect: {
		healthy: true
		message: "Ready, 1 namespace, cordoned"
		details: state: "Cordoned"
	}
}

"not healthy while Ready is false, with Capsule's message": test.#ComponentStatus & _tenant & {
	parameter: owners: [_devs]
	observed: output: status: {
		conditions: [{type: "Ready", status: "False", reason: "Failed", message: "storage class fast not found", lastTransitionTime: "2026-12-17T12:00:00Z"}]
		size:  0
		state: "Active"
	}
	expect: {
		healthy: false
		message: "storage class fast not found"
	}
}

"not healthy before Capsule reports on it": test.#ComponentStatus & _tenant & {
	parameter: owners: [_devs]
	observed: output: {}
	expect: {
		healthy: false
		message: "Waiting for Capsule"
	}
}
