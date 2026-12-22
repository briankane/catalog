package main

import (
	"list"
	"strconv"
	"strings"
)

// The Percona Operator for MySQL from its chart, with its CRDs from a Job (the chart keeps them in crds/, which Helm
// never upgrades), working in the namespaces listed through a Role in each. The MySQL clusters are the crate's
// components, in Applications of their own.
//
//   guard ◄ mysql-crds-<hash>     ◄─┐
//           mysql-system-namespace ◄─ mysql-rbac ◄ mysql ◄─┐
//           mysql-namespace        ◄─┘        mysql-policies ◄ mysql-in-use ◄ verify
//
// Disabling deletes mysql-in-use first, which an admission policy refuses while a MySQL cluster exists in those
// namespaces; the mysql namespace and the CRDs stay.

_topology: "deploy-mysql"

// The operator's namespace, which holds its leader lease and the in-use marker.
_namespace: "mysql-system"

// The name the chart gives the operator's Deployment and ServiceAccount, and _rbac its Roles.
_operator: "mysql-operator"

_registry: [if parameter.imageRegistry != _|_ {strings.TrimSuffix(parameter.imageRegistry, "/") + "/"}, ""][0]

_everywhere: list.Contains(parameter.namespaces, "*")
_watched: [for n in parameter.namespaces if n != "*" {n}]
// The addon makes mysql, the default, itself; every other namespace is the user's.
_makesMySQL: list.Contains(_watched, "mysql")

// _mm is the version's major and minor, where it has them.
_mm: [if parameter.version =~ "^[0-9]+\\.[0-9]+\\." {[for x in strings.Split(parameter.version, ".")[0:2] {strconv.Atoi(x)}]}, [0, 0]][0]

// Addon templates take no errs, so a refusal is a conflict whose path is the message.
_problems: [
	if parameter.chartInstall if _mm[0] == 1 if _mm[1] > 3 {
		"operator \(parameter.version) is newer than this addon knows: it carries the access and images of operator 1.3 only. Upgrade the addon for a later operator"
	},
	if _everywhere && len(parameter.namespaces) > 1 {
		"namespaces lists \"*\" beside other namespaces: \"*\" already means every namespace, so list it alone"
	},
	if list.Contains(_watched, _namespace) {
		"namespaces lists \(_namespace), the operator's own namespace: run MySQL in a namespace of its own"
	},
	for i, n in _watched for j, m in _watched if i < j && n == m {
		"namespaces lists \(n) twice"
	},
	if parameter.highAvailability if parameter.replicas < 2 {
		"highAvailability keeps one operator up through node drains, so it needs replicas of 2 or more"
	},
]
if len(_problems) > 0 {
	_refuse: "\(_problems[0])": true & false
}

_plurals: ["perconaservermysqlbackups", "perconaservermysqlclustersets", "perconaservermysqlrestores", "perconaservermysqls"]

