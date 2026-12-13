import "vela/test"

_pool: {
	definition: "metallb/v1alpha1/address-pool"
	context: {name: "shop", namespace: "default"}
}

"an L2 pool by default: the pool and an advertisement of the same name, in MetalLB's namespace": test.#ComponentRender & _pool & {
	parameter: addresses: ["10.98.0.200-10.98.0.220", "192.168.10.0/28"]
	expect: {
		output: {
			apiVersion: "metallb.io/v1beta1"
			kind:       "IPAddressPool"
			metadata: {name: "shop", namespace: "metallb-system"}
			spec: {
				addresses: ["10.98.0.200-10.98.0.220", "192.168.10.0/28"]
				autoAssign:    true
				avoidBuggyIPs: false
			} @exact()
		}
		outputs: {
			l2: {
				apiVersion: "metallb.io/v1beta1"
				kind:       "L2Advertisement"
				metadata: {name: "shop", namespace: "metallb-system"}
				spec: {ipAddressPools: ["shop"]} @exact()
			}
			bgp?: _|_
		}
	}
}

"l2 settings: the interfaces and nodes that announce": test.#ComponentRender & _pool & {
	parameter: {
		addresses: ["10.98.0.200/29"]
		l2: {interfaces: ["eth0"], nodeSelector: "node-role.kubernetes.io/edge": ""}
	}
	expect: outputs: l2: spec: {
		ipAddressPools: ["shop"]
		interfaces: ["eth0"]
		nodeSelectors: [{matchLabels: "node-role.kubernetes.io/edge": ""}]
	} @exact()
}

"a BGP pool: a BGPAdvertisement, to the named peers with their communities": test.#ComponentRender & _pool & {
	parameter: {
		addresses: ["203.0.113.0/27"]
		announce: "bgp"
		bgp: {peers: ["tor-a"], communities: ["64512:100"], localPref: 100, aggregationLength: 32}
	}
	expect: outputs: {
		bgp: {
			apiVersion: "metallb.io/v1beta1"
			kind:       "BGPAdvertisement"
			metadata: {name: "shop", namespace: "metallb-system"}
			spec: {
				ipAddressPools: ["shop"]
				peers: ["tor-a"]
				communities: ["64512:100"]
				localPref:         100
				aggregationLength: 32
			} @exact()
		}
		l2?: _|_
	}
}

"announce none: the pool alone, for an advertisement written by hand": test.#ComponentRender & _pool & {
	parameter: {addresses: ["10.98.0.200/29"], announce: "none"}
	expect: outputs: {l2?: _|_, bgp?: _|_}
}

"autoAssign off and buggy addresses skipped": test.#ComponentRender & _pool & {
	parameter: {addresses: ["10.98.0.0/24"], autoAssign: false, avoidBuggyIPs: true}
	expect: output: spec: {autoAssign: false, avoidBuggyIPs: true}
}

"allocation: the namespaces, priority and Services the pool serves": test.#ComponentRender & _pool & {
	parameter: {
		addresses: ["10.98.0.200/29"]
		allocation: {namespaces: ["shop"], priority: 10, serviceSelector: tier: "public"}
	}
	expect: output: spec: serviceAllocation: {
		namespaces: ["shop"]
		priority: 10
		serviceSelectors: [{matchLabels: tier: "public"}]
	} @exact()
}

"namespace writes the pool where MetalLB runs, whatever the Application's": test.#ComponentRender & _pool & {
	parameter: {addresses: ["10.98.0.200/29"], namespace: "lb"}
	expect: {
		output: metadata: namespace:      "lb"
		outputs: l2: metadata: namespace: "lb"
	}
}

"IPv6 ranges and CIDRs": test.#ComponentRender & _pool & {
	parameter: addresses: ["fd00:10:98::/120", "fd00:10:99::10-fd00:10:99::20"]
	expect: output: spec: addresses: ["fd00:10:98::/120", "fd00:10:99::10-fd00:10:99::20"]
}

