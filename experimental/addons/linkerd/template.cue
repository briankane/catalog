package main

import (
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"strings"
)

// Linkerd's control plane namespace. The CLI, the docs and the trust objects all name it, so it isn't a parameter.
_ns: "linkerd"
// The trust anchor, in the linkerd namespace: copied from vela-system, generated, or kept by External Secrets.
_anchor: parameter.trustAnchorSecret
_es:     parameter.secretSource == "external-secrets"
_registry: [if parameter.imageRegistry != _|_ {strings.TrimSuffix(parameter.imageRegistry, "/")}, ""][0]

// Pinned by digest: kubectl, jq and a shell.
let Kubectl = "alpine/k8s:1.35.10@sha256:6b9b607247ab8f0d0bd2d6173a0b842b4d173c652475c9a715eec0c7ef27eac5"

// The trust anchor, copied from vela-system into linkerd, or generated there when none was made. It has no owner, so
// it stays when the addon goes, and a re-enable carries on with the same root.
_copy: _secretCopy & {
	#name:      "linkerd"
	#namespace: _ns
	#secret:    _anchor
	#on:        parameter.chartInstall && !_es
	#keys: ["tls.crt", "tls.key"]
	#keep: true

	// A root CA as Linkerd's own docs make one: ECDSA P-256, valid 10 years, allowing one issuer below it.
	#generate: {
		// Pinned by digest: smallstep's step CLI.
		image: "smallstep/step-cli:0.31.0@sha256:107e8497646c0e7c06cc5b6fd6fa13b5d2001909df6d7da3706b8541ed42bddf"
		script: """
			step certificate create root.linkerd.cluster.local "$OUT/tls.crt" "$OUT/tls.key" --profile root-ca --no-password --insecure --not-after 87600h --kty EC --curve P-256
			"""
	}
}

// With External Secrets, the store holds the root, so every cluster's mesh shares it.
if _es {
	_secretSource: secrets: "\(_anchor)": {
		namespace: _ns
		type:      "kubernetes.io/tls"
		data: {
			"tls.crt": parameter.trustAnchor.certificate
			"tls.key": parameter.trustAnchor.privateKey
		}
	}
}

let Restricted = {
	allowPrivilegeEscalation: false
	readOnlyRootFilesystem:   true
	capabilities: drop: ["ALL"]
}

// The roots Job writes linkerd-identity-trust-roots, the bundle every proxy trusts, from the anchor's certificate and
// linkerd-previous-anchor's while a rotation runs. A bundle it didn't write is a running Linkerd's: it goes ahead only
// when that bundle holds the anchor, as moving a mesh to another root cuts every meshed pod off. Helm keeps the
// ConfigMap, so taking over a release that rendered it doesn't delete it.
let RootsScript = """
	set -eu
	while :; do
		crt=$(kubectl get secret "$ANCHOR" -n "$NAMESPACE" -o jsonpath='{.data.tls\\.crt}' 2>/dev/null || true)
		[ -z "$crt" ] || break
		echo "waiting for the trust anchor $NAMESPACE/$ANCHOR"
		sleep 5
	done
	printf '%s' "$crt" | base64 -d >/tmp/anchor.crt
	cp /tmp/anchor.crt /tmp/ca-bundle.crt
	prev=$(kubectl get secret linkerd-previous-anchor -n "$NAMESPACE" -o jsonpath='{.data.tls\\.crt}' 2>/dev/null || true)
	if [ -n "$prev" ]; then
		echo >>/tmp/ca-bundle.crt
		printf '%s' "$prev" | base64 -d >>/tmp/ca-bundle.crt
	fi
	if kubectl get configmap linkerd-identity-trust-roots -n "$NAMESPACE" -o json >/tmp/roots.json 2>/dev/null; then
		if [ "$(jq -r '.metadata.labels["addons.oam.dev/trust-roots"] // ""' /tmp/roots.json)" != linkerd ]; then
			have=$(jq -r '.data["ca-bundle.crt"] // ""' /tmp/roots.json | tr -d ' \\r\\n')
			want=$(tr -d ' \\r\\n' </tmp/anchor.crt)
			case "$have" in
			*"$want"*) echo "$NAMESPACE/linkerd-identity-trust-roots already trusts $NAMESPACE/$ANCHOR: taking it over" ;;
			*)
				echo "$NAMESPACE/linkerd-identity-trust-roots trusts another root than $NAMESPACE/$ANCHOR: this cluster runs a Linkerd with a trust anchor of its own, and moving the mesh to another root cuts every meshed pod off. Put that root's certificate and key in vela-system/$ANCHOR as tls.crt and tls.key, delete $NAMESPACE/$ANCHOR if the addon generated it (label addons.oam.dev/copied-from=generated) and the addon's Jobs in vela-system, then run vela workflow restart addon-linkerd -n vela-system"
				exit 1
				;;
			esac
		fi
	fi
	kubectl create configmap linkerd-identity-trust-roots -n "$NAMESPACE" --from-file=ca-bundle.crt=/tmp/ca-bundle.crt --dry-run=client -o json |
		jq '.metadata.labels = {"addons.oam.dev/trust-roots": "linkerd", "linkerd.io/control-plane-component": "identity", "linkerd.io/control-plane-ns": env.NAMESPACE} | .metadata.annotations = {"helm.sh/resource-policy": "keep"}' |
		kubectl apply --server-side --force-conflicts --field-manager=kubevela-addon -f - >/dev/null
	echo "wrote $NAMESPACE/linkerd-identity-trust-roots from $NAMESPACE/$ANCHOR${prev:+ and linkerd-previous-anchor}"
	"""
