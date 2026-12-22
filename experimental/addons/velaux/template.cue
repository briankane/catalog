package main

import (
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"strings"
)

// VelaUX from its own chart, on the hub alone, in vela-system, which the chart refuses to leave. Its objects have the
// 1.x addon's names, so an upgrade from it takes the same objects over in place, in the same Application.
//
//   guard ◄ velaux-admin-<hash> ◄ velaux ◄ verify
//
// The admin Job makes velaux-admin before the chart, as VelaUX reads it once, at its first start.

_topology: "deploy-velaux"

// The kubeapi datastore's namespace, which the chart makes and the addon keeps.
_store: [if parameter.database != _|_ {parameter.database}, "kubevela"][0]
// The Helm release the chart installs as.
_release: [if parameter.releaseName != _|_ {parameter.releaseName}, _install.name][0]
_kubeapi: parameter.dbType == "kubeapi"

// The Secret the first admin is made from: the user's, or the one the addon generates.
_generate: parameter.chartInstall && parameter.initAdminSecret == _|_
_adminSecret: [if parameter.initAdminSecret != _|_ {parameter.initAdminSecret}, "velaux-admin"][0]

_previousMajor: [
	if context.addon.previousVersion != _|_ if context.addon.previousVersion.major != _|_ {context.addon.previousVersion.major},
	0,
][0]
_values: [if parameter.values != _|_ {parameter.values}, {}][0]

// Addon templates take no errs, so a refusal is a conflict whose path is the message.
_problems: [
	if parameter.dbURL != _|_ if parameter.dbURLSecret != _|_ {
		"dbURL and dbURLSecret both give the database URL: keep dbURLSecret, which keeps its password out of the Application, and unset dbURL"
	},
	if _kubeapi if parameter.dbURL != _|_ || parameter.dbURLSecret != _|_ {
		"dbURL and dbURLSecret are for mongodb or postgres: dbType kubeapi keeps VelaUX's records in the cluster. Set dbType, or unset them"
	},
	if parameter.dbType == "mysql" {
		"dbType mysql: VelaUX 1.12 doesn't start with it. Use mongodb, postgres or kubeapi"
	},
	if !_kubeapi if parameter.dbURL == _|_ if parameter.dbURLSecret == _|_ {
		"dbType \(parameter.dbType) needs dbURLSecret, the Secret in vela-system holding the database's URL"
	},
	if parameter.joinLocalPortal if parameter.portal != _|_ {
		"joinLocalPortal joins the Global Portal on this cluster and portal another one: set one"
	},
	if _values.mode != _|_ if _values.mode != "hub" {
		"values.mode \(_values.mode): this addon installs a hub. The Global Portal is the velaux-portal addon"
	},
	if _values.enableImpersonation != _|_ if _values.enableImpersonation == false if parameter.enableImpersonation {
		"values.enableImpersonation false binds VelaUX's ServiceAccount to cluster-admin: set the enableImpersonation parameter to false instead, so the choice shows where it is made"
	},
	if parameter.chartInstall if _previousMajor == 1 if parameter.installWith != "vela" {
		"upgrading from the 1.x addon with installWith \(parameter.installWith): 2.0.0 takes over its VelaUX in place with the vela installer only. Upgrade with installWith=vela first, then switch installWith"
	},
]
if len(_problems) > 0 {
	_refuse: "\(_problems[0])": true & false
}

_registry: [if parameter.repo != _|_ {strings.TrimSuffix(parameter.repo, "/")}, ""][0]

