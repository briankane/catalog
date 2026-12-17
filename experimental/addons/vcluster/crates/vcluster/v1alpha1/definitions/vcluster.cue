import (
	"encoding/base64"
	"strconv"
	"strings"
	"vela/helm"
	"vela/kube"
)

vcluster: {
	type:        "component"
	description: "A virtual Kubernetes cluster, run by vCluster in a namespace of its own, and registered with KubeVela so Applications can deploy into it."
	attributes: {
		workload: type: "autodetects.core.oam.dev"
		status: {
			healthPolicy: #"""
				// The status sees parameters as written, without their defaults.
				_register: *parameter.register | true
				_ns: [if parameter.namespace != _|_ {parameter.namespace}, "vcluster-\(context.name)"][0]
				_cp: [for k in ["statefulset", "deployment"] if context.outputs["\(k)-\(context.name)"] != _|_ {context.outputs["\(k)-\(context.name)"]}]
				_w: [for w in _cp {w}, {}][0]
				_want: *_w.spec.replicas | 1
				_ready: len(_cp) > 0 && (*_w.status.readyReplicas | 0) == _want && (*_w.status.updatedReplicas | 0) == _want && (*_w.status.observedGeneration | 0) >= (*_w.metadata.generation | 1)
				// Only the cluster Secret's labels and annotations are read: never its data.
				_m: *context.outputs["cluster-secret"].metadata | {}
				_registered: !_register || ((*_m.labels["cluster.core.oam.dev/cluster-credential-type"] | "") != "" && (*_m.annotations["vcluster.oam.dev/registered-at"] | "") != "")
				isHealth: _ready && _registered
				"""#
			customStatus: #"""
				// The status sees parameters as written, without their defaults.
				_register: *parameter.register | true
				_ns: [if parameter.namespace != _|_ {parameter.namespace}, "vcluster-\(context.name)"][0]
				_cluster: [if parameter.cluster.name != _|_ {parameter.cluster.name}, context.name][0]
				_cp: [for k in ["statefulset", "deployment"] if context.outputs["\(k)-\(context.name)"] != _|_ {context.outputs["\(k)-\(context.name)"]}]
				_w: [for w in _cp {w}, {}][0]
				_want: *_w.spec.replicas | 1
				_ready: len(_cp) > 0 && (*_w.status.readyReplicas | 0) == _want && (*_w.status.updatedReplicas | 0) == _want && (*_w.status.observedGeneration | 0) >= (*_w.metadata.generation | 1)
				// Only the cluster Secret's labels and annotations are read: never its data.
				_meta: *context.outputs["cluster-secret"].metadata | {}
				_registered: (*_meta.labels["cluster.core.oam.dev/cluster-credential-type"] | "") != "" && (*_meta.annotations["vcluster.oam.dev/registered-at"] | "") != ""
				_logs: [
					// A spoke's virtual cluster is registered by a mover on the hub.
					if context.outputs["register-deployment"] != _|_ {"kubectl logs -n vela-system deploy/vc-\(_cluster)-register"},
					"kubectl logs -n \(_ns) -l app=vcluster,release=\(context.name) -c kubevela-register",
				][0]
				message: [
					if !_ready {"Starting"},
					if !_register {"Ready, not registered"},
					if !_registered {"Waiting for registration (\(_logs))"},
					"Ready",
				][0]
				"""#
			details: #"""
				// The status sees parameters as written, without their defaults.
				_register: *parameter.register | true
				_ns: [if parameter.namespace != _|_ {parameter.namespace}, "vcluster-\(context.name)"][0]
				_meta: *context.outputs["cluster-secret"].metadata | {}
				_endpoint: *_meta.annotations["vcluster.oam.dev/endpoint"] | ""
				_rendered: *context.outputs["cluster-secret"].metadata.annotations["vcluster.oam.dev/rendered-endpoint"] | ""
				namespace:    _ns
				chartVersion: *parameter.version | "0.38.1"
				connect:      "vcluster connect \(context.name) -n \(_ns)"
				if parameter.kubernetesVersion != _|_ {kubernetesVersion: parameter.kubernetesVersion}
				if _register {
					cluster: [if parameter.cluster.name != _|_ {parameter.cluster.name}, context.name][0]
					endpoint: [if _endpoint != "" {_endpoint}, if _rendered != "" {_rendered}, "waiting for the exposed address"][0]
				}
				"""#
		}
	}
}

template: {
	parameter: {
		// +usage=vCluster chart version: exact, such as 0.38.1, or a range within one minor, such as ~0.38.0, which upgrades the virtual cluster's control plane whenever a newer chart in it is published, hence the exact default. 0.37.0 or later. Default: 0.38.1
		// +ui:label=vCluster Chart Version
		// +ui:optionsFrom=chart:https://charts.loft.sh/vcluster
		version: *"0.38.1" | string
		// +usage=Kubernetes version the virtual cluster runs, as a tag such as v1.35.12: v1.33.0 or later, among those vCluster ships. Unset: the chart's own, v1.36.8 on 0.38.1. vCluster can't go back, so a version older than the one the virtual cluster runs is refused
		// +ui:label=Kubernetes Version
		// +ui:placeholder=v1.36.8
		kubernetesVersion?: string & =~"^v1\\.[0-9]+\\.[0-9]+$"
		// +usage=Host namespace the virtual cluster runs in; one virtual cluster per namespace. Default: vcluster- and the component's name
		// +ui:label=Namespace
		namespace?: string & =~"^[a-z0-9]([-a-z0-9]{0,61}[a-z0-9])?$"
		// +usage=Make the namespace and own it, so deleting the component deletes it and everything in it: the virtual cluster's storage, its kubeconfig Secrets and every pod synced from it. Off: the namespace must exist already, and is left behind
		// +ui:label=Create Namespace
		createNamespace: *true | bool
		// +usage=Register the virtual cluster with KubeVela, so Applications can deploy into it by its cluster name. A virtual cluster on another cluster than the hub needs expose, so the hub can reach it
		// +ui:label=Register With KubeVela
		register: *true | bool
		// +usage=How the virtual cluster is registered
		// +ui:label=Cluster
		// +ui:showWhen=register
		cluster: {
			// +usage=Cluster name Applications deploy to, in a topology policy's clusters. Default: the component's name. local is the hub's, and refused
			// +ui:label=Name
			name?: string & =~"^[a-z0-9]([-a-z0-9]{0,51}[a-z0-9])?$"
			// +usage=Labels on the cluster, so Applications can pick it with a topology policy's clusterLabelSelector
			// +ui:label=Labels
			labels: *{} | {[string]: string}
			// +usage=Name shown for the cluster in vela cluster list and VelaUX
			// +ui:label=Alias
			alias?: string
		}
		// +usage=The control plane's storage
		// +ui:label=Persistence
		persistence: {
			// +usage=Keep the virtual cluster's state on a volume. Off: the control plane runs as a Deployment on emptyDir, and the virtual cluster starts empty whenever its pod restarts
			// +ui:label=Enabled
			enabled: *true | bool
			// +usage=Volume size. Default: 5Gi
			// +ui:label=Size
			// +ui:type=Memory
			size: *"5Gi" | string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
			// +usage=Storage class for the volume. Default: the cluster's default class
			// +ui:label=Storage Class
			storageClass?: string
			// +usage=Keep the volume when the virtual cluster is deleted. Default: deleted with it
			// +ui:label=Keep On Delete
			keepOnDelete: *false | bool
		}
		// +usage=Fence the virtual cluster in: a ResourceQuota and a LimitRange on its namespace, a NetworkPolicy keeping its pods from other namespaces' and Pod Security baseline for its pods
		// +ui:label=Isolation
		isolation: *false | bool
		// +usage=What the virtual cluster may use, with isolation on. Unset: the chart's, 10 CPUs and 20Gi of memory requested, 20 pods
		// +ui:label=Quota
		// +ui:showWhen=isolation
		quota?: {
			// +usage=CPU its pods may request, and the same as their limit, in cores (8) or millicores (500m)
			// +ui:label=CPU
			// +ui:type=CPU
			cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$"
			// +usage=Memory its pods may request, and the same as their limit, such as 16Gi
			// +ui:label=Memory
			// +ui:type=Memory
			memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
			// +usage=Storage its volume claims may request, such as 100Gi
			// +ui:label=Storage
			// +ui:type=Memory
			storage?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
			// +usage=How many pods it may run
			// +ui:label=Pods
			pods?: int & >=1
			// +usage=How many Services it may have
			// +ui:label=Services
			services?: int & >=0
		}
		// +usage=What the virtual cluster syncs to and from the host, beyond pods, Services and their like
		// +ui:label=Sync
		sync: {
			// +usage=Sync Ingresses made in the virtual cluster to the host, and the host's IngressClasses in, so the host's ingress controller serves them
			// +ui:label=Ingresses
			ingresses: *false | bool
		}
		// +usage=Expose the virtual cluster's API server outside the host cluster: for people with kubectl, and for the hub to register a virtual cluster on another cluster. A virtual cluster on the hub is registered at its in-cluster address whatever this says
		// +ui:label=Expose
		expose?: {
			// +usage=LoadBalancer: a Service with a load balancer's address; NodePort: a port on every node; Ingress: an Ingress passing TLS through to the API server, which the ingress controller must support (ingress-nginx's ssl-passthrough)
			// +ui:label=Type
			type: *"LoadBalancer" | "NodePort" | "Ingress"
			// +usage=Address the API server is reached at, which its certificate is signed for: the Ingress's host, a node's address for NodePort, or the load balancer's for LoadBalancer. Without it a LoadBalancer's address is read from the Service once it has one
			// +ui:label=Host
			// +ui:placeholder=vc.example.com
			host?: string & =~"^[A-Za-z0-9]([-.A-Za-z0-9]*[A-Za-z0-9])?$"
			if type == "NodePort" {
				// +usage=Node port for the API server, from 30000 to 32767. Unset: one Kubernetes picks, read from the Service
				// +ui:label=Node Port
				nodePort?: int & >=30000 & <=32767
			}
			if type == "Ingress" {
				// +usage=IngressClass of the ingress controller to serve it. Unset: the cluster's default class
				// +ui:label=Ingress Class
				ingressClassName?: string
			}
		}
		// +usage=Resources for the control plane's container
		// +ui:advanced
		// +ui:section=Pods
		// +ui:label=Resources
		resources?: {
			// +usage=What the control plane is guaranteed
			// +ui:label=Requests
			requests?: {
				// +usage=CPU, in cores (0.5) or millicores (500m)
				// +ui:type=CPU
				cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$"
				// +usage=Memory, in bytes or with a suffix such as Mi or Gi
				// +ui:type=Memory
				memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
			}
			// +usage=The most the control plane may use
			// +ui:label=Limits
			limits?: {
				// +usage=CPU, in cores (0.5) or millicores (500m)
				// +ui:type=CPU
				cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$"
				// +usage=Memory, in bytes or with a suffix such as Mi or Gi
				// +ui:type=Memory
				memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
			}
		}
		// +usage=Run the control plane only on nodes with these labels
		// +ui:advanced
		// +ui:section=Pods
		// +ui:label=Node Selector
		nodeSelector?: [string]: string
		// +usage=Taints the control plane's pod tolerates, so it can run on nodes kept for it
		// +ui:advanced
		// +ui:section=Pods
		// +ui:label=Tolerations
		tolerations?: [...{
			// +usage=Taint key; leave empty with operator Exists to tolerate every taint
			key?: string
			// +usage=Equal matches the taint's value; Exists matches any value
			operator: *"Equal" | "Exists"
			// +usage=Taint value, with operator Equal
			value?: string
			// +usage=Taint effect to tolerate; leave empty for every effect
			effect?: "NoSchedule" | "PreferNoSchedule" | "NoExecute"
			// +usage=With effect NoExecute, how long the pod stays on a node after the taint appears
			tolerationSeconds?: int
		}]
		// +usage=Kubernetes affinity rules for the control plane's pod, as in a pod spec
		// +ui:advanced
		// +ui:section=Pods
		// +ui:label=Affinity
		affinity?: {
			// +usage=Nodes the pods may run on
			// +ui:label=Node Affinity
			nodeAffinity?: {
				// +usage=Node rules that must hold; a node matching any one term will do
				// +ui:label=Required
				requiredDuringSchedulingIgnoredDuringExecution?: {
					// +usage=Terms, any one of which a node must match
					// +ui:label=Node Selector Terms
					nodeSelectorTerms: [...{
						// +usage=Node labels that must match
						// +ui:label=Match Expressions
						matchExpressions?: [...{
							// +usage=Label to match
							key: string
							// +usage=How the label is matched
							operator: "In" | "NotIn" | "Exists" | "DoesNotExist" | "Gt" | "Lt"
							// +usage=Values for In and NotIn, or one number for Gt and Lt
							values?: [...string]
						}]
						// +usage=Node fields that must match, such as metadata.name
						// +ui:label=Match Fields
						matchFields?: [...{
							// +usage=Node field to match, such as metadata.name
							key: string
							// +usage=How the field is matched
							operator: "In" | "NotIn" | "Exists" | "DoesNotExist" | "Gt" | "Lt"
							// +usage=Values for In and NotIn, or one number for Gt and Lt
							values?: [...string]
						}]
					}]
				}
				// +usage=Node rules the scheduler tries to meet, each with a weight
				// +ui:label=Preferred
				preferredDuringSchedulingIgnoredDuringExecution?: [...{
					// +usage=Weight, from 1 to 100
					weight: int & >=1 & <=100
					// +usage=The node rule
					preference: {
						// +usage=Node labels that must match
						// +ui:label=Match Expressions
						matchExpressions?: [...{
							// +usage=Label to match
							key: string
							// +usage=How the label is matched
							operator: "In" | "NotIn" | "Exists" | "DoesNotExist" | "Gt" | "Lt"
							// +usage=Values for In and NotIn, or one number for Gt and Lt
							values?: [...string]
						}]
						// +usage=Node fields that must match, such as metadata.name
						// +ui:label=Match Fields
						matchFields?: [...{
							// +usage=Node field to match, such as metadata.name
							key: string
							// +usage=How the field is matched
							operator: "In" | "NotIn" | "Exists" | "DoesNotExist" | "Gt" | "Lt"
							// +usage=Values for In and NotIn, or one number for Gt and Lt
							values?: [...string]
						}]
					}
				}]
			}
			// +usage=Pods to run alongside
			// +ui:label=Pod Affinity
			podAffinity?: {
				// +usage=Rules that must hold to schedule a pod
				// +ui:label=Required
				requiredDuringSchedulingIgnoredDuringExecution?: [...{
					// +usage=Pods to place relative to
					// +ui:label=Label Selector
					labelSelector?: {
						// +usage=Labels the pods must have
						// +ui:label=Match Labels
						matchLabels?: [string]: string
						// +usage=Label rules the pods must meet
						// +ui:label=Match Expressions
						matchExpressions?: [...{
							// +usage=Label to match
							key: string
							// +usage=How the label is matched
							operator: "In" | "NotIn" | "Exists" | "DoesNotExist"
							// +usage=Values for In and NotIn
							values?: [...string]
						}]
					}
					// +usage=Node label that defines the domain, such as kubernetes.io/hostname or topology.kubernetes.io/zone
					// +ui:label=Topology Key
					topologyKey: string
					// +usage=Namespaces of those pods; leave empty for this pod's own
					namespaces?: [...string]
				}]
				// +usage=Rules the scheduler tries to meet, each with a weight
				// +ui:label=Preferred
				preferredDuringSchedulingIgnoredDuringExecution?: [...{
					// +usage=Weight, from 1 to 100
					weight: int & >=1 & <=100
					// +usage=The rule
					// +ui:label=Rule
					podAffinityTerm: {
						// +usage=Pods to place relative to
						// +ui:label=Label Selector
						labelSelector?: {
							// +usage=Labels the pods must have
							// +ui:label=Match Labels
							matchLabels?: [string]: string
							// +usage=Label rules the pods must meet
							// +ui:label=Match Expressions
							matchExpressions?: [...{
								// +usage=Label to match
								key: string
								// +usage=How the label is matched
								operator: "In" | "NotIn" | "Exists" | "DoesNotExist"
								// +usage=Values for In and NotIn
								values?: [...string]
							}]
						}
						// +usage=Node label that defines the domain, such as kubernetes.io/hostname or topology.kubernetes.io/zone
						// +ui:label=Topology Key
						topologyKey: string
						// +usage=Namespaces of those pods; leave empty for this pod's own
						namespaces?: [...string]
					}
				}]
			}
			// +usage=Pods to keep away from, such as other replicas
			// +ui:label=Pod Anti-Affinity
			podAntiAffinity?: {
				// +usage=Rules that must hold to schedule a pod
				// +ui:label=Required
				requiredDuringSchedulingIgnoredDuringExecution?: [...{
					// +usage=Pods to place relative to
					// +ui:label=Label Selector
					labelSelector?: {
						// +usage=Labels the pods must have
						// +ui:label=Match Labels
						matchLabels?: [string]: string
						// +usage=Label rules the pods must meet
						// +ui:label=Match Expressions
						matchExpressions?: [...{
							// +usage=Label to match
							key: string
							// +usage=How the label is matched
							operator: "In" | "NotIn" | "Exists" | "DoesNotExist"
							// +usage=Values for In and NotIn
							values?: [...string]
						}]
					}
					// +usage=Node label that defines the domain, such as kubernetes.io/hostname or topology.kubernetes.io/zone
					// +ui:label=Topology Key
					topologyKey: string
					// +usage=Namespaces of those pods; leave empty for this pod's own
					namespaces?: [...string]
				}]
				// +usage=Rules the scheduler tries to meet, each with a weight
				// +ui:label=Preferred
				preferredDuringSchedulingIgnoredDuringExecution?: [...{
					// +usage=Weight, from 1 to 100
					weight: int & >=1 & <=100
					// +usage=The rule
					// +ui:label=Rule
					podAffinityTerm: {
						// +usage=Pods to place relative to
						// +ui:label=Label Selector
						labelSelector?: {
							// +usage=Labels the pods must have
							// +ui:label=Match Labels
							matchLabels?: [string]: string
							// +usage=Label rules the pods must meet
							// +ui:label=Match Expressions
							matchExpressions?: [...{
								// +usage=Label to match
								key: string
								// +usage=How the label is matched
								operator: "In" | "NotIn" | "Exists" | "DoesNotExist"
								// +usage=Values for In and NotIn
								values?: [...string]
							}]
						}
						// +usage=Node label that defines the domain, such as kubernetes.io/hostname or topology.kubernetes.io/zone
						// +ui:label=Topology Key
						topologyKey: string
						// +usage=Namespaces of those pods; leave empty for this pod's own
						namespaces?: [...string]
					}
				}]
			}
		}
		// +usage=PriorityClass for the control plane's pod
		// +ui:advanced
		// +ui:section=Pods
		// +ui:label=Priority Class
		priorityClassName?: string
		// +usage=Registry to pull every vCluster image from, in place of ghcr.io and Docker Hub, for clusters that can't reach them. It must hold the images of the chart version and of the Kubernetes version
		// +ui:advanced
		// +ui:section=Pods
		// +ui:label=Image Registry
		// +ui:placeholder=registry.example.com
		imageRegistry?: string
		// +usage=Send vCluster's anonymous usage telemetry to its makers, as upstream does by default
		// +ui:advanced
		// +ui:label=Telemetry
		telemetry: *true | bool
		// +usage=vCluster chart values, applied over everything above; extraSANs, sidecarContainers and addVolumes are added to the addon's own. exportKubeConfig is the addon's, and a database dataSource is refused, since values are recorded in plain text. See https://www.vcluster.com/docs/vcluster/configure/vcluster-yaml
		// +ui:advanced
		// +ui:section=Overrides
		// +ui:label=Chart Values
		// +ui:type=YAML
		values: *{} | {...}
	}

	_name:    context.name
	_ns:      [if parameter.namespace != _|_ {parameter.namespace}, "vcluster-\(_name)"][0]
	_cluster: [if parameter.cluster.name != _|_ {parameter.cluster.name}, _name][0]
	_owner:   "\(_ns).\(_name)"
	_source:  "vc-\(_name)-kubevela"
	// The cluster the component renders for; a render that names none is the hub's.
	_here: [if context.cluster != _|_ if context.cluster != "" {context.cluster}, "local"][0]
	_onHub: _here == "local"
	_expose: [if parameter.expose != _|_ {parameter.expose.type}, ""][0]
	_host: [if parameter.expose != _|_ if parameter.expose.host != _|_ {parameter.expose.host}, ""][0]
	_nodePort: [if _expose == "NodePort" if parameter.expose.nodePort != _|_ {parameter.expose.nodePort}, 0][0]
	_inCluster: "https://\(_name).\(_ns).svc:443"

	// Where cluster-gateway reaches the API server: inside the hub, or at the address a spoke exposes it on. Empty
	// until the mover reads a LoadBalancer's address, or a node port Kubernetes picked, from the Service.
	_endpoint: [
		if _onHub {_inCluster},
		if _expose == "Ingress" && _host != "" {"https://\(_host)"},
		if _expose == "LoadBalancer" && _host != "" {"https://\(_host)"},
		if _expose == "NodePort" && _host != "" && _nodePort != 0 {"https://\(_host):\(_nodePort)"},
		"",
	][0]

	_version: {
		let V = parameter.version
		let Forms = [
			"^0\\.([0-9]+)\\.([0-9]+)$",
			"^[~^]0\\.([0-9]+)\\.([0-9]+)$",
			"^~0\\.([0-9]+)$",
			"^0\\.([0-9]+)(\\.x)?$",
		]
		let Matched = [for f in Forms if V =~ f {f}]
		let Minor = [for f in Matched {strconv.Atoi(strings.Split(strings.TrimLeft(V, "~^"), ".")[1])}]
		problems: [
			if len(Matched) == 0 {"version \(V) is not a vCluster chart version or a range within one minor, such as 0.38.1 or ~0.38.0"},
			if len(Minor) > 0 if Minor[0] < 37 {"version \(V) is older than 0.37.0, the oldest this definition supports"},
		]
	}

	_k8s: {
		let V = *parameter.kubernetesVersion | ""
		let Parts = [for p in strings.Split(strings.TrimPrefix(V, "v"), ".") if V =~ "^v1\\.[0-9]+\\.[0-9]+$" {strconv.Atoi(p)}]
		minor: [if len(Parts) == 3 {Parts[1]}, 0][0]
		patch: [if len(Parts) == 3 {Parts[2]}, 0][0]
		problems: [if len(Parts) == 3 if minor < 33 {"kubernetesVersion \(V) is older than v1.33.0, the oldest KubeVela deploys to"}]
	}

	_values: {
		let V = parameter.values
		let DataSource = [
			if V.controlPlane != _|_ if V.controlPlane.backingStore != _|_ if V.controlPlane.backingStore.database != _|_ if V.controlPlane.backingStore.database.external != _|_ if V.controlPlane.backingStore.database.external.dataSource != _|_ {V.controlPlane.backingStore.database.external.dataSource},
			"",
		][0]
		problems: [
			if V.exportKubeConfig != _|_ {"values.exportKubeConfig is the addon's: it writes the kubeconfig registration reads. Read vc-\(_name) in \(_ns) for your own"},
			if DataSource != "" {"values.controlPlane.backingStore.database.external.dataSource holds the database's credentials, and values are recorded in plain text: point vCluster at a Secret with values.controlPlane.backingStore.database.external.connector instead"},
		]
	}

	_problems: [
		for p in _version.problems {p},
		for p in _k8s.problems {p},
		for p in _values.problems {p},
		if parameter.register && _cluster == "local" {"cluster.name local is the hub's own name: name the virtual cluster something else"},
		if context.namespace != context.appNamespace {"the component is placed with a topology policy's namespace, \(context.namespace), which would move the cluster Secret out of vela-system and the chart's objects out of its namespace: leave namespace off that policy, and set the virtual cluster's own with namespace"},
		if parameter.quota != _|_ && !parameter.isolation {"quota needs isolation: the quota is set on the namespace only with isolation on"},
		if (_expose == "Ingress" || (_expose == "NodePort" && parameter.register && !_onHub)) && _host == "" {"expose.host is needed for \(_expose): the address the API server is reached at, and its certificate is signed for"},
		if parameter.register && !_onHub && _expose == "" {"registering a virtual cluster on \(_here) needs expose: the hub reaches it at the address it is exposed on. Set expose, or register: false and reach it with vcluster connect"},
	]

	// A running virtual cluster can't go back to an older Kubernetes. Only one with state can be read: without
	// persistence the next start is a fresh cluster anyway.
	if len(_problems) == 0 && parameter.kubernetesVersion != _|_ && parameter.persistence.enabled {
		_live: kube.#List & {$params: {
			cluster: _here
			resource: {apiVersion: "apps/v1", kind: "StatefulSet"}
			filter: {namespace: _ns, matchingLabels: {app: "vcluster", release: _name}}
		}}
		_running: [
			for s in *_live.$returns.items | [] for c in *s.spec.template.spec.initContainers | [] if c.image =~ "/kubernetes:v1\\.[0-9]+\\.[0-9]+(-full)?$" {
				let Tag = strings.TrimSuffix(strings.Split(c.image, ":")[len(strings.Split(c.image, ":"))-1], "-full")
				let P = strings.Split(strings.TrimPrefix(Tag, "v"), ".")
				tag:   Tag
				minor: strconv.Atoi(P[1])
				patch: strconv.Atoi(P[2])
			},
		]
	}
	_running: *[] | [...]
	_liveProblems: [
		for r in _running if _k8s.minor < r.minor || (_k8s.minor == r.minor && _k8s.patch < r.patch) {
			"kubernetesVersion \(parameter.kubernetesVersion) is older than \(r.tag), which the virtual cluster runs: vCluster can't go back to an older Kubernetes"
		},
	]

	errs: [for p in _problems {p}, for p in _liveProblems {p}]

	// Helm would make a missing namespace itself, and KubeVela refuses to take over what it didn't make, so the first
	// pass makes the namespace and the next one installs into it.
	if len(_problems) == 0 && parameter.createNamespace {
		_nsList: kube.#List & {$params: {
			cluster: _here
			resource: {apiVersion: "v1", kind: "Namespace"}
			filter: matchingLabels: "kubernetes.io/metadata.name": _ns
		}}
		_nsPresent: len(*_nsList.$returns.items | []) > 0
	}
	_nsPresent: *false | bool
	_nsReady:   !parameter.createNamespace || _nsPresent
	_install: len(_problems) == 0 && len(_liveProblems) == 0 && _nsReady

	// The register script moves the token vCluster writes into vc-<name>-kubevela onto the cluster Secret, so it never
	// passes through KubeVela. It reads the source directly on the hub, or through cluster-gateway's proxy, as itself,
	// from a spoke; checks the token reaches the API server; and patches only a cluster Secret this component owns.
	let Kubectl = "alpine/k8s:1.35.10@sha256:6b9b607247ab8f0d0bd2d6173a0b842b4d173c652475c9a715eec0c7ef27eac5"
	let Script = #"""
		set -u
		umask 077
		last=
		say() {
			[ "$1" = "$last" ] || echo "$1"
			last=$1
		}
		prefix= query=
		if [ -n "$VIA" ]; then
			prefix="/apis/cluster.core.oam.dev/v1alpha1/clustergateways/$VIA/proxy"
			query="?impersonate=true"
		fi
		read_source() {
			kubectl get --raw "$prefix/api/v1/namespaces/$NAMESPACE/$1$query" 2>/tmp/read.err
		}
		step() {
			if ! owner=$(kubectl get secret "$CLUSTER" -n vela-system -o jsonpath='{.metadata.annotations.vcluster\.oam\.dev/owner}' 2>/dev/null); then
				say "waiting for the cluster Secret vela-system/$CLUSTER"
				return
			fi
			if [ "$owner" != "$OWNER" ]; then
				say "vela-system/$CLUSTER is not this virtual cluster's ($OWNER): left alone"
				return
			fi
			if ! src=$(read_source "secrets/$SOURCE"); then
				say "waiting for vCluster to write $NAMESPACE/$SOURCE${VIA:+ on $VIA}: $(head -c 200 /tmp/read.err)"
				return
			fi
			token=$(printf '%s' "$src" | jq -r '.data.token // empty')
			ca=$(printf '%s' "$src" | jq -r '.data["certificate-authority"] // empty')
			if [ -z "$token" ] || [ -z "$ca" ]; then
				say "$NAMESPACE/$SOURCE has no token or CA yet"
				return
			fi
			endpoint=$ENDPOINT
			if [ -z "$endpoint" ]; then
				if ! svc=$(read_source "services/$SERVICE"); then
					say "waiting for the Service $NAMESPACE/$SERVICE${VIA:+ on $VIA}: $(head -c 200 /tmp/read.err)"
					return
				fi
				case $EXPOSE in
				LoadBalancer)
					addr=$(printf '%s' "$svc" | jq -r '.status.loadBalancer.ingress[0] // {} | .ip // .hostname // empty')
					[ -z "$addr" ] || endpoint="https://$addr"
					;;
				NodePort)
					port=$(printf '%s' "$svc" | jq -r '.spec.ports[] | select(.name == "https") | .nodePort // empty')
					[ -z "$port" ] || endpoint="https://$HOST:$port"
					;;
				esac
				if [ -z "$endpoint" ]; then
					say "waiting for the $EXPOSE address of $NAMESPACE/$SERVICE"
					return
				fi
			fi
			printf 'apiVersion: v1\nkind: Config\nclusters: [{name: vc, cluster: {server: "%s", certificate-authority-data: "%s"}}]\nusers: [{name: vc, user: {token: "%s"}}]\ncontexts: [{name: vc, context: {cluster: vc, user: vc}}]\ncurrent-context: vc\n' \
				"$endpoint" "$ca" "$(printf '%s' "$token" | base64 -d)" >/tmp/kubeconfig
			if ! kubectl --kubeconfig /tmp/kubeconfig get --raw /readyz >/dev/null 2>/tmp/readyz.err; then
				say "$endpoint does not answer to the token in $SOURCE yet: $(head -c 200 /tmp/readyz.err)"
				return
			fi
			ep=$(printf '%s' "$endpoint" | base64 | tr -d '\n')
			have=$(kubectl get secret "$CLUSTER" -n vela-system -o json | jq -r '[.data.token // "", .data["ca.crt"] // "", .data.endpoint // "", .metadata.labels["cluster.core.oam.dev/cluster-credential-type"] // "", .metadata.annotations["vcluster.oam.dev/endpoint"] // ""] | join(",")')
			if [ "$have" = "$token,$ca,$ep,ServiceAccountToken,$endpoint" ]; then
				say "$CLUSTER is registered at $endpoint"
				return
			fi
			printf '{"metadata":{"labels":{"cluster.core.oam.dev/cluster-credential-type":"ServiceAccountToken"},"annotations":{"vcluster.oam.dev/registered-at":"%s","vcluster.oam.dev/endpoint":"%s"}},"data":{"endpoint":"%s","ca.crt":"%s","token":"%s"}}' \
				"$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$endpoint" "$ep" "$ca" "$token" >/tmp/patch.json
			if kubectl patch secret "$CLUSTER" -n vela-system --type=merge --patch-file /tmp/patch.json >/dev/null 2>/tmp/patch.err; then
				last=
				say "registered $CLUSTER at $endpoint"
			else
				say "could not patch vela-system/$CLUSTER: $(head -c 200 /tmp/patch.err)"
			fi
			rm -f /tmp/patch.json
		}
		while :; do
			step
			sleep 30
		done
		"""#
	let Restricted = {
		runAsNonRoot:             true
		runAsUser:                65534
		allowPrivilegeEscalation: false
		readOnlyRootFilesystem:   true
		capabilities: drop: ["ALL"]
		seccompProfile: type: "RuntimeDefault"
	}
	let Register = {
		image: Kubectl
		command: ["sh", "-c", Script]
		env: [
			{name: "HOME", value: "/tmp"},
			{name: "CLUSTER", value: _cluster},
			{name: "OWNER", value: _owner},
			{name: "NAMESPACE", value: _ns},
			{name: "SOURCE", value: _source},
			{name: "SERVICE", value: _name},
			{name: "ENDPOINT", value: _endpoint},
			{name: "VIA", value: [if _onHub {""}, _here][0]},
			{name: "EXPOSE", value: _expose},
			{name: "HOST", value: _host},
		]
		securityContext: Restricted
		resources: {requests: {cpu: "10m", memory: "32Mi"}, limits: memory: "128Mi"}
	}

	// On the hub the vCluster pod runs the script beside the control plane, as long as the virtual cluster lives.
	_sidecar: parameter.register && _onHub

	// Lists the addon fills are added to, not replaced by, what values gives.
	let V = parameter.values
	let CP = *V.controlPlane | {}
	let SS = *CP.statefulSet | {}
	_extra: {
		sans: *CP.proxy.extraSANs | []
		sidecars: *SS.sidecarContainers | []
		volumes: *SS.persistence.addVolumes | []
	}
	// values without those lists, unified over the designed values below.
	_userValues: {
		for k, v in V if k != "controlPlane" {(k): v}
		if V.controlPlane != _|_ {controlPlane: {
			for k, v in CP if k != "proxy" && k != "statefulSet" {(k): v}
			if CP.proxy != _|_ {proxy: {for k, v in CP.proxy if k != "extraSANs" {(k): v}}}
			if CP.statefulSet != _|_ {statefulSet: {
				for k, v in SS if k != "sidecarContainers" && k != "persistence" {(k): v}
				if SS.persistence != _|_ {persistence: {for k, v in SS.persistence if k != "addVolumes" {(k): v}}}
			}}
		}}
	}

	_chartValues: _userValues & {
		if parameter.register {
			exportKubeConfig: additionalSecrets: [{
				name:   _source
				server: [if _endpoint != "" {_endpoint}, _inCluster][0]
				serviceAccount: {name: "kubevela", namespace: "kube-system", clusterRole: "cluster-admin"}
			}]
		}
		controlPlane: {
			if parameter.kubernetesVersion != _|_ {
				distro: k8s: version: *parameter.kubernetesVersion | _
			}
			proxy: extraSANs: ["\(_name).\(_ns).svc", if _host != "" {_host}, for x in _extra.sans {x}]
			statefulSet: {
				persistence: {
					volumeClaim: {
						enabled: *parameter.persistence.enabled | _
						if parameter.persistence.enabled {
							size:            *parameter.persistence.size | _
							retentionPolicy: *[if parameter.persistence.keepOnDelete {"Retain"}, "Delete"][0] | _
							if parameter.persistence.storageClass != _|_ {storageClass: *parameter.persistence.storageClass | _}
						}
					}
					if _sidecar || len(_extra.volumes) > 0 {
						addVolumes: [if _sidecar {{name: "kubevela-register", emptyDir: medium: "Memory"}}, for x in _extra.volumes {x}]
					}
				}
				if _sidecar || len(_extra.sidecars) > 0 {
					sidecarContainers: [if _sidecar {Register & {
						name: "kubevela-register"
						volumeMounts: [{name: "kubevela-register", mountPath: "/tmp"}]
					}}, for x in _extra.sidecars {x}]
				}
				if parameter.resources != _|_ {resources: *parameter.resources | _}
				if parameter.nodeSelector != _|_ || parameter.tolerations != _|_ || parameter.affinity != _|_ || parameter.priorityClassName != _|_ {
					scheduling: {
						if parameter.nodeSelector != _|_ {nodeSelector: *parameter.nodeSelector | _}
						if parameter.tolerations != _|_ {tolerations: *parameter.tolerations | _}
						if parameter.affinity != _|_ {affinity: *parameter.affinity | _}
						if parameter.priorityClassName != _|_ {priorityClassName: *parameter.priorityClassName | _}
					}
				}
			}
			if _expose == "LoadBalancer" || _expose == "NodePort" {
				service: {
					spec: type: *_expose | _
					if _nodePort != 0 {httpsNodePort: *_nodePort | _}
				}
			}
			if _expose == "Ingress" {
				ingress: {
					enabled: *true | _
					host:    *_host | _
					if parameter.expose.ingressClassName != _|_ {spec: ingressClassName: *parameter.expose.ingressClassName | _}
				}
			}
			if parameter.imageRegistry != _|_ {advanced: defaultImageRegistry: *parameter.imageRegistry | _}
		}
		if parameter.isolation {
			policies: {
				resourceQuota: {
					enabled: *true | _
					if parameter.quota != _|_ || _expose == "NodePort" {
						quota: {
							if parameter.quota != _|_ {
								let Q = parameter.quota
								if Q.cpu != _|_ {"requests.cpu": *Q.cpu | _, "limits.cpu": *Q.cpu | _}
								if Q.memory != _|_ {"requests.memory": *Q.memory | _, "limits.memory": *Q.memory | _}
								if Q.storage != _|_ {"requests.storage": *Q.storage | _}
								if Q.pods != _|_ {"count/pods": *Q.pods | _}
								if Q.services != _|_ {"count/services": *Q.services | _}
							}
							// The chart allows no node ports by default, the API server's own included.
							if _expose == "NodePort" {"services.nodeports": *1 | _}
						}
					}
				}
				limitRange: enabled:    *true | _
				networkPolicy: enabled: *true | _
				podSecurityStandard: *"baseline" | _
			}
		}
		if parameter.sync.ingresses {
			sync: {
				toHost: ingresses: enabled:        *true | _
				fromHost: ingressClasses: enabled: *true | _
			}
		}
		telemetry: enabled: *parameter.telemetry | _
	}

	if _install {
		_rendered: helm.#Render & {$params: {
			chart: {source: "vcluster", repoURL: "https://charts.loft.sh", version: parameter.version}
			release: {name: _name, namespace: _ns}
			values: _chartValues
			options: {createNamespace: false, cache: key: "\(context.appName)-\(_name)"}
			"context": {
				appName:      context.appName
				appNamespace: context.appNamespace
				name:         _name
				namespace:    _ns
				cluster:      _here
			}
		}}
		_chart: _rendered.$returns.resources
	}
	_chart: *[] | [...]
	_workload: [for r in _chart if (r.kind == "StatefulSet" || r.kind == "Deployment") && r.metadata.name == _name {r}]

	// The Namespace when the component owns it; otherwise the control plane.
	if parameter.createNamespace {
		output: {
			apiVersion: "v1"
			kind:       "Namespace"
			metadata: name: _ns
		}
	}
	if !parameter.createNamespace && len(_workload) > 0 {
		output: _workload[0]
	}
	_primary: [if !parameter.createNamespace for w in _workload {"\(strings.ToLower(w.kind))-\(_name)"}, ""][0]

	// On a spoke the registration pieces live on the hub, where the cluster Secret is.
	let Hub = [if !_onHub {{metadata: labels: "app.oam.dev/cluster": "local"}}, {}][0]
	let Mover = "vc-\(_cluster)-register"
	let Access = [if _onHub {"\(_cluster)-vcluster-register"}, Mover][0]
	outputs: {
		for r in _chart let K = "\(strings.ToLower(r.kind))-\(r.metadata.name)" if K != _primary {(K): r}

		if parameter.register {
			// KubeVela renders, and so records, the name and the endpoint only. The script adds the credentials and the
			// credential type, which cluster-gateway waits for before it reads the Secret.
			"cluster-secret": Hub & {
				apiVersion: "v1"
				kind:       "Secret"
				metadata: {
					name:      _cluster
					namespace: "vela-system"
					labels: parameter.cluster.labels
					annotations: {
						"vcluster.oam.dev/owner": _owner
						if parameter.cluster.alias != _|_ {"cluster.core.oam.dev/cluster-alias": parameter.cluster.alias}
						if _endpoint != "" {"vcluster.oam.dev/rendered-endpoint": _endpoint}
					}
				}
				type: "Opaque"
				if _endpoint != "" {data: endpoint: base64.Encode(null, _endpoint)}
			}
			// No create: RBAC can't narrow it to a name, and the Secret is always KubeVela's to make.
			"register-role": Hub & {
				apiVersion: "rbac.authorization.k8s.io/v1"
				kind:       "Role"
				metadata: {name: Access, namespace: "vela-system"}
				rules: [{apiGroups: [""], resources: ["secrets"], resourceNames: [_cluster], verbs: ["get", "patch"]}]
			}
			"register-rolebinding": Hub & {
				apiVersion: "rbac.authorization.k8s.io/v1"
				kind:       "RoleBinding"
				metadata: {name: Access, namespace: "vela-system"}
				roleRef: {apiGroup: "rbac.authorization.k8s.io", kind: "Role", name: Access}
				subjects: [
					if _onHub {{kind: "ServiceAccount", name: "vc-\(_name)", namespace: _ns}},
					if !_onHub {{kind: "ServiceAccount", name: Mover, namespace: "vela-system"}},
				]
			}
		}

		// A spoke can't write to the hub, so a mover on the hub reads the spoke's Secret through cluster-gateway, asking
		// it to act as the mover's own account on the spoke, where a Role lets that account read the one Secret and
		// the Service.
		if parameter.register && !_onHub {
			"register-serviceaccount": Hub & {
				apiVersion: "v1"
				kind:       "ServiceAccount"
				metadata: {name: Mover, namespace: "vela-system"}
			}
			"register-clusterrole": Hub & {
				apiVersion: "rbac.authorization.k8s.io/v1"
				kind:       "ClusterRole"
				metadata: name: "vcluster-register-\(_cluster)"
				rules: [{apiGroups: ["cluster.core.oam.dev"], resources: ["clustergateways/proxy"], resourceNames: [_here], verbs: ["get"]}]
			}
			"register-clusterrolebinding": Hub & {
				apiVersion: "rbac.authorization.k8s.io/v1"
				kind:       "ClusterRoleBinding"
				metadata: name: "vcluster-register-\(_cluster)"
				roleRef: {apiGroup: "rbac.authorization.k8s.io", kind: "ClusterRole", name: "vcluster-register-\(_cluster)"}
				subjects: [{kind: "ServiceAccount", name: Mover, namespace: "vela-system"}]
			}
			"register-deployment": Hub & {
				apiVersion: "apps/v1"
				kind:       "Deployment"
				metadata: {name: Mover, namespace: "vela-system"}
				spec: {
					replicas: 1
					selector: matchLabels: "vcluster.oam.dev/register": _cluster
					template: {
						metadata: labels: "vcluster.oam.dev/register": _cluster
						spec: {
							serviceAccountName: Mover
							securityContext: {runAsNonRoot: true, runAsUser: 65534, seccompProfile: type: "RuntimeDefault"}
							containers: [Register & {
								name: "register"
								volumeMounts: [{name: "tmp", mountPath: "/tmp"}]
							}]
							volumes: [{name: "tmp", emptyDir: medium: "Memory"}]
						}
					}
				}
			}
			"register-reader-role": {
				apiVersion: "rbac.authorization.k8s.io/v1"
				kind:       "Role"
				metadata: {name: Mover, namespace: _ns}
				rules: [
					{apiGroups: [""], resources: ["secrets"], resourceNames: [_source], verbs: ["get"]},
					{apiGroups: [""], resources: ["services"], resourceNames: [_name], verbs: ["get"]},
				]
			}
			"register-reader-rolebinding": {
				apiVersion: "rbac.authorization.k8s.io/v1"
				kind:       "RoleBinding"
				metadata: {name: Mover, namespace: _ns}
				roleRef: {apiGroup: "rbac.authorization.k8s.io", kind: "Role", name: Mover}
				subjects: [{kind: "ServiceAccount", name: Mover, namespace: "vela-system"}]
			}
		}
	}
}