let RootsSpec = {
	type: "task"
	dependsOn: ["linkerd-trust-roots-access", "linkerd-namespace"]
	properties: {
		image:   Kubectl
		restart: "OnFailure"
		cmd: ["sh", "-c", RootsScript]
		env: [
			{name: "HOME", value: "/tmp"},
			{name: "ANCHOR", value: _anchor},
			{name: "NAMESPACE", value: _ns},
		]
	}
	traits: [{type: "service-account", properties: name: "linkerd-trust-roots"}, {
		type: "json-patch"
		properties: operations: [
			{op: "add", path: "/spec/backoffLimit", value: 1000},
			{op: "add", path: "/spec/template/spec/securityContext", value: {runAsNonRoot: true, runAsUser: 65534, seccompProfile: type: "RuntimeDefault"}},
			{op: "add", path: "/spec/template/spec/containers/0/securityContext", value: Restricted},
			{op: "add", path: "/spec/template/spec/volumes", value: [{name: "tmp", emptyDir: {}}]},
			{op: "add", path: "/spec/template/spec/containers/0/volumeMounts", value: [{name: "tmp", mountPath: "/tmp"}]},
		]
	}]
}
// A Job's pod template can't change, so another script or anchor is another Job.
_roots: RootsSpec & {name: "linkerd-trust-roots-\(strings.SliceRunes(hex.Encode(sha256.Sum256(json.Marshal(RootsSpec))), 0, 10))"}

// The namespace holds the kept anchor, so disabling the addon leaves it (a garbage-collect rule below). Its labels are
// the ones the linkerd CLI gives it: no injection, no admission webhooks, and privileged pods for proxy-init, or for the
// CNI plugin, which runs here too.
_namespace: {
	name: "linkerd-namespace"
	type: "k8s-objects"
	properties: objects: [{
		apiVersion: "v1"
		kind:       "Namespace"
		metadata: {
			name: _ns
			annotations: "linkerd.io/inject": "disabled"
			labels: {
				"linkerd.io/is-control-plane":          "true"
				"config.linkerd.io/admission-webhooks": "disabled"
				"linkerd.io/control-plane-ns":         _ns
				"pod-security.kubernetes.io/enforce":  "privileged"
			}
		}
	}]
}

// The copy's Role and RoleBinding, which the chart would hold if it took extra objects. KubeVela dry-runs a
// component's objects before it applies any, so they wait for the namespace in a component of their own.
_copyRole: {
	name: "linkerd-admin-copy-role"
	type: "k8s-objects"
	dependsOn: ["linkerd-namespace"]
	properties: objects: [for o in _copy.chartObjects {o & {metadata: namespace: _ns}}]
}

