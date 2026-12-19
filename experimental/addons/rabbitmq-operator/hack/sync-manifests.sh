#!/usr/bin/env bash
# Generates resources/operator.cue: RabbitMQ's cluster-operator and messaging-topology-operator objects for each
# version pair the addon carries, from each project's release manifest (cluster-operator.yml,
# messaging-topology-operator-with-certmanager.yaml), byte for byte but for what the addon replaces, and the names of
# their 14 CRDs, which the CRDs Job applies from the same files.
# Read by nothing at enable: run it when a version is added, then run the addon's tests.
#
#   hack/sync-manifests.sh            regenerate
#   hack/sync-manifests.sh --check    change nothing; exit 1 if resources/operator.cue is out of step
#
# Left out of what upstream ships: the Namespace (the addon makes rabbitmq-system with its own labels), the CRDs (the
# CRDs Job applies them), both operators' ClusterRoleBindings to their manager roles (the addon binds those roles in
# each namespace it watches, or cluster-wide for ["*"]), cluster-operator's service-binding ClusterRole (for a service
# binding controller the addon doesn't install) and its metrics-certs Certificate (no pod mounts it, and its DNS names
# are an unreplaced kustomize placeholder).
#
# The pairs are VERSIONS below, each cluster-operator release with the topology operator it ships beside. Downloads
# from GitHub, or from RELEASES_URL (a base holding <repo>/releases/download/v<version>/<file>) where set.
# Needs curl and python3 with PyYAML.
# Exit codes: 0 in step (or generated), 1 out of step under --check, 2 usage, a missing tool or a failed download.
set -euo pipefail

# cluster-operator version:messaging-topology-operator version, newest first.
VERSIONS="2.23.3:1.20.6"

check=0
for arg in "$@"; do
	case "$arg" in
	--check) check=1 ;;
	-h | --help)
		sed -n '2,20p' "$0" | sed 's/^# \{0,1\}//'
		exit 0
		;;
	*)
		echo "unknown argument: $arg" >&2
		exit 2
		;;
	esac
done

for t in curl python3; do
	command -v "$t" >/dev/null 2>&1 || {
		echo "$t not found" >&2
		exit 2
	}
done
if ! python3 -c 'import yaml' 2>/dev/null; then
	echo "python3 cannot import yaml: pip install pyyaml" >&2
	exit 2
fi

addon=$(cd "$(dirname "$0")/.." && pwd)
base=${RELEASES_URL:-https://github.com/rabbitmq}
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

for pair in $VERSIONS; do
	co=${pair%%:*}
	mto=${pair#*:}
	mkdir -p "$tmp/$co"
	if ! curl -fsSL "$base/cluster-operator/releases/download/v$co/cluster-operator.yml" -o "$tmp/$co/co.yaml"; then
		echo "can't download cluster-operator $co's cluster-operator.yml from $base" >&2
		exit 2
	fi
	if ! curl -fsSL "$base/messaging-topology-operator/releases/download/v$mto/messaging-topology-operator-with-certmanager.yaml" -o "$tmp/$co/mto.yaml"; then
		echo "can't download messaging-topology-operator $mto's manifest from $base" >&2
		exit 2
	fi
done

python3 -B - "$tmp" "$VERSIONS" >"$tmp/operator.cue" <<'PY'
import hashlib, json, os, sys, yaml

tmp, versions = sys.argv[1], sys.argv[2].split()

def docs(path):
    return [d for d in yaml.safe_load_all(open(path)) if d]

def strip(o):
    o = dict(o)
    o["metadata"] = {k: v for k, v in o["metadata"].items() if k != "namespace"}
    return o

def split(path, manager, binding, drop):
    objs = docs(path)
    crds = sorted(o["metadata"]["name"] for o in objs if o["kind"] == "CustomResourceDefinition")
    deps = [o for o in objs if o["kind"] == "Deployment"]
    if len(deps) != 1:
        sys.exit("%s: want one Deployment, found %d" % (path, len(deps)))
    roles = [o for o in objs if o["kind"] == "ClusterRole" and o["metadata"]["name"] == manager]
    if len(roles) != 1:
        sys.exit("%s: want one ClusterRole %s, found %d" % (path, manager, len(roles)))
    if not [o for o in objs if o["kind"] == "ClusterRoleBinding" and o["metadata"]["name"] == binding]:
        sys.exit("%s: no ClusterRoleBinding %s to replace" % (path, binding))
    for kind, name in drop:
        if not [o for o in objs if o["kind"] == kind and o["metadata"]["name"] == name]:
            sys.exit("%s: no %s %s to leave out" % (path, kind, name))
    skip = {("ClusterRoleBinding", binding), ("ClusterRole", manager)} | set(drop)
    kept = [strip(o) for o in objs
            if o["kind"] not in ("Namespace", "CustomResourceDefinition", "Deployment")
            and (o["kind"], o["metadata"]["name"]) not in skip]
    return {
        "image": deps[0]["spec"]["template"]["spec"]["containers"][0]["image"],
        "crds": crds,
        "managerRole": strip(roles[0]),
        "deployment": strip(deps[0]),
        "objects": kept,
    }

out = {}
for pair in versions:
    co, mto = pair.split(":")
    d = os.path.join(tmp, co)
    sha = hashlib.sha256()
    for f in ["co.yaml", "mto.yaml"]:
        sha.update(open(os.path.join(d, f), "rb").read())
    c = split(os.path.join(d, "co.yaml"), "rabbitmq-cluster-operator-role", "rabbitmq-cluster-operator-rolebinding",
              [("ClusterRole", "rabbitmq-cluster-service-binding-role"), ("Certificate", "metrics-certs")])
    t = split(os.path.join(d, "mto.yaml"), "messaging-topology-manager-role", "messaging-topology-manager-rolebinding", [])
    if len(c["crds"]) + len(t["crds"]) != 14:
        sys.exit("%s: want 14 CRDs across both operators, found %d" % (co, len(c["crds"]) + len(t["crds"])))
    out[co] = {
        "topology": mto,
        "sha256": sha.hexdigest(),
        "clusterOperator": c,
        "topologyOperator": t,
    }

print("// Generated by hack/sync-manifests.sh from RabbitMQ's cluster-operator and messaging-topology-operator release")
print("// manifests at each version pair the addon carries: the operators' objects as upstream ships them, less what the")
print("// addon replaces, and the CRDs the CRDs Job applies. Edit the script, then run it.")
print("package main")
print()
print("_operators: " + json.dumps(out, indent="\t"))
PY

target="$addon/resources/operator.cue"
if cmp -s "$tmp/operator.cue" "$target"; then
	echo "sync-manifests: in step ($VERSIONS)"
	exit 0
fi
if [ "$check" = 1 ]; then
	echo "sync-manifests: resources/operator.cue is out of step; run hack/sync-manifests.sh" >&2
	exit 1
fi
mkdir -p "$addon/resources"
cp "$tmp/operator.cue" "$target"
echo "sync-manifests: generated resources/operator.cue ($VERSIONS)"
