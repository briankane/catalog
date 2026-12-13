import (
	"list"
	"net"
	"strings"
)

"load-balancer": {
	type:        "trait"
	alias:       "MetalLB Load Balancer"
	description: "A LoadBalancer Service of the component's own, which MetalLB gives an address from a pool, reporting the address in the component's health."
	attributes: {
		appliesToWorkloads: ["deployments.apps", "statefulsets.apps", "daemonsets.apps"]
		podDisruptive: false
		status: {
			// Healthy once the Service has an address, whoever gave it: the message says when it wasn't MetalLB.
			healthPolicy: #"""
				isHealth: len(*context.outputs.service.status.loadBalancer.ingress | []) > 0
				"""#
			customStatus: #"""
				import "strings"

				_svc: context.outputs.service
				_ingress: *_svc.status.loadBalancer.ingress | []
				_ips: [for i in _ingress {*i.ip | i.hostname}]
				_ports: strings.Join([for p in _svc.spec.ports {"\(p.port)"}], ", ")
				_pool: *_svc.metadata.annotations["metallb.io/ip-allocated-from-pool"] | ""
				message: [
					if len(_ips) == 0 {"Waiting for an address: no pool matches, or every pool is full. kubectl describe service \(_svc.metadata.name) shows MetalLB's events"},
					if _pool == "" {"Reachable at \(strings.Join(_ips, ", ")) on \(_ports), given by another load balancer, not MetalLB: set loadBalancerClass here and on the addon to have MetalLB serve it"},
					"Reachable at \(strings.Join(_ips, ", ")) on \(_ports) (pool \(_pool))",
				][0]
				"""#
			details: #"""
				import "strings"

				_svc: context.outputs.service
				_ingress: *_svc.status.loadBalancer.ingress | []
				service: _svc.metadata.name
				ports: strings.Join([for p in _svc.spec.ports {"\(p.port)"}], ",")
				if len(_ingress) > 0 {
					ip: strings.Join([for i in _ingress {*i.ip | i.hostname}], ",")
					pool: *_svc.metadata.annotations["metallb.io/ip-allocated-from-pool"] | ""
				}
				if len(_ingress) == 0 {
					pool: *_svc.metadata.annotations["metallb.io/address-pool"] | ""
				}
				"""#
		}
	}
}

template: {
	let Annotations = {
		if parameter.pool != _|_ {"metallb.io/address-pool": parameter.pool}
		if parameter.ips != _|_ {"metallb.io/loadBalancerIPs": strings.Join(parameter.ips, ",")}
		if parameter.sharedIP != _|_ {"metallb.io/allow-shared-ip": parameter.sharedIP}
	}

	outputs: service: {
		apiVersion: "v1"
		kind:       "Service"
		metadata: {
			name: [if parameter.serviceName != _|_ {parameter.serviceName}, "\(context.name)-lb"][0]
			if parameter.pool != _|_ || parameter.ips != _|_ || parameter.sharedIP != _|_ {annotations: Annotations}
		}
		spec: {
			type: "LoadBalancer"
			selector: [if parameter.selector != _|_ {parameter.selector}, {"app.oam.dev/component": context.name}][0]
			ports: [for p in parameter.ports {
				name:       *p.name | "\(strings.ToLower(p.protocol))-\(p.port)"
				port:       p.port
				targetPort: *p.targetPort | p.port
				protocol:   p.protocol
			}]
			externalTrafficPolicy: parameter.externalTrafficPolicy
			if parameter.loadBalancerClass != _|_ {loadBalancerClass: parameter.loadBalancerClass}
		}
	}

	let Keys = [for p in parameter.ports {"\(p.port)/\(p.protocol)"}]
	let V4 = [for ip in *parameter.ips | [] if net.IPv4(ip) {ip}]
	errs: [
		for i, k in Keys if list.Contains(list.Slice(Keys, 0, i), k) {"ports: port \(k) is listed twice"},
		for ip in *parameter.ips | [] if !net.IP(ip) {"ips: \(ip) is not an IP address"},
		if parameter.ips != _|_ if len(V4) > 1 || len(parameter.ips)-len(V4) > 1 {
			"ips takes one address per family, IPv4 and IPv6, and has \(strings.Join(parameter.ips, ", "))"
		},
	]

	parameter: {
		// +usage=The ports the Service listens on, each sent to a port of the component's pods
		// +ui:label=Ports
		// +ui:rowKey=port
		ports: [...{
			// +usage=The port clients connect to
			// +ui:label=Port
			// +ui:placeholder=80
			port: int & >=1 & <=65535
			// +usage=The pods' port. Default: the same as port
			// +ui:label=Target Port
			// +ui:placeholder=8080
			targetPort?: int & >=1 & <=65535
			// +usage=TCP, UDP or SCTP. Default: TCP
			// +ui:label=Protocol
			protocol: *"TCP" | "UDP" | "SCTP"
			// +usage=The port's name. Default: the protocol and the port, such as tcp-80
			// +ui:label=Name
			name?: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$" & =~"^.{1,15}$"
		}] & [_, ...]
		// +usage=The address-pool component, by name, to take the address from. Default: any pool that serves the Service
		// +ui:label=Pool
		// +ui:placeholder=lb-pools
		pool?: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?(\\.[a-z0-9]([-a-z0-9]*[a-z0-9])?)*$"
		// +usage=Fixed addresses for the Service, one per family, from a pool's addresses. Default: the next free one
		// +ui:label=Fixed Addresses
		// +ui:placeholder=192.168.10.240
		ips?: [...string]
		// +usage=A key the Service shares its address under: Services with the same key, and no port in common, share one address
		// +ui:advanced
		// +ui:label=Shared IP Key
		// +ui:placeholder=shop
		sharedIP?: =~"^[A-Za-z0-9]([-A-Za-z0-9_.]*[A-Za-z0-9])?$"
		// +usage=Cluster spreads traffic over every node, hiding the client's address; Local sends it only to nodes running the pods, keeping it
		// +ui:advanced
		// +ui:label=External Traffic Policy
		externalTrafficPolicy: *"Cluster" | "Local"
		// +usage=The class the addon's loadBalancerClass names, when it names one: MetalLB then serves only Services with it. Can't change once the Service exists
		// +ui:advanced
		// +ui:label=Load Balancer Class
		// +ui:placeholder=metallb.io/metallb
		loadBalancerClass?: =~"^([a-z0-9]([-a-z0-9]*[a-z0-9])?(\\.[a-z0-9]([-a-z0-9]*[a-z0-9])?)*/)?[A-Za-z0-9]([-A-Za-z0-9_.]*[A-Za-z0-9])?$"
		// +usage=The Service's name. Default: the component's name with -lb
		// +ui:advanced
		// +ui:label=Service Name
		serviceName?: =~"^[a-z]([-a-z0-9]*[a-z0-9])?$" & =~"^.{1,63}$"
		// +usage=The pods' labels to send traffic to. Default: app.oam.dev/component set to the component's name, which webservice and KubeVela's other workloads put on their pods
		// +ui:advanced
		// +ui:label=Selector
		selector?: [string]: string
	}
}