// The roots Job's access: read the two anchors' Secrets by name, and write the one ConfigMap. RBAC can't narrow create
// to a name, so it may create any ConfigMap in linkerd.
_rootsAccess: {
	name: "linkerd-trust-roots-access"
	type: "k8s-objects"
	dependsOn: ["linkerd-namespace"]
	properties: objects: [{
		apiVersion: "v1"
		kind:       "ServiceAccount"
		metadata: {name: "linkerd-trust-roots", namespace: "vela-system"}
	}, {
		apiVersion: "rbac.authorization.k8s.io/v1"
		kind:       "Role"
		metadata: {name: "linkerd-trust-roots", namespace: _ns}
		rules: [
			{apiGroups: [""], resources: ["secrets"], resourceNames: [_anchor, "linkerd-previous-anchor"], verbs: ["get"]},
			{apiGroups: [""], resources: ["configmaps"], resourceNames: ["linkerd-identity-trust-roots"], verbs: ["get", "patch"]},
			{apiGroups: [""], resources: ["configmaps"], verbs: ["create"]},
		]
	}, {
		apiVersion: "rbac.authorization.k8s.io/v1"
		kind:       "RoleBinding"
		metadata: {name: "linkerd-trust-roots", namespace: _ns}
		roleRef: {apiGroup: "rbac.authorization.k8s.io", kind: "Role", name: "linkerd-trust-roots"}
		subjects: [{kind: "ServiceAccount", name: "linkerd-trust-roots", namespace: "vela-system"}]
	}]
}

// A cert-manager Certificate for a webhook's serving certificate, issued from the webhook CA.
#Webhook: {
	_name: string
	out: {
		apiVersion: "cert-manager.io/v1"
		kind:       "Certificate"
		metadata: {name: _name, namespace: _ns}
		spec: {
			secretName: "\(_name)-k8s-tls"
			commonName: "\(_name).\(_ns).svc"
			dnsNames: ["\(_name).\(_ns).svc"]
			duration:    "24h"
			renewBefore: "1h"
			issuerRef: {name: "linkerd-webhook-ca", kind: "Issuer"}
			privateKey: {algorithm: "ECDSA", encoding: "PKCS8", rotationPolicy: "Always"}
			usages: ["server auth"]
		}
	}
}

