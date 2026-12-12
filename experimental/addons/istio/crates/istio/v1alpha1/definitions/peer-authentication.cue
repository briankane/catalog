import "list"

"peer-authentication": {
	type:        "component"
	description: "Sets the mutual TLS that workloads in the mesh accept: strict, permissive or off, for a whole namespace or the workloads a selector picks, with ports of their own."
	attributes: {
		workload: {
			definition: {apiVersion: "security.istio.io/v1", kind: "PeerAuthentication"}
			type: "peerauthentications.security.istio.io"
		}
		status: {
			// Istio writes nothing to a PeerAuthentication's status but its analysis, with the addon's analysis on.
			healthPolicy: #"""
				_errors: [for m in *context.output.status.validationMessages | [] if m.level == "ERROR" {m}]
				isHealth: len(_errors) == 0
				"""#
			customStatus: #"""
				import (
					"list"
					"strings"
				)

				_messages: *context.output.status.validationMessages | []
				_say: {
					m: {...}
					_see: [if m.documentationUrl != _|_ {", see \(m.documentationUrl)"}, ""][0]
					out: "\(m.type.code) \(m.type.name)\(_see)"
				}
				_errors: [for m in _messages if m.level == "ERROR" {(_say & {"m": m}).out}]
				_warnings: [for m in _messages if m.level == "WARNING" {(_say & {"m": m}).out}]
				_spec: context.output.spec
				_labels: *_spec.selector.matchLabels | {}
				_keys: list.SortStrings([for k, _ in _labels {k}])
				_for: [
					if len(_keys) > 0 {strings.Join([for k in _keys {"\(k)=\(_labels[k])"}], ", ")},
					"namespace \(context.output.metadata.namespace)",
				][0]
				_base: "\(_spec.mtls.mode) mTLS for \(_for)"
				message: [
					if len(_errors) > 0 {"Istio's analysis: \(_errors[0])"},
					if len(_warnings) > 0 {"\(_base) (Istio's analysis warns \(_warnings[0]))"},
					_base,
				][0]
				"""#
			details: #"""
				mode: context.output.spec.mtls.mode
				"""#
		}
	}
}

template: {
	output: {
		apiVersion: "security.istio.io/v1"
		kind:       "PeerAuthentication"
		metadata: {
			name:      context.name
			namespace: context.namespace
		}
		spec: {
			if parameter.selector != _|_ {selector: matchLabels: parameter.selector}
			mtls: mode: parameter.mode
			if parameter.ports != _|_ {portLevelMtls: {for p in parameter.ports {"\(p.port)": mode: p.mode}}}
		}
	}

	let Ports = [for p in *parameter.ports | [] {p.port}]
	errs: [
		if parameter.ports != _|_ if parameter.selector == _|_ {"ports needs a selector: Istio applies port-level mTLS only to the workloads a selector picks"},
		for i, p in Ports if list.Contains(list.Slice(Ports, 0, i), p) {"port \(p) is listed twice: give each port one entry"},
	]

	parameter: {
		// +usage=What workloads accept. STRICT: mutual TLS only, so nothing outside the mesh can reach them. PERMISSIVE: mutual TLS from the mesh and plaintext from anything else. DISABLE: plaintext only
		// +ui:label=Mode
		// +ui:optionLabel=STRICT:Strict
		// +ui:optionLabel=PERMISSIVE:Permissive
		// +ui:optionLabel=DISABLE:Disabled
		mode: *"STRICT" | "PERMISSIVE" | "DISABLE"
		// +usage=Labels of the pods it applies to. Leave empty for every workload in the namespace
		// +ui:label=Selector
		selector?: [string]: string
		// +usage=Ports with a mode of their own, over mode. Needs a selector
		// +ui:advanced
		// +ui:label=Ports
		// +ui:rowKey=port
		// +ui:itemLabel=port
		ports?: [...{
			// +usage=The workload's port, as its container listens on it
			// +ui:label=Port
			port: int & >=1 & <=65535
			// +usage=What the port accepts
			// +ui:label=Mode
			// +ui:optionLabel=STRICT:Strict
			// +ui:optionLabel=PERMISSIVE:Permissive
			// +ui:optionLabel=DISABLE:Disabled
			mode: "STRICT" | "PERMISSIVE" | "DISABLE"
		}]
	}
}
