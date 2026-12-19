package main

import (
	"list"
	"regexp"
	"strconv"
	"strings"
)

// Longhorn's chart, installed by Flux or Argo CD alone: its uninstall is a pre-delete hook Job, which only they run, and
// which removes the admission webhooks longhorn-manager makes at run time. The StorageClasses, recurring jobs and
// backup targets are the crate's components, in Applications of their own in vela-system.
//
//   guard ◄ longhorn-namespace ◄ longhorn ◄ longhorn-in-use-guard ◄ longhorn-in-use
//                                   ▲ install-ready, then verify (every node ready for volumes)
//
// Disabling deletes longhorn-in-use first, which an admission policy refuses while any Longhorn volume exists, or while
// allowUninstall is off: the chart's uninstall Job refuses then, and would hold the release.

_topology: "deploy-longhorn"

// Longhorn's namespace: its chart, its settings and every Volume, Node and RecurringJob live here.
_namespace: "longhorn-system"

_registry: [if parameter.imageRegistry != _|_ {strings.TrimSuffix(parameter.imageRegistry, "/")}, ""][0]

// Longhorn reads system-managed components' tolerations and node selector as text: kubectl taint syntax joined by ;
// and key:value pairs joined by ;.
_taints: [if parameter.tolerations != _|_ for t in parameter.tolerations {
	let K = [if t.key != _|_ {t.key}, ""][0]
	let V = [if t.operator == "Equal" if t.value != _|_ {"=\(t.value)"}, ""][0]
	let E = [if t.effect != _|_ {":\(t.effect)"}, ""][0]
	"\(K)\(V)\(E)"
}]
_selector: [if parameter.nodeSelector != _|_ for k in list.SortStrings([for k, _ in parameter.nodeSelector {k}]) {"\(k):\(parameter.nodeSelector[k])"}]

_hasIngress: parameter.ui.ingress != _|_
_ingress: [if _hasIngress {parameter.ui.ingress}, {}][0]
_auth: [if _hasIngress if _ingress.auth != _|_ {_ingress.auth}, {}][0]
_basic: _auth.basicAuthSecret != _|_
_oauth: _auth.oauth2Proxy != _|_
_traefik: [if _hasIngress {_ingress.controller == "traefik"}, false][0]

// Longhorn doesn't downgrade, and on Argo CD the chart's pre-upgrade checker, which refuses one, is off, so the
// template refuses a pinned version older than the last. vela addon upgrade applies metadata.cue's rules before this.
_previous: [if context.addon != _|_ if context.addon.previousParameters != _|_ {context.addon.previousParameters}, {}][0]
_exact: "^v?([0-9]+)\\.([0-9]+)\\.([0-9]+)$"
_wasVersion: [if parameter.chartInstall if _previous.version != _|_ if [if _previous.chartInstall != _|_ {_previous.chartInstall}, true][0] {"\(_previous.version)"}, ""][0]
_downgrade: [if _wasVersion =~ _exact if parameter.version =~ _exact {
	let Was = [for x in regexp.FindSubmatch(_exact, _wasVersion)[1:] {strconv.Atoi(x)}]
	let Now = [for x in regexp.FindSubmatch(_exact, parameter.version)[1:] {strconv.Atoi(x)}]
	Now[0] < Was[0] || (Now[0] == Was[0] && (Now[1] < Was[1] || (Now[1] == Was[1] && Now[2] < Was[2])))
}, false][0]

// Addon templates take no errs, so a refusal is a conflict whose path is the message.
_problems: [
	if _downgrade {
		"version can't go back from \(_wasVersion) to \(parameter.version): Longhorn doesn't downgrade, and its engine and replicas already run the newer version. Stay on \(_wasVersion) or move forward"
	},
	if _hasIngress if !_basic && !_oauth {
		"ui.ingress publishes Longhorn's UI, which has no sign-in of its own and can delete every volume: set ui.ingress.auth.basicAuthSecret or ui.ingress.auth.oauth2Proxy"
	},
	if _hasIngress if _basic && _oauth {
		"ui.ingress.auth sets both basicAuthSecret and oauth2Proxy: pick one"
	},
	if _traefik if _oauth if _auth.oauth2Proxy.signinURL != _|_ {
		"ui.ingress.auth.oauth2Proxy.signinURL is ingress-nginx's: Traefik's forwardAuth sends the user to sign in through the proxy's own reply. Leave it out, or set controller nginx"
	},
]
if len(_problems) > 0 {
	_refuse: "\(_problems[0])": true & false
}

// The Middleware Traefik puts in front of the UI, in Longhorn's namespace, as the Ingress annotation names it.
_middleware: "longhorn-ui-auth"

