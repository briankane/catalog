import "vela/test"

_on: bridge: kubevelaAuthentication: true
_tenants: bridge: tenants: [{name: "team-a", users: ["alice"], groups: ["devs"], serviceAccountNamespaces: ["team-a"], namespaces: ["team-a", "shared"]}, {name: "team-b", users: ["bob"], namespaces: ["team-b"], role: "view"}]

// The hub goes first with the CRDs Job and its access, and nothing else.
_hubPart: =~"^(ocm-crds-[0-9a-f]{10}|ocm-crds-access|cluster-manager)$"

_objects: {
	_c: string
	out: properties: objects: [...]
}

"refuses to run before KubeVela runs with authentication": test.#AddonRender & {
	addon: ".."
	expect: error: =~"bridge.kubevelaAuthentication"
}

"uses the hub already here: managed-serviceaccount and cluster-proxy, no hub, after the hub check": test.#AddonRender & {
	addon:     ".."
	parameter: _on
	expect: {
		components: {
			"managed-serviceaccount": {
				type: "helmchart"
				properties: {
					chart: {source: "managed-serviceaccount", repoURL: "https://open-cluster-management.io/helm-charts", version: "0.12.0"}
					release: {name: "managed-serviceaccount", namespace: "open-cluster-management-addon"}
					options: includeCRDs: false
					values: {agentInstallAll: false, hubDeployMode: "Deployment", image: "quay.io/open-cluster-management/managed-serviceaccount", replicas: 1}
				}
			}
			"cluster-proxy": {
				type: "helmchart"
				dependsOn: [=~"^ocm-crds-[0-9a-f]{10}$", "ocm-bridge-placement"] @exact()
				properties: {
					chart: version: "0.13.0"
					values: {
						installByPlacement: {placementName: "kubevela-bridge", placementNamespace: "open-cluster-management-addon"}
						enableServiceProxy:  false
						enableImpersonation: false
						userServer: enabled: false
					}
				}
			}
			"cluster-manager"?: _|_
		}
		application: spec: workflow: steps: [{name: "install-owners"}, {name: "hub-check", type: "ocm-hub-check", properties: {hubInstall: false, namespace: "open-cluster-management-addon"} @exact()}, {name: "deploy", type: "deploy", properties: policies: ["ocm-components", "ocm-hub"]}, ...]
		application: spec: policies: [{name: "ocm-hub", type: "topology", properties: {clusters: ["local"]} @exact()}] @contains()
	}
}

"the CRDs Job applies the ManagedServiceAccount and ManagedProxyConfiguration CRDs at the charts' versions": test.#AddonRender & {
	addon: ".."
	parameter: _on & {managedServiceAccountVersion: "0.12.1", version: "0.13.1"}
	expect: application: spec: components: [{
		name: =~"^ocm-crds-"
		type: "task"
		properties: env: [_, {name: "CRDS", value: "https://raw.githubusercontent.com/open-cluster-management-io/managed-serviceaccount/v0.12.1/charts/managed-serviceaccount/crds/authentication.open-cluster-management.io_managedserviceaccounts.yaml https://raw.githubusercontent.com/open-cluster-management-io/cluster-proxy/v0.13.1/charts/cluster-proxy/crds/managedproxyconfigurations.yaml"}, _]
	}] @contains()
}

"hubInstall installs cluster-manager first, with no bootstrap token and no placement debug server": test.#AddonRender & {
	addon: ".."
	parameter: _on & {hubInstall: true}
	expect: {
		components: {
			"cluster-manager": {
				type: "helmchart"
				properties: {
					chart: {source: "cluster-manager", version: "1.4.0"}
					values: {createBootstrapToken: false, createBootstrapSA: false, clusterManager: placementConfiguration: {featureGates: [{feature: "PlacementDebugServer", mode: "Disable"}] @exact()} @exact(), images: registry: "quay.io/open-cluster-management"}
					healthStatus: [{resource: {kind: "ClusterManager", name: "cluster-manager"}, condition: type: "Applied"}] @exact()
				}
			}
			"managed-serviceaccount": dependsOn: [=~"^ocm-crds-", "cluster-manager"] @exact()
			"ocm-bridge-placement": dependsOn: ["ocm-namespace", "cluster-manager"]
		}
		// The hub first, then the charts once its webhooks answer: their ClusterManagementAddOns convert through them.
		application: spec: workflow: steps: [_, {name: "hub-check", properties: hubInstall: true}, {name: "hub", type: "deploy", properties: policies: ["ocm-hub-components", "ocm-hub"]}, {name: "hub-ready", type: "ocm-hub-ready"}, {name: "deploy", type: "deploy", properties: policies: ["ocm-components", "ocm-hub"]}, ...]
		application: spec: policies: [{name: "ocm-hub-components", type: "override", properties: selector: [_hubPart, _hubPart, _hubPart] @exact()}] @contains()
		application: spec: components: [{name: =~"^ocm-crds-", properties: env: [_, {value: =~"^https://raw.githubusercontent.com/open-cluster-management-io/ocm/v1.4.0/deploy/cluster-manager/chart/cluster-manager/crds/0000_01_operator.open-cluster-management.io_clustermanagers.crd.yaml "}, _]}] @contains()
	}
}

