package main

import (
	"encoding/json"
	"regexp"
	"strings"
	"time"
)

// Karmada's operator and one control plane on the hub, registered with KubeVela as a cluster of its own. Members join
// it in pull mode through the crate's member component, each let in by a member-grant here; the registrar does the
// joining, and keeps the guardrails in the control plane.
//
//   guard ◄ karmada-namespace ◄ karmada-operator-crds ◄ karmada-operator ◄ karmada ◄ karmada-registrar
//        ◄ karmada-in-use-guard ◄ karmada-in-use, then verify (the control plane ready and registered)
//
// Disabling deletes karmada-in-use first, which an admission policy refuses while any member-grant exists.

_topology: "deploy-karmada"
_namespace: "karmada-system"
let N = parameter.controlPlane.name
let CP = parameter.controlPlane
_cp: CP.enabled && parameter.chartInstall

_registry: [if parameter.imageRegistry != _|_ {strings.TrimSuffix(parameter.imageRegistry, "/")}, ""][0]

// The karmada-operator chart of each minor: the chart index has no patch releases, and images move to the patch by tag.
_chartFor: {"17": "v1.17.4", "18": "v1.18.1", "19": "v1.19.0"}
_minor: [if parameter.version =~ "^1\\.[0-9]+\\." {regexp.FindSubmatch("^1\\.([0-9]+)\\.", parameter.version)[1]}, ""][0]

