package main

import (
	"list"
	"regexp"
	"strconv"
	"strings"
)

// The Istio minors this addon knows. Each minor's profiles and values are checked against its charts, so a newer one
// waits for an addon release.
_known: [31, 32]

// The Istio version each addon release installs by default, for an upgrade whose stored parameters leave version unset.
_default: "1.32.1"
_defaultOf: "2.0": _default

// The first x.y of a version or range, and every comparator in it as Helm's semver reads it.
let Term = "^(=|\\^|~|>=|<=|>|<)?v?([0-9]+)(?:\\.([0-9]+|[xX*]))?(?:\\.([0-9]+|[xX*]))?(-[0-9A-Za-z.-]+)?(\\+[0-9A-Za-z.-]+)?$"
let Num = "^[0-9]+$"
#Version: {
	v:      string
	_terms: strings.Fields(regexp.ReplaceAll("(>=|<=|>|<|=|\\^|~)\\s+", strings.Replace(v, ",", " ", -1), "${1}"))
	_bounds: [for t in _terms if t =~ Term {
		let M = regexp.FindSubmatch(Term, t)
		op:    M[1]
		major: strconv.Atoi(M[2])
		minor: [if M[3] =~ Num {strconv.Atoi(M[3])}, -1][0]
		patch: [if M[4] =~ Num {strconv.Atoi(M[4])}, -1][0]
	}]
	parsed: len(_terms) > 0 && len(_bounds) == len(_terms)
	exact:  v =~ "^v?[0-9]+\\.[0-9]+\\.[0-9]+$"
	minor: [if parsed {_bounds[0].minor}, -1][0]
	// within is a range that stays inside minor's patches: a caret or a wildcard minor reaches every minor of 1.x, and an
	// upper bound below the next minor's first release, such as the <1.33 of >=1.32.0 <1.33, stays within this one.
	within: parsed && minor >= 0 && len([for b in _bounds if !(b.major == 1 && b.op != "^" && (b.minor == minor || (b.op == "<" && b.minor == minor+1 && b.patch <= 0))) {b}]) == 0
	rev: "1-\(minor)"
}

let V = #Version & {v: parameter.version}
let Ambient = parameter.dataPlane == "ambient"
let CNI = Ambient || parameter.cni
let NS = parameter.namespace

