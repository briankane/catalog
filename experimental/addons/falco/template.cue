package main

import (
	"strconv"
	"strings"
)

// The CRD files under the operator chart's crds/ at each minor this addon knows. 0.4 adds ArtifactNode's, which the
// artifacts' health is read from.
_crdFiles: "0.4": [
	"artifact.falcosecurity.dev_artifactnodes",
	"artifact.falcosecurity.dev_configs",
	"artifact.falcosecurity.dev_plugins",
	"artifact.falcosecurity.dev_rulesfiles",
	"instance.falcosecurity.dev_components",
	"instance.falcosecurity.dev_falcos",
]

// _mm is the version's major and minor, where it has them.
_mm: [if parameter.version =~ "^[0-9]+\\.[0-9]+\\." {[for x in strings.Split(parameter.version, ".")[0:2] {strconv.Atoi(x)}]}, [0, 0]][0]
_known: [for k, _ in _crdFiles {k}]
// A minor the addon doesn't list takes 0.4's files, so the URLs build while the version is refused.
_minor: [if _crdFiles["\(_mm[0]).\(_mm[1])"] != _|_ {"\(_mm[0]).\(_mm[1])"}, "0.4"][0]
_newer: _mm[0] > 0 || _mm[1] > 4

_ui: parameter.alerts.enabled && parameter.ui.enabled
_problems: [
	for k in ["alertmanagerURL", "lokiURL", "secret", "minPriority"] if !parameter.alerts.enabled if parameter.alerts[k] != _|_ {
		"alerts.\(k) is sent by Falcosidekick, which alerts.enabled false turns off"
	},
	if !parameter.alerts.enabled if parameter.ui.enabled {
		"ui shows what Falcosidekick receives, which alerts.enabled false turns off"
	},
	if _ui if parameter.secretSource == "external-secrets" if parameter.uiLogin == _|_ {
		"secretSource external-secrets with the UI on needs uiLogin: where the UI's login lives in the store"
	},
	// A minor the addon doesn't list may ship other CRD files, or change the API the definitions write.
	if parameter.chartInstall if _newer if _mm[0] == 0 {
		"Falco Operator chart \(parameter.version) is newer than this addon knows: it applies the CRDs of chart \(strings.Join(_known, ", ")) only. Upgrade the addon for a later chart"
	},
]
if len(_problems) > 0 {
	_refuse: "\(_problems[0])": true & false
}

let NS = parameter.namespace
_registry: [if parameter.imageRegistry != _|_ {strings.TrimSuffix(parameter.imageRegistry, "/")}, ""][0]

// The UI's login, copied from vela-system or generated, into the namespace the chart reads it from.
_copy: _secretCopy & {
	#name:      "falco"
	#namespace: NS
	#secret:    parameter.ui.loginSecret
	#on:        parameter.chartInstall && _ui && parameter.secretSource == "config"
	#keys: ["FALCOSIDEKICK_UI_USER"]

	// With no Secret made, a login for admin with a random password.
	#generate: {
		image: "alpine/k8s:1.35.10@sha256:6b9b607247ab8f0d0bd2d6173a0b842b4d173c652475c9a715eec0c7ef27eac5"
		script: """
			printf 'admin:%s' "$(head -c 24 /dev/urandom | base64 | tr -d '/+=\\n')" >"$OUT/FALCOSIDEKICK_UI_USER"
			"""
	}
}
if _ui if parameter.secretSource == "external-secrets" if parameter.uiLogin != _|_ {
	_secretSource: secrets: "\(parameter.ui.loginSecret)": {
		namespace: NS
		data: FALCOSIDEKICK_UI_USER: parameter.uiLogin
	}
}

// Falcosidekick's labels for the app and component each alert names, from the fields the addon's Config adds.
_appLabels: "vela_app,vela_component"

// Where the Falco pods go, merged into the Falco's pod template.
_podSpec: {
	// The pod spec's schema needs containers, so Falco's is named even with nothing to set on it.
	containers: [{
		name: "falco"
		if parameter.resources != _|_ {resources: parameter.resources}
	}]
	if parameter.nodeSelector != _|_ {nodeSelector: parameter.nodeSelector}

	// The falco chart's default: Falco watches the control plane's nodes too.
	tolerations: *[{key: "node-role.kubernetes.io/control-plane", operator: "Exists", effect: "NoSchedule"}] | _
	if parameter.tolerations != _|_ {tolerations: parameter.tolerations}
	if parameter.affinity != _|_ {affinity: parameter.affinity}
	if parameter.priorityClassName != _|_ {priorityClassName: parameter.priorityClassName}
	if parameter.imagePullSecrets != _|_ {imagePullSecrets: [for n in parameter.imagePullSecrets {name: n}]}
}

