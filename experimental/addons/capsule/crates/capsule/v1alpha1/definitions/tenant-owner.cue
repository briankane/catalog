"tenant-owner": {
	type:        "component"
	alias:       "Capsule Tenant Owner"
	description: "A Capsule TenantOwner: one user, group or ServiceAccount made an owner of every tenant whose ownerLabels match its labels, such as a CI ServiceAccount deploying for several teams."
	attributes: {
		workload: {
			definition: {
				apiVersion: "capsule.clastix.io/v1beta2"
				kind:       "TenantOwner"
			}
			type: "tenantowners.capsule.clastix.io"
		}
		status: {
			healthPolicy: #"""
				isHealth: len([for c in *context.output.status.conditions | [] if c.type == "Ready" if c.status == "True" {c}]) > 0
				"""#
			customStatus: #"""
				import "strings"

				$ready: [for c in *context.output.status.conditions | [] if c.type == "Ready" {c}]
				$tenants: *context.output.status.tenants | []
				message: [
					if len($ready) > 0 if $ready[0].status == "True" if len($tenants) > 0 {"Owns \(strings.Join($tenants, ", "))"},
					if len($ready) > 0 if $ready[0].status == "True" {"Owns no tenant yet: no tenant selects its labels"},
					if len($ready) > 0 {*$ready[0].message | $ready[0].reason},
					"Waiting for Capsule",
				][0]
				"""#
			details: #"""
				import "strings"

				tenants: strings.Join(*context.output.status.tenants | [], ",")
				"""#
		}
	}
}

template: {
	errs: [if len(parameter.labels) == 0 {"labels: give at least one, for a tenant's ownerLabels to select the owner by"}]

	output: {
		apiVersion: "capsule.clastix.io/v1beta2"
		kind:       "TenantOwner"
		metadata: {
			name:   context.name
			labels: parameter.labels
		}
		spec: {
			kind:      parameter.kind
			name:      parameter.name
			aggregate: parameter.aggregate
			if parameter.clusterRoles != _|_ {clusterRoles: parameter.clusterRoles}
		}
	}

	parameter: {
		// +usage=User, Group or ServiceAccount
		// +ui:label=Kind
		kind: *"Group" | "User" | "ServiceAccount"
		// +usage=Name of the user, group or ServiceAccount, as Kubernetes authenticates it. Write a ServiceAccount as system:serviceaccount:namespace:name
		// +ui:label=Name
		// +ui:placeholder=payments-leads
		name: =~"[^\\s]"
		// +usage=Labels a tenant's ownerLabels select it by. A tenant takes it as an owner when it carries all of the tenant's
		// +ui:label=Labels
		labels: [string]: string
		// +usage=Cluster roles the owner gets in each of its tenants' namespaces. Default: Capsule's, admin and capsule-namespace-deleter
		// +ui:label=Cluster Roles
		// +ui:advanced
		clusterRoles?: [...string]
		// +usage=Make the owner a Capsule user too, without listing it in the addon's users. Off, an owner Capsule doesn't count as a user can't create namespaces
		// +ui:label=Capsule User
		// +ui:advanced
		aggregate: *true | bool
	}
}
