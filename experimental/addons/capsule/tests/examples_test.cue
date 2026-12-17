// Each case renders the YAML its docs page shows, character for character: change the two together.

import (
	"encoding/yaml"
	"strings"
	"vela/test"
)

_guidePage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: tenants
	  namespace: platform
	spec:
	  components:
	    - name: payments
	      type: capsule/v1alpha1/tenant
	      properties:
	        owners:
	          - kind: User
	            name: alice
	        namespaceQuota: 3
	        quotas:
	          - name: compute
	            hard:
	              requests.cpu: "8"
	              requests.memory: 16Gi
	              persistentvolumeclaims: "10"
	        storageClasses:
	          allowed: [standard]
	          default: standard
	        registries: [docker.io/library, ghcr.io/acme]
	"""#)

_tenantPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: tenants
	  namespace: platform
	spec:
	  components:
	    - name: payments
	      type: capsule/v1alpha1/tenant
	      properties:
	        owners:
	          - kind: User
	            name: alice
	        ownerLabels:
	          team: payments
	        namespaceQuota: 3
	        quotas:
	          - name: compute
	            hard:
	              requests.cpu: "8"
	              requests.memory: 16Gi
	        storageClasses:
	          allowed: [standard]
	          default: standard
	        registries: [docker.io/library, ghcr.io/acme]
	        additionalRoleBindings:
	          - clusterRole: view
	            subjects:
	              - kind: Group
	                name: auditors
	"""#)

_namespacePage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: payments-namespaces
	  namespace: payments-apps
	spec:
	  components:
	    - name: payments-dev
	      type: capsule/v1alpha1/namespace
	      properties:
	        tenant: payments
	        labels:
	          stage: dev
	"""#)

_tenantOwnerPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: tenant-owners
	  namespace: platform
	spec:
	  components:
	    - name: payments-oncall
	      type: capsule/v1alpha1/tenant-owner
	      properties:
	        kind: Group
	        name: payments-oncall
	        labels:
	          team: payments
	"""#)

_comp: {
	_page:      _
	_i:         *0 | int
	_c:         _page.spec.components[_i]
	definition: "../crates/capsule/v1alpha1/definitions/" + strings.TrimPrefix(_c.type, "capsule/v1alpha1/")
	context: {name: _c.name, namespace: _page.metadata.namespace}
	parameter: _c.properties
}

"guide: the payments tenant, three namespaces, one quota, one class, two registries": test.#ComponentRender & _comp & {
	_page: _guidePage
	expect: output: {
		kind: "Tenant"
		metadata: name: "payments"
		spec: {
			owners: [{kind: "User", name: "alice"}]
			namespaceOptions: quota: 3
			storageClasses: {matchExpressions?: _, default: "standard"}
			preventDeletion: true
			rules: [{quota: [{name: "compute", hard: {"requests.cpu": "8", "requests.memory": "16Gi", persistentvolumeclaims: "10"}}]}, {enforce: {action: "allow", workloads: registries: [{exp: "^docker\\.io/library([/:@]|$)"}, {exp: "^ghcr\\.io/acme([/:@]|$)"}]}}]
		}
	}
}

"tenant page: owners by name and by label, and an auditors binding": test.#ComponentRender & _comp & {
	_page: _tenantPage
	expect: output: spec: {
		owners: [{kind: "User", name: "alice"}]
		permissions: matchOwners: [{matchLabels: team: "payments"}]
		additionalRoleBindings: [{clusterRoleName: "view", subjects: [{kind: "Group", name: "auditors", apiGroup: "rbac.authorization.k8s.io"}]}]
	}
}

"namespace page: payments-dev in payments, labelled dev": test.#ComponentRender & _comp & {
	_page: _namespacePage
	expect: output: {
		kind: "Namespace"
		metadata: {name: "payments-dev", labels: {"capsule.clastix.io/tenant": "payments", stage: "dev"}}
	}
}

"tenant-owner page: the on-call group, labelled for payments": test.#ComponentRender & _comp & {
	_page: _tenantOwnerPage
	expect: output: {
		kind: "TenantOwner"
		metadata: {name: "payments-oncall", labels: team: "payments"}
		spec: {kind: "Group", name: "payments-oncall", aggregate: true}
	}
}
