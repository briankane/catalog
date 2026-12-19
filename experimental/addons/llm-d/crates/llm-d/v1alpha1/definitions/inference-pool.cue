import (
	"encoding/yaml"
	"strings"
	"vela/helm"
)

"inference-pool": {
	type:        "component"
	description: "An llm-d inference pool: an InferencePool over its model servers and the endpoint picker that routes each request to one of them, by load and prefix cache, behind its own Envoy proxy or a Gateway's."
	attributes: {
		workload: definition: {
			apiVersion: "inference.networking.k8s.io/v1"
			kind:       "InferencePool"
		}
		status: {
			healthPolicy: #"""
				_epp: [for o in context.outputs if o.kind == "Deployment" if o.metadata.name == "\(context.name)-epp" {o}]
				_ready: len([for d in _epp if (*d.status.availableReplicas | 0) >= (*d.spec.replicas | 1) && (*d.status.observedGeneration | 0) >= (*d.metadata.generation | 0) {d}]) > 0
				_proxied: [for o in context.outputs if o.kind == "Deployment" if o.metadata.name != "\(context.name)-epp" {o}]
				_proxyReady: len([for d in _proxied if (*d.status.availableReplicas | 0) < (*d.spec.replicas | 1) {d}]) == 0
				_parents: *context.output.status.parents | []
				_accepted: len([for p in _parents for c in *p.conditions | [] if c.type == "Accepted" && c.status == "True" {c}]) > 0
				_resolved: len([for p in _parents for c in *p.conditions | [] if c.type == "ResolvedRefs" && c.status == "False" {c}]) == 0
				_gateway: *context.output.metadata.annotations["llm-d.ai/mode"] | "standalone"
				isHealth: _ready && _proxyReady && (_gateway == "standalone" || (_accepted && _resolved))
				"""#
			customStatus: #"""
				_epp: [for o in context.outputs if o.kind == "Deployment" if o.metadata.name == "\(context.name)-epp" {o}]
				_avail: [for d in _epp {*d.status.availableReplicas | 0}, 0][0]
				_want: [for d in _epp {*d.spec.replicas | 1}, 1][0]
				_gateway: *context.output.metadata.annotations["llm-d.ai/mode"] | "standalone"
				_parents: *context.output.status.parents | []
				_notAccepted: [for p in _parents for c in *p.conditions | [] if c.type == "Accepted" && c.status != "True" {"\(*c.reason | "NotAccepted"): \(*c.message | "")"}]
				_unresolved: [for p in _parents for c in *p.conditions | [] if c.type == "ResolvedRefs" && c.status == "False" {"\(*c.reason | "ResolvedRefs"): \(*c.message | "")"}]
				message: [
					if _avail < _want {"endpoint picker \(_avail)/\(_want) available"},
					if _gateway == "gateway" if len(_unresolved) > 0 {"the endpoint picker isn't reachable from the Gateway, \(_unresolved[0])"},
					if _gateway == "gateway" if len(_notAccepted) > 0 {"not accepted by a Gateway, \(_notAccepted[0])"},
					if _gateway == "gateway" if len(_parents) == 0 {"routing ready, waiting for an HTTPRoute on a Gateway to name the pool"},
					if _gateway == "gateway" {"routing through \(len(_parents)) Gateway(s)"},
					"routing, at http://\(context.name)-epp.\(context.output.metadata.namespace).svc/v1",
				][0]
				"""#
			details: #"""
				mode: *context.output.metadata.annotations["llm-d.ai/mode"] | "standalone"
				scheduling: *context.output.metadata.annotations["llm-d.ai/scheduling"] | ""
				if (*context.output.metadata.annotations["llm-d.ai/mode"] | "standalone") == "standalone" {
					endpoint: "http://\(context.name)-epp.\(context.output.metadata.namespace).svc/v1"
				}
				"""#
		}
	}
}

template: {
	output:  _
	outputs: _

	_gateway: parameter.mode == "gateway"
	// The router chart and endpoint picker each llm-d release pins.
	_eppTags: {"1.1.0": "v1.1.0", "1.0.0": "v1.0.0"}
	_chart: [if _gateway {"llm-d-router-gateway"}, "llm-d-router-standalone"][0]

	// Each scheduling choice is a plugin config the endpoint picker reads; load-aware is the chart's own.
	_plugins: {
		"prefix-cache": {
			apiVersion: "llm-d.ai/v1"
			kind:       "EndpointPickerConfig"
			plugins: [{type: "approx-prefix-cache-producer"}, {type: "inflight-load-producer"}, {type: "prefix-cache-affinity-filter"}, {type: "token-load-scorer"}]
			schedulingProfiles: [{name: "default", plugins: [{pluginRef: "prefix-cache-affinity-filter"}, {pluginRef: "token-load-scorer"}]}]
		}
		random: {
			apiVersion: "llm-d.ai/v1"
			kind:       "EndpointPickerConfig"
			plugins: [{type: "random-picker"}]
			schedulingProfiles: [{name: "default", plugins: [{pluginRef: "random-picker"}]}]
		}
		"prefill-decode": {
			apiVersion: "llm-d.ai/v1"
			kind:       "EndpointPickerConfig"
			plugins: [
				{type: "always-disagg-pd-decider"},
				{type: "disagg-profile-handler", parameters: deciders: prefill: "always-disagg-pd-decider"},
				{type: "prefill-filter"},
				{type: "decode-filter"},
				{type: "approx-prefix-cache-producer"},
				{type: "inflight-load-producer"},
				{type: "prefix-cache-affinity-filter"},
				{type: "token-load-scorer"},
				{type: "active-request-scorer"},
				{type: "max-score-picker"},
			]
			schedulingProfiles: [{
				name: "prefill"
				plugins: [{pluginRef: "prefill-filter"}, {pluginRef: "prefix-cache-affinity-filter"}, {pluginRef: "token-load-scorer"}, {pluginRef: "max-score-picker"}]
			}, {
				name: "decode"
				plugins: [{pluginRef: "decode-filter"}, {pluginRef: "active-request-scorer"}, {pluginRef: "max-score-picker"}]
			}]
		}
	}

	_objectives: [if parameter.objectives != _|_ {parameter.objectives}, []][0]

	errs: [
		for i, o in _objectives if len([for j, p in _objectives if j < i && p.name == o.name {p}]) > 0 {
			"objective \(o.name) is listed twice"
		},
		if !_gateway if parameter.gatewayNamespace != _|_ {
			"gatewayNamespace is for mode gateway"
		},
		if !_gateway if parameter.provider != "none" {
			"provider is for mode gateway"
		},
		if _rendered.$returns != _|_ if len(_pools) == 0 {
			"the \(_chart) chart rendered no InferencePool \(context.name)"
		},
	]

	_values: router: {
		modelServers: {
			matchLabels: "llm-d.ai/pool": context.name
			targetPorts: [{number: 8000}]
		}
		if !_gateway {
			extraServicePorts: [{name: "http", port: 80, protocol: "TCP", targetPort: 8081}]
		}
		epp: {
			image: {
				registry:   parameter.images.registry
				repository: "llm-d-router-endpoint-picker"
				tag: [if parameter.images.endpointPickerTag != _|_ {parameter.images.endpointPickerTag}, _eppTags[parameter.release]][0]
			}
			replicas: parameter.replicas
			// Every replica active: the chart then rolls the endpoint picker out with a surge rather than Recreate, which
			// drops the pool's traffic, and no standby stays NotReady.
			haMode: "all-active"
			resources: {
				requests: {cpu: parameter.resources.endpointPicker.cpu, memory: parameter.resources.endpointPicker.memory}
				limits: memory: parameter.resources.endpointPicker.memory
			}
			if parameter.scheduling != "load-aware" {
				pluginsConfigFile: "\(parameter.scheduling).yaml"
				pluginsCustomConfig: "\(parameter.scheduling).yaml": yaml.Marshal(_plugins[parameter.scheduling])
			}
		}
		if !_gateway {
			proxy: {
				args: ["--service-node", "envoy-sidecar", "--log-level", "warn", "--concurrency", "2", "--drain-strategy", "immediate", "--drain-time-s", "60", "-c", "/etc/envoy/envoy.yaml"]
				resources: {
					requests: {cpu: parameter.resources.proxy.cpu, memory: parameter.resources.proxy.memory}
					limits: memory: parameter.resources.proxy.memory
				}
			}
		}

		// The pool's metrics are read inside the cluster; authenticating them takes a cluster-wide role and a token Secret.
		monitoring: prometheus: {enabled: false, auth: enabled: false}
		inferencePool: failureMode: parameter.failureMode
		inferenceObjectives: [for o in _objectives {name: o.name, priority: o.priority}]
		if parameter.imagePullSecrets != _|_ {
			imagePullSecrets: [for s in parameter.imagePullSecrets {name: s}]
		}
	}
	if _gateway {
		_values: provider: name: parameter.provider
	}

	_velaContext: {
		appName:      context.appName
		appNamespace: context.namespace
		name:         context.name
		namespace:    context.namespace
		if context.cluster != _|_ {
			cluster: context.cluster
		}
	}

	_rendered: helm.#Render & {
		$params: {
			chart: {
				source:  "\(strings.TrimSuffix(parameter.chartRepository, "/"))/\(_chart)"
				version: "v\(parameter.release)"
			}
			release: {name: context.name, namespace: context.namespace}
			values: _values
			options: {
				includeCRDs:     false
				createNamespace: false
				cache: key: "\(context.appName)-\(context.name)"
			}
			"context": _velaContext
		}
	}

	_resources: [if _rendered.$returns != _|_ if _rendered.$returns.resources != _|_ {_rendered.$returns.resources}, []][0]
	_pools: [for r in _resources if r.kind == "InferencePool" if r.metadata.name == context.name {r}]

	if len(_pools) > 0 {
		output: _pools[0] & {
			metadata: annotations: {
				"llm-d.ai/mode":       parameter.mode
				"llm-d.ai/scheduling": parameter.scheduling
			}
		}
	}

	outputs: {
		for i, r in _resources if !(r.kind == "InferencePool" && r.metadata.name == context.name) {
			"\(strings.ToLower(r.kind))-\(r.metadata.name)": r
		}

		// The endpoint picker takes the proxy's requests (gRPC ext-proc on 9002) from its own pod and, in gateway
		// mode, from the Gateway's namespace; its HTTP port (8081, the standalone proxy) from anyone the pool serves;
		// its metrics from the pool's namespace.
		"\(context.name)-epp-ingress": {
			apiVersion: "networking.k8s.io/v1"
			kind:       "NetworkPolicy"
			metadata: name: "\(context.name)-epp"
			spec: {
				podSelector: matchLabels: "llm-d-router-gateway": "\(context.name)-epp"
				policyTypes: ["Ingress"]
				ingress: [
					if !_gateway {{ports: [{port: 8081, protocol: "TCP"}]}},
					if _gateway {{
						from: [[
							if parameter.gatewayNamespace != _|_ {{namespaceSelector: matchLabels: "kubernetes.io/metadata.name": parameter.gatewayNamespace}},
							{namespaceSelector: {}},
						][0]]
						ports: [{port: 9002, protocol: "TCP"}]
					}},
					{
						from: [{podSelector: {}}]
						ports: [{port: 9090, protocol: "TCP"}]
					},
				]
			}
		}
	}

	parameter: {
		// +usage=How requests reach the pool: standalone, through an Envoy proxy beside the endpoint picker, at the component's -epp Service on port 80; or gateway, as the backend of an HTTPRoute on a Gateway that speaks the Inference Extension (enable the addon with gateway=envoy-gateway or gateway=existing)
		// +ui:label=Mode
		// +ui:optionLabel=standalone:Standalone, its own proxy
		// +ui:optionLabel=gateway:Gateway, through an HTTPRoute
		mode: *"standalone" | "gateway"
		// +usage=How the endpoint picker chooses a model server: load-aware, by queue, KV cache use and prefix cache (llm-d's default); prefix-cache, keeping requests that share a prompt prefix on the server that has it cached, by token load; random; or prefill-decode, for model servers split into prefill and decode
		// +ui:label=Scheduling
		// +ui:optionLabel=load-aware:Load-aware (default)
		// +ui:optionLabel=prefix-cache:Prefix-cache affinity
		// +ui:optionLabel=random:Random
		// +ui:optionLabel=prefill-decode:Prefill/decode split
		scheduling: *"load-aware" | "prefix-cache" | "random" | "prefill-decode"
		// +usage=Priorities of the pool's traffic, which the endpoint picker sheds lowest first under load. A request names one by its x-gateway-inference-objective header
		// +ui:label=Objectives
		// +ui:rowKey=name
		objectives?: [...{
			// +usage=Name requests give in the x-gateway-inference-objective header
			// +ui:label=Name
			name: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
			// +usage=Higher goes first; negative is sheddable
			// +ui:label=Priority
			priority: int
		}]
		// +usage=llm-d release whose router chart and endpoint picker to run. Keep it the same as the addon's version and the model servers'
		// +ui:advanced
		// +ui:label=llm-d Release
		release: *"1.1.0" | "1.0.0"
		// +usage=Endpoint picker replicas, each active and choosing on its own view of load and prefix cache. Default: 1
		// +ui:advanced
		// +ui:label=Replicas
		replicas: *1 | int & >=1 & <=5
		// +usage=What the Gateway does when the endpoint picker doesn't answer: FailOpen sends the request to a model server anyway; FailClose refuses it
		// +ui:advanced
		// +ui:label=Failure Mode
		failureMode: *"FailOpen" | "FailClose"
		// +usage=Gateway implementation, for mode gateway: none for Envoy Gateway or agentgateway, which need nothing more; istio or gke for theirs
		// +ui:advanced
		// +ui:label=Provider
		// +ui:showWhen=mode == "gateway"
		provider: *"none" | "istio" | "gke"
		// +usage=Namespace of the Gateway's proxies, for mode gateway: only they reach the endpoint picker and the model servers. Default: any namespace reaches the endpoint picker
		// +ui:advanced
		// +ui:label=Gateway Namespace
		// +ui:showWhen=mode == "gateway"
		gatewayNamespace?: string
		// +usage=Where the router charts are pulled from, an OCI repository holding llm-d-router-standalone and llm-d-router-gateway. Set a mirror where clusters can't reach GitHub's registry
		// +ui:advanced
		// +ui:section=Images
		// +ui:label=Chart Repository
		chartRepository: *"oci://ghcr.io/llm-d/charts" | =~"^(oci|https?)://"
		// +usage=Images, for a mirror
		// +ui:advanced
		// +ui:section=Images
		// +ui:label=Images
		images: {
			// +usage=Registry holding llm-d-router-endpoint-picker
			// +ui:label=Registry
			registry: *"ghcr.io/llm-d" | string
			// +usage=Endpoint picker tag. Default: the release's
			// +ui:label=Endpoint Picker Tag
			endpointPickerTag?: string
		}
		// +usage=Secrets for pulling the images, in the Application's namespace
		// +ui:advanced
		// +ui:section=Images
		// +ui:label=Image Pull Secrets
		imagePullSecrets?: [...string]
		// +usage=CPU and memory the endpoint picker and its proxy request (memory as their limit too)
		// +ui:advanced
		// +ui:section=Pods
		// +ui:label=Resources
		resources: {
			// +usage=The endpoint picker's
			// +ui:label=Endpoint Picker
			endpointPicker: {
				// +usage=CPU, such as 500m
				// +ui:label=CPU
				// +ui:type=CPU
				cpu: *"500m" | string & =~"^[0-9]+(\\.[0-9]+)?m?$"
				// +usage=Memory, such as 512Mi
				// +ui:label=Memory
				// +ui:type=Memory
				memory: *"512Mi" | string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
			}
			// +usage=The standalone proxy's
			// +ui:label=Proxy
			proxy: {
				// +usage=CPU, such as 200m
				// +ui:label=CPU
				// +ui:type=CPU
				cpu: *"200m" | string & =~"^[0-9]+(\\.[0-9]+)?m?$"
				// +usage=Memory, such as 256Mi
				// +ui:label=Memory
				// +ui:type=Memory
				memory: *"256Mi" | string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
			}
		}
	}
}
