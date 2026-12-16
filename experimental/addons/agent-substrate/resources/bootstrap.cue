package main

import (
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"strings"
)

// The Job that makes what Agent Substrate's charts read but don't make, in ate-system, each only when it is missing:
// the pod-certificate signer's three CA pools, the actor identity and egress CA pools, the actor JWT pool, the actor
// CA's certificate, the API server's authentication config, and for the bundled RustFS, the atelets' copy of its
// keys. Keys are made in the Job by kubectl ate from its release, and never pass through the Application. It then
// checks the database's connection Secrets are there, and waits until they are. Every chart waits for it.
_bootstrap: {
	let Name = "agent-substrate-bootstrap"
	let SA = Name

	// kubectl ate 1.0.1, whose pool formats every 1.0 chart reads.
	let Ate = {
		version: "v1.0.1"
		url: [if parameter.bootstrap != _|_ if parameter.bootstrap.kubectlAteURL != _|_ {strings.TrimSuffix(parameter.bootstrap.kubectlAteURL, "/")}, "https://github.com/kagent-dev/substrate/releases/download/\(version)"][0]
		sha256: {
			amd64: "455a3c465e9473575083cb54d5646eac0ba6f299f8e1b7e42077a3997c17afaa"
			arm64: "e3973b4fffd1a509beec322cae4bdfc63b9dc9057bcd9ce858565bb9436d5b32"
		}
	}
	let Image = [if parameter.bootstrap != _|_ if parameter.bootstrap.image != _|_ {parameter.bootstrap.image}, _toolsImage][0]

	// Its own component, so the objects placed in it are dry-run once it exists.
	namespace: {
		name: "\(Name)-namespace"
		type: "k8s-objects"
		properties: objects: [{
			apiVersion: "v1"
			kind:       "Namespace"
			metadata: name: _namespace
		}]
	}

	access: {
		name: "\(Name)-access"
		type: "k8s-objects"
		dependsOn: [namespace.name]
		properties: objects: [{
			apiVersion: "v1"
			kind:       "ServiceAccount"
			metadata: {name: SA, namespace: "vela-system"}
		}, {
			// RBAC can't narrow create to a name, so the Job may create any Secret in ate-system; it reads only those it
			// makes or checks.
			apiVersion: "rbac.authorization.k8s.io/v1"
			kind:       "Role"
			metadata: {name: SA, namespace: _namespace}
			rules: [
				{apiGroups: [""], resources: ["secrets", "configmaps"], verbs: ["create"]},
				{apiGroups: [""], resources: ["secrets"], resourceNames: _secretNames, verbs: ["get"]},
				{apiGroups: [""], resources: ["configmaps"], resourceNames: ["ate-api-authentication"], verbs: ["get"]},
			]
		}, {
			apiVersion: "rbac.authorization.k8s.io/v1"
			kind:       "RoleBinding"
			metadata: {name: SA, namespace: _namespace}
			roleRef: {apiGroup: "rbac.authorization.k8s.io", kind: "Role", name: SA}
			subjects: [{kind: "ServiceAccount", name: SA, namespace: "vela-system"}]
		}, {
			// The service account issuer, for the API server to verify Kubernetes tokens with.
			apiVersion: "rbac.authorization.k8s.io/v1"
			kind:       "ClusterRole"
			metadata: name: SA
			rules: [{nonResourceURLs: ["/.well-known/openid-configuration"], verbs: ["get"]}]
		}, {
			apiVersion: "rbac.authorization.k8s.io/v1"
			kind:       "ClusterRoleBinding"
			metadata: name: SA
			roleRef: {apiGroup: "rbac.authorization.k8s.io", kind: "ClusterRole", name: SA}
			subjects: [{kind: "ServiceAccount", name: SA, namespace: "vela-system"}]
		}]
	}

	_secretNames: [
		"service-dns-ca-pool", "pod-identity-ca-pool", "postgres-ca-pool",
		"actor-id-ca-pool", "egress-mitm-ca-pool", "actor-id-jwt-pool", "actor-id-ca-certs",
		_database.owner.secret, _database.readWrite.secret,
		if parameter.objectStore == "bundled" {"rustfs-credentials"},
		if parameter.objectStore == "s3" if parameter.s3.credentialsSecret != _|_ {parameter.s3.credentialsSecret},
	]

	let Script = """
		set -eu
		case "$(uname -m)" in
		x86_64) arch=amd64 sum="$ATE_SHA256_AMD64" ;;
		aarch64 | arm64) arch=arm64 sum="$ATE_SHA256_ARM64" ;;
		*) echo "kubectl ate has no Linux build for $(uname -m)" >&2; exit 1 ;;
		esac
		curl -fsSL "$ATE_URL/kubectl-ate-linux-$arch" -o /tmp/kubectl-ate
		if ! echo "$sum  /tmp/kubectl-ate" | sha256sum -c - >/dev/null 2>&1; then
			echo "kubectl-ate-linux-$arch from $ATE_URL doesn't match the checksum the addon pins for kubectl ate $ATE_VERSION" >&2
			exit 1
		fi
		chmod +x /tmp/kubectl-ate
		ate=/tmp/kubectl-ate
		made=""
		has() { kubectl -n "$NAMESPACE" get "$1" "$2" -o name >/dev/null 2>&1; }
		pool() {
			has secret "$1" && return 0
			"$ate" admin make-ca-pool --secret-namespace "$NAMESPACE" --name "$1" --ca-id 1 --key-type "$2" --validity 8760h >/dev/null
			made="$made $1"
		}
		pool service-dns-ca-pool ED25519
		pool pod-identity-ca-pool ED25519
		pool postgres-ca-pool ED25519
		pool actor-id-ca-pool ECDSAP256
		pool egress-mitm-ca-pool ECDSAP256
		if ! has secret actor-id-jwt-pool; then
			"$ate" admin make-jwt-pool --secret-namespace "$NAMESPACE" --name actor-id-jwt-pool --alg ES256 >/dev/null
			made="$made actor-id-jwt-pool"
		fi
		if ! has secret actor-id-ca-certs; then
			kubectl -n "$NAMESPACE" get secret actor-id-ca-pool -o jsonpath='{.data.tls\\.crt}' | base64 -d >/tmp/ca.crt
			kubectl -n "$NAMESPACE" create secret generic actor-id-ca-certs --from-file=ca.crt=/tmp/ca.crt >/dev/null
			made="$made actor-id-ca-certs"
		fi
		if ! has configmap ate-api-authentication; then
			issuer=$(kubectl get --raw /.well-known/openid-configuration 2>/dev/null | jq -r '.issuer // empty' || true)
			[ -n "$issuer" ] || issuer=https://kubernetes.default.svc
			{
				echo "jwtProviders:"
				echo "- name: kubernetes"
				echo "  issuer: $issuer"
				echo "  audiences:"
				echo "  - api.$NAMESPACE.svc"
				case "$issuer" in
				https://kubernetes.default.svc | https://kubernetes.default.svc.cluster.local)
					echo "  certificateAuthorityFile: /var/run/secrets/kubernetes.io/serviceaccount/ca.crt"
					echo "  discoveryTokenFile: /var/run/secrets/kubernetes.io/serviceaccount/token"
					;;
				esac
			} >/tmp/authentication.yaml
			kubectl -n "$NAMESPACE" create configmap ate-api-authentication --from-file=authentication.yaml=/tmp/authentication.yaml >/dev/null
			made="$made ate-api-authentication"
		fi
		# The bundled RustFS runs with the substrate chart's own development keys; the atelets read the same.
		if [ -n "$RUSTFS_CHART" ] && ! has secret rustfs-credentials; then
			helm show values "$RUSTFS_CHART" --version "$CHART_VERSION" >/tmp/values.yaml
			kubectl -n "$NAMESPACE" create secret generic rustfs-credentials \\
				--from-literal=AWS_ACCESS_KEY_ID="$(yq '.rustfs.accessKey' /tmp/values.yaml)" \\
				--from-literal=AWS_SECRET_ACCESS_KEY="$(yq '.rustfs.secretKey' /tmp/values.yaml)" >/dev/null
			rm -f /tmp/values.yaml
			made="$made rustfs-credentials"
		fi
		echo "made:${made:- nothing, all there already}"
		# The API server reads the database from these; a missing one holds every chart until it is made.
		for pair in "$OWNER_SECRET=$OWNER_KEY" "$READWRITE_SECRET=$READWRITE_KEY"; do
			secret=${pair%%=*}
			key=${pair#*=}
			until [ -n "$(kubectl -n "$NAMESPACE" get secret "$secret" -o jsonpath="{.data.$key}" 2>/dev/null)" ]; do
				echo "waiting for Secret $NAMESPACE/$secret with the key $key, the database connection string the addon's docs show how to make"
				sleep 20
			done
		done
		"""

	let Spec = {
		type: "task"
		dependsOn: [access.name]
		properties: {
			image:   Image
			restart: "OnFailure"
			cmd: ["sh", "-c", Script]
			env: [
				{name: "HOME", value: "/tmp"},
				{name: "NAMESPACE", value: _namespace},
				{name: "ATE_VERSION", value: Ate.version},
				{name: "ATE_URL", value: Ate.url},
				{name: "ATE_SHA256_AMD64", value: Ate.sha256.amd64},
				{name: "ATE_SHA256_ARM64", value: Ate.sha256.arm64},
				{name: "OWNER_SECRET", value: _database.owner.secret},
				{name: "OWNER_KEY", value: _database.owner.key},
				{name: "READWRITE_SECRET", value: _database.readWrite.secret},
				{name: "READWRITE_KEY", value: _database.readWrite.key},
				{name: "CHART_VERSION", value: parameter.version},
				{name: "RUSTFS_CHART", value: [if parameter.objectStore == "bundled" {"\(strings.TrimSuffix(_install._chart.repoURL, "/"))/substrate"}, ""][0]},
			]
		}
		traits: [{type: "service-account", properties: name: SA}, {
			type: "json-patch"
			properties: operations: [
				// A Job past its backoffLimit stays failed under the same name, so what waits on it would wait for good.
				{op: "add", path: "/spec/backoffLimit", value: 1000},
				{op: "add", path: "/spec/template/spec/securityContext", value: {runAsNonRoot: true, runAsUser: 65534, seccompProfile: type: "RuntimeDefault"}},
				{op: "add", path: "/spec/template/spec/containers/0/securityContext", value: {
					allowPrivilegeEscalation: false
					readOnlyRootFilesystem:   true
					capabilities: drop: ["ALL"]
				}},
				{op: "add", path: "/spec/template/spec/volumes", value: [{name: "tmp", emptyDir: medium: "Memory"}]},
				{op: "add", path: "/spec/template/spec/containers/0/volumeMounts", value: [{name: "tmp", mountPath: "/tmp"}]},
				{op: "add", path: "/metadata/finalizers", value: ["foregroundDeletion"]},
				if parameter.imagePullSecrets != _|_ {
					{op: "add", path: "/spec/template/spec/imagePullSecrets", value: [for n in parameter.imagePullSecrets {name: n}]}
				},
			]
		}]
	}

	// A Job's pod template can't change, so another version, mirror or database is another Job.
	job: Spec & {name: "\(Name)-\(strings.SliceRunes(hex.Encode(sha256.Sum256(json.Marshal(Spec))), 0, 10))"}

	policies: [{
		// Deleting a Job orphans its pods unless told otherwise. By kind, not name: the Job being replaced is an
		// earlier version's.
		name: "\(Name)-clean-up"
		type: "garbage-collect"
		properties: rules: [
			// Every Job, the charts' own too.
			{selector: resourceTypes: ["Job"], propagation: "cascading"},
			// ate-system holds the CA pools and keys every agent's identity rests on: disabling the addon leaves it.
			{selector: {componentNames: [namespace.name], resourceTypes: ["Namespace"]}, strategy: "never"},
			// The substrate chart's gvisor-default carries a finalizer only its controller, in the same release, removes.
			{selector: {componentNames: ["substrate"], resourceTypes: ["SandboxConfig"]}, strategy: "never"},
			if _database.kept != _|_ {{selector: _database.kept, strategy: "never"}},
		]
	}, {
		// So what a disabled addon left behind, ate-system, gvisor-default and the database, is taken on again.
		name: "\(Name)-adopt-kept"
		type: "take-over"
		properties: rules: [
			{selector: {componentNames: [namespace.name], resourceTypes: ["Namespace"]}},
			{selector: {componentNames: ["substrate"], resourceTypes: ["SandboxConfig"]}},
			if _database.kept != _|_ {{selector: _database.kept}},
		]
	}]
}
