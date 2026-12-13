import "vela/test"

_peer: {
	definition: "metallb/v1alpha1/bgp-peer"
	context: {name: "tor-a", namespace: "default"}
}

"a BGPPeer in MetalLB's namespace": test.#ComponentRender & _peer & {
	parameter: {myASN: 64500, peerASN: 64501, peerAddress: "10.98.0.10"}
	expect: {
		output: {
			apiVersion: "metallb.io/v1beta2"
			kind:       "BGPPeer"
			metadata: {name: "tor-a", namespace: "metallb-system"}
			spec: {myASN: 64500, peerASN: 64501, peerAddress: "10.98.0.10"} @exact()
		}
		outputs?: bfd?: _|_
	}
}

"session settings pass through": test.#ComponentRender & _peer & {
	parameter: {
		myASN:         64500
		peerASN:       64501
		peerAddress:   "10.98.0.10"
		peerPort:      1179
		sourceAddress: "10.98.0.2"
		holdTime:      "90s"
		keepaliveTime: "30s"
		ebgpMultiHop:  true
		nodeSelector: "node-role.kubernetes.io/edge": ""
		vrf: "red"
	}
	expect: output: spec: {
		peerPort:      1179
		sourceAddress: "10.98.0.2"
		holdTime:      "90s"
		keepaliveTime: "30s"
		ebgpMultiHop:  true
		nodeSelectors: [{matchLabels: "node-role.kubernetes.io/edge": ""}]
		vrf: "red"
	}
}

"passwordSecret names a Secret in MetalLB's namespace, never the password": test.#ComponentRender & _peer & {
	parameter: {myASN: 64500, peerASN: 64501, peerAddress: "10.98.0.10", passwordSecret: "tor-a-bgp"}
	expect: output: spec: {
		passwordSecret: {name: "tor-a-bgp", namespace: "metallb-system"} @exact()
		password?: _|_
	}
}

"bfd: a BFDProfile beside the peer, which names it": test.#ComponentRender & _peer & {
	parameter: {myASN: 64500, peerASN: 64501, peerAddress: "10.98.0.10", bfd: {receiveInterval: 300, transmitInterval: 300, detectMultiplier: 3}}
	expect: {
		output: spec: bfdProfile: "tor-a-bfd"
		outputs: bfd: {
			apiVersion: "metallb.io/v1beta1"
			kind:       "BFDProfile"
			metadata: {name: "tor-a-bfd", namespace: "metallb-system"}
			spec: {receiveInterval: 300, transmitInterval: 300, detectMultiplier: 3} @exact()
		}
	}
}

"bfd with the defaults: an empty profile, BFD on": test.#ComponentRender & _peer & {
	parameter: {myASN: 64500, peerASN: 64501, peerAddress: "10.98.0.10", bfd: {}}
	expect: outputs: bfd: spec: {} @exact()
}

"namespace writes the peer where MetalLB runs": test.#ComponentRender & _peer & {
	parameter: {myASN: 64500, peerASN: 64501, peerAddress: "10.98.0.10", namespace: "lb", passwordSecret: "tor-a-bgp"}
	expect: output: {
		metadata: namespace: "lb"
		spec: passwordSecret: namespace: "lb"
	}
}

"refuses multi-hop on an iBGP session": test.#ComponentRender & _peer & {
	parameter: {myASN: 64500, peerASN: 64500, peerAddress: "10.98.0.10", ebgpMultiHop: true}
	expect: error: =~"ebgpMultiHop is for eBGP, and myASN and peerASN are both 64500"
}

"refuses an ASN past 32 bits": test.#ComponentRender & _peer & {
	parameter: {myASN: 64500, peerASN: 4294967296, peerAddress: "10.98.0.10"}
	expect: error: =~"peerASN"
}

"refuses a port past the CRD's 16384": test.#ComponentRender & _peer & {
	parameter: {myASN: 64500, peerASN: 64501, peerAddress: "10.98.0.10", peerPort: 20000}
	expect: error: =~"peerPort"
}

"refuses a peer address that isn't an IP": test.#ComponentRender & _peer & {
	parameter: {myASN: 64500, peerASN: 64501, peerAddress: "tor-a.example.com"}
	expect: error: =~"peerAddress: tor-a\\.example\\.com is not an IP address"
}

"refuses a hold time shorter than the keepalive": test.#ComponentRender & _peer & {
	parameter: {myASN: 64500, peerASN: 64501, peerAddress: "10.98.0.10", holdTime: "30s", keepaliveTime: "1m"}
	expect: error: =~"holdTime 30s is shorter than keepaliveTime 1m"
}

"says who it peers with and where the session shows": test.#ComponentStatus & _peer & {
	parameter: {myASN: 64500, peerASN: 64501, peerAddress: "10.98.0.10", bfd: {}}
	expect: {
		healthy: true
		message: "Peers as AS 64500 with AS 64501 at 10.98.0.10: kubectl get bgpsessionstates -n metallb-system shows the session with FRR-K8s, the speaker's log with the native backend"
		details: {myASN: "64500", peerASN: "64501", peerAddress: "10.98.0.10", bfdProfile: "tor-a-bfd"}
	}
}

"no BFD profile in the details without bfd": test.#ComponentStatus & _peer & {
	parameter: {myASN: 64500, peerASN: 64501, peerAddress: "10.98.0.10"}
	expect: details: {myASN: "64500", peerASN: "64501", peerAddress: "10.98.0.10"} @exact()
}
