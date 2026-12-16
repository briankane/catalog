// The preflight step, run against envtest's API server, which keeps a namespace a case made. CI's (Kubernetes 1.31) serves neither pod-certificate kind, so
// these cases hold its refusals; the k3d runs cover the clusters that serve them.
import "vela/test"

_preflight: {
	definition: "../definitions/agent-substrate-preflight"
	context: appName: "addon-agent-substrate"
	parameter: {clusters: ["local"], image: "alpine/k8s:1.35.10"}
}

#Node: {
	_name:    string
	_version: string
	out: {
		apiVersion: "v1"
		kind:       "Node"
		metadata: name: _name
		status: nodeInfo: kubeletVersion: _version
	}
}

_ns: {apiVersion: "v1", kind: "Namespace", metadata: name: "ate-system"}

// ate-setup's install: the controller with no Helm release.
#Controller: {
	_annotations: {...}
	out: {
		apiVersion: "apps/v1"
		kind:       "Deployment"
		metadata: {
			name:      "ate-controller"
			namespace: "ate-system"
			if len(_annotations) > 0 {annotations: _annotations}
		}
		spec: {
			selector: matchLabels: app: "ate-controller"
			template: {
				metadata: labels: app: "ate-controller"
				spec: containers: [{name: "controller", image: "ghcr.io/kagent-dev/substrate/atecontroller:v1.0.1"}]
			}
		}
	}
}

"refuses a cluster that serves neither pod-certificate kind, naming both and the flags for 1.35 and 1.36": test.#WorkflowStepExec & _preflight & {
	expect: {
		phase:   "failed"
		message: =~#"^cluster serves no ClusterTrustBundle API: Kubernetes 1\.37 serves certificates\.k8s\.io/v1 with no flags; on 1\.35 or 1\.36, turn on the API server's ClusterTrustBundle feature gate and --runtime-config=certificates\.k8s\.io/v1beta1=true; "#
		message: =~#"; cluster serves no PodCertificateRequest API: .* turn on the API server's PodCertificateRequest feature gate and --runtime-config=certificates\.k8s\.io/v1beta1=true"#
	}
}

"names every kubelet too old to project pod certificates, with its version": test.#WorkflowStepExec & _preflight & {
	resources: [
		(#Node & {_name: "server-0", _version: "v1.36.7+k3s1"}).out,
		(#Node & {_name: "agent-0", _version: "v1.34.2"}).out,
		(#Node & {_name: "agent-1", _version: "v1.33.9"}).out,
	]
	expect: {
		phase:   "failed"
		message: =~#"; kubelets older than 1\.35 can't project pod certificates: upgrade agent-0 \(v1\.34\.2\), agent-1 \(v1\.33\.9\)$"#
		message: !~"server-0"
	}
}

"refuses an Agent Substrate that ate-setup installed, which no Helm release owns": test.#WorkflowStepExec & _preflight & {
	resources: [_ns, (#Controller & {}).out]
	expect: {
		phase:   "failed"
		message: =~#"; Agent Substrate is already installed without Helm \(Deployment ate-system/ate-controller has no Helm release, as ate-setup installs it\), and the addon would fight it: remove it with ate-setup first, or leave that cluster out$"#
	}
}
