package main

import (
	"list"
	"strings"
)

// Sigstore's policy-controller as its chart installs it, in cosign-system, with the controller image of a later
// release paired by digest and its two CRDs applied from that release by the shared CRDs Job. Image policies and
// trust roots are the crate's components, in Applications of their own in vela-system.
//
//   guard ◄ sigstore-namespace, CRDs Job ◄ policy-controller ◄ sigstore-in-use-guard ◄ sigstore-in-use
//                                              ▲ verify (the webhook answers)
//
// Disabling deletes sigstore-in-use first, which an admission policy refuses while any ClusterImagePolicy or
// TrustRoot exists; then the chart, then the namespace. The CRDs Job makes the namespace the CRDs' owner, so they
// go with it: a kept ClusterImagePolicy CRD would name a conversion webhook that no longer runs.

_topology: "deploy-sigstore"

// The CRDs' conversion webhook names the Service webhook in cosign-system, as every upstream manifest does.
_namespace: "cosign-system"

// The controller each chart version runs here, by digest, and the tag its CRDs are read from.
_pairs: {
	"0.10.8": {tag: "v0.15.1", digest: "sha256:0492bb264fb1d9bdc8e3f343ef542cc85b7dd7c7fd8d9524b453c2bd31a1d128"}
}
_pair: [if _pairs[parameter.version] != _|_ {_pairs[parameter.version]}, _pairs["0.10.8"]][0]

_registry: [if parameter.imageRegistry != _|_ {strings.TrimSuffix(parameter.imageRegistry, "/")}, "ghcr.io"][0]

// Never checked: the cluster's own namespaces, KubeVela's, and the webhook's, whatever else is excluded.
_fixedExclusions: ["kube-system", "kube-public", "kube-node-lease", "vela-system", _namespace]
_excluded: list.Concat([_fixedExclusions, [for n in [if parameter.excludeNamespaces != _|_ {parameter.excludeNamespaces}, []][0] if !list.Contains(_fixedExclusions, n) {n}]])

// The pod webhook's namespaces. The controller adds webhooks.knative.dev/exclude to it when it reconciles the
// webhook, so it is written here too and the chart's copy matches the live one.
_namespaceSelector: matchExpressions: [
	if parameter.scope == "labelledNamespaces" {key: "policy.sigstore.dev/include", operator: "In", values: ["true"]},
	{key: "policy.sigstore.dev/exclude", operator: "DoesNotExist"},
	{key: "kubernetes.io/metadata.name", operator: "NotIn", values: _excluded},
	{key: "webhooks.knative.dev/exclude", operator: "DoesNotExist"},
]

// What a user may not set through values, each for the reason it names.
let V = [if parameter.values != _|_ {parameter.values}, {}][0]
let VW = [if V.webhook != _|_ {V.webhook}, {}][0]
let VC = [if V.cosign != _|_ {V.cosign}, {}][0]
_valueProblems: [
	if VW.namespaceSelector != _|_ {
		"values.webhook.namespaceSelector would replace the namespaces the addon keeps out of scope (\(strings.Join(_fixedExclusions, ", "))), so a webhook that can't answer could stop KubeVela or the cluster starting pods: set scope and excludeNamespaces"
	},
	if VW.image != _|_ {
		"values.webhook.image would run a controller other than the one this addon pairs with chart \(parameter.version) (\(_pair.tag)) and reads its CRDs for: set imageRegistry to pull the same digest from a mirror"
	},
	if V.installCRDs != _|_ if V.installCRDs == true {
		"values.installCRDs would put the CRDs in the Helm release, so switching installer or disabling would delete every image policy with them: the CRDs Job installs them"
	},
	if VC.webhookName != _|_ || VW.webhookNames != _|_ {
		"values.cosign.webhookName and values.webhook.webhookNames rename the webhooks this addon's checks and disable read by name: leave them"
	},
]