"the bridge's Placement chooses from the global set by default": test.#AddonRender & {
	addon: ".."
	parameter: _on
	expect: components: "ocm-bridge-placement": properties: objects: [{
		kind: "ClusterRole"
		metadata: name: "kubevela:ocm-placement-decisions"
		rules: [{apiGroups: ["cluster.open-cluster-management.io"], resources: ["placementdecisions"], verbs: ["get", "list"]}] @exact()
	}, {
		kind: "ClusterRoleBinding"
		subjects: [{kind: "ServiceAccount", name: "kubevela-vela-core", namespace: "vela-system"}] @exact()
	}, {
		kind: "ManagedClusterSetBinding"
		metadata: {name: "global", namespace: "open-cluster-management-addon"}
		spec: clusterSet: "global"
	}, {
		kind: "Placement"
		metadata: {name: "kubevela-bridge", namespace: "open-cluster-management-addon"}
		spec: {clusterSets: ["global"]} @exact()
	}] @exact()
}

"placement narrows the clusters by set and label": test.#AddonRender & {
	addon: ".."
	parameter: _on & {placement: {clusterSets: ["edge", "eu"], labels: tier: "prod"}}
	expect: components: "ocm-bridge-placement": properties: objects: [_, _, {metadata: name: "edge"}, {metadata: name: "eu"}, {
		kind: "Placement"
		spec: {clusterSets: ["edge", "eu"], predicates: [{requiredClusterSelector: labelSelector: matchLabels: {tier: "prod"} @exact()}]} @exact()
	}] @exact()
}

// The bridge's whole reach on the hub. Each rule here is one a mutation check removes or widens.
"the bridge controller's hub RBAC: tokens by name, Secrets in vela-system written and never read": test.#AddonRender & {
	addon: ".."
	parameter: _on
	expect: components: "ocm-bridge": properties: objects: [{kind: "ServiceAccount", metadata: {name: "ocm-bridge", namespace: "vela-system"}}, {
		kind: "ClusterRole"
		metadata: name: "kubevela:ocm-bridge"
		rules: [
			{apiGroups: [""], resources: ["secrets"], verbs: ["get"], resourceNames: ["kubevela-bridge"]},
			{apiGroups: ["authentication.open-cluster-management.io"], resources: ["managedserviceaccounts"], verbs: ["create", "get", "patch", "delete"]},
			{apiGroups: ["addon.open-cluster-management.io"], resources: ["managedclusteraddons"], verbs: ["create", "get", "delete"]},
			{apiGroups: ["work.open-cluster-management.io"], resources: ["manifestworks"], verbs: ["create", "get", "delete"]},
			{apiGroups: ["cluster.open-cluster-management.io"], resources: ["managedclusters"], verbs: ["get", "list"]},
		] @exact()
	}, {kind: "ClusterRoleBinding", subjects: [{kind: "ServiceAccount", name: "ocm-bridge", namespace: "vela-system"}] @exact()}, {
		kind: "Role"
		metadata: {name: "kubevela:ocm-bridge", namespace: "vela-system"}
		rules: [{apiGroups: [""], resources: ["secrets"], verbs: ["create", "patch", "delete"]}] @exact()
	}, {kind: "RoleBinding"}, {
		kind: "Role"
		metadata: namespace: "open-cluster-management-addon"
		rules: [
			{apiGroups: ["cluster.open-cluster-management.io"], resources: ["placementdecisions"], verbs: ["list"]},
			{apiGroups: [""], resources: ["configmaps"], verbs: ["create"]},
			{apiGroups: [""], resources: ["configmaps"], verbs: ["get", "patch"], resourceNames: ["ocm-bridge-record"]},
			{apiGroups: [""], resources: ["secrets"], verbs: ["get"], resourceNames: ["proxy-client", "proxy-server-ca"]},
		] @exact()
	}, {kind: "RoleBinding"}, {kind: "ValidatingAdmissionPolicy"}, {kind: "ValidatingAdmissionPolicyBinding"}, {kind: "ConfigMap"}, {kind: "Deployment"}] @exact()
}

