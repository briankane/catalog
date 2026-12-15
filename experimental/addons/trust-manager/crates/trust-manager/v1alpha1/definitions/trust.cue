import (
	"list"
	"strings"
)

trust: {
	type:        "trait"
	description: "Mounts a trust-manager bundle into the component's containers and points SSL_CERT_FILE, or the variables named, at it, so they trust the CAs it holds. Needs the Bundle's ConfigMap in the component's namespace."
	attributes: {
		appliesToWorkloads: ["deployments.apps", "statefulsets.apps", "daemonsets.apps", "jobs.batch"]
		// A new volume and variables change the pod template, so the pods roll.
		podDisruptive: true
		// A trait's status sees only its own outputs, not the workload it patches, so it says what it set.
		status: {
			customStatus: #"""
				import "strings"

				_key: *parameter.key | "trust-bundle.pem"
				_from: [if (*parameter.from | "configMap") == "secret" {"Secret"}, "ConfigMap"][0]
				_path: strings.TrimSuffix(*parameter.mountPath | "/etc/trust-bundle", "/")
				_env: *parameter.env | ["SSL_CERT_FILE"]
				_names: [if len(_env) > 1 {strings.Join([for i, e in _env if i < len(_env)-1 {e}], ", ") + " and " + _env[len(_env)-1]}, if len(_env) == 1 {_env[0]}, ""][0]
				message: strings.Join([
					"Mounts \(_key) from \(_from) \(parameter.bundle) at \(_path)",
					if len(_env) == 1 {"\(_names) points at it"},
					if len(_env) > 1 {"\(_names) point at it"},
				], "; ")
				"""#
			details: #"""
				import "strings"

				$env: *parameter.env | ["SSL_CERT_FILE"]
				bundle: parameter.bundle
				file: "\(strings.TrimSuffix(*parameter.mountPath | "/etc/trust-bundle", "/"))/\(*parameter.key | "trust-bundle.pem")"
				if len($env) > 0 {env: strings.Join($env, ",")}
				"""#
		}
	}
}

template: {
	let Path = strings.TrimSuffix(parameter.mountPath, "/")
	let File = "\(Path)/\(parameter.key)"
	let Spec = context.output.spec.template.spec
	let Have = [for c in Spec.containers {c.name}]
	let Picked = [for n in Have if parameter.containers == _|_ || list.Contains(*parameter.containers | [], n) {n}]
	let Into = {
		// +patchKey=name
		volumeMounts: [{name: "trust-bundle", mountPath: Path, readOnly: true}]
		if len(parameter.env) > 0 {
			// +patchKey=name
			env: [for e in parameter.env {name: e, value: File}]
		}
	}

	patch: spec: template: spec: {
		// +patchKey=name
		volumes: [{
			name: "trust-bundle"
			if parameter.from == "configMap" {configMap: name: parameter.bundle}
			if parameter.from == "secret" {secret: secretName: parameter.bundle}
		}]
		// +patchKey=name
		containers: [for n in Picked {Into & {name: n}}]
		if parameter.initContainers if Spec.initContainers != _|_ {
			// +patchKey=name
			initContainers: [for c in Spec.initContainers {Into & {name: c.name}}]
		}
	}

	errs: [
		for n in *parameter.containers | [] if !list.Contains(Have, n) {
			"containers names \(n), which the workload hasn't got: it has \(strings.Join(Have, ", "))"
		},
	]

	parameter: {
		// +usage=Name of the Bundle, which is the name of the ConfigMap it writes in each namespace: the bundle component's name
		// +ui:label=Bundle
		// +ui:placeholder=org-roots
		bundle: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?(\\.[a-z0-9]([-a-z0-9]*[a-z0-9])?)*$"
		// +usage=Key the Bundle writes the PEM bundle under. Default: trust-bundle.pem, as the bundle component writes it
		// +ui:label=Key
		// +ui:placeholder=trust-bundle.pem
		key: *"trust-bundle.pem" | =~"^[-._a-zA-Z0-9]+$"
		// +usage=Whether the Bundle writes a ConfigMap, or a Secret
		// +ui:label=From
		// +ui:optionLabel=configMap:ConfigMap
		// +ui:optionLabel=secret:Secret
		from: *"configMap" | "secret"
		// +usage=Directory the bundle is mounted in, read-only. The whole directory is mounted, not one file over the image's own, so a changed bundle reaches running pods
		// +ui:label=Mount Path
		// +ui:placeholder=/etc/trust-bundle
		mountPath: *"/etc/trust-bundle" | =~"^/"
		// +usage=Variables set to the bundle file. SSL_CERT_FILE replaces the trust store of Go, and of OpenSSL in its default setup (Python's ssl, Ruby), so the Bundle needs the public roots too if the app reaches the internet; NODE_EXTRA_CA_CERTS adds to Node's; REQUESTS_CA_BUNDLE is Python requests', CURL_CA_BUNDLE curl's (curl builds that name a CA file of their own ignore SSL_CERT_FILE), GIT_SSL_CAINFO git's. Empty sets none
		// +ui:label=Environment Variables
		env: *["SSL_CERT_FILE"] | [...("SSL_CERT_FILE" | "NODE_EXTRA_CA_CERTS" | "REQUESTS_CA_BUNDLE" | "CURL_CA_BUNDLE" | "GIT_SSL_CAINFO" | =~"^[A-Za-z_][A-Za-z0-9_]*$")]
		// +usage=Containers that get it. Leave empty for every container
		// +ui:advanced
		// +ui:label=Containers
		containers?: [...string]
		// +usage=Give it to the init containers too
		// +ui:advanced
		// +ui:label=Init Containers
		initContainers: *false | bool
	}
}
