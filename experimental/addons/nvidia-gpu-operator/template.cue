package main

import (
	"encoding/yaml"
	"regexp"
	"strconv"
	"strings"
)

// The CRD files each line of the chart ships, as the gpu-operator repository keeps them at the release's tag, with
// the CRD each holds. 26.7 adds GPUCluster and the DRA driver's ComputeDomains. Node Feature Discovery's follow.
_files263: [
	{file: "nvidia.com_clusterpolicies.yaml", crd: "clusterpolicies.nvidia.com"},
	{file: "nvidia.com_nvidiadrivers.yaml", crd: "nvidiadrivers.nvidia.com"},
]
_files267: [
	for f in _files263 {f},
	{file: "nvidia.com_gpuclusters.yaml", crd: "gpuclusters.nvidia.com"},
	{file: "resource.nvidia.com_computedomains.yaml", crd: "computedomains.resource.nvidia.com"},
	{file: "resource.nvidia.com_computedomaincliques.yaml", crd: "computedomaincliques.resource.nvidia.com"},
]
_lines: {"26.3": _files263, "26.7": _files267}
_nfdCRDs: ["nodefeatures.nfd.k8s-sigs.io", "nodefeaturegroups.nfd.k8s-sigs.io", "nodefeaturerules.nfd.k8s-sigs.io"]

// The version's line, as its first two numbers, read only from an exact version: the shared install refuses the rest.
_exact: parameter.version =~ "^v?[0-9]+\\.[0-9]+\\.[0-9]+$"
_parts: [if _exact {regexp.FindSubmatch("^v?([0-9]+)\\.([0-9]+)\\.", parameter.version)[1:]}, ["26", "7"]][0]
_line: "\(_parts[0]).\(_parts[1])"
// Lines before 26.3 are the shared install's to refuse, against minVersion.
_belowMin: strconv.Atoi(_parts[0]) < 26 || (_parts[0] == "26" && strconv.Atoi(_parts[1]) < 3)
if _exact if !_belowMin if _lines[_line] == _|_ {
	_refuseLine: "version \(parameter.version) is on the \(_line) line, whose CRDs this addon doesn't know: it knows 26.3 and 26.7": true & false
}
_files: [if _lines[_line] != _|_ {_lines[_line]}, _files267][0]
// The release's tag, which carries a leading v.
_tag: "v\(strings.TrimPrefix(parameter.version, "v"))"
_base: "\(strings.TrimSuffix(parameter.crdsURL, "/"))/\(_tag)/deployments/gpu-operator"

_dra: parameter.allocation == "dra"
if parameter.chartInstall && _dra {
	// The chart refuses a GPUCluster unless the cluster serves resource.k8s.io's DeviceClass, and the vela installer's
	// admission dry run renders with Helm's default API versions, not the cluster's.
	if parameter.installWith == "vela" {
		_refuseDRAVela: "allocation dra needs installWith flux or argo: KubeVela's helmchart checks the chart in a dry run that doesn't see the cluster's DRA API, which the chart refuses to render without": true & false
	}
	if _line == "26.3" {
		_refuseDRALine: "allocation dra needs chart v26.7.0 or later, the first with GPUCluster: version \(parameter.version) is on the 26.3 line": true & false
	}
	// The DRA driver needs DRA as Kubernetes 1.34.2 serves it. Only an enable says which Kubernetes the hub runs.
	if context.cluster != _|_ {
		if context.cluster.kubernetesVersion != _|_ {
			let K = context.cluster.kubernetesVersion
			if K.major == 1 if K.minor < 34 || (K.minor == 34 && K.patch < 2) {
				_refuseDRAKubernetes: "allocation dra needs Kubernetes 1.34.2 or later; the cluster is \(K.major).\(K.minor).\(K.patch)": true & false
			}
		}
	}
}
if parameter.sharing != "none" {
	if _dra {
		_refuseSharingDRA: "sharing is set in NVIDIA's device plugin: it needs allocation device-plugin": true & false
	}
	if !_dra if !parameter.devicePlugin {
		_refuseSharingPlugin: "sharing is set in NVIDIA's device plugin: it needs devicePlugin on": true & false
	}
}
if parameter.driver == "preinstalled" if parameter.driverVersion != _|_ {
	_refuseDriverVersion: "driverVersion is the driver the operator installs: with driver preinstalled it installs none": true & false
}

