import "strings"

member: {
	type:        "component"
	alias:       "Karmada Member"
	description: "Joins the cluster it is deployed to as a member of the karmada addon's control plane, in pull mode: karmada-agent on the member pulls its Works, with a 24 hour certificate it renews itself. The member's admin copies in the one-hour join token a member-grant on the hub issues; nothing of the member's is kept on the hub."
	attributes: {
		workload: {
			definition: {
				apiVersion: "apps/v1"
				kind:       "Deployment"
			}
			type: "deployments.apps"
		}
		status: {
			healthPolicy: #"""
				isHealth: (*context.output.status.availableReplicas | 0) >= 1
				"""#
			customStatus: #"""
				$join: *parameter.joinSecret | "karmada-join"
				$ready: (*context.output.status.availableReplicas | 0) >= 1
				message: [
					if $ready {"Joined as \(parameter.name): karmada-agent is running"},
					"Joining as \(parameter.name): waiting for karmada-agent. If its register step fails, copy a fresh join token from the hub's karmada-system/karmada-join-\(parameter.name) into Secret karmada-system/\($join) here",
				][0]
				"""#
			details: #"""
				member: parameter.name
				joinSecret: "karmada-system/\(*parameter.joinSecret | "karmada-join")"
				"""#
		}
	}
}

template: {
	parameter: {
		// +usage=The member's name in Karmada, as a member-grant on the hub names it
		// +ui:label=Member Name
		// +ui:placeholder=eu-west
		name: =~"^[a-z0-9]([-a-z0-9]{0,46}[a-z0-9])?$"
		// +usage=Secret in karmada-system on this cluster holding the join token, as copied from the hub's karmada-system/karmada-join-NAME, NAME being the member's: keys token, ca.crt, server and certificate-ttl. Read once, when the agent has no live certificate
		// +ui:label=Join Secret
		// +ui:placeholder=karmada-join
		joinSecret: *"karmada-join" | =~"^[a-z0-9]([-a-z0-9.]*[a-z0-9])?$"
		// +usage=The control plane's address, if not the one in the join Secret
		// +ui:advanced
		// +ui:label=Server
		// +ui:placeholder=https://karmada.example.com:5443
		server?: =~"^https://"
		// +usage=The cloud provider Karmada records for the member, for placement by provider
		// +ui:advanced
		// +ui:label=Provider
		provider?: string
		// +usage=The region Karmada records for the member, for placement and spread by region
		// +ui:label=Region
		region?: string
		// +usage=The zones Karmada records for the member
		// +ui:advanced
		// +ui:label=Zones
		zones?: [...string]
		// +usage=What karmada-agent may apply here, by API group and resource. Default: everything, as upstream's agent can, since it applies whatever Works the control plane places on this cluster. A Work for anything left out fails on this member
		// +ui:advanced
		// +ui:label=Allowed Kinds
		allowedKinds?: [...{
			// +usage=API groups, "" for the core group
			// +ui:label=API Groups
			apiGroups: [...string]
			// +usage=Resources, as their plurals
			// +ui:label=Resources
			resources: [...string]
		}]
		// +usage=Karmada version, the agent's image tag, the control plane's
		// +ui:label=Karmada Version
		// +ui:placeholder=1.19.2
		version: *"1.19.2" | =~"^[0-9]+\\.[0-9]+\\.[0-9]+$"
		// +usage=Image of the register step and the certificate watcher, the karmada addon's migration runner
		// +ui:advanced
		// +ui:label=Runner Image
		runnerImage: *"ghcr.io/kubevela/addon-migrate:latest" | string
		// +usage=Registry to pull the agent's image from instead of docker.io, such as a mirror
		// +ui:advanced
		// +ui:label=Image Registry
		registry?: string
	}

	errs: [
		if context.appNamespace != "vela-system" {
			"joining a cluster to Karmada is for the platform: deploy the member component from an Application in vela-system, not \(context.appNamespace)"
		},
	]

	let NS = "karmada-system"
	let SA = "karmada-agent"
	let Registry = [if parameter.registry != _|_ {parameter.registry}, "docker.io"][0]

	// What the agent needs whatever it applies: its leader lease, events, and the nodes and pods it sums the member's
	// resources from.
	let Base = [
		{apiGroups: [""], resources: ["namespaces"], verbs: ["*"]},
		{apiGroups: [""], resources: ["nodes", "pods"], verbs: ["get", "list", "watch"]},
		{apiGroups: [""], resources: ["events"], verbs: ["create", "patch", "update"]},
		{apiGroups: ["coordination.k8s.io"], resources: ["leases"], verbs: ["*"]},
		{apiGroups: ["apiextensions.k8s.io"], resources: ["customresourcedefinitions"], verbs: ["get", "list", "watch"]},
	]

	output: {
		apiVersion: "apps/v1"
		kind:       "Deployment"
		metadata: {name: "karmada-agent", namespace: NS}
		spec: {
			replicas: 1
			strategy: type: "Recreate"
			selector: matchLabels: app: "karmada-agent"
			template: {
				metadata: labels: app: "karmada-agent"
				spec: {
					serviceAccountName: SA
					securityContext: seccompProfile: type: "RuntimeDefault"
					initContainers: [{
						name:  "register"
						image: parameter.runnerImage
						args: [
							"karmada-register",
							"-cluster=\(parameter.name)",
							"-namespace=\(NS)",
							"-join=/etc/karmada-join",
							if parameter.server != _|_ {"-server=\(parameter.server)"},
						]
						volumeMounts: [{name: "join", mountPath: "/etc/karmada-join", readOnly: true}]
						securityContext: {runAsNonRoot: true, runAsUser: 65532, allowPrivilegeEscalation: false, readOnlyRootFilesystem: true, capabilities: drop: ["ALL"]}
					}]
					containers: [{
						name:  "karmada-agent"
						image: "\(Registry)/karmada/karmada-agent:v\(parameter.version)"
						command: [
							"/bin/karmada-agent",
							"--karmada-kubeconfig=/etc/kubeconfig/karmada-kubeconfig",
							"--karmada-kubeconfig-namespace=\(NS)",
							"--cluster-name=\(parameter.name)",
							"--cluster-status-update-frequency=10s",
							"--leader-elect-resource-namespace=\(NS)",
							// Nothing of the member's goes to the control plane.
							"--report-secrets=None",
							// The agent renews its own certificate when a fifth of it is left, checking each minute.
							"--controllers=*,certRotation",
							"--cert-rotation-checking-interval=1m",
							"--health-probe-bind-address=0.0.0.0:10357",
							"--metrics-bind-address=:8080",
							if parameter.provider != _|_ {"--cluster-provider=\(parameter.provider)"},
							if parameter.region != _|_ {"--cluster-region=\(parameter.region)"},
							if parameter.zones != _|_ {"--cluster-zones=\(strings.Join(parameter.zones, ","))"},
							"--v=2",
						]
						livenessProbe: {httpGet: {path: "/healthz", port: 10357}, initialDelaySeconds: 15, periodSeconds: 15}
						volumeMounts: [{name: "kubeconfig", mountPath: "/etc/kubeconfig", readOnly: true}]
						resources: {requests: {cpu: "50m", memory: "64Mi"}, limits: memory: "512Mi"}
						securityContext: {allowPrivilegeEscalation: false, readOnlyRootFilesystem: true, capabilities: drop: ["ALL"]}
					}, {
						name:  "certificate-watch"
						image: parameter.runnerImage
						args: ["karmada-register", "-cluster=\(parameter.name)", "-namespace=\(NS)", "-watch-pod=$(POD_NAME)"]
						env: [{name: "POD_NAME", valueFrom: fieldRef: fieldPath: "metadata.name"}]
						resources: {requests: {cpu: "5m", memory: "16Mi"}, limits: memory: "64Mi"}
						securityContext: {runAsNonRoot: true, runAsUser: 65532, allowPrivilegeEscalation: false, readOnlyRootFilesystem: true, capabilities: drop: ["ALL"]}
					}]
					volumes: [
						{name: "kubeconfig", secret: secretName: "karmada-kubeconfig"},
						// Optional, so the pod starts on a certificate that still runs once the token has been used.
						{name: "join", secret: {secretName: parameter.joinSecret, optional: true}},
					]
				}
			}
		}
	}

	outputs: {
		"service-account": {
			apiVersion: "v1"
			kind:       "ServiceAccount"
			metadata: {name: SA, namespace: NS}
		}
		// Upstream's agent role: everything, since the agent applies whatever Works the control plane places here.
		"cluster-role": {
			apiVersion: "rbac.authorization.k8s.io/v1"
			kind:       "ClusterRole"
			metadata: name: "karmada-agent-\(parameter.name)"
			if parameter.allowedKinds == _|_ {
				rules: [
					{apiGroups: ["*"], resources: ["*"], verbs: ["*"]},
					{nonResourceURLs: ["*"], verbs: ["get"]},
				]
			}
			if parameter.allowedKinds != _|_ {
				rules: [for r in Base {r}, for k in parameter.allowedKinds {apiGroups: k.apiGroups, resources: k.resources, verbs: ["*"]}]
			}
		}
		"cluster-role-binding": {
			apiVersion: "rbac.authorization.k8s.io/v1"
			kind:       "ClusterRoleBinding"
			metadata: name: "karmada-agent-\(parameter.name)"
			roleRef: {apiGroup: "rbac.authorization.k8s.io", kind: "ClusterRole", name: "karmada-agent-\(parameter.name)"}
			subjects: [{kind: "ServiceAccount", name: SA, namespace: NS}]
		}
		// The register step and the watcher: the agent's kubeconfig Secret, and the agent's own pods to restart.
		role: {
			apiVersion: "rbac.authorization.k8s.io/v1"
			kind:       "Role"
			metadata: {name: "karmada-agent-register", namespace: NS}
			rules: [
				{apiGroups: [""], resources: ["secrets"], resourceNames: ["karmada-kubeconfig"], verbs: ["get", "patch", "update"]},
				{apiGroups: [""], resources: ["pods"], verbs: ["delete"]},
			]
		}
		"role-binding": {
			apiVersion: "rbac.authorization.k8s.io/v1"
			kind:       "RoleBinding"
			metadata: {name: "karmada-agent-register", namespace: NS}
			roleRef: {apiGroup: "rbac.authorization.k8s.io", kind: "Role", name: "karmada-agent-register"}
			subjects: [{kind: "ServiceAccount", name: SA, namespace: NS}]
		}
		// KubeVela renders, and so records, the name alone; the register step and the agent write the kubeconfig.
		kubeconfig: {
			apiVersion: "v1"
			kind:       "Secret"
			metadata: {name: "karmada-kubeconfig", namespace: NS}
			type: "Opaque"
		}
	}
}