// Addon templates take no errs, so a refusal is a conflict whose path is the message.
_problems: [
	// A version that is not exact, or below the oldest, is the shared install's to refuse.
	if parameter.chartInstall if parameter.version =~ "^[0-9]+\\.[0-9]+\\.[0-9]+$" if _pairs[parameter.version] == _|_ {
		"version \(parameter.version) is not a policy-controller chart this addon pairs a controller with: it knows \(strings.Join([for k, _ in _pairs {k}], ", ")). A later chart comes with a later addon"
	},
	if parameter.highAvailability if parameter.replicas < 2 {
		"highAvailability needs replicas 2 or more, so one webhook pod answers while another restarts: set replicas 2, or highAvailability false to run \(parameter.replicas)"
	},
	for p in _valueProblems {p},
]
if len(_problems) > 0 {
	_refuse: "\(_problems[0])": true & false
}

let Timeout = parameter.timeoutSeconds
let Webhooks = ["policy.sigstore.dev", "defaulting.clusterimagepolicy.sigstore.dev", "validating.clusterimagepolicy.sigstore.dev"]
let CRDs = ["clusterimagepolicies.policy.sigstore.dev", "trustroots.policy.sigstore.dev"]

_values: {
	// The CRDs Job installs them.
	installCRDs: false
	cosign: {
		// A public key the chart would trust for every policy: image policies name their own keys instead.
		cosignPub: ""
		webhookTimeoutSeconds: {mutating: *Timeout | _, validating: *Timeout | _}
	}
	webhook: {
		replicaCount: *parameter.replicas | _
		image: {
			repository: "\(_registry)/sigstore/policy-controller/policy-controller"
			version:    _pair.digest
		}
		failurePolicy: *parameter.failurePolicy | _
		namespaceSelector: _namespaceSelector
		configData: "no-match-policy": *parameter.noMatch | _
		podDisruptionBudget: {enabled: *parameter.highAvailability | _, minAvailable: *1 | _}
		webhookTimeoutSeconds: {defaulting: *Timeout | _, validating: *Timeout | _}
		if parameter.registryCA != _|_ {registryCaBundle: *parameter.registryCA | _}
		if parameter.resources != _|_ {resources: *parameter.resources | _}
		if parameter.affinity != _|_ {affinity: *parameter.affinity | _}
		if parameter.priorityClassName != _|_ {priorityClass: *parameter.priorityClassName | _}
	}
	// Helm's post-delete hook, which Flux runs: the chart's floating image pinned, as the CRDs Job pins it.
	leasescleanup: image: {
		repository: *"alpine/k8s" | _
		version:    *"sha256:6b9b607247ab8f0d0bd2d6173a0b842b4d173c652475c9a715eec0c7ef27eac5" | _
	}
	serviceMonitor: enabled: *parameter.monitoring | _
	if parameter.nodeSelector != _|_ {commonNodeSelector: *parameter.nodeSelector | _}
	if parameter.tolerations != _|_ {commonTolerations: *parameter.tolerations | _}
	if parameter.imagePullSecrets != _|_ {imagePullSecrets: *[for n in parameter.imagePullSecrets {name: n}] | _}
}