"refuses no addresses": test.#ComponentRender & _pool & {
	parameter: addresses: []
	expect: error: =~"addresses"
}

"refuses an address that is neither a CIDR nor a range": test.#ComponentRender & _pool & {
	parameter: addresses: ["10.98.0.200"]
	expect: error: =~"10\\.98\\.0\\.200.*out of bound|does not match"
}

"refuses an IPv4 address with an octet past 255": test.#ComponentRender & _pool & {
	parameter: addresses: ["10.98.0.300/32"]
	expect: error: =~"addresses: 10\\.98\\.0\\.300/32 is not a CIDR such as 10\\.0\\.0\\.0/24 or a range such as 10\\.0\\.0\\.10-10\\.0\\.0\\.20"
}

"refuses a range from an IPv4 to an IPv6 address": test.#ComponentRender & _pool & {
	parameter: addresses: ["10.98.0.1-fd00::1"]
	expect: error: =~"addresses: 10\\.98\\.0\\.1-fd00::1 is not a CIDR"
}

"refuses bgp settings on an L2 pool": test.#ComponentRender & _pool & {
	parameter: {addresses: ["10.98.0.200/29"], bgp: peers: ["tor-a"]}
	expect: error: =~"bgp settings apply with announce bgp, and this pool announces l2"
}

"refuses l2 settings on a BGP pool": test.#ComponentRender & _pool & {
	parameter: {addresses: ["10.98.0.200/29"], announce: "bgp", l2: interfaces: ["eth0"]}
	expect: error: =~"l2 settings apply with announce l2, and this pool announces bgp"
}

"refuses an aggregation length past 32": test.#ComponentRender & _pool & {
	parameter: {addresses: ["10.98.0.200/29"], announce: "bgp", bgp: aggregationLength: 33}
	expect: error: =~"aggregationLength"
}

"waiting while MetalLB hasn't loaded the pool": test.#ComponentStatus & _pool & {
	parameter: addresses: ["10.98.0.200-10.98.0.220"]
	expect: {
		healthy: false
		message: "Waiting for MetalLB to load the pool: kubectl get configurationstates -n metallb-system says why it hasn't"
		details: {addresses: "10.98.0.200-10.98.0.220", announce: "l2"}
	}
}

"healthy once loaded, with how many addresses are taken": test.#ComponentStatus & _pool & {
	parameter: addresses: ["10.98.0.200-10.98.0.220"]
	observed: output: status: {assignedIPv4: 3, availableIPv4: 18, assignedIPv6: 0, availableIPv6: 0}
	expect: {
		healthy: true
		message: "3 of 21 IPv4 addresses assigned, announced over L2"
		details: {addresses: "10.98.0.200-10.98.0.220", announce: "l2", assigned: "3", available: "18"}
	}
}

"says so when every address is taken": test.#ComponentStatus & _pool & {
	parameter: {addresses: ["10.98.0.200/30"], announce: "bgp"}
	observed: output: status: {assignedIPv4: 4, availableIPv4: 0, assignedIPv6: 0, availableIPv6: 0}
	expect: {
		healthy: true
		message: "All 4 IPv4 addresses assigned, announced over BGP: add addresses for more Services"
	}
}

"IPv6 counted beside IPv4": test.#ComponentStatus & _pool & {
	parameter: addresses: ["10.98.0.200/30", "fd00:10:98::/126"]
	observed: output: status: {assignedIPv4: 1, availableIPv4: 3, assignedIPv6: 2, availableIPv6: 2}
	expect: message: "1 of 4 IPv4 and 2 of 4 IPv6 addresses assigned, announced over L2"
}

"an IPv6 pool counts IPv6 alone": test.#ComponentStatus & _pool & {
	parameter: {addresses: ["fd00:10:98::/126"], announce: "none"}
	observed: output: status: {assignedIPv4: 0, availableIPv4: 0, assignedIPv6: 1, availableIPv6: 3}
	expect: message: "1 of 4 IPv6 addresses assigned, announced by an advertisement of your own"
}
