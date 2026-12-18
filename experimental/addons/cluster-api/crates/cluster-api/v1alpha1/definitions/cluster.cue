import (
	"list"
	"regexp"
	"strconv"
	"strings"
)

cluster: {
	type:        "component"
	alias:       "Cluster"
	description: "A Kubernetes cluster that Cluster API makes from a ClusterClass, with its node pools, registered with KubeVela so Applications can deploy into it. Removing the component deletes the cluster and its machines."
	attributes: {
		workload: {
			definition: {
				apiVersion: "cluster.x-k8s.io/v1beta2"
				kind:       "Cluster"
			}
			type: "clusters.cluster.x-k8s.io"
		}
		status: {
			healthPolicy: #"""
				// The status sees parameters as written, without their defaults.
				$register: *parameter.register | true
				$conds: *context.output.status.conditions | []
				$available: len([for c in $conds if c.type == "Available" if c.status == "True" {c}]) > 0
				// Only the cluster Secret's labels and annotations are read: never its data.
				$m: *context.outputs["cluster-secret"].metadata | {}
				$registered: !$register || ((*$m.labels["cluster.core.oam.dev/cluster-credential-type"] | "") != "" && (*$m.annotations["cluster-api.oam.dev/registered-at"] | "") != "")
				isHealth: $available && $registered
				"""#
			customStatus: #"""
				$register: *parameter.register | true
				$ns: *parameter.namespace | "capi-clusters"
				$cluster: *parameter.cluster.name | context.name
				$o: *context.output | {}
				$s: *$o.status | {}
				$conds: *$s.conditions | []
				$available: len([for c in $conds if c.type == "Available" if c.status == "True" {c}]) > 0
				// A class or variable Cluster API can't use shows on TopologyReconciled.
				$topology: [for c in $conds if c.type == "TopologyReconciled" if c.status == "False" if c.message != _|_ if c.message != "" {c.message}]
				$cp: *$s.controlPlane | {}
				$w: *$s.workers | {}
				$counts: "control plane \(*$cp.readyReplicas | 0) of \(*$cp.desiredReplicas | *parameter.controlPlane.replicas | 1) ready, workers \(*$w.readyReplicas | 0) of \(*$w.desiredReplicas | 0)"
				$m: *context.outputs["cluster-secret"].metadata | {}
				$registered: (*$m.labels["cluster.core.oam.dev/cluster-credential-type"] | "") != "" && (*$m.annotations["cluster-api.oam.dev/registered-at"] | "") != ""
				$deleting: (*$s.phase | "") == "Deleting" || (*$o.metadata.deletionTimestamp | "") != ""
				message: [
					if $deleting {"Deleting: Cluster API is removing its machines"},
					if (*$o.spec.paused | false) {"Paused: Cluster API leaves it as it is until paused is off"},
					if !$available && len($topology) > 0 {"Provisioning: \($topology[0])"},
					if !$available {"Provisioning: \($counts)"},
					if $register && !$registered {"Waiting for registration: see kubectl -n \($ns) logs deploy/\(context.name)-kubevela-register"},
					if $register {"Ready, registered as \($cluster): \($counts)"},
					"Ready: \($counts)",
				][0]
				"""#
			details: #"""
				$o: *context.output | {}
				$s: *$o.status | {}
				$cp: *$s.controlPlane | {}
				$w: *$s.workers | {}
				$e: *$o.spec.controlPlaneEndpoint | {}
				$m: *context.outputs["cluster-secret"].metadata | {}
				phase: *$s.phase | "Pending"
				kubernetesVersion: parameter.kubernetesVersion
				class: parameter.class
				controlPlane: "\(*$cp.readyReplicas | 0)/\(*$cp.desiredReplicas | 0)"
				workers: "\(*$w.readyReplicas | 0)/\(*$w.desiredReplicas | 0)"
				endpoint: [if $e.host != _|_ {"https://\($e.host):\(*$e.port | 6443)"}, ""][0]
				registered: (*$m.annotations["cluster-api.oam.dev/registered-at"] | "") != ""
				"""#
		}
	}
}

template: {
	parameter: {
		// +usage=ClusterClass the cluster is made from, which the platform team keeps in the cluster's namespace or in classNamespace: it sets the provider, the machines and what the variables mean
		// +ui:label=ClusterClass
		// +ui:placeholder=quick-start
		class: =~"^[a-z0-9]([-a-z0-9.]*[a-z0-9])?$"
		// +usage=Namespace of the ClusterClass, where it is shared between namespaces. Default: the cluster's own
		// +ui:advanced
		// +ui:label=ClusterClass Namespace
		classNamespace?: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
		// +usage=Kubernetes version the cluster runs, as a tag such as v1.34.0: v1.33.0 or later to register it, the oldest KubeVela deploys to. Cluster API moves it one minor at a time and never back, refusing anything else in the status
		// +ui:label=Kubernetes Version
		// +ui:placeholder=v1.34.0
		kubernetesVersion: =~"^v1\\.[0-9]+\\.[0-9]+$"
		// +usage=Namespace on the hub the Cluster, its machines and Cluster API's admin kubeconfig for it are kept in. Default: capi-clusters, which the addon makes; another must exist already
		// +ui:label=Namespace
		// +ui:placeholder=capi-clusters
		namespace: *"capi-clusters" | =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
		// +usage=The control plane
		// +ui:label=Control Plane
		controlPlane: {
			// +usage=Control plane machines: 1, or 3 or 5 so etcd keeps a quorum when one goes. Default: 1
			// +ui:label=Replicas
			replicas: *1 | 3 | 5
		}
		// +usage=Node pools, each a MachineDeployment from one of the class's worker classes
		// +ui:label=Node Pools
		// +ui:rowKey=name
		workers?: [...{
			// +usage=Pool name, unique in the cluster
			// +ui:label=Name
			// +ui:placeholder=md-0
			name: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
			// +usage=The class's worker class the pool's machines are made from
			// +ui:label=Worker Class
			// +ui:placeholder=default-worker
			class: string
			// +usage=Machines in the pool. Leave it out with autoscaling, which then sets it
			// +ui:label=Replicas
			replicas?: int & >=0
			// +usage=Let the cluster autoscaler size the pool between min and max: the pool carries its node group annotations, and KubeVela leaves its replicas alone
			// +ui:label=Autoscaling
			autoscaling?: {
				// +usage=Fewest machines
				// +ui:label=Min
				min: int & >=0
				// +usage=Most machines
				// +ui:label=Max
				max: int & >=1
			}
			// +usage=Failure domain the pool's machines go in, such as a zone the class's infrastructure offers
			// +ui:label=Failure Domain
			failureDomain?: string
			// +usage=Labels on the pool's machines and nodes
			// +ui:label=Labels
			labels?: [string]: string
		}]
		// +usage=Values for the class's variables, by name, such as region or sshKeyName: the class defines them, and Cluster API checks each against its schema
		// +ui:label=Variables
		// +ui:type=YAML
		variables?: {...}
		// +usage=The cluster's networks. Default: the class's
		// +ui:advanced
		// +ui:label=Network
		network?: {
			// +usage=CIDR blocks for pods, such as 192.168.0.0/16
			// +ui:label=Pod CIDRs
			pods?: [...=~"^[0-9a-fA-F:.]+/[0-9]{1,3}$"]
			// +usage=CIDR blocks for Services, such as 10.128.0.0/12
			// +ui:label=Service CIDRs
			services?: [...=~"^[0-9a-fA-F:.]+/[0-9]{1,3}$"]
			// +usage=DNS domain for Services, such as cluster.local
			// +ui:label=Service Domain
			serviceDomain?: =~"^[a-z0-9]([-a-z0-9.]*[a-z0-9])?$"
		}
		// +usage=Stop Cluster API reconciling the cluster, for maintenance: nothing is created, changed or repaired until it is off again
		// +ui:advanced
		// +ui:label=Paused
		paused: *false | bool
		// +usage=Register the cluster with KubeVela once it is available, so Applications can deploy into it by its cluster name. KubeVela gets cluster-admin there, through a 1-hour token a pod on the hub mints with Cluster API's own kubeconfig; nothing KubeVela renders holds a credential. Needs the Application in vela-system, on the hub
		// +ui:label=Register With KubeVela
		register: *true | bool
		// +usage=How the cluster is registered
		// +ui:label=Cluster
		// +ui:showWhen=register
		cluster?: {
			// +usage=Cluster name Applications deploy to, in a topology policy's clusters. Default: the component's name. local is the hub's, and refused
			// +ui:label=Name
			name?: =~"^[a-z0-9]([-a-z0-9]{0,51}[a-z0-9])?$"
			// +usage=Labels on the cluster, so Applications can pick it with a topology policy's clusterLabelSelector
			// +ui:label=Labels
			labels?: [string]: string
			// +usage=Name shown for the cluster in vela cluster list and VelaUX
			// +ui:label=Alias
			alias?: string
		}
		// +usage=How long each token KubeVela reaches the cluster with lasts, from 10m to 24h: the pod mints the next when four fifths of it have passed, so a copy taken from the hub stops working within this. Default: 1h
		// +ui:advanced
		// +ui:label=Token Lifetime
		// +ui:type=Duration
		// +ui:showWhen=register
		tokenTTL: *"1h" | =~"^([0-9]+h)?([0-9]+m)?([0-9]+s)?$"
	}

	let NS = parameter.namespace
	let Name = context.name
	let Cluster = [if parameter.cluster != _|_ if parameter.cluster.name != _|_ {parameter.cluster.name}, Name][0]
	let Owner = "\(NS)/\(Name)"
	let Mover = "\(Name)-kubevela-register"
	// The label the ClusterResourceSet picks this cluster by, and no other.
	let Pick = {"cluster-api.oam.dev/register": Name}
	// The cluster the component renders for; a render that names none is the hub's.
	let Here = [if context.cluster != _|_ if context.cluster != "" {context.cluster}, "local"][0]
	let Workers = *parameter.workers | []

	// tokenTTL in seconds: the sum of its hours, minutes and seconds.
	_ttl: {
		let M = regexp.FindSubmatch("^(?:([0-9]+)h)?(?:([0-9]+)m)?(?:([0-9]+)s)?$", parameter.tokenTTL)
		let F = [3600, 60, 1]
		seconds: list.Sum([for i, f in F if M[i+1] != "" {strconv.Atoi(M[i+1]) * f}])
	}

	_k8s: {
		let Parts = [for p in strings.Split(strings.TrimPrefix(parameter.kubernetesVersion, "v"), ".") {strconv.Atoi(p)}]
		minor: Parts[1]
	}

	_problems: [
		if parameter.register && context.appNamespace != "vela-system" {"registering writes the cluster Secret into vela-system, which only an Application in vela-system may write: put this Application in vela-system, or set register: false"},
		if parameter.register && Here != "local" {"registering a Cluster made on \(Here) is refused: its admin kubeconfig would stay on \(Here), and registering would carry it to the hub. Make the Cluster on the hub, or set register: false"},
		if parameter.register && Cluster == "local" {"cluster.name local is the hub's own name: name the cluster something else"},
		if parameter.register && _k8s.minor < 33 {"kubernetesVersion \(parameter.kubernetesVersion) is older than v1.33.0, the oldest KubeVela deploys to: use a later one, or set register: false"},
		if context.namespace != context.appNamespace {"the component is placed with a topology policy's namespace, \(context.namespace), which would move the cluster Secret out of vela-system: leave namespace off that policy, and set the cluster's own with namespace"},
		if parameter.register && (_ttl.seconds < 600 || _ttl.seconds > 86400) {"tokenTTL \(parameter.tokenTTL) is outside 10m to 24h: a token lasts at least 10 minutes, and one that lasts longer than a day is a credential worth stealing"},
		for i, w in Workers for j, x in Workers if j > i if w.name == x.name {"workers lists the pool \(w.name) twice"},
		for w in Workers if w.autoscaling != _|_ if w.replicas != _|_ {"workers \(w.name) sets replicas and autoscaling: leave replicas out, so KubeVela doesn't undo what the autoscaler sets"},
		for w in Workers if w.autoscaling != _|_ if w.autoscaling.min > w.autoscaling.max {"workers \(w.name) autoscales from \(w.autoscaling.min) to \(w.autoscaling.max): min must not be more than max"},
	]
	errs: _problems

	output: {
		apiVersion: "cluster.x-k8s.io/v1beta2"
		kind:       "Cluster"
		metadata: {
			name:      Name
			namespace: NS
			if parameter.register {labels: Pick}
		}
		spec: {
			paused: parameter.paused
			if parameter.network != _|_ {
				clusterNetwork: {
					if parameter.network.pods != _|_ {pods: cidrBlocks: parameter.network.pods}
					if parameter.network.services != _|_ {services: cidrBlocks: parameter.network.services}
					if parameter.network.serviceDomain != _|_ {serviceDomain: parameter.network.serviceDomain}
				}
			}
			topology: {
				classRef: {
					name: parameter.class
					if parameter.classNamespace != _|_ {namespace: parameter.classNamespace}
				}
				version: parameter.kubernetesVersion
				controlPlane: replicas: parameter.controlPlane.replicas
				if len(Workers) > 0 {
					workers: machineDeployments: [for w in Workers {
						name:  w.name
						class: w.class
						if w.replicas != _|_ {replicas: w.replicas}
						if w.failureDomain != _|_ {failureDomain: w.failureDomain}
						if w.labels != _|_ || w.autoscaling != _|_ {
							metadata: {
								if w.labels != _|_ {labels: w.labels}
								if w.autoscaling != _|_ {
									annotations: {
										"cluster.x-k8s.io/cluster-api-autoscaler-node-group-min-size": "\(w.autoscaling.min)"
										"cluster.x-k8s.io/cluster-api-autoscaler-node-group-max-size": "\(w.autoscaling.max)"
									}
								}
							}
						}
					}]
				}
				if parameter.variables != _|_ {
					variables: [for k, v in parameter.variables {name: k, value: v}]
				}
			}
		}
	}

	// The mover reads Cluster API's kubeconfig for this cluster into memory, mints a token for kube-system/kubevela
	// there with it, and patches the token, the CA and the endpoint onto the cluster Secret, which only it may write.
	// It mints the next when four fifths of the last one's life have passed, and never copies the kubeconfig.
	let Kubectl = "alpine/k8s:1.35.10@sha256:6b9b607247ab8f0d0bd2d6173a0b842b4d173c652475c9a715eec0c7ef27eac5"
	let Script = #"""
		set -u
		umask 077
		last=
		say() {
			[ "$1" = "$last" ] || echo "$(date -u +%Y-%m-%dT%H:%M:%SZ) $1"
			last=$1
		}
		step() {
			if ! meta=$(kubectl get secret "$CLUSTER" -n vela-system -o json 2>/tmp/read.err); then
				say "waiting for the cluster Secret vela-system/$CLUSTER: $(head -c 200 /tmp/read.err)"
				return
			fi
			owner=$(printf '%s' "$meta" | jq -r '.metadata.annotations["cluster-api.oam.dev/owner"] // ""')
			if [ "$owner" != "$OWNER" ]; then
				say "vela-system/$CLUSTER is not this cluster's ($OWNER): left alone"
				return
			fi
			due=$(printf '%s' "$meta" | jq -r '.metadata.annotations["cluster-api.oam.dev/refresh-after"] // "0"')
			held=$(printf '%s' "$meta" | jq -r 'if (.data.token // "") == "" then "no" else "yes" end')
			now=$(date +%s)
			if [ "$held" = yes ] && [ "$now" -lt "$due" ]; then
				say "$CLUSTER is registered; the next token is due at $(date -u -d "@$due" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || echo "$due")"
				return
			fi
			if ! kubectl get secret "$SOURCE" -n "$NAMESPACE" -o jsonpath='{.data.value}' 2>/tmp/read.err | base64 -d >/tmp/admin 2>/dev/null || [ ! -s /tmp/admin ]; then
				rm -f /tmp/admin
				say "waiting for Cluster API to write $NAMESPACE/$SOURCE: $(head -c 200 /tmp/read.err)"
				return
			fi
			server=$(kubectl --kubeconfig /tmp/admin config view --raw -o jsonpath='{.clusters[0].cluster.server}')
			ca=$(kubectl --kubeconfig /tmp/admin config view --raw -o jsonpath='{.clusters[0].cluster.certificate-authority-data}')
			if ! token=$(kubectl --kubeconfig /tmp/admin create token kubevela -n kube-system --duration="$TTL" 2>/tmp/mint.err); then
				rm -f /tmp/admin
				say "can't mint a token for kube-system/kubevela on $CLUSTER yet (the ClusterResourceSet $NAMESPACE/$CRS makes it once the cluster is up): $(head -c 200 /tmp/mint.err)"
				return
			fi
			rm -f /tmp/admin
			if [ -z "$server" ] || [ -z "$ca" ] || [ -z "$token" ]; then
				say "$NAMESPACE/$SOURCE has no server or CA, or the token came back empty"
				return
			fi
			now=$(date +%s)
			printf '{"metadata":{"labels":{"cluster.core.oam.dev/cluster-credential-type":"ServiceAccountToken"},"annotations":{"cluster-api.oam.dev/registered-at":"%s","cluster-api.oam.dev/refresh-after":"%s","cluster-api.oam.dev/endpoint":"%s"}},"data":{"endpoint":"%s","ca.crt":"%s","token":"%s"}}' \
				"$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$((now + REFRESH))" "$server" "$(printf '%s' "$server" | base64 | tr -d '\n')" "$ca" "$(printf '%s' "$token" | base64 | tr -d '\n')" >/tmp/patch.json
			token=
			if kubectl patch secret "$CLUSTER" -n vela-system --type=merge --patch-file /tmp/patch.json >/dev/null 2>/tmp/patch.err; then
				last=
				say "registered $CLUSTER at $server with a token for $TTL"
			else
				say "could not patch vela-system/$CLUSTER: $(head -c 200 /tmp/patch.err)"
			fi
			rm -f /tmp/patch.json
		}
		while :; do
			step
			sleep 30
		done
		"""#

	outputs: {
		if parameter.register {
			// KubeVela renders, and so records, the name and the labels alone. The mover adds the credentials and the
			// credential type, which cluster-gateway waits for before it reads the Secret.
			"cluster-secret": {
				apiVersion: "v1"
				kind:       "Secret"
				metadata: {
					name:      Cluster
					namespace: "vela-system"
					if parameter.cluster != _|_ if parameter.cluster.labels != _|_ {labels: parameter.cluster.labels}
					annotations: {
						"cluster-api.oam.dev/owner": Owner
						if parameter.cluster != _|_ if parameter.cluster.alias != _|_ {"cluster.core.oam.dev/cluster-alias": parameter.cluster.alias}
					}
				}
				type: "Opaque"
			}
			// What the workload cluster is given once, by Cluster API with its own access: a ServiceAccount for KubeVela,
			// bound to cluster-admin. ApplyOnce never puts them back, so the cluster's owner can take them away.
			"rbac-configmap": {
				apiVersion: "v1"
				kind:       "ConfigMap"
				metadata: {name: "\(Name)-kubevela-rbac", namespace: NS}
				data: "kubevela.yaml": """
					apiVersion: v1
					kind: ServiceAccount
					metadata:
					  name: kubevela
					  namespace: kube-system
					---
					apiVersion: rbac.authorization.k8s.io/v1
					kind: ClusterRoleBinding
					metadata:
					  name: kubevela
					roleRef:
					  apiGroup: rbac.authorization.k8s.io
					  kind: ClusterRole
					  name: cluster-admin
					subjects:
					  - kind: ServiceAccount
					    name: kubevela
					    namespace: kube-system

					"""
			}
			"clusterresourceset": {
				apiVersion: "addons.cluster.x-k8s.io/v1beta2"
				kind:       "ClusterResourceSet"
				metadata: {name: "\(Name)-kubevela", namespace: NS}
				spec: {
					clusterSelector: matchLabels: Pick
					resources: [{kind: "ConfigMap", name: "\(Name)-kubevela-rbac"}]
					strategy: "ApplyOnce"
				}
			}
			"register-serviceaccount": {
				apiVersion: "v1"
				kind:       "ServiceAccount"
				metadata: {name: Mover, namespace: NS}
			}
			// The mover may read Cluster API's kubeconfig for this cluster alone, and write this cluster's Secret alone.
			// No create: RBAC can't narrow it to a name, and the Secret is always KubeVela's to make.
			"register-role-kubeconfig": {
				apiVersion: "rbac.authorization.k8s.io/v1"
				kind:       "Role"
				metadata: {name: Mover, namespace: NS}
				rules: [{apiGroups: [""], resources: ["secrets"], resourceNames: ["\(Name)-kubeconfig"], verbs: ["get"]}]
			}
			"register-rolebinding-kubeconfig": {
				apiVersion: "rbac.authorization.k8s.io/v1"
				kind:       "RoleBinding"
				metadata: {name: Mover, namespace: NS}
				roleRef: {apiGroup: "rbac.authorization.k8s.io", kind: "Role", name: Mover}
				subjects: [{kind: "ServiceAccount", name: Mover, namespace: NS}]
			}
			"register-role-cluster-secret": {
				apiVersion: "rbac.authorization.k8s.io/v1"
				kind:       "Role"
				metadata: {name: "\(Cluster)-cluster-api-register", namespace: "vela-system"}
				rules: [{apiGroups: [""], resources: ["secrets"], resourceNames: [Cluster], verbs: ["get", "patch"]}]
			}
			"register-rolebinding-cluster-secret": {
				apiVersion: "rbac.authorization.k8s.io/v1"
				kind:       "RoleBinding"
				metadata: {name: "\(Cluster)-cluster-api-register", namespace: "vela-system"}
				roleRef: {apiGroup: "rbac.authorization.k8s.io", kind: "Role", name: "\(Cluster)-cluster-api-register"}
				subjects: [{kind: "ServiceAccount", name: Mover, namespace: NS}]
			}
			"register-deployment": {
				apiVersion: "apps/v1"
				kind:       "Deployment"
				metadata: {name: Mover, namespace: NS}
				spec: {
					replicas: 1
					strategy: type: "Recreate"
					selector: matchLabels: Pick
					template: {
						metadata: labels: Pick
						spec: {
							serviceAccountName: Mover
							automountServiceAccountToken: true
							securityContext: {runAsNonRoot: true, runAsUser: 65534, seccompProfile: type: "RuntimeDefault"}
							containers: [{
								name:  "register"
								image: Kubectl
								command: ["sh", "-c", Script]
								env: [
									{name: "HOME", value: "/tmp"},
									{name: "CLUSTER", value: Cluster},
									{name: "OWNER", value: Owner},
									{name: "NAMESPACE", value: NS},
									{name: "SOURCE", value: "\(Name)-kubeconfig"},
									{name: "CRS", value: "\(Name)-kubevela"},
									{name: "TTL", value: "\(_ttl.seconds)s"},
									{name: "REFRESH", value: "\(div(_ttl.seconds*4, 5))"},
								]
								securityContext: {
									allowPrivilegeEscalation: false
									readOnlyRootFilesystem:   true
									capabilities: drop: ["ALL"]
								}
								resources: {requests: {cpu: "10m", memory: "32Mi"}, limits: memory: "128Mi"}
								volumeMounts: [{name: "tmp", mountPath: "/tmp"}]
							}]
							// The kubeconfig is only ever in memory.
							volumes: [{name: "tmp", emptyDir: medium: "Memory"}]
						}
					}
				}
			}
		}
	}
}
