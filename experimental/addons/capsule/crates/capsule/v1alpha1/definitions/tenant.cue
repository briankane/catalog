import (
	"list"
	"regexp"
)

tenant: {
	type:        "component"
	alias:       "Capsule Tenant"
	description: "A Capsule Tenant: namespaces its owners create themselves, held to the tenant's namespace count, quotas, classes and registries. Removing the component deletes the Tenant and every namespace in it, unless preventDeletion is on."
	attributes: {
		workload: {
			definition: {
				apiVersion: "capsule.clastix.io/v1beta2"
				kind:       "Tenant"
			}
			type: "tenants.capsule.clastix.io"
		}
		status: {
			healthPolicy: #"""
				isHealth: len([for c in *context.output.status.conditions | [] if c.type == "Ready" if c.status == "True" {c}]) > 0
				"""#
			customStatus: #"""
				$s: *context.output.status | {}
				$ready: [for c in *$s.conditions | [] if c.type == "Ready" {c}]
				$size: *$s.size | 0
				$quota: *context.output.spec.namespaceOptions.quota | 0
				$count: [
					if $quota > 0 {"\($size) of \($quota) namespaces"},
					if $size == 1 {"1 namespace"},
					"\($size) namespaces",
				][0]
				$cordoned: [if (*$s.state | "") == "Cordoned" {", cordoned"}, ""][0]
				message: [
					if len($ready) > 0 if $ready[0].status == "True" {"Ready, \($count)\($cordoned)"},
					if len($ready) > 0 {*$ready[0].message | $ready[0].reason},
					"Waiting for Capsule",
				][0]
				"""#
			details: #"""
				import "strings"

				$owners: *context.output.status.owners | *context.output.spec.owners | []
				owners: strings.Join([for o in $owners {o.name}], ",")
				namespaces: "\(*context.output.status.size | 0)"
				state: *context.output.status.state | "Active"
				"""#
		}
	}
}

template: {
	let SA = "^system:serviceaccount:[a-z0-9]([-a-z0-9]*[a-z0-9])?:[a-z0-9]([-a-z0-9.]*[a-z0-9])?$"

	_owners: [if parameter.owners != _|_ for o in parameter.owners {o}]
	errs: [
		if len(_owners) == 0 if parameter.ownerLabels == _|_ {
			"owners: name at least one owner, or ownerLabels to take them from TenantOwners"
		},
		for o in _owners if o.kind == "ServiceAccount" if o.name !~ SA {
			"owners: ServiceAccount \(o.name) is written system:serviceaccount:<namespace>:<name>"
		},
		if parameter.quotas != _|_ for i, q in parameter.quotas if list.Contains([for x in list.Slice(parameter.quotas, 0, i) {x.name}], q.name) {
			"quotas: \(q.name) is listed twice"
		},
		if parameter.additionalRoleBindings != _|_ for b in parameter.additionalRoleBindings for s in b.subjects if s.kind == "ServiceAccount" if s.namespace == _|_ {
			"additionalRoleBindings: ServiceAccount \(s.name) needs its namespace"
		},
	]

	// Classes Capsule lets the tenant's namespaces use, with the one it sets where none is given.
	#Classes: {
		allowed: [...string]
		default?: string
	}

	output: {
		apiVersion: "capsule.clastix.io/v1beta2"
		kind:       "Tenant"
		metadata: name: context.name
		spec: {
			if len(_owners) > 0 {
				owners: [for o in _owners {
					kind: o.kind
					name: o.name
					if o.clusterRoles != _|_ {clusterRoles: o.clusterRoles}
				}]
			}
			if parameter.ownerLabels != _|_ {
				permissions: matchOwners: [{matchLabels: parameter.ownerLabels}]
			}
			if parameter.namespaceQuota != _|_ {
				namespaceOptions: quota: parameter.namespaceQuota
			}
			for f in ["storageClasses", "priorityClasses", "runtimeClasses"] if parameter[f] != _|_ {
				"\(f)": #Classes & parameter[f]
			}
			if parameter.ingressClasses != _|_ {
				ingressOptions: allowedClasses: allowed: parameter.ingressClasses.allowed
			}
			if parameter.gatewayClasses != _|_ {
				gatewayOptions: allowedClasses: allowed: parameter.gatewayClasses.allowed
			}
			if parameter.nodeSelector != _|_ {nodeSelector: parameter.nodeSelector}
			if parameter.forceTenantPrefix != _|_ {forceTenantPrefix: parameter.forceTenantPrefix}
			if parameter.additionalRoleBindings != _|_ {
				additionalRoleBindings: [for b in parameter.additionalRoleBindings {
					clusterRoleName: b.clusterRole
					subjects: [for s in b.subjects {
						kind: s.kind
						name: s.name
						if s.kind != "ServiceAccount" {apiGroup: "rbac.authorization.k8s.io"}
						if s.kind == "ServiceAccount" {namespace: s.namespace}
					}]
				}]
			}
			let Rules = [
				if parameter.quotas != _|_ {
					quota: [for q in parameter.quotas {name: q.name, hard: q.hard}]
				},
				// An allow rule refuses every image it doesn't match. Capsule compares a regex with the image as the
				// pod spec writes it, so each prefix matches itself followed by a path, a tag or a digest.
				if parameter.registries != _|_ {
					enforce: {
						action: "allow"
						workloads: registries: [for r in parameter.registries {exp: "^\(regexp.QuoteMeta(r))([/:@]|$)"}]
					}
				},
				if parameter.rules != _|_ for r in parameter.rules {r},
			]
			if len(Rules) > 0 {rules: Rules}
			cordoned:        parameter.cordoned
			preventDeletion: parameter.preventDeletion
		}
	}

	parameter: {
		// +usage=Who owns the tenant: each may create namespaces in it and gets its cluster roles in each one. Write a ServiceAccount as system:serviceaccount:namespace:name. An owner must also be a Capsule user, as the addon's users parameter lists them, unless it comes from a TenantOwner
		// +ui:label=Owners
		// +ui:rowKey=name
		// +ui:itemLabel=name
		owners?: [...{
			// +usage=User, Group or ServiceAccount
			// +ui:label=Kind
			kind: *"Group" | "User" | "ServiceAccount"
			// +usage=Name of the user, group or ServiceAccount, as Kubernetes authenticates it
			// +ui:label=Name
			// +ui:placeholder=payments-devs
			name: =~"[^\\s]"
			// +usage=Cluster roles the owner gets in each of the tenant's namespaces. Default: Capsule's, admin and capsule-namespace-deleter
			// +ui:label=Cluster Roles
			// +ui:advanced
			clusterRoles?: [...string]
		}]
		// +usage=Take more owners from the TenantOwners carrying all of these labels, as the capsule/v1alpha1/tenant-owner component writes them
		// +ui:label=TenantOwner Labels
		// +ui:advanced
		ownerLabels?: [string]: string
		// +usage=The most namespaces the tenant may have. Leave empty for no limit
		// +ui:label=Namespace Quota
		namespaceQuota?: int & >=1
		// +usage=Resource quotas over all of the tenant's namespaces together, each by name with the hard limits of a Kubernetes ResourceQuota, such as requests.cpu: 8 or pods: 50
		// +ui:label=Quotas
		// +ui:rowKey=name
		// +ui:itemLabel=name
		quotas?: [...{
			// +usage=Name of the quota, unique in the tenant
			// +ui:label=Name
			// +ui:placeholder=compute
			name: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
			// +usage=Hard limits by resource name, as a ResourceQuota writes them
			// +ui:label=Hard Limits
			hard: [string]: string | number
		}]
		// +usage=Storage classes the tenant's PersistentVolumeClaims may use, and the one set where a claim names none
		// +ui:label=Storage Classes
		storageClasses?: {
			// +usage=Storage classes allowed
			// +ui:label=Allowed
			allowed: [...string]
			// +usage=Storage class set on a claim that names none
			// +ui:label=Default
			default?: string
		}
		// +usage=Priority classes the tenant's pods may use, and the one set where a pod names none
		// +ui:label=Priority Classes
		// +ui:advanced
		priorityClasses?: {
			// +usage=Priority classes allowed
			// +ui:label=Allowed
			allowed: [...string]
			// +usage=Priority class set on a pod that names none
			// +ui:label=Default
			default?: string
		}
		// +usage=Runtime classes the tenant's pods may use, and the one set where a pod names none
		// +ui:label=Runtime Classes
		// +ui:advanced
		runtimeClasses?: {
			// +usage=Runtime classes allowed
			// +ui:label=Allowed
			allowed: [...string]
			// +usage=Runtime class set on a pod that names none
			// +ui:label=Default
			default?: string
		}
		// +usage=Ingress classes the tenant's Ingresses may use
		// +ui:label=Ingress Classes
		ingressClasses?: {
			// +usage=Ingress classes allowed
			// +ui:label=Allowed
			allowed: [...string]
		}
		// +usage=Gateway classes the tenant's Gateways may use
		// +ui:label=Gateway Classes
		// +ui:advanced
		gatewayClasses?: {
			// +usage=Gateway classes allowed
			// +ui:label=Allowed
			allowed: [...string]
		}
		// +usage=Registries the tenant's pods may pull from, each a prefix of the image such as ghcr.io/acme; every other image is refused. An image written without a registry, such as nginx, matches none, so allow docker.io/library and write images in full. Leave empty to allow any
		// +ui:label=Registries
		// +ui:placeholder=ghcr.io/acme
		registries?: [...=~"^[^\\s]+$"]
		// +usage=Node labels every pod in the tenant's namespaces is scheduled by
		// +ui:label=Node Selector
		// +ui:advanced
		nodeSelector?: [string]: string
		// +usage=Make every namespace's name start with the tenant's name and a dash, such as payments-dev, overriding the addon's forceTenantPrefix. Leave empty to follow the addon
		// +ui:label=Force Tenant Prefix
		// +ui:advanced
		forceTenantPrefix?: bool
		// +usage=More role bindings Capsule makes in each of the tenant's namespaces, such as view for an auditors group
		// +ui:label=Additional Role Bindings
		// +ui:advanced
		// +ui:itemLabel=clusterRole
		additionalRoleBindings?: [...{
			// +usage=Cluster role to bind
			// +ui:label=Cluster Role
			clusterRole: string
			// +usage=Who it is bound to
			// +ui:label=Subjects
			// +ui:rowKey=name
			subjects: [...{
				// +usage=User, Group or ServiceAccount
				// +ui:label=Kind
				kind: *"Group" | "User" | "ServiceAccount"
				// +usage=Name of the user, group or ServiceAccount
				// +ui:label=Name
				name: string
				// +usage=Namespace of a ServiceAccount
				// +ui:label=Namespace
				namespace?: string
			}]
		}]
		// +usage=Stop changes in the tenant's namespaces: while cordoned, Capsule refuses creating, updating and deleting objects in them
		// +ui:label=Cordoned
		cordoned: *false | bool
		// +usage=Refuse deleting the Tenant. On by default, since deleting a Tenant deletes every namespace in it and everything they hold. While it is on, removing the component or deleting its Application leaves the Tenant in place and the deletion keeps failing: set it false first, apply, then remove the component
		// +ui:label=Prevent Deletion
		preventDeletion: *true | bool
		// +usage=More Capsule rules, written as the Tenant's spec.rules takes them, after those the fields above make. Capsule marks the rules API as not final, so they may need changes on a Capsule upgrade
		// +ui:label=Rules
		// +ui:advanced
		// +ui:type=YAML
		rules?: [...{...}]
	}
}
