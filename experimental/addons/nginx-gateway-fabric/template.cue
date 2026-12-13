package main

import "strings"

_install: {
	// The CRDs the chart's crds/ holds, which the CRDs Job applies in its place, for the owners check to read by name.
	crdNames: [for n in ["accesspolicies", "authenticationfilters", "clientsettingspolicies", "externalloadbalancers", "nginxgateways", "nginxproxies", "observabilitypolicies", "payloadprocessors", "proxysettingspolicies", "ratelimitpolicies", "snippetsfilters", "snippetspolicies", "upstreamsettingspolicies", "wafpolicies"] {
		"\(n).gateway.nginx.org"
	}]

	name:      "nginx-gateway-fabric"
	namespace: parameter.namespace
	chart: {
		source:  "nginx-gateway-fabric"
		repoURL: "oci://ghcr.io/nginx/charts"
		version: parameter.version
		// The first release to serve Gateway API 1.7.0, the gateway-api addon's default.
		minVersion: "2.9.0"
		// The values the addon sets are 2.x's.
		majors: [2]
	}
	// The chart's CRDs are in crds/, which the CRDs Job applies in its place, so there are none for an installer to delete.
	keepCRDs: true
	// The CRDs Job applies NGINX Gateway Fabric's CRDs from the release on every installer: Helm never upgrades crds/, and
	// they pass the 1 MiB Secret Helm keeps a release in. It refuses NGINX Gateway Fabric 1.x's first, whose NginxProxy and
	// ObservabilityPolicy are stored at v1alpha1, which 2.x no longer serves, so it downloads and applies them itself
	// rather than through urls, which apply ahead of the script. The Gateway API's come from the gateway-api addon, a
	// dependency enabled first but not waited on, so it then waits for them before the chart. Disabling the addon leaves
	// the CRDs, and every NGINX Gateway Fabric resource in them.
	crdJob: {
		script: #"""
			for crd in nginxproxies.gateway.nginx.org observabilitypolicies.gateway.nginx.org; do
				stored=$(kubectl get crd "$crd" --ignore-not-found -o jsonpath='{.status.storedVersions}')
				case "$stored" in *'"v1alpha1"'*)
					echo "$crd still stores objects at v1alpha1, from NGINX Gateway Fabric 1.x, which 2.x no longer serves."
					echo "Move off 1.x first, as https://docs.nginx.com/nginx-gateway-fabric/install/upgrade-version/#upgrade-from-v1x-to-v2x describes: uninstall it and its CRDs, then enable the addon again."
					exit 1
					;;
				esac
			done
			curl -fsSL "$CRDS_URL" -o /tmp/crds.yaml
			kubectl apply --server-side --force-conflicts --field-manager="$FIELD_MANAGER" -f /tmp/crds.yaml

			crd=gateways.gateway.networking.k8s.io
			# ready: the Gateway API's CRDs are there, of 1.0 or later.
			ready() {
				live=$(kubectl get crd "$crd" --ignore-not-found -o jsonpath='{.metadata.annotations.gateway\.networking\.k8s\.io/bundle-version}')
				[ -n "$live" ] || return 1
				case "$live" in v0.*) return 1 ;; esac
			}
			n=0
			until ready; do
				n=$((n + 1))
				if [ "$n" -gt 60 ]; then
					echo "No Gateway API CRDs of 1.0 or later after 5 minutes: they come from the gateway-api addon, so check its CRDs Job"
					exit 1
				fi
				echo "Waiting for the gateway-api addon's Gateway API CRDs"
				sleep 5
			done
			kubectl wait --for condition=Established --timeout=60s "crd/$crd"
			"""#
		env: [{name: "CRDS_URL", value: "\(strings.TrimSuffix(parameter.crdsURL, "/"))/v\(strings.TrimPrefix(parameter.version, "v"))/deploy/crds.yaml"}]
		// kubectl wait watches the CRD it waits on.
		rules: [{apiGroups: ["apiextensions.k8s.io"], resources: ["customresourcedefinitions"], resourceNames: ["gateways.gateway.networking.k8s.io"], verbs: ["watch"]}]
	}

	// Each parameter becomes a default, so the same key in parameter.values wins.
	values: {
		nginxGateway: {
			gatewayClassName: *parameter.gatewayClass | _
			replicas:         *parameter.replicas | _
			productTelemetry: enable: *parameter.productTelemetry | _
			config: logging: level: *parameter.logLevel | _
			// Raw NGINX configuration from any app team into a shared proxy: off, as the chart has it, and said so.
			snippets: enable:        *false | _
			snippetsFilters: enable: *false | _
			metrics: serviceMonitor: enable: *parameter.monitoring | _
			if parameter.highAvailability {
				podDisruptionBudget: {enable: *true | _, minAvailable: *1 | _}
			}
			if parameter.resources != _|_ {resources: *parameter.resources | _}
			if parameter.nodeSelector != _|_ {nodeSelector: *parameter.nodeSelector | _}
			if parameter.tolerations != _|_ {tolerations: *parameter.tolerations | _}
			if parameter.affinity != _|_ {affinity: *parameter.affinity | _}
			if parameter.priorityClassName != _|_ {priorityClassName: *parameter.priorityClassName | _}
			if parameter.imageRegistry != _|_ {
				image: repository: *"\(strings.TrimSuffix(parameter.imageRegistry, "/"))/nginx/nginx-gateway-fabric" | _
			}
			if parameter.imagePullSecrets != _|_ {serviceAccount: imagePullSecrets: *parameter.imagePullSecrets | _}
		}
		// NGINX for each Gateway, which the control plane provisions in the Gateway's namespace from the chart's NginxProxy.
		nginx: {
			replicas: *parameter.proxyReplicas | _
			service: type: *parameter.serviceType | _
			serviceMonitor: enable: *parameter.monitoring | _
			if parameter.highAvailability {
				podDisruptionBudget: {enable: *true | _, minAvailable: *1 | _}
			}
			if parameter.proxyResources != _|_ {container: resources: *parameter.proxyResources | _}
			if parameter.nodeSelector != _|_ {pod: nodeSelector: *parameter.nodeSelector | _}
			if parameter.tolerations != _|_ {pod: tolerations: *parameter.tolerations | _}
			if parameter.affinity != _|_ {pod: affinity: *parameter.affinity | _}
			if parameter.imageRegistry != _|_ {
				image: repository: *"\(strings.TrimSuffix(parameter.imageRegistry, "/"))/nginx/nginx-gateway-fabric/nginx" | _
			}
			if parameter.imagePullSecrets != _|_ {imagePullSecrets: *parameter.imagePullSecrets | _}
		}
	}

	if parameter.highAvailability && parameter.replicas < 2 {
		_refuse: "highAvailability needs replicas of 2 or more: a PodDisruptionBudget over one control plane pod blocks every drain": true & false
	}
	if parameter.highAvailability && parameter.replicas >= 2 && parameter.proxyReplicas < 2 {
		_refuseProxy: "highAvailability needs proxyReplicas of 2 or more: a PodDisruptionBudget over one NGINX pod per Gateway blocks every drain": true & false
	}
}

// The vela installer's release is healthy once the control plane is up and has accepted its GatewayClass, which it
// refuses on Gateway API CRDs it doesn't support.
_health: [
	{resource: kind: "Deployment", condition: type: "Available"},
	{resource: kind: "GatewayClass", condition: type: "Accepted"},
]

output: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	spec: {
		components: [for c in _install.components {
			c
			if c.type == "helmchart" {properties: healthStatus: _health}
		}]
		policies: [for p in _install.policies {p}, {
			type: "topology"
			name: "deploy-nginx-gateway-fabric"
			properties: {
				if parameter.clusters != _|_ {clusters: parameter.clusters}
				if parameter.clusters == _|_ {clusterLabelSelector: {}}
			}
		}]
	}
}