_install: {
	name:      "velaux"
	namespace: "vela-system"
	chart: {
		source:  "velaux"
		repoURL: "https://kubevela.github.io/charts"
		version: parameter.version
		// The first chart: VelaUX 1.12, with the first admin from a Secret and the database URL from one.
		minVersion: "1.12.0"
		majors: [1]
	}
	// The chart ships no CRDs.
	keepCRDs: false
	// Each parameter becomes a default, so the same key in parameter.values wins.
	values: {
		mode:                *"hub" | _
		serviceAccountName:  *parameter.serviceAccountName | _
		replicas:            *parameter.replicas | _
		dbType:              *parameter.dbType | _
		initAdminSecret:     *_adminSecret | _
		enableImpersonation: *parameter.enableImpersonation | _
		serviceType:         *parameter.serviceType | _
		nodePort:            *parameter.nodePort | _
		gatewayDriver:       *parameter.gatewayDriver | _
		serviceTLS:          *parameter.serviceTLS | _
		joinLocalPortal:     *parameter.joinLocalPortal | _
		localHubName:        *parameter.localHubName | _
		enableRollouts:      *parameter.enableRollouts | _
		serviceKeyLifetime:  *parameter.serviceKeyLifetime | _
		tokenIntegrations:   *[if parameter.tokenIntegrations != _|_ {parameter.tokenIntegrations}, []][0] | _
		if parameter.database != _|_ {database: *parameter.database | _}
		if parameter.dbURL != _|_ {dbURL: *parameter.dbURL | _}
		if parameter.dbURLSecret != _|_ {
			dbURLSecret: {name: *parameter.dbURLSecret.name | _, key: *parameter.dbURLSecret.key | _}
		}
		if parameter.domain != _|_ {domain: *parameter.domain | _}
		if parameter.secretName != _|_ {secretName: *parameter.secretName | _}
		if parameter.portal != _|_ {portal: *parameter.portal | _}
		if parameter.portalAllowedConnectors != _|_ {portalAllowedConnectors: *parameter.portalAllowedConnectors | _}
		if parameter.portalRequiredGroups != _|_ {portalRequiredGroups: *parameter.portalRequiredGroups | _}
		if parameter.trustedProxies != _|_ {trustedProxies: *parameter.trustedProxies | _}
		if parameter.rateLimits != _|_ {rateLimits: *parameter.rateLimits | _}
		if parameter.sso != _|_ {sso: *parameter.sso | _}
		if parameter.disablePasswordLogin != _|_ {disablePasswordLogin: *parameter.disablePasswordLogin | _}
		if parameter.publicURL != _|_ {publicURL: *parameter.publicURL | _}
		if parameter.dexServer != _|_ {dexServer: *parameter.dexServer | _}
		if parameter.dexConfigSecret != _|_ {dexConfigSecret: *parameter.dexConfigSecret | _}
		if parameter.platformRoles != _|_ {platformRoles: *parameter.platformRoles | _}
		if parameter.resources != _|_ {resources: *parameter.resources | _}
		if parameter.nodeSelector != _|_ {nodeSelector: *parameter.nodeSelector | _}
		if parameter.tolerations != _|_ {tolerations: *parameter.tolerations | _}
		if parameter.affinity != _|_ {affinity: *parameter.affinity | _}
		if _registry != "" {repo: *_registry | _}
		if parameter.imagePullSecrets != _|_ {imagePullSecrets: *parameter.imagePullSecrets | _}
	}
	// VelaUX reads the first admin's Secret once, at its first start, so the chart waits for it.
	chartsAfter: [for c in _admin.components {c.name}, for c in _adopt.components {c.name}]
	topologies: [_topology]
	if !_migrate.run {
		deploySteps: [for s in _migrate.guardSteps {s}, {
			name: "deploy"
			type: "deploy"
			properties: policies: [_topology, "velaux-deploy"]
		}]
	}
	ready: after: [for s in _migrate.verifySteps {s}]
}

