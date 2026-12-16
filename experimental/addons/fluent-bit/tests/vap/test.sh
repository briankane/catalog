#!/usr/bin/env bash
# Checks the addon's ValidatingAdmissionPolicy (resources/tenancy.cue) against a real API server: every object under
# refused/ is denied with the message its first line names (# want: <regex>), every object under admitted/ is let in.
# The API server and etcd come from envtest's binaries; the Fluent Bit CRDs from the operator's tag, cached.
#
#   tests/vap/test.sh                  run every case
#   tests/vap/test.sh --mutate         also drop each validation in turn and require a refused case to get through
#   tests/vap/test.sh -v               name each case as it passes
#
# Needs cue and kubectl (or envtest's), and envtest's kube-apiserver and etcd in KUBEBUILDER_ASSETS or the default
# location. Exit codes: 0 every case as expected, 1 a case not, 2 setup failed.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
addon=$(cd "$here/../.." && pwd)
mutate=0
verbose=0
for a in "$@"; do
	case "$a" in
	--mutate) mutate=1 ;;
	-v) verbose=1 ;;
	*) sed -n '2,12p' "$0" | sed 's/^# \{0,1\}//'; exit 2 ;;
	esac
done

assets=${KUBEBUILDER_ASSETS:-}
if [ -z "$assets" ]; then
	for v in 1.37.0 1.33.0 1.31.0; do
		d="$HOME/Library/Application Support/io.kubebuilder.envtest/k8s/$v-darwin-arm64"
		[ -x "$d/kube-apiserver" ] && assets=$d && break
	done
fi
[ -x "${assets:-}/kube-apiserver" ] || { echo "no envtest kube-apiserver: set KUBEBUILDER_ASSETS (setup-envtest use 1.33)" >&2; exit 2; }
command -v cue >/dev/null || { echo "cue not on PATH" >&2; exit 2; }
kubectl=$(command -v kubectl || echo "$assets/kubectl")

tag=${OPERATOR_TAG:-v3.12.0}
cache=${FLUENT_CRDS_CACHE:-${TMPDIR:-/tmp}/fluent-bit-vap-crds-$tag}
mkdir -p "$cache"
for p in filters fluentbitconfigs outputs parsers multilineparsers fluentbits collectors; do
	f="$cache/$p.yaml"
	[ -s "$f" ] || curl -fsSL "https://raw.githubusercontent.com/fluent/fluent-operator/$tag/charts/fluent-operator/crds/fluentbit.fluent.io_$p.yaml" -o "$f" ||
		{ echo "can't download the $p CRD for $tag" >&2; exit 2; }
done

work=$(mktemp -d)
pids=()
cleanup() {
	# The API server waits on etcd to shut down, so both go at once and for good.
	for p in "${pids[@]:-}"; do [ -n "$p" ] && kill -9 "$p" 2>/dev/null || true; done
	rm -rf "$work"
}
trap cleanup EXIT

free_port() { python3 -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1]); s.close()'; }
ep=$(free_port)
pp=$(free_port)
ap=$(free_port)
"$assets/etcd" --data-dir "$work/etcd" --listen-client-urls "http://127.0.0.1:$ep" --advertise-client-urls "http://127.0.0.1:$ep" \
	--listen-peer-urls "http://127.0.0.1:$pp" >"$work/etcd.log" 2>&1 &
pids+=($!)
disown $!
openssl genrsa -out "$work/sa.key" 2048 2>/dev/null
echo "vap-test-token,admin,admin,system:masters" >"$work/tokens.csv"
"$assets/kube-apiserver" --etcd-servers "http://127.0.0.1:$ep" --secure-port "$ap" --bind-address 127.0.0.1 \
	--cert-dir "$work/certs" --service-account-issuer https://kubernetes.default.svc \
	--service-account-key-file "$work/sa.key" --service-account-signing-key-file "$work/sa.key" \
	--token-auth-file "$work/tokens.csv" --authorization-mode RBAC --service-cluster-ip-range 10.0.0.0/24 \
	--disable-admission-plugins ServiceAccount >"$work/apiserver.log" 2>&1 &
