package main

import (
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"list"
	"strings"
)

// Chart 0.26.0 runs Dex v2.46.0; v2.46.1 changes one thing, distrusting the compromised eMudhra intermediates.
_pinTag: [if parameter.version =~ "^=?v?0\\.26\\.0$" {"v2.46.1"}, null][0]

_envs: [for s in [if parameter.connectorSecrets != _|_ {parameter.connectorSecrets}, []][0] {s.env}]
_problems: [
	if parameter.highAvailability if parameter.replicas < 2 {
		"highAvailability needs replicas of 2 or more: a PodDisruptionBudget over one pod blocks every node drain"
	},
	for e in _envs if e == "DEX_FRONTEND_DIR" {
		"connectorSecrets can't set DEX_FRONTEND_DIR, which the addon sets for the KubeVela look"
	},
	for i, e in _envs if list.Contains(list.Slice(_envs, 0, i), e) {
		"connectorSecrets sets \(e) twice"
	},
]
// Addon templates take no errs, so a refusal is a conflict whose path is the message.
if len(_problems) > 0 {
	_refuse: "\(_problems[0])": true & false
}

_install: {
	name: "dex"
	// VelaUX proxies /dex to dex.vela-system and writes the config Secret there, which Dex mounts from its own namespace.
	namespace: "vela-system"
	chart: {
		source:  "dex"
		repoURL: "https://charts.dexidp.io"
		version: parameter.version
		// 0.x's pin: every value the addon sets is there from this chart on.
		minVersion: "0.15.3"
	}
	// The chart installs no CRDs: Dex makes its own storage CRDs at start, which no installer tracks.
	crdNames: []
	keepCRDs: false
	// Dex mounts the config Secret, so the chart waits for the Job that writes it.
	chartsAfter: [_init.job.name]

	// Each parameter becomes a default, so the same key in parameter.values wins.
	values: {
		replicaCount: *parameter.replicas | _
		configSecret: {create: *false | _, name: *parameter.configSecret | _}
		envVars: *[
			{name: "DEX_FRONTEND_DIR", value: "/srv/dex/web"},
			if parameter.connectorSecrets != _|_ for s in parameter.connectorSecrets {
				name: s.env
				valueFrom: secretKeyRef: {name: s.secret, key: s.key}
			},
		] | _
		volumeMounts: *[for t in ["light", "dark"] for f in ["logo", "favicon"] {
			name:      "\(f)-\(t)"
			mountPath: "/srv/dex/web/themes/\(t)/\(f).png"
			subPath:   "\(f).png"
		}] | _
		volumes: *[for t in ["light", "dark"] for f in ["logo", "favicon"] {
			name: "\(f)-\(t)"
			secret: {secretName: "kubevela-logo", items: [{key: "\(f)-\(t)", path: "\(f).png"}]}
		}] | _
		if _pinTag != null || parameter.imageRegistry != _|_ {
			image: {
				if parameter.imageRegistry != _|_ {repository: *"\(strings.TrimSuffix(parameter.imageRegistry, "/"))/dexidp/dex" | _}
				if _pinTag != null {tag: *_pinTag | _}
			}
		}
		if parameter.highAvailability {
			podDisruptionBudget: {enabled: *true | _, minAvailable: *1 | _}
		}
		if parameter.monitoring {
			serviceMonitor: enabled: *true | _
		}
		if parameter.resources != _|_ {resources: *parameter.resources | _}
		if parameter.nodeSelector != _|_ {nodeSelector: *parameter.nodeSelector | _}
		if parameter.tolerations != _|_ {tolerations: *parameter.tolerations | _}
		if parameter.affinity != _|_ {affinity: *parameter.affinity | _}
		if parameter.priorityClassName != _|_ {priorityClassName: *parameter.priorityClassName | _}
		if parameter.imagePullSecrets != _|_ {imagePullSecrets: *[for n in parameter.imagePullSecrets {name: n}] | _}
	}
}

