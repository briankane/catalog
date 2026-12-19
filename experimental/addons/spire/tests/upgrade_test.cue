import "vela/test"

// vela def test skips upgrade rules that compare a parameter (kubevela#7969), and this addon's version is one: these
// render the move, and the k3d run proves the rules refuse a skipped minor and a downgrade.
_u: {
	addon:           ".."
	previousVersion: "1.0.0"
	previousParameters: {trustDomain: "hub.vela.test", version: "0.31.0"}
	parameter: trustDomain: "hub.vela.test"
}

"a patch upgrade within 0.31 renders the new chart and the same CRDs chart": test.#AddonRender & _u & {
	parameter: version: "0.31.1"
	expect: components: {
		spire: properties: chart: version: "0.31.1"
		"spire-crds": properties: chart: version: "0.6.1"
	}
}

"an upgrade with the same parameters runs the guard and the verify again, and no migration": test.#AddonRender & _u & {
	parameter: version: "0.31.1"
	expect: application: spec: workflow: {
		steps: [{name: "guard"}, {name: "deploy"}, {name: "verify"}] @contains()
	}
	expect: application: spec: {
		components: [{name: =~"^migrate-(pre|post)-"}] @contains() @not()
	}
}

"an upgrade can't move to a later minor without a later addon": test.#AddonRender & _u & {
	parameter: version: "0.32.0"
	expect: error: =~"this addon pairs the spire-crds chart with 0.31 alone"
}
