import "vela/test"

_repo: "https://helm.linkerd.io/edge"

// A helmchart component for one of Linkerd's charts, in the linkerd namespace.
_chart: {
	_source:  string
	_version: *"2026.12.3" | string
	out: {
		type: "helmchart"
		properties: {
			chart: {source: _source, repoURL: _repo, version: _version} @exact()
			release: {name: _source, namespace: "linkerd"} @exact()
		}
	}
}

// The crate's install: an Application holding the v1alpha1 line's two traits.
_crateDefs: properties: objects: [{
	kind: "Application"
	metadata: name: "crate-linkerd"
	spec: components: [{
		properties: objects: [{
			kind: "TraitDefinition"
			metadata: name: "linkerd-v1alpha1-mesh"
			spec: {crate: "linkerd", apiVersion: "v1alpha1", conflictsWith: ["istio-v1alpha1-mesh"] @exact()}
		}, {
			kind: "TraitDefinition"
			metadata: name: "linkerd-v1alpha1-authorization"
			spec: {crate: "linkerd", apiVersion: "v1alpha1"}
		}] @contains()
	}]
}]

// The copy of the trust anchor: a Job that copies vela-system's, or generates a root when there is none.
_copyJob: {
	name: =~"^linkerd-admin-copy-[0-9a-f]{10}$"
	type: "task"
	dependsOn: ["linkerd-admin-copy-access"] @exact()
	properties: env: [
		{name: "HOME", value: "/tmp"},
		{name: "SECRET", value: "linkerd-trust-anchor"},
		{name: "NAMESPACE", value: "linkerd"},
		{name: "ROLE", value: "linkerd-admin-copy"},
		{name: "KEYS", value: "tls.crt tls.key"},
		{name: "OUT", value: "/generated"},
	] @exact()
	// Kept: no owner, labelled to stay, never written again.
	properties: cmd: [_, _, =~#"addons\.oam\.dev/keep":"true""#]
	traits: [_, {properties: operations: [{
		op:   "add"
		path: "/spec/template/spec/initContainers"
		value: [{
			image: "smallstep/step-cli:0.31.0@sha256:107e8497646c0e7c06cc5b6fd6fa13b5d2001909df6d7da3706b8541ed42bddf"
			command: ["sh", "-c", "set -eu\nstep certificate create root.linkerd.cluster.local \"$OUT/tls.crt\" \"$OUT/tls.key\" --profile root-ca --no-password --insecure --not-after 87600h --kty EC --curve P-256"] @exact()
		}]
	}] @contains()}]
}

// The roots Job: reads the anchor, writes the bundle, after its access and the namespace.
_rootsJob: {
	name: =~"^linkerd-trust-roots-[0-9a-f]{10}$"
	type: "task"
	dependsOn: ["linkerd-trust-roots-access", "linkerd-namespace"] @exact()
	properties: {
		image: "alpine/k8s:1.35.10@sha256:6b9b607247ab8f0d0bd2d6173a0b842b4d173c652475c9a715eec0c7ef27eac5"
		env: [{name: "HOME", value: "/tmp"}, {name: "ANCHOR", value: "linkerd-trust-anchor"}, {name: "NAMESPACE", value: "linkerd"}] @exact()
		// Refuses a running Linkerd's bundle that doesn't hold the anchor, and keeps the ConfigMap from Helm.
		cmd: [_, _, =~"trusts another root than" & =~"exit 1" & =~#""helm.sh/resource-policy": "keep""#]
	}
	traits: [{type: "service-account", properties: name: "linkerd-trust-roots"}, {properties: operations: [
		{path: "/spec/backoffLimit", value: 1000},
		{path: "/spec/template/spec/securityContext", value: {runAsNonRoot: true, runAsUser: 65534, seccompProfile: type: "RuntimeDefault"} @exact()},
		{path: "/spec/template/spec/containers/0/securityContext", value: {allowPrivilegeEscalation: false, readOnlyRootFilesystem: true, capabilities: drop: ["ALL"]} @exact()},
		_,
		_,
	] @exact()}]
}

// The namespace, as the linkerd CLI makes it.
_namespace: {
	type: "k8s-objects"
	properties: objects: [{
		apiVersion: "v1"
		kind:       "Namespace"
		metadata: {
			name: "linkerd"
			annotations: {"linkerd.io/inject": "disabled"} @exact()
			labels: {
				"linkerd.io/is-control-plane":          "true"
				"config.linkerd.io/admission-webhooks": "disabled"
				"linkerd.io/control-plane-ns":         "linkerd"
				"pod-security.kubernetes.io/enforce":  "privileged"
			} @exact()
		} @exact()
	}] @exact()
}

// The copy's Role in linkerd, once the namespace is there.
_copyRole: {
	type: "k8s-objects"
	dependsOn: ["linkerd-namespace"] @exact()
	properties: objects: [{
		kind: "Role"
		metadata: {name: "linkerd-admin-copy", namespace: "linkerd"}
		rules: [{resourceNames: ["linkerd-trust-anchor", "linkerd-trust-anchor-generated"], verbs: ["get", "update", "patch"]}, _, _] @exact()
	}, {
		kind: "RoleBinding"
		metadata: {name: "linkerd-admin-copy", namespace: "linkerd"}
	}] @exact()
}

_webhookCert: {
	_name: string
	out: {
		apiVersion: "cert-manager.io/v1"
		kind:       "Certificate"
		metadata: {name: _name, namespace: "linkerd"} @exact()
		spec: {
			secretName: "\(_name)-k8s-tls"
			commonName: "\(_name).linkerd.svc"
			dnsNames: ["\(_name).linkerd.svc"] @exact()
			duration:    "24h"
			renewBefore: "1h"
			issuerRef: {name: "linkerd-webhook-ca", kind: "Issuer"} @exact()
			privateKey: {algorithm: "ECDSA", encoding: "PKCS8", rotationPolicy: "Always"} @exact()
			usages: ["server auth"] @exact()
		} @exact()
	} @exact()
}

// Every certificate object, whole: issuers and Certificates only, never a key.
_certificates: {
	type: "k8s-objects"
	dependsOn: [=~"^linkerd-trust-roots-[0-9a-f]{10}$"]
	properties: objects: [{
		apiVersion: "cert-manager.io/v1"
		kind:       "Issuer"
		metadata: {name: "linkerd-trust-anchor", namespace: "linkerd"} @exact()
		spec: {ca: {secretName: "linkerd-trust-anchor"} @exact()} @exact()
	}, {
		apiVersion: "cert-manager.io/v1"
		kind:       "Certificate"
		metadata: {name: "linkerd-identity-issuer", namespace: "linkerd"} @exact()
		spec: {
			secretName: "linkerd-identity-issuer"
			commonName: "identity.linkerd.cluster.local"
			dnsNames: ["identity.linkerd.cluster.local"] @exact()
			isCA:        true
			duration:    "48h"
			renewBefore: "25h"
			issuerRef: {name: "linkerd-trust-anchor", kind: "Issuer"} @exact()
			privateKey: {algorithm: "ECDSA", size: 256, rotationPolicy: "Always"} @exact()
			usages: ["cert sign", "crl sign", "server auth", "client auth"] @exact()
		} @exact()
	}, {
		kind: "Issuer"
		metadata: name: "linkerd-self-signed"
		spec: {selfSigned: {}} @exact()
	}, {
		kind: "Certificate"
		metadata: name: "linkerd-webhook-ca"
		spec: {isCA: true, secretName: "linkerd-webhook-ca", issuerRef: name: "linkerd-self-signed"}
	}, {
		kind: "Issuer"
		metadata: name: "linkerd-webhook-ca"
		spec: {ca: {secretName: "linkerd-webhook-ca"} @exact()} @exact()
	},
		(_webhookCert & {_name: "linkerd-proxy-injector"}).out,
		(_webhookCert & {_name: "linkerd-sp-validator"}).out,
		(_webhookCert & {_name: "linkerd-policy-validator"}).out,
	] @exact()
}

// The control plane's values the addon always sets: trust from outside the chart, webhooks' certificates from
// cert-manager.
_trustValues: {
	identity: {externalCA: true, issuer: {scheme: "kubernetes.io/tls"} @exact()} @exact()
	proxyInjector: {externalSecret: true, injectCaFrom: "linkerd/linkerd-proxy-injector"} @exact()
	profileValidator: {externalSecret: true, injectCaFrom: "linkerd/linkerd-sp-validator"} @exact()
	policyValidator: {externalSecret: true, injectCaFrom: "linkerd/linkerd-policy-validator"} @exact()
}

_steps: [
	{name: "install-owners", properties: {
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
		] @exact()
	}},
	{name: "linkerd-check", type: "linkerd-check", properties: {policies: ["deploy-linkerd"]} @exact()},
	{name: "deploy", type: "deploy", properties: {policies: ["linkerd-components", "deploy-linkerd"] @exact()}},
]

"by default installs Linkerd edge 2026.12.3 on every cluster, with a kept trust anchor and cert-manager's issuer": test.#AddonRender & {
	addon: ".."
	expect: {
		components: {
			"crate-linkerd":     _crateDefs
			"linkerd-namespace": _namespace
			"linkerd-admin-copy-role": _copyRole
			"linkerd-admin-copy-access": properties: objects: [
				{kind: "ServiceAccount", metadata: {name: "linkerd-admin-copy", namespace: "vela-system"}},
				{kind: "Role", rules: [{resourceNames: ["linkerd-trust-anchor"], verbs: ["get"]}] @exact()},
				{kind: "RoleBinding"},
			] @exact()
			"linkerd-trust-roots-access": {
				dependsOn: ["linkerd-namespace"] @exact()
				properties: objects: [
					{kind: "ServiceAccount", metadata: {name: "linkerd-trust-roots", namespace: "vela-system"} @exact()},
					{kind: "Role", metadata: {name: "linkerd-trust-roots", namespace: "linkerd"} @exact(), rules: [
						{apiGroups: [""], resources: ["secrets"], resourceNames: ["linkerd-trust-anchor", "linkerd-previous-anchor"] @exact(), verbs: ["get"] @exact()},
						{apiGroups: [""], resources: ["configmaps"], resourceNames: ["linkerd-identity-trust-roots"] @exact(), verbs: ["get", "patch"] @exact()},
						{apiGroups: [""], resources: ["configmaps"], verbs: ["create"] @exact()},
					] @exact()},
					{kind: "RoleBinding", metadata: {name: "linkerd-trust-roots", namespace: "linkerd"}, subjects: [{kind: "ServiceAccount", name: "linkerd-trust-roots", namespace: "vela-system"}] @exact()},
				] @exact()
			}
			"linkerd-certificates": _certificates
			"linkerd-crds": (_chart & {_source: "linkerd-crds"}).out & {
				dependsOn: ["linkerd-namespace", =~"^linkerd-admin-copy-", =~"^linkerd-trust-roots-", "linkerd-certificates"] @exact()
				properties: values: {installGatewayAPI: false} @exact()
			}
			"linkerd-control-plane": (_chart & {_source: "linkerd-control-plane"}).out & {
				dependsOn: ["linkerd-crds"] @exact()
				properties: values: _trustValues & {
					proxy: {defaultInboundPolicy: "all-unauthenticated"} @exact()
					controllerReplicas: 1
				} @exact()
			}
			"linkerd2-cni"?: _|_
		}
		application: spec: {
			components: [_copyJob, _rootsJob] @contains()
			policies: [
				{type: "topology", name: "deploy-linkerd", properties: {clusterLabelSelector: {}} @exact()},
				{type: "override", name: "linkerd-components", properties: selector: [
					"linkerd-namespace", "linkerd-admin-copy-role", "linkerd-admin-copy-access", =~"^linkerd-admin-copy-[0-9a-f]{10}$", "linkerd-trust-roots-access",
					=~"^linkerd-trust-roots-[0-9a-f]{10}$", "linkerd-certificates", "linkerd-crds", "linkerd-control-plane",
				] @exact()},
				{type: "garbage-collect", name: "linkerd-keep-namespace", properties: rules: [
					{selector: {componentNames: ["linkerd-namespace"], resourceTypes: ["Namespace"]} @exact(), strategy: "never"},
					{selector: {componentTypes: ["task"], resourceTypes: ["Job"]} @exact(), propagation: "cascading"},
				] @exact()},
				{type: "take-over", name: "linkerd-take-over", properties: rules: [{selector: {componentNames: ["linkerd-namespace", "linkerd-certificates"] @exact()}}] @exact()},
				{type: "garbage-collect", name: "linkerd-keep-crds"},
				{name: "linkerd-admin-copy-clean-up", type: "garbage-collect"},
			] @contains()
			workflow: steps: [for s in _steps {s}, {name: "crate-linkerd"}] @exact()
		}
	}
}

