import "vela/test"

_pa: {
	definition: "istio/v1alpha1/peer-authentication"
	context: {name: "shop-mtls", namespace: "shop"}
}

"by default, STRICT mTLS for the whole namespace": test.#ComponentRender & _pa & {
	parameter: {}
	expect: output: {
		apiVersion: "security.istio.io/v1"
		kind:       "PeerAuthentication"
		metadata: {name: "shop-mtls", namespace: "shop"}
		spec: {mtls: {mode: "STRICT"} @exact()} @exact()
	}
}

"for the workloads a selector picks, with a port of their own": test.#ComponentRender & _pa & {
	parameter: {
		mode: "PERMISSIVE"
		selector: app: "web"
		ports: [{port: 8080, mode: "DISABLE"}, {port: 9090, mode: "STRICT"}]
	}
	expect: output: {
		spec: {
			selector: {
				matchLabels: {app: "web"} @exact()
			}
			mtls: {mode: "PERMISSIVE"} @exact()
			portLevelMtls: {"8080": {mode: "DISABLE"}, "9090": {mode: "STRICT"}} @exact()
		} @exact()
	}
}

"ports without a selector are refused, as Istio ignores them": test.#ComponentRender & _pa & {
	parameter: ports: [{port: 8080, mode: "DISABLE"}]
	expect: error: =~"ports needs a selector: Istio applies port-level mTLS only to the workloads a selector picks"
}

"a port twice is refused": test.#ComponentRender & _pa & {
	parameter: {selector: app: "web", ports: [{port: 8080, mode: "DISABLE"}, {port: 8080, mode: "STRICT"}]}
	expect: error: =~"port 8080 is listed twice: give each port one entry"
}

"healthy, saying what it asks of the namespace": test.#ComponentStatus & _pa & {
	parameter: {}
	expect: {healthy: true, message: "STRICT mTLS for namespace shop", details: {mode: "STRICT"}}
}

"healthy, saying which workloads": test.#ComponentStatus & _pa & {
	parameter: {mode: "PERMISSIVE", selector: {app: "web", tier: "front"}}
	expect: {healthy: true, message: "PERMISSIVE mTLS for app=web, tier=front"}
}

"unhealthy on an error from Istio's analysis": test.#ComponentStatus & _pa & {
	parameter: {}
	observed: output: status: validationMessages: [
		{level: "INFO", type: {code: "IST0102", name: "NamespaceNotInjected"}},
		{level: "ERROR", type: {code: "IST0113", name: "MTLSPolicyConflict"}, documentationUrl: "https://istio.io/v1.32/docs/reference/config/analysis/ist0113"},
	]
	expect: {healthy: false, message: "Istio's analysis: IST0113 MTLSPolicyConflict, see https://istio.io/v1.32/docs/reference/config/analysis/ist0113"}
}

"a warning from analysis stays healthy, and says so": test.#ComponentStatus & _pa & {
	parameter: {}
	observed: output: status: validationMessages: [{level: "WARNING", type: {code: "IST0102", name: "NamespaceNotInjected"}}]
	expect: {healthy: true, message: "STRICT mTLS for namespace shop (Istio's analysis warns IST0102 NamespaceNotInjected)"}
}
