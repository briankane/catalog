#!/usr/bin/env bash
# Renders each terraform-provider Config template as KubeVela's config factory does (context.name and
# context.namespace, then the properties typed in), and checks what it writes: the Secret holds the credentials under
# the keys terraform-controller reads for that cloud, and the Provider beside it points at it and holds none of them.
# vela def test has no case for a Config template, hence this. Needs cue and python3.
#
#   tests/config/test.sh       check every case
#   tests/config/test.sh -v    also print each render
set -u
cd "$(dirname "$0")"
templates=$(cd ../../config-templates && pwd)
verbose=0
[ "${1:-}" = -v ] && verbose=1
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

# case <template>|<properties, as JSON>|<the credentials YAML, as JSON>|<the Provider's spec without credentials, as JSON>
cases='
aws|{"name":"aws","accessKeyID":"AKIAEXAMPLE","secretAccessKey":"s3cr3t/key+x","region":"eu-west-1"}|{"awsAccessKeyID":"AKIAEXAMPLE","awsSecretAccessKey":"s3cr3t/key+x"}|{"provider":"aws","region":"eu-west-1"}
aws|{"accessKeyID":"AKIAEXAMPLE","secretAccessKey":"s3cr3t","sessionToken":"tok: en","region":"us-east-1"}|{"awsAccessKeyID":"AKIAEXAMPLE","awsSecretAccessKey":"s3cr3t","awsSessionToken":"tok: en"}|{"provider":"aws","region":"us-east-1"}
azure|{"clientID":"cid","clientSecret":"csecret","subscriptionID":"sub","tenantID":"tid"}|{"armClientID":"cid","armClientSecret":"csecret","armSubscriptionID":"sub","armTenantID":"tid"}|{"provider":"azure"}
gcp|{"name":"gcp","credentials":"{\"type\": \"service_account\", \"private_key\": \"-----BEGIN-----\\nabc\\n\"}","project":"shop-prod","region":"europe-west1"}|{"gcpCredentialsJSON":"{\"type\": \"service_account\", \"private_key\": \"-----BEGIN-----\\nabc\\n\"}","gcpProject":"shop-prod"}|{"provider":"gcp","region":"europe-west1"}
alibaba|{"accessKeyID":"LTAI","accessKeySecret":"alisecret","region":"cn-hongkong"}|{"accessKeyID":"LTAI","accessKeySecret":"alisecret"}|{"provider":"alibaba","region":"cn-hongkong"}
tencent|{"secretID":"AKID","secretKey":"tsecret","region":"ap-guangzhou"}|{"secretID":"AKID","secretKey":"tsecret"}|{"provider":"tencent","region":"ap-guangzhou"}
custom|{"name":"cloudflare","env":{"CLOUDFLARE_API_TOKEN":"cftoken"}}|{"CLOUDFLARE_API_TOKEN":"cftoken"}|{"provider":"custom"}
custom|{"name":"huawei","env":{"HW_ACCESS_KEY":"hwak","HW_SECRET_KEY":"hwsk"},"region":"ap-southeast-1"}|{"HW_ACCESS_KEY":"hwak","HW_SECRET_KEY":"hwsk"}|{"provider":"custom","region":"ap-southeast-1"}
'
pass=0
fail=0
while IFS='|' read -r cloud props want spec; do
	[ -z "$cloud" ] && continue
	name="$cloud $props"
	printf '%s' "$props" >"$work/props.json"
	{
		echo 'package main'
		echo 'context: {name: "my-config", namespace: "vela-system"}'
		printf 'parameter: '
		cat "$work/props.json"
		echo
	} >"$work/case.cue"
	# KubeVela renders the template block's body with context and the properties beside it.
	{ echo 'package main'; sed -e '/^template: {$/d' -e '$d' "$templates/terraform-provider-$cloud.cue"; } >"$work/body.cue"
	if ! cue export "$work/body.cue" "$work/case.cue" --out json >"$work/out.json" 2>"$work/err"; then
		fail=$((fail + 1))
		echo "FAIL $name: cue: $(head -3 "$work/err")"
		continue
	fi
	[ $verbose = 1 ] && { echo "== $name"; cat "$work/out.json"; }
	if problems=$(python3 -B - "$work/out.json" "$want" "$spec" "$cloud" <<'PY'
import json, sys, yaml
out = json.load(open(sys.argv[1]))
want = json.loads(sys.argv[2])
spec = json.loads(sys.argv[3])
cloud = sys.argv[4]
problems = []
secret = out["output"]
if secret["kind"] != "Secret" or secret["metadata"] != {"name": "my-config", "namespace": "vela-system", "labels": secret["metadata"]["labels"]}:
    problems.append("the Secret is not my-config in vela-system: %s" % secret["metadata"])
got = yaml.safe_load(secret["stringData"]["credentials"])
if got != want:
    problems.append("credentials read back as %s, not %s" % (got, want))
prov = out["outputs"]["provider"]
if prov["metadata"]["namespace"] != secret["metadata"]["namespace"]:
    problems.append("the Provider is in %s, not beside its Secret" % prov["metadata"]["namespace"])
labels = prov["metadata"]["labels"]
if labels.get("config.oam.dev/type") != "terraform-provider" or labels.get("config.oam.dev/provider") != "terraform-provider-" + cloud:
    problems.append("the Provider's labels are %s" % labels)
ref = prov["spec"]["credentials"]
if ref != {"source": "Secret", "secretRef": {"name": "my-config", "namespace": "vela-system", "key": "credentials"}}:
    problems.append("the Provider reads %s" % ref)
rest = {k: v for k, v in prov["spec"].items() if k != "credentials"}
if rest != spec:
    problems.append("the Provider's spec is %s, not %s" % (rest, spec))
text = json.dumps(prov)
for v in want.values():
    if v in text:
        problems.append("the Provider holds a credential")
print("; ".join(problems))
sys.exit(1 if problems else 0)
PY
	); then
		pass=$((pass + 1))
	else
		fail=$((fail + 1))
		echo "FAIL $name: $problems"
	fi
done <<EOF2
$cases
EOF2
echo "config templates: $pass passed, $fail failed"
[ "$fail" = 0 ]
