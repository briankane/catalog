import "vela/test"

_a: addon: ".."

// What 1.0.0 stored, which vela addon upgrade carries forward and can't unset.
_v1: {namespace: "rabbitmq-operator", clusters: ["local"]}

"from 1.0.0 without migration.enabled, refuses with what the upgrade must do": test.#AddonRender & _a & {
	previousVersion: "1.0.0"
	parameter:       _v1
	expect: error: =~"upgrading from rabbitmq-operator 1.x, which runs Bitnami's operator chart through Flux: the upgrade must retire that release, and pause every RabbitMQ cluster older than 4.2.4"
}

"from 1.0.1, the hotfix with bitnamilegacy images, refuses the same": test.#AddonRender & _a & {
	previousVersion: "1.0.1"
	parameter:       _v1
	expect: error: =~"Set migration.enabled=true"
}

"from 1.0.0 with migration.enabled, the guards run, then the 1.x entries, the deploy and the check": test.#AddonRender & _a & {
	previousVersion: "1.0.0"
	parameter: _v1 & {migration: enabled: true}
	expect: application: spec: workflow: steps: [
		{name: "guard"},
		{name: "guard-clean-up"},
		{name: "migrate-record", type: "rabbitmq-operator-install-check", properties: {check: "record", record: "rabbitmq-operator-migrate", policies: ["deploy-rabbitmq-operator"]}},
		{name: "migrate-pre", type: "deploy", properties: policies: ["deploy-rabbitmq-operator", "rabbitmq-operator-migrate-pre"]},
		{name: "deploy", type: "deploy", properties: policies: ["deploy-rabbitmq-operator", "rabbitmq-operator-install"]},
		{name: "migrate-post", type: "deploy"},
		{name: "verify"},
		{name: "verify-clean-up"},
		{name: "crate-rabbitmq-operator"},
	] @exact()
}

"from 1.0.0, the pre phase runs at 2.23.3 with every 1.x migration on by default": test.#AddonRender & _a & {
	previousVersion: "1.0.0"
	parameter: _v1 & {migration: enabled: true}
	expect: application: spec: components: [{
		name: =~"^migrate-pre-[0-9a-f]{10}$"
		properties: cmd: ["/migrate", "-addon", "rabbitmq-operator", "-phase", "pre", "-target", "2.23.3", "-params", #"{"enabled":true,"legacy-images":true,"pause-legacy":true,"retire-1x":true}"#, "-context", #"{"namespace":"rabbitmq-system","installWith":"vela","record":{"name":"rabbitmq-operator-migrate","namespace":"vela-system"}}"#] @exact()
	}] @contains()
}

"from 1.0.0, pause-legacy and legacy-images can be turned off": test.#AddonRender & _a & {
	previousVersion: "1.0.0"
	parameter: _v1 & {migration: {enabled: true, "pause-legacy": false, "legacy-images": false}}
	expect: application: spec: components: [{
		name: =~"^migrate-pre-"
		properties: cmd: [_, _, _, _, _, _, _, "-params", #"{"enabled":true,"legacy-images":false,"pause-legacy":false,"retire-1x":true}"#, _, _] @exact()
	}] @contains()
}

"from 1.0.0 with installOperator=false there is nothing to retire: the policies alone, no runner": test.#AddonRender & _a & {
	previousVersion: "1.0.0"
	parameter: _v1 & {installOperator: false}
	expect: {
		components: "rabbitmq-operator-migrate"?:        _|_
		components: "rabbitmq-operator-migrate-access"?: _|_
		application: spec: components: [{name: "rabbitmq-policies"}, {name: "crate-rabbitmq-operator"}] @exact()
	}
}

"a 2.0.x patch runs no runner and keeps no record": test.#AddonRender & _a & {
	previousVersion: "2.0.0"
	expect: {
		components: "rabbitmq-operator-migrate"?:        _|_
		components: "rabbitmq-operator-migrate-access"?: _|_
		application: spec: workflow: steps: [{name: "guard"}, {name: "guard-clean-up"}, {name: "deploy"}, {name: "verify"}, {name: "verify-clean-up"}, {name: "crate-rabbitmq-operator"}] @exact()
	}
}

"1.0.0's parameters are accepted: namespace is ignored, clusters keeps its meaning": test.#AddonRender & _a & {
	previousVersion: "1.0.0"
	parameter: {namespace: "brokers", clusters: ["local", "spoke-1"], migration: enabled: true}
	expect: application: spec: policies: [{type: "topology", name: "deploy-rabbitmq-operator", properties: clusters: ["local", "spoke-1"] @exact()}] @contains()
}
