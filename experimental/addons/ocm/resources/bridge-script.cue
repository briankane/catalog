package main

// The bridge controller's script, run by the ocm-bridge Deployment.
_bridgeScript: #"""
	#!/bin/bash
	# The ocm addon's bridge controller: registers each cluster the bridge Placement selects with KubeVela, and
	# deregisters each that leaves it or OCM. Reads its settings from /etc/ocm-bridge/config.json.
	#
	# Per cluster: the cluster Secret in vela-system first (so a name another credential holds stops it there), the
	# managed-serviceaccount agent and a ManagedServiceAccount, the spoke RBAC pushed once by an orphaning ManifestWork,
	# then the ServiceAccount token copied into the cluster Secret whenever OCM rotates it. It never reads a Secret in
	# vela-system: it applies and deletes them, and an admission policy holds it to the ones it labels.
	set -uo pipefail

	CONFIG=${CONFIG:-/etc/ocm-bridge/config.json}
	NS=$(jq -r .namespace "$CONFIG")
	RECORD=ocm-bridge-record
	LABEL=ocm.addons.kubevela.io/bridge
	MANAGER=ocm-bridge

	cfg() { jq -r "$1" "$CONFIG"; }
	# log writes to stderr: functions hand their results back on stdout.
	log() { echo "$(date -u +%Y-%m-%dT%H:%M:%SZ) $*" >&2; }
	# k runs kubectl, keeping its stderr for the log.
	k() { kubectl "$@" 2>&1; }

	b64() { printf '%s' "$1" | base64 | tr -d '\n'; }

	# record_get prints a cluster's record entry, {} when it has none.
	record_get() {
		kubectl get configmap "$RECORD" -n "$NS" -o json 2>/dev/null | jq -c --arg c "$1" '.data[$c] // "{}" | fromjson'
	}
	record_set() {
		local patch
		patch=$(jq -cn --arg c "$1" --arg v "$2" '{data: {($c): $v}}')
		k patch configmap "$RECORD" -n "$NS" --type merge -p "$patch" >/dev/null || log "record $1: can't write"
	}
	record_drop() {
		k patch configmap "$RECORD" -n "$NS" --type merge -p "$(jq -cn --arg c "$1" '{data: {($c): null}}')" >/dev/null
	}
	ensure_record() {
		kubectl get configmap "$RECORD" -n "$NS" >/dev/null 2>&1 ||
			k create configmap "$RECORD" -n "$NS" >/dev/null || log "can't make $NS/$RECORD"
	}

	# apply_secret applies a Secret in vela-system as its own field manager. It never reads one first.
	apply_secret() {
		printf '%s' "$1" | kubectl apply --server-side --force-conflicts --field-manager="$MANAGER" -f - -o name 2>&1
	}

	# copy_proxy_client keeps vela-system/kubevela-cluster-proxy-client, which cluster-gateway mounts, in step with the
	# client certificate cluster-proxy signs and rotates, and the CA it serves with.
	PROXY_HASH=""
	copy_proxy_client() {
		local pns crt key ca hash out
		pns=$(cfg .proxy.namespace)
		crt=$(kubectl get secret proxy-client -n "$pns" -o jsonpath='{.data.tls\.crt}' 2>/dev/null) || true
		key=$(kubectl get secret proxy-client -n "$pns" -o jsonpath='{.data.tls\.key}' 2>/dev/null) || true
		ca=$(kubectl get secret proxy-server-ca -n "$pns" -o jsonpath='{.data.ca\.crt}' 2>/dev/null) || true
		if [ -z "$crt" ] || [ -z "$key" ] || [ -z "$ca" ]; then
			[ "$PROXY_HASH" = "missing" ] || log "waiting for cluster-proxy's client certificate in $pns"
			PROXY_HASH=missing
			return
		fi
		hash=$(printf '%s%s%s' "$crt" "$key" "$ca" | sha256sum | cut -c1-16)
		[ "$hash" = "$PROXY_HASH" ] && return
		out=$(apply_secret "$(jq -cn --arg crt "$crt" --arg key "$key" --arg ca "$ca" --arg l "$LABEL" '{
			apiVersion: "v1", kind: "Secret", type: "Opaque",
			metadata: {name: "kubevela-cluster-proxy-client", namespace: "vela-system", labels: {($l): "proxy-client"}},
			data: {"tls.crt": $crt, "tls.key": $key, "ca.crt": $ca}}')") || { log "proxy client: $out"; return; }
		PROXY_HASH=$hash
		log "proxy client certificate copied"
	}

	# cluster_secret is the cluster Secret for $1, with the token and CA when given.
	cluster_secret() {
		local c=$1 token=${2:-} ca=${3:-} endpoint=${4:-}
		jq -cn --arg c "$c" --arg l "$LABEL" --arg type "$(cfg .endpointType)" \
			--arg pc "$(cfg .proxyConfig)" --arg token "$token" --arg ca "$ca" --arg ep "$endpoint" '{
			apiVersion: "v1", kind: "Secret", type: "Opaque",
			metadata: {
				name: $c, namespace: "vela-system",
				labels: {($l): "cluster", "cluster.core.oam.dev/cluster-credential-type": "ServiceAccountToken",
					"cluster.core.oam.dev/cluster-endpoint-type": $type},
				annotations: {"cluster.core.oam.dev/cluster-gateway-proxy-configuration": $pc}
			}
		} + (if $token == "" then {} else {data: ({token: $token, "ca.crt": $ca} + (if $ep == "" then {} else {endpoint: $ep} end))} end)'
	}

	# push_rbac pushes what the record lacks, once, through a ManifestWork that orphans what it applied. It returns
	# the record with what OCM has applied added.
	push_rbac() {
		local c=$1 rec=$2 work status entries want missing manifests
		work=$(kubectl get manifestwork kubevela-bridge-rbac -n "$c" -o json 2>/dev/null) || work=""
		if [ -n "$work" ]; then
			status=$(jq -r '[.status.conditions[]? | select(.type == "Applied")][0].status // "Unknown"' <<<"$work")
			if [ "$status" = "True" ]; then
				entries=$(jq -c '.metadata.annotations["ocm.addons.kubevela.io/entries"] | fromjson' <<<"$work")
				rec=$(jq -c --argjson e "$entries" '.pushed = ((.pushed // []) + $e | unique)' <<<"$rec")
				k delete manifestwork kubevela-bridge-rbac -n "$c" --wait=false >/dev/null || log "$c: can't delete the applied ManifestWork"
				log "$c: spoke RBAC applied: $(jq -r 'join(", ")' <<<"$entries")"
			else
				local msg
				msg=$(jq -r '[.status.conditions[]? | select(.type == "Applied")][0].message // "not yet applied"' <<<"$work")
				log "$c: waiting for the spoke RBAC ManifestWork: $msg"
			fi
			printf '%s' "$rec"
			return
		fi
		want=$(cfg '.entries | keys')
		missing=$(jq -c --argjson w "$want" '$w - (.pushed // [])' <<<"$rec")
		if [ "$(jq length <<<"$missing")" -gt 0 ]; then
			manifests=$(jq -c --argjson m "$missing" '[.entries as $e | $m[] | $e[.][]]' "$CONFIG")
			local out
			# Server-side apply on the cluster, so what's pushed takes only its own fields of an object already there.
			out=$(jq -cn --arg c "$c" --argjson m "$manifests" --arg e "$missing" '{
				apiVersion: "work.open-cluster-management.io/v1", kind: "ManifestWork",
				metadata: {name: "kubevela-bridge-rbac", namespace: $c, annotations: {"ocm.addons.kubevela.io/entries": $e}},
				spec: {
					deleteOption: {propagationPolicy: "Orphan"},
					workload: {manifests: [$m[].manifest]},
					manifestConfigs: [$m[] | {resourceIdentifier: .id, updateStrategy: {type: "ServerSideApply", serverSideApply: {fieldManager: "work-agent-kubevela-bridge", force: false}}}]
				}
			}' | kubectl create -f - -o name 2>&1) && log "$c: pushing spoke RBAC: $(jq -r 'join(", ")' <<<"$missing")" || log "$c: can't push spoke RBAC: $out"
		fi
		printf '%s' "$rec"
	}

	register() {
		local c=$1 uid=$2 url=$3 rec out msa
		rec=$(record_get "$c")
		# A cluster that left OCM and joined again is a new cluster: what the old one refused doesn't carry over.
		if [ "$(jq -r '.uid // ""' <<<"$rec")" != "$uid" ]; then
			rec=$(jq -cn --arg u "$uid" '{uid: $u, pushed: [], registered: false}')
		fi

		# The token OCM minted, once it has. The cluster Secret is applied whole on every pass, so it comes back if deleted
		# and a write that changes nothing changes nothing; a name another credential holds is refused here, first.
		local secret token="" ca="" ep="" hash
		secret=$(kubectl get secret kubevela-bridge -n "$c" -o json 2>/dev/null) || secret=""
		if [ -n "$secret" ]; then
			token=$(jq -r '.data.token // ""' <<<"$secret")
			ca=$(jq -r '.data["ca.crt"] // ""' <<<"$secret")
		fi
		[ "$(cfg .endpointType)" = "Const" ] && ep=$(b64 "$url")
		[ -z "$token" ] && ca="" && ep=""
		if ! out=$(apply_secret "$(cluster_secret "$c" "$token" "$ca" "$ep")"); then
			if [ "$(jq -r '.clash // false' <<<"$rec")" != "true" ]; then
				log "$c: not registered: vela-system/$c is a cluster Secret the bridge didn't make ($out)"
			fi
			record_set "$c" "$(jq -c '.clash = true' <<<"$rec")"
			return
		fi
		rec=$(jq -c '.clash = false | .registered = true' <<<"$rec")

		# The managed-serviceaccount agent, on this cluster only.
		if ! kubectl get managedclusteraddon managed-serviceaccount -n "$c" >/dev/null 2>&1; then
			out=$(jq -cn --arg c "$c" --arg l "$LABEL" '{apiVersion: "addon.open-cluster-management.io/v1alpha1", kind: "ManagedClusterAddOn",
				metadata: {name: "managed-serviceaccount", namespace: $c, labels: {($l): "agent"}}, spec: {}}' | kubectl create -f - -o name 2>&1) ||
				log "$c: can't install the managed-serviceaccount agent: $out"
		fi

		msa=$(kubectl get managedserviceaccount kubevela-bridge -n "$c" -o json 2>/dev/null) || msa=""
		if [ -z "$msa" ] || [ "$(jq -r .spec.rotation.validity <<<"$msa")" != "$(cfg .validity)" ]; then
			out=$(jq -cn --arg c "$c" --arg v "$(cfg .validity)" --arg l "$LABEL" '{apiVersion: "authentication.open-cluster-management.io/v1beta1",
				kind: "ManagedServiceAccount", metadata: {name: "kubevela-bridge", namespace: $c, labels: {($l): "token"}},
				spec: {rotation: {enabled: true, validity: $v}}}' |
				kubectl apply --server-side --force-conflicts --field-manager="$MANAGER" -f - -o name 2>&1) || log "$c: can't ask for a token: $out"
		fi

		rec=$(push_rbac "$c" "$rec")

		if [ -n "$token" ]; then
			hash=$(printf '%s%s' "$token" "$ca" | sha256sum | cut -c1-16)
			if [ "$hash" != "$(jq -r '.copied // ""' <<<"$rec")" ]; then
				rec=$(jq -c --arg h "$hash" '.copied = $h' <<<"$rec")
				log "$c: token copied"
			fi
		fi
		record_set "$c" "$rec"
	}

	deregister() {
		local c=$1 rec=$2 out
		if out=$(k delete secret "$c" -n vela-system --ignore-not-found); then
			log "$c: deregistered"
		else
			log "$c: can't delete vela-system/$c: $out"
			return
		fi
		# Deleting the ManagedServiceAccount has its agent delete the ServiceAccount, and with it every token it issued.
		k delete managedserviceaccount kubevela-bridge -n "$c" --ignore-not-found --wait=false >/dev/null
		if [ "$(kubectl get managedclusteraddon managed-serviceaccount -n "$c" -o jsonpath="{.metadata.labels.ocm\.addons\.kubevela\.io/bridge}" 2>/dev/null)" = "agent" ]; then
			# The agent goes once it has removed the ServiceAccount; the next pass deletes it.
			if ! kubectl get managedserviceaccount kubevela-bridge -n "$c" >/dev/null 2>&1; then
				k delete managedclusteraddon managed-serviceaccount -n "$c" --ignore-not-found --wait=false >/dev/null
			else
				record_set "$c" "$(jq -c '.registered = false | .draining = true' <<<"$rec")"
				return
			fi
		fi
		record_set "$c" "$(jq -c '.registered = false | del(.draining) | del(.copied)' <<<"$rec")"
	}

	reconcile() {
		local clusters decided records c uid url rec
		ensure_record
		[ "$(cfg .endpointType)" = "ClusterProxy" ] && copy_proxy_client

		clusters=$(kubectl get managedclusters -o json 2>/dev/null) || { log "can't list ManagedClusters"; return 1; }
		decided=$(kubectl get placementdecisions -n "$NS" -l "cluster.open-cluster-management.io/placement=$(cfg .placement)" -o json 2>/dev/null |
			jq -c '[.items[].status.decisions[]?.clusterName] | unique') || { log "can't list the Placement's decisions"; return 1; }

		for c in $(jq -r '.[]' <<<"$decided"); do
			[ "$c" = "local" ] && { log "local: skipped, the name KubeVela keeps for the hub"; continue; }
			uid=$(jq -r --arg c "$c" '.items[] | select(.metadata.name == $c) | .metadata.uid' <<<"$clusters")
			[ -z "$uid" ] && continue
			url=$(jq -r --arg c "$c" '.items[] | select(.metadata.name == $c) | .spec.managedClusterClientConfigs[0].url // ""' <<<"$clusters")
			register "$c" "$uid" "$url"
		done

		records=$(kubectl get configmap "$RECORD" -n "$NS" -o json 2>/dev/null | jq -c '.data // {}')
		for c in $(jq -r 'keys[]' <<<"$records"); do
			rec=$(jq -c --arg c "$c" '.[$c] | fromjson' <<<"$records")
			uid=$(jq -r --arg c "$c" '.items[] | select(.metadata.name == $c) | .metadata.uid' <<<"$clusters")
			if jq -e --arg c "$c" 'index($c)' <<<"$decided" >/dev/null && [ "$uid" = "$(jq -r .uid <<<"$rec")" ]; then
				continue
			fi
			if [ "$(jq -r '.registered // false' <<<"$rec")" = "true" ] || [ "$(jq -r '.draining // false' <<<"$rec")" = "true" ]; then
				deregister "$c" "$rec"
			elif [ -z "$uid" ] || [ "$uid" != "$(jq -r .uid <<<"$rec")" ]; then
				# Gone from OCM: its record goes, so a cluster that joins again under the name is asked afresh.
				record_drop "$c"
			fi
		done
	}

	log "bridge controller: Placement $NS/$(cfg .placement), hub $(cfg .hubName), endpoint $(cfg .endpointType), every $(cfg .interval)s"
	while true; do
		reconcile || true
		sleep "$(cfg .interval)"
	done
	"""#