"the bridge's admission policy holds it to its own objects": test.#AddonRender & {
	addon: ".."
	parameter: _on
	expect: components: "ocm-bridge": properties: objects: [{
		kind: "ValidatingAdmissionPolicy"
		metadata: name: "kubevela-ocm-bridge"
		spec: {
			failurePolicy: "Fail"
			matchConditions: [{expression: "request.userInfo.username == 'system:serviceaccount:vela-system:ocm-bridge'"}] @exact()
			validations: [
				{expression: =~"'ocm.addons.kubevela.io/bridge' in object.metadata.labels"},
				{expression: =~"ServiceAccountToken"},
				{expression: =~"kubevela-cluster-proxy-client"},
				{expression: =~"ocm-bridge-record"},
				{expression: =~"duration\\('24h'\\)"},
				{expression: =~"managed-serviceaccount"},
				{expression: =~"kubevela-bridge-rbac.*Orphan.*r.resourceNames.all\\(n, n.startsWith\\('kubevela:hub:hub:'\\)\\)"},
			] @exact()
		}
	}, {kind: "ValidatingAdmissionPolicyBinding", spec: {policyName: "kubevela-ocm-bridge", validationActions: ["Deny"]}}] @contains()
}

"the controller runs unprivileged, from its ConfigMap": test.#AddonRender & {
	addon: ".."
	parameter: _on
	expect: components: "ocm-bridge": properties: objects: [{
		kind: "Deployment"
		spec: {
			replicas: 1
			template: spec: {
				serviceAccountName: "ocm-bridge"
				securityContext: {runAsNonRoot: true, runAsUser: 65534}
				containers: [{
					image: =~"^alpine/k8s:1\\.35\\.10@sha256:"
					command: ["bash", "/etc/ocm-bridge/bridge-controller.sh"]
					securityContext: {allowPrivilegeEscalation: false, readOnlyRootFilesystem: true, capabilities: drop: ["ALL"]}
				}]
			}
		}
	}] @contains()
}

"tenants map hub identities to prefixed users, and each gets its role pushed once": test.#AddonRender & {
	addon: ".."
	parameter: _on & _tenants
	expect: components: "ocm-bridge": properties: objects: [{
		kind: "ConfigMap"
		metadata: name: "ocm-bridge"
		data: "config.json": =~"\"proxyConfig\":\"\\{\\\\\"apiVersion\\\\\":\\\\\"cluster.core.oam.dev/v1alpha1\\\\\""
		data: "config.json": =~"team-a-user-0.*alice.*kubevela:hub:hub:team-a"
		data: "config.json": =~"team-a-group-0.*devs"
		data: "config.json": =~"\\^system:serviceaccount:team-a:\\[\\^:\\]\\+\\$"
		data: "config.json": =~"\"rb/team-b/team-b\":\\[\\{\"manifest\":\\{\"apiVersion\":\"rbac.authorization.k8s.io/v1\",\"kind\":\"RoleBinding\""
		data: "config.json": =~"\"name\":\"view\""
		data: "config.json": =~"\"tenant/team-a\":\\[\\{\"manifest\":\\{.{0,300}\"verbs\":\\[\"impersonate\"\\],\"resourceNames\":\\[\"kubevela:hub:hub:team-a\"\\]\\}\\]\\}"
		data: "config.json": =~"\"ns/shared\""
		data: "config.json": !~"netpol"
	}] @contains()
}

"no token, CA or key is ever rendered": test.#AddonRender & {
	addon: ".."
	parameter: _on & _tenants
	expect: components: "ocm-bridge": properties: objects: [{kind: "ConfigMap", data: "config.json": !~"\"token\"|BEGIN|tls.key"}] @contains()
}

