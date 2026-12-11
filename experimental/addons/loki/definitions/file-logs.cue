import (
	"encoding/yaml"
	"path"
)

"file-logs": {
	alias: "File Logs"
	attributes: {
		appliesToWorkloads: [
			"deployments.apps",
			"statefulsets.apps",
		]
		podDisruptive: true
		status: customStatus: #"""
			_path: *context.parameter.path | ""
			_endpoint: *context.parameter.endpoint | "http://loki.o11y-system:3100"
			message: "Ships \(_path) to \(_endpoint) from a vector-log sidecar"
			"""#
	}
	description: "Ships a log file the app writes, rather than its stdout, to Loki from a Vector sidecar."
	type:        "trait"
}

template: {
	_dir: path.Dir(parameter.path)

	outputs: config: {
		apiVersion: "v1"
		kind:       "ConfigMap"
		metadata: name: context.name + "-vector-config"
		data: "vector.yaml": yaml.Marshal({
			data_dir: "/vector-data-dir"
			sources: my_source_id: {
				type:              "file"
				ignore_older_secs: 600
				include: ["/data" + parameter.path]
				read_from: "beginning"
			}
			sinks: loki: {
				type: "loki"
				inputs: ["my_source_id"]
				endpoint:    parameter.endpoint
				compression: "none"
				labels: {
					agent:    "vector"
					stream:   "file"
					forward:  "sidecar"
					filename: "{{ file }}"
					// A file source's host is the pod's hostname, its name.
					pod:              "{{ host }}"
					namespace:        context.namespace
					vector_namespace: context.namespace
					cluster:          context.cluster
				}
				encoding: codec: "json"
			}
		})
	}

	patch: {
		// +patchKey=name
		spec: template: spec: volumes: [{
			name: "vector-config"
			projected: {
				defaultMode: 420
				sources: [{configMap: name: context.name + "-vector-config"}]
			}
		}, {
			name: "container-log"
			emptyDir: {}
		}, {
			name: "vector-data"
			emptyDir: {}
		}]
	}

	patch: {
		// +patchKey=name
		spec: template: spec: containers: [{
			name: "vector-log"
			// Pinned by digest: Vector 0.63.0, as the vector addon runs.
			image: "timberio/vector:0.63.0-alpine@sha256:de96ff111a4a060b655d75d0d2a3ced2e6d8c83399803b726e4800fc2a1dd343"
			args: ["--config-dir", "/etc/vector/"]
			securityContext: {
				runAsNonRoot:             true
				runAsUser:                65534
				allowPrivilegeEscalation: false
			}
			volumeMounts: [{
				mountPath: "/data" + _dir
				name:      "container-log"
			}, {
				mountPath: "/etc/vector/"
				name:      "vector-config"
			}, {
				mountPath: "/vector-data-dir"
				name:      "vector-data"
			}]
		}, {
			name: context.name
			volumeMounts: [{
				mountPath: _dir
				name:      "container-log"
			}]
		}]
	}

	parameter: {
		// +usage=Absolute path of the log file in the app's container, such as /var/log/app/access.log. Its directory becomes a volume the sidecar shares, so nothing else of the image's should live there
		// +ui:placeholder=/var/log/app/access.log
		path: =~"^/[^\\s]+$"
		// +usage=Loki to send to. Default: the loki addon's, in o11y-system
		// +ui:placeholder=http://loki.o11y-system:3100
		endpoint: *"http://loki.o11y-system:3100" | =~"^https?://[^\\s]+$"
	}
}
