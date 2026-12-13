import (
	"net"
	"time"
)

"bgp-peer": {
	type:        "component"
	alias:       "MetalLB BGP Peer"
	description: "A router MetalLB's speakers open BGP sessions with, to announce the addresses of pools that announce over BGP: a BGPPeer in MetalLB's namespace, and a BFDProfile beside it with bfd."
	attributes: {
		workload: {
			definition: {
				apiVersion: "metallb.io/v1beta2"
				kind:       "BGPPeer"
			}
			type: "bgppeers.metallb.io"
		}
		status: {
			// A BGPPeer has no status: the session's state is in FRR-K8s's BGPSessionState objects, or the speaker's log.
			healthPolicy: "isHealth: true"
			customStatus: #"""
				_s: context.output.spec
				message: "Peers as AS \(_s.myASN) with AS \(_s.peerASN) at \(_s.peerAddress): kubectl get bgpsessionstates -n \(context.output.metadata.namespace) shows the session with FRR-K8s, the speaker's log with the native backend"
				"""#
			details: #"""
				_s: context.output.spec
				myASN: "\(_s.myASN)"
				peerASN: "\(_s.peerASN)"
				peerAddress: _s.peerAddress
				if _s.bfdProfile != _|_ {bfdProfile: _s.bfdProfile}
				"""#
		}
	}
}

template: {
	let NS = parameter.namespace
	let BFD = "\(context.name)-bfd"

	output: {
		apiVersion: "metallb.io/v1beta2"
		kind:       "BGPPeer"
		metadata: {name: context.name, namespace: NS}
		spec: {
			myASN:       parameter.myASN
			peerASN:     parameter.peerASN
			peerAddress: parameter.peerAddress
			if parameter.peerPort != _|_ {peerPort: parameter.peerPort}
			if parameter.sourceAddress != _|_ {sourceAddress: parameter.sourceAddress}
			if parameter.holdTime != _|_ {holdTime: parameter.holdTime}
			if parameter.keepaliveTime != _|_ {keepaliveTime: parameter.keepaliveTime}
			if parameter.ebgpMultiHop != _|_ {ebgpMultiHop: parameter.ebgpMultiHop}
			if parameter.nodeSelector != _|_ {nodeSelectors: [{matchLabels: parameter.nodeSelector}]}
			if parameter.passwordSecret != _|_ {passwordSecret: {name: parameter.passwordSecret, namespace: NS}}
			if parameter.bfd != _|_ {bfdProfile: BFD}
			if parameter.vrf != _|_ {vrf: parameter.vrf}
		}
	}

	outputs: {
		if parameter.bfd != _|_ {
			bfd: {
				apiVersion: "metallb.io/v1beta1"
				kind:       "BFDProfile"
				metadata: {name: BFD, namespace: NS}
				spec: {
					for k, v in parameter.bfd {(k): v}
				}
			}
		}
	}

	errs: [
		if parameter.ebgpMultiHop != _|_ if parameter.ebgpMultiHop if parameter.myASN == parameter.peerASN {
			"ebgpMultiHop is for eBGP, and myASN and peerASN are both \(parameter.myASN): an iBGP peer reaches over several hops already"
		},
		if !net.IP(parameter.peerAddress) {"peerAddress: \(parameter.peerAddress) is not an IP address"},
		if parameter.sourceAddress != _|_ if !net.IP(parameter.sourceAddress) {"sourceAddress: \(parameter.sourceAddress) is not an IP address"},
		if parameter.holdTime != _|_ if parameter.keepaliveTime != _|_
		if time.ParseDuration(parameter.holdTime) < time.ParseDuration(parameter.keepaliveTime) {
			"holdTime \(parameter.holdTime) is shorter than keepaliveTime \(parameter.keepaliveTime): the session would drop between keepalives"
		},
	]

	let Duration = "^([0-9]+(\\.[0-9]+)?(ms|s|m|h))+$"

	parameter: {
		// +usage=The AS number MetalLB's speakers announce from
		// +ui:label=My ASN
		// +ui:placeholder=64500
		myASN: int & >=0 & <=4294967295
		// +usage=The router's AS number: the same as myASN for iBGP, another for eBGP
		// +ui:label=Peer ASN
		// +ui:placeholder=64501
		peerASN: int & >=0 & <=4294967295
		// +usage=The router's address
		// +ui:label=Peer Address
		// +ui:placeholder=10.0.0.1
		peerAddress: string
		// +usage=The router's BGP port. Default: 179
		// +ui:label=Peer Port
		// +ui:placeholder=179
		peerPort?: int & >=1 & <=16384
		// +usage=The address the speakers open the session from. Default: the node's address on the route to the peer
		// +ui:advanced
		// +ui:label=Source Address
		sourceAddress?: string
		// +usage=How long without a keepalive before the session drops, as a duration such as 90s. Default: the router's offer, or 90s
		// +ui:advanced
		// +ui:label=Hold Time
		// +ui:type=Duration
		holdTime?: =~Duration
		// +usage=How often keepalives are sent, as a duration such as 30s, shorter than holdTime. Default: a third of the hold time
		// +ui:advanced
		// +ui:label=Keepalive Time
		// +ui:type=Duration
		keepaliveTime?: =~Duration
		// +usage=Allow an eBGP peer more than one hop away, such as a router beyond the nodes' own network
		// +ui:advanced
		// +ui:label=eBGP Multi-Hop
		ebgpMultiHop?: bool
		// +usage=Only nodes with these labels peer with this router. Default: every node with a speaker
		// +ui:label=Node Selector
		nodeSelector?: [string]: string
		// +usage=The name of a kubernetes.io/basic-auth Secret in MetalLB's namespace whose password key holds the session's MD5 password. Make it before or after, by hand or by GitOps; the password never passes through the Application
		// +ui:label=Password Secret
		// +ui:placeholder=tor-a-bgp
		passwordSecret?: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?(\\.[a-z0-9]([-a-z0-9]*[a-z0-9])?)*$"
		// +usage=Bidirectional Forwarding Detection on the session, so a dead link drops it in under a second rather than at the hold time. Needs the addon's FRR-K8s backend: on native, a peer with BFD stops the speakers loading any configuration, layer 2 pools included. Leave its fields empty for FRR's defaults
		// +ui:advanced
		// +ui:label=BFD
		bfd?: {
			// +usage=The shortest interval between BFD packets this end accepts, in milliseconds. Default: 300
			// +ui:label=Receive Interval
			receiveInterval?: int & >=10 & <=60000
			// +usage=The shortest interval between BFD packets this end sends, in milliseconds. Default: 300
			// +ui:label=Transmit Interval
			transmitInterval?: int & >=10 & <=60000
			// +usage=How many packets may be lost before the session is down. Default: 3
			// +ui:label=Detect Multiplier
			detectMultiplier?: int & >=2 & <=255
			// +usage=Echo mode, where the peer loops packets back. Default: off
			// +ui:label=Echo Mode
			echoMode?: bool
			// +usage=The interval for echo packets, in milliseconds. Default: 50
			// +ui:label=Echo Interval
			echoInterval?: int & >=10 & <=60000
			// +usage=Wait for the peer to start BFD rather than starting it. Default: off
			// +ui:label=Passive Mode
			passiveMode?: bool
			// +usage=The lowest TTL accepted on incoming packets, for multi-hop sessions. Default: 254
			// +ui:label=Minimum TTL
			minimumTtl?: int & >=1 & <=254
		}
		// +usage=The VRF the session runs in, on nodes with VRFs. Needs the FRR-K8s backend
		// +ui:advanced
		// +ui:label=VRF
		vrf?: string
		// +usage=MetalLB's namespace, where the peer, its BFD profile and the password Secret are, whatever the Application's: MetalLB reads them nowhere else. Set it to match the addon's namespace when that isn't metallb-system
		// +ui:advanced
		// +ui:label=MetalLB Namespace
		// +ui:placeholder=metallb-system
		namespace: *"metallb-system" | =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
	}
}
