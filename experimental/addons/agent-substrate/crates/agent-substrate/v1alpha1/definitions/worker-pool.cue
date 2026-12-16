import "strings"

"worker-pool": {
	type:        "component"
	alias:       "Agent Worker Pool"
	description: "A pool of Agent Substrate worker pods in this namespace, each running many agent sandboxes of one class: gVisor, which any Linux node runs, or microVM, which needs nodes with KVM. Agents in the namespace run on it. The namespace needs Pod Security privileged, since workers hold SYS_ADMIN and NET_ADMIN."
	attributes: {
		workload: {
			definition: {
				apiVersion: "ate.dev/v1"
				kind:       "WorkerPool"
			}
			type: "workerpools.ate.dev"
		}
		status: {
			healthPolicy: #"""
				_s: *context.output.status | {}
				// A pool has one sandbox class.
				_resolved: [for c in *_s.sandboxClasses | [] for k in *c.conditions | [] if k.type == "Resolved" if k.status == "True" {c.name}]
				isHealth: len(_resolved) > 0 && (*_s.readyReplicas | 0) >= context.output.spec.replicas
				"""#
			customStatus: #"""
				_s: *context.output.status | {}
				_class: context.output.spec.sandboxClasses[0].name
				_unresolved: [for c in *_s.sandboxClasses | [] for k in *c.conditions | [] if k.type == "Resolved" if k.status != "True" {
					"sandbox class \(c.name) is not resolved: \(k.reason)\([if k.message != _|_ if k.message != "" {": \(k.message)"}, ""][0])"
				}]
				_ready: "\(*_s.readyReplicas | 0)/\(context.output.spec.replicas) \(_class) workers ready"
				message: [
					if len(_unresolved) > 0 {_unresolved[0]},
					if _s.sandboxClasses == _|_ {"Waiting for Agent Substrate's controller"},
					_ready,
				][0]
				"""#
			details: #"""
				class: context.output.spec.sandboxClasses[0].name
				ready: "\(*context.output.status.readyReplicas | 0)/\(context.output.spec.replicas)"
				if context.output.status.sandboxClasses != _|_ for c in context.output.status.sandboxClasses if c.configRef != _|_ {
					sandboxConfig: c.configRef.name
				}
				"""#
		}
	}
}

template: {
	output: {
		apiVersion: "ate.dev/v1"
		kind:       "WorkerPool"
		metadata: {
			name:      context.name
			namespace: context.namespace
		}
		spec: {
			replicas: parameter.replicas
			sandboxClasses: [{
				name: parameter.class
				if parameter.sandboxConfig != _|_ {configRef: name: parameter.sandboxConfig}
			}]
			workerImage: *parameter.workerImage | "ghcr.io/kagent-dev/substrate/ateworker-\(parameter.class):v1.0.1"
			let T = {
				if parameter.podLabels != _|_ {labels: parameter.podLabels}
				if parameter.podAnnotations != _|_ {annotations: parameter.podAnnotations}
				if parameter.resources != _|_ {resources: parameter.resources}
				if parameter.nodeSelector != _|_ {nodeSelector: parameter.nodeSelector}
				if parameter.tolerations != _|_ {tolerations: parameter.tolerations}
				if parameter.nodeAffinity != _|_ {nodeAffinity: parameter.nodeAffinity}
				if parameter.priorityClassName != _|_ {priorityClassName: parameter.priorityClassName}
				if parameter.serviceAccount != _|_ {serviceAccountName: parameter.serviceAccount}
			}
			if len(T) > 0 {template: T}
		}
	}

	_reserved: [
		for k, _ in *parameter.podLabels | {} if strings.HasPrefix(k, "ate.dev/") || strings.Contains(k, ".ate.dev/") {"podLabels.\(k)"},
		for k, _ in *parameter.podAnnotations | {} if strings.HasPrefix(k, "ate.dev/") || strings.Contains(k, ".ate.dev/") {"podAnnotations.\(k)"},
	]
	errs: [for r in _reserved {"\(r): ate.dev keys belong to Agent Substrate, which sets them on its workers"}]

	parameter: {
		// +usage=The sandbox runtime the workers run: gvisor, which any Linux node runs with nothing installed, or microvm, which needs nodes with /dev/kvm and a microvm sandbox config. Can't change once the pool exists
		// +ui:label=Sandbox Class
		// +ui:optionLabel=gvisor:gVisor
		// +ui:optionLabel=microvm:microVM
		// +immutable
		class: *"gvisor" | "microvm"
		// +usage=Worker pods to run. Each hosts many agent sandboxes, and idle ones are snapshotted to free it. Default: 1
		// +ui:label=Replicas
		replicas: *1 | int & >=0
		// +usage=The sandbox config the class runs, by name. Default: the class's default config, gvisor-default for gvisor
		// +ui:advanced
		// +ui:label=Sandbox Config
		sandboxConfig?: =~"^[a-z0-9]([-.a-z0-9]*[a-z0-9])?$"
		// +usage=The worker image, which must match the class and Agent Substrate's version. Default: ghcr.io/kagent-dev/substrate/ateworker-gvisor:v1.0.1 (ateworker-microvm for microvm), the version this crate line ships with
		// +ui:advanced
		// +ui:label=Worker Image
		// +ui:placeholder=ghcr.io/kagent-dev/substrate/ateworker-gvisor:v1.0.1
		workerImage?: string
		// +usage=CPU and memory for each worker pod, shared by the sandboxes it runs
		// +ui:label=Resources
		resources?: {
			// +usage=What each worker is guaranteed
			// +ui:label=Requests
			requests?: {
				// +usage=CPU, in cores (2) or millicores (500m)
				// +ui:label=CPU
				// +ui:type=CPU
				cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
				// +usage=Memory, in bytes or with a suffix such as Mi or Gi
				// +ui:label=Memory
				// +ui:type=Memory
				memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
			}
			// +usage=The most each worker may use
			// +ui:label=Limits
			limits?: {
				// +usage=CPU, in cores (4) or millicores (500m)
				// +ui:label=CPU
				// +ui:type=CPU
				cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
				// +usage=Memory, in bytes or with a suffix such as Mi or Gi
				// +ui:label=Memory
				// +ui:type=Memory
				memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
			}
		}
		// +usage=Run the workers only on nodes with these labels, such as a node pool kept for sandboxes
		// +ui:section=Placement
		// +ui:label=Node Selector
		nodeSelector?: [string]: string
		// +usage=Taints the workers tolerate. Agent Substrate's own is ate.dev/sandboxClass, for nodes kept for sandboxes
		// +ui:section=Placement
		// +ui:label=Tolerations
		tolerations?: [...{
			// +usage=Taint key; leave empty with operator Exists to tolerate every taint
			// +ui:label=Key
			key?: string
			// +usage=Equal matches the taint's value; Exists matches any value
			// +ui:label=Operator
			operator: *"Equal" | "Exists"
			// +usage=Taint value, with operator Equal
			// +ui:label=Value
			value?: string
			// +usage=Taint effect to tolerate; leave empty for every effect
			// +ui:label=Effect
			effect?: "NoSchedule" | "PreferNoSchedule" | "NoExecute"
			// +usage=With effect NoExecute, how long the pod stays on a node after the taint appears
			// +ui:label=Toleration Seconds
			tolerationSeconds?: int
		}]
		// +usage=Nodes the workers may run on, as a pod's node affinity
		// +ui:advanced
		// +ui:section=Placement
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
						// +ui:label=Key
						key: string
						// +usage=How the label's value is matched
						// +ui:label=Operator
						operator: "In" | "NotIn" | "Exists" | "DoesNotExist" | "Gt" | "Lt"
						// +usage=Values for In, NotIn, Gt and Lt
						// +ui:label=Values
						values?: [...string]
					}]
				}]
			}
			// +usage=Node rules to favour, by weight
			// +ui:label=Preferred
			preferredDuringSchedulingIgnoredDuringExecution?: [...{
				// +usage=How much a matching node is favoured, 1 to 100
				// +ui:label=Weight
				weight: int & >=1 & <=100
				// +usage=The node rule
				// +ui:label=Preference
				preference: {
					// +usage=Node labels that must match
					// +ui:label=Match Expressions
					matchExpressions?: [...{
						// +usage=Label to match
						// +ui:label=Key
						key: string
						// +usage=How the label's value is matched
						// +ui:label=Operator
						operator: "In" | "NotIn" | "Exists" | "DoesNotExist" | "Gt" | "Lt"
						// +usage=Values for In, NotIn, Gt and Lt
						// +ui:label=Values
						values?: [...string]
					}]
				}
			}]
		}
		// +usage=PriorityClass for the worker pods
		// +ui:advanced
		// +ui:section=Placement
		// +ui:label=Priority Class Name
		priorityClassName?: string
		// +usage=ServiceAccount the workers run as. Default: one Agent Substrate makes for the pool
		// +ui:advanced
		// +ui:label=Service Account
		serviceAccount?: string
		// +usage=Labels for the worker pods. Keys under ate.dev are Agent Substrate's and refused
		// +ui:advanced
		// +ui:label=Pod Labels
		podLabels?: [string]: string
		// +usage=Annotations for the worker pods. Keys under ate.dev are Agent Substrate's and refused
		// +ui:advanced
		// +ui:label=Pod Annotations
		podAnnotations?: [string]: string
	}
}