// _adopt marks what VelaUX 1.x left for the chart's release before the chart installs, as Helm adopts only an object
// marked for it: the server's Deployment, Service and ServiceAccount the 1.x addon made, and the datastore's namespace
// VelaUX made itself. It marks each only when it is the 1.x addon's or no other release's, and may read and patch
// those objects alone, by name, and delete the kubevela:ux:admin binding VelaUX 1.12 makes for itself. Nothing there,
// as on a fresh install, it changes nothing.
_adopt: {
	let N = "velaux-adopt"
	let Kubectl = "alpine/k8s:1.35.10@sha256:6b9b607247ab8f0d0bd2d6173a0b842b4d173c652475c9a715eec0c7ef27eac5"
	let Script = """
		set -eu
		# mark <kind> <name> <namespace or empty> <whether it must be addon-velaux's>
		mark() {
			ns=${3:+-n $3}
			if ! kubectl get "$1" "$2" $ns -o name >/dev/null 2>&1; then
				echo "no $1 $2: nothing to mark"
				return 0
			fi
			rel=$(kubectl get "$1" "$2" $ns -o jsonpath='{.metadata.annotations.meta\\.helm\\.sh/release-name}')
			by=$(kubectl get "$1" "$2" $ns -o jsonpath='{.metadata.labels.app\\.kubernetes\\.io/managed-by}')
			app=$(kubectl get "$1" "$2" $ns -o jsonpath='{.metadata.labels.app\\.oam\\.dev/name}')
			if [ -n "$rel" ] && [ "$rel" != "$RELEASE" ]; then
				echo "$1 $2 is Helm release $rel's: left for the chart to refuse"
				return 0
			fi
			if [ "$by" = Helm ] && [ "$rel" = "$RELEASE" ]; then
				echo "$1 $2 is release $RELEASE's already"
				return 0
			fi
			if [ -n "$app" ] && [ "$app" != addon-velaux ] || { [ "$4" = own ] && [ "$app" != addon-velaux ]; }; then
				echo "$1 $2 is not the velaux addon's: left for the chart to refuse"
				return 0
			fi
			kubectl label "$1" "$2" $ns --overwrite app.kubernetes.io/managed-by=Helm >/dev/null
			kubectl annotate "$1" "$2" $ns --overwrite meta.helm.sh/release-name="$RELEASE" meta.helm.sh/release-namespace=vela-system >/dev/null
			echo "marked $1 $2 for release $RELEASE"
		}
		mark deployment velaux-server vela-system own
		mark service velaux-server vela-system own
		mark serviceaccount kubevela-ux vela-system own
		if [ -n "$STORE" ]; then mark namespace "$STORE" "" any; fi
		# VelaUX 1.12 binds kubevela:ux:admin itself when it runs without the chart. Marking a binding to cluster-admin
		# would need bind on cluster-admin, so the Job deletes the one VelaUX made and the chart makes it again.
		b=kubevela:ux:admin
		if kubectl get clusterrolebinding "$b" -o name >/dev/null 2>&1; then
			rel=$(kubectl get clusterrolebinding "$b" -o jsonpath='{.metadata.annotations.meta\\.helm\\.sh/release-name}')
			labels=$(kubectl get clusterrolebinding "$b" -o jsonpath='{.metadata.labels}')
			shape=$(kubectl get clusterrolebinding "$b" -o jsonpath='{.roleRef.kind}/{.roleRef.name} {range .subjects[*]}{.kind}/{.name} {end}')
			if [ -n "$rel" ]; then
				echo "clusterrolebinding $b is Helm release $rel's: left as it is"
			elif [ -n "$labels" ] || [ "$shape" != "ClusterRole/cluster-admin Group/$b " ]; then
				echo "clusterrolebinding $b is not the one VelaUX makes: left for the chart to refuse"
			else
				kubectl delete clusterrolebinding "$b" >/dev/null
				echo "deleted clusterrolebinding $b, which VelaUX made, for the chart to make"
			fi
		fi
		"""
	let Spec = {
		type: "task"
		dependsOn: ["\(N)-access"]
		properties: {
			image:   Kubectl
			restart: "OnFailure"
			cmd: ["sh", "-c", Script]
			env: [
				{name: "HOME", value: "/tmp"},
				{name: "RELEASE", value: _release},
				{name: "STORE", value: [if _kubeapi {_store}, ""][0]},
			]
		}
		traits: [{type: "service-account", properties: name: N}, {
			type: "json-patch"
			properties: operations: [
				{op: "add", path: "/spec/backoffLimit", value: 1000},
				{op: "add", path: "/spec/template/spec/securityContext", value: {runAsNonRoot: true, runAsUser: 65534, seccompProfile: type: "RuntimeDefault"}},
				{op: "add", path: "/spec/template/spec/containers/0/securityContext", value: {
					allowPrivilegeEscalation: false
					readOnlyRootFilesystem:   true
					capabilities: drop: ["ALL"]
				}},
				{op: "add", path: "/spec/template/spec/volumes", value: [{name: "tmp", emptyDir: medium: "Memory"}]},
				{op: "add", path: "/spec/template/spec/containers/0/volumeMounts", value: [{name: "tmp", mountPath: "/tmp"}]},
			]
		}]
	}
	_on: parameter.chartInstall && parameter.installWith == "vela"
	components: [if _on {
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
				{apiGroups: ["apps"], resources: ["deployments"], resourceNames: ["velaux-server"], verbs: ["get", "patch"]},
				{apiGroups: [""], resources: ["services"], resourceNames: ["velaux-server"], verbs: ["get", "patch"]},
				{apiGroups: [""], resources: ["serviceaccounts"], resourceNames: ["kubevela-ux"], verbs: ["get", "patch"]},
			]
		}, {
			apiVersion: "rbac.authorization.k8s.io/v1"
			kind:       "RoleBinding"
			metadata: {name: N, namespace: "vela-system"}
			roleRef: {apiGroup: "rbac.authorization.k8s.io", kind: "Role", name: N}
			subjects: [{kind: "ServiceAccount", name: N, namespace: "vela-system"}]
		}, {
			apiVersion: "rbac.authorization.k8s.io/v1"
			kind:       "ClusterRole"
			metadata: name: N
			rules: [
				if _kubeapi {{apiGroups: [""], resources: ["namespaces"], resourceNames: [_store], verbs: ["get", "patch"]}},
				{apiGroups: ["rbac.authorization.k8s.io"], resources: ["clusterrolebindings"], resourceNames: ["kubevela:ux:admin"], verbs: ["get", "delete"]},
			]
		}, {
			apiVersion: "rbac.authorization.k8s.io/v1"
			kind:       "ClusterRoleBinding"
			metadata: name: N
			roleRef: {apiGroup: "rbac.authorization.k8s.io", kind: "ClusterRole", name: N}
			subjects: [{kind: "ServiceAccount", name: N, namespace: "vela-system"}]
		}]
	}, if _on {
		// Constant, so the Job runs once; the hash changes with its spec.
		Spec & {name: "\(N)-\(strings.SliceRunes(hex.Encode(sha256.Sum256(json.Marshal(Spec))), 0, 10))"}
	}]
	policies: [if _on {
		// Deleting a Job orphans its pods unless told otherwise.
		name: "\(N)-clean-up"
		type: "garbage-collect"
		properties: rules: [{selector: {componentNames: [for c in components {c.name}], resourceTypes: ["Job"]}, propagation: "cascading"}]
	}]
}

