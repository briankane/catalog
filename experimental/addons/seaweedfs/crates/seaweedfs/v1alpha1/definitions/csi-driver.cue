"csi-driver": {
	type:        "component"
	description: "The SeaweedFS CSI driver, so pods mount a store's filer as volumes: a controller, a node plugin on every node and, optionally, a StorageClass. Needs the addon's csi switch on, and is cluster-wide: one driver per driver name."
	attributes: {
		workload: {
			definition: {apiVersion: "seaweed.seaweedfs.com/v1", kind: "SeaweedCSIDriver"}
			type: "seaweedcsidrivers.seaweed.seaweedfs.com"
		}
		status: {
			healthPolicy: #"""
				_ready: [if context.output.status.conditions != _|_ for c in context.output.status.conditions if c.type == "Ready" if c.status == "True" {c}]
				isHealth: len(_ready) > 0
				"""#
			customStatus: #"""
				_s: *context.output.status | {}
				_ready: [if _s.conditions != _|_ for c in _s.conditions if c.type == "Ready" {c}]
				// Before the operator sets Ready, the conditions it did set say why.
				_why: [if len(_ready) == 0 if _s.conditions != _|_ for c in _s.conditions if c.message != _|_ if c.message != "" {c.message}]
				_false: [if _s.conditions != _|_ for c in _s.conditions if c.type != "Ready" if c.type != "DriverNameConflict" if c.status == "False" if c.message != _|_ if c.message != "" {c.message}]
				_conflict: [if _s.conditions != _|_ for c in _s.conditions if c.type == "DriverNameConflict" if c.status == "True" {c}]
				message: [
					for c in _conflict {"Driver name taken by another SeaweedCSIDriver: \(*c.message | c.reason)"},
					for c in _ready if c.status == "True" {"Ready"},
					for m in _false {m},
					for c in _ready if c.message != _|_ if c.message != "" {c.message},
					for c in _ready if c.reason != _|_ {c.reason},
					for m in _why {m},
					"Waiting for the SeaweedFS operator, with the addon's csi switch on",
				][0]
				"""#
			details: #"""
				driverName: [if context.output.status.driverName != _|_ {context.output.status.driverName}, context.output.spec.driverName][0]
				if context.output.spec.storageClass != _|_ {storageClass: [if context.output.spec.storageClass.name != _|_ {context.output.spec.storageClass.name}, context.output.spec.driverName][0]}
				if context.output.status.resolvedFilerAddress != _|_ {filer: context.output.status.resolvedFilerAddress}
				if context.output.status.controller != _|_ if context.output.status.node != _|_ {
					controllerReady: "\(*context.output.status.controller.ready | 0)/\(*context.output.status.controller.desired | 0)"
					nodesReady:      "\(*context.output.status.node.ready | 0)/\(*context.output.status.node.desired | 0)"
				}
				"""#
		}
	}
}

template: {
	output: {
		apiVersion: "seaweed.seaweedfs.com/v1"
		kind:       "SeaweedCSIDriver"
		metadata: {
			name:      context.name
			namespace: context.namespace
		}
		spec: {
			if parameter.mount.cluster != _|_ {
				seaweedRef: {
					name: parameter.mount.cluster.name
					if parameter.mount.cluster.namespace != _|_ {namespace: parameter.mount.cluster.namespace}
				}
			}
			if parameter.mount.filerAddress != _|_ {filerAddress: parameter.mount.filerAddress}
			driverName: parameter.driverName
			image:      "chrislusf/seaweedfs-csi-driver:\(parameter.version)"
			mountService: image:  "chrislusf/seaweedfs-mount:\(parameter.version)"
			controller: replicas: parameter.controllerReplicas
			if parameter.cacheCapacityMB != _|_ {cacheCapacityMB: parameter.cacheCapacityMB}
			if parameter.kubeletPath != _|_ {node: kubeletPath: parameter.kubeletPath}
			if parameter.storageClass != _|_ {
				storageClass: {
					if parameter.storageClass.name != _|_ {name: parameter.storageClass.name}
					isDefaultClass:       parameter.storageClass.default
					reclaimPolicy:        parameter.storageClass.reclaimPolicy
					volumeBindingMode:    parameter.storageClass.bindingMode
					allowVolumeExpansion: parameter.storageClass.expansion
					if parameter.storageClass.replication != _|_ || parameter.storageClass.parameters != _|_ {
						parameters: {
							if parameter.storageClass.parameters != _|_ {
								for k, v in parameter.storageClass.parameters if k != "replication" {(k): v}
							}
							if parameter.storageClass.replication != _|_ {replication: parameter.storageClass.replication}
						}
					}
				}
			}
		}
	}

	parameter: {
		// +usage=What the driver mounts: a SeaweedFS store the operator runs, or any other filer by address
		// +ui:oneOf
		// +ui:label=Mount
		mount: close({
			// +usage=A store made with seaweedfs/v1alpha1/cluster. One in another namespace must share itself with this one (its shareWith)
			// +ui:label=Store
			cluster: {
				// +usage=The store's name
				// +ui:label=Name
				name: string & =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
				// +usage=Its namespace. Default: the Application's
				// +ui:label=Namespace
				namespace?: string & =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
			}
		}) | close({
			// +usage=A filer the operator doesn't run, as its HTTP host and port
			// +ui:label=Filer Address
			// +ui:placeholder=my-filer.storage:8888
			filerAddress: string & =~"^[^:/\\s]+:[0-9]+$" & =~"^.{1,253}$"
		})
		// +usage=The name the driver registers with every node's kubelet, which StorageClasses name. One driver per name across the whole cluster, and it can't be changed once made
		// +ui:label=Driver Name
		driverName: *"seaweedfs-csi-driver" | string & =~"^[a-z0-9]([-a-z0-9.]*[a-z0-9])?$" & =~"^.{1,63}$"
		// +usage=The CSI driver's version, as the image tag of chrislusf/seaweedfs-csi-driver and chrislusf/seaweedfs-mount
		// +ui:label=Version
		// +ui:placeholder=v1.4.20
		version: *"v1.4.20" | string & =~"^[0-9A-Za-z][0-9A-Za-z._-]*$"
		// +usage=Controller replicas; more than one elect a leader
		// +ui:label=Controller Replicas
		controllerReplicas: *1 | int & >=1
		// +usage=Each node's chunk cache, in MiB. Default: the driver's
		// +ui:advanced
		// +ui:label=Cache (MiB)
		cacheCapacityMB?: int & >=0
		// +usage=The kubelet's root directory on each node, where the distribution moves it (MicroK8s, k0s). Default: /var/lib/kubelet
		// +ui:advanced
		// +ui:label=Kubelet Path
		// +ui:placeholder=/var/lib/kubelet
		kubeletPath?: string & =~"^/"
		// +usage=A StorageClass the operator keeps for the driver, so claims can ask for SeaweedFS volumes. Leave it out to make your own
		// +ui:label=Storage Class
		storageClass?: {
			// +usage=The StorageClass's name. Default: the driver name
			// +ui:label=Name
			name?: string & =~"^[a-z0-9]([-a-z0-9.]*[a-z0-9])?$"
			// +usage=Make it the cluster's default class. Only one class should be
			// +ui:label=Default Class
			default: *false | bool
			// +usage=What happens to a volume's data when its claim goes
			// +ui:label=Reclaim Policy
			reclaimPolicy: *"Delete" | "Retain"
			// +usage=When a volume is made: as the claim is, or once a pod using it is scheduled
			// +ui:label=Binding Mode
			bindingMode: *"Immediate" | "WaitForFirstConsumer"
			// +usage=Let claims grow
			// +ui:label=Expansion
			expansion: *true | bool
			// +usage=SeaweedFS replication for the volumes' data, as three digits: copies in other data centres, other racks, other servers. Default: the store's
			// +ui:label=Replication
			// +ui:placeholder=001
			replication?: string & =~"^[0-9]{3}$"
			// +usage=Other parameters the driver reads at provisioning, such as collection, diskType or path. replication above wins over one here
			// +ui:advanced
			// +ui:label=Parameters
			parameters?: [string]: string
		}
	}
}