_ruleSets: [
	{key: "stable", name: "falco-rules", priority: 50},
	{key: "incubating", name: "falco-incubating-rules", priority: 51},
	{key: "sandbox", name: "falco-sandbox-rules", priority: 52},
]
let Artifact = "artifact.falcosecurity.dev/v1alpha1"

// What the operator runs Falco from: the Falco itself, the container plugin the rules read pod and container fields
// through, the default rules, and the addon's config over the operator's base config.
_instance: {
	name: "falco-instance"
	type: "k8s-objects"
	// The operator's chart on vela, the HelmReleases or Applications otherwise: Falco and its artifacts go before them.
	dependsOn: [[if parameter.installWith == "vela" {"falco-operator"}, "falco"][0]]
	properties: objects: [{
		apiVersion: "instance.falcosecurity.dev/v1alpha1"
		kind:       "Falco"
		metadata: {
			name:      "falco"
			namespace: NS
			// Deleted only once its DaemonSet is, so the operator outlives the sidecars' hold on its ArtifactNodes.
			finalizers: ["foregroundDeletion"]
		}
		spec: {
			if parameter.falcoVersion != _|_ {version: parameter.falcoVersion}
			podTemplateSpec: spec: _podSpec
		}
	}, {
		apiVersion: Artifact
		kind:       "Plugin"
		metadata: {name: "container", namespace: NS}
		spec: ociArtifact: {
			image: {repository: "falcosecurity/plugins/plugin/container", tag: "0.7"}
			registry: name: "ghcr.io"
		}
	}, for r in _ruleSets if parameter.defaultRules[r.key] {
		apiVersion: Artifact
		kind:       "Rulesfile"
		metadata: {name: r.name, namespace: NS}
		spec: {
			ociArtifact: {
				image: {repository: "falcosecurity/rules/\(r.name)", tag: parameter.rulesVersions[r.key]}
				registry: name: "ghcr.io"
			}
			priority: r.priority
		}
	}, {
		apiVersion: Artifact
		kind:       "Config"
		metadata: {name: "falco-addon", namespace: NS}
		spec: {
			priority: 40
			config: {
				json_output: true
				priority:    parameter.minPriority
				// Each alert names the Application and component of the pod it came from.
				append_output: [{extra_fields: [
					{vela_app: "%k8s.pod.label[app.oam.dev/name]"},
					{vela_component: "%k8s.pod.label[app.oam.dev/component]"},
				]}]
				if parameter.alerts.enabled {
					http_output: {enabled: true, url: "http://falcosidekick.\(NS).svc:2801/"}
				}
			}
		}
	}, if parameter.falcoConfig != _|_ {
		apiVersion: Artifact
		kind:       "Config"
		metadata: {name: "falco-overrides", namespace: NS}
		spec: {priority: 90, config: parameter.falcoConfig}
	}, if parameter.monitoring {
		apiVersion: "monitoring.coreos.com/v1"
		kind:       "PodMonitor"
		metadata: {name: "falco", namespace: NS}
		spec: {
			selector: matchLabels: {"app.kubernetes.io/name": "falco", "app.kubernetes.io/instance": "falco"}
			podMetricsEndpoints: [{port: "web", path: "/metrics"}]
		}
	}]
}

