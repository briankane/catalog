import "vela/test"

// vela def test skips upgrade rules that compare a parameter (kubevela#7969), and this addon's version is one: these
// render the move, and the k3d run proves the rules refuse a downgrade.
_u: {
	addon:           ".."
	previousVersion: "1.0.0"
	previousParameters: version: "1.11.2"
}

"a patch upgrade renders the new chart": test.#AddonRender & _u & {
	parameter: version: "1.11.3"
	expect: components: dragonfly: properties: chart: version: "1.11.3"
}

"an upgrade runs the guard and the verify again, and no migration": test.#AddonRender & _u & {
	parameter: version: "1.11.3"
	expect: application: spec: workflow: steps: [{name: "guard"}, {name: "deploy"}, {name: "verify"}] @contains()
	expect: application: spec: components: [{name: =~"^migrate-(pre|post)-"}] @contains() @not()
}

"an upgrade keeps the generated Secrets: the same Job, which keeps what is there": test.#AddonRender & _u & {
	parameter: version: "1.11.3"
	expect: application: spec: components: [{name: =~"^dragonfly-secrets-[0-9a-f]{10}$", properties: cmd: ["sh", "-c", =~"is there: kept"]}] @contains()
}
