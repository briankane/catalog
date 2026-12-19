import "encoding/json"

"member-grant": {
	type:        "component"
	alias:       "Karmada Member Grant"
	description: "Lets one cluster join the karmada addon's control plane, and names the namespaces that may place workloads onto it. The registrar writes the member's access and a one-hour join token into the hub's karmada-system/karmada-join-<name>, for the member's admin to copy in; it removes the member from Karmada when the grant goes."
	attributes: {
		workload: {
			definition: {
				apiVersion: "v1"
				kind:       "ConfigMap"
			}
			type: "configmaps"
		}
		status: {
			healthPolicy: #"""
				$state: *context.output.metadata.annotations["karmada.oam.dev/state"] | ""
				isHealth: $state == "Joined" || $state == "Joining" || $state == "WaitingForMember"
				"""#
			customStatus: #"""
				$a: *context.output.metadata.annotations | {}
				$state: *$a["karmada.oam.dev/state"] | ""
				message: [
					if $state != "" {"\($state): \(*$a["karmada.oam.dev/message"] | "")"},
					"Waiting for the karmada addon's registrar",
				][0]
				"""#
			details: #"""
				$a: *context.output.metadata.annotations | {}
				member: parameter.name
				joinSecret: "karmada-system/karmada-join-\(parameter.name)"
				state: *$a["karmada.oam.dev/state"] | ""
				certificateNotAfter: *$a["karmada.oam.dev/agent-certificate-not-after"] | ""
				"""#
		}
	}
}

template: {
	parameter: {
		// +usage=The member's name in Karmada, which its member component names too
		// +ui:label=Member Name
		// +ui:placeholder=eu-west
		name: =~"^[a-z0-9]([-a-z0-9]{0,46}[a-z0-9])?$"
		// +usage=Namespaces on the hub whose Applications may place workloads onto this member through Karmada. A namespace no grant names places nowhere
		// +ui:label=Namespaces
		namespaces: [...=~"^[a-z0-9]([-a-z0-9]{0,61}[a-z0-9])?$"]
		// +usage=Labels on the member's Cluster in Karmada, for the propagation trait's labelSelector
		// +ui:label=Labels
		labels?: [string]: string
		// +usage=Taints on the member's Cluster, which only workloads tolerating them are placed past
		// +ui:advanced
		// +ui:label=Taints
		taints?: [...{
			// +usage=Taint key
			key: =~"^[a-zA-Z0-9]([-a-zA-Z0-9_./]*[a-zA-Z0-9])?$"
			// +usage=Taint value
			value?: string
			// +usage=NoSchedule keeps new workloads off; NoExecute moves placed ones away too
			effect: *"NoSchedule" | "NoExecute"
		}]
	}

	errs: [
		if context.appNamespace != "vela-system" {
			"letting a cluster into Karmada is for the platform: deploy the member-grant component from an Application in vela-system, not \(context.appNamespace)"
		},
		for k, _ in *parameter.labels | {} if k =~ "^(cluster\\.karmada\\.io|karmada\\.oam\\.dev)/" {
			"labels: \(k) is Karmada's or the addon's own"
		},
		for t in *parameter.taints | [] if t.key =~ "^cluster\\.karmada\\.io/" {
			"taints: \(t.key) is set by Karmada itself"
		},
	]

	let NS = "karmada-system"
	let Grant = "karmada-member-\(parameter.name)"
	let Join = "karmada-join-\(parameter.name)"

	// What the registrar reads. It reports on the grant in its annotations, which KubeVela renders none of.
	output: {
		apiVersion: "v1"
		kind:       "ConfigMap"
		metadata: {
			name:      Grant
			namespace: NS
			labels: "karmada.oam.dev/member-grant": "true"
		}
		data: {
			name:       parameter.name
			namespaces: json.Marshal(parameter.namespaces)
			labels: json.Marshal(*parameter.labels | {})
			taints: json.Marshal(*parameter.taints | [])
		}
	}

	outputs: {
		// KubeVela renders, and so records, the name alone; the registrar writes the join token into it.
		"join-secret": {
			apiVersion: "v1"
			kind:       "Secret"
			metadata: {
				name:      Join
				namespace: NS
				labels: "karmada.oam.dev/member": parameter.name
			}
			type: "Opaque"
		}
		// The registrar writes to this grant and its join Secret alone.
		role: {
			apiVersion: "rbac.authorization.k8s.io/v1"
			kind:       "Role"
			metadata: {name: Grant, namespace: NS}
			rules: [
				{apiGroups: [""], resources: ["configmaps"], resourceNames: [Grant], verbs: ["patch"]},
				{apiGroups: [""], resources: ["secrets"], resourceNames: [Join], verbs: ["patch"]},
			]
		}
		"role-binding": {
			apiVersion: "rbac.authorization.k8s.io/v1"
			kind:       "RoleBinding"
			metadata: {name: Grant, namespace: NS}
			roleRef: {apiGroup: "rbac.authorization.k8s.io", kind: "Role", name: Grant}
			subjects: [{kind: "ServiceAccount", name: "karmada-registrar", namespace: NS}]
		}
	}
}
