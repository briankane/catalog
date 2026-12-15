package main

import "strings"

// The oldest Cilium minor the addon takes: upstream supports the three newest, and the definitions' health reads the
// Valid condition those write.
_minVersion: "1.18"

_clusters: *parameter.clusters | ["local"]

_problems: [
	if len(_clusters) == 0 {"clusters is empty: name at least one cluster to check, such as local"},
	if len([for c in _clusters if strings.TrimSpace(c) == "" {c}]) > 0 {"clusters has an empty name: name each cluster as vela cluster list shows it"},
]

// Addon templates take no errs, so a refusal is a conflict whose path is the message.
if len(_problems) > 0 {
	_refuse: "\(_problems[0])": true & false
}

// No chart: Cilium comes with the cluster. The check holds the crate's definitions back until each cluster in clusters
// runs it; KubeVela adds the crate's own step after it.
output: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	spec: {
		components: []
		workflow: steps: [{
			name: "cilium-check"
			type: "cilium-check"
			properties: {
				clusters:   _clusters
				namespace:  parameter.ciliumNamespace
				minVersion: _minVersion
			}
		}]
	}
}
