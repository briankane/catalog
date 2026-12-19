package main

import (
	"list"
	"strconv"
	"strings"
)

// hyperspike's valkey-operator from its chart, with its CRDs from a Job (the chart keeps them in crds/, which Helm
// never upgrades), working in the namespaces listed through a Role in each. The Valkeys are the crate's components,
// in Applications of their own.
//
//   guard ◄ valkey-crds-<hash> ◄ valkey-operator ◄ valkey-in-use-guard ◄ valkey-in-use ◄ verify
//                 valkey-namespace ◄┘
//
// Disabling deletes valkey-in-use first, which an admission policy refuses while a Valkey or a ValkeyUser exists in
// those namespaces; the valkey namespace and the CRDs stay.

_topology: "deploy-valkey"

// The operator's namespace, which holds its leader lease and the in-use marker.
_namespace: "valkey-system"

_registry: [if parameter.imageRegistry != _|_ {strings.TrimSuffix(parameter.imageRegistry, "/") + "/"}, ""][0]

_everywhere: list.Contains(parameter.namespaces, "*")
_watched: [for n in parameter.namespaces if n != "*" {n}]
// The addon makes valkey, the default, itself; every other namespace is the user's.
_makesValkey: list.Contains(_watched, "valkey")

// The images each chart version's operator config names, which a mirror's registry prefixes.
_images: "0.5": {sidecar: "hyperspike/valkey-sidecar:v0.0.51", valkey: "hyperspike/valkey:9.2.1"}

// _mm is the version's major and minor, where it has them.
_mm: [if parameter.version =~ "^[0-9]+\\.[0-9]+\\." {[for x in strings.Split(parameter.version, ".")[0:2] {strconv.Atoi(x)}]}, [0, 0]][0]
_minor: "\(_mm[0]).\(_mm[1])"

// Addon templates take no errs, so a refusal is a conflict whose path is the message.
_problems: [
	if parameter.chartInstall if _mm[0] == 0 if _mm[1] > 5 {
		"valkey-operator \(parameter.version) is newer than this addon knows: it applies the CRDs of operator 0.5 only, and each 0.x minor can change them. Upgrade the addon for a later operator"
	},
	if _everywhere && len(parameter.namespaces) > 1 {
		"namespaces lists \"*\" beside other namespaces: \"*\" already means every namespace, so list it alone"
	},
	if list.Contains(_watched, _namespace) {
		"namespaces lists \(_namespace), the operator's own namespace: run Valkeys in a namespace of their own"
	},
	for i, n in _watched for j, m in _watched if i < j && n == m {
		"namespaces lists \(n) twice"
	},
]
if len(_problems) > 0 {
	_refuse: "\(_problems[0])": true & false
}

_plurals: ["valkeybackups", "valkeyglobals", "valkeys", "valkeyscheduledbackups", "valkeystreamgroups", "valkeyusers"]

_install: {
	// The addon's name, which its migrations go by; the chart's objects keep valkey-operator through fullnameOverride.
	name:      "valkey"
	namespace: _namespace
	chart: {
		source:  "valkey-operator"
		repoURL: "https://hyperspike.github.io/valkey-operator"
		version: parameter.version
		// The first release whose chart scopes the operator to namespaces with Roles alone.
		minVersion: "0.5.4"
		majors: [0]
	}
	// The chart's crds/ never install: the CRDs Job applies them on every installer.
	keepCRDs: true
	crdJob: urls: [for p in _plurals {"\(strings.TrimSuffix(parameter.crdsURL, "/"))/v\(parameter.version)/config/crd/bases/hyperspike.io_\(p).yaml"}]
	crdNames: [for p in _plurals {"\(p).hyperspike.io"}]
	// Each parameter becomes a default, so the same key in parameter.values wins.
	values: {
		fullnameOverride: *"valkey-operator" | _
		// Empty is every namespace, through the chart's ClusterRole.
		watchNamespaces: *_watched | _
		controllerManager: {
			replicas: *parameter.replicas | _
			manager: {
				// The chart's, with the operator leaving the CRDs to the Job: cluster-wide it would apply them itself.
				args: *["--metrics-bind-address=:8443", "--leader-elect", "--health-probe-bind-address=:8081", "--install-crds=false"] | _
				if parameter.resources != _|_ {resources: *parameter.resources | _}
				if _registry != "" {image: repository: *"\(_registry)hyperspike/valkey-operator" | _}
			}
			if parameter.nodeSelector != _|_ {nodeSelector: *parameter.nodeSelector | _}
			if parameter.tolerations != _|_ {tolerations: *parameter.tolerations | _}
			if parameter.imagePullSecrets != _|_ {imagePullSecrets: *[for n in parameter.imagePullSecrets {name: n}] | _}
		}
		monitoring: enabled: *parameter.monitoring | _
		if _registry != "" if _images[_minor] != _|_ {
			config: {
				exporterImage: *"\(_registry)\(_images[_minor].sidecar)" | _
				valkeyImage:   *"\(_registry)\(_images[_minor].valkey)" | _
			}
		}
	}
	// The chart's Role in valkey needs the namespace first.
	chartsAfter: [if _makesValkey {_ns.name}]
	topologies: [_topology]
	// The guard first; then the namespace, the chart and the in-use guard, in one step.
	if !_migrate.run {
		deploySteps: [for s in _migrate.guardSteps {s}, {
			name: "deploy"
			type: "deploy"
			properties: policies: [_topology, "valkey-install"]
		}]
	}
	// The verify Job then waits for the operator to run.
	ready: after: [for s in _migrate.verifySteps {s}]
}

