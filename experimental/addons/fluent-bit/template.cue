package main

import (
	"list"
	"strings"
)

let NS = "fluent"
_registry: [if parameter.imageRegistry != _|_ {strings.TrimSuffix(parameter.imageRegistry, "/")}, ""][0]
_filesystem: parameter.buffer.type == "filesystem"
_outputs: *parameter.outputs | []

// The thirteen Fluent Bit CRDs of the operator chart's crds/, by plural. Fluentd's aren't installed.
_crdPlurals: [
	"clusterfilters", "clusterfluentbitconfigs", "clusterinputs", "clustermultilineparsers", "clusteroutputs",
	"clusterparsers", "collectors", "filters", "fluentbitconfigs", "fluentbits", "multilineparsers", "outputs", "parsers",
]

// The credentials each output type takes, by the operator's field for each. Every one is a Secret reference: Fluent
// Bit reads a header only as text or from the agents' environment, which every team's own Secret values can name.
_credentialFields: {
	loki: {httpUser: "httpUser", httpPassword: "httpPassword", bearerToken: "bearerToken", tenantID: "tenantID"}
	opentelemetry: {httpUser: "httpUser", httpPassword: "httpPassword"}
	elasticsearch: {httpUser: "httpUser", httpPassword: "httpPassword", cloudAuth: "cloudAuthSecret"}
	opensearch: {httpUser: "httpUser", httpPassword: "httpPassword"}
	http: {httpUser: "httpUser", httpPassword: "httpPassword"}
	splunk: {httpUser: "httpUser", httpPassword: "httpPassword", splunkToken: "splunkToken"}
	datadog: {apiKey: "apikey"}
	forward: {username: "username", password: "password"}
	s3: {}
	stdout: {}
}
_plugin: {
	loki:          "loki"
	opentelemetry: "opentelemetry"
	elasticsearch: "es"
	opensearch:    "opensearch"
	http:          "http"
	s3:            "s3"
	datadog:       "datadog"
	splunk:        "splunk"
	forward:       "forward"
	stdout:        "stdout"
}
_port: {loki: 3100, opentelemetry: 4318, elasticsearch: 9200, opensearch: 9200, http: 80, splunk: 8088, forward: 24224}

_names: [for o in _outputs {o.name}]
_problems: [
	for i, n in _names if list.Contains(list.Slice(_names, 0, i), n) {"outputs names \(n) more than once"},
	for o in _outputs if o.type != "datadog" && o.type != "s3" && o.type != "stdout" if o.host == _|_ {"output \(o.name) needs a host"},
	for o in _outputs if o.credentials != _|_ if len(_credentialFields[o.type]) == 0 {
		"output \(o.name): a \(o.type) output takes no credentials\([if o.type == "s3" {": it writes as the agents' own cloud identity"}, ""][0])"
	},
	for o in _outputs if o.credentials != _|_ if len(_credentialFields[o.type]) > 0 for k, _ in o.credentials.keys if _credentialFields[o.type][k] == _|_ {
		"output \(o.name): a \(o.type) output takes credentials \(strings.Join([for f, _ in _credentialFields[o.type] {f}], ", ")), not \(k)"
	},
	for o in _outputs if o.headers != _|_ for h, _ in o.headers if h =~ "(?i)(authorization|token|secret|password|api-?key|cookie)" {
		"output \(o.name): headers \(h) is a credential, which Fluent Bit reads only from the agents' environment, and every team's Secret values can name it there: use credentials.keys, or an output that takes them"
	},
]
if len(_problems) > 0 {
	_refuse: "\(_problems[0])": true & false
}