_install: {
	// The CRDs the CRDs Job applies, for the owners check to read by name.
	crdNames: [
		"artifactnodes.artifact.falcosecurity.dev",
		"components.instance.falcosecurity.dev",
		"configs.artifact.falcosecurity.dev",
		"falcos.instance.falcosecurity.dev",
		"plugins.artifact.falcosecurity.dev",
		"rulesfiles.artifact.falcosecurity.dev",
	]

	name:      "falco"
	namespace: NS
	chart: {
		source:  "falco-operator"
		repoURL: "https://falcosecurity.github.io/charts"
		version: parameter.version
		// ArtifactNode, whose conditions the artifacts' health aggregates, and the six CRD files start at 0.4.0.
		minVersion: "0.4.0"
	}
	// The CRDs sit in the operator chart's crds/, which no installer upgrades, and two of them are over 600 KiB each.
	crdJob: urls: [for f in _crdFiles[_minor] {"\(strings.TrimSuffix(parameter.crdsURL, "/"))/falco-operator-\(parameter.version)/charts/falco-operator/crds/\(f).yaml"}]
	charts: [{
		name: "falco-operator"
		health: [{resource: {kind: "Deployment", name: "falco-operator"}, condition: type: "Available"}]
		// Each parameter becomes a default, so the same key in parameter.values wins.
		values: {
			artifactOperatorAppArmorUnconfined: *parameter.appArmorUnconfined | _
			// KubeVela's labels on the Falco stay off the DaemonSet and RBAC the operator makes from it, which KubeVela
			// would otherwise take for its own.
			excludedLabels: *["app.oam.dev/*", "oam.dev/*"] | _
			if _registry != "" {imageRegistry: *_registry | _}
			if parameter.imagePullSecrets != _|_ {imagePullSecrets: *[for n in parameter.imagePullSecrets {name: n}] | _}
			if len(_copy.chartObjects) > 0 {extraObjects: *_copy.chartObjects | _}
		}
	}, if parameter.alerts.enabled {
		name:    "falcosidekick"
		version: "0.14.3"
		after: ["falco-operator"]
		values: {
			// The address the addon's Config gives Falco, whatever the release is called.
			fullnameOverride: *"falcosidekick" | _
			config: {
				prometheus: extralabels: *_appLabels | _
				if parameter.alerts.secret != _|_ {existingSecret: *parameter.alerts.secret | _}
				if parameter.alerts.alertmanagerURL != _|_ {
					alertmanager: {
						hostport: *parameter.alerts.alertmanagerURL | _
						// Alertmanager 0.27 dropped the v1 API the chart posts to by default.
						endpoint: *"/api/v2/alerts" | _
						// Every output field is a label already, vela_app and vela_component among them. Alertmanager's
						// extralabels are fixed name:value pairs, and naming a field there blanks it.
						if parameter.alerts.minPriority != _|_ {minimumpriority: *parameter.alerts.minPriority | _}
					}
				}
				if parameter.alerts.lokiURL != _|_ {
					loki: {
						hostport:    *parameter.alerts.lokiURL | _
						extralabels: *_appLabels | _
						if parameter.alerts.minPriority != _|_ {minimumpriority: *parameter.alerts.minPriority | _}
					}
				}
			}
			if parameter.ui.enabled {
				webui: {
					enabled: *true | _
					// The login comes from the Secret alone: the chart's own default is admin:admin.
					user:           *"" | _
					existingSecret: *parameter.ui.loginSecret | _
					if parameter.ui.ttl != _|_ {ttl: *parameter.ui.ttl | _}
					if _registry != "" {
						image: registry: *_registry | _
						initContainer: image: registry: *_registry | _
						redis: image: registry:         *_registry | _
					}
				}
			}
			if parameter.monitoring {
				serviceMonitor: enabled:  *true | _
				prometheusRules: enabled: *true | _
			}
			if parameter.dashboards {
				grafana: dashboards: enabled: *true | _
			}
			if _registry != "" {image: registry: *_registry | _}
			if parameter.imagePullSecrets != _|_ {imagePullSecrets: *parameter.imagePullSecrets | _}
		}
	}]

	// Holds the addon's health until Falco is up on each cluster: the instance's objects are healthy once applied.
	ready: after: [if parameter.chartInstall {
		name: "falco-ready"
		type: "falco-ready"
		// The first start pulls Falco's image and loads its eBPF probe on each node.
		timeout: "10m"
		properties: {namespace: NS, policies: ["deploy-falco"]}
	}]
}

output: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	spec: {
		components: [
			for c in _install.components {c},
			if parameter.chartInstall {_instance},
			for c in _copy.components {c},
			for c in _secretSource.components {c},
		]
		policies: [for p in _install.policies {p}, for p in _copy.policies {p}, {
			type: "topology"
			name: "deploy-falco"
			properties: {
				if parameter.clusters != _|_ {clusters: parameter.clusters}
				if parameter.clusters == _|_ {clusterLabelSelector: {}}
			}
		}, if parameter.chartInstall {
			// Falco and its artifacts go before the operator, which releases what the sidecars hold on their nodes.
			name: "falco-instance-first"
			type: "garbage-collect"
			properties: order: "dependency"
		}]
	}
}
