// What installs when, and how upgrades may move. Read by the planner, VelaUX and the docs.
scenarios: {
	// A pool in gateway mode is a backend of an HTTPRoute on a Gateway that speaks the Inference Extension: Envoy
	// Gateway with its AI gateway from the addons, or one the cluster runs already.
	"envoy-gateway": {
		label: "Gateway mode through Envoy Gateway"
		when:  parameter.gateway == "envoy-gateway"
		example: parameter: gateway: "envoy-gateway"
	}
}

// LeaderWorkerSet runs the multi-node and prefill/decode pools, and leaderworkerset 1.0.0 is its first addon, with
// DisaggregatedSet. gateway-api 1.0.0 brings the http-route trait gateway mode routes with, envoy-gateway 1.0.0 the
// Gateway that serves InferencePool backends.
dependencies: [
	{name: "leaderworkerset", version: ">=1.0.0"},
	{name: "gateway-api", version: ">=1.0.0", scenario: "envoy-gateway"},
	{name: "envoy-gateway", version: ">=1.0.0", scenario: "envoy-gateway"},
]

// Applications name the crate's definitions as llm-d/v1alpha1/<name>.
crates: "llm-d": lines: v1alpha1: {}

// version is the llm-d release, which pins the CRDs, the router chart and every image together. llm-d moves one minor
// at a time and never back: a skip would cross CRD and router changes this addon wasn't tested over.
upgrades: {
	version: parameter.version
	defaults: {skipMinor: "deny", major: "deny", downgrade: "deny", patchDowngrade: "deny"}
}