"no key, certificate or trust bundle in anything the addon applies": test.#AddonRender & {
	addon: ".."
	parameter: {proxyResources: requests: cpu: "10m"}
	expect: components: "linkerd-control-plane": properties: values: {
		identityTrustAnchorsPEM?: _|_
		identity: issuer: tls?: _|_
		proxyInjector: {crtPEM?: _|_, keyPEM?: _|_, caBundle?: _|_}
		profileValidator: {crtPEM?: _|_, keyPEM?: _|_, caBundle?: _|_}
		policyValidator: {crtPEM?: _|_, keyPEM?: _|_, caBundle?: _|_}
	}
	expect: application: spec: components: [{properties: objects: [{kind: "Secret" | "ConfigMap"}] @contains()}] @contains() @not()
}

"chartInstall false installs the definitions alone: no copy, no Job, no namespace": test.#AddonRender & {
	addon: ".."
	parameter: chartInstall: false
	expect: {
		components: {
			"crate-linkerd":         _crateDefs
			"linkerd-namespace"?:    _|_
			"linkerd-certificates"?: _|_
			"linkerd-control-plane"?: _|_
			"linkerd-admin-copy-access"?: _|_
		}
		application: spec: components: [{type: "task"}] @contains() @not()
		application: spec: policies?: [] | *[]
	}
}

