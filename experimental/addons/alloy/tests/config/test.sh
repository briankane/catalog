#!/usr/bin/env bash
# Renders the Alloy configs the addon generates for each case below, then checks each with Alloy itself: alloy validate
# loads it as the agent would, every component's arguments included. Needs docker and cue.
#
#   tests/config/test.sh          check every case
#   tests/config/test.sh -v       also print each config
#   ALLOY_IMAGE=grafana/alloy:v1.11.3 tests/config/test.sh   check against another Alloy release
set -u
cd "$(dirname "$0")"
addon=$(cd ../.. && pwd)
image=${ALLOY_IMAGE:-grafana/alloy:v1.22.1}
verbose=0
[ "${1:-}" = -v ] && verbose=1
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
{ echo 'package main'; cat "$addon/parameter.cue"; } >"$work/parameter.cue"
cp "$addon/resources/config.cue" "$work/"

# case <name> <config: _alloyConfig or _eventsConfig> <parameter values, as CUE>
cases='
default|_alloyConfig|{}
selected logs, own namespace label|_alloyConfig|{logs: {collect: "selected", namespaceLabel: "vector_namespace"}}
no pod logs|_alloyConfig|{logs: collect: "off", traces: url: "tempo.tempo:4317"}
loki tenant and basic auth|_alloyConfig|{logs: loki: {tenantID: "platform", auth: "basic"}}
loki bearer|_alloyConfig|{logs: loki: auth: "bearer"}
traces over gRPC, insecure|_alloyConfig|{traces: {url: "tempo.tempo:4317", insecure: true}}
traces over HTTP, basic auth|_alloyConfig|{traces: {url: "https://otlp.example.com", protocol: "http", auth: "basic"}}
traces with a bearer token|_alloyConfig|{traces: {url: "otlp.example.com:443", auth: "bearer"}}
profiles|_alloyConfig|{profiles: {}}
profiles with a tenant and basic auth|_alloyConfig|{profiles: {tenantID: "team", auth: "basic"}}
metrics|_alloyConfig|{metrics: url: "http://prometheus.example.com/api/v1/write"}
metrics with a bearer token|_alloyConfig|{metrics: {url: "https://prometheus.example.com/api/v1/write", auth: "bearer"}}
everything|_alloyConfig|{logs: {collect: "selected", loki: auth: "basic"}, traces: url: "tempo.tempo:4317", profiles: {}, metrics: url: "http://p:9090/api/v1/write"}
events|_eventsConfig|{events: true}
events, own namespace label, bearer|_eventsConfig|{events: true, logs: {namespaceLabel: "vector_namespace", loki: auth: "bearer"}}
'
pass=0
fail=0
while IFS='|' read -r name expr params; do
	[ -z "$name" ] && continue
	printf 'parameter: %s\n' "$params" >"$work/case.cue"
	(echo 'package main'; cat "$work/case.cue") >"$work/case_main.cue"
	if ! cue export "$work/config.cue" "$work/parameter.cue" "$work/case_main.cue" -e "$expr" --out text >"$work/config.alloy" 2>"$work/err"; then
		fail=$((fail + 1))
		echo "FAIL $name: cue: $(head -3 "$work/err")"
		continue
	fi
	[ $verbose = 1 ] && { echo "== $name"; cat "$work/config.alloy"; }
	problems=""
	grep -q '{{' "$work/config.alloy" && problems="holds {{, which the chart's tpl reads as a template"
	out=$(docker run --rm -v "$work":/w:ro "$image" validate /w/config.alloy 2>&1) || problems="$problems${problems:+; }alloy validate: $out"
	if [ -z "$problems" ]; then pass=$((pass + 1)); else
		fail=$((fail + 1))
		echo "FAIL $name: $problems"
	fi
done <<<"$cases"
echo "$pass passed, $fail failed ($image)"
[ $fail = 0 ]