// Every image repository in the chart, under nvcr.io, by its values key; a dotted key is nested.
_repos: {
	validator:                   "nvidia"
	operator:                    "nvidia"
	driver:                      "nvidia"
	"driver.manager":            "nvidia/cloud-native"
	toolkit:                     "nvidia/k8s"
	devicePlugin:                "nvidia"
	dcgm:                        "nvidia/cloud-native"
	dcgmExporter:                "nvidia/k8s"
	gfd:                         "nvidia"
	migManager:                  "nvidia/cloud-native"
	nodeStatusExporter:          "nvidia"
	gds:                         "nvidia/cloud-native"
	gdrcopy:                     "nvidia/cloud-native"
	"vgpuManager.driverManager": "nvidia/cloud-native"
	vgpuDeviceManager:           "nvidia/cloud-native"
	vfioManager:                 "nvidia/cloud-native"
	"vfioManager.driverManager": "nvidia/cloud-native"
	sandboxDevicePlugin:         "nvidia"
	kataSandboxDevicePlugin:     "nvidia/cloud-native"
	ccManager:                   "nvidia/cloud-native"
	draDriver:                   "nvidia"
}
// Every key taking imagePullSecrets, as a list of Secret names.
_pullSecretKeys: ["validator", "operator", "driver", "toolkit", "devicePlugin", "dcgm", "dcgmExporter", "gfd", "migManager", "nodeStatusExporter", "gds", "gdrcopy", "vgpuManager", "vgpuDeviceManager", "vfioManager", "kataManager", "sandboxDevicePlugin", "kataSandboxDevicePlugin", "ccManager", "draDriver"]
_registry: [if parameter.imageRegistry != _|_ {strings.TrimSuffix(parameter.imageRegistry, "/")}, ""][0]

// The device plugin's config for sharing, by the name the plugin reads it under.
_sharing: yaml.Marshal({
	version: "v1"
	flags: migStrategy: parameter.migStrategy
	sharing: {
		if parameter.sharing == "time-slicing" {timeSlicing: resources: [{name: "nvidia.com/gpu", replicas: parameter.sharedReplicas}]}
		if parameter.sharing == "mps" {mps: resources: [{name: "nvidia.com/gpu", replicas: parameter.sharedReplicas}]}
	}
})

