import (
	"crypto/sha256"
	"encoding/hex"
	"strings"
	"vela/builtin"
	"vela/kube"
)

backup: {
	type:        "workflow-step"
	alias:       "Back Up Valkey"
	description: "Backs up a Valkey now, an RDB file per shard, to a bucket in any S3-compatible store, and waits until it is stored: before an upgrade or a move, say. The store's keys come from a Secret you name. Reports the backup's name, which a new cluster component restores from."
}

template: {
	let NS = [if parameter.namespace != _|_ {parameter.namespace}, context.namespace][0]
	let Name = "\(parameter.cluster)-\(strings.SliceRunes(hex.Encode(sha256.Sum256("\(NS)/\(parameter.cluster)/\(context.stepSessionID)")), 0, 10))"

	// One backup per run of the step; its spec can't change once made.
	apply: kube.#Apply & {$params: value: {
		apiVersion: "hyperspike.io/v1"
		kind:       "ValkeyBackup"
		metadata: {name: Name, namespace: NS}
		spec: {
			valkeyName: parameter.cluster
			destination: s3: {
				bucket: parameter.bucket
				if parameter.endpoint != _|_ {endpoint: parameter.endpoint}
				if parameter.region != _|_ {region: parameter.region}
				if parameter.prefix != _|_ {prefix: parameter.prefix}
				insecure: parameter.insecure
				if parameter.credentials != _|_ {credentialsSecret: name: parameter.credentials.secret}
			}
			if parameter.serviceAccount != _|_ {serviceAccountName: parameter.serviceAccount}
		}
	}}
	_b: *apply.$returns.value | {}
	_state: [for c in *_b.status.conditions | [] if c.type == "Succeeded" {c}]
	_reason: [if len(_state) > 0 {*_state[0].reason | "Pending"}, "Pending"][0]
	_outcome: [
		if apply.$returns.err != _|_ {fail: "can't make ValkeyBackup \(NS)/\(Name): \(apply.$returns.err)"},
		if _reason == "Failed" {fail: "Backup of \(parameter.cluster) failed: \(*_state[0].message | "see kubectl -n \(NS) describe valkeybackup \(Name)")"},
		if _reason == "Completed" {done: "Backup of \(parameter.cluster) stored as ValkeyBackup \(Name) at \(*_b.status.location | "its bucket")"},
		{wait: "Backup of \(parameter.cluster): \(_reason) as ValkeyBackup \(Name)\([if len(_state) > 0 if _state[0].message != _|_ {": \(_state[0].message)"}, ""][0])"},
	][0]

	if _outcome.fail != _|_ {
		failed: builtin.#Fail & {$params: message: _outcome.fail}
	}
	wait: builtin.#ConditionalWait & {
		$params: {
			continue: _outcome.done != _|_
			if _outcome.wait != _|_ {message: _outcome.wait}
		}
	}
	if _outcome.done != _|_ {
		done: builtin.#Message & {$params: message: _outcome.done}
	}

	parameter: {
		// +usage=The Valkey to back up: a cluster component's name
		// +ui:label=Cluster
		cluster: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
		// +usage=Bucket that holds the backups. Each backup's objects are under prefix, then the namespace, then the backup's name
		// +ui:label=Bucket
		bucket: =~"^[a-z0-9][-a-z0-9.]{1,61}[a-z0-9]$"
		// +usage=The store's host, with a port if it isn't 443 (or 80 with insecure), such as seaweedfs-s3.seaweedfs:8333. Default: s3.amazonaws.com
		// +ui:label=Endpoint
		// +ui:placeholder=s3.amazonaws.com
		endpoint?: =~"^[^/\\s:]+(:[0-9]+)?$"
		// +usage=Region of the bucket, for stores that need one
		// +ui:label=Region
		region?: string
		// +usage=Put in front of every object's key
		// +ui:label=Prefix
		prefix?: string
		// +usage=Talk to the store over plain HTTP, for one inside the cluster
		// +ui:advanced
		// +ui:label=Insecure
		insecure: *false | bool
		// +usage=The Secret holding the store's keys, in the cluster's namespace, under AWS_ACCESS_KEY_ID and AWS_SECRET_ACCESS_KEY (and AWS_SESSION_TOKEN where used). Default: none, for a backup Job whose service account the store trusts
		// +ui:label=Credentials
		credentials?: {
			// +usage=Name of the Secret
			// +ui:label=Secret
			secret: =~"^[a-z0-9]([-a-z0-9.]*[a-z0-9])?$"
		}
		// +usage=Service account to run the backup Job as, for a store that trusts it, such as through an IAM role
		// +ui:advanced
		// +ui:label=Service Account
		serviceAccount?: string
		// +usage=The cluster's namespace. Default: the Application's
		// +ui:advanced
		// +ui:label=Namespace
		namespace?: string
	}
}
