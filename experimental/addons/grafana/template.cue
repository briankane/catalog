package main

import (
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"strings"
)

// The chart names its objects <release>-grafana, or the release alone when it holds "grafana".
_release: [if parameter.releaseName != _|_ {parameter.releaseName}, "grafana"][0]
_fullname: [if strings.Contains(_release, "grafana") {_release}, "\(_release)-grafana"][0]
_internal: "http://\(_fullname).\(parameter.namespace):3000"

// The admin Secret, which the vela-prism addon reads as the Grafana grafanaName.
_admin: "grafana.\(parameter.grafanaName)"

_rootURL: [
	if parameter.url != _|_ {parameter.url},
	if parameter.ingress != _|_ {"\([if parameter.ingress.tlsSecret != _|_ {"https"}, "http"][0])://\(parameter.ingress.host)"},
	if parameter.gateway != _|_ {"http://\(parameter.gateway.host)"},
	"",
][0]

_registry: [if parameter.imageRegistry != _|_ {strings.TrimSuffix(parameter.imageRegistry, "/")}, ""][0]

// grafana 0.4.4's cpu and memory, which its resource trait set as both requests and limits.
_resources: [
	if parameter.resources != _|_ {parameter.resources},
	if parameter.cpu != _|_ || parameter.memory != _|_ {
		let R = {
			if parameter.cpu != _|_ {cpu: parameter.cpu}
			if parameter.memory != _|_ {memory: parameter.memory}
		}
		{requests: R, limits: R}
	},
	{},
][0]

_copy: _secretCopy & {
	#name:      "grafana"
	#namespace: parameter.namespace
	#secret:    _admin
	#on:        parameter.chartInstall && parameter.secretSource == "config"
	#keys: ["username", "password"]
	// With no Secret made, an admin named admin, Grafana's own default, with a random password.
	#generate: {
		image: "alpine/k8s:1.35.10@sha256:6b9b607247ab8f0d0bd2d6173a0b842b4d173c652475c9a715eec0c7ef27eac5"
		script: """
			printf admin >"$OUT/username"
			head -c 24 /dev/urandom | base64 | tr -d '/+=\\n' >"$OUT/password"
			"""
	}
}

if parameter.secretSource == "external-secrets" {
	_secretSource: secrets: "\(_admin)": {
		namespace: parameter.namespace
		data: {
			username: {key: parameter.adminCredentials.key, property: parameter.adminCredentials.usernameProperty}
			password: {key: parameter.adminCredentials.key, property: parameter.adminCredentials.passwordProperty}
		}
	}
}