"flux: a HelmRelease per chart, the control plane after the CRDs, all after the trust objects": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "flux"
	expect: components: {
		"linkerd-crds": {
			dependsOn: ["linkerd-namespace", =~"^linkerd-admin-copy-", =~"^linkerd-trust-roots-", "linkerd-certificates"] @exact()
			properties: objects: [
				{kind: "HelmRepository", spec: url: _repo},
				{kind: "HelmRelease", metadata: name: "linkerd-crds", spec: {targetNamespace: "linkerd", chart: spec: {chart: "linkerd-crds", version: "2026.12.3"}}},
			] @exact()
		}
		"linkerd-control-plane": {
			dependsOn: ["linkerd-crds"] @exact()
			properties: objects: [
				{kind: "HelmRelease", metadata: name: "linkerd-control-plane", spec: {dependsOn: [{name: "linkerd-crds", namespace: "vela-system"}] @exact(), values: _trustValues}},
			] @exact()
		}
	}
	// The control plane goes before the CRDs on disable, and the trust objects after both.
	expect: application: spec: policies: [{name: "linkerd-gc-order", type: "garbage-collect", properties: order: "dependency"}] @contains()
}

"argo: an Application per chart, ignoring the CA bundles cert-manager injects": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "argo"
	expect: components: {
		"linkerd-crds": properties: objects: [
			{kind: "Application", metadata: name: "linkerd-crds", spec: ignoreDifferences?: _|_},
		] @exact()
		"linkerd-control-plane": {
			dependsOn: ["linkerd-crds"] @exact()
			properties: objects: [
				{kind: "Application", metadata: name: "linkerd-control-plane", spec: {
					ignoreDifferences: [
						{kind: "MutatingWebhookConfiguration", jqPathExpressions: [".webhooks[]?.clientConfig.caBundle"]},
						{kind: "ValidatingWebhookConfiguration", jqPathExpressions: [".webhooks[]?.clientConfig.caBundle"]},
					] @exact()
					syncPolicy: syncOptions: ["CreateNamespace=true", "ServerSideApply=true", "RespectIgnoreDifferences=true"] @exact()
				}},
			] @exact()
		}
	}
}