pids+=($!)
disown $!
export KUBECONFIG="$work/kubeconfig"
"$kubectl" config set-cluster vap --server "https://127.0.0.1:$ap" --insecure-skip-tls-verify=true >/dev/null
"$kubectl" config set-credentials admin --token vap-test-token >/dev/null
"$kubectl" config set-context vap --cluster vap --user admin >/dev/null
"$kubectl" config use-context vap >/dev/null
for _ in $(seq 1 60); do "$kubectl" get --raw /readyz >/dev/null 2>&1 && break; sleep 1; done
"$kubectl" get --raw /readyz >/dev/null 2>&1 || { echo "API server didn't start:" >&2; tail -5 "$work/apiserver.log" >&2; exit 2; }

"$kubectl" apply --server-side -f "$cache" >/dev/null
"$kubectl" wait --for condition=Established crd --all --timeout 60s >/dev/null
for ns in fluent team-a; do "$kubectl" create namespace "$ns" >/dev/null; done

# The policy as the addon renders it.
render() {
	cp "$addon/resources/tenancy.cue" "$work/tenancy.cue"
	printf '\nout: _tenancy\n' >>"$work/tenancy.cue"
	cue export "$work/tenancy.cue" -e out --out yaml >"$work/policy.yaml.list"
	python3 - "$work/policy.yaml.list" "$work/policy.yaml" "${1:-}" <<'PY'
import sys, yaml
objs = yaml.safe_load(open(sys.argv[1]))
drop = sys.argv[3]
if drop != "":
    del objs[0]["spec"]["validations"][int(drop)]
open(sys.argv[2], "w").write(yaml.safe_dump_all(objs))
PY
}

apply_policy() {
	render "${1:-}"
	"$kubectl" apply -f "$work/policy.yaml" >/dev/null
	# The policy reaches admission a moment after it's stored: wait until a refused case is refused.
	for _ in $(seq 1 30); do
		if ! "$kubectl" apply --dry-run=server -n team-a -f "$here/refused/fluentbit.yaml" >/dev/null 2>&1 || [ -n "${1:-}" ]; then
			return 0
		fi
		sleep 1
	done
	echo "the policy never took effect" >&2
	exit 2
}

# run_cases prints one line per case not as expected, and returns how many.
run_cases() {
	local bad=0 f want out
	for f in "$here"/refused/*.yaml; do
		want=$(sed -n '1s/^# want: //p' "$f")
		if out=$("$kubectl" apply --dry-run=server -n team-a -f "$f" 2>&1); then
			echo "admitted, should be refused: refused/$(basename "$f")"
			bad=$((bad + 1))
		elif ! grep -Eq -- "$want" <<<"$out"; then
			echo "refused for the wrong reason: refused/$(basename "$f"): $out"
			bad=$((bad + 1))
		elif [ "$verbose" = 1 ]; then
			echo "ok refused/$(basename "$f")"
		fi
	done
	for f in "$here"/admitted/*.yaml; do
		if ! out=$("$kubectl" apply --dry-run=server -n team-a -f "$f" 2>&1); then
			echo "refused, should be admitted: admitted/$(basename "$f"): $out"
			bad=$((bad + 1))
		elif [ "$verbose" = 1 ]; then
			echo "ok admitted/$(basename "$f")"
		fi
	done
	# Nothing is refused in the addon's own namespace.
	if ! out=$("$kubectl" apply --dry-run=server -n fluent -f "$here/refused/matchregex-output.yaml" 2>&1); then
		echo "refused in the fluent namespace: $out"
		bad=$((bad + 1))
	fi
	return "$bad"
}

apply_policy
failed=0
run_cases || failed=$?
n=$(ls "$here"/refused/*.yaml "$here"/admitted/*.yaml | wc -l | tr -d ' ')
echo "vap: $((n + 1 - failed)) of $((n + 1)) cases as expected"

if [ "$mutate" = 1 ]; then
	count=$(python3 -c 'import sys,yaml; print(len(yaml.safe_load(open(sys.argv[1]))[0]["spec"]["validations"]))' "$work/policy.yaml.list")
	survived=0
	for i in $(seq 0 $((count - 1))); do
		apply_policy "$i"
		sleep 2
		if run_cases >/dev/null; then
			echo "mutation survived: validation $i dropped and every case still as expected"
			survived=$((survived + 1))
		fi
	done
	apply_policy
	echo "mutations: $((count - survived)) of $count validations caught when dropped"
	[ "$survived" = 0 ] || failed=$((failed + survived))
fi
[ "$failed" = 0 ]