_install: {
	crdNames:  CRDs
	name:      "policy-controller"
	namespace: _namespace
	chart: {
		source:  "policy-controller"
		repoURL: "https://sigstore.github.io/helm-charts"
		version: parameter.version
		// 0.10.8 is the first chart whose values this addon maps.
		minVersion: "0.10.8"
		majors: [0]
		// The controller writes each webhook's CA, rules and path, and its own serving certificate, at run time.
		ignoreDifferences: [
			{group: "admissionregistration.k8s.io", kind: "MutatingWebhookConfiguration", jqPathExpressions: [".webhooks[]?.clientConfig", ".webhooks[]?.rules"]},
			{group: "admissionregistration.k8s.io", kind: "ValidatingWebhookConfiguration", jqPathExpressions: [".webhooks[]?.clientConfig", ".webhooks[]?.rules"]},
			{kind: "Secret", name: "webhook-certs", jsonPointers: ["/data"]},
		]
	}
	values: _values
	// The namespace first: the CRDs Job makes it their owner.
	chartsAfter: [_ns.name]
	crdJob: {
		urls: [for f in ["300-clusterimagepolicy.yaml", "300-trustroot.yaml"] {"\(parameter.crdsURL)/\(_pair.tag)/config/\(f)"}]
		// The CRDs go when the namespace does, on disable.
		script: """
			uid=$(kubectl get namespace \(_namespace) -o jsonpath='{.metadata.uid}')
			[ -n "$uid" ] || { echo "namespace \(_namespace) not there yet"; exit 1; }
			for crd in \(strings.Join(CRDs, " ")); do
				kubectl patch crd "$crd" --type=merge -p "{\\"metadata\\":{\\"ownerReferences\\":[{\\"apiVersion\\":\\"v1\\",\\"kind\\":\\"Namespace\\",\\"name\\":\\"\(_namespace)\\",\\"uid\\":\\"$uid\\"}]}}"
			done
			"""
		rules: [{apiGroups: [""], resources: ["namespaces"], resourceNames: [_namespace], verbs: ["get"]}]
	}
	topologies: [_topology]
	// The guard first; then the namespace, the CRDs, the chart and the in-use guard, in one step.
	if !_migrate.run {
		deploySteps: [for s in _migrate.guardSteps {s}, {
			name: "deploy"
			type: "deploy"
			properties: policies: [_topology, "sigstore-install"]
		}]
	}
	// The verify Job then waits for the webhook to answer.
	ready: after: [for s in _migrate.verifySteps {s}]
}

// The webhook's namespace, never in its own scope.
_ns: {
	name: "sigstore-namespace"
	type: "k8s-objects"
	properties: objects: [{
		apiVersion: "v1"
		kind:       "Namespace"
		metadata: name: _namespace
	}]
}

_migrate: {
	topology: _topology
	// No earlier version of this addon exists, so no upgrade migrates anything.
	from: major: 0
	access: []
	// existing-install reads policy-controller's webhooks by name.
	guard: {
		access: [
			{apiGroups: ["admissionregistration.k8s.io"], resources: ["mutatingwebhookconfigurations", "validatingwebhookconfigurations"], resourceNames: Webhooks, verbs: ["get"]},
		]
		context: {releaseNamespace: _namespace, release: "policy-controller"}
	}
	// admission-ready reads the webhook's Deployment, its endpoints and the pod webhook, by name.
	verify: {
		access: [
			{apiGroups: ["apps"], resources: ["deployments"], resourceNames: ["policy-controller-webhook"], verbs: ["get"]},
			{apiGroups: ["discovery.k8s.io"], resources: ["endpointslices"], verbs: ["list"]},
			{apiGroups: ["admissionregistration.k8s.io"], resources: ["validatingwebhookconfigurations"], resourceNames: ["policy.sigstore.dev"], verbs: ["get"]},
		]
		context: namespace: _namespace
	}
	deploy: [_ns.name, for c in _install.components {c.name}, for c in _inUse {c.name}]
}

