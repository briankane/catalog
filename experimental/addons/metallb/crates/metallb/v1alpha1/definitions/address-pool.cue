import "strings"

"address-pool": {
	type:        "component"
	alias:       "MetalLB Address Pool"
	description: "Addresses MetalLB gives LoadBalancer Services, announced over layer 2 or BGP: an IPAddressPool and its advertisement, both in MetalLB's namespace, named for the component."
	attributes: {
		workload: {
			definition: {
				apiVersion: "metallb.io/v1beta1"
				kind:       "IPAddressPool"
			}
			type: "ipaddresspools.metallb.io"
		}
		status: {
			// MetalLB's controller writes the counts once it has loaded the pool.
			healthPolicy: #"""
				isHealth: context.output.status.availableIPv4 != _|_
				"""#
			customStatus: #"""
				_ns: context.output.metadata.namespace
				_announce: *parameter.announce | "l2"
				_how: {
					l2:   "announced over L2"
					bgp:  "announced over BGP"
					none: "announced by an advertisement of your own"
				}[_announce]
				_s: *context.output.status | {}
				_loaded: _s.availableIPv4 != _|_
				_a4: *_s.assignedIPv4 | 0
				_f4: *_s.availableIPv4 | 0
				_a6: *_s.assignedIPv6 | 0
				_f6: *_s.availableIPv6 | 0
				_v4: {used: _a4, total: _a4 + _f4}
				_v6: {used: _a6, total: _a6 + _f6}
				_counts: [
					if _v4.total > 0 && _v6.total > 0 {"\(_v4.used) of \(_v4.total) IPv4 and \(_v6.used) of \(_v6.total) IPv6"},
					if _v6.total > 0 {"\(_v6.used) of \(_v6.total) IPv6"},
					"\(_v4.used) of \(_v4.total) IPv4",
				]
				_full: _v4.used == _v4.total && _v6.used == _v6.total && _v4.total+_v6.total > 0
				_family: [if _v4.total > 0 && _v6.total > 0 {""}, if _v6.total > 0 {" IPv6"}, " IPv4"][0]
				message: [
					if !_loaded {"Waiting for MetalLB to load the pool: kubectl get configurationstates -n \(_ns) says why it hasn't"},
					if _full {"All \(_v4.total+_v6.total)\(_family) addresses assigned, \(_how): add addresses for more Services"},
					"\(_counts[0]) addresses assigned, \(_how)",
				][0]
				"""#
			details: #"""
				import "strings"

				_s: *context.output.status | {}
				addresses: strings.Join(context.output.spec.addresses, ",")
				announce: *parameter.announce | "l2"
				_a4: *_s.assignedIPv4 | 0
				_a6: *_s.assignedIPv6 | 0
				_f6: *_s.availableIPv6 | 0
				if _s.availableIPv4 != _|_ {
					assigned: "\(_a4 + _a6)"
					available: "\(_s.availableIPv4 + _f6)"
				}
				"""#
		}
	}
}

template: {
	let NS = parameter.namespace
	let Meta = {name: context.name, namespace: NS}

	output: {
		apiVersion: "metallb.io/v1beta1"
		kind:       "IPAddressPool"
		metadata:   Meta
		spec: {
			addresses:     parameter.addresses
			autoAssign:    parameter.autoAssign
			avoidBuggyIPs: parameter.avoidBuggyIPs
			if parameter.allocation != _|_ {
				serviceAllocation: {
					if parameter.allocation.namespaces != _|_ {namespaces: parameter.allocation.namespaces}
					if parameter.allocation.priority != _|_ {priority: parameter.allocation.priority}
					if parameter.allocation.serviceSelector != _|_ {serviceSelectors: [{matchLabels: parameter.allocation.serviceSelector}]}
				}
			}
		}
	}

	outputs: {
		if parameter.announce == "l2" {
			l2: {
				apiVersion: "metallb.io/v1beta1"
				kind:       "L2Advertisement"
				metadata:   Meta
				spec: {
					ipAddressPools: [context.name]
					if parameter.l2 != _|_ if parameter.l2.interfaces != _|_ {interfaces: parameter.l2.interfaces}
					if parameter.l2 != _|_ if parameter.l2.nodeSelector != _|_ {nodeSelectors: [{matchLabels: parameter.l2.nodeSelector}]}
				}
			}
		}
		if parameter.announce == "bgp" {
			bgp: {
				apiVersion: "metallb.io/v1beta1"
				kind:       "BGPAdvertisement"
				metadata:   Meta
				spec: {
					ipAddressPools: [context.name]
					if parameter.bgp != _|_ {
						if parameter.bgp.peers != _|_ {peers: parameter.bgp.peers}
						if parameter.bgp.communities != _|_ {communities: parameter.bgp.communities}
						if parameter.bgp.localPref != _|_ {localPref: parameter.bgp.localPref}
						if parameter.bgp.aggregationLength != _|_ {aggregationLength: parameter.bgp.aggregationLength}
						if parameter.bgp.aggregationLengthV6 != _|_ {aggregationLengthV6: parameter.bgp.aggregationLengthV6}
					}
				}
			}
		}
	}

	// An IPv4 address, each octet 0 to 255.
	let Octet = "(25[0-5]|2[0-4][0-9]|1[0-9][0-9]|[1-9]?[0-9])"
	let V4 = "\(Octet)(\\.\(Octet)){3}"
	// An IPv6 address, loosely: hex groups and colons, with at least two colons.
	let V6 = "[0-9a-fA-F]{0,4}(:[0-9a-fA-F]{0,4}){2,7}"
	let Forms = [
		"^\(V4)/([0-9]|[12][0-9]|3[0-2])$",
		"^\(V4)-\(V4)$",
		"^\(V6)/([0-9]|[1-9][0-9]|1[01][0-9]|12[0-8])$",
		"^\(V6)-\(V6)$",
	]
	errs: [
		for a in parameter.addresses if len([for f in Forms if a =~ f {f}]) == 0 {
			"addresses: \(a) is not a CIDR such as 10.0.0.0/24 or a range such as 10.0.0.10-10.0.0.20"
		},
		if parameter.bgp != _|_ if parameter.announce != "bgp" {"bgp settings apply with announce bgp, and this pool announces \(parameter.announce)"},
		if parameter.l2 != _|_ if parameter.announce != "l2" {"l2 settings apply with announce l2, and this pool announces \(parameter.announce)"},
	]

	parameter: {
		// +usage=The addresses to give Services, each a CIDR (192.168.10.0/24) or a range (192.168.10.10-192.168.10.50), IPv4 or IPv6. Carve them from the nodes' own network for layer 2, and keep them out of its DHCP range
		// +ui:label=Addresses
		// +ui:placeholder=192.168.10.240-192.168.10.250
		addresses: [...(strings.MinRunes(1) & =~"^[0-9a-fA-F:.]+(/[0-9]{1,3}|-[0-9a-fA-F:.]+)$")] & [_, ...]
		// +usage=How the addresses are announced: l2 (the node holding a Service answers ARP or NDP for it, on the nodes' own network), bgp (to the peers the bgp-peer component names), or none (an L2Advertisement or BGPAdvertisement you write selects the pool)
		// +ui:label=Announce
		// +ui:optionLabel=l2:Layer 2
		// +ui:optionLabel=bgp:BGP
		// +ui:optionLabel=none:None (my own advertisement)
		announce: *"l2" | "bgp" | "none"
		// +usage=Layer 2 settings
		// +ui:label=Layer 2
		// +ui:showWhen=announce == "l2"
		l2?: {
			// +usage=The network interfaces to announce from, such as eth0. Default: every interface
			// +ui:label=Interfaces
			// +ui:placeholder=eth0
			interfaces?: [...string]
			// +usage=Only nodes with these labels announce the pool's addresses. Default: every node with a speaker
			// +ui:label=Node Selector
			nodeSelector?: [string]: string
		}
		// +usage=BGP settings
		// +ui:label=BGP
		// +ui:showWhen=announce == "bgp"
		bgp?: {
			// +usage=The peers to announce to, by their bgp-peer component's name. Default: every peer
			// +ui:label=Peers
			// +ui:placeholder=tor-a
			peers?: [...string]
			// +usage=BGP communities on the routes, each as two 16-bit numbers (64512:100) or a large community (large:64512:1:100)
			// +ui:label=Communities
			// +ui:placeholder=64512:100
			communities?: [...=~"^([0-9]{1,5}:[0-9]{1,5}|large:[0-9]{1,10}:[0-9]{1,10}:[0-9]{1,10})$"]
			// +usage=LOCAL_PREF on the routes, for iBGP peers. Default: none
			// +ui:label=Local Preference
			localPref?: int & >=0 & <=4294967295
			// +usage=Announce the IPv4 addresses aggregated to this prefix length rather than one /32 each. Default: 32
			// +ui:advanced
			// +ui:label=Aggregation Length
			aggregationLength?: int & >=1 & <=32
			// +usage=Likewise for IPv6. Default: 128
			// +ui:advanced
			// +ui:label=Aggregation Length IPv6
			aggregationLengthV6?: int & >=1 & <=128
		}
		// +usage=Give its addresses to any Service that names no pool. Set false to keep them for Services that name this one, by the load-balancer trait's pool or MetalLB's metallb.io/address-pool annotation
		// +ui:advanced
		// +ui:label=Auto Assign
		autoAssign: *true | bool
		// +usage=Skip the addresses ending in .0 and .255, which some old routers and clients drop
		// +ui:advanced
		// +ui:label=Avoid Buggy IPs
		avoidBuggyIPs: *false | bool
		// +usage=Which Services the pool serves, and before which other pools
		// +ui:advanced
		// +ui:label=Allocation
		allocation?: {
			// +usage=Serve Services in these namespaces alone
			// +ui:label=Namespaces
			namespaces?: [...string]
			// +usage=Which pool a Service tries first when several serve it: the lower number first
			// +ui:label=Priority
			priority?: int & >=0
			// +usage=Serve Services with these labels alone
			// +ui:label=Service Selector
			serviceSelector?: [string]: string
		}
		// +usage=MetalLB's namespace, where the pool and its advertisement go, whatever the Application's: MetalLB reads them nowhere else. Set it to match the addon's namespace when that isn't metallb-system
		// +ui:advanced
		// +ui:label=MetalLB Namespace
		// +ui:placeholder=metallb-system
		namespace: *"metallb-system" | =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
	}
}
