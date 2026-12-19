import (
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"strconv"
	"strings"
	"vela/builtin"
	"vela/kube"
)

mirror: {
	type:        "workflow-step"
	alias:       "Mirror S3 Buckets"
	description: "Copies buckets from any S3-compatible store, such as a MinIO Tenant, to another S3 store or a bucket component's SeaweedFS bucket, with rclone in a Job, then checks the copy and reports what it carried. Both stores' keys are read from Secrets by name, so neither is ever written into the Application."
}

template: {
	let NS = context.namespace
	let JobName = "mirror-\(strings.SliceRunes(hex.Encode(sha256.Sum256("\(NS)/\(context.stepSessionID)")), 0, 10))"
	let Src = parameter.source
	// The source buckets named, or none for "*".
	_named: [if (Src.buckets & "*") == _|_ for b in Src.buckets {b}]
	let Every = (Src.buckets & "*") != _|_
	let Many = Every || len(_named) > 1
	let ToS3 = parameter.destination.s3 != _|_
	let ToBucket = parameter.destination.seaweedfs != _|_
	let DS = parameter.destination.s3

	// Steps take no errs, so a parameter they refuse fails the step.
	let Invalid = [
		if ToS3 if DS.bucket != _|_ if Many {
			"a destination bucket takes one source bucket: name that one in source.buckets, or leave destination.s3.bucket out to copy each bucket to one of the same name"
		},
		if ToBucket if Many {
			"a bucket component takes one source bucket: name that one in source.buckets"
		},
		if ToS3 if DS.prefix != _|_ if DS.bucket == _|_ {
			"destination.s3.prefix needs destination.s3.bucket"
		},
		// Onto itself: the same endpoint, and each bucket copied to itself.
		if ToS3 if DS.endpoint == Src.endpoint if DS.prefix == _|_ if DS.bucket == _|_ {
			"the source and the destination are the same buckets on \(Src.endpoint)"
		},
		if ToS3 if DS.endpoint == Src.endpoint if DS.prefix == _|_ if DS.bucket != _|_ for b in _named if b == DS.bucket {
			"the source and the destination are the same buckets on \(Src.endpoint)"
		},
	]

	// A bucket component's bucket: its name and store from the Bucket, its key's Secret from the S3Credentials beside it.
	// Neither holds the key itself.
	read: {
		if ToBucket {
			bucket: kube.#Read & {$params: value: {apiVersion: "seaweed.seaweedfs.com/v1", kind: "Bucket", metadata: {name: parameter.destination.seaweedfs.bucket, namespace: NS}}}
			key: kube.#Read & {$params: value: {apiVersion: "seaweed.seaweedfs.com/v1", kind: "S3Credentials", metadata: {name: parameter.destination.seaweedfs.bucket, namespace: NS}}}
		}
	}
	_b:        *read.bucket.$returns.value | {}
	_k:        *read.key.$returns.value | {}
	_keyReady: len([for c in *_k.status.conditions | [] if c.type == "Ready" if c.status == "True" {c}]) > 0
	_dest: [
		if ToS3 {parameter.destination.s3},
		if ToBucket if _b.spec != _|_ if _k.spec != _|_ {
			let Ref = _b.spec.seaweedRef
			endpoint:  "http://\(Ref.name)-s3.\([if Ref.namespace != _|_ {Ref.namespace}, NS][0]).svc:8333"
			pathStyle: true
			bucket:    _b.spec.name
			if parameter.destination.seaweedfs.prefix != _|_ {prefix: parameter.destination.seaweedfs.prefix}
			credentials: {secret: _k.spec.secretRef.name, accessKeyIdKey: _k.spec.secretRef.accessKeyField, secretAccessKeyKey: _k.spec.secretRef.secretKeyField}
		},
		{},
	][0]
	_target: [if _dest.bucket != _|_ if _dest.prefix != _|_ {"\(_dest.bucket)/\(strings.Trim(_dest.prefix, "/"))"}, if _dest.bucket != _|_ {_dest.bucket}, ""][0]

	// A store's rclone remote, from environment variables: its endpoint and options, never its key, which the script
	// reads from the mounted Secret as it starts.
	#Remote: {
		r: string
		s: {...}
		out: [
			{name: "RCLONE_CONFIG_\(r)_TYPE", value: "s3"},
			{name: "RCLONE_CONFIG_\(r)_PROVIDER", value: "Other"},
			{name: "RCLONE_CONFIG_\(r)_ENDPOINT", value: s.endpoint},
			{name: "RCLONE_CONFIG_\(r)_FORCE_PATH_STYLE", value: "\(s.pathStyle)"},
			if s.region != _|_ {{name: "RCLONE_CONFIG_\(r)_REGION", value: s.region}},
		]
	}
	#Volumes: {
		n: string
		s: {...}
		out: [{
			name: n
			secret: {
				secretName: s.credentials.secret
				items: [{key: s.credentials.accessKeyIdKey, path: "access-key-id"}, {key: s.credentials.secretAccessKeyKey, path: "secret-access-key"}]
				defaultMode: 288
			}
		}, if s.ca != _|_ {
			name: "\(n)-ca"
			secret: {secretName: s.ca.secret, items: [{key: s.ca.key, path: "ca.crt"}], defaultMode: 288}
		}]
	}
	let Mode = parameter.mode
	let Env = [
		{name: "HOME", value: "/tmp"},
		{name: "RCLONE_CONFIG", value: "/tmp/rclone.conf"},
		{name: "MODE", value: Mode},
		{name: "BUCKETS", value: [if Every {"*"}, strings.Join(_named, " ")][0]},
		// Each bucket into one of its own name, or all into this one.
		if _target != "" {{name: "TARGET", value: _target}},
		{name: "VERIFY", value: parameter.verify},
		{name: "TRANSFERS", value: "\(parameter.transfers)"},
		for e in (#Remote & {r: "SRC", s: Src}).out {e},
		for e in (#Remote & {r: "DST", s: _dest}).out {e},
		// The destination bucket exists, and its key may not be allowed to make one.
		if _dest.bucket != _|_ {{name: "RCLONE_CONFIG_DST_NO_CHECK_BUCKET", value: "true"}},
	]

	// rclone copies or syncs each bucket, then checks it: a copy one way, as the destination may hold more, a sync both.
	// The result, or why it stopped, is the pod's termination message, as JSON. Each store's key is read from its
	// mounted Secret into rclone's environment and masked in anything the Job says.
	let Script = #"""
		set -eu
		say() { printf '%s' "$1" | head -c 3500 >/dev/termination-log; }
		key() { cat "/secrets/$1/$2"; }
		SRC_ID=$(key source access-key-id); SRC_KEY=$(key source secret-access-key)
		DST_ID=$(key destination access-key-id); DST_KEY=$(key destination secret-access-key)
		export RCLONE_CONFIG_SRC_ACCESS_KEY_ID="$SRC_ID" RCLONE_CONFIG_SRC_SECRET_ACCESS_KEY="$SRC_KEY"
		export RCLONE_CONFIG_DST_ACCESS_KEY_ID="$DST_ID" RCLONE_CONFIG_DST_SECRET_ACCESS_KEY="$DST_KEY"
		mask() {
			awk -v a="$SRC_ID" -v b="$SRC_KEY" -v c="$DST_ID" -v d="$DST_KEY" 'BEGIN { k[1] = a; k[2] = b; k[3] = c; k[4] = d }
			{
				for (j = 1; j <= 4; j++) if (k[j] != "") while ((i = index($0, k[j])) > 0) $0 = substr($0, 1, i - 1) "***" substr($0, i + length(k[j]))
				gsub(/["\\]/, ""); printf "%s%s", sep, $0; sep = " "
			}'
		}
		# rclone's last error, as it worded it.
		why() { grep '"level":"error"' /tmp/log | tail -1 | sed -E 's/.*"msg":"(([^"\]|\.)*)".*/\1/'; }
		fail() { say "{\"error\":\"$(printf '%s' "$1" | mask | tail -c 3000)\"}"; exit 1; }
		CA=""
		for f in /secrets/source-ca/ca.crt /secrets/destination-ca/ca.crt; do
			if [ -f "$f" ]; then cat "$f" >>/tmp/ca.pem; CA="--ca-cert /tmp/ca.pem"; fi
		done
		R="rclone $CA --use-json-log --log-level INFO --stats 0 --transfers $TRANSFERS"
		if [ "$BUCKETS" = "*" ]; then
			$R lsf src: --dirs-only >/tmp/buckets 2>/tmp/log || fail "listing the source's buckets: $(why)"
			BUCKETS=$(sed 's#/$##' /tmp/buckets | tr '\n' ' ')
			[ -n "$(echo "$BUCKETS" | tr -d ' ')" ] || fail "the source has no buckets"
		fi
		nb=0; objects=0; bytes=0; copied=0; deleted=0; differences=0; first=""
		for b in $BUCKETS; do
			if [ -n "${TARGET:-}" ]; then dst="dst:$TARGET"; else dst="dst:$b"; fi
			$R "$MODE" "src:$b" "$dst" 2>/tmp/log || fail "$MODE of bucket $b: $(why)"
			copied=$((copied + $(grep -c '"msg":"Copied' /tmp/log || true)))
			deleted=$((deleted + $(grep -c '"msg":"Deleted' /tmp/log || true)))
			s=$($R size --json "src:$b" 2>/tmp/log) || fail "sizing bucket $b: $(why)"
			objects=$((objects + $(echo "$s" | sed -E 's/.*"count":([0-9]+).*/\1/')))
			bytes=$((bytes + $(echo "$s" | sed -E 's/.*"bytes":([0-9]+).*/\1/')))
			if [ "$VERIFY" != none ]; then
				: >/tmp/check
				way=""; [ "$MODE" = copy ] && way="--one-way"
				how=""; [ "$VERIFY" = content ] && how="--download"
				$R check "src:$b" "$dst" $way $how --combined /tmp/check 2>/tmp/log || true
				d=$(grep -vc '^= ' /tmp/check || true)
				if [ "$d" -gt 0 ] && [ -z "$first" ]; then first="$b/$(grep -v '^= ' /tmp/check | head -1 | cut -c3- | tr -d '"\\')"; fi
				if [ "$d" -eq 0 ] && grep -q '"level":"error"' /tmp/log && ! grep -q . /tmp/check; then fail "checking bucket $b: $(why)"; fi
				differences=$((differences + d))
			fi
			nb=$((nb + 1))
		done
		say "{\"buckets\":$nb,\"objects\":$objects,\"bytes\":$bytes,\"copied\":$copied,\"deleted\":$deleted,\"differences\":$differences,\"first\":\"$(printf '%s' "$first" | mask | head -c 500)\"}"
		[ "$differences" -eq 0 ]
		"""#

	let Unit = {s: 1, m: 60, h: 3600}
	let Seconds = strconv.Atoi(strings.TrimRight(parameter.timeout, "smh")) * Unit[strings.SliceRunes(parameter.timeout, len(parameter.timeout)-1, len(parameter.timeout))]
	_start: len(Invalid) == 0 && (ToS3 || (_keyReady && _dest.endpoint != _|_))

	// One Job per run of the step. It never talks to the API server, so it carries no token.
	run: {
		if _start {
			job: kube.#Apply & {$params: value: {
				apiVersion: "batch/v1"
				kind:       "Job"
				metadata: {name: JobName, namespace: NS, labels: "seaweedfs.oam.dev/step": "mirror"}
				spec: {
					backoffLimit:            parameter.retries
					activeDeadlineSeconds:   Seconds
					ttlSecondsAfterFinished: 86400
					template: {
						metadata: labels: "seaweedfs.oam.dev/step": "mirror"
						spec: {
							restartPolicy:                "Never"
							automountServiceAccountToken: false
							enableServiceLinks:           false
							securityContext: {runAsNonRoot: true, runAsUser: 65534, runAsGroup: 65534, fsGroup: 65534, seccompProfile: type: "RuntimeDefault"}
							containers: [{
								name: "rclone"
								// Pinned by digest: rclone 1.76.1, on Alpine for its shell.
								image: "rclone/rclone:1.76.1@sha256:62dae32d3bf7a5d665b6bdb184ae8a154f94a4ef3481de0172d9f25768166134"
								command: ["/bin/sh", "-c", Script]
								env:                      Env
								terminationMessagePolicy: "File"
								resources: [if parameter.resources != _|_ {parameter.resources}, {requests: {cpu: "100m", memory: "128Mi"}, limits: memory: "512Mi"}][0]
								securityContext: {allowPrivilegeEscalation: false, readOnlyRootFilesystem: true, capabilities: drop: ["ALL"]}
								volumeMounts: [
									{name: "tmp", mountPath: "/tmp"},
									{name: "source", mountPath: "/secrets/source", readOnly: true},
									{name: "destination", mountPath: "/secrets/destination", readOnly: true},
									if Src.ca != _|_ {{name: "source-ca", mountPath: "/secrets/source-ca", readOnly: true}},
									if _dest.ca != _|_ {{name: "destination-ca", mountPath: "/secrets/destination-ca", readOnly: true}},
								]
							}]
							volumes: [
								{name: "tmp", emptyDir: {}},
								for v in (#Volumes & {n: "source", s: Src}).out {v},
								for v in (#Volumes & {n: "destination", s: _dest}).out {v},
							]
						}
					}
				}
			}}
			// The pod's termination message, once the Job has finished.
			if len(_conds) > 0 {
				pods: kube.#List & {$params: {
					resource: {apiVersion: "v1", kind: "Pod"}
					filter: {namespace: NS, matchingLabels: "job-name": JobName}
				}}
			}
		}
	}
	_conds: [for c in *run.job.$returns.value.status.conditions | [] if c.status == "True" {c}]
	_complete: len([for c in _conds if c.type == "Complete" {c}]) > 0
	_failed: [for c in _conds if c.type == "Failed" {c}]
	// A successful pod's word first; with retries, the failed ones before it said why they stopped.
	_statuses: [for p in *run.pods.$returns.values.items | [] for c in *p.status.containerStatuses | [] if c.state.terminated.message != _|_ {c.state.terminated}]
	_said: [for t in _statuses if t.exitCode == 0 {strings.TrimSpace(t.message)}, for t in _statuses if t.exitCode != 0 {strings.TrimSpace(t.message)}, ""][0]
	_r: [if json.Valid(_said) {json.Unmarshal(_said)}, {}][0]
	_summary: [
		if _r.buckets != _|_ {
			let Verified = [
				if parameter.verify == "none" {"not verified"},
				if _r.differences == 0 {"verified, no differences"},
				"\(_r.differences) differences, the first \(_r.first)",
			][0]
			let Deleted = [if Mode == "sync" {", \(_r.deleted) deleted"}, ""][0]
			"\(_r.buckets) buckets, \(_r.objects) objects (\(_r.bytes) bytes): \(_r.copied) copied\(Deleted), \(Verified)"
		},
		if _r.error != _|_ {_r.error},
		if _said != "" {_said},
		"",
	][0]
	let What = "Mirror to \([if _dest.endpoint != _|_ {_dest.endpoint}, "its destination"][0])"

	_outcome: [
		if len(Invalid) > 0 {fail: Invalid[0]},
		if ToBucket if read.bucket.$returns.err != _|_ {fail: "can't read bucket component \(NS)/\(parameter.destination.seaweedfs.bucket): \(read.bucket.$returns.err)"},
		if ToBucket if read.key.$returns.err != _|_ if read.key.$returns.err =~ "not found" {fail: "bucket \(NS)/\(parameter.destination.seaweedfs.bucket) has no key of its own: set key on its component, or name an s3 destination with a key that may write to it"},
		if ToBucket if read.key.$returns.err != _|_ {fail: "can't read bucket \(NS)/\(parameter.destination.seaweedfs.bucket)'s key: \(read.key.$returns.err)"},
		if ToBucket if !_keyReady {wait: "Waiting for bucket \(NS)/\(parameter.destination.seaweedfs.bucket)'s key"},
		if run.job.$returns.err != _|_ {fail: "can't start Job \(NS)/\(JobName): \(run.job.$returns.err)"},
		if len(_failed) > 0 if run.pods == _|_ || run.pods.$returns == _|_ {wait: "\(What): reading Job \(JobName)'s result"},
		if len(_failed) > 0 {fail: "\(What) failed: \([if _summary != "" {_summary}, if _failed[0].message != _|_ {_failed[0].message}, "see kubectl -n \(NS) logs job/\(JobName)"][0])"},
		if !_complete {wait: "\(What): running in Job \(JobName)"},
		if run.pods == _|_ || run.pods.$returns == _|_ {wait: "\(What): reading Job \(JobName)'s result"},
		{done: "\(What): \([if _summary != "" {_summary}, "done"][0])"},
	][0]

	// A parameter refused by its schema makes every check below incomplete, so it fails the step here, with CUE's
	// error naming the field.
	if json.Marshal(parameter) == _|_ {
		invalid: builtin.#Fail & {$params: message: json.Marshal(parameter)}
	}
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

	#Key: {
		// +usage=The Secret, in the Application's namespace, holding the store's key
		// +ui:label=Secret
		// +ui:placeholder=minio-keys
		secret: =~"^[a-z0-9]([-.a-z0-9]*[a-z0-9])?$"
		// +usage=The key in the Secret holding the access key ID. Default: accessKey
		// +ui:label=Access Key ID Key
		accessKeyIdKey: *"accessKey" | =~"^[-._a-zA-Z0-9]+$"
		// +usage=The key in the Secret holding the secret access key. Default: secretKey
		// +ui:label=Secret Access Key Key
		secretAccessKeyKey: *"secretKey" | =~"^[-._a-zA-Z0-9]+$"
	}
	#CA: {
		// +usage=The Secret, in the Application's namespace, holding the CA certificate the store's TLS certificate is signed by
		// +ui:label=Secret
		secret: =~"^[a-z0-9]([-.a-z0-9]*[a-z0-9])?$"
		// +usage=The key in the Secret holding the certificate, in PEM. Default: ca.crt
		// +ui:label=Key
		key: *"ca.crt" | =~"^[-._a-zA-Z0-9]+$"
	}
	#Bucket: =~"^[a-z0-9][a-z0-9.-]{1,61}[a-z0-9]$"
	#Store: {
		// +usage=The store's S3 endpoint URL, with its scheme
		// +ui:label=Endpoint
		// +ui:placeholder=https://minio.minio-tenant.svc
		endpoint: =~"^https?://[^\\s/]+(/[^\\s]*)?$"
		// +usage=The store's region, where it checks one. Default: none, which rclone sends as us-east-1
		// +ui:label=Region
		// +ui:placeholder=us-east-1
		region?: =~"^[-a-z0-9]+$"
		// +usage=Address buckets by path (https://host/bucket) rather than by host name (https://bucket.host), as MinIO, SeaweedFS and Ceph's gateway do by default. Default: true
		// +ui:label=Path Style
		pathStyle: *true | bool
		// +usage=The store's access key, from a Secret by name: never written here, nor anywhere KubeVela records
		// +ui:label=Credentials
		credentials: #Key
		// +usage=A CA certificate to trust for the store's TLS, from a Secret by name, for a store whose certificate isn't signed by a public CA
		// +ui:advanced
		// +ui:label=CA Certificate
		ca?: #CA
	}

	parameter: {
		// +usage=The store to copy from: any S3-compatible store, such as a MinIO Tenant
		// +ui:label=Source
		source: {
			#Store
			// +usage=The buckets to copy, by name, or "*" for every bucket the key can list. Default: "*"
			// +ui:label=Buckets
			// +ui:placeholder=photos
			buckets: *"*" | [#Bucket, ...#Bucket]
		}
		// +usage=Where to copy to: any S3-compatible store, or a seaweedfs/v1alpha1/bucket component's bucket in the Application's namespace, read with that bucket's own key
		// +ui:label=Destination
		// +ui:oneOf
		destination: close({
			// +usage=Another S3-compatible store, such as Ceph's object gateway or a cloud provider's
			// +ui:label=S3 Store
			s3: {
				#Store
				// +usage=One bucket to copy into, which must exist. Default: each source bucket into a bucket of the same name, made where missing
				// +ui:label=Bucket
				bucket?: #Bucket
				// +usage=A folder in the bucket to copy into, with bucket set
				// +ui:label=Prefix
				prefix?: =~"^[^\\s]+$"
			}
		}) | close({
			// +usage=A bucket made by a seaweedfs/v1alpha1/bucket component in the Application's namespace, written with the key the operator made for it
			// +ui:label=SeaweedFS Bucket
			seaweedfs: close({
				// +usage=The bucket component's name
				// +ui:label=Bucket Component
				// +ui:placeholder=photos
				bucket: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
				// +usage=A folder in the bucket to copy into
				// +ui:label=Prefix
				prefix?: =~"^[^\\s]+$"
			})
		})
		// +usage=copy adds and updates objects at the destination and deletes nothing. sync also deletes destination objects the source doesn't have, in each bucket copied (or under the prefix): use it for the last pass of a move, once nothing else writes there. Default: copy
		// +ui:label=Mode
		// +ui:optionLabel=copy:Copy
		// +ui:optionLabel=sync:Sync (deletes extras)
		mode: *"copy" | "sync"
		// +usage=How the copy is checked afterwards: hash compares each object's size and checksum where both stores report one, content downloads both copies and compares them, none skips the check. Any difference fails the step. Default: hash
		// +ui:label=Verify
		// +ui:optionLabel=hash:Size and checksum
		// +ui:optionLabel=content:Full content
		// +ui:optionLabel=none:Don't verify
		verify: *"hash" | "content" | "none"
		// +usage=How long the Job may run, such as 6h. Default: 6h
		// +ui:advanced
		// +ui:label=Timeout
		// +ui:type=Duration
		timeout: *"6h" | =~"^[0-9]+(s|m|h)$"
		// +usage=Objects copied at once. Default: 4
		// +ui:advanced
		// +ui:label=Transfers
		transfers: *4 | int & >=1 & <=64
		// +usage=How often a failed run is tried again from the start; a copy skips what it already carried. Default: 2
		// +ui:advanced
		// +ui:label=Retries
		retries: *2 | int & >=0 & <=10
		// +usage=CPU and memory for the Job. Default: 100m and 128Mi requested, 512Mi at most
		// +ui:advanced
		// +ui:label=Resources
		resources?: {
			// +usage=What it is guaranteed
			// +ui:label=Requests
			requests?: {
				// +usage=CPU, in cores (0.5) or millicores (500m)
				// +ui:label=CPU
				// +ui:type=CPU
				cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
				// +usage=Memory, in bytes or with a suffix such as Mi or Gi
				// +ui:type=Memory
				memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
			}
			// +usage=The most it may use
			// +ui:label=Limits
			limits?: {
				// +usage=CPU, in cores (0.5) or millicores (500m)
				// +ui:label=CPU
				// +ui:type=CPU
				cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
				// +usage=Memory, in bytes or with a suffix such as Mi or Gi
				// +ui:type=Memory
				memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
			}
		}
	}
}
