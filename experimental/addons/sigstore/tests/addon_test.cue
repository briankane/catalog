import "vela/test"

_a: addon: ".."

// In the order the controller leaves it: its own expression first, which Argo CD would otherwise see as a change.
_selector: {matchExpressions: [
	{key: "webhooks.knative.dev/exclude", operator: "DoesNotExist"},
	{key: "policy.sigstore.dev/exclude", operator: "DoesNotExist"},
	{key: "kubernetes.io/metadata.name", operator: "NotIn", values: ["kube-system", "kube-public", "kube-node-lease", "vela-system", "cosign-system"]},
] @exact()
}

// --- the chart ---

"installs the chart in cosign-system, its CRDs with it, and the paired controller by digest": test.#AddonRender & _a & {
	expect: components: "policy-controller": properties: {
		chart: {source: "policy-controller", repoURL: "https://sigstore.github.io/helm-charts", version: "0.10.8"}
		release: {name: "policy-controller", namespace: "cosign-system"}
		values: {
			installCRDs?: _|_
			webhook: {
				image: {
					repository: "ghcr.io/sigstore/policy-controller/policy-controller"
					version:    "sha256:0492bb264fb1d9bdc8e3f343ef542cc85b7dd7c7fd8d9524b453c2bd31a1d128"
				} @exact()
			}
			cosign: cosignPub: ""
		}
	}
}

"checks every namespace but the system ones, failing closed, with two replicas and a disruption budget": test.#AddonRender & _a & {
	expect: components: "policy-controller": properties: values: webhook: {
		namespaceSelector: _selector @exact()
		failurePolicy:     "Fail"
		replicaCount:      2
		podDisruptionBudget: {enabled: true, minAvailable: 1} @exact()
		configData: {"no-match-policy": "allow"} @exact()
		webhookTimeoutSeconds: {defaulting: 10, validating: 10} @exact()
		registryCaBundle?: _|_
		resources?:        _|_
		affinity?:         _|_
		priorityClass?:    _|_
	}
}

"the webhook timeouts follow timeoutSeconds": test.#AddonRender & _a & {
	parameter: timeoutSeconds: 5
	expect: components: "policy-controller": properties: values: {
		webhook: webhookTimeoutSeconds: {defaulting: 5, validating: 5}
		cosign: webhookTimeoutSeconds: {mutating: 5, validating: 5}
	}
}

"labelledNamespaces checks only namespaces labelled for it, never the system ones": test.#AddonRender & _a & {
	parameter: scope: "labelledNamespaces"
	expect: components: "policy-controller": properties: values: webhook: namespaceSelector: {matchExpressions: [
		{key: "webhooks.knative.dev/exclude", operator: "DoesNotExist"},
		{key: "policy.sigstore.dev/include", operator: "In", values: ["true"]},
		{key: "policy.sigstore.dev/exclude", operator: "DoesNotExist"},
		{key: "kubernetes.io/metadata.name", operator: "NotIn", values: ["kube-system", "kube-public", "kube-node-lease", "vela-system", "cosign-system"]},
	] @exact()
	}
}

"excludeNamespaces adds to the system ones, once each": test.#AddonRender & _a & {
	parameter: excludeNamespaces: ["monitoring", "vela-system", "flux-system"]
	expect: components: "policy-controller": properties: values: webhook: namespaceSelector: matchExpressions: [_, _, {
		values: ["kube-system", "kube-public", "kube-node-lease", "vela-system", "cosign-system", "monitoring", "flux-system"] @exact()
	}]
}

"noMatch and failurePolicy reach the controller": test.#AddonRender & _a & {
	parameter: {noMatch: "deny", failurePolicy: "Ignore"}
	expect: components: "policy-controller": properties: values: webhook: {
		failurePolicy: "Ignore"
		configData: "no-match-policy": "deny"
	}
}

"one replica without high availability turns the disruption budget off": test.#AddonRender & _a & {
	parameter: {replicas: 1, highAvailability: false}
	expect: components: "policy-controller": properties: values: webhook: {
		replicaCount: 1
		podDisruptionBudget: enabled: false
	}
}

