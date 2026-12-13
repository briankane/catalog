import "vela/test"

_rs: {
	definition: "nginx/v1alpha1/route-settings"
	context: {name: "shop", namespace: "shop"}
	workload: {apiVersion: "apps/v1", kind: "Deployment", metadata: name: "shop"}
}

_accepted: status: ancestors: [{ancestorRef: {group: "gateway.networking.k8s.io", kind: "HTTPRoute", name: "shop", namespace: "shop"}, conditions: [{type: "Accepted", status: "True", reason: "Accepted", message: ""}]}]

"request body settings make a ClientSettingsPolicy alone": test.#TraitRender & _rs & {
	parameter: {maxBodySize: "10m", bodyBufferSize: "16k", bodyTimeout: "30s"}
	expect: outputs: {
		client: {
			apiVersion: "gateway.nginx.org/v1alpha1"
			kind:       "ClientSettingsPolicy"
			metadata: name: "shop"
			spec: {
				targetRef: {group: "gateway.networking.k8s.io", kind: "HTTPRoute", name: "shop"}
				body: {maxSize: "10m", bufferSize: "16k", timeout: "30s"} @exact()
			}
		}
		proxy?: _|_
	}
}

"upstream timeouts and buffering make a ProxySettingsPolicy alone": test.#TraitRender & _rs & {
	parameter: {connectTimeout: "5s", readTimeout: "120s", sendTimeout: "60s", buffering: false}
	expect: outputs: {
		proxy: {
			apiVersion: "gateway.nginx.org/v1alpha1"
			kind:       "ProxySettingsPolicy"
			metadata: name: "shop"
			spec: {
				targetRefs: [{group: "gateway.networking.k8s.io", kind: "HTTPRoute", name: "shop"}] @exact()
				timeout: {connect: "5s", read: "120s", send: "60s"} @exact()
				buffering: {disable: true} @exact()
			}
		}
		client?: _|_
	}
}

"one of each makes both, each with only what was set": test.#TraitRender & _rs & {
	parameter: {maxBodySize: "1k", readTimeout: "3s"}
	expect: outputs: {
		client: spec: {body: {maxSize: "1k"} @exact(), keepAlive?: _|_}
		proxy: spec: {timeout: {read: "3s"} @exact(), buffering?: _|_}
	}
}

"buffering on is said out loud": test.#TraitRender & _rs & {
	parameter: buffering: true
	expect: outputs: proxy: spec: {buffering: {disable: false}, timeout?: _|_}
}

"routeKind targets the component's GRPCRoute": test.#TraitRender & _rs & {
	parameter: {maxBodySize: "1m", readTimeout: "3s", routeKind: "GRPCRoute"}
	expect: outputs: {
		client: spec: targetRef: kind: "GRPCRoute"
		proxy: spec: targetRefs: [{kind: "GRPCRoute"}]
	}
}

"refuses nothing set": test.#TraitRender & _rs & {
	parameter: {}
	expect: error: =~"set at least one of maxBodySize, bodyBufferSize, bodyTimeout, connectTimeout, readTimeout, sendTimeout or buffering"
}

"refuses a size in units NGINX can't read": test.#TraitRender & _rs & {
	parameter: maxBodySize: "10Mi"
	expect: error:          =~"10Mi"
}

"refuses a duration in Go's spelling": test.#TraitRender & _rs & {
	parameter: readTimeout: "1m30s"
	expect: error:          =~"1m30s"
}

"healthy once both are accepted, with what each applies": test.#TraitStatus & _rs & {
	parameter: {maxBodySize: "1k", readTimeout: "3s"}
	observed: outputs: {client: _accepted, proxy: _accepted}
	expect: {healthy: true, message: "Accepted on HTTPRoute shop", details: {route: "HTTPRoute shop", maxBodySize: "1k", readTimeout: "3s"}}
}

"one refused is the trait's state": test.#TraitStatus & _rs & {
	parameter: {maxBodySize: "1k", readTimeout: "3s"}
	observed: outputs: {
		client: _accepted
		proxy: status: ancestors: [{ancestorRef: {group: "gateway.networking.k8s.io", kind: "HTTPRoute", name: "shop", namespace: "shop"}, conditions: [{type: "Accepted", status: "False", reason: "Conflicted", message: "Conflicts with ProxySettingsPolicy shop/other"}]}]
	}
	expect: {healthy: false, message: "ProxySettingsPolicy Accepted: Conflicts with ProxySettingsPolicy shop/other"}
}

"waits while either is unreported": test.#TraitStatus & _rs & {
	parameter: {maxBodySize: "1k", readTimeout: "3s"}
	observed: outputs: {client: _accepted, proxy: status: {}}
	expect: {healthy: false, message: "Waiting for NGINX Gateway Fabric: it reports on the policy once HTTPRoute shop is attached to one of its Gateways"}
}

"one policy alone is judged alone": test.#TraitStatus & _rs & {
	parameter: maxBodySize: "1k"
	observed: outputs: client: _accepted
	expect: {healthy: true, message: "Accepted on HTTPRoute shop"}
}
