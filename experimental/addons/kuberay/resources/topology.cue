package main

import "encoding/json"

// What KubeRay makes for each kind, which VelaUX's resource tree shows under it: the operator makes them, not KubeVela,
// so the tree finds them only through these rules. A kind whose CRD is missing is skipped.
// The PodGroup KubeRay makes for Volcano with batchScheduler volcano, owned by the RayJob or the RayCluster it gangs; a
// RayService's sits under the RayCluster it runs on.
_podGroup: {apiVersion: "scheduling.volcano.sh/v1beta1", kind: "PodGroup"}

_topology: {
	name: "kuberay-topology"
	type: "k8s-objects"
	properties: objects: [{
		apiVersion: "v1"
		kind:       "ConfigMap"
		metadata: {
			name:      "kuberay-topology"
			namespace: "vela-system"
			labels: {
				"rules.oam.dev/resources":       "true"
				"rules.oam.dev/resource-format": "json"
			}
		}
		data: rules: json.Marshal([{
			parentResourceType: {group: "ray.io", kind: "RayCluster"}
			childrenResourceType: [{apiVersion: "v1", kind: "Pod"}, {apiVersion: "v1", kind: "Service"}, _podGroup]
		}, {
			parentResourceType: {group: "ray.io", kind: "RayJob"}
			childrenResourceType: [{apiVersion: "ray.io/v1", kind: "RayCluster"}, {apiVersion: "batch/v1", kind: "Job"}, _podGroup]
		}, {
			parentResourceType: {group: "ray.io", kind: "RayService"}
			childrenResourceType: [{apiVersion: "ray.io/v1", kind: "RayCluster"}, {apiVersion: "v1", kind: "Service"}]
		}])
	}]
}