"refuses high availability on one replica": test.#AddonRender & _a & {
	parameter: replicas: 1
	expect: error:       =~"highAvailability needs replicas 2 or more"
}

"registryCA, monitoring and the pod settings reach the chart": test.#AddonRender & _a & {
	parameter: {
		registryCA: name: "registry-ca"
		monitoring: true
		resources: requests: {cpu: "200m", memory: "256Mi"}
		nodeSelector: role: "system"
		tolerations: [{key: "dedicated", operator: "Equal", value: "system", effect: "NoSchedule"}]
		affinity: nodeAffinity: requiredDuringSchedulingIgnoredDuringExecution: nodeSelectorTerms: [{matchExpressions: [{key: "role", operator: "In", values: ["system"]}]}]
		priorityClassName: "system-cluster-critical"
		imagePullSecrets: ["ghcr"]
	}
	expect: components: "policy-controller": properties: values: {
		webhook: {
			registryCaBundle: {name: "registry-ca", key: "ca.crt"} @exact()
			resources: {requests: {cpu: "200m", memory: "256Mi"}} @exact()
			affinity: nodeAffinity: requiredDuringSchedulingIgnoredDuringExecution: nodeSelectorTerms: [{matchExpressions: [{key: "role"}]}]
			priorityClass: "system-cluster-critical"
		}
		serviceMonitor: enabled: true
		commonNodeSelector: {role: "system"} @exact()
		commonTolerations: [{key: "dedicated", effect: "NoSchedule"}]
		imagePullSecrets: [{name: "ghcr"}] @exact()
	}
}

"imageRegistry pulls the same digest from a mirror": test.#AddonRender & _a & {
	parameter: imageRegistry: "registry.example.com/"
	expect: components: "policy-controller": properties: values: webhook: image: {
		repository: "registry.example.com/sigstore/policy-controller/policy-controller"
		version:    "sha256:0492bb264fb1d9bdc8e3f343ef542cc85b7dd7c7fd8d9524b453c2bd31a1d128"
	}
}

"pins the chart's post-delete hook image": test.#AddonRender & _a & {
	expect: components: "policy-controller": properties: values: leasescleanup: {
		image: {
			repository: "alpine/k8s"
			version:    "sha256:6b9b607247ab8f0d0bd2d6173a0b842b4d173c652475c9a715eec0c7ef27eac5"
		} @exact()
	}
}

"values win over a parameter's mapping": test.#AddonRender & _a & {
	parameter: values: webhook: replicaCount: 3
	expect: components: "policy-controller": properties: values: webhook: replicaCount: 3
}

// --- what values may not set ---

"refuses a namespace selector through values": test.#AddonRender & _a & {
	parameter: values: webhook: namespaceSelector: matchLabels: team: "a"
	expect: error: =~"values.webhook.namespaceSelector would replace the namespaces the addon keeps out of scope"
}

"refuses another controller image through values": test.#AddonRender & _a & {
	parameter: values: webhook: image: version: "v0.13.1"
	expect: error: =~"values.webhook.image would run a controller other than the one this addon pairs"
}

"refuses renamed webhooks through values": test.#AddonRender & _a & {
	parameter: values: cosign: webhookName: "policy.example.com"
	expect: error: =~"rename the webhooks this addon's checks and disable read by name"
}

"refuses renamed CRD webhooks through values": test.#AddonRender & _a & {
	parameter: values: webhook: webhookNames: defaulting: "x.example.com"
	expect: error: =~"rename the webhooks this addon's checks and disable read by name"
}

// --- versions ---

"refuses a chart version it hasn't paired a controller with": test.#AddonRender & _a & {
	parameter: version: "0.10.9"
	expect: error:      =~"version 0.10.9 is not a policy-controller chart this addon pairs a controller with: it knows 0.10.8"
}

"refuses a version below the oldest chart it maps": test.#AddonRender & _a & {
	parameter: version: "0.10.5"
	expect: error:      =~"0.10.5"
}

