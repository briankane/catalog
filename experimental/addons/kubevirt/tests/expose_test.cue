import "vela/test"

_expose: {
	definition: "../crates/kubevirt/v1alpha1/definitions/expose"
	context: {name: "web", namespace: "apps"}
	workload: {apiVersion: "kubevirt.io/v1", kind: "VirtualMachine", metadata: name: "web"}
}

"SSH on the cluster network, selecting the VM's pod": test.#TraitRender & _expose & {
	parameter: ports: [{port: 22}]
	expect: outputs: service: {
		apiVersion: "v1"
		kind:       "Service"
		metadata: name: "web"
		spec: {
			type: "ClusterIP"
			selector: {"vm.kubevirt.io/name": "web"} @exact()
			ports: [{port: 22, targetPort: 22, protocol: "TCP", name: "tcp-22"}] @exact()
		}
	}
}

"a load balancer in front of a guest port, under a name of its own": test.#TraitRender & _expose & {
	parameter: {
		type: "LoadBalancer"
		name: "web-public"
		ports: [{port: 443, targetPort: 8443, name: "https"}, {port: 53, protocol: "UDP"}]
	}
	expect: outputs: service: {
		metadata: name: "web-public"
		spec: {
			type: "LoadBalancer"
			ports: [
				{port: 443, targetPort: 8443, protocol: "TCP", name: "https"},
				{port: 53, targetPort: 53, protocol: "UDP", name: "udp-53"},
			] @exact()
		}
	}
}

"refuses no ports": test.#TraitRender & _expose & {
	parameter: ports: []
	expect: error: _
}

"refuses a port out of range": test.#TraitRender & _expose & {
	parameter: ports: [{port: 70000}]
	expect: error: _
}

"a cluster IP Service is healthy at once": test.#TraitStatus & _expose & {
	parameter: ports: [{port: 22}]
	observed: outputs: service: {metadata: name: "web", spec: {type: "ClusterIP", ports: [{port: 22}]}}
	expect: {healthy: true, message: "ClusterIP web: 22"}
}

"a node port names the port on the nodes": test.#TraitStatus & _expose & {
	parameter: {type: "NodePort", ports: [{port: 22}]}
	observed: outputs: service: {metadata: name: "web", spec: {type: "NodePort", ports: [{port: 22, nodePort: 30022}]}}
	expect: {healthy: true, message: "NodePort web: 22 on node port 30022"}
}

"a load balancer waits for its address": test.#TraitStatus & _expose & {
	parameter: {type: "LoadBalancer", ports: [{port: 22}]}
	observed: outputs: service: {metadata: name: "web", spec: {type: "LoadBalancer", ports: [{port: 22}]}}
	expect: {healthy: false, message: "Waiting for a load balancer address"}
}

"a load balancer names its address once it has one": test.#TraitStatus & _expose & {
	parameter: {type: "LoadBalancer", ports: [{port: 22}]}
	observed: outputs: service: {metadata: name: "web", spec: {type: "LoadBalancer", ports: [{port: 22, nodePort: 31022}]}, status: loadBalancer: ingress: [{ip: "203.0.113.10"}]}
	expect: {healthy: true, message: "22 on node port 31022 at 203.0.113.10"}
}