// _inUse refuses the disable while image policies or trust roots exist: an admission policy over deleting its marker
// ConfigMap, one per kind, with every object of that kind as a parameter, so it fails once per object found and
// passes when there are none. KubeVela deletes the marker first, and nothing it depends on until the marker is gone.
// Those an Application makes are its own refusal: KubeVela won't disable an addon whose definitions are in use.
_guardName: "sigstore-in-use"
_guarded: [
	{kind: "ClusterImagePolicy", plural: "clusterimagepolicies"},
	{kind: "TrustRoot", plural: "trustroots"},
]
// Why goes inside a CEL string in single quotes, so it holds none itself.
let Why = "the sigstore addon still enforces it, and disabling deletes the CRDs and every policy with them. Delete it first, then disable again"
_policies: [for g in _guarded {
	let Name = "\(_guardName)-\(g.plural)"
	objects: [{
		apiVersion: "admissionregistration.k8s.io/v1"
		kind:       "ValidatingAdmissionPolicy"
		metadata: name: Name
		spec: {
			failurePolicy: "Fail"
			// The storage version, which needs no conversion webhook to read.
			paramKind: {apiVersion: "policy.sigstore.dev/v1alpha1", kind: g.kind}
			matchConstraints: resourceRules: [{
				apiGroups: [""]
				apiVersions: ["v1"]
				resources: ["configmaps"]
				operations: ["DELETE"]
				resourceNames: [_guardName]
			}]
			validations: [{
				expression:        "false"
				messageExpression: "'\(g.kind) ' + params.metadata.name + ' exists: \(Why)'"
			}]
		}
	}, {
		apiVersion: "admissionregistration.k8s.io/v1"
		kind:       "ValidatingAdmissionPolicyBinding"
		metadata: name: Name
		spec: {
			policyName: Name
			validationActions: ["Deny"]
			paramRef: {selector: {}, parameterNotFoundAction: "Allow"}
			matchResources: namespaceSelector: matchLabels: "kubernetes.io/metadata.name": _namespace
		}
	}]
}]
_inUse: [if parameter.chartInstall {
	name: "\(_guardName)-guard"
	type: "k8s-objects"
	dependsOn: [for c in _install.components {c.name}]
	properties: objects: [for p in _policies for o in p.objects {o}]
}, if parameter.chartInstall {
	name: _guardName
	type: "k8s-objects"
	dependsOn: ["\(_guardName)-guard", for c in _install.components {c.name}]
	properties: objects: [{
		apiVersion: "v1"
		kind:       "ConfigMap"
		metadata: {name: _guardName, namespace: _namespace}
		data: reason: "Deleting this ConfigMap is refused while ClusterImagePolicies or TrustRoots exist: the sigstore addon's disable deletes it before policy-controller and its CRDs"
	}]
}]

// _readers lets the verify step's Job, which runs as its namespace's default ServiceAccount, get an image policy and
// its trust root by name. Both hold public trust material only, and get without list names nothing it wasn't told.
_readers: {
	name: "sigstore-policy-readers"
	type: "k8s-objects"
	dependsOn: [for c in _install.components {c.name}]
	properties: objects: [{
		apiVersion: "rbac.authorization.k8s.io/v1"
		kind:       "ClusterRole"
		metadata: name: "sigstore-policy-reader"
		rules: [{
			apiGroups: ["policy.sigstore.dev"]
			resources: ["clusterimagepolicies", "trustroots"]
			verbs: ["get"]
		}]
	}, {
		apiVersion: "rbac.authorization.k8s.io/v1"
		kind:       "ClusterRoleBinding"
		metadata: name: "sigstore-policy-reader"
		roleRef: {apiGroup: "rbac.authorization.k8s.io", kind: "ClusterRole", name: "sigstore-policy-reader"}
		subjects: [{apiGroup: "rbac.authorization.k8s.io", kind: "Group", name: "system:serviceaccounts"}]
	}]
}

output: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	spec: {
		components: [
			if parameter.chartInstall {_ns},
			for c in _install.components {c},
			for c in _inUse {c},
			_readers,
			for c in _migrate.components {c},
		]
		policies: [
			for p in _install.policies {p},
			for p in _migrate.policies {p},
			{
				type: "topology"
				name: _topology
				properties: {
					if parameter.clusters != _|_ {clusters: parameter.clusters}
					if parameter.clusters == _|_ {clusters: ["local"]}
				}
			},
			if parameter.chartInstall {
				type: "override"
				name: "sigstore-install"
				properties: selector: [_ns.name, for c in _install.components {c.name}, for c in _inUse {c.name}, _readers.name]
			},
		]
	}
}
