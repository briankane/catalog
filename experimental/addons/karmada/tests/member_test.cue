import "vela/test"

_m: {
	definition: "karmada/v1alpha1/member"
	context: {name: "join-eu", namespace: "karmada-system", appName: "members", appNamespace: *"vela-system" | string}
	parameter: {name: *"eu-west" | string, region: "eu"}
}

"runs karmada-agent in pull mode, reporting no secrets, renewing its own certificate": test.#ComponentRender & _m & {
	expect: output: {
		apiVersion: "apps/v1"
		kind:       "Deployment"
		metadata: {name: "karmada-agent", namespace: "karmada-system"}
		spec: template: spec: {
			serviceAccountName: "karmada-agent"
			initContainers: [{
				name:  "register"
				image: "ghcr.io/kubevela/addon-migrate:latest"
				args: ["karmada-register", "-cluster=eu-west", "-namespace=karmada-system", "-join=/etc/karmada-join"] @exact()
				volumeMounts: [{name: "join", mountPath: "/etc/karmada-join", readOnly: true}]
			}] @exact()
			containers: [{
				name:  "karmada-agent"
				image: "docker.io/karmada/karmada-agent:v1.19.2"
				command: [
					"/bin/karmada-agent",
					"--karmada-kubeconfig=/etc/kubeconfig/karmada-kubeconfig",
					"--karmada-kubeconfig-namespace=karmada-system",
					"--cluster-name=eu-west",
					"--cluster-status-update-frequency=10s",
					"--leader-elect-resource-namespace=karmada-system",
					"--report-secrets=None",
					"--controllers=*,certRotation",
					"--cert-rotation-checking-interval=1m",
					"--health-probe-bind-address=0.0.0.0:10357",
					"--metrics-bind-address=:8080",
					"--cluster-region=eu",
					"--v=2",
				] @exact()
			}, {
				name: "certificate-watch"
				args: ["karmada-register", "-cluster=eu-west", "-namespace=karmada-system", "-watch-pod=$(POD_NAME)"] @exact()
			}] @exact()
			volumes: [
				{name: "kubeconfig", secret: secretName: "karmada-kubeconfig"},
				{name: "join", secret: {secretName: "karmada-join", optional: true}},
			] @exact()
		}
	}
}

"is cluster-admin on the member by default, as upstream's agent is": test.#ComponentRender & _m & {
	expect: outputs: "cluster-role": rules: [
		{apiGroups: ["*"], resources: ["*"], verbs: ["*"]},
		{nonResourceURLs: ["*"], verbs: ["get"]},
	] @exact()
}

"narrows the agent to the kinds allowed": test.#ComponentRender & _m & {
	parameter: allowedKinds: [{apiGroups: ["apps"], resources: ["deployments"]}, {apiGroups: [""], resources: ["services", "configmaps"]}]
	expect: outputs: "cluster-role": rules: [
		{apiGroups: [""], resources: ["namespaces"], verbs: ["*"]},
		{apiGroups: [""], resources: ["nodes", "pods"], verbs: ["get", "list", "watch"]},
		{apiGroups: [""], resources: ["events"], verbs: ["create", "patch", "update"]},
		{apiGroups: ["coordination.k8s.io"], resources: ["leases"], verbs: ["*"]},
		{apiGroups: ["apiextensions.k8s.io"], resources: ["customresourcedefinitions"], verbs: ["get", "list", "watch"]},
		{apiGroups: ["apps"], resources: ["deployments"], verbs: ["*"]},
		{apiGroups: [""], resources: ["services", "configmaps"], verbs: ["*"]},
	] @exact()
}

"lets the register step write the kubeconfig and restart the agent, and renders no credential": test.#ComponentRender & _m & {
	expect: outputs: {
		role: rules: [
			{apiGroups: [""], resources: ["secrets"], resourceNames: ["karmada-kubeconfig"], verbs: ["get", "patch", "update"]},
			{apiGroups: [""], resources: ["pods"], verbs: ["delete"]},
		] @exact()
		kubeconfig: {
			kind: "Secret"
			metadata: {name: "karmada-kubeconfig", namespace: "karmada-system"}
			data?:       _|_
			stringData?: _|_
		}
		"cluster-role-binding": subjects: [{kind: "ServiceAccount", name: "karmada-agent", namespace: "karmada-system"}] @exact()
	}
}

"reads its join token from the Secret named, at the server given, and records where it runs": test.#ComponentRender & _m & {
	parameter: {joinSecret: "join-eu", server: "https://karmada.example.com:5443", provider: "aws", zones: ["eu-west-1a", "eu-west-1b"]}
	expect: output: spec: template: spec: {
		initContainers: [{args: ["karmada-register", "-cluster=eu-west", "-namespace=karmada-system", "-join=/etc/karmada-join", "-server=https://karmada.example.com:5443"] @exact()}]
		containers: [{command: ["--cluster-provider=aws", "--cluster-region=eu", "--cluster-zones=eu-west-1a,eu-west-1b"] @contains()}, _]
		volumes: [_, {secret: secretName: "join-eu"}]
	}
}

"pulls the agent from a mirror, the runner from its own image": test.#ComponentRender & _m & {
	parameter: {registry: "mirror.example.com", runnerImage: "mirror.example.com/addon-migrate:karmada", version: "1.18.5"}
	expect: output: spec: template: spec: {
		initContainers: [{image: "mirror.example.com/addon-migrate:karmada"}]
		containers: [{image: "mirror.example.com/karmada/karmada-agent:v1.18.5"}, {image: "mirror.example.com/addon-migrate:karmada"}]
	}
}

"refuses joining from outside vela-system": test.#ComponentRender & _m & {
	context: appNamespace: "team-a"
	expect: error:         =~"deploy the member component from an Application in vela-system, not team-a"
}

"refuses a member name Karmada can't take": test.#ComponentRender & _m & {
	parameter: name: "EU_West"
	expect: error:   _
}

"joined once the agent runs": test.#ComponentStatus & _m & {
	observed: output: status: availableReplicas: 1
	expect: {
		healthy: true
		message: "Joined as eu-west: karmada-agent is running"
		details: {member: "eu-west", joinSecret: "karmada-system/karmada-join"} @exact()
	}
}

"joining until then, saying where the token goes": test.#ComponentStatus & _m & {
	observed: output: {}
	expect: {
		healthy: false
		message: "Joining as eu-west: waiting for karmada-agent. If its register step fails, copy a fresh join token from the hub's karmada-system/karmada-join-eu-west into Secret karmada-system/karmada-join here"
	}
}
