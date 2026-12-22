import "vela/test"

_a: addon: ".."

// The upgrades: rules compare the addon's own version, which vela def test applies with previousVersion.

"an upgrade from the 1.x addon takes its objects over in place, with no migration Job": test.#AddonRender & _a & {
	previousVersion: "1.9.5"
	acknowledge: ["impersonation-default", "legacy-rbac"]
	previousParameters: {dbType: "kubeapi", serviceType: "ClusterIP"}
	expect: {
		components: velaux: {type: "helmchart", properties: release: {name: "velaux", namespace: "vela-system"}}
		application: spec: components: [{name: =~"^migrate-"}] @contains() @not()
		application: spec: policies: [{name: "velaux-store-take-over"}] @contains()
		application: spec: workflow: steps: [{name: "guard"}, {name: "guard-clean-up"}, {name: "deploy"}, {name: "verify"}, {name: "verify-clean-up"}] @exact()
	}
}

"an upgrade from 1.12.0, #824's 1.x, is the same move": test.#AddonRender & _a & {
	previousVersion: "1.12.0"
	acknowledge: ["impersonation-default", "legacy-rbac"]
	expect: components: velaux: type: "helmchart"
}

"an upgrade from the 1.x addon names both breaking changes until they are acknowledged": test.#AddonRender & _a & {
	previousVersion: "1.9.5"
	expect: error: =~"crosses impersonation-default: enableImpersonation now defaults to true" & =~"It also crosses legacy-rbac" & =~"--acknowledge impersonation-default --acknowledge legacy-rbac"
}

"acknowledging one still names the other": test.#AddonRender & _a & {
	previousVersion: "1.9.5"
	acknowledge: ["impersonation-default"]
	expect: error: =~"crosses legacy-rbac" & !~"impersonation-default:"
}

"the 1.x addon's enableImpersonation false carries forward": test.#AddonRender & _a & {
	previousVersion: "1.9.5"
	acknowledge: ["impersonation-default", "legacy-rbac"]
	previousParameters: enableImpersonation: false
	parameter: enableImpersonation:          false
	expect: components: velaux: properties: values: enableImpersonation: false
}

// KubeVela keeps previousVersion at the last version change, so it still reads 1.x on every render after the
// takeover; the guard, reading the server's Deployment, is what tells a 1.x install from a taken-over one.
"leaving the 1.x addon for Flux is refused by the guard, not the render, which can't tell a takeover done": test.#AddonRender & _a & {
	previousVersion: "1.9.5"
	acknowledge: ["impersonation-default", "legacy-rbac"]
	parameter: installWith: "flux"
	expect: {
		plan: scenarios: flux: true
		application: spec: components: [{name: =~"^guard-", properties: cmd: [_, _, _, _, _, _, =~#""installWith":"flux""#]}] @contains()
	}
}

"after the takeover, a 2.0.0 render still reading 1.x as its previous version moves to Argo CD": test.#AddonRender & _a & {
	previousVersion: "1.12.0"
	acknowledge: ["impersonation-default", "legacy-rbac"]
	previousParameters: installWith: "vela"
	parameter: installWith:          "argo"
	expect: plan: scenarios: argo: true
}

"a later move to Flux hands the release over in place": test.#AddonRender & _a & {
	previousVersion: "2.0.0"
	previousParameters: installWith: "vela"
	parameter: installWith:          "flux"
	expect: {
		plan: scenarios: flux: true
		application: spec: policies: [{name: "velaux-gc-order", type: "garbage-collect", properties: {
			order: "dependency"
			rules: [{selector: {componentNames: ["velaux"]}, strategy: "onAppUpdate", propagation: "orphan"}] @contains()
		}}] @contains()
	}
}

"a chart patch within 2.0.0 is a plain upgrade": test.#AddonRender & _a & {
	previousVersion: "2.0.0"
	previousParameters: version: "1.12.0"
	parameter: version:          "1.12.1"
	expect: components: velaux: properties: chart: version: "1.12.1"
}

"refuses going back to an earlier 2.x, as VelaUX migrates its datastore forward only": test.#AddonRender & _a & {
	previousVersion: "2.1.0"
	expect: error: =~"cannot upgrade from 2\\.1\\.0 to 2\\.0\\.0"
}

"refuses a patch downgrade too": test.#AddonRender & _a & {
	previousVersion: "2.0.1"
	expect: error: =~"cannot upgrade from 2\\.0\\.1 to 2\\.0\\.0"
}

// The chart reads its release from the record's output, so the deploy step that applies the chart applies the record.
"an upgrade from the 1.x addon deploys the release record with the chart": test.#AddonRender & _a & {
	previousVersion: "1.9.5"
	acknowledge: ["impersonation-default", "legacy-rbac"]
	expect: {
		components: velaux: inputs: [{from: "velaux-release"}]
		application: spec: policies: [{name: "velaux-deploy", properties: selector: ["velaux-migrate"] @contains()}] @contains()
	}
}

"an upgrade within 2.x deploys the release record with the chart": test.#AddonRender & _a & {
	previousVersion: "2.0.0"
	expect: application: spec: policies: [{name: "velaux-deploy", properties: selector: ["velaux-migrate"] @contains()}] @contains()
}