_install: {
	name:      "longhorn"
	namespace: _namespace
	chart: {
		source:  "longhorn"
		repoURL: "https://charts.longhorn.io"
		version: parameter.version
		// 1.12.2 is the oldest Longhorn whose V2 volumes upgrade live to 1.13.
		minVersion: "1.12.2"
		majors: [1]
	}
	// The namespace, labelled for Longhorn's privileged pods, comes first.
	chartsAfter: [_ns.name]
	values: {
		// StorageClasses come from the storage-class component, in vela-system, and none is the default unless asked.
		persistence: {
			createStorageClass: false
			defaultClass:       false
		}
		csi: {
			allowControllerSecretAccess: *parameter.csiControllerSecretAccess | _
			if parameter.kubeletRootDir != _|_ {kubeletRootDir: *parameter.kubeletRootDir | _}
		}
		// Argo CD runs the chart's pre-upgrade hook as a PreSync hook on every sync, where it fails: Longhorn says to
		// turn it off under GitOps. Flux runs it as Helm does.
		preUpgradeChecker: jobEnabled: *(parameter.installWith != "argo") | _
		defaultSettings: {
			// The uninstall Job deletes every volume, and refuses unless this is set.
			deletingConfirmationFlag:      *parameter.allowUninstall | _
			defaultReplicaCount:           *parameter.replicaCount | _
			defaultDataPath:               *parameter.dataPath | _
			createDefaultDiskLabeledNodes: *parameter.createDefaultDiskLabeledNodes | _
			v2DataEngine:                  *parameter.v2DataEngine | _
			if len(_taints) > 0 {taintToleration: *strings.Join(_taints, ";") | _}
			if len(_selector) > 0 {systemManagedComponentsNodeSelector: *strings.Join(_selector, ";") | _}
			if parameter.priorityClassName != _|_ {priorityClass: *parameter.priorityClassName | _}
		}
		if parameter.backupTarget != _|_ {
			defaultBackupStore: {
				backupTarget: *parameter.backupTarget.url | _
				if parameter.backupTarget.credentialSecret != _|_ {backupTargetCredentialSecret: *parameter.backupTarget.credentialSecret | _}
				if parameter.backupTarget.pollInterval != _|_ {pollInterval: *"\(parameter.backupTarget.pollInterval)" | _}
			}
		}
		metrics: serviceMonitor: enabled: *parameter.monitoring | _
		longhornUI: {
			replicas: *parameter.ui.replicas | _
			if parameter.priorityClassName != _|_ {priorityClass: *parameter.priorityClassName | _}
		}
		if parameter.resources != _|_ || parameter.priorityClassName != _|_ {
			longhornManager: {
				if parameter.resources != _|_ {resources: *parameter.resources | _}
				if parameter.priorityClassName != _|_ {priorityClass: *parameter.priorityClassName | _}
			}
		}
		if parameter.priorityClassName != _|_ {
			longhornDriver: priorityClass:        *parameter.priorityClassName | _
			longhornGlobalManager: priorityClass: *parameter.priorityClassName | _
		}
		if parameter.tolerations != _|_ || parameter.nodeSelector != _|_ || _registry != "" || parameter.imagePullSecret != _|_ {
			global: {
				if parameter.tolerations != _|_ {tolerations: *parameter.tolerations | _}
				if parameter.nodeSelector != _|_ {nodeSelector: *parameter.nodeSelector | _}
				if _registry != "" {imageRegistry: *_registry | _}
				if parameter.imagePullSecret != _|_ {imagePullSecrets: *[parameter.imagePullSecret] | _}
			}
		}
		// The pods longhorn-manager starts itself pull through the private registry setting.
		if _registry != "" || parameter.imagePullSecret != _|_ {
			privateRegistry: {
				if _registry != "" {registryUrl: *_registry | _}
				if parameter.imagePullSecret != _|_ {registrySecret: *parameter.imagePullSecret | _}
			}
		}
		if _hasIngress {
			ingress: {
				enabled: true
				host:    *_ingress.host | _
				if _ingress.className != _|_ {ingressClassName: *_ingress.className | _}
				if _ingress.tlsSecret != _|_ {
					tls:       true
					tlsSecret: *_ingress.tlsSecret | _
				}
				annotations: {
					if _traefik {"traefik.ingress.kubernetes.io/router.middlewares": "\(_namespace)-\(_middleware)@kubernetescrd"}
					if !_traefik && _basic {
						"nginx.ingress.kubernetes.io/auth-type":   "basic"
						"nginx.ingress.kubernetes.io/auth-secret": _auth.basicAuthSecret
						"nginx.ingress.kubernetes.io/auth-realm":  "Longhorn"
					}
					if !_traefik && _oauth {
						"nginx.ingress.kubernetes.io/auth-url": _auth.oauth2Proxy.url
						if _auth.oauth2Proxy.signinURL != _|_ {"nginx.ingress.kubernetes.io/auth-signin": _auth.oauth2Proxy.signinURL}
						"nginx.ingress.kubernetes.io/auth-response-headers": "X-Auth-Request-User,X-Auth-Request-Email"
					}
				}
			}
		}
	}
	topologies: [_topology]
	// The guards first; then the namespace, the chart, the sign-in and the in-use guard, in one step.
	if !_migrate.run {
		deploySteps: [for s in _migrate.guardSteps {s}, {
			name: "deploy"
			type: "deploy"
			properties: policies: [_topology, "longhorn-install"]
		}]
	}
	// The verify Job then waits for every node to be ready for volumes.
	ready: after: [for s in _migrate.verifySteps {s}]
}