"a range within one year": test.#AddonRender & {
	addon: ".."
	parameter: version: "~2026.12.0"
	expect: components: "linkerd-control-plane": properties: chart: version: "~2026.12.0"
}

"refuses a range across years": test.#AddonRender & {
	addon: ".."
	parameter: version: ">=2026.12.0 <2028.0.0"
	expect: error: =~"spans more than one major"
}

"refuses a chart older than 2026.6.3": test.#AddonRender & {
	addon: ".."
	parameter: version: "2026.5.1"
	expect: error: =~"version 2026\\.5\\.1 is older than 2026\\.6\\.3"
}

"refuses releaseName, as the charts keep their own names": test.#AddonRender & {
	addon: ".."
	parameter: releaseName: "linkerd"
	expect: error: =~"releaseName names one release, and this addon installs 2 charts"
}

"trustAnchorSecret names the Secret copied, the issuer's CA and what the roots Job reads": test.#AddonRender & {
	addon: ".."
	parameter: trustAnchorSecret: "mesh-root"
	expect: {
		components: "linkerd-admin-copy-access": properties: objects: [_, {rules: [{resourceNames: ["mesh-root"]}]}, _]
		components: "linkerd-certificates": properties: objects: [{spec: ca: secretName: "mesh-root"}, ...]
		components: "linkerd-trust-roots-access": properties: objects: [_, {rules: [{resourceNames: ["mesh-root", "linkerd-previous-anchor"] @exact()}, _, _]}, _]
		application: spec: components: [{name: =~"^linkerd-trust-roots-", properties: env: [_, {name: "ANCHOR", value: "mesh-root"}, _]}] @contains()
	}
}

