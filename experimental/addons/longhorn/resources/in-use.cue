package main

// _inUse refuses the disable while Longhorn holds data, or while its uninstall would refuse: admission policies over
// deleting its marker ConfigMap. KubeVela deletes the marker first, and nothing it depends on until the marker is gone.
_guardName: "longhorn-in-use"
#Policy: {
	name: string
	param?: {...}
	paramRef?: {...}
	expression: string
	message:    string
	objects: [{
		apiVersion: "admissionregistration.k8s.io/v1"
		kind:       "ValidatingAdmissionPolicy"
		metadata: "name": name
		spec: {
			failurePolicy: "Fail"
			if param != _|_ {paramKind: param}
			matchConstraints: resourceRules: [{
				apiGroups: [""]
				apiVersions: ["v1"]
				resources: ["configmaps"]
				operations: ["DELETE"]
				resourceNames: [_guardName]
			}]
			validations: [{"expression": expression, messageExpression: message}]
		}
	}, {
		apiVersion: "admissionregistration.k8s.io/v1"
		kind:       "ValidatingAdmissionPolicyBinding"
		metadata: "name": name
		spec: {
			policyName: name
			validationActions: ["Deny"]
			if paramRef != _|_ {"paramRef": paramRef}
			matchResources: namespaceSelector: matchLabels: "kubernetes.io/metadata.name": _namespace
		}
	}]
}
// Why goes inside a CEL string in single quotes, so it holds none itself.
let Why = "the longhorn addon would uninstall Longhorn, which deletes every Longhorn volume and its data. Delete the claims on Longhorn and wait for their volumes to go, then disable again"
let Flag = "allowUninstall is off, so the uninstall Job would refuse and hold the release. Upgrade the addon with allowUninstall=true first. On an addon already deleting, set data.allowUninstall to true on this ConfigMap and the deleting-confirmation-flag Setting to true (kubectl -n \(_namespace) patch settings.longhorn.io deleting-confirmation-flag --type=merge -p {\"value\":\"true\"})"
_policies: [#Policy & {
	name: "\(_guardName)-volumes"
	param: {apiVersion: "longhorn.io/v1beta2", kind: "Volume"}
	paramRef: {namespace: _namespace, selector: {}, parameterNotFoundAction: "Allow"}
	expression: "false"
	message:    "'Longhorn volume \(_namespace)/' + params.metadata.name + ' exists: \(Why)'"
}, #Policy & {
	name: "\(_guardName)-persistentvolumes"
	param: {apiVersion: "v1", kind: "PersistentVolume"}
	paramRef: {selector: {}, parameterNotFoundAction: "Allow"}
	expression: "!(has(params.spec.csi) && params.spec.csi.driver == 'driver.longhorn.io')"
	message:    "'PersistentVolume ' + params.metadata.name + ' is on Longhorn: \(Why)'"
}, #Policy & {
	name:       "\(_guardName)-uninstall"
	expression: "has(oldObject.data) && 'allowUninstall' in oldObject.data && oldObject.data.allowUninstall == 'true'"
	message:    "'\(Flag)'"
}]
_inUse: [if parameter.chartInstall {
	name: "\(_guardName)-guard"
	type: "k8s-objects"
	dependsOn: [for c in _install.components {c.name}]
	properties: objects: [for p in _policies for o in p.objects {o}]
}, if parameter.chartInstall {
	name: _guardName
	type: "k8s-objects"
	dependsOn: ["\(_guardName)-guard", for c in _install.components {c.name}]
	properties: objects: [{
		apiVersion: "v1"
		kind:       "ConfigMap"
		metadata: {name: _guardName, namespace: _namespace}
		data: {
			reason:         "Deleting this ConfigMap is refused while Longhorn volumes exist, or while allowUninstall is off: the longhorn addon's disable deletes it before the chart"
			allowUninstall: "\(parameter.allowUninstall)"
		}
	}]
}]