// _admin makes velaux-admin in vela-system when it isn't there, with the user admin and a random password, in a Job,
// so the password never passes through KubeVela, which records what it applies. The Job may read that Secret alone,
// and create Secrets there, as RBAC can't narrow create to a name; it can read none it creates. The Secret has no
// owner, so it stays when the addon goes, as the admin it made stays in the kept datastore.
_admin: {
	let N = "velaux-admin"
	let Kubectl = "alpine/k8s:1.35.10@sha256:6b9b607247ab8f0d0bd2d6173a0b842b4d173c652475c9a715eec0c7ef27eac5"
	let Script = """
		set -eu
		if kubectl get secret "$SECRET" -n vela-system -o name >/dev/null 2>&1; then
			echo "vela-system/$SECRET is there: left as it is"
			exit 0
		fi
		# VelaUX takes 8 to 16 characters with a letter and a number.
		while :; do
			p=$(head -c 64 /dev/urandom | base64 | tr -dc 'A-Za-z0-9' | head -c 16)
			case $p in *[A-Za-z]*) ;; *) continue ;; esac
			case $p in *[0-9]*) break ;; esac
		done
		printf '%s' "$p" >/tmp/password
		kubectl create secret generic "$SECRET" -n vela-system \\
			--from-literal=username=admin --from-literal=email=admin@example.com --from-file=password=/tmp/password \\
			--dry-run=client -o json |
			kubectl label --local -f - -o json addons.oam.dev/generated-by=velaux |
			kubectl create -f - >/dev/null
		rm -f /tmp/password
		echo "generated vela-system/$SECRET; read its password with kubectl get secret $SECRET -n vela-system -o jsonpath='{.data.password}' | base64 -d"
		"""
	let Spec = {
		type: "task"
		dependsOn: ["\(N)-access"]
		properties: {
			image:   Kubectl
			restart: "OnFailure"
			cmd: ["sh", "-c", Script]
			env: [{name: "HOME", value: "/tmp"}, {name: "SECRET", value: N}]
		}
		traits: [{type: "service-account", properties: name: N}, {
			type: "json-patch"
			properties: operations: [
				{op: "add", path: "/spec/backoffLimit", value: 1000},
				{op: "add", path: "/spec/template/spec/securityContext", value: {runAsNonRoot: true, runAsUser: 65534, seccompProfile: type: "RuntimeDefault"}},
				{op: "add", path: "/spec/template/spec/containers/0/securityContext", value: {
					allowPrivilegeEscalation: false
					readOnlyRootFilesystem:   true
					capabilities: drop: ["ALL"]
				}},
				{op: "add", path: "/spec/template/spec/volumes", value: [{name: "tmp", emptyDir: medium: "Memory"}]},
				{op: "add", path: "/spec/template/spec/containers/0/volumeMounts", value: [{name: "tmp", mountPath: "/tmp"}]},
			]
		}]
	}
	components: [if _generate {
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
				{apiGroups: [""], resources: ["secrets"], resourceNames: [N], verbs: ["get"]},
				{apiGroups: [""], resources: ["secrets"], verbs: ["create"]},
			]
		}, {
			apiVersion: "rbac.authorization.k8s.io/v1"
			kind:       "RoleBinding"
			metadata: {name: N, namespace: "vela-system"}
			roleRef: {apiGroup: "rbac.authorization.k8s.io", kind: "Role", name: N}
			subjects: [{kind: "ServiceAccount", name: N, namespace: "vela-system"}]
		}]
	}, if _generate {
		// Constant, so the Job runs once; the hash changes with its spec.
		Spec & {name: "\(N)-\(strings.SliceRunes(hex.Encode(sha256.Sum256(json.Marshal(Spec))), 0, 10))"}
	}]
	policies: [if _generate {
		// Deleting a Job orphans its pods unless told otherwise.
		name: "\(N)-clean-up"
		type: "garbage-collect"
		properties: rules: [{selector: {componentNames: [for c in components {c.name}], resourceTypes: ["Job"]}, propagation: "cascading"}]
	}]
}