"refuses a new trustAnchorSecret on an installed addon, as the mesh trusts the old root": test.#AddonRender & {
	addon: ".."
	previousVersion: "1.0.0"
	previousParameters: trustAnchorSecret: "linkerd-trust-anchor"
	parameter: trustAnchorSecret: "mesh-root"
	expect: error: =~"trustAnchorSecret can't change once installed: the mesh trusts the root in linkerd/linkerd-trust-anchor"
}

"external-secrets keeps the anchor from the store: no copy, an ExternalSecret the charts wait for": test.#AddonRender & {
	addon: ".."
	parameter: {
		secretSource: "external-secrets"
		secretStore: name: "platform"
		trustAnchor: {certificate: {key: "linkerd/root", property: "crt"}, privateKey: {key: "linkerd/root", property: "key"}}
	}
	expect: {
		components: {
			"linkerd-trust-anchor-secret-source": {
				dependsOn: ["linkerd-namespace"] @exact()
				properties: objects: [{
					kind: "ExternalSecret"
					metadata: {name: "linkerd-trust-anchor", namespace: "linkerd"}
					spec: {
						target: {name: "linkerd-trust-anchor", template: type: "kubernetes.io/tls"}
						data: [
							{secretKey: "tls.crt", remoteRef: {key: "linkerd/root", property: "crt"} @exact()},
							{secretKey: "tls.key", remoteRef: {key: "linkerd/root", property: "key"} @exact()},
						] @exact()
					}
				}]
			}
			"linkerd-admin-copy-access"?: _|_
			"linkerd-admin-copy-role"?:   _|_
			"linkerd-crds": dependsOn: ["linkerd-namespace", "linkerd-trust-anchor-secret-source", =~"^linkerd-trust-roots-", "linkerd-certificates"] @exact()
		}
		application: spec: components: [{name: =~"^linkerd-admin-copy-"}] @contains() @not()
	}
}

"defaultInboundPolicy is every proxy's default": test.#AddonRender & {
	addon: ".."
	parameter: defaultInboundPolicy: "all-authenticated"
	expect: components: "linkerd-control-plane": properties: values: proxy: defaultInboundPolicy: "all-authenticated"
}

"proxyResources in the chart's shape": test.#AddonRender & {
	addon: ".."
	parameter: proxyResources: {requests: {cpu: "20m", memory: "32Mi"}, limits: memory: "128Mi"}
	expect: components: "linkerd-control-plane": properties: values: proxy: resources: {
		cpu: {request: "20m"} @exact()
		memory: {request: "32Mi", limit: "128Mi"} @exact()
	} @exact()
}

"cni installs the CNI chart ahead of the control plane, which then skips proxy-init's NET_ADMIN": test.#AddonRender & {
	addon: ".."
	parameter: cni: true
	expect: components: {
		"linkerd2-cni": (_chart & {_source: "linkerd2-cni"}).out & {properties: values: {} @exact()}
		"linkerd-control-plane": {
			dependsOn: ["linkerd-crds", "linkerd2-cni"] @exact()
			properties: values: cniEnabled: true
		}
	}
}

"monitoring turns on the chart's PodMonitors": test.#AddonRender & {
	addon: ".."
	parameter: monitoring: true
	expect: components: "linkerd-control-plane": properties: values: podMonitor: {enabled: true} @exact()
}

"replicas sets every controller's": test.#AddonRender & {
	addon: ".."
	parameter: replicas: 3
	expect: components: "linkerd-control-plane": properties: values: controllerReplicas: 3
}