"refuses a version range, which can't be paired with a controller": test.#AddonRender & _a & {
	parameter: version: "~0.10.8"
	expect: error:      =~"version ~0.10.8 is a range: give an exact chart version, as this addon pairs each with the controller it runs"
}

// --- the CRDs, the namespace and the order ---

"the chart installs its own CRDs, which it templates whatever installCRDs says, and disabling deletes them": test.#AddonRender & _a & {
	expect: {
		components: "policy-controller": properties: options?: _|_
		application: spec: {
			components: [{name: =~"crds"}] @contains() @not()
			policies: [{name: "policy-controller-keep-crds"}] @contains() @not()
		}
	}
}

"the namespace is a component of its own, which the chart waits for and outlives": test.#AddonRender & _a & {
	expect: components: {
		"sigstore-namespace": {
			type: "k8s-objects"
			properties: {
				objects: [{apiVersion: "v1", kind: "Namespace", metadata: {name: "cosign-system"} @exact()}] @exact()
			}
		}
		"policy-controller": {
			dependsOn: ["sigstore-namespace"] @exact()
		}
	}
	expect: application: spec: {
		policies: [{
			type: "garbage-collect"
			properties: order: "dependency"
		}] @contains()
	}
}

// A plain helm install --create-namespace leaves cosign-system owned by no Application.
"takes over the cosign-system Namespace a plain Helm install made": test.#AddonRender & _a & {
	expect: application: spec: policies: [{
		type: "take-over"
		properties: rules: [{selector: {componentNames: ["sigstore-namespace"], resourceTypes: ["Namespace"]} @exact()}] @exact()
	}] @contains()
}

"takes over no Namespace without the chart install": test.#AddonRender & _a & {
	parameter: chartInstall: false
	expect: application: spec: policies: [{properties: rules: [{selector: componentNames: ["sigstore-namespace"]}]}] @contains() @not()
}

"names both CRDs for the owners check": test.#AddonRender & _a & {
	expect: application: spec: workflow: {
		steps: [{
			name: "install-owners"
			properties: {
				crdNames: ["clusterimagepolicies.policy.sigstore.dev", "trustroots.policy.sigstore.dev"] @exact()
			}
		}] @contains()
	}
}

"checks for another policy-controller, deploys in one step, waits for the webhook, then the crate": test.#AddonRender & _a & {
	expect: application: spec: workflow: {
		steps: [
			{name: "install-owners"},
			{name: "guard"},
			{name: "guard-clean-up"},
			{name: "deploy", properties: policies: ["deploy-sigstore", "sigstore-install"]},
			{name: "verify"},
			{name: "verify-clean-up"},
			{name: "crate-sigstore"},
		] @exact()
	}
}

// --- disable ---

"the in-use guard refuses deleting its marker while a ClusterImagePolicy or TrustRoot exists": test.#AddonRender & _a & {
	expect: components: {
		"sigstore-in-use-guard": {
			dependsOn: ["policy-controller"] @exact()
			properties: {
				objects: [{
					kind: "ValidatingAdmissionPolicy"
					metadata: name: "sigstore-in-use-clusterimagepolicies"
					spec: {
						failurePolicy: "Fail"
						paramKind: {apiVersion: "policy.sigstore.dev/v1alpha1", kind: "ClusterImagePolicy"} @exact()
						matchConstraints: resourceRules: [{operations: ["DELETE"], resources: ["configmaps"], resourceNames: ["sigstore-in-use"]}]
						validations: [{expression: "false", messageExpression: =~"^'ClusterImagePolicy ' \\+ params.metadata.name \\+ ' exists: .* Delete it, and the disable finishes on its own'$"}] @exact()
					}
				}, {
					kind: "ValidatingAdmissionPolicyBinding"
					metadata: name: "sigstore-in-use-clusterimagepolicies"
					spec: {
						validationActions: ["Deny"]
						paramRef: {selector: {}, parameterNotFoundAction: "Allow"} @exact()
						matchResources: namespaceSelector: {
							matchLabels: {"kubernetes.io/metadata.name": "cosign-system"} @exact()
						}
					}
				}, {
					kind: "ValidatingAdmissionPolicy"
					spec: paramKind: kind: "TrustRoot"
				}, {kind: "ValidatingAdmissionPolicyBinding"}] @exact()
			}
		}
		"sigstore-in-use": {
			dependsOn: ["sigstore-in-use-guard", "policy-controller"] @exact()
			properties: objects: [{kind: "ConfigMap", metadata: {name: "sigstore-in-use", namespace: "cosign-system"}}]
		}
	}
}