_install: {
	name:      "mysql"
	namespace: "mysql-system"
	chart: {
		source:  "ps-operator"
		repoURL: "https://percona.github.io/percona-helm-charts"
		version: parameter.version
		// The first release that makes an application's users from the cluster's spec.
		minVersion: "1.3.0"
		majors: [1]
	}
	// The chart's crds/ never install: the CRDs Job applies them on every installer.
	keepCRDs: true
	crdJob: urls: ["\(strings.TrimSuffix(parameter.crdsURL, "/"))/v\(parameter.version)/deploy/crd.yaml"]
	crdNames: [for p in _plurals {"\(p).ps.percona.com"}]
	// Each parameter becomes a default, so the same key in parameter.values wins.
	values: {
		fullnameOverride: *_operator | _
		replicaCount:     *parameter.replicas | _
		// Any watchNamespace turns the chart's Role into a ClusterRole, so _rbac makes the Roles.
		watchAllNamespaces: *_everywhere | _
		rbac: create: *_everywhere | _
		if !_everywhere {watchNamespace: *strings.Join(_watched, ",") | _}
		disableTelemetry: *!parameter.telemetry | _
		if _registry != "" {image: repository: *"\(_registry)percona/percona-server-mysql-operator" | _}
		if parameter.imagePullSecrets != _|_ {imagePullSecrets: *[for n in parameter.imagePullSecrets {name: n}] | _}
		if parameter.resources != _|_ {resources: *parameter.resources | _}
		if parameter.nodeSelector != _|_ {nodeSelector: *parameter.nodeSelector | _}
		if parameter.tolerations != _|_ {tolerations: *parameter.tolerations | _}
		if parameter.affinity != _|_ {affinity: *parameter.affinity | _}
	}
	// The operator exits without its Roles, which need their namespaces.
	chartsAfter: [if !_everywhere {_rbac.name}, if _everywhere {_systemNS.name}]
	topologies: [_topology]
	// The guard first; then the namespaces, the access, the chart and the in-use guard, in one step.
	if !_migrate.run {
		deploySteps: [for s in _migrate.guardSteps {s}, {
			name: "deploy"
			type: "deploy"
			properties: policies: [_topology, "mysql-deploy"]
		}]
	}
	// The verify Job then waits for the operator to run.
	ready: after: [for s in _migrate.verifySteps {s}]
}

_systemNS: {
	name: "mysql-system-namespace"
	type: "k8s-objects"
	properties: objects: [{
		apiVersion: "v1"
		kind:       "Namespace"
		metadata: {
			name: _namespace
			labels: "pod-security.kubernetes.io/enforce": "baseline"
		}
	}]
}

// The operator sets no security context on MySQL's containers, which baseline admits and restricted doesn't.
_ns: {
	name: "mysql-namespace"
	type: "k8s-objects"
	properties: objects: [{
		apiVersion: "v1"
		kind:       "Namespace"
		metadata: {
			name: "mysql"
			labels: {
				"pod-security.kubernetes.io/enforce": "baseline"
				"pod-security.kubernetes.io/audit":   "restricted"
				"pod-security.kubernetes.io/warn":    "restricted"
			}
		}
	}]
}

// _rbac is the chart's rules as a Role in each namespace the operator works in, and in its own: leader election, and
// the reads its cache makes there for every kind it handles, but no writes to them.
_rbac: {
	name: "mysql-rbac"
	type: "k8s-objects"
	dependsOn: [_systemNS.name, if _makesMySQL {_ns.name}]
	properties: objects: [for r in [{namespace: _namespace, rules: #OperatorAccess.own}, for n in _watched {namespace: n, rules: #OperatorAccess.watched}] for o in [{
		apiVersion: "rbac.authorization.k8s.io/v1"
		kind:       "Role"
		metadata: {name: _operator, "namespace": r.namespace}
		"rules": r.rules
	}, {
		apiVersion: "rbac.authorization.k8s.io/v1"
		kind:       "RoleBinding"
		metadata: {name: _operator, "namespace": r.namespace}
		roleRef: {apiGroup: "rbac.authorization.k8s.io", kind: "Role", name: _operator}
		subjects: [{kind: "ServiceAccount", name: _operator, "namespace": _namespace}]
	}] {o}]
}

// _pdb keeps one operator through node drains, which the chart has no budget for.
_pdb: {
	name: "mysql-operator-pdb"
	type: "k8s-objects"
	dependsOn: [_systemNS.name]
	properties: objects: [{
		apiVersion: "policy/v1"
		kind:       "PodDisruptionBudget"
		metadata: {name: _operator, namespace: _namespace}
		spec: {
			minAvailable: 1
			selector: matchLabels: "app.kubernetes.io/name": "ps-operator"
		}
	}]
}