_install: {
	// The CRDs the Job applies, for the owners check to read by name.
	crdNames: [for f in _files {f.crd}, if parameter.nodeFeatureDiscovery for n in _nfdCRDs {n}]

	name:      "gpu-operator"
	namespace: "gpu-operator"
	chart: {
		source:  "gpu-operator"
		repoURL: "https://helm.ngc.nvidia.com/nvidia"
		version: parameter.version
		// 26.3 is the oldest line NVIDIA still patches.
		minVersion: "v26.3.0"
	}
	// The chart's crds/ never install: the CRDs Job applies them on every installer.
	crdJob: urls: [
		for f in _files {"\(_base)/crds/\(f.file)"},
		if parameter.nodeFeatureDiscovery {"\(_base)/charts/node-feature-discovery/crds/nfd-api-crds.yaml"},
	]
	// Each parameter becomes a default, so the same key in parameter.values wins.
	values: {
		// The operator labels its namespace privileged, which the driver and toolkit need where Pod Security is enforced.
		psa: enabled: *true | _
		nfd: enabled: *parameter.nodeFeatureDiscovery | _
		mig: strategy: *parameter.migStrategy | _
		clusterPolicy: deployCR: *!_dra | _
		gpuCluster: deployCR:    *_dra | _
		operator: {
			// The CRDs Job owns the CRDs: the chart's hook would apply them again on each upgrade, and delete them never.
			upgradeCRD: *false | _
			cleanupCRD: *false | _
			if parameter.resources != _|_ {resources: *parameter.resources | _}
			if parameter.nodeSelector != _|_ {nodeSelector: *parameter.nodeSelector | _}
			if parameter.tolerations != _|_ {tolerations: *parameter.tolerations | _}
			if parameter.affinity != _|_ {affinity: *parameter.affinity | _}
			if parameter.priorityClassName != _|_ {priorityClassName: *parameter.priorityClassName | _}
			if parameter.monitoring {metrics: serviceMonitor: enabled: *true | _}
		}
		driver: {
			enabled: *(parameter.driver != "preinstalled") | _
			// A GPUCluster takes its drivers from NVIDIADriver resources only.
			if parameter.driver == "pools" || (_dra && parameter.driver != "preinstalled") {nvidiaDriverCRD: enabled: *true | _}
			if parameter.driverVersion != _|_ {version: *parameter.driverVersion | _}
		}
		toolkit: {
			enabled: *parameter.toolkit | _
			// K3s and RKE2 keep containerd's socket under /run/k3s; the toolkit finds their config through it.
			if parameter.containerRuntime == "k3s" {env: *[{name: "CONTAINERD_SOCKET", value: "/run/k3s/containerd/containerd.sock"}] | _}
		}
		devicePlugin: {
			enabled: *parameter.devicePlugin | _
			if parameter.sharing != "none" {
				config: *{create: true, name: "nvidia-gpu-sharing", default: "shared", data: shared: _sharing} | _
			}
		}
		dcgmExporter: serviceMonitor: enabled: *parameter.monitoring | _
		if parameter.gpuNodeTolerations != _|_ {daemonsets: tolerations: *parameter.gpuNodeTolerations | _}
		if parameter.dashboards {extraObjects: *[_dashboard] | _}
		if parameter.imageRegistry != _|_ {
			for k, p in _repos if !(k =~ "\\.") {(k): repository: *"\(_registry)/\(p)" | _}
			driver: manager: repository:            *"\(_registry)/nvidia/cloud-native" | _
			vgpuManager: driverManager: repository: *"\(_registry)/nvidia/cloud-native" | _
			vfioManager: driverManager: repository: *"\(_registry)/nvidia/cloud-native" | _
			"node-feature-discovery": image: repository: *"\(_registry)/nfd/node-feature-discovery" | _
		}
		if parameter.imagePullSecrets != _|_ {
			for k in _pullSecretKeys {(k): imagePullSecrets: *parameter.imagePullSecrets | _}
			"node-feature-discovery": imagePullSecrets: *[for n in parameter.imagePullSecrets {name: n}] | _
		}
	}
}

// NVIDIA's DCGM exporter dashboard, as a ConfigMap the grafana addon's sidecar loads, in the chart's namespace and with
// its lifecycle.
_dashboard: {
	apiVersion: "v1"
	kind:       "ConfigMap"
	metadata: {
		name: "nvidia-dcgm-exporter-dashboard"
		labels: grafana_dashboard:   "1"
		annotations: grafana_folder: "NVIDIA"
	}
	// Helm runs extraObjects through its tpl, so each {{ in the JSON is written as a template printing it.
	data: "nvidia-dcgm-exporter.json": strings.Replace(_dcgmDashboard, "{{", "{{\"{{\"}}", -1)
}

output: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	spec: {
		components: [for c in _install.components {c}]
		policies: [for p in _install.policies {p}, {
			type: "topology"
			name: "deploy-gpu-operator"
			properties: {
				if parameter.clusters != _|_ {clusters: parameter.clusters}
				if parameter.clusters == _|_ {clusterLabelSelector: {}}
			}
		}]
	}
}