// --- installers ---

"installs with Flux": test.#AddonRender & _a & {
	parameter: installWith: "flux"
	expect: components: "policy-controller": {
		type: "k8s-objects"
		properties: objects: [_, {
			kind: "HelmRelease"
			spec: {
				chart: spec: version: "0.10.8"
				install: crds: "CreateReplace"
				// Disabling deletes the templated CRDs, as on vela.
				postRenderers?: _|_
				values: webhook: failurePolicy: "Fail"
			}
		}]
	}
}

"installs with Argo CD, which leaves what the controller writes at run time alone": test.#AddonRender & _a & {
	parameter: installWith: "argo"
	expect: components: "policy-controller": properties: objects: [{
		kind: "Application"
		spec: {
			source: helm: {skipCrds?: _|_, values: =~"no-match-policy: allow"}
			ignoreDifferences: [
				{group: "admissionregistration.k8s.io", kind: "MutatingWebhookConfiguration", jqPathExpressions: [".webhooks[]?.clientConfig", ".webhooks[]?.rules"]},
				{group: "admissionregistration.k8s.io", kind: "ValidatingWebhookConfiguration", jqPathExpressions: [".webhooks[]?.clientConfig", ".webhooks[]?.rules"]},
				{kind: "Secret", name: "webhook-certs", jsonPointers: ["/data"]},
			] @exact()
			syncPolicy: syncOptions: ["CreateNamespace=true", "ServerSideApply=true", "RespectIgnoreDifferences=true"]
		}
	}]
}

"chartInstall false installs the definitions alone": test.#AddonRender & _a & {
	parameter: chartInstall: false
	expect: application: spec: {
		components: [{name: =~"^(policy-controller|sigstore-namespace|sigstore-in-use)"}] @contains() @not()
	}
}

"the application policy installs only when asked": test.#AddonRender & _a & {
	expect: application: spec: {
		components: [{name: "sigstore-require-signed-images"}] @contains() @not()
	}
}

"clusters sets the topology": test.#AddonRender & _a & {
	parameter: clusters: ["local", "prod"]
	expect: application: spec: {
		policies: [{type: "topology", name: "deploy-sigstore", properties: clusters: ["local", "prod"]}] @contains()
	}
}

"every service account may get an image policy and a trust root by name, for the verify step's Job, and nothing more": test.#AddonRender & {
	addon: ".."
	expect: components: "sigstore-policy-readers": properties: {
		objects: [{
			kind: "ClusterRole"
			rules: [{apiGroups: ["policy.sigstore.dev"], resources: ["clusterimagepolicies", "trustroots"], verbs: ["get"]}] @exact()
		}, {
			kind: "ClusterRoleBinding"
			roleRef: name: "sigstore-policy-reader"
			subjects: [{kind: "Group", name: "system:serviceaccounts"}] @exact()
		}] @exact()
	}
}

"the readers wait for the CRDs, and go with the install's override": test.#AddonRender & {
	addon: ".."
	expect: components: "sigstore-policy-readers": {
		dependsOn: ["policy-controller"] @exact()
	}
}

// Off AWS, the webhook's ECR credential lookup waits on instance metadata until the API server gives up, so every pod
// with a public.ecr.aws image by tag is refused.
"the webhook skips AWS instance metadata unless told to read it": test.#AddonRender & _a & {
	expect: components: "policy-controller": properties: values: webhook: {
		env: {AWS_EC2_METADATA_DISABLED: "true"} @exact()
	}
}

"ecrNodeCredentials lets it read the node role, for private ECR on EC2": test.#AddonRender & _a & {
	parameter: ecrNodeCredentials: true
	expect: components: "policy-controller": properties: values: webhook: env?: _|_
}
