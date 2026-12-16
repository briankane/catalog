// Checks that a cluster can run Agent Substrate before the addon installs anything there, and names what is missing.
// Shipped as a step definition, the one kind applied ahead of the addon's Application.
import (
	"crypto/sha256"
	"encoding/hex"
	"regexp"
	"strconv"
	"strings"
	"vela/builtin"
	"vela/kube"
)

"agent-substrate-preflight": {
	type: "workflow-step"
	labels: "custom.definition.oam.dev/ui-hidden": "true"
	description: "Checks that each cluster the agent-substrate addon installs on serves pod certificates and ClusterTrustBundles, that every kubelet can project them, and that no other Agent Substrate install is there."
}
template: {
	// Agent Substrate's pod-certificate signer, API server and atelet read these two kinds at v1, from Kubernetes 1.37,
	// or at v1beta1, on 1.35 and 1.36 with their feature gates on.
	let Kinds = {
		ClusterTrustBundle: {plural: "clustertrustbundles", gate: "ClusterTrustBundle"}
		PodCertificateRequest: {plural: "podcertificaterequests", gate: "PodCertificateRequest"}
	}
	let Versions = ["v1", "v1beta1"]
	let Session = [if context.stepSessionID != _|_ {context.stepSessionID}, ""][0]

	_clusters: [for c in parameter.clusters {
		name: c
		// The hub reads as no cluster.
		at: [if c == "local" {""}, c][0]
		// Named only when the addon installs anywhere but the hub.
		on: [if len(parameter.clusters) > 1 || c != "local" {" on cluster \(c)"}, ""][0]
	}]

	_read: {
		for c in _clusters {
			for k, _ in Kinds for v in Versions {
				// A kind that isn't served fails to list.
				"\(c.name)/\(k)/\(v)": kube.#List & {$params: {
					cluster: c.at
					resource: {apiVersion: "certificates.k8s.io/\(v)", kind: k}
				}}
			}
			"\(c.name)/nodes": kube.#List & {$params: {cluster: c.at, resource: {apiVersion: "v1", kind: "Node"}}}
			"\(c.name)/controller": kube.#Read & {$params: {
				cluster: c.at
				value: {apiVersion: "apps/v1", kind: "Deployment", metadata: {name: "ate-controller", namespace: "ate-system"}}
			}}
		}
	}
	_done: len([for _, r in _read if r.$returns == _|_ {r}]) == 0

	// Per cluster: the version each kind is served at ("" when neither), the nodes' kubelets and whether ate-setup's
	// install, which no Helm release owns, is there.
	_found: {
		if _done for c in _clusters {
			(c.name): {
				served: {
					for k, _ in Kinds {
						(k): [for v in Versions if _read["\(c.name)/\(k)/\(v)"].$returns.err == _|_ {v}, ""][0]
					}
				}
				let N = _read["\(c.name)/nodes"].$returns
				kubelets: [if N.err == _|_ for n in N.values.items {
					let V = n.status.nodeInfo.kubeletVersion
					let M = regexp.FindSubmatch("^v?([0-9]+)\\.([0-9]+)", V)
					node:    n.metadata.name
					version: V
					minor:   strconv.Atoi(M[1])*100 + strconv.Atoi(M[2])
				}]
				nodesErr: [if N.err != _|_ {N.err}, ""][0]
				let D = _read["\(c.name)/controller"].$returns
				let A = [if D.err == _|_ if D.value.metadata.annotations != _|_ {D.value.metadata.annotations}, {}][0]
				unmanaged: D.err == _|_ && A["meta.helm.sh/release-name"] == _|_
			}
		}
	}

	// From v1, the projection needs a 1.37 kubelet; at v1beta1, a 1.35 one with its feature gates.
	_floor: {for c in _clusters if _done {(c.name): [if _found[c.name].served.ClusterTrustBundle == "v1" && _found[c.name].served.PodCertificateRequest == "v1" {137}, 135][0]}}
	_old: {for c in _clusters if _done {(c.name): [for k in _found[c.name].kubelets if k.minor < _floor[c.name] {"\(k.node) (\(k.version))"}]}}

	_problems: [
		if _done for c in _clusters let F = _found[c.name] for p in [
			for k, s in Kinds if F.served[k] == "" {
				"cluster\(c.on) serves no \(k) API: Kubernetes 1.37 serves certificates.k8s.io/v1 with no flags; on 1.35 or 1.36, turn on the API server's \(s.gate) feature gate and --runtime-config=certificates.k8s.io/v1beta1=true"
			},
			if F.nodesErr != "" {"listing the nodes\(c.on): \(F.nodesErr)"},
			if len(_old[c.name]) > 0 {
				"kubelets\(c.on) older than 1.\(_floor[c.name]-100) can't project pod certificates\([if _floor[c.name] == 137 {" from the v1 API"}, ""][0]): upgrade \(strings.Join(_old[c.name], ", "))"
			},
			if F.unmanaged {
				"Agent Substrate is already installed\(c.on) without Helm (Deployment ate-system/ate-controller has no Helm release, as ate-setup installs it), and the addon would fight it: remove it with ate-setup first, or leave that cluster out"
			},
		] {p},
	]

	// On 1.35 and 1.36 the kubelets need the projection's feature gates too, which only their own configuration shows:
	// a Job per cluster reads it through the API server, with access that is there only while it runs.
	_gated: [if _done if len(_problems) == 0 for c in _clusters let F = _found[c.name] if F.served.ClusterTrustBundle == "v1beta1" || F.served.PodCertificateRequest == "v1beta1" {c}]
	let Name = "agent-substrate-kubelet-check"
	let Account = {apiVersion: "v1", kind: "ServiceAccount", metadata: {name: Name, namespace: "vela-system"}}
	let Role = {
		apiVersion: "rbac.authorization.k8s.io/v1"
		kind:       "ClusterRole"
		metadata: name: Name
		rules: [
			{apiGroups: [""], resources: ["nodes"], verbs: ["list"]},
			{apiGroups: [""], resources: ["nodes/proxy"], verbs: ["get"]},
		]
	}
	let Binding = {
		apiVersion: "rbac.authorization.k8s.io/v1"
		kind:       "ClusterRoleBinding"
		metadata: name: Name
		roleRef: {apiGroup: "rbac.authorization.k8s.io", kind: "ClusterRole", name: Name}
		subjects: [{kind: "ServiceAccount", name: Name, namespace: "vela-system"}]
	}
	let Job = "\(Name)-\(strings.SliceRunes(hex.Encode(sha256.Sum256(Session)), 0, 10))"

	_probe: {
		for c in _gated {
			let Me = _probe[c.name]
			(c.name): {
				job: kube.#Read & {$params: {cluster: c.at, value: {apiVersion: "batch/v1", kind: "Job", metadata: {name: Job, namespace: "vela-system"}}}}
				let J = [if Me.job.$returns != _|_ {Me.job.$returns}, {}][0]
				let Missing = [if J.err != _|_ if J.err =~ "not found" {true}, false][0]
				let S = [if J.err == _|_ if J.value != _|_ if J.value.status != _|_ {J.value.status}, {}][0]
				succeeded: [if S.succeeded != _|_ if S.succeeded > 0 {true}, false][0]
				failed: [if S.failed != _|_ if S.failed > 0 {true}, false][0]
				if Missing {
					account: kube.#Apply & {$params: {cluster: c.at, value: Account}}
					if Me.account.$returns != _|_ {
						role: kube.#Apply & {$params: {cluster: c.at, value: Role}}
					}
					if Me.role != _|_ if Me.role.$returns != _|_ {
						binding: kube.#Apply & {$params: {cluster: c.at, value: Binding}}
					}
					if Me.binding != _|_ if Me.binding.$returns != _|_ {
						run: kube.#Apply & {$params: {cluster: c.at, value: {
							apiVersion: "batch/v1"
							kind:       "Job"
							metadata: {name: Job, namespace: "vela-system"}
							spec: {
								backoffLimit:            0
								ttlSecondsAfterFinished: 3600
								template: spec: {
									serviceAccountName: Name
									restartPolicy:      "Never"
									securityContext: {runAsNonRoot: true, runAsUser: 65534, seccompProfile: type: "RuntimeDefault"}
									containers: [{
										name: "check"
										// Pinned by digest: kubectl and jq.
										image: parameter.image
										command: ["sh", "-c", """
											set -eu
											missing=""
											for node in $(kubectl get nodes -o jsonpath='{.items[*].metadata.name}'); do
												on=$(kubectl get --raw "/api/v1/nodes/$node/proxy/configz" | jq -r '.kubeletconfig.featureGates // {} | to_entries[] | select(.value == true) | .key')
												lacks=""
												for gate in ClusterTrustBundleProjection PodCertificateRequest; do
													echo "$on" | grep -qx "$gate" || lacks="$lacks $gate"
												done
												[ -z "$lacks" ] || missing="$missing, $node lacks$lacks"
											done
											if [ -n "$missing" ]; then
												echo "kubelets on Kubernetes 1.35 and 1.36 need --feature-gates=ClusterTrustBundleProjection=true,PodCertificateRequest=true to project pod certificates: ${missing#, }"
												exit 1
											fi
											"""]
										env: [{name: "HOME", value: "/tmp"}]
										terminationMessagePolicy: "FallbackToLogsOnError"
										securityContext: {allowPrivilegeEscalation: false, readOnlyRootFilesystem: true, capabilities: drop: ["ALL"]}
										volumeMounts: [{name: "tmp", mountPath: "/tmp"}]
									}]
									volumes: [{name: "tmp", emptyDir: {}}]
								}
							}
						}}}
					}
				}
				// What the Job said, from its pod's termination message.
				if Me.failed {
					pods: kube.#List & {$params: {
						cluster: c.at
						resource: {apiVersion: "v1", kind: "Pod"}
						filter: {namespace: "vela-system", matchingLabels: "batch.kubernetes.io/job-name": Job}
					}}
				}
				said: [
					if Me.pods != _|_ if Me.pods.$returns != _|_ if Me.pods.$returns.err == _|_ for p in Me.pods.$returns.values.items
					if p.status.containerStatuses != _|_ for s in p.status.containerStatuses
					if s.state.terminated != _|_ if s.state.terminated.message != _|_ {strings.TrimSpace(s.state.terminated.message)},
					"the kubelet check failed: kubectl logs -n vela-system job/\(Job)",
				][0]
				// Once it has finished, its access goes: gone once its ClusterRole reads as not found.
				if Me.succeeded || Me.failed {
					access: kube.#Read & {$params: {cluster: c.at, value: {apiVersion: Role.apiVersion, kind: Role.kind, metadata: Role.metadata}}}
				}
				let G = [if Me.access != _|_ if Me.access.$returns != _|_ {Me.access.$returns}, {}][0]
				revoked: [if G.err != _|_ if G.err =~ "not found" {true}, false][0]
				// Delete takes an object's kind and name alone.
				if G.value != _|_ if G.err == _|_ {
					unbind: kube.#Delete & {$params: {cluster: c.at, value: {apiVersion: Binding.apiVersion, kind: Binding.kind, metadata: Binding.metadata}}}
					unrole: kube.#Delete & {$params: {cluster: c.at, value: {apiVersion: Role.apiVersion, kind: Role.kind, metadata: Role.metadata}}}
					unaccount: kube.#Delete & {$params: {cluster: c.at, value: Account}}
				}
			}
		}
	}

	_probeProblems: [for c in _gated let P = _probe[c.name] if P.failed {"\(P.said)\(c.on)"}]
	_probing: [for c in _gated let P = _probe[c.name] if !P.revoked {c.name}]

	if len(_problems) > 0 {
		// Every problem at once, so one fix-and-retry covers them.
		fail: builtin.#Fail & {$params: message: strings.Join(_problems, "; ")}
	}
	if len(_problems) == 0 if len(_probeProblems) > 0 if len(_probing) == 0 {
		failKubelets: builtin.#Fail & {$params: message: _probeProblems[0]}
	}
	wait: builtin.#ConditionalWait & {$params: {
		continue: _done && len(_problems) == 0 && len(_probing) == 0 && len(_probeProblems) == 0
		if !_done {message: "reading the clusters' certificate APIs and nodes"}
		if len(_probing) > 0 {message: "checking the kubelets' feature gates on \(strings.Join(_probing, ", "))"}
	}}

	parameter: {
		// clusters are the ones the addon installs on, local for the hub.
		clusters: [...string]
		// image runs the kubelet check: kubectl and jq.
		image: string
	}
}