let Canary = parameter.canaryVersion != _|_
let C = [if Canary {#Version & {v: parameter.canaryVersion}}, {minor: -1, rev: ""}][0]

// A canary the refusals below let through: the template renders its control plane.
let CanaryOn = Canary && V.exact && C.minor >= _known[0] && C.minor <= list.Max(_known) && C.minor != V.minor

// What the addon ran before this render, read from the parameters it was installed with. A move from 1.x is a
// reinstall (no revision of ours ran), as is one onto charts after the definitions alone.
let Addon = context.addon
let PrevAddon = [if Addon.previousVersion != _|_ {Addon.previousVersion}, {}][0]
let From1x = [if Addon.previousVersion != _|_ if PrevAddon.major < 2 {true}, false][0]
let HasPrevParams = Addon.previousParameters != _|_
let PP = [if HasPrevParams {Addon.previousParameters}, {}][0]
let PrevDefault = [if Addon.previousVersion != _|_ if _defaultOf["\(PrevAddon.major).\(PrevAddon.minor)"] != _|_ {_defaultOf["\(PrevAddon.major).\(PrevAddon.minor)"]}, _default][0]
let Upgrade = (HasPrevParams || Addon.previousVersion != _|_) && !From1x && [if PP.chartInstall != _|_ {PP.chartInstall}, true][0]

// Unchanged parameters aren't passed; a version left at the default is taken as the default the earlier release had,
// which errs towards refusing a move it can't see.
let PrevVersion = [
	if PP.version != _|_ {PP.version},
	if HasPrevParams {PrevDefault},
	if parameter.version == _default {PrevDefault},
	parameter.version,
][0]
let PrevCanary = [
	if PP.canaryVersion != _|_ {PP.canaryVersion},
	if !HasPrevParams if parameter.canaryVersion != _|_ {parameter.canaryVersion},
	"",
][0]
let PrevNS = [if PP.namespace != _|_ {PP.namespace}, if HasPrevParams {"istio-system"}, NS][0]
let PrevDataPlane = [if PP.dataPlane != _|_ {PP.dataPlane}, if HasPrevParams {"ambient"}, parameter.dataPlane][0]
let PV = #Version & {v: PrevVersion}
let PC = [if PrevCanary != "" {#Version & {v: PrevCanary}}, {minor: -1, rev: ""}][0]

let Revs = [V.rev, if CanaryOn {C.rev}]
let PrevRevs = [PV.rev, if PrevCanary != "" {PC.rev}]
_removed: [if Upgrade for r in PrevRevs if !list.Contains(Revs, r) {r}]
_canaryRemoved: Upgrade && PrevCanary != "" && !CanaryOn
_toSidecar:     Upgrade && PrevDataPlane == "ambient" && parameter.dataPlane == "sidecar"

let Newest = list.Max(_known)
let Known = strings.Join([for m in _known {"1.\(m)"}], " and ")
_problems: [
	// A version that doesn't parse, or below 1.31.0, is the shared install's refusal.
	if parameter.chartInstall if V.parsed if !V.within {
		"version \(parameter.version) spans more than one Istio minor: keep it within one, such as ~1.\(V.minor).0"
	},
	if parameter.chartInstall if V.parsed if V.within if V.minor > Newest {
		"Istio 1.\(V.minor) is newer than this addon knows: it takes \(Known). Upgrade the addon for 1.\(V.minor)"
	},
	if parameter.chartInstall if Canary if !V.exact {
		"canaryVersion needs an exact version, and version \(parameter.version) is a range: give version an exact release while a canary runs"
	},
	if parameter.chartInstall if Canary if V.exact if C.minor < _known[0] {
		"canaryVersion \(parameter.canaryVersion) is older than 1.\(_known[0]).0, the oldest this addon supports"
	},
	if parameter.chartInstall if Canary if V.exact if C.minor > Newest {
		"Istio 1.\(C.minor) is newer than this addon knows: it takes \(Known). Upgrade the addon for 1.\(C.minor)"
	},
	if parameter.chartInstall if Canary if V.exact if C.minor == V.minor {
		"canaryVersion \(parameter.canaryVersion) is the same minor as version \(parameter.version): a patch upgrades in place, so set version to it instead"
	},
	if parameter.chartInstall if Upgrade if V.within if PV.minor >= 0 if V.minor != PV.minor if !(PrevCanary != "" && PC.minor == V.minor) {
		"Istio 1.\(PV.minor) moves to 1.\(V.minor) through a canary, never in place: set canaryVersion=\(parameter.version) and keep version=\(PrevVersion), move workloads to revision canary, then swap the two. See https://kubevela.io/addons/catalog/istio/canary-upgrades"
	},
	if Upgrade if PrevNS != NS {
		"Istio runs in \(PrevNS): namespace can't change once installed. Disable the addon and enable it again to move it"
	},
	if parameter.highAvailability if parameter.replicas < 2 {
		"highAvailability needs replicas of 2 or more: a PodDisruptionBudget over one pod blocks every node drain"
	},
]
// Addon templates take no errs, so a refusal is a conflict whose path is the message.
if len(_problems) > 0 {
	_refuse: "\(_problems[0])": true & false
}

let Registry = [if parameter.imageRegistry != _|_ {strings.TrimSuffix(parameter.imageRegistry, "/")}, ""][0]

// What every chart reads under global. Each parameter becomes a default, so the same key in values wins.
_global: {
	istioNamespace: *NS | _
	if parameter.platform != "" {platform: *parameter.platform | _}
	if Registry != "" {hub: *Registry | _}
	if parameter.imagePullSecrets != _|_ {imagePullSecrets: *parameter.imagePullSecrets | _}
}

#Istiod: {
	_rev:     string
	revision: _rev
	if Ambient {profile: *"ambient" | _}
	if !Ambient if parameter.cni {cni: enabled: *true | _}
	autoscaleMin: *parameter.replicas | _
	replicaCount: *parameter.replicas | _
	// The chart's autoscaler stops at 5.
	if parameter.replicas > 5 {autoscaleMax: *parameter.replicas | _}
	meshConfig: {
		outboundTrafficPolicy: mode: *parameter.outboundTraffic | _
		if parameter.accessLogs {accessLogFile: *"/dev/stdout" | _}
	}
	global: _global & {
		istiod: enableAnalysis: *parameter.analysis | _
		// The chart makes the budget only above one replica.
		defaultPodDisruptionBudget: enabled: *parameter.highAvailability | _
		if parameter.priorityClassName != _|_ {priorityClassName: *parameter.priorityClassName | _}
		if parameter.proxyResources != _|_ {proxy: resources: *parameter.proxyResources | _}
	}
	if parameter.resources != _|_ {resources: *parameter.resources | _}
	if parameter.nodeSelector != _|_ {nodeSelector: *parameter.nodeSelector | _}
	if parameter.tolerations != _|_ {tolerations: *parameter.tolerations | _}
	if parameter.affinity != _|_ {affinity: *parameter.affinity | _}
	...
}

// Each control plane: version's tagged default, the canary's tagged canary. Base, the CNI agent and ztunnel follow
// version, so a swap moves them to the new minor.
_planes: [
	{rev: V.rev, version: parameter.version, tag: "default"},
	if CanaryOn {rev: C.rev, version: parameter.canaryVersion, tag: "canary"},
]
// Base holds the CRDs, which only move forwards: the newer of the two.
let BaseVersion = [if CanaryOn if C.minor > V.minor {parameter.canaryVersion}, parameter.version][0]

// istiod fills in its validating webhooks' CA bundle and turns their failurePolicy to Fail once it's ready, so Argo CD
// leaves those out of its diff for base's and each istiod's Application, which would otherwise sit OutOfSync for good
// with self-heal undoing istiod.
_webhookFields: [{
	group: "admissionregistration.k8s.io"
	kind:  "ValidatingWebhookConfiguration"
	jqPathExpressions: [".webhooks[]?.clientConfig.caBundle", ".webhooks[]?.failurePolicy"]
}]

_install: {
	// The CRDs the charts install, for the owners check to read by name.
	crdNames: [
		"authorizationpolicies.security.istio.io",
		"destinationrules.networking.istio.io",
		"envoyfilters.networking.istio.io",
		"gateways.networking.istio.io",
		"peerauthentications.security.istio.io",
		"proxyconfigs.networking.istio.io",
		"requestauthentications.security.istio.io",
		"serviceentries.networking.istio.io",
		"sidecars.networking.istio.io",
		"telemetries.telemetry.istio.io",
		"trafficextensions.extensions.istio.io",
		"virtualservices.networking.istio.io",
		"wasmplugins.extensions.istio.io",
		"workloadentries.networking.istio.io",
		"workloadgroups.networking.istio.io",
	]

	name:      "istio"
	namespace: NS
	chart: {
		source:  "istiod"
		repoURL: "https://blob.istio.io/istio-release/charts"
		version: parameter.version
		// The oldest minor Istio still supports, as this addon's profiles and values have been checked against it.
		minVersion: "1.31.0"
		majors: [1]
	}
	// Istio's own release names, so a plain Helm install of base, cni and ztunnel as Istio's docs give it is taken over
	// in place. istiod's carry the revision, as in Istio's canary upgrades.
	charts: [{
		name:    "istio-base"
		source:  "base"
		version: BaseVersion
		// The CRDs are in base's templates, which every installer upgrades.
		crds: true
		ignoreDifferences: _webhookFields
		values: {
			defaultRevision: V.rev
			global:          _global
		}
	}, for p in _planes {
		name:    "istiod-\(p.rev)"
		source:  "istiod"
		version: p.version
		after: ["istio-base"]
		values: #Istiod & {_rev: p.rev}
		ignoreDifferences: _webhookFields
		health: [{resource: {kind: "Deployment", name: "istiod-\(p.rev)"}, condition: type: "Available"}]
	}, if CNI {
		name:    "istio-cni"
		source:  "cni"
		version: parameter.version
		after: ["istiod-\(V.rev)"]
		values: {
			if Ambient {profile: *"ambient" | _}
			revision: V.rev
			global:   _global
		}
	}, if Ambient {
		name:    "ztunnel"
		source:  "ztunnel"
		version: parameter.version
		after: ["istio-cni"]
		values: {
			revision:       V.rev
			istioNamespace: *NS | _
			global:         _global
			// ztunnel reads its own hub and pull secrets, not global's.
			if Registry != "" {hub: *Registry | _}
			if parameter.imagePullSecrets != _|_ {imagePullSecrets: *parameter.imagePullSecrets | _}
		}
	}]
	keepCRDs: parameter.keepCRDs

	topologies: ["deploy-istio"]
	deploySteps: [{
		name: "istio-check"
		type: "istio-check"
		properties: {
			policies: ["deploy-istio"]
			namespace:        NS
			removedRevisions: _removed
			canaryRemoved:    _canaryRemoved
			toSidecar:        _toSidecar
			from1x:           From1x
		}
	}, {
		name: "deploy"
		type: "deploy"
		properties: policies: ["istio-charts", "deploy-istio"]
	}]
	// The tags, the mesh-wide mTLS and the monitors wait for istiod: its validator refuses Istio's objects until it is
	// up, and a tag sends pods to it.
	ready: after: [{
		name: "deploy-mesh-config"
		type: "deploy"
		properties: policies: ["istio-mesh-config", "deploy-istio"]
	}]
}

// A revision tag, as the istiod chart's revisionTags renders it. Tags are the addon's own objects rather than the
// chart's: at a swap the default tag moves from one istiod release to the other, which Helm refuses as a change of
// owner.
#Tag: {
	_tag: string
	_rev: string
	let NotFalse = {key: "sidecar.istio.io/inject", operator: "NotIn", values: ["false"]}
	let Hook = {
		_name: string
		_namespaceSelector: {...}
		_objectSelector: {...}
		out: {
			name: _name
			clientConfig: service: {name: "istiod-\(_rev)", namespace: NS, path: "/inject", port: 443}
			sideEffects: "None"
			rules: [{operations: ["CREATE"], apiGroups: [""], apiVersions: ["v1"], resources: ["pods"]}]
			failurePolicy:      "Fail"
			reinvocationPolicy: "Never"
			admissionReviewVersions: ["v1"]
			namespaceSelector: _namespaceSelector
			objectSelector:    _objectSelector
		}
	}
	out: [{
		apiVersion: "admissionregistration.k8s.io/v1"
		kind:       "MutatingWebhookConfiguration"
		metadata: {
			name: "istio-revision-tag-\(_tag)"
			// istiod puts its CA on the webhooks labelled with its revision.
			labels: {"istio.io/tag": _tag, "istio.io/rev": _rev, app: "sidecar-injector", "app.kubernetes.io/part-of": "istio", "operator.istio.io/component": "Pilot"}
		}
		webhooks: [
			(Hook & {
				_name: "rev.namespace.sidecar-injector.istio.io"
				_namespaceSelector: matchExpressions: [{key: "istio.io/rev", operator: "In", values: [_tag]}, {key: "istio-injection", operator: "DoesNotExist"}]
				_objectSelector: matchExpressions: [NotFalse]
			}).out,
			(Hook & {
				_name: "rev.object.sidecar-injector.istio.io"
				_namespaceSelector: matchExpressions: [{key: "istio.io/rev", operator: "DoesNotExist"}, {key: "istio-injection", operator: "DoesNotExist"}]
				_objectSelector: matchExpressions: [NotFalse, {key: "istio.io/rev", operator: "In", values: [_tag]}]
			}).out,
			// The default tag also answers istio-injection=enabled and sidecar.istio.io/inject=true.
			if _tag == "default" {
				(Hook & {
					_name: "namespace.sidecar-injector.istio.io"
					_namespaceSelector: matchExpressions: [{key: "istio-injection", operator: "In", values: ["enabled"]}]
					_objectSelector: matchExpressions: [NotFalse]
				}).out
			},
			if _tag == "default" {
				(Hook & {
					_name: "object.sidecar-injector.istio.io"
					_namespaceSelector: matchExpressions: [{key: "istio-injection", operator: "DoesNotExist"}, {key: "istio.io/rev", operator: "DoesNotExist"}]
					_objectSelector: matchExpressions: [{key: "sidecar.istio.io/inject", operator: "In", values: ["true"]}, {key: "istio.io/rev", operator: "DoesNotExist"}]
				}).out
			},
		]
	}, {
		apiVersion: "v1"
		kind:       "Service"
		metadata: {
			name:      "istiod-revision-tag-\(_tag)"
			namespace: NS
			labels: {"istio.io/tag": _tag, "istio.io/rev": _rev, app: "istiod", istio: "pilot", "app.kubernetes.io/part-of": "istio", "operator.istio.io/component": "Pilot"}
		}
		spec: {
			ports: [
				{port: 15010, name: "grpc-xds", protocol: "TCP"},
				{port: 15012, name: "https-dns", protocol: "TCP"},
				{port: 443, name: "https-webhook", targetPort: 15017, protocol: "TCP"},
				{port: 15014, name: "http-monitoring", protocol: "TCP"},
			]
			selector: {app: "istiod", "istio.io/rev": _rev}
		}
	}]
}

_meshConfig: [if parameter.chartInstall {
	name: "istio-revision-tags"
	type: "k8s-objects"
	properties: objects: [for p in _planes for o in (#Tag & {_tag: p.tag, _rev: p.rev}).out {o}]
}, if parameter.chartInstall if parameter.meshMTLS == "strict" {
	name: "istio-mesh-mtls"
	type: "k8s-objects"
	// In the root namespace, a PeerAuthentication applies to the whole mesh.
	properties: objects: [{
		apiVersion: "security.istio.io/v1"
		kind:       "PeerAuthentication"
		metadata: {name: "default", namespace: NS}
		spec: mtls: mode: "STRICT"
	}]
}, if parameter.chartInstall if parameter.monitoring {
	name: "istio-monitoring"
	type: "k8s-objects"
	properties: objects: [{
		apiVersion: "monitoring.coreos.com/v1"
		kind:       "ServiceMonitor"
		metadata: {name: "istiod", namespace: NS}
		spec: {
			namespaceSelector: matchNames: [NS]
			selector: matchLabels: app: "istiod"
			endpoints: [{port: "http-monitoring"}]
		}
	}, {
		// Every sidecar and gateway proxy, in any namespace, unless a pod opts out.
		apiVersion: "monitoring.coreos.com/v1"
		kind:       "PodMonitor"
		metadata: {name: "istio-proxies", namespace: NS}
		spec: {
			namespaceSelector: any: true
			selector: matchExpressions: [{key: "istio-prometheus-ignore", operator: "DoesNotExist"}]
			podMetricsEndpoints: [{port: "http-envoy-prom", path: "/stats/prometheus"}]
		}
	}, if Ambient {
		apiVersion: "monitoring.coreos.com/v1"
		kind:       "PodMonitor"
		metadata: {name: "ztunnel", namespace: NS}
		spec: {
			namespaceSelector: matchNames: [NS]
			selector: matchLabels: app: "ztunnel"
			podMetricsEndpoints: [{port: "ztunnel-stats", path: "/stats/prometheus"}]
		}
	}]
}]

output: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	spec: {
		components: [for c in _install.components {c}, for c in _meshConfig {c}]
		policies: [
			for p in _install.policies {p},
			if parameter.chartInstall {
				type: "topology"
				name: "deploy-istio"
				properties: {
					if parameter.clusters != _|_ if len(parameter.clusters) > 0 {clusters: parameter.clusters}
					if parameter.clusters == _|_ || len(*parameter.clusters | []) == 0 {clusterLabelSelector: {}}
				}
			},
			if parameter.chartInstall {
				type: "override"
				name: "istio-charts"
				properties: selector: [for c in _install.components {c.name}]
			},
			if parameter.chartInstall {
				type: "override"
				name: "istio-mesh-config"
				properties: selector: [for c in _meshConfig {c.name}]
			},
			// 1.0.2 applied istio-system as this component, which 2.0.0 drops: deleting it would delete the Istio in it.
			// Orphan, not strategy never: only propagation is read at deletion, and 1.0.2 dispatched it.
			if From1x {
				type: "garbage-collect"
				name: "istio-keep-1x"
				properties: rules: [{
					selector: componentNames: ["ns-istio-system"]
					propagation: "orphan"
				}]
			},
		]
	}
}
