import "strings"

expose: {
	type:        "trait"
	alias:       "Expose VM"
	description: "A Service in front of a KubeVirt VM, selecting its pod: SSH, RDP or the guest's own ports on the cluster network, a node port or a load balancer. KubeVela's own expose trait serves Deployments and StatefulSets only."
	attributes: {
		appliesToWorkloads: ["virtualmachines.kubevirt.io"]
		podDisruptive: false
		status: {
			// A load balancer is healthy once it has an address; the rest once the Service exists.
			healthPolicy: #"""
				$svc: *context.outputs.service | {}
				$type: *$svc.spec.type | "ClusterIP"
				$ingress: *$svc.status.loadBalancer.ingress | []
				isHealth: $type != "LoadBalancer" || len($ingress) > 0
				"""#
			customStatus: #"""
				import "strings"

				$svc: *context.outputs.service | {}
				$type: *$svc.spec.type | "ClusterIP"
				$ports: *$svc.spec.ports | []
				$ingress: *$svc.status.loadBalancer.ingress | []
				$addr: [for i in $ingress {[if i.ip != _|_ {i.ip}, if i.hostname != _|_ {i.hostname}, ""][0]}]
				$list: strings.Join([for p in $ports {[if p.nodePort != _|_ {"\(p.port) on node port \(p.nodePort)"}, "\(p.port)"][0]}], ", ")
				message: [
					if $type == "LoadBalancer" && len($addr) == 0 {"Waiting for a load balancer address"},
					if $type == "LoadBalancer" {"\($list) at \(strings.Join($addr, ", "))"},
					"\($type) \(*$svc.metadata.name | ""): \($list)",
				][0]
				"""#
		}
	}
}

template: {
	outputs: service: {
		apiVersion: "v1"
		kind:       "Service"
		metadata: name: [if parameter.name != _|_ {parameter.name}, context.name][0]
		spec: {
			type: parameter.type
			// KubeVirt labels a VM's pod with the VM's name.
			selector: "vm.kubevirt.io/name": context.name
			ports: [for p in parameter.ports {
				port:       p.port
				targetPort: [if p.targetPort != _|_ {p.targetPort}, p.port][0]
				protocol:   p.protocol
				name:       [if p.name != _|_ {p.name}, "\(strings.ToLower(p.protocol))-\(p.port)"][0]
			}]
		}
	}

	parameter: {
		// +usage=Ports to expose, such as 22 for SSH
		// +ui:label=Ports
		// +ui:rowKey=port
		// +ui:itemLabel=port
		ports: [...{
			// +usage=Port the Service listens on
			// +ui:label=Port
			port: int & >=1 & <=65535
			// +usage=Port in the guest. Default: the same as port
			// +ui:label=Target Port
			targetPort?: int & >=1 & <=65535
			// +usage=TCP, UDP or SCTP
			// +ui:label=Protocol
			protocol: *"TCP" | "UDP" | "SCTP"
			// +usage=Name of the port. Default: the protocol and the port, such as tcp-22
			// +ui:label=Name
			name?: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
		}] & [_, ...]
		// +usage=ClusterIP, reachable inside the cluster; NodePort, on every node's address too; or LoadBalancer, on an address of its own. NodePort and LoadBalancer put the ports on the network: SSH there needs keys, never passwords
		// +ui:label=Type
		type: *"ClusterIP" | "NodePort" | "LoadBalancer"
		// +usage=Name of the Service. Default: the VM's
		// +ui:advanced
		// +ui:label=Service Name
		name?: =~"^[a-z]([-a-z0-9]*[a-z0-9])?$"
	}
}