// _endpoint writes the Config VelaUX links Grafana from, and the address annotation the vela-prism addon finds Grafana
// at, from a Job: a LoadBalancer's or NodePort's address is known only once the Service has one, and the annotation
// goes on a Secret KubeVela never applies. Its access: create Secrets in vela-system, as RBAC can't narrow create to a
// name, and get and patch on the Config; get on Grafana's Service, and get and patch on the admin Secret (kubectl patch
// reads first, and a patch's reply holds the object anyway), from a Role the chart makes. The Config is owned by the Job's ServiceAccount, so it goes when the addon does.
_endpoint: {
	let N = "grafana-endpoint"
	let Script = """
		set -eu
		while :; do
			endpoint=$URL
			if [ -z "$endpoint" ]; then
				case $SERVICE_TYPE in
				LoadBalancer)
					a=$(kubectl get service "$SERVICE" -n "$NAMESPACE" -o jsonpath='{.status.loadBalancer.ingress[0].ip}{.status.loadBalancer.ingress[0].hostname}' 2>/dev/null || true)
					[ -z "$a" ] || endpoint="http://$a:3000"
					;;
				NodePort)
					p=$(kubectl get service "$SERVICE" -n "$NAMESPACE" -o jsonpath='{.spec.ports[?(@.port==3000)].nodePort}' 2>/dev/null || true)
					a=$(kubectl get nodes -o jsonpath='{.items[0].status.addresses[?(@.type=="ExternalIP")].address}' 2>/dev/null || true)
					[ -n "$a" ] || a=$(kubectl get nodes -o jsonpath='{.items[0].status.addresses[?(@.type=="InternalIP")].address}' 2>/dev/null || true)
					[ -z "$p" ] || [ -z "$a" ] || endpoint="http://$a:$p"
					;;
				*) endpoint=$INTERNAL ;;
				esac
			fi
			[ -z "$endpoint" ] || break
			echo "waiting for the $SERVICE_TYPE address of $NAMESPACE/$SERVICE"
			sleep 10
		done
		# The vela-prism addon's server reaches Grafana in the cluster.
		until kubectl patch secret "$SECRET" -n "$NAMESPACE" --type merge -p "{\\"metadata\\":{\\"annotations\\":{\\"o11y.oam.dev/grafana-endpoint\\":\\"$INTERNAL\\"}}}" >/dev/null 2>&1; do
			echo "waiting for the admin Secret $NAMESPACE/$SECRET"
			sleep 10
		done
		uid=$(kubectl get serviceaccount "$ACCOUNT" -n vela-system -o jsonpath='{.metadata.uid}')
		props=$(printf '{"endpoint":"%s"}' "$endpoint" | base64 | tr -d '\\n')
		printf '{"apiVersion":"v1","kind":"Secret","type":"Opaque","metadata":{"name":"%s","namespace":"vela-system","labels":{"config.oam.dev/catalog":"velacore-config","config.oam.dev/type":"grafana","config.oam.dev/scope":"system"},"annotations":{"config.oam.dev/alias":"Grafana","config.oam.dev/sensitive":"false","config.oam.dev/template-namespace":"vela-system"},"ownerReferences":[{"apiVersion":"v1","kind":"ServiceAccount","name":"%s","uid":"%s"}]},"data":{"input-properties":"%s"}}' \\
			"$CONFIG" "$ACCOUNT" "$uid" "$props" |
			kubectl apply --server-side --force-conflicts --field-manager=kubevela-addon -f - >/dev/null
		echo "VelaUX links Grafana at $endpoint, from the Config vela-system/$CONFIG"
		"""
	let Restricted = {
		allowPrivilegeEscalation: false
		readOnlyRootFilesystem:   true
		capabilities: drop: ["ALL"]
	}
	let Spec = {
		type: "task"
		dependsOn: ["\(N)-access"]
		properties: {
			// Pinned by digest: kubectl.
			image:   _copy.#generate.image
			restart: "OnFailure"
			cmd: ["sh", "-c", Script]
			env: [
				{name: "HOME", value: "/tmp"},
				{name: "ACCOUNT", value: N},
				{name: "CONFIG", value: parameter.configName},
				{name: "SECRET", value: _admin},
				{name: "NAMESPACE", value: parameter.namespace},
				{name: "SERVICE", value: _fullname},
				{name: "SERVICE_TYPE", value: parameter.serviceType},
				{name: "INTERNAL", value: _internal},
				{name: "URL", value: _rootURL},
			]
		}
		traits: [{type: "service-account", properties: name: N}, {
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
	let Nodes = "vela-system-\(N)-nodes"

	chartObjects: [{
		apiVersion: "rbac.authorization.k8s.io/v1"
		kind:       "Role"
		metadata: name: N
		rules: [
			{apiGroups: [""], resources: ["services"], resourceNames: [_fullname], verbs: ["get"]},
			{apiGroups: [""], resources: ["secrets"], resourceNames: [_admin], verbs: ["get", "patch"]},
		]
	}, {
		apiVersion: "rbac.authorization.k8s.io/v1"
		kind:       "RoleBinding"
		metadata: name: N
		roleRef: {apiGroup: "rbac.authorization.k8s.io", kind: "Role", name: N}
		subjects: [{kind: "ServiceAccount", name: N, namespace: "vela-system"}]
	}]
	components: [{
		name: "\(N)-access"
		type: "k8s-objects"
		properties: objects: [{
			apiVersion: "v1"
			kind:       "ServiceAccount"
			metadata: {name: N, namespace: "vela-system"}
		}, {
			apiVersion: "rbac.authorization.k8s.io/v1"
			kind:       "Role"
			metadata: {name: N, namespace: "vela-system"}
			rules: [
				{apiGroups: [""], resources: ["secrets"], resourceNames: [parameter.configName], verbs: ["get", "patch"]},
				{apiGroups: [""], resources: ["secrets"], verbs: ["create"]},
				{apiGroups: [""], resources: ["serviceaccounts"], resourceNames: [N], verbs: ["get"]},
			]
		}, {
			apiVersion: "rbac.authorization.k8s.io/v1"
			kind:       "RoleBinding"
			metadata: {name: N, namespace: "vela-system"}
			roleRef: {apiGroup: "rbac.authorization.k8s.io", kind: "Role", name: N}
			subjects: [{kind: "ServiceAccount", name: N, namespace: "vela-system"}]
		}, for o in [
			// A node's address, for a NodePort.
			if parameter.serviceType == "NodePort" && parameter.url == _|_ {
				apiVersion: "rbac.authorization.k8s.io/v1"
				kind:       "ClusterRole"
				metadata: name: Nodes
				rules: [{apiGroups: [""], resources: ["nodes"], verbs: ["list"]}]
			},
			if parameter.serviceType == "NodePort" && parameter.url == _|_ {
				apiVersion: "rbac.authorization.k8s.io/v1"
				kind:       "ClusterRoleBinding"
				metadata: name: Nodes
				roleRef: {apiGroup: "rbac.authorization.k8s.io", kind: "ClusterRole", name: Nodes}
				subjects: [{kind: "ServiceAccount", name: N, namespace: "vela-system"}]
			},
		] {o}]
	},
		// A Job's pod template can't change, so another address or Config is another Job.
		Spec & {name: "\(N)-\(strings.SliceRunes(hex.Encode(sha256.Sum256(json.Marshal(Spec))), 0, 10))"},
	]
}

// What the chart applies beside Grafana, in its namespace and with its lifecycle.
_chartObjects: [
	for o in _copy.chartObjects {o},
	if parameter.chartInstall for c in _secretSource.components for o in c.properties.objects {o},
	for o in _endpoint.chartObjects {o},
	// The sidecars read ConfigMaps alone. The chart's own ClusterRole would add every Secret in the cluster.
	if parameter.discovery {
		apiVersion: "rbac.authorization.k8s.io/v1"
		kind:       "ClusterRole"
		metadata: name: "\(parameter.namespace)-\(_fullname)-sidecar"
		rules: [{apiGroups: [""], resources: ["configmaps"], verbs: ["get", "watch", "list"]}]
	},
	if parameter.discovery && parameter.kubevelaDashboard {
		apiVersion: "v1"
		kind:       "ConfigMap"
		metadata: {
			name: "grafana-dashboard-kubevela-system"
			labels: grafana_dashboard: "1"
			annotations: grafana_folder: "KubeVela"
		}
		// Helm runs extraObjects through its tpl, so each {{ in the JSON is written as a template printing it.
		data: "kubevela-system.json": strings.Replace(_kubevelaDashboard, "{{", "{{\"{{\"}}", -1)
	},
	// This Grafana, registered with grafana-operator by the label the definitions select by default.
	if parameter.operator {
		apiVersion: "grafana.integreatly.org/v1beta1"
		kind:       "Grafana"
		metadata: {
			name: _fullname
			labels: "addons.oam.dev/grafana": "true"
		}
		spec: external: {
			url: _internal
			adminUser: {name: _admin, key: "username"}
			adminPassword: {name: _admin, key: "password"}
		}
	},
]

_install: {
	// The charts install no CRDs, so the owners check reads none.
	crdNames: []

	name:      "grafana"
	namespace: parameter.namespace
	chart: {
		source:  "grafana"
		repoURL: "https://grafana-community.github.io/helm-charts"
		version: parameter.version
		// Earlier charts' sidecars sent the admin's credentials with every *.url download from a watched ConfigMap.
		minVersion: "15.0.0"
	}
	// The chart ships no CRDs.
	keepCRDs: false
	// Each parameter becomes a default, so the same key in parameter.values wins.
	values: {
		service: {
			type: *parameter.serviceType | _
			// Where every earlier install, and the vela-prism addon's Grafana, reached it.
			port: *3000 | _
		}
		admin: {
			existingSecret: *_admin | _
			userKey:        *"username" | _
			passwordKey:    *"password" | _
		}
		image: pullPolicy: *parameter.imagePullPolicy | _
		sidecar: {
			imagePullPolicy: *parameter.imagePullPolicy | _
			dashboards: {
				enabled: *parameter.discovery | _
				if parameter.discovery {
					searchNamespace:  *"ALL" | _
					resource:         *"configmap" | _
					label:            *"grafana_dashboard" | _
					folderAnnotation: *"grafana_folder" | _
					provider: foldersFromFilesStructure: *true | _
				}
			}
			datasources: {
				enabled: *parameter.discovery | _
				if parameter.discovery {
					searchNamespace: *"ALL" | _
					resource:        *"configmap" | _
					label:           *"grafana_datasource" | _
				}
			}
		}
		if parameter.discovery {rbac: useExistingClusterRole: *"\(parameter.namespace)-\(_fullname)-sidecar" | _}
		if _rootURL != "" {"grafana.ini": server: root_url: *_rootURL | _}
		if parameter.ingress != _|_ {
			ingress: {
				enabled: *true | _
				hosts: *[parameter.ingress.host] | _
				if parameter.ingress.className != _|_ {ingressClassName: *parameter.ingress.className | _}
				if parameter.ingress.tlsSecret != _|_ {
					tls: *[{secretName: parameter.ingress.tlsSecret, hosts: [parameter.ingress.host]}] | _
				}
			}
		}
		if parameter.gateway != _|_ {
			route: main: {
				enabled: *true | _
				hostnames: *[parameter.gateway.host] | _
				parentRefs: *[{
					name: parameter.gateway.parentRef.name
					if parameter.gateway.parentRef.namespace != _|_ {namespace: parameter.gateway.parentRef.namespace}
					if parameter.gateway.parentRef.sectionName != _|_ {sectionName: parameter.gateway.parentRef.sectionName}
				}] | _
			}
		}
		persistence: {
			enabled: *(parameter.storage != _|_) | _
			if parameter.storage != _|_ {size: *parameter.storage | _}
			if parameter.storageClassName != _|_ {storageClassName: *parameter.storageClassName | _}
		}
		if parameter.plugins != _|_ {plugins: *parameter.plugins | _}
		serviceMonitor: enabled: *parameter.monitoring | _
		if len(_resources) > 0 {resources: *_resources | _}
		if parameter.nodeSelector != _|_ {nodeSelector: *parameter.nodeSelector | _}
		if parameter.tolerations != _|_ {tolerations: *parameter.tolerations | _}
		if parameter.affinity != _|_ {affinity: *parameter.affinity | _}
		if parameter.priorityClassName != _|_ {priorityClassName: *parameter.priorityClassName | _}
		if _registry != "" || parameter.imagePullSecrets != _|_ {
			global: {
				if _registry != "" {imageRegistry: *_registry | _}
				if parameter.imagePullSecrets != _|_ {imagePullSecrets: *parameter.imagePullSecrets | _}
			}
		}
		if len(_chartObjects) > 0 {extraObjects: *_chartObjects | _}
	}
}

_migrate: {
	topology: "deploy-grafana"
	// The migrations take over what 0.4.4 ran as raw manifests, with no chart.
	from: major: 0
	if _migrate.fromEarlier if parameter.chartInstall if !parameter.migration.enabled {
		_refuse: "upgrading from grafana 0.4.4, which ran Grafana itself: the chart can't install over it. Set migration.enabled=true for the addon to take its Service over in place and start Grafana again from the chart, or disable 0.4.4 first and enable this version fresh": true & false
	}
	// The upgrade's deploy step applies the chart and what goes with it.
	deploy: [for c in _install.components {c.name}, for c in _copy.components {c.name}, for c in _endpoint.components {c.name}]

	access: [
		{apiGroups: [""], resources: ["services"], resourceNames: [_fullname], verbs: ["get", "patch"]},
		{apiGroups: [""], resources: ["serviceaccounts"], resourceNames: [_fullname], verbs: ["get", "patch"]},
		{apiGroups: ["apps"], resources: ["deployments"], resourceNames: [_fullname], verbs: ["get", "delete"]},
		{apiGroups: [""], resources: ["secrets"], resourceNames: [_admin, "grafana.grafana-vela"], verbs: ["get", "delete"]},
	]
}

// Addon templates take no errs, so a refusal is a conflict whose path is the message.
_problems: [
	if parameter.ingress != _|_ if parameter.gateway != _|_ {"set ingress or gateway, not both: each is a way in, and Grafana has one root URL"},
]
if len(_problems) > 0 {
	_refuse: "\(_problems[0])": true & false
}

output: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	spec: {
		components: [
			for c in _install.components {c},
			for c in _copy.components {c},
			if parameter.chartInstall for c in _endpoint.components {c},
			for c in _migrate.components {c},
		]
		if _migrate.run {
			workflow: steps: _migrate.steps
		}
		policies: [for p in _install.policies {p}, for p in _copy.policies {p}, for p in _migrate.policies {p}, {
			// 0.4.4 applied these components. Its prism Grafana is the admin Secret the chart now reads, and its namespace
			// holds Grafana. Orphan, not strategy never: a strategy is fixed when a resource is dispatched, so only
			// propagation is read at deletion.
			type: "garbage-collect"
			name: "grafana-keep-0x"
			properties: rules: [{
				selector: componentNames: ["grafana-access", "addon-grafana-ns"]
				propagation: "orphan"
			}]
		}, {
			type: "topology"
			name: "deploy-grafana"
			properties: clusters: [if parameter.clusters != _|_ {parameter.clusters}, ["local"]][0]
		}]
	}
}
