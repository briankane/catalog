import ( "vela/test"

	// 1.0.2's traits, kept for the Applications that use them: each renders as 1.0.2 rendered it.
)

_web: {
	context: {name: "web", namespace: "shop", revision: "web-v2"}
	workload: {apiVersion: "apps/v1", kind: "Deployment", metadata: name: "web", spec: template: spec: containers: [{name: "web", image: "web"}]}
}

"istio-gateway: a classic Istio Gateway and the VirtualService routing it to the component": test.#TraitRender & _web & {
	definition: "../definitions/istio-gateway"
	parameter: {hosts: ["shop.example.com"], match: [{prefix: "/"}], port: 8080}
	expect: outputs: {
		gateway: {
			apiVersion: "networking.istio.io/v1alpha3"
			kind:       "Gateway"
			metadata: {name: "web", namespace: "shop"}
			spec: {
				selector: {istio: "ingressgateway"} @exact()
				servers: [{hosts: ["shop.example.com"], port: {name: "http", number: 80, protocol: "HTTP"} @exact()}] @exact()
			} @exact()
		}
		virtualService: {
			apiVersion: "networking.istio.io/v1alpha3"
			kind:       "VirtualService"
			metadata: {name: "web", namespace: "shop"}
			spec: {
				gateways: ["web"]
				hosts: ["shop.example.com"]
				http: [{match: [{uri: {prefix: "/"}}], route: [{destination: {host: "web", port: number: 8080}}]}] @exact()
			} @exact()
		}
	}
}

"istio-vs: the VirtualService as written": test.#TraitRender & _web & {
	definition: "../definitions/istio-vs"
	parameter: {
		hosts: ["web"]
		gateways: ["mesh"]
		http: [{match: [{uri: prefix: "/v2"}], route: [{destination: {host: "web", subset: "v2"}, weight: 100}]}]
	}
	expect: outputs: VirtualService: {
		apiVersion: "networking.istio.io/v1alpha3"
		kind:       "VirtualService"
		metadata: name: "web"
		spec: {
			hosts: ["web"]
			gateways: ["mesh"]
			http: [{match: [{uri: prefix: "/v2"}], route: [{destination: {host: "web", subset: "v2"}, weight: 100}]}] @exact()
		} @exact()
	}
}

"canary-traffic: a Service, a VirtualService and a DestinationRule subset for the revision": test.#TraitRender & _web & {
	definition: "../definitions/canary-traffic"
	parameter: port: [8080]
	expect: outputs: {
		service: {
			apiVersion: "v1"
			kind:       "Service"
			metadata: name: "web"
			spec: {selector: {"app.oam.dev/component": "web"} @exact(), ports: [{port: 8080, targetPort: 8080}] @exact(), type: "ClusterIP"} @exact()
		}
		virtualService: {
			spec: {hosts: ["web"], http: [{route: [{destination: {host: "web", port: number: 8080}}]}]} @exact()
		}
		destinationRule: {
			apiVersion: "networking.istio.io/v1alpha3"
			kind:       "DestinationRule"
			spec: {host: "web", subsets: [{name: "web-v2", labels: {"service.istio.io/canonical-name": "web-v2"} @exact()}] @exact()} @exact()
		}
	}
}