// Valkey's pods keep the restricted profile but for the volume permissions init container, which runs as root.
_ns: {
	name: "valkey-namespace"
	type: "k8s-objects"
	properties: objects: [{
		apiVersion: "v1"
		kind:       "Namespace"
		metadata: {
			name: "valkey"
			labels: {
				"pod-security.kubernetes.io/enforce": "baseline"
				"pod-security.kubernetes.io/audit":   "restricted"
				"pod-security.kubernetes.io/warn":    "restricted"
			}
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
		let Check = [for n in _watched if n != "valkey" {n}]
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
			{apiGroups: ["apps"], resources: ["deployments"], resourceNames: ["valkey-operator-controller-manager"], verbs: ["get"]},
			{apiGroups: [""], resources: ["pods"], verbs: ["list"]},
		]
		context: {crds: _install.crdNames, deployment: "valkey-operator-controller-manager"}
	}
	deploy: [if _makesValkey {_ns.name}, for c in _install.components {c.name}, for c in _inUse {c.name}]
}

// _inUse refuses the disable while the operator has work: an admission policy over deleting its marker ConfigMap, a
// policy per kind with every object of that kind as a parameter, so it fails once per object found and passes when
// there are none. A binding reads one namespace, so there is one per namespace and kind, and none for an operator
// working in every namespace. KubeVela deletes the marker first, and nothing it depends on until the marker is gone.
_marker: "valkey-in-use"
_guarded: [{kind: "Valkey", plural: "valkeys"}, {kind: "ValkeyUser", plural: "valkeyusers"}]
// Why goes inside a CEL string in single quotes, so it holds none itself.
let Why = "the valkey addon runs the operator that manages it, and only the operator finalizes it. Delete the Valkey components first, then disable again"
_inUse: [if parameter.chartInstall if !_everywhere {
	name: "\(_marker)-guard"
	type: "k8s-objects"
	dependsOn: [for c in _install.components {c.name}]
	properties: objects: [
		for g in _guarded {
			apiVersion: "admissionregistration.k8s.io/v1"
			kind:       "ValidatingAdmissionPolicy"
			metadata: name: "\(_marker)-\(g.plural)"
			spec: {
				failurePolicy: "Fail"
				paramKind: {apiVersion: "hyperspike.io/v1", kind: g.kind}
				matchConstraints: resourceRules: [{
					apiGroups: [""]
					apiVersions: ["v1"]
					resources: ["configmaps"]
					operations: ["DELETE"]
					resourceNames: [_marker]
				}]
				validations: [{
					expression:        "false"
					messageExpression: "'\(g.kind) ' + params.metadata.namespace + '/' + params.metadata.name + ' exists: \(Why)'"
				}]
			}
		},
		for g in _guarded for ns in _watched {
			apiVersion: "admissionregistration.k8s.io/v1"
			kind:       "ValidatingAdmissionPolicyBinding"
			metadata: name: "\(_marker)-\(g.plural)-\(ns)"
			spec: {
				policyName: "\(_marker)-\(g.plural)"
				validationActions: ["Deny"]
				paramRef: {namespace: ns, selector: {}, parameterNotFoundAction: "Allow"}
				matchResources: namespaceSelector: matchLabels: "kubernetes.io/metadata.name": _namespace
			}
		},
	]
}, if parameter.chartInstall {
	name: _marker
	type: "k8s-objects"
	dependsOn: [if !_everywhere {"\(_marker)-guard"}, for c in _install.components {c.name}]
	properties: objects: [{
		apiVersion: "v1"
		kind:       "ConfigMap"
		metadata: {name: _marker, namespace: _namespace}
		data: reason: "Deleting this ConfigMap is refused while a Valkey or a ValkeyUser exists in the namespaces valkey-operator works in: the valkey addon's disable deletes it before the operator"
	}]
}]

output: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	spec: {
		components: [
			if parameter.chartInstall if _makesValkey {_ns},
			for c in _install.components {c},
			for c in _inUse {c},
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
				name: "valkey-install"
				properties: selector: [if _makesValkey {_ns.name}, for c in _install.components {c.name}, for c in _inUse {c.name}]
			},
			if parameter.chartInstall {
				// The marker goes first, and nothing it depends on until it has. The valkey namespace stays, with the
				// Secrets teams and the operator made in it.
				type: "garbage-collect"
				name: "valkey-keep"
				properties: {
					order: "dependency"
					rules: [{
						selector: {componentNames: [_ns.name], resourceTypes: ["Namespace"]}
						strategy: "never"
					}]
				}
			},
			if parameter.chartInstall if _makesValkey {
				// What an earlier disable kept is owned by no Application, and KubeVela applies over such an object only
				// when told to.
				type: "take-over"
				name: "valkey-namespace-take-over"
				properties: rules: [{selector: {componentNames: [_ns.name], resourceTypes: ["Namespace"]}}]
			},
		]
	}
}