_migrate: {
	topology: _topology
	// No earlier version of this addon exists, so no upgrade migrates anything.
	from: major: 0
	access: []
	// existing-install lists Deployments in every namespace, for an operator under any name; namespaces-exist reads
	// each listed namespace the addon doesn't make, by name.
	guard: {
		let Check = [for n in _watched if n != "mysql" {n}]
		access: [
			{apiGroups: ["apps"], resources: ["deployments"], verbs: ["list"]},
			if len(Check) > 0 {{apiGroups: [""], resources: ["namespaces"], resourceNames: Check, verbs: ["get"]}},
		]
		context: {
			namespaces: Check
			// The release the install takes over in place, which the guard lets be.
			release: [if parameter.releaseName != _|_ {parameter.releaseName}, _install.name][0]
		}
	}
	// operator-ready reads the CRDs and the operator's Deployment by name, and lists its pods.
	verify: {
		access: [
			{apiGroups: ["apiextensions.k8s.io"], resources: ["customresourcedefinitions"], resourceNames: _install.crdNames, verbs: ["get"]},
			{apiGroups: ["apps"], resources: ["deployments"], resourceNames: [_operator], verbs: ["get"]},
			{apiGroups: [""], resources: ["pods"], verbs: ["list"]},
		]
		context: {crds: _install.crdNames, deployment: _operator}
	}
	deploy: _deployed
}

// _policies are the addon's admission policies: deletion protection, wherever its definitions are, and the in-use
// guard, where the addon runs the operator. A binding reads one namespace, so an operator working in every namespace
// has no in-use guard.
_policies: {
	name: "mysql-policies"
	type: "k8s-objects"
	properties: objects: [
		for o in #DeletionProtection.out {o},
		if parameter.chartInstall if !_everywhere for o in (#InUse & {marker: _marker.name, namespace: _namespace, namespaces: _watched}).out {o},
	]
	if parameter.chartInstall {dependsOn: [for c in _install.components {c.name}]}
}

// _marker is what the in-use guard keeps. KubeVela deletes it first, and nothing it depends on until it is gone.
_marker: {
	name: "mysql-in-use"
	type: "k8s-objects"
	dependsOn: [_policies.name, for c in _install.components {c.name}]
	properties: objects: [{
		apiVersion: "v1"
		kind:       "ConfigMap"
		metadata: {name: _marker.name, namespace: _namespace}
		data: reason: "Deleting this ConfigMap is refused while a PerconaServerMySQL exists in the namespaces the operator works in: the mysql addon's disable deletes it before the operator"
	}]
}

_components: [
	if parameter.chartInstall {_systemNS},
	if parameter.chartInstall if _makesMySQL {_ns},
	if parameter.chartInstall if !_everywhere {_rbac},
	if parameter.chartInstall if parameter.highAvailability {_pdb},
	for c in _install.components {c},
	_policies,
	if parameter.chartInstall {_marker},
]
_deployed: [for c in _components {c.name}]

output: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	spec: {
		components: [
			for c in _components {c},
			for c in _migrate.components {c},
		]
		policies: [
			for p in _install.policies {p},
			for p in _migrate.policies {p},
			{
				type: "topology"
				name: _topology
				properties: clusters: [if parameter.clusters != _|_ {parameter.clusters}, ["local"]][0]
			},
			if parameter.chartInstall {
				type: "override"
				name: "mysql-deploy"
				properties: selector: _deployed
			},
			if parameter.chartInstall {
				// The marker goes first, and nothing it depends on until it has. The mysql namespace stays, with the
				// volumes and Secrets of the clusters that ran in it.
				type: "garbage-collect"
				name: "mysql-keep"
				properties: {
					order: "dependency"
					rules: [{
						selector: {componentNames: [_ns.name], resourceTypes: ["Namespace"]}
						strategy: "never"
					}]
				}
			},
			if parameter.chartInstall {
				// What an earlier disable or a plain helm install left is owned by no Application, and KubeVela applies
				// over such an object only when told to.
				type: "take-over"
				name: "mysql-namespace-take-over"
				properties: rules: [{selector: {componentNames: [_systemNS.name, _ns.name], resourceTypes: ["Namespace"]}}]
			},
		]
	}
}