"hubName goes into every identity, role label and the policy": test.#AddonRender & {
	addon: ".."
	parameter: _on & _tenants & {bridge: hubName: "eu-hub"}
	expect: components: "ocm-bridge": properties: objects: [{kind: "ValidatingAdmissionPolicy", spec: validations: [_, _, _, _, _, _, {expression: =~"kubevela:hub:eu-hub:"}]}, {
		kind: "ConfigMap"
		data: "config.json": =~"kubevela:hub:eu-hub:team-a"
		data: "config.json": =~"\"ocm.addons.kubevela.io/bridge-of\":\"eu-hub\""
	}] @contains()
}

"agentEgressCIDRs pushes an egress lock for the cluster-proxy agent": test.#AddonRender & {
	addon: ".."
	parameter: _on & {agentEgressCIDRs: ["172.30.0.0/16"]}
	expect: components: "ocm-bridge": properties: objects: [{kind: "ConfigMap", data: "config.json": =~"\"netpol\":.*kubevela-bridge-agent-egress.*172.30.0.0/16"}] @contains()
}

"Direct dials each cluster's API address, without cluster-proxy's certificate": test.#AddonRender & {
	addon: ".."
	parameter: _on & {bridge: endpoint: "Direct"}
	expect: components: "ocm-bridge": properties: objects: [{
		kind: "Role"
		metadata: namespace: "open-cluster-management-addon"
		rules: [{resources: ["placementdecisions"]}, {resources: ["configmaps"]}, {resources: ["configmaps"]}] @exact()
	}, {kind: "ConfigMap", data: "config.json": =~"\"endpointType\":\"Const\""}] @contains()
}

"only cluster-gateway reaches the proxy server, and the agents only port-forward": test.#AddonRender & {
	addon: ".."
	parameter: _on
	expect: components: "ocm-proxy-locks": properties: objects: [{
		kind: "NetworkPolicy"
		spec: {
			podSelector: matchLabels: {"proxy.open-cluster-management.io/component-name": "proxy-server"} @exact()
			policyTypes: ["Ingress"]
			ingress: [{
				from: [{
					namespaceSelector: matchLabels: {"kubernetes.io/metadata.name": "vela-system"} @exact()
					podSelector: matchLabels: {"app.kubernetes.io/name": "vela-core-cluster-gateway"} @exact()
				}] @exact()
				ports: [{protocol: "TCP", port: 8090}] @exact()
			}] @exact()
		}
	}, {
		kind: "ValidatingAdmissionPolicy"
		spec: {
			matchConstraints: resourceRules: [{operations: ["CREATE", "UPDATE", "DELETE"], resources: ["pods", "pods/*"]}]
			matchConditions: [{expression: "'open-cluster-management:cluster-proxy' in request.userInfo.groups"}]
			validations: [{expression: "false"}]
		}
	}, {kind: "ValidatingAdmissionPolicyBinding"}] @exact()
}

"the addon namespace is taken over or shared, and kept on disable; cluster-proxy's ServiceAccount is taken back": test.#AddonRender & {
	addon:     ".."
	parameter: _on
	expect: application: spec: policies: [{
		type: "take-over"
		properties: rules: [{selector: componentNames: ["ocm-namespace"]}] @exact()
	}, {
		type: "shared-resource"
		properties: rules: [{selector: componentNames: ["ocm-namespace"]}] @exact()
	}, {
		type: "take-over"
		name: "ocm-proxy-serviceaccount"
		properties: rules: [{selector: {componentNames: ["cluster-proxy"], resourceTypes: ["ServiceAccount"], resourceNames: ["cluster-proxy"]}}] @exact()
	}, {
		type: "garbage-collect"
		properties: rules: [{selector: componentNames: ["ocm-namespace"], strategy: "never"}] @exact()
	}] @contains()
}

"with Flux, the ServiceAccount isn't taken back: the installer owns it": test.#AddonRender & {
	addon: ".."
	parameter: _on & {installWith: "flux"}
	expect: application: spec: policies: [{name: "ocm-proxy-serviceaccount"}] @contains() @not()
}

"chartInstall off installs no OCM controller and no bridge": test.#AddonRender & {
	addon: ".."
	parameter: chartInstall: false
	expect: application: spec: components: [...{type: !="helmchart", name: !~"^ocm-(bridge|proxy)"}]
}

"refuses a token lasting under 10 minutes": test.#AddonRender & {
	addon: ".."
	parameter: _on & {bridge: tokenValidity: "5m"}
	expect: error: =~"tokenValidity 5m is outside 10m to 24h"
}

