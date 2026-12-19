import "strings"

exception: {
	type:        "component"
	alias:       "Kubescape Exception"
	description: "Accepts posture findings or vulnerabilities for an Application's own workloads, with a reason and an expiry, as a SecurityException in its namespace: the next scan leaves them out of the results. The addon's exceptions parameter must be on."
	attributes: {
		workload: {
			definition: {
				apiVersion: "kubescape.io/v1beta1"
				kind:       "SecurityException"
			}
			type: "securityexceptions.kubescape.io"
		}
		// A SecurityException has no status, so the message says what it accepts and until when.
		status: {
			customStatus: #"""
				$p: *len(parameter.posture) | 0
				$v: *len(parameter.vulnerabilities) | 0
				$until: [if parameter.expiresAt != _|_ {" until \(parameter.expiresAt)"}, ""][0]
				message: "Accepts \($p) posture controls and \($v) vulnerabilities\($until): \(parameter.reason)"
				"""#
			details: #"""
				posture: *len(parameter.posture) | 0
				vulnerabilities: *len(parameter.vulnerabilities) | 0
				if parameter.expiresAt != _|_ {expiresAt: parameter.expiresAt}
				"""#
		}
	}
}

template: {
	// The workloads of this Application whose components are named, or all of them.
	let Selector = {
		matchLabels: "app.oam.dev/name": context.appName
		if parameter.components != _|_ if len(parameter.components) > 0 {
			matchExpressions: [{key: "app.oam.dev/component", operator: "In", values: parameter.components}]
		}
	}
	output: {
		apiVersion: "kubescape.io/v1beta1"
		kind:       "SecurityException"
		metadata: name: context.name
		spec: {
			reason: parameter.reason
			// Who asked, as KubeVela knows it: the Application.
			author: "\(context.appNamespace)/\(context.appName)"
			if parameter.expiresAt != _|_ {expiresAt: parameter.expiresAt}
			match: {
				objectSelector: Selector
				if parameter.images != _|_ {images: parameter.images}
			}
			if parameter.posture != _|_ {
				posture: [for p in parameter.posture {
					controlID: p.control
					action:    p.action
					if p.framework != _|_ {frameworkName: p.framework}
				}]
			}
			if parameter.vulnerabilities != _|_ {
				vulnerabilities: [for v in parameter.vulnerabilities {
					vulnerability: id: v.id
					status: v.status
					if v.justification != _|_ {justification: v.justification}
					if v.actionStatement != _|_ {actionStatement: v.actionStatement}
					if v.impactStatement != _|_ {impactStatement: v.impactStatement}
				}]
			}
		}
	}

	// The CRD's own rules, refused here with the field that breaks them.
	errs: [
		if (*len(parameter.posture) | 0) == 0 && (*len(parameter.vulnerabilities) | 0) == 0 {
			"exception needs posture or vulnerabilities: what it accepts"
		},
		if parameter.vulnerabilities != _|_ for v in parameter.vulnerabilities if v.status == "not_affected" if v.justification == _|_ {
			"vulnerabilities \(v.id) is not_affected, which needs a justification: why the code isn't affected"
		},
		if parameter.vulnerabilities != _|_ for v in parameter.vulnerabilities if v.status == "affected" if v.actionStatement == _|_ {
			"vulnerabilities \(v.id) is affected, which needs an actionStatement: what is being done about it"
		},
		if parameter.components != _|_ for c in parameter.components if strings.Contains(c, "/") {
			"components names \(c): a component of this Application, by name"
		},
	]

	parameter: {
		// +usage=Why the findings are accepted, for whoever reads the results next
		// +ui:label=Reason
		// +ui:placeholder=Runs as root by design; isolated by its NetworkPolicy
		reason: =~"\\S" & =~"^.{1,512}$"
		// +usage=When the exception lapses, as an RFC 3339 time, after which the findings come back
		// +ui:label=Expires At
		// +ui:placeholder=2027-06-30T00:00:00Z
		expiresAt?: =~"^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}(\\.[0-9]+)?(Z|[+-][0-9]{2}:[0-9]{2})$"
		// +usage=The components of this Application it applies to. Default: all of them
		// +ui:label=Components
		components?: [...=~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"]
		// +usage=Images it applies to, by repository, such as nginx or ghcr.io/acme/api. Default: every image of the components
		// +ui:advanced
		// +ui:label=Images
		images?: [...=~"^\\S+$"]
		// +usage=Posture controls to accept, by ID
		// +ui:label=Posture
		posture?: [...{
			// +usage=The control's ID, such as C-0016
			// +ui:label=Control
			// +ui:placeholder=C-0016
			control: =~"^C-[0-9]{4}$"
			// +usage=The framework the control is accepted in. Default: every framework
			// +ui:label=Framework
			framework?: "nsa" | "mitre" | "cis-v1.10.0" | "cis-eks-t1.2.0" | "cis-aks-t1.2.0" | "soc2" | "armobest" | "devopsbest" | "allcontrols" | "security"
			// +usage=ignore leaves the finding out; alert_only keeps it, marked as accepted
			// +ui:label=Action
			action: *"ignore" | "alert_only"
		}]
		// +usage=Vulnerabilities to accept, as a VEX statement each
		// +ui:label=Vulnerabilities
		vulnerabilities?: [...{
			// +usage=The vulnerability's ID, such as CVE-2024-6387 or GHSA-xxxx-xxxx-xxxx
			// +ui:label=ID
			// +ui:placeholder=CVE-2024-6387
			id: =~"^(CVE-[0-9]{4}-[0-9]{4,}|GHSA(-[23456789cfghjmpqrvwx]{4}){3}|[A-Z]+-[0-9A-Za-z:._-]+)$"
			// +usage=not_affected, with a justification; affected, with an actionStatement; fixed; under_investigation
			// +ui:label=Status
			status: "not_affected" | "affected" | "fixed" | "under_investigation"
			// +usage=Why it doesn't affect the workload, for not_affected
			// +ui:label=Justification
			justification?: "component_not_present" | "vulnerable_code_not_present" | "vulnerable_code_not_in_execute_path" | "vulnerable_code_cannot_be_controlled_by_adversary" | "inline_mitigations_already_exist"
			// +usage=What is being done about it, for affected
			// +ui:label=Action Statement
			actionStatement?: =~"\\S"
			// +usage=More on its impact
			// +ui:advanced
			// +ui:label=Impact Statement
			impactStatement?: string
		}]
	}
}