"highAvailability takes values-ha.yaml's settings but its resources": test.#AddonRender & {
	addon: ".."
	parameter: {replicas: 3, highAvailability: true}
	expect: components: "linkerd-control-plane": properties: values: {
		enablePodDisruptionBudget: true
		enablePodAntiAffinity:     true
		webhookFailurePolicy:      "Fail"
		deploymentStrategy: {rollingUpdate: {maxUnavailable: 1, maxSurge: "25%"} @exact()} @exact()
		controller: {podDisruptionBudget: {maxUnavailable: 1} @exact()} @exact()
		destinationResources?: _|_
	}
}

"refuses highAvailability on one replica": test.#AddonRender & {
	addon: ".."
	parameter: highAvailability: true
	expect: error: =~"highAvailability needs replicas of 2 or more"
}

"keepCRDs false lets the CRDs go on disable": test.#AddonRender & {
	addon: ".."
	parameter: keepCRDs: false
	expect: application: spec: policies: [{name: "linkerd-keep-crds"}] @contains() @not()
}

"resources on every control plane container, in the chart's shape": test.#AddonRender & {
	addon: ".."
	parameter: resources: {requests: {cpu: 0.1, memory: "64Mi"}, limits: memory: "256Mi"}
	let R = {cpu: {request: "0.1"} @exact(), memory: {request: "64Mi", limit: "256Mi"} @exact()}
	expect: components: "linkerd-control-plane": properties: values: {
		destinationResources:   R
		identityResources:      R
		proxyInjectorResources: R
		heartbeatResources:     R
		spValidatorResources:   R
		policyController: resources: R
	}
}

"pods: node selector over the chart's linux, tolerations, node affinity and priority class": test.#AddonRender & {
	addon: ".."
	parameter: {
		nodeSelector: pool: "system"
		tolerations: [{key: "dedicated", operator: "Equal", value: "mesh", effect: "NoSchedule"}]
		nodeAffinity: requiredDuringSchedulingIgnoredDuringExecution: nodeSelectorTerms: [{matchExpressions: [{key: "zone", operator: "In", values: ["a"]}]}]
		priorityClassName: "system-cluster-critical"
		cni: true
	}
	expect: components: {
		"linkerd-control-plane": properties: values: {
			nodeSelector: {"kubernetes.io/os": "linux", pool: "system"} @exact()
			tolerations: [{key: "dedicated", operator: "Equal", value: "mesh", effect: "NoSchedule"}] @exact()
			nodeAffinity: requiredDuringSchedulingIgnoredDuringExecution: nodeSelectorTerms: [{matchExpressions: [{key: "zone", operator: "In", values: ["a"]}]}]
			priorityClassName: "system-cluster-critical"
		}
		// The CNI plugin runs on every node.
		"linkerd2-cni": properties: values: {priorityClassName: "system-cluster-critical"} @exact()
	}
}

"imageRegistry on every image, and pull secrets on every chart": test.#AddonRender & {
	addon: ".."
	parameter: {imageRegistry: "registry.example.com/linkerd/", imagePullSecrets: ["regcred"], cni: true}
	expect: components: {
		"linkerd-control-plane": properties: values: {
			controllerImage: "registry.example.com/linkerd/controller"
			proxy: image: {name: "registry.example.com/linkerd/proxy"} @exact()
			debugContainer: image: {name: "registry.example.com/linkerd/debug"} @exact()
			imagePullSecrets: [{name: "regcred"}] @exact()
		}
		"linkerd2-cni": properties: values: {image: {name: "registry.example.com/linkerd/cni-plugin"} @exact(), imagePullSecrets: [{name: "regcred"}]} @exact()
	}
}

"clusters places Linkerd on those clusters": test.#AddonRender & {
	addon: ".."
	parameter: clusters: ["eu-1", "us-1"]
	expect: application: spec: policies: [{type: "topology", name: "deploy-linkerd", properties: {clusters: ["eu-1", "us-1"]} @exact()}] @contains()
}

"values win over a parameter, keyed by chart": test.#AddonRender & {
	addon: ".."
	parameter: {replicas: 2, values: "linkerd-control-plane": {controllerReplicas: 5, proxy: logLevel: "debug"}}
	expect: components: "linkerd-control-plane": properties: values: {
		controllerReplicas: 5
		proxy: {logLevel: "debug", defaultInboundPolicy: "all-unauthenticated"} @exact()
		identity: externalCA: true
	}
}

"values keyed by something other than a chart are refused": test.#AddonRender & {
	addon: ".."
	parameter: values: controllerReplicas: 5
	expect: error: =~"values is keyed by chart on this addon: controllerReplicas is not one of linkerd-crds, linkerd-control-plane"
}