// Longhorn's namespace. Its managers, instance managers and CSI plugins run privileged, so Pod Security must allow it.
// Kept on disable, as the uninstall leaves it empty.
_ns: {
	name: "longhorn-namespace"
	type: "k8s-objects"
	properties: objects: [{
		apiVersion: "v1"
		kind:       "Namespace"
		metadata: {
			name: _namespace
			labels: {
				"pod-security.kubernetes.io/enforce": "privileged"
				"pod-security.kubernetes.io/audit":   "privileged"
				"pod-security.kubernetes.io/warn":    "privileged"
			}
		}
	}]
}

// Traefik's sign-in in front of the UI: basic auth from the Secret named, or a forward to oauth2-proxy.
_uiAuth: [if parameter.chartInstall if _traefik {
	name: _middleware
	type: "k8s-objects"
	dependsOn: [_ns.name]
	properties: objects: [{
		apiVersion: "traefik.io/v1alpha1"
		kind:       "Middleware"
		metadata: {name: _middleware, namespace: _namespace}
		spec: {
			if _basic {basicAuth: {secret: _auth.basicAuthSecret, realm: "Longhorn"}}
			if _oauth {
				forwardAuth: {
					address:            _auth.oauth2Proxy.url
					trustForwardHeader: true
					authResponseHeaders: ["X-Auth-Request-User", "X-Auth-Request-Email"]
				}
			}
		}
	}]
}]

_migrate: {
	topology: _topology
	// No earlier version of this addon exists, so no upgrade migrates anything.
	from: major: 0
	access: []
	// existing-install lists DaemonSets in every namespace, for a Longhorn manager under any name; allow-uninstall lists
	// the volumes when allowUninstall is set; argo-version reads Argo CD's application controller on argo.
	guard: {
		access: [
			{apiGroups: ["apps"], resources: ["daemonsets"], verbs: ["list"]},
			if parameter.allowUninstall {apiGroups: ["longhorn.io"], resources: ["volumes"], verbs: ["list"]},
			if parameter.installWith == "argo" {apiGroups: ["apps"], resources: ["statefulsets"], resourceNames: ["argocd-application-controller"], verbs: ["get"]},
		]
		context: {
			allowUninstall: parameter.allowUninstall
			argoNamespace:  "argocd"
		}
	}
	// node-requirements reads the manager DaemonSet by name, and Longhorn's nodes.
	verify: {
		access: [
			{apiGroups: ["apps"], resources: ["daemonsets"], resourceNames: ["longhorn-manager"], verbs: ["get"]},
			{apiGroups: ["longhorn.io"], resources: ["nodes"], verbs: ["list"]},
		]
		context: {}
	}
	deploy: [_ns.name, for c in _install.components {c.name}, for c in _uiAuth {c.name}, for c in _inUse {c.name}]
}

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

output: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	spec: {
		components: [
			if parameter.chartInstall {_ns},
			for c in _install.components {c},
			for c in _uiAuth {c},
			for c in _inUse {c},
			for c in _migrate.components {c},
		]
		policies: [
			for p in _install.policies {p},
			for p in _migrate.policies {p},
			{
				type: "topology"
				name: _topology
				properties: {
					if parameter.clusters != _|_ {clusters: parameter.clusters}
					if parameter.clusters == _|_ {clusters: ["local"]}
				}
			},
			if parameter.chartInstall {
				type: "override"
				name: "longhorn-install"
				properties: selector: [_ns.name, for c in _install.components {c.name}, for c in _uiAuth {c.name}, for c in _inUse {c.name}]
			},
			if parameter.chartInstall {
				// The namespace stays on disable: the uninstall leaves it empty, and Namespace deletion would race it.
				type: "garbage-collect"
				name: "longhorn-keep"
				properties: {
					order: "dependency"
					rules: [{
						selector: {componentNames: [_ns.name], resourceTypes: ["Namespace"]}
						strategy: "never"
					}]
				}
			},
			if parameter.chartInstall {
				// What an earlier disable kept is owned by no Application, and KubeVela applies over such an object only
				// when told to.
				type: "take-over"
				name: "longhorn-take-over"
				properties: rules: [{selector: {componentNames: [_ns.name], resourceTypes: ["Namespace"]}}]
			},
		]
	}
}
