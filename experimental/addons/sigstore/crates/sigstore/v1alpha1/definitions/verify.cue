import (
	"crypto/sha256"
	"encoding/hex"
	"list"
	"regexp"
	"strconv"
	"strings"
	"vela/builtin"
	"vela/kube"
)

verify: {
	type:        "workflow-step"
	alias:       "Verify Signed Images"
	description: "Checks images against an image policy before anything deploys, with policy-controller's own tester in a Job in the Application's namespace: the step fails, naming the Job to read, when an image lacks a signature or attestation the policy asks for. Keyless and inline-key policies; a key in a Secret or a KMS is the webhook's alone."
	annotations: {}
	labels: {}
	attributes: {}
}

template: {
	// The tester each release publishes, with the checksums from its policy-controller_checksums.txt.
	let Tag = "v0.15.1"
	let Sums = {
		amd64: "bf9cd8d21dd17c2c1e890ee540ae19d36021d8d805db9c7754b391c405a41437"
		arm64: "619028e26b5a0643ca640ab1b406adbd120ca320298cf9731b106fc22ec120d8"
	}
	let Seconds = list.Sum([for m in regexp.FindAllSubmatch("([0-9]+)(h|m|s)", parameter.timeout, -1) {
		strconv.Atoi(m[1]) * {h: 3600, m: 60, s: 1}[m[2]]
	}])

	// One Job per run of the step: its name carries the step's session.
	let Name = "sigstore-verify-\(strings.SliceRunes(hex.Encode(sha256.Sum256("\(context.namespace)/\(parameter.policy)/\(context.stepSessionID)")), 0, 10))"

	let Script = """
		set -eu
		case "$(uname -m)" in
			x86_64) arch=amd64; sum=\(Sums.amd64) ;;
			aarch64) arch=arm64; sum=\(Sums.arm64) ;;
			*) echo "no policy-controller tester for $(uname -m)"; exit 2 ;;
		esac
		curl -fsSL "$TESTER_URL/\(Tag)/tester-linux-$arch" -o /tmp/tester
		echo "$sum  /tmp/tester" | sha256sum -c - >/dev/null || { echo "the tester downloaded from $TESTER_URL doesn't match \(Tag)'s checksum"; exit 2; }
		chmod +x /tmp/tester
		kubectl get clusterimagepolicies.v1beta1.policy.sigstore.dev "$POLICY" -o yaml >/tmp/policy.yaml
		root=$(kubectl get clusterimagepolicies.v1beta1.policy.sigstore.dev "$POLICY" -o jsonpath='{.spec.authorities[0].keyless.trustRootRef}')
		set --
		if [ -n "$root" ]; then
			kubectl get trustroots.policy.sigstore.dev "$root" -o yaml >/tmp/trustroot.yaml
			set -- -trustroot /tmp/trustroot.yaml
		fi
		failed=0
		for image in $IMAGES; do
			if /tmp/tester -policy /tmp/policy.yaml -image "$image" "$@" >/tmp/out 2>&1; then
				echo "ok: $image"
			else
				echo "refused: $image"
				cat /tmp/out
				failed=1
			fi
		done
		exit $failed
		"""

	read: kube.#Read & {$params: value: {
		apiVersion: "batch/v1"
		kind:       "Job"
		metadata: {name: Name, namespace: context.namespace}
	}}
	_found: read.$returns.err == _|_
	_st: *read.$returns.value.status | {}
	_done: [for c in *_st.conditions | [] if c.status == "True" if c.type == "Complete" || c.type == "Failed" {c.type}]
	_images: strings.Join(parameter.images, ", ")

	_start: !_found && len(parameter.images) > 0
	if _start {job: kube.#Apply & {$params: value: _job}}
	_job: {
		apiVersion: "batch/v1"
		kind:       "Job"
		metadata: {
			name:      Name
			namespace: context.namespace
			labels: "sigstore.oam.dev/verify": context.stepName
		}
		spec: {
			backoffLimit:            0
			activeDeadlineSeconds:   Seconds
			ttlSecondsAfterFinished: 3600
			template: spec: {
				restartPolicy: "Never"
				securityContext: {runAsNonRoot: true, runAsUser: 65534, seccompProfile: type: "RuntimeDefault"}
				containers: [{
					name: "verify"
					// Pinned by digest: kubectl, curl and sha256sum, as the CRDs Job's.
					image: "alpine/k8s:1.35.10@sha256:6b9b607247ab8f0d0bd2d6173a0b842b4d173c652475c9a715eec0c7ef27eac5"
					command: ["sh", "-c", Script]
					env: [
						{name: "HOME", value: "/tmp"},
						{name: "POLICY", value: parameter.policy},
						{name: "IMAGES", value: strings.Join(parameter.images, " ")},
						{name: "TESTER_URL", value: parameter.testerURL},
					]
					securityContext: {
						allowPrivilegeEscalation: false
						readOnlyRootFilesystem:   true
						capabilities: drop: ["ALL"]
					}
					volumeMounts: [{name: "tmp", mountPath: "/tmp"}]
				}]
				volumes: [{name: "tmp", emptyDir: sizeLimit: "512Mi"}]
			}
		}
	}

	_outcome: [
		if len(parameter.images) == 0 {fail: "images lists no image to check: name the images the components deploy"},
		if !_found {wait: "Checking \(_images) against image policy \(parameter.policy)"},
		if len(_done) > 0 if _done[0] == "Complete" {done: "\(_images) pass image policy \(parameter.policy)"},
		if len(_done) > 0 {fail: "\(_images): an image doesn't pass image policy \(parameter.policy), or the check couldn't run: kubectl -n \(context.namespace) logs job/\(Name)"},
		{wait: "Checking \(_images) against image policy \(parameter.policy)"},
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
		// +usage=The images to check, as the components reference them: ghcr.io/acme/api:1.4.0 or by digest
		// +ui:label=Images
		// +ui:placeholder=ghcr.io/acme/api:1.4.0
		images: [...=~"^[^\\s]+$"]
		// +usage=The image policy to check them against: the name of an image-policy component. Its images must cover them, as the check refuses an image the policy doesn't name
		// +ui:label=Image Policy
		// +ui:placeholder=platform-signed
		policy: =~"^[a-z0-9]([-.a-z0-9]*[a-z0-9])?$"
		// +usage=How long the check may take, the tester's download included. Default: 10m
		// +ui:label=Timeout
		// +ui:type=Duration
		timeout: *"10m" | =~"^([0-9]+(h|m|s))+$"
		// +usage=Where the Job downloads policy-controller's tester from, laid out as GitHub's release downloads are (v0.15.1/tester-linux-arm64 under it) and checked against that release's checksum. Default: GitHub's releases
		// +ui:label=Tester URL
		// +ui:advanced
		// +ui:placeholder=https://github.com/sigstore/policy-controller/releases/download
		testerURL: *"https://github.com/sigstore/policy-controller/releases/download" | =~"^https?://[^\\s]+[^/\\s]$"
	}
}
