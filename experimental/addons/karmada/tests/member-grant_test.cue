import "vela/test"

_g: {
	definition: "karmada/v1alpha1/member-grant"
	context: {name: "grant-eu", namespace: "vela-system", appName: "members", appNamespace: *"vela-system" | string}
	parameter: {name: "eu-west", namespaces: ["team-a", "team-b"], labels: region: "eu"}
}

"writes the grant the registrar reads, in karmada-system": test.#ComponentRender & _g & {
	expect: output: {
		kind: "ConfigMap"
		metadata: {name: "karmada-member-eu-west", namespace: "karmada-system", labels: "karmada.oam.dev/member-grant": "true"}
		data: {
			name:       "eu-west"
			namespaces: "[\"team-a\",\"team-b\"]"
			labels:     "{\"region\":\"eu\"}"
			taints:     "[]"
		} @exact()
	}
}

"renders the join Secret's name alone, and lets the registrar write to this grant only": test.#ComponentRender & _g & {
	expect: outputs: {
		"join-secret": {
			kind: "Secret"
			metadata: {name: "karmada-join-eu-west", namespace: "karmada-system"}
			data?:       _|_
			stringData?: _|_
		}
		role: rules: [
			{apiGroups: [""], resources: ["configmaps"], resourceNames: ["karmada-member-eu-west"], verbs: ["patch"]},
			{apiGroups: [""], resources: ["secrets"], resourceNames: ["karmada-join-eu-west"], verbs: ["patch"]},
		] @exact()
		"role-binding": subjects: [{kind: "ServiceAccount", name: "karmada-registrar", namespace: "karmada-system"}] @exact()
	}
}

"carries taints": test.#ComponentRender & _g & {
	parameter: taints: [{key: "dedicated", value: "gpu"}]
	expect: output: data: taints: "[{\"key\":\"dedicated\",\"value\":\"gpu\",\"effect\":\"NoSchedule\"}]"
}

"refuses granting from outside vela-system": test.#ComponentRender & _g & {
	context: appNamespace: "team-a"
	expect: error:         =~"deploy the member-grant component from an Application in vela-system, not team-a"
}

"refuses Karmada's own labels and taints": test.#ComponentRender & _g & {
	parameter: labels: "cluster.karmada.io/managed": "true"
	expect: error:     =~"labels: cluster.karmada.io/managed is Karmada's or the addon's own"
}

"refuses Karmada's own taints": test.#ComponentRender & _g & {
	parameter: taints: [{key: "cluster.karmada.io/not-ready"}]
	expect: error: =~"taints: cluster.karmada.io/not-ready is set by Karmada itself"
}

"joined, with the agent's certificate": test.#ComponentStatus & _g & {
	observed: output: metadata: annotations: {
		"karmada.oam.dev/state":                       "Joined"
		"karmada.oam.dev/message":                     "the agent's certificate runs to 2026-12-20T12:00:00Z"
		"karmada.oam.dev/agent-certificate-not-after": "2026-12-20T12:00:00Z"
	}
	expect: {
		healthy: true
		message: "Joined: the agent's certificate runs to 2026-12-20T12:00:00Z"
		details: {member: "eu-west", joinSecret: "karmada-system/karmada-join-eu-west", state: "Joined", certificateNotAfter: "2026-12-20T12:00:00Z"} @exact()
	}
}

"healthy while the token waits for the member": test.#ComponentStatus & _g & {
	observed: output: metadata: annotations: {"karmada.oam.dev/state": "WaitingForMember", "karmada.oam.dev/message": "join token abc123 is in karmada-system/karmada-join-eu-west for an hour"}
	expect: {healthy: true, message: "WaitingForMember: join token abc123 is in karmada-system/karmada-join-eu-west for an hour"}
}

"waits for the registrar": test.#ComponentStatus & _g & {
	observed: output: {}
	expect: {healthy: false, message: "Waiting for the karmada addon's registrar"}
}
