import (
	"list"
	"strings"
)

"workload-api": {
	type:        "trait"
	alias:       "SPIFFE Workload API"
	description: "Mounts the SPIFFE Workload API into the component's pods through the SPIFFE CSI driver, points SPIFFE_ENDPOINT_SOCKET at it, and marks the pods for an identity: spiffe://trust-domain/ns/namespace/sa/serviceaccount by default, or a named one a spiffe-id component gives."
	attributes: {
		appliesToWorkloads: ["deployments.apps", "statefulsets.apps", "daemonsets.apps", "jobs.batch", "cronjobs.batch"]
		// The volume and the label are on the pod template, so pods restart to take them.
		podDisruptive: true
		// A trait's status sees only its own outputs, not the pods it patches, so whether an SVID was issued shows in
		// the pods themselves: a workload that waits for one stays unready until the agent hands it over.
		status: {
			customStatus: #"""
				_path: *parameter.mountPath | "/spiffe-workload-api"
				message: [
					if parameter.identity != _|_ {"Workload API at \(_path); identity \(parameter.identity) where a spiffe-id component names it, else the one for the pod's namespace and ServiceAccount"},
					"Workload API at \(_path); identity for the pod's namespace and ServiceAccount",
				][0]
				"""#
			details: #"""
				socket: "unix://\(*parameter.mountPath | "/spiffe-workload-api")/spire-agent.sock"
				if parameter.identity != _|_ {identity: parameter.identity}
				"""#
		}
	}
}

template: {
	// The pod template, where each workload kind keeps it.
	let Cron = context.output.kind == "CronJob"
	let Spec = [if Cron {context.output.spec.jobTemplate.spec.template.spec}, context.output.spec.template.spec][0]
	let All = [for c in Spec.containers {c.name}]
	let Names = [if parameter.containers != _|_ {parameter.containers}, All][0]
	let Socket = "unix://\(parameter.mountPath)/spire-agent.sock"

	_pod: {
		metadata: labels: {
			"spire.oam.dev/workload-api": "true"
			if parameter.identity != _|_ {"spire.oam.dev/identity": parameter.identity}
		}
		spec: {
			// +patchKey=name
			volumes: [{name: "spiffe-workload-api", csi: {driver: "csi.spiffe.io", readOnly: true}}]
			// +patchKey=name
			containers: [for n in Names {
				name: n
				// +patchKey=name
				env: [{name: "SPIFFE_ENDPOINT_SOCKET", value: Socket}]
				// +patchKey=name
				volumeMounts: [{name: "spiffe-workload-api", mountPath: parameter.mountPath, readOnly: true}]
			}]
		}
	}
	patch: {
		if Cron {spec: jobTemplate: spec: template: _pod}
		if !Cron {spec: template: _pod}
	}

	errs: [for n in Names if !list.Contains(All, n) {
		"containers names \(n), which the workload doesn't have: it has \(strings.Join(All, ", "))"
	}]

	parameter: {
		// +usage=Where the Workload API's socket directory is mounted in each container, as SPIFFE_ENDPOINT_SOCKET then names it. Default: /spiffe-workload-api
		// +ui:label=Mount Path
		// +ui:placeholder=/spiffe-workload-api
		mountPath: *"/spiffe-workload-api" | =~"^/[-._a-zA-Z0-9/]*[-._a-zA-Z0-9]$"
		// +usage=The containers to mount it in. Default: every container
		// +ui:label=Containers
		containers?: [...=~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"]
		// +usage=A name for the pods' identity, which a spiffe-id component's identity selects to give them a SPIFFE ID of its own. Without one, or with no spiffe-id component for it, the pods get spiffe://trust-domain/ns/namespace/sa/serviceaccount
		// +ui:label=Identity
		// +ui:placeholder=payments-api
		identity?: =~"^[a-z0-9]([-a-z0-9.]*[a-z0-9])?$" & =~"^.{1,63}$"
	}
}