// What an output matching every namespace reads: a record still tagged kube.*, or one a team's pipeline re-tagged under
// its namespace's hash; with nodeLogs, the journal's service.* too. One with namespaces reads those from the tag, which
// is the container log's file name, <pod>_<namespace>_<container>-<id>.log.
_match: {
	_o: {...}
	out: [
		if _o.namespaces != _|_ {#"^(?:[0-9a-f]{32}\.)?kube\.var\.log\.containers\.[^_]+_(?:\#(strings.Join(_o.namespaces, "|")))_"#},
		if parameter.nodeLogs {#"^(?:(?:[0-9a-f]{32}\.)?kube|service)\."#},
		#"^(?:[0-9a-f]{32}\.)?kube\."#,
	][0]
}

_clusterOutput: {
	_o: {...}
	let O = _o
	out: {
		apiVersion: "fluentbit.fluent.io/v1alpha2"
		kind:       "ClusterOutput"
		metadata: {name: "fluent-bit-\(_o.name)", labels: "fluentbit.fluent.io/enabled": "true"}
		spec: {
			matchRegex: (_match & {_o: O}).out
			alias: _o.name
			// With filesystem buffering, an output that is down keeps what it hasn't taken, up to outputLimit.
			if _filesystem && _o.type != "s3" && _o.type != "stdout" {retry_limit: "no_limits"}
			(_plugin[_o.type]): {
				if _o.type == "datadog" {
					host:     *_o.host | "http-intake.logs.datadoghq.com"
					tls:      true
					compress: "gzip"
				}
				if _o.type != "datadog" && _o.type != "s3" && _o.type != "stdout" {
					host: _o.host
					port: *_o.port | _port[_o.type]
					if _o.tls {tls: verify: true}
				}
				if _o.type == "loki" {
					if _o.path != _|_ {uri: _o.path}
					labels: *_o.labels | [
						"namespace=$kubernetes['namespace_name']",
						"app=$kubernetes['labels']['app.oam.dev/name']",
						"component=$kubernetes['labels']['app.oam.dev/component']",
					]
					lineFormat: "json"
				}
				if _o.type == "opentelemetry" {
					logsUri: *_o.path | "/v1/logs"
					if _o.headers != _|_ {header: _o.headers}
				}
				if _o.type == "http" {
					uri:    *_o.path | "/"
					format: "json_lines"
					if _o.headers != _|_ {headers: _o.headers}
				}
				if _o.type == "elasticsearch" || _o.type == "opensearch" {
					index: *_o.index | "fluent-bit"
					suppressTypeName: [if _o.type == "elasticsearch" {"On"}, true][0]
					replaceDots: true
				}
				if _o.type == "splunk" if _o.index != _|_ {eventIndex: _o.index}
				if _o.type == "s3" {
					Bucket: _o.bucket
					Region: _o.region
					if _o.endpoint != _|_ {Endpoint: _o.endpoint}
					TotalFileSize: "50M"
					UploadTimeout: "1m"
					UsePutObject:  true
				}
				if _o.type == "stdout" {format: "json_lines"}
				if _o.type == "datadog" {
					if _o.service != _|_ {dd_service: _o.service}
					dd_source: "kubernetes"
					if _o.tags != _|_ {dd_tags: _o.tags}
				}
				if _o.credentials != _|_ for k, ref in _o.credentials.keys if _credentialFields[_o.type][k] != _|_ {
					(_credentialFields[_o.type][k]): valueFrom: secretKeyRef: {name: parameter.credentialsSecret, key: ref}
				}
				if _filesystem && _o.type != "s3" && _o.type != "stdout" && _o.type != "datadog" {totalLimitSize: parameter.buffer.outputLimit}
			}
		}
	}
}

_open: [for o in _outputs if o.credentials == _|_ {(_clusterOutput & {_o: o}).out}]
_credentialed: [for o in _outputs if o.credentials != _|_ {(_clusterOutput & {_o: o}).out}]
_keys: list.SortStrings([for k, _ in {for o in _outputs if o.credentials != _|_ for _, ref in o.credentials.keys {(ref): true}} {k}])

// Drops what a pod's own annotations ask, from the logs trait, for every output, before a team's re-tagging; then strips
// the annotations unless podMetadata keeps them.
_drop: #"""
	local KEEP_ANNOTATIONS = \#(parameter.podMetadata.annotations)
	local LEVELS = "fluent-bit.addons.oam.dev/drop-levels"
	local PATHS = "fluent-bit.addons.oam.dev/drop-paths"

	local function listed(csv, value)
	  for item in string.gmatch(csv, "[^,]+") do
	    if item == value then return true end
	  end
	  return false
	end

	function drop(tag, timestamp, record)
	  local k = record["kubernetes"]
	  local a = k and k["annotations"]
	  if a == nil then return 0, timestamp, record end
	  local levels = a[LEVELS]
	  local level = record["level"]
	  if levels and type(level) == "string" and listed(levels, string.lower(level)) then
	    return -1, timestamp, record
	  end
	  local paths = a[PATHS]
	  if paths then
	    local path, line = record["path"], record["log"]
	    for p in string.gmatch(paths, "[^,]+") do
	      if type(path) == "string" and string.sub(path, 1, #p) == p then return -1, timestamp, record end
	      if type(line) == "string" and string.find(line, p, 1, true) then return -1, timestamp, record end
	    end
	  end
	  if KEEP_ANNOTATIONS then return 0, timestamp, record end
	  k["annotations"] = nil
	  return 2, timestamp, record
	end
	"""#

_platform: {
	name:      "fluent-bit-platform"
	type:      "k8s-objects"
	dependsOn: _install._crds.first
	properties: objects: [{
		apiVersion: "fluentbit.fluent.io/v1alpha2"
		kind:       "ClusterFilter"
		metadata: {name: "fluent-bit-drop", labels: "fluentbit.fluent.io/enabled": "true"}
		// After the chart's kubernetes filter, which reads the annotations into the record.
		spec: {
			match:   "kube.*"
			ordinal: 100
			filters: [{lua: {call: "drop", code: _drop}}]
		}
	}, {
		apiVersion: "fluentbit.fluent.io/v1alpha2"
		kind:       "ClusterParser"
		metadata: {name: "logfmt", labels: "fluentbit.fluent.io/enabled": "true"}
		spec: logfmt: {}
	}, for o in _open {o}]
}

// The Fluent Operator renders no agent config at all while a ClusterOutput names a Secret or key that is missing, so
// these go once fluent-bit-credentials has seen every key.
_withCredentials: {
	name: "fluent-bit-outputs"
	type: "k8s-objects"
	dependsOn: [_platform.name]
	properties: objects: _credentialed
}

_install: {
	crdNames: [for p in _crdPlurals {"\(p).fluentbit.fluent.io"}]
	name:      "fluent-operator"
	namespace: NS
	chart: {
		source:  "fluent-operator"
		repoURL: "https://fluent.github.io/helm-charts"
		version: parameter.version
		// 4.5.0 is operator 3.12.0, the first to render namespaced Outputs' Secrets from their own namespace and to
		// refuse a value that would open a new section of the agents' config.
		minVersion: "4.5.0"
		majors: [4]
	}
	// The CRDs sit in the chart's crds/, which no installer upgrades. The chart index names the operator release
	// each chart version ships, whose tag holds them.
	crdJob: {
		script: #"""
			mkdir -p /tmp/crds
			app=$(curl -fsSL "$CHART_INDEX" | yq '.entries."fluent-operator"[] | select(.version == env(CHART_VERSION)) | .appVersion')
			[ -n "$app" ] || { echo "chart fluent-operator $CHART_VERSION isn't in $CHART_INDEX"; exit 1; }
			app=${app#v}
			for p in $CRD_PLURALS; do
				curl -fsSL "$CRDS_URL/v$app/charts/fluent-operator/crds/fluentbit.fluent.io_$p.yaml" -o "/tmp/crds/$p.yaml"
			done
			kubectl apply --server-side --force-conflicts --field-manager="$FIELD_MANAGER" -f /tmp/crds/
			"""#
		env: [
			{name: "CHART_VERSION", value: parameter.version},
			{name: "CHART_INDEX", value: "\(strings.TrimSuffix(*parameter.chart.repoURL | "https://fluent.github.io/helm-charts", "/"))/index.yaml"},
			{name: "CRDS_URL", value: strings.TrimSuffix(parameter.crdsURL, "/")},
			{name: "CRD_PLURALS", value: strings.Join(_crdPlurals, " ")},
		]
	}
	// The chart installs twice: the operator, then the agents' FluentBit and their config. Disabling deletes the agents
	// first, while the operator still runs to remove the FluentBit's finalizer, then the operator.
	charts: [{
		name: "fluent-operator"
		health: [{resource: {kind: "Deployment", name: "fluent-operator"}, condition: type: "Available"}]
		// Each parameter becomes a default, so the same key in parameter.values wins.
		values: {
			containerRuntime: *"containerd" | _
			Kubernetes:       *true | _
			operator: {
				disableComponentControllers: *"fluentd" | _
				if parameter.operatorResources != _|_ {resources: *parameter.operatorResources | _}
				if _registry != "" {image: registry: *_registry | _}
				if parameter.imagePullSecrets != _|_ {imagePullSecrets: *[for n in parameter.imagePullSecrets {name: n}] | _}
				if parameter.monitoring {serviceMonitor: enable: *true | _}
			}
			fluentd: enable:   *false | _
			fluentbit: enable: false
		}
	}, {
		name:   "fluent-bit"
		source: "fluent-operator"
		after: ["fluent-operator"]
		values: {
			containerRuntime: *"containerd" | _
			Kubernetes:       *true | _
			operator: enable: false
			fluentd: enable:  *false | _
			fluentbit: {
				enable:   true
				logLevel: *parameter.logLevel | _
				// The agents' own logs are never collected, so what they log about sending can't loop back.
				annotations: "fluentbit.io/exclude": *"true" | _
				// Off, a selector no FluentBitConfig can match, as an empty one matches every namespace's.
				namespaceFluentBitCfgSelector: *[
					if parameter.teamPipelines {matchLabels: "fluent-bit.addons.oam.dev/pipeline": "true"},
					{matchExpressions: [
						{key: "fluent-bit.addons.oam.dev/pipeline", operator: "In", values: ["true"]},
						{key: "fluent-bit.addons.oam.dev/pipeline", operator: "NotIn", values: ["true"]},
					]},
				][0] | _
				tolerations: *[if parameter.tolerations != _|_ {parameter.tolerations}, [{operator: "Exists"}]][0] | _
				input: {
					tail: storageType: *parameter.buffer.type | _
					systemd: enable:   *parameter.nodeLogs | _
				}
				filter: {
					// Annotations are read so the drop filter can, which removes them unless podMetadata keeps them.
					kubernetes: {
						labels:            *parameter.podMetadata.labels | _
						annotations:       *true | _
						k8sLoggingParser:  *parameter.podDirectives | _
						k8sLoggingExclude: *parameter.podDirectives | _
						mergeLog:          *true | _
						keepLog:           *true | _
					}
					systemd: enable:   *parameter.nodeLogs | _
					multiline: enable: *parameter.multiline | _
				}
				// On the node's /var/lib/fluent-bit, beside the tail positions.
				if _filesystem {
					service: storage: {
						path:            *"/fluent-bit/tail/buffer" | _
						sync:            *"normal" | _
						checksum:        *"off" | _
						backlogMemLimit: *"5M" | _
					}
				}

				// Outputs come only from the addon's outputs parameter.
				output: {
					es: enable:     *false | _
					kafka: enable:  *false | _
					loki: enable:   *false | _
					stdout: enable: *false | _
				}
				if parameter.fluentBitImage != _|_ {image: tag: *parameter.fluentBitImage | _}
				if _registry != "" {image: registry: *_registry | _}
				if parameter.imagePullSecrets != _|_ {imagePullSecrets: *[for n in parameter.imagePullSecrets {name: n}] | _}
				if parameter.resources != _|_ {resources: *parameter.resources | _}
				if parameter.nodeSelector != _|_ {nodeSelector: *parameter.nodeSelector | _}
				if parameter.affinity != _|_ {affinity: *parameter.affinity | _}
				if parameter.priorityClassName != _|_ {priorityClassName: *parameter.priorityClassName | _}
				if parameter.monitoring {serviceMonitor: enable: *true | _}
			}
		}
	}]

	// One log tailer per cluster, then the deploy; outputs with credentials once their Secret has every key.
	if len(_credentialed) == 0 {
		deploySteps: [
			{name: "fluent-bit-check", type: "fluent-bit-tailer-check"},
			{name: "deploy-fluent-bit", type: "deploy", properties: policies: [_install._ownComponents.name, "deploy-fluent-bit"]},
		]
	}
	if len(_credentialed) > 0 {
		deploySteps: [
			{name: "fluent-bit-check", type: "fluent-bit-tailer-check"},
			{name: "deploy-fluent-bit", type: "deploy", properties: policies: ["fluent-bit-components-first", "deploy-fluent-bit"]},
			{
				name: "fluent-bit-credentials"
				type: "fluent-bit-credentials-wait"
				properties: {namespace: NS, secret: parameter.credentialsSecret, keys: _keys}
			},
			{name: "deploy-fluent-bit-outputs", type: "deploy", properties: policies: [_install._ownComponents.name, "deploy-fluent-bit"]},
		]
	}
}

// Flux and Argo CD get the agents' release as a component of its own, after the operator's, so disabling deletes it
// first on every installer.
_split:  parameter.chartInstall && parameter.installWith != "vela"
_agents: "fluent-bit"
_installComponents: [
	for c in _install.components if !_split || c.name != _install.name {c},
	if _split for c in _install.components if c.name == _install.name {
		{for k, v in c if k != "properties" {(k): v}}
		properties: objects: [for o in c.properties.objects if o.metadata.name != _agents {o}]
	},
	if _split for c in _install.components if c.name == _install.name {
		name: _agents
		type: "k8s-objects"
		dependsOn: [c.name]
		properties: objects: [for o in c.properties.objects if o.metadata.name == _agents {o}]
	},
]

output: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	spec: {
		components: [
			for c in _installComponents {c},
			if parameter.chartInstall {_platform},
			if parameter.chartInstall if len(_credentialed) > 0 {_withCredentials},
			{
				name: "fluent-bit-tenancy"
				type: "k8s-objects"
				properties: objects: _tenancy
			},
		]
		policies: [
			for p in _install.policies {p},
			if _split {
				name: "fluent-bit-agents-first"
				type: "garbage-collect"
				properties: order: "dependency"
			},
			if parameter.chartInstall {_install._ownComponents},
			if parameter.chartInstall if len(_credentialed) > 0 {
				name: "fluent-bit-components-first"
				type: "override"
				properties: selector: [for c in output.spec.components if c.name != _withCredentials.name {c.name}]
			},
			{
				type: "topology"
				name: "deploy-fluent-bit"
				properties: {
					if parameter.clusters != _|_ {clusters: parameter.clusters}
					if parameter.clusters == _|_ {clusterLabelSelector: {}}
				}
			},
		]
	}
}