_migrate: {
	topology: _topology
	// The 1.x addon's objects carry the chart's names, so an upgrade takes them over with no migration.
	from: major: 0
	access: []
	// existing-install reads the server's Deployment by name.
	guard: {
		access: [{apiGroups: ["apps"], resources: ["deployments"], resourceNames: ["velaux-server"], verbs: ["get"]}]
		context: release: [if parameter.releaseName != _|_ {parameter.releaseName}, _install.name][0]
	}
	// server-ready reads the Deployment by name and lists pods.
	verify: {
		access: [
			{apiGroups: ["apps"], resources: ["deployments"], resourceNames: ["velaux-server"], verbs: ["get"]},
			{apiGroups: [""], resources: ["pods"], verbs: ["list"]},
		]
		context: {}
	}
	deploy: [for c in _admin.components {c.name}, for c in _adopt.components {c.name}, for c in _install.components {c.name}]
}

output: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	spec: {
		components: [
			for c in _admin.components {c},
			for c in _adopt.components {c},
			for c in _install.components {c},
			for c in _migrate.components {c},
		]
		policies: [
			for p in _install.policies {p},
			for p in _migrate.policies {p},
			for p in _admin.policies {p},
			for p in _adopt.policies {p},
			{
				// Hub only: VelaUX runs beside the KubeVela it serves.
				type: "topology"
				name: _topology
				properties: clusters: ["local"]
			},
			if parameter.chartInstall {
				type: "override"
				name: "velaux-deploy"
				// The chart reads its release from the migrations' record, so the record deploys with it.
				properties: selector: [for c in _admin.components {c.name}, for c in _adopt.components {c.name}, for c in _install.components {c.name}, if _migrate.record {"\(_install.name)-migrate"}]
			},
			if parameter.chartInstall if _kubeapi {
				// The datastore's namespace stays when the addon goes, with VelaUX's records in it: KubeVela ignores the
				// chart's helm.sh/resource-policy keep.
				type: "garbage-collect"
				name: "velaux-keep-store"
				properties: rules: [{
					selector: {componentNames: [_install.name], resourceTypes: ["Namespace"], resourceNames: [_store]}
					strategy: "never"
				}]
			},
			if parameter.chartInstall if _kubeapi {
				// VelaUX 1.x made the namespace itself, and an earlier disable left it to no Application: KubeVela
				// applies over such an object only when told to.
				type: "take-over"
				name: "velaux-store-take-over"
				properties: rules: [{selector: {componentNames: [_install.name], resourceTypes: ["Namespace"], resourceNames: [_store]}}]
			},
		]
	}
}
