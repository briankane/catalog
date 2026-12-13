package main

import "encoding/json"

// What the Spark operator makes for a schedule, a run and a Connect server, which VelaUX's resource tree shows under
// them: the operator makes them, not KubeVela, so the tree finds them only through these rules. A kind whose CRD is
// missing is skipped.
_topology: {
	name: "spark-operator-topology"
	type: "k8s-objects"
	properties: objects: [{
		apiVersion: "v1"
		kind:       "ConfigMap"
		metadata: {
			name:      "spark-operator-topology"
			namespace: "vela-system"
			labels: {
				"rules.oam.dev/resources":       "true"
				"rules.oam.dev/resource-format": "json"
			}
		}
		data: rules: json.Marshal([{
			parentResourceType: {group: "sparkoperator.k8s.io", kind: "ScheduledSparkApplication"}
			childrenResourceType: [{apiVersion: "sparkoperator.k8s.io/v1beta2", kind: "SparkApplication"}]
		}, {
			parentResourceType: {group: "sparkoperator.k8s.io", kind: "SparkApplication"}
			childrenResourceType: [{apiVersion: "v1", kind: "Pod"}, {apiVersion: "v1", kind: "Service"}]
		}, {
			parentResourceType: {group: "sparkoperator.k8s.io", kind: "SparkConnect"}
			childrenResourceType: [{apiVersion: "v1", kind: "Pod"}, {apiVersion: "v1", kind: "Service"}]
		}])
	}]
}
