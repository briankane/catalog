import (
	"encoding/yaml"
	"vela/test"
)

_fileLogs: {
	definition: "../definitions/file-logs"
	context: {name: "legacy", namespace: "shop", appName: "shop", cluster: "local"}
	workload: {apiVersion: "apps/v1", kind: "Deployment", metadata: name: "legacy", spec: template: spec: containers: [{name: "legacy", image: "legacy:1"}]}
}

"a vector-log sidecar shares the file's directory with the app and ships it to Loki": test.#TraitRender & _fileLogs & {
	parameter: path: "/var/log/app/access.log"
	expect: {
		output: spec: template: spec: {
			containers: [{
				name:  "legacy"
				image: "legacy:1"
				volumeMounts: [{name: "container-log", mountPath: "/var/log/app"}]
			}, {
				name:  "vector-log"
				image: =~"^timberio/vector:0\\.[0-9]+\\.[0-9]+-alpine@sha256:[0-9a-f]{64}$"
				args: ["--config-dir", "/etc/vector/"]
				securityContext: {runAsNonRoot: true, runAsUser: 65534, allowPrivilegeEscalation: false}
				volumeMounts: [
					{name: "container-log", mountPath: "/data/var/log/app"},
					{name: "vector-config", mountPath: "/etc/vector/"},
					{name: "vector-data", mountPath: "/vector-data-dir"},
				]
			}]
			volumes: [{name: "vector-config"}, {name: "container-log", emptyDir: {}}, {name: "vector-data", emptyDir: {}}]
		}
		outputs: config: {
			kind: "ConfigMap"
			metadata: name: "legacy-vector-config"
			data: "vector.yaml": yaml.Marshal({
				data_dir: "/vector-data-dir"
				sources: my_source_id: {type: "file", ignore_older_secs: 600, include: ["/data/var/log/app/access.log"], read_from: "beginning"}
				sinks: loki: {
					type: "loki"
					inputs: ["my_source_id"]
					endpoint:    "http://loki.o11y-system:3100"
					compression: "none"
					labels: {agent: "vector", stream: "file", forward: "sidecar", filename: "{{ file }}", pod: "{{ host }}", namespace: "shop", vector_namespace: "shop", cluster: "local"}
					encoding: codec: "json"
				}
			})
		}
	}
}

"endpoint sends to a Loki elsewhere": test.#TraitRender & _fileLogs & {
	parameter: {path: "/logs/a.log", endpoint: "http://loki.logging:3100"}
	expect: outputs: config: data: "vector.yaml": =~"endpoint: http://loki.logging:3100"
}

"refuses a relative path": test.#TraitRender & _fileLogs & {
	parameter: path: "logs/a.log"
	expect: error: =~"logs/a.log"
}

"its status names the file and where it goes": test.#ComponentStatus & {
	definition: "fixtures/deployment"
	context: {name: "legacy", namespace: "shop"}
	parameter: image: "legacy:1"
	traits: [{definition: "../definitions/file-logs", parameter: path: "/var/log/app/access.log"}]
	expect: traits: "file-logs": {
		healthy: true
		message: "Ships /var/log/app/access.log to http://loki.o11y-system:3100 from a vector-log sidecar"
	}
}