"refuses a token lasting over a day": test.#AddonRender & {
	addon: ".."
	parameter: _on & {bridge: tokenValidity: "24h1m"}
	expect: error: =~"tokenValidity 24h1m is outside"
}

"takes a day exactly": test.#AddonRender & {
	addon: ".."
	parameter: _on & {bridge: tokenValidity: "24h"}
	expect: components: "ocm-bridge": properties: objects: [{kind: "ConfigMap", data: "config.json": =~"\"validity\":\"24h\""}] @contains()
}

"refuses giving a tenant a namespace the cluster keeps": test.#AddonRender & {
	addon: ".."
	parameter: _on & {bridge: tenants: [{name: "ops", users: ["o"], namespaces: ["kube-system"]}]}
	expect: error: =~"ops can't be given kube-system"
}

"refuses giving a tenant OCM's namespaces": test.#AddonRender & {
	addon: ".."
	parameter: _on & {bridge: tenants: [{name: "ops", users: ["o"], namespaces: ["open-cluster-management-agent"]}]}
	expect: error: =~"ops can't be given open-cluster-management-agent"
}

"refuses a tenant named kubevela, KubeVela's own identity": test.#AddonRender & {
	addon: ".."
	parameter: _on & {bridge: tenants: [{name: "kubevela", users: ["x"], namespaces: ["a"]}]}
	expect: error: =~"kubevela is the name KubeVela's own identity takes"
}

"KubeVela's controller maps to an identity of its own, which nothing binds": test.#AddonRender & {
	addon: ".."
	parameter: _on & _tenants
	expect: components: "ocm-bridge": properties: objects: [{
		kind: "ConfigMap"
		data: "config.json": =~"system:serviceaccount:vela-system:kubevela-vela-core.{1,30}target.{1,30}kubevela:hub:hub:kubevela"
		data: "config.json": =~"tenant/kubevela.{1,200}kubevela-bridge:kubevela.{1,200}kubevela:hub:hub:kubevela"
		data: "config.json": !~"rb/kubevela"
	}] @contains()
}

"no tenants: only KubeVela's own identity, with discovery and nothing more": test.#AddonRender & {
	addon: ".."
	parameter: _on
	expect: components: "ocm-bridge": properties: objects: [{
		kind: "ConfigMap"
		data: "config.json": =~"tenant/kubevela"
		data: "config.json": !~"\"rb/|\"ns/|team-"
	}] @contains()
}

"refuses a tenant listed twice": test.#AddonRender & {
	addon: ".."
	parameter: _on & {bridge: tenants: [{name: "a", users: ["x"], namespaces: ["a"]}, {name: "a", users: ["y"], namespaces: ["b"]}]}
	expect: error: =~"a is listed twice"
}

"refuses a tenant nobody acts as": test.#AddonRender & {
	addon: ".."
	parameter: _on & {bridge: tenants: [{name: "a", namespaces: ["a"]}]}
	expect: error: =~"a names no users, groups or serviceAccountNamespaces"
}

"refuses a managed-serviceaccount before 0.12.0": test.#AddonRender & {
	addon: ".."
	parameter: _on & {managedServiceAccountVersion: "0.11.0"}
	expect: error: =~"managedServiceAccountVersion 0.11.0 is older than 0.12.0"
}

"refuses a cluster-proxy before 0.13.0": test.#AddonRender & {
	addon: ".."
	parameter: _on & {version: "0.12.9"}
	expect: error: =~"version 0.12.9 is older than 0.13.0"
}

"refuses an OCM hub before 1.4.0": test.#AddonRender & {
	addon: ".."
	parameter: _on & {hubInstall: true, hubVersion: "1.3.2"}
	expect: error: =~"1.3.2"
}

"imageRegistry moves every OCM image": test.#AddonRender & {
	addon: ".."
	parameter: _on & {hubInstall: true, imageRegistry: "mirror.example.com/ocm/"}
	expect: components: {
		"cluster-manager": properties: values: images: registry: "mirror.example.com/ocm"
		"managed-serviceaccount": properties: values: image: "mirror.example.com/ocm/managed-serviceaccount"
		"cluster-proxy": properties: values: {registry: "mirror.example.com/ocm", proxyServerImage: "mirror.example.com/ocm/cluster-proxy", proxyAgentImage: "mirror.example.com/ocm/cluster-proxy"}
	}
}
