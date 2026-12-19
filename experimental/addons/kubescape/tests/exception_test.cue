import "vela/test"

_e: {
	definition: "kubescape/v1alpha1/exception"
	context: {name: "shop-accepted", appName: "shop", namespace: "shop", appNamespace: "shop"}
}

"a SecurityException for the Application's own workloads, by its label": test.#ComponentRender & _e & {
	parameter: {reason: "Runs as root by design", posture: [{control: "C-0013"}]}
	expect: output: {
		apiVersion: "kubescape.io/v1beta1"
		kind:       "SecurityException"
		metadata: name: "shop-accepted"
		spec: {
			reason: "Runs as root by design"
			author: "shop/shop"
			match: {objectSelector: {matchLabels: {"app.oam.dev/name": "shop"} @exact()} @exact()} @exact()
			posture: [{controlID: "C-0013", action: "ignore"}] @exact()
		} @exact()
	}
}

"named components, images, a framework, an expiry and vulnerabilities": test.#ComponentRender & _e & {
	parameter: {
		reason:    "Patched in the next release"
		expiresAt: "2027-06-30T00:00:00Z"
		components: ["web"]
		images: ["nginx"]
		posture: [{control: "C-0016", framework: "nsa", action: "alert_only"}]
		vulnerabilities: [
			{id: "CVE-2024-6387", status: "not_affected", justification: "vulnerable_code_not_in_execute_path"},
			{id: "CVE-2023-44487", status: "affected", actionStatement: "Upgrade to 1.25.3 next sprint"},
			{id: "GHSA-qppj-fm5r-hxr3", status: "under_investigation"},
		]
	}
	expect: output: spec: {
		expiresAt: "2027-06-30T00:00:00Z"
		match: {
			objectSelector: {
				matchLabels: "app.oam.dev/name": "shop"
				matchExpressions: [{key: "app.oam.dev/component", operator: "In", values: ["web"]}] @exact()
			}
			images: ["nginx"]
		}
		posture: [{controlID: "C-0016", frameworkName: "nsa", action: "alert_only"}]
		vulnerabilities: [
			{vulnerability: {id: "CVE-2024-6387"}, status: "not_affected", justification: "vulnerable_code_not_in_execute_path"},
			{vulnerability: id: "CVE-2023-44487", status: "affected", actionStatement: "Upgrade to 1.25.3 next sprint"},
			{vulnerability: id: "GHSA-qppj-fm5r-hxr3", status: "under_investigation"},
		] @exact()
	}
}

"refuses one that accepts nothing": test.#ComponentRender & _e & {
	parameter: reason: "nothing"
	expect: error: =~"exception needs posture or vulnerabilities"
}

"refuses not_affected without a justification": test.#ComponentRender & _e & {
	parameter: {reason: "r", vulnerabilities: [{id: "CVE-2024-6387", status: "not_affected"}]}
	expect: error: =~"vulnerabilities CVE-2024-6387 is not_affected, which needs a justification"
}

"refuses affected without an action statement": test.#ComponentRender & _e & {
	parameter: {reason: "r", vulnerabilities: [{id: "CVE-2024-6387", status: "affected"}]}
	expect: error: =~"vulnerabilities CVE-2024-6387 is affected, which needs an actionStatement"
}

"refuses an empty reason": test.#ComponentRender & _e & {
	parameter: {reason: " ", posture: [{control: "C-0013"}]}
	expect: error: _
}

"refuses a control that isn't an ID": test.#ComponentRender & _e & {
	parameter: {reason: "r", posture: [{control: "privileged"}]}
	expect: error: =~"privileged"
}

"refuses an expiry that isn't a time": test.#ComponentRender & _e & {
	parameter: {reason: "r", expiresAt: "next year", posture: [{control: "C-0013"}]}
	expect: error: =~"next year"
}

"refuses a status the CRD doesn't know": test.#ComponentRender & _e & {
	parameter: {reason: "r", vulnerabilities: [{id: "CVE-2024-6387", status: "ignored"}]}
	expect: error: =~"ignored"
}

"its status says what it accepts and until when": test.#ComponentStatus & _e & {
	parameter: {reason: "Patched next release", expiresAt: "2027-06-30T00:00:00Z", posture: [{control: "C-0013"}], vulnerabilities: [{id: "CVE-2023-44487", status: "fixed"}]}
	observed: output: {}
	expect: {
		healthy: true
		message: "Accepts 1 posture controls and 1 vulnerabilities until 2027-06-30T00:00:00Z: Patched next release"
		details: {posture: "1", vulnerabilities: "1", expiresAt: "2027-06-30T00:00:00Z"} @exact()
	}
}

"with no expiry, none in the message": test.#ComponentStatus & _e & {
	parameter: {reason: "By design", posture: [{control: "C-0013"}]}
	observed: output: {}
	expect: message: "Accepts 1 posture controls and 0 vulnerabilities: By design"
}
