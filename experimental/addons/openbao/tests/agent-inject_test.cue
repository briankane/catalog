import "vela/test"

_base: {
	definition: "openbao/v1alpha1/agent-inject"
	context: {name: "shop-api", namespace: "shop"}
}

_deploy: _base & {
	workload: {apiVersion: "apps/v1", kind: "Deployment", metadata: name: "shop-api", spec: template: spec: containers: [{name: "api", image: "shop-api"}]}
}

"a secret from the namespace's own folder, as role apps": test.#TraitRender & _deploy & {
	parameter: secrets: [{name: "db", key: "db"}]
	expect: output: spec: template: metadata: {
		annotations: {
			"vault.hashicorp.com/agent-inject":           "true"
			"vault.hashicorp.com/role":                   "apps"
			"vault.hashicorp.com/auth-path":              "auth/kubernetes"
			"vault.hashicorp.com/agent-inject-secret-db": "secret/data/apps/shop/db"
		} @exact()
	}
}

"a key in a subfolder of the namespace's own": test.#TraitRender & _deploy & {
	parameter: secrets: [{name: "stripe", key: "payments/stripe"}]
	expect: output: spec: template: metadata: annotations: "vault.hashicorp.com/agent-inject-secret-stripe": "secret/data/apps/shop/payments/stripe"
}

"any path, for a role of your own, with a template": test.#TraitRender & _deploy & {
	parameter: {
		role: "shop-admin"
		secrets: [{name: "config.env", path: "kv/data/shop/config", template: "export TOKEN=x"}]
	}
	expect: output: spec: template: metadata: annotations: {
		"vault.hashicorp.com/role":                               "shop-admin"
		"vault.hashicorp.com/agent-inject-secret-config.env":   "kv/data/shop/config"
		"vault.hashicorp.com/agent-inject-template-config.env": "export TOKEN=x"
	}
}

"initOnly writes the secrets before the app starts and runs no agent beside it": test.#TraitRender & _deploy & {
	parameter: {secrets: [{name: "db", key: "db"}], initOnly: true}
	expect: output: spec: template: metadata: annotations: "vault.hashicorp.com/agent-pre-populate-only": "true"
}

"no pre-populate-only on a Deployment by default": test.#TraitRender & _deploy & {
	parameter: secrets: [{name: "db", key: "db"}]
	expect: output: spec: template: metadata: annotations: "vault.hashicorp.com/agent-pre-populate-only"?: _|_
}

"another auth path, for a second kubernetes mount": test.#TraitRender & _deploy & {
	parameter: {secrets: [{name: "db", key: "db"}], authPath: "auth/kubernetes-spoke"}
	expect: output: spec: template: metadata: annotations: "vault.hashicorp.com/auth-path": "auth/kubernetes-spoke"
}

"a Job runs no agent beside it, so it can finish": test.#TraitRender & _base & {
	workload: {apiVersion: "batch/v1", kind: "Job", metadata: name: "migrate", spec: template: spec: {restartPolicy: "Never", containers: [{name: "migrate", image: "migrate"}]}}
	parameter: secrets: [{name: "db", key: "db"}]
	expect: output: spec: template: metadata: annotations: "vault.hashicorp.com/agent-pre-populate-only": "true"
}

"a CronJob's pods, through its job template, with no agent beside them": test.#TraitRender & _base & {
	workload: {apiVersion: "batch/v1", kind: "CronJob", metadata: name: "report", spec: {schedule: "0 * * * *", jobTemplate: spec: template: spec: containers: [{name: "report", image: "report"}]}}
	parameter: secrets: [{name: "db", key: "db"}]
	expect: output: spec: {
		jobTemplate: spec: template: metadata: annotations: {
			"vault.hashicorp.com/agent-inject":           "true"
			"vault.hashicorp.com/agent-pre-populate-only": "true"
		}
		template?: _|_
	}
}

"a StatefulSet and a DaemonSet take it like a Deployment": test.#TraitRender & _base & {
	workload: {apiVersion: "apps/v1", kind: "StatefulSet", metadata: name: "db", spec: template: spec: containers: [{name: "db", image: "db"}]}
	parameter: secrets: [{name: "db", key: "db"}]
	expect: output: spec: template: metadata: annotations: "vault.hashicorp.com/agent-pre-populate-only"?: _|_
}

"refuses a secret with both key and path": test.#TraitRender & _deploy & {
	parameter: secrets: [{name: "db", key: "db", path: "secret/data/apps/shop/db"}]
	expect: error: =~"secret db has both key and path: give one"
}

"refuses a secret with neither key nor path": test.#TraitRender & _deploy & {
	parameter: secrets: [{name: "db"}]
	expect: error: =~"secret db has neither key nor path: give one"
}

"refuses a name given twice": test.#TraitRender & _deploy & {
	parameter: secrets: [{name: "db", key: "db"}, {name: "db", key: "db2"}]
	expect: error: =~"secret db is named twice"
}

"refuses no secrets": test.#TraitRender & _deploy & {
	parameter: secrets: []
	expect: error: =~"secrets"
}

"refuses a name that can't be a file name": test.#TraitRender & _deploy & {
	parameter: secrets: [{name: "../db", key: "db"}]
	expect: error: =~"name"
}

"says what it injects, names and where from, never a value": test.#ComponentStatus & {
	definition: "fixtures/deployment"
	context: {name: "shop-api", namespace: "shop"}
	parameter: image: "shop-api:1.0.0"
	traits: [{definition: "openbao/v1alpha1/agent-inject", parameter: secrets: [{name: "db", key: "db"}, {name: "stripe", path: "kv/data/stripe"}]}]
	expect: traits: "openbao-v1alpha1-agent-inject": {
		healthy: true
		message: "Injects 2 secrets into /vault/secrets as role apps"
		details: {
			role:   "apps"
			db:     "key db in the namespace's folder"
			stripe: "path kv/data/stripe"
		} @exact()
	}
}

"says one secret, and the files only once the app starts": test.#ComponentStatus & {
	definition: "fixtures/deployment"
	context: {name: "shop-api", namespace: "shop"}
	parameter: image: "shop-api:1.0.0"
	traits: [{definition: "openbao/v1alpha1/agent-inject", parameter: {role: "shop", secrets: [{name: "db", key: "db"}], initOnly: true}}]
	expect: traits: "openbao-v1alpha1-agent-inject": {healthy: true, message: "Injects 1 secret into /vault/secrets as role shop, before the app starts"}
}