// The identity issuer and the webhooks' certificates, from cert-manager, as Linkerd's docs on rotating them set them
// up. None of these holds a key: cert-manager writes the Secrets. The identity issuer lives 48 hours and is renewed
// after 23, so a proxy's 24 hour certificate never outlives the issuer that signed it.
_certificates: {
	name: "linkerd-certificates"
	type: "k8s-objects"
	// The roots Job checks a running Linkerd's root before cert-manager may write its issuer.
	dependsOn: [_roots.name]
	properties: objects: [{
		apiVersion: "cert-manager.io/v1"
		kind:       "Issuer"
		metadata: {name: "linkerd-trust-anchor", namespace: _ns}
		spec: ca: secretName: _anchor
	}, {
		apiVersion: "cert-manager.io/v1"
		kind:       "Certificate"
		metadata: {name: "linkerd-identity-issuer", namespace: _ns}
		spec: {
			secretName: "linkerd-identity-issuer"
			commonName: "identity.\(_ns).cluster.local"
			dnsNames: ["identity.\(_ns).cluster.local"]
			isCA:        true
			duration:    "48h"
			renewBefore: "25h"
			issuerRef: {name: "linkerd-trust-anchor", kind: "Issuer"}
			privateKey: {algorithm: "ECDSA", size: 256, rotationPolicy: "Always"}
			usages: ["cert sign", "crl sign", "server auth", "client auth"]
		}
	}, {
		apiVersion: "cert-manager.io/v1"
		kind:       "Issuer"
		metadata: {name: "linkerd-self-signed", namespace: _ns}
		spec: selfSigned: {}
	}, {
		apiVersion: "cert-manager.io/v1"
		kind:       "Certificate"
		metadata: {name: "linkerd-webhook-ca", namespace: _ns}
		spec: {
			secretName: "linkerd-webhook-ca"
			commonName: "webhook.\(_ns).cluster.local"
			isCA:       true
			duration:   "8760h"
			issuerRef: {name: "linkerd-self-signed", kind: "Issuer"}
			privateKey: {algorithm: "ECDSA", size: 256, rotationPolicy: "Always"}
		}
	}, {
		apiVersion: "cert-manager.io/v1"
		kind:       "Issuer"
		metadata: {name: "linkerd-webhook-ca", namespace: _ns}
		spec: ca: secretName: "linkerd-webhook-ca"
	},
		(#Webhook & {_name: "linkerd-proxy-injector"}).out,
		(#Webhook & {_name: "linkerd-sp-validator"}).out,
		(#Webhook & {_name: "linkerd-policy-validator"}).out,
	]
}

_problems: [
	if parameter.highAvailability if parameter.replicas < 2 {
		"highAvailability needs replicas of 2 or more: a PodDisruptionBudget over one pod blocks every node drain"
	},
	// The mesh's identity chains to the anchor by name: a new name is a new root, which every running proxy refuses.
	if parameter.chartInstall if context.addon.previousParameters != _|_ if context.addon.previousParameters.trustAnchorSecret != _|_ if context.addon.previousParameters.trustAnchorSecret != _anchor {
		"trustAnchorSecret can't change once installed: the mesh trusts the root in linkerd/\(context.addon.previousParameters.trustAnchorSecret), and another one cuts every meshed pod off. Rotate the root as the guide says instead"
	},
]
// Addon templates take no errs, so a refusal is a conflict whose path is the message.
if len(_problems) > 0 {
	_refuse: "\(_problems[0])": true & false
}

// The chart's resources shape, {cpu: {request, limit}, memory: {request, limit}}, from a pod spec's.
#Resources: {
	in: {...}
	let Req = *in.requests | {}
	let Lim = *in.limits | {}
	out: {
		if Req.cpu != _|_ || Lim.cpu != _|_ {
			cpu: {
				if Req.cpu != _|_ {request: "\(Req.cpu)"}
				if Lim.cpu != _|_ {limit: "\(Lim.cpu)"}
			}
		}
		if Req.memory != _|_ || Lim.memory != _|_ {
			memory: {
				if Req.memory != _|_ {request: Req.memory}
				if Lim.memory != _|_ {limit: Lim.memory}
			}
		}
	}
}

let PullSecrets = [if parameter.imagePullSecrets != _|_ for s in parameter.imagePullSecrets {name: s}]
let Linux = {"kubernetes.io/os": "linux"}

// The control plane's values. Each parameter is a default, so the same key in values wins.
_controlPlane: {
	// The roots come from linkerd-identity-trust-roots and the issuer from cert-manager's Secret, so no key or
	// certificate is ever in the values.
	identity: {
		externalCA: true
		issuer: scheme: "kubernetes.io/tls"
	}
	// cert-manager issues the webhooks' certificates and its CA injector writes their CA bundles.
	proxyInjector: {externalSecret: true, injectCaFrom: "\(_ns)/linkerd-proxy-injector"}
	profileValidator: {externalSecret: true, injectCaFrom: "\(_ns)/linkerd-sp-validator"}
	policyValidator: {externalSecret: true, injectCaFrom: "\(_ns)/linkerd-policy-validator"}

	proxy: {
		defaultInboundPolicy: *parameter.defaultInboundPolicy | _
		if parameter.proxyResources != _|_ {resources: *(#Resources & {in: parameter.proxyResources}).out | _}
		if _registry != "" {image: name: *"\(_registry)/proxy" | _}
	}
	controllerReplicas: *parameter.replicas | _
	if parameter.cni {cniEnabled: *true | _}
	if parameter.monitoring {podMonitor: enabled: *true | _}

	// values-ha.yaml's settings, apart from its resources.
	if parameter.highAvailability {
		enablePodDisruptionBudget: *true | _
		enablePodAntiAffinity:     *true | _
		webhookFailurePolicy:      *"Fail" | _
		deploymentStrategy: rollingUpdate: {maxUnavailable: *1 | _, maxSurge: *"25%" | _}
		controller: podDisruptionBudget: maxUnavailable: *1 | _
	}
	if parameter.resources != _|_ {
		let R = (#Resources & {in: parameter.resources}).out
		destinationResources:   *R | _
		identityResources:      *R | _
		proxyInjectorResources: *R | _
		heartbeatResources:     *R | _
		spValidatorResources:   *R | _
		policyController: resources: *R | _
	}
	if parameter.nodeSelector != _|_ {nodeSelector: *(Linux & parameter.nodeSelector) | _}
	if parameter.tolerations != _|_ {tolerations: *parameter.tolerations | _}
	if parameter.nodeAffinity != _|_ {nodeAffinity: *parameter.nodeAffinity | _}
	if parameter.priorityClassName != _|_ {priorityClassName: *parameter.priorityClassName | _}
	if _registry != "" {
		controllerImage: *"\(_registry)/controller" | _
		debugContainer: image: name: *"\(_registry)/debug" | _
	}
	if len(PullSecrets) > 0 {imagePullSecrets: *PullSecrets | _}
}

_install: {
	// The CRDs linkerd-crds installs, for the owners check to read by name.
	crdNames: [
		"authorizationpolicies.policy.linkerd.io",
		"egressnetworks.policy.linkerd.io",
		"externalworkloads.workload.linkerd.io",
		"httplocalratelimitpolicies.policy.linkerd.io",
		"httproutes.policy.linkerd.io",
		"meshtlsauthentications.policy.linkerd.io",
		"networkauthentications.policy.linkerd.io",
		"serverauthorizations.policy.linkerd.io",
		"servers.policy.linkerd.io",
		"serviceprofiles.linkerd.io",
	]

	name:      "linkerd"
	namespace: _ns
	chart: {
		source:  "linkerd-control-plane"
		repoURL: "https://helm.linkerd.io/edge"
		version: parameter.version
		// The edge Linkerd 2.20 was built from; each chart's values have been checked from it on.
		minVersion: "2026.6.3"
	}
	// Linkerd's own release names, so a plain Helm install as Linkerd's docs give it is taken over in place.
	charts: [{
		name: "linkerd-crds"
		// The CRDs are in its templates, which every installer upgrades.
		crds: true
		// The gateway-api addon owns the Gateway API CRDs.
		values: installGatewayAPI: false
	}, if parameter.cni {
		name: "linkerd2-cni"
		values: {
			if _registry != "" {image: name: *"\(_registry)/cni-plugin" | _}
			if parameter.priorityClassName != _|_ {priorityClassName: *parameter.priorityClassName | _}
			if len(PullSecrets) > 0 {imagePullSecrets: *PullSecrets | _}
		}
	}, {
		name: "linkerd-control-plane"
		after: ["linkerd-crds", if parameter.cni {"linkerd2-cni"}]
		values: _controlPlane
		// cert-manager's CA injector writes the webhooks' CA bundles.
		ignoreDifferences: [{
			group: "admissionregistration.k8s.io"
			kind:  "MutatingWebhookConfiguration"
			jqPathExpressions: [".webhooks[]?.clientConfig.caBundle"]
		}, {
			group: "admissionregistration.k8s.io"
			kind:  "ValidatingWebhookConfiguration"
			jqPathExpressions: [".webhooks[]?.clientConfig.caBundle"]
		}]
	}]
	keepCRDs: parameter.keepCRDs
	chartsAfter: [
		"linkerd-namespace",
		if parameter.chartInstall && !_es for c in _copy.components if c.type == "task" {c.name},
		if parameter.chartInstall && _es for n in _secretSource.componentNames {n},
		_roots.name,
		"linkerd-certificates",
	]

	topologies: ["deploy-linkerd"]
	deploySteps: [{
		name: "linkerd-check"
		type: "linkerd-check"
		properties: policies: ["deploy-linkerd"]
	}, {
		name: "deploy"
		type: "deploy"
		properties: policies: ["linkerd-components", "deploy-linkerd"]
	}]
}

// The addon's own components, ahead of the charts.
_own: [if parameter.chartInstall for c in [
	_namespace,
	if !_es {_copyRole},
	for c in _copy.components {c},
	for c in _secretSource.components {c & {dependsOn: ["linkerd-namespace"]}},
	_rootsAccess,
	_roots,
	_certificates,
] {c}]

output: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	spec: {
		components: [for c in _own {c}, for c in _install.components {c}]
		policies: [
			for p in _install.policies {p},
			for p in _copy.policies {p},
			if parameter.chartInstall {
				type: "topology"
				name: "deploy-linkerd"
				properties: {
					if parameter.clusters != _|_ if len(parameter.clusters) > 0 {clusters: parameter.clusters}
					if parameter.clusters == _|_ || len(*parameter.clusters | []) == 0 {clusterLabelSelector: {}}
				}
			},
			if parameter.chartInstall {
				type: "override"
				name: "linkerd-components"
				properties: selector: [for c in _own {c.name}, for c in _install.components {c.name}]
			},
			if parameter.chartInstall {
				// The namespace holds the kept trust anchor, which a re-enable carries on with.
				type: "garbage-collect"
				name: "linkerd-keep-namespace"
				properties: rules: [{
					selector: {componentNames: ["linkerd-namespace"], resourceTypes: ["Namespace"]}
					strategy: "never"
				}, {
					// The roots Job's pods go with it.
					selector: {componentTypes: ["task"], resourceTypes: ["Job"]}
					propagation: "cascading"
				}]
			},
			if parameter.chartInstall {
				// A Linkerd installed before the addon made the namespace, and with Linkerd's cert-manager guide, the
				// issuers and certificates of these names: the addon takes them over.
				type: "take-over"
				name: "linkerd-take-over"
				properties: rules: [{selector: componentNames: ["linkerd-namespace", "linkerd-certificates"]}]
			},
		]
	}
}