// _init writes the config Secret when there is none, so Dex starts before anyone opens VelaUX, which otherwise writes it
// on the first visit to its settings or sign-in page. The config is the one VelaUX starts with, its client secret made
// in the pod, so it never passes through KubeVela. A Secret already there, VelaUX's or anyone's, is left as it is: the
// Job only reads and creates. Its access: get on that one Secret, and create on Secrets in vela-system, as RBAC can't
// narrow create to a name.
_init: {
	let N = "dex-config-init"
	let Script = """
		set -eu
		if [ -n "$(kubectl get secret "$SECRET" -n vela-system --ignore-not-found -o name)" ]; then
			echo "vela-system/$SECRET is there: left as it is"
			exit 0
		fi
		client=$(od -An -tx1 -N32 /dev/urandom | tr -d ' \\n')
		cat >/tmp/config.yaml <<EOF
		issuer: http://velaux.com/dex
		web:
		  http: 0.0.0.0:5556
		storage:
		  type: kubernetes
		  config:
		    inCluster: true
		staticClients:
		- id: velaux
		  name: VelaUX
		  secret: $client
		  redirectURIs:
		  - http://velaux.com/callback
		enablePasswordDB: true
		EOF
		# VelaUX may write it between the read and here: its config wins.
		if out=$(kubectl create secret generic "$SECRET" -n vela-system --from-file=config.yaml=/tmp/config.yaml 2>&1); then
			echo "wrote VelaUX's starting config into vela-system/$SECRET"
		elif printf '%s' "$out" | grep -q AlreadyExists; then
			echo "vela-system/$SECRET is there: left as it is"
		else
			echo "$out" >&2
			exit 1
		fi
		"""
	let Spec = {
		type: "task"
		dependsOn: ["\(N)-access"]
		properties: {
			// Pinned by digest: kubectl.
			image:   "alpine/k8s:1.35.10@sha256:6b9b607247ab8f0d0bd2d6173a0b842b4d173c652475c9a715eec0c7ef27eac5"
			restart: "OnFailure"
			cmd: ["sh", "-c", Script]
			env: [{name: "HOME", value: "/tmp"}, {name: "SECRET", value: parameter.configSecret}]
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
				{op: "add", path: "/spec/template/spec/volumes", value: [{name: "tmp", emptyDir: {}}]},
				{op: "add", path: "/spec/template/spec/containers/0/volumeMounts", value: [{name: "tmp", mountPath: "/tmp"}]},
			]
		}]
	}
	access: {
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
				{apiGroups: [""], resources: ["secrets"], resourceNames: [parameter.configSecret], verbs: ["get"]},
				{apiGroups: [""], resources: ["secrets"], verbs: ["create"]},
			]
		}, {
			apiVersion: "rbac.authorization.k8s.io/v1"
			kind:       "RoleBinding"
			metadata: {name: N, namespace: "vela-system"}
			roleRef: {apiGroup: "rbac.authorization.k8s.io", kind: "Role", name: N}
			subjects: [{kind: "ServiceAccount", name: N, namespace: "vela-system"}]
		}]
	}
	// A Job's pod template can't change, so another Secret is another Job.
	job: Spec & {name: "\(N)-\(strings.SliceRunes(hex.Encode(sha256.Sum256(json.Marshal(Spec))), 0, 10))"}
	components: [if parameter.chartInstall for c in [access, job] {c}]
	policies: [if parameter.chartInstall {
		// Deleting a Job orphans its pods unless told otherwise. By type, not name: the Job being replaced is an
		// earlier revision's, under a name this one no longer has.
		name: "\(N)-clean-up"
		type: "garbage-collect"
		properties: rules: [{selector: {componentTypes: ["task"], resourceTypes: ["Job"]}, propagation: "cascading"}]
	}]
}

_migrate: {
	topology: "deploy-dex"
	// 0.x installed the chart through the fluxcd addon: a HelmRelease dex in vela-system, whose release is plain dex.
	from: major: 0
	takeover: {
		version:     "0.x"
		helmRelease: "vela-system/dex"
		release:     "dex"
	}
	// An upgrade that runs migrations deploys these between its phases.
	deploy: [for c in _install.components {c.name}, _logo.name, for c in _init.components {c.name}]
	access: [{
		apiGroups: ["helm.toolkit.fluxcd.io"]
		resources: ["helmreleases"]
		resourceNames: ["dex"]
		verbs: ["get", "patch"]
	}]
}

output: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	spec: {
		components: [for c in _install.components {c}, _logo, for c in _init.components {c}, for c in _migrate.components {c}]
		policies: [for p in _install.policies {p}, for p in _init.policies {p}, for p in _migrate.policies {p}, {
			// The hub alone: VelaUX runs there and proxies to Dex.
			type: "topology"
			name: "deploy-dex"
			properties: clusters: ["local"]
		}]
	}
}