// _ttl parses a TTL parameter into seconds, 0 when it doesn't parse.
#TTL: {
	in: string
	out: [if in =~ "^[0-9]+(m|h)$" {div(time.ParseDuration(in), 1000000000)}, 0][0]
}
_agentTTL: (#TTL & {in: parameter.agentCertificateTTL}).out
_kubevelaTTL: (#TTL & {in: parameter.kubevelaTokenTTL}).out

// Addon templates take no errs, so a refusal is a conflict whose path is the message.
_problems: [
	if _chartFor[_minor] == _|_ {
		"version \(parameter.version) is not a Karmada 1.17, 1.18 or 1.19 release: this addon installs those. Karmada 1.20 comes with a new version of this addon"
	},
	if _agentTTL < 600 || _agentTTL > 720*3600 {
		"agentCertificateTTL \(parameter.agentCertificateTTL) is outside 10m to 720h"
	},
	if _kubevelaTTL < 600 || _kubevelaTTL > 24*3600 {
		"kubevelaTokenTTL \(parameter.kubevelaTokenTTL) is outside 10m to 24h"
	},
	if CP.expose.type != "ClusterIP" && CP.expose.host == _|_ {
		"controlPlane.expose.type \(CP.expose.type) needs controlPlane.expose.host, the name or address members reach the API server at, which its certificate then names"
	},
	if parameter.propagateApplications && !CP.enabled {
		"propagateApplications needs the addon's control plane: controlPlane.enabled is false"
	},
]
if len(_problems) > 0 {
	_refuse: "\(_problems[0])": true & false
}

let Tolerations = [if parameter.tolerations != _|_ {parameter.tolerations}, []][0]

_install: {
	name:      "karmada-operator"
	namespace: _namespace
	crdNames: ["karmadas.operator.karmada.io"]
	chart: {
		source:  "karmada-operator"
		repoURL: "https://raw.githubusercontent.com/karmada-io/karmada/master/charts"
		version: [if _chartFor[_minor] != _|_ {_chartFor[_minor]}, "v1.19.0"][0]
	}
	// The chart puts its 1 MB CRD in templates/, which Helm keeps in its release Secret; the Job applies the release's.
	crdJob: urls: ["https://raw.githubusercontent.com/karmada-io/karmada/v\(parameter.version)/operator/config/crds/operator.karmada.io_karmadas.yaml"]
	chartsAfter: [_ns.name]
	values: {
		installCRDs: false
		operator: {
			image: tag: *"v\(parameter.version)" | _
			if _registry != "" {image: registry: *_registry | _}
			if parameter.resources != _|_ {resources: *parameter.resources | _}
			if parameter.nodeSelector != _|_ {nodeSelector: *parameter.nodeSelector | _}
			if parameter.tolerations != _|_ {tolerations: *parameter.tolerations | _}
			if parameter.priorityClassName != _|_ {priorityClassName: *parameter.priorityClassName | _}
		}
		if parameter.imagePullSecrets != _|_ {global: imagePullSecrets: *parameter.imagePullSecrets | _}
	}
	topologies: [_topology]
	if !_migrate.run {
		deploySteps: [for s in _migrate.guardSteps {s}, {
			name: "deploy"
			type: "deploy"
			properties: policies: [_topology, "karmada-install"]
		}]
	}
	// The verify Job then waits for the control plane to be ready and registered with KubeVela.
	ready: after: [for s in _migrate.verifySteps {s}]
}

// The control plane's namespace, kept on disable with the etcd claims in it.
_ns: {
	name: "karmada-namespace"
	type: "k8s-objects"
	properties: objects: [{
		apiVersion: "v1"
		kind:       "Namespace"
		metadata: name: _namespace
	}]
}

// The control plane, as the crate's control-plane component renders it, with the addon's pods settings.
_karmada: (#ControlPlane & {
	name:      N
	namespace: _namespace
	version:   parameter.version
	registry:  _registry
	etcd:      CP.etcd
	replicas:  CP.replicas
	expose:    CP.expose
	clusterFailover: CP.clusterFailover
	agentCertificateTTL: parameter.agentCertificateTTL
	tolerations: Tolerations
	if parameter.priorityClassName != _|_ {priorityClassName: parameter.priorityClassName}
}).output

_controlPlane: [if _cp {
	name: N
	type: "k8s-objects"
	dependsOn: [for c in _install.components {c.name}]
	properties: objects: [_karmada]
}]

// The registrar: a Deployment of the migration runner, whose only credential for the control plane is the operator's
// admin kubeconfig, read on each pass. On the hub it reads that Secret, the grants and the Service, and writes the
// KubeVela cluster Secret, its status ConfigMap and, through each grant's own Role, the grant's ConfigMap and join
// Secret.
let RegistrarSA = "karmada-registrar"
let AdminConfig = [if strings.Contains(N, "karmada") {"\(N)-admin-config"}, "\(N)-karmada-admin-config"][0]
let APIServer = [if strings.Contains(N, "karmada") {"\(N)-apiserver"}, "\(N)-karmada-apiserver"][0]
_registrar: [if _cp {
	name: "karmada-registrar"
	type: "k8s-objects"
	dependsOn: [N]
	properties: objects: [{
		apiVersion: "v1"
		kind:       "ServiceAccount"
		metadata: {name: RegistrarSA, namespace: _namespace}
	}, {
		apiVersion: "rbac.authorization.k8s.io/v1"
		kind:       "Role"
		metadata: {name: RegistrarSA, namespace: _namespace}
		rules: [
			{apiGroups: [""], resources: ["secrets"], resourceNames: [AdminConfig], verbs: ["get"]},
			{apiGroups: [""], resources: ["services"], resourceNames: [APIServer], verbs: ["get"]},
			{apiGroups: [""], resources: ["configmaps"], resourceNames: ["karmada-guardrails"], verbs: ["get"]},
			{apiGroups: [""], resources: ["configmaps"], resourceNames: ["karmada-registrar"], verbs: ["get", "patch"]},
			// The grants, found by label; each grant's Role lets the registrar write to it.
			{apiGroups: [""], resources: ["configmaps"], verbs: ["list"]},
		]
	}, {
		apiVersion: "rbac.authorization.k8s.io/v1"
		kind:       "RoleBinding"
		metadata: {name: RegistrarSA, namespace: _namespace}
		roleRef: {apiGroup: "rbac.authorization.k8s.io", kind: "Role", name: RegistrarSA}
		subjects: [{kind: "ServiceAccount", name: RegistrarSA, namespace: _namespace}]
	}, {
		apiVersion: "rbac.authorization.k8s.io/v1"
		kind:       "Role"
		metadata: {name: "karmada-registrar", namespace: "vela-system"}
		rules: [{apiGroups: [""], resources: ["secrets"], resourceNames: [N], verbs: ["get", "patch"]}]
	}, {
		apiVersion: "rbac.authorization.k8s.io/v1"
		kind:       "RoleBinding"
		metadata: {name: "karmada-registrar", namespace: "vela-system"}
		roleRef: {apiGroup: "rbac.authorization.k8s.io", kind: "Role", name: "karmada-registrar"}
		subjects: [{kind: "ServiceAccount", name: RegistrarSA, namespace: _namespace}]
	}, if parameter.propagateApplications {
		apiVersion: "rbac.authorization.k8s.io/v1"
		kind:       "ClusterRole"
		metadata: name: "karmada-registrar-application-crd"
		rules: [{apiGroups: ["apiextensions.k8s.io"], resources: ["customresourcedefinitions"], resourceNames: ["applications.core.oam.dev"], verbs: ["get"]}]
	}, if parameter.propagateApplications {
		apiVersion: "rbac.authorization.k8s.io/v1"
		kind:       "ClusterRoleBinding"
		metadata: name: "karmada-registrar-application-crd"
		roleRef: {apiGroup: "rbac.authorization.k8s.io", kind: "ClusterRole", name: "karmada-registrar-application-crd"}
		subjects: [{kind: "ServiceAccount", name: RegistrarSA, namespace: _namespace}]
	}, {
		// Its status, which the verify step and the docs read. KubeVela renders no data, so it leaves the registrar's.
		apiVersion: "v1"
		kind:       "ConfigMap"
		metadata: {name: "karmada-registrar", namespace: _namespace}
	}, {
		apiVersion: "v1"
		kind:       "ConfigMap"
		metadata: {name: "karmada-guardrails", namespace: _namespace}
		data: "objects.json": json.Marshal(_guardrails)
	}, {
		// KubeVela's cluster Secret for the control plane. KubeVela renders, and so records, the name alone; the
		// registrar adds the endpoint, the CA, a token it mints and the credential type cluster-gateway waits for.
		apiVersion: "v1"
		kind:       "Secret"
		metadata: {
			name:      N
			namespace: "vela-system"
			annotations: "karmada.oam.dev/control-plane": "\(_namespace)/\(N)"
		}
		type: "Opaque"
	}, {
		apiVersion: "apps/v1"
		kind:       "Deployment"
		metadata: {name: "karmada-registrar", namespace: _namespace}
		spec: {
			replicas: 1
			strategy: type: "Recreate"
			selector: matchLabels: app: "karmada-registrar"
			template: {
				metadata: labels: app: "karmada-registrar"
				spec: {
					serviceAccountName: RegistrarSA
					securityContext: {runAsNonRoot: true, runAsUser: 65532, seccompProfile: type: "RuntimeDefault"}
					if parameter.nodeSelector != _|_ {nodeSelector: parameter.nodeSelector}
					if parameter.tolerations != _|_ {tolerations: parameter.tolerations}
					if parameter.priorityClassName != _|_ {priorityClassName: parameter.priorityClassName}
					containers: [{
						name:  "registrar"
						image: _migrate.image
						args: [
							"karmada-registrar",
							"-namespace=\(_namespace)",
							"-control-plane=\(N)",
							"-cluster=\(N)",
							if CP.expose.host != _|_ {"-member-host=\(CP.expose.host)"},
							"-kubevela-token-ttl=\(parameter.kubevelaTokenTTL)",
							"-agent-certificate-ttl=\(parameter.agentCertificateTTL)",
							"-applications=\(parameter.propagateApplications)",
						]
						resources: {requests: {cpu: "10m", memory: "32Mi"}, limits: memory: "128Mi"}
						securityContext: {allowPrivilegeEscalation: false, readOnlyRootFilesystem: true, capabilities: drop: ["ALL"]}
					}]
				}
			}
		}
	}]
}]

// _inUse refuses the disable while any member is granted: an admission policy over deleting the marker ConfigMap,
// with every grant as a parameter, so it fails once per grant and passes when there are none. KubeVela deletes the
// marker first, and nothing it depends on until the marker is gone.
_guardName: "karmada-in-use"
_inUse: [if _cp {
	name: "\(_guardName)-guard"
	type: "k8s-objects"
	dependsOn: ["karmada-registrar"]
	properties: objects: [{
		apiVersion: "admissionregistration.k8s.io/v1"
		kind:       "ValidatingAdmissionPolicy"
		metadata: name: _guardName
		spec: {
			failurePolicy: "Fail"
			paramKind: {apiVersion: "v1", kind: "ConfigMap"}
			matchConstraints: resourceRules: [{
				apiGroups: [""]
				apiVersions: ["v1"]
				resources: ["configmaps"]
				operations: ["DELETE"]
				resourceNames: [_guardName]
			}]
			validations: [{
				expression:        "false"
				messageExpression: "'member ' + params.data.name + ' is still granted (ConfigMap \(_namespace)/' + params.metadata.name + '): the karmada addon is still needed to keep it joined. Delete the member-grant components, which removes each member from Karmada and the workloads Karmada placed on it, then disable again'"
			}]
		}
	}, {
		apiVersion: "admissionregistration.k8s.io/v1"
		kind:       "ValidatingAdmissionPolicyBinding"
		metadata: name: _guardName
		spec: {
			policyName: _guardName
			validationActions: ["Deny"]
			paramRef: {namespace: _namespace, selector: matchLabels: "karmada.oam.dev/member-grant": "true", parameterNotFoundAction: "Allow"}
			matchResources: namespaceSelector: matchLabels: "kubernetes.io/metadata.name": _namespace
		}
	}]
}, if _cp {
	name: _guardName
	type: "k8s-objects"
	dependsOn: ["\(_guardName)-guard"]
	properties: objects: [{
		apiVersion: "v1"
		kind:       "ConfigMap"
		metadata: {name: _guardName, namespace: _namespace}
		data: reason: "Deleting this ConfigMap is refused while any member-grant exists: the karmada addon's disable deletes it before the registrar and the control plane"
	}]
}]

_migrate: {
	topology: _topology
	// No earlier version of this addon exists, so no upgrade migrates anything.
	from: major: 0
	access: []
	// existing-install lists Deployments in every namespace, for another Karmada operator or control plane.
	guard: {
		access: [{apiGroups: ["apps"], resources: ["deployments"], verbs: ["list"]}]
		context: {namespace: _namespace, controlPlane: N}
	}
	// control-plane-ready reads the Karmada resource and the registrar's status, by name.
	if _cp {
		verify: {
			access: [
				{apiGroups: ["operator.karmada.io"], resources: ["karmadas"], resourceNames: [N], verbs: ["get"]},
				{apiGroups: [""], resources: ["configmaps"], resourceNames: ["karmada-registrar"], verbs: ["get"]},
			]
			context: {namespace: _namespace, controlPlane: N}
		}
	}
	deploy: [_ns.name, for c in _install.components {c.name}, for c in _controlPlane {c.name}, for c in _registrar {c.name}, for c in _inUse {c.name}]
}

output: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	spec: {
		components: [
			if parameter.chartInstall {_ns},
			for c in _install.components {c},
			for c in _controlPlane {c},
			for c in _registrar {c},
			for c in _inUse {c},
			for c in _migrate.components {c},
		]
		policies: [
			for p in _install.policies {p},
			for p in _migrate.policies {p},
			{
				type: "topology"
				name: _topology
				properties: clusters: ["local"]
			},
			if parameter.chartInstall {
				type: "override"
				name: "karmada-install"
				properties: selector: [_ns.name, for c in _install.components {c.name}, for c in _controlPlane {c.name}, for c in _registrar {c.name}, for c in _inUse {c.name}]
			},
			if parameter.chartInstall {
				// The namespace stays on disable, with the etcd claims the operator's StatefulSet leaves in it.
				type: "garbage-collect"
				name: "karmada-keep"
				properties: {
					order: "dependency"
					rules: [{
						selector: {componentNames: [_ns.name], resourceTypes: ["Namespace"]}
						strategy: "never"
					}]
				}
			},
			if parameter.chartInstall {
				// What an earlier disable kept is owned by no Application, and KubeVela applies over such an object only
				// when told to.
				type: "take-over"
				name: "karmada-take-over"
				properties: rules: [{selector: {componentNames: [_ns.name], resourceTypes: ["Namespace"]}}]
			},
		]
	}
}
