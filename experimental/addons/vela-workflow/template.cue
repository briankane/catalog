package main

import "strings"

_repo: "https://kubevela.github.io/charts"

// The chart's CRDs: workflowruns is the controller's own, the other three KubeVela's chart ships as well.
_ownCRD: "core.oam.dev_workflowruns.yaml"
_sharedCRDs: ["core.oam.dev_workflows.yaml", "core.oam.dev_workflowstepdefinitions.yaml", "cue.oam.dev_packages.yaml"]

// The 0.7 addon's version was the controller's image tag, and an upgrade carries a typed one forward. It gets a message
// of its own, so the chart is given a version the shared install takes.
_old: parameter.version =~ "^v?0\\.[0-7]\\."
_version: [if _old {"0.8.1"}, parameter.version][0]

_release: [if parameter.releaseName != _|_ {parameter.releaseName}, "vela-workflow"][0]
// The chart names its objects after the release, or after the release and the chart where the release doesn't name it.
_fullname: [if strings.Contains(_release, "vela-workflow") {_release}, "\(_release)-vela-workflow"][0]

_problems: [
	if _old {
		"version \(parameter.version) is the 0.7 controller, which the old addon ran: set version=0.8.1 for this one, or leave it out"
	},
	if parameter.highAvailability if parameter.replicas < 2 {
		"highAvailability needs replicas of 2 or more: a PodDisruptionBudget over one pod blocks every node drain"
	},
]
// Addon templates take no errs, so a refusal is a conflict whose path is the message.
if len(_problems) > 0 {
	_refuse: "\(_problems[0])": true & false
}

let CRDs = strings.TrimSuffix(parameter.crdsURL, "/")

_install: {
	name: "vela-workflow"
	// The controller reads step definitions from a run's namespace and then vela-system, wherever it runs.
	namespace: "vela-system"
	chart: {
		source:  "vela-workflow"
		repoURL: _repo
		version: _version
		// The first chart whose built-in steps leave KubeVela's own of the same names alone.
		minVersion: "0.8.1"
		// The controller writes its CA and the webhooks' failure policy at runtime, where the chart, rendered without the
		// cluster, has none and Ignore.
		ignoreDifferences: [for k in ["MutatingWebhookConfiguration", "ValidatingWebhookConfiguration"] {
			group: "admissionregistration.k8s.io"
			kind:  k
			name:  "\(_fullname)-admission"
			jqPathExpressions: [".webhooks[]?.clientConfig.caBundle", ".webhooks[]?.failurePolicy"]
		}]
	}
	// KubeVela's three would get this release's ownership stamped on them wherever Argo CD installed KubeVela.
	crdNames: ["workflowruns.core.oam.dev"]
	// The CRDs come from the Job, and outlive the addon whatever it is installed with.
	keepCRDs: false
	crdJob: {
		script: """
			mkdir -p /tmp/crds
			for f in \(_ownCRD) \(strings.Join(_sharedCRDs, " ")); do
				curl -fsSL "$CRDS_URL/$f" -o "/tmp/crds/$f"
			done
			kubectl apply --server-side --force-conflicts --field-manager="$FIELD_MANAGER" -f /tmp/crds/\(_ownCRD)
			# Where KubeVela runs, its chart writes these three and upgrades them with KubeVela: they are left as it wrote them.
			for f in \(strings.Join(_sharedCRDs, " ")); do
				live=$(kubectl get -f "/tmp/crds/$f" --ignore-not-found --show-managed-fields -o json)
				if [ -n "$live" ]; then
					others=$(printf '%s' "$live" | jq -r --arg me "$FIELD_MANAGER" '[.metadata.managedFields[]? | select(.fieldsV1["f:spec"] != null) | .manager | select(. != $me)] | unique | join(", ")')
					if [ -n "$others" ]; then
						echo "Leaving $(printf '%s' "$live" | jq -r .metadata.name), written by $others"
						continue
					fi
				fi
				kubectl apply --server-side --force-conflicts --field-manager="$FIELD_MANAGER" -f "/tmp/crds/$f"
			done
			"""
		env: [{name: "CRDS_URL", value: "\(CRDs)/v\(_version)/charts/vela-workflow/crds"}]
	}

	// Each parameter becomes a default, so the same key in parameter.values wins.
	values: {
		// The chart applies its built-in steps only where nothing else wrote them: KubeVela's stay KubeVela's.
		builtinDefinitions: enabled: *true | _
		replicaCount:         *parameter.replicas | _
		concurrentReconciles: *parameter.concurrentReconciles | _
		kubeClient: {
			qps:   *parameter.kubeQPS | _
			burst: *parameter.kubeBurst | _
		}
		workflow: {
			backoff: maxTime: {
				waitState:   *parameter.maxWorkflowWaitBackoffTime | _
				failedState: *parameter.maxWorkflowFailedBackoffTime | _
			}
			step: {
				errorRetryTimes: *parameter.maxWorkflowStepErrorRetryTimes | _
				forEachMaxItems: *parameter.forEachMaxItems | _
			}
			enableSuspendOnFailure:    *parameter.suspendOnFailure | _
			enableCelExpressions:      *parameter.celExpressions | _
			enableWatchEventListener:  *parameter.watchEventListeners | _
			disableWorkflowHTTP:       *!parameter.http.enabled | _
			blockPrivateHTTPAddresses: *parameter.http.blockPrivateAddresses | _
			http: {
				maxTimeout:       *parameter.http.maxTimeout | _
				maxResponseBytes: *parameter.http.maxResponseBytes | _
			}
		}
		featureGates: enableCueExpVariable: *parameter.enableCueExpVariable | _
		image: {
			pullPolicy: *parameter.imagePullPolicy | _
			if parameter.image != _|_ {repository: *parameter.image | _}
		}
		resources: *parameter.resources | _
		podDisruptionBudget: {
			enabled: *parameter.highAvailability | _
			if parameter.highAvailability {minAvailable: *1 | _}
		}
		metrics: serviceMonitor: enabled: *parameter.monitoring | _
		// The chart joins the registry straight onto each image, the hook Jobs' too.
		if parameter.imageRegistry != _|_ {imageRegistry: *"\(strings.TrimSuffix(parameter.imageRegistry, "/"))/" | _}
		if parameter.imagePullSecrets != _|_ {imagePullSecrets: *[for n in parameter.imagePullSecrets {name: n}] | _}
		if parameter.nodeSelector != _|_ {nodeSelector: *parameter.nodeSelector | _}
		if parameter.tolerations != _|_ {tolerations: *parameter.tolerations | _}
		if parameter.affinity != _|_ {affinity: *parameter.affinity | _}
		if parameter.priorityClassName != _|_ {priorityClassName: *parameter.priorityClassName | _}
	}
}

// A check that no other vela-workflow controller runs where this one goes, then the deploy: two controllers would run
// every WorkflowRun twice. An upgrade that runs migrations has the migrations' steps instead.
if !_migrate.run {
	_install: deploySteps: [
		if parameter.chartInstall {
			name: "vela-workflow-existing"
			type: "vela-workflow-check"
			properties: {policies: ["deploy-vela-workflow"], release: _release}
		},
		{
			name: "deploy"
			type: "deploy"
			properties: policies: ["deploy-vela-workflow", "vela-workflow-components"]
		},
	]
}

_migrate: {
	topology: "deploy-vela-workflow"
	// 0.x applied the controller's manifests itself, under the names the chart renders for release vela-workflow.
	from: {major: 0}
	if _migrate.fromEarlier if parameter.chartInstall if !parameter.migration.enabled {
		_refuse: "upgrading from vela-workflow 0.7, which applied the controller's manifests itself: the chart can't install over them. Set migration.enabled=true for the addon to take them over in place, keeping every WorkflowRun, or disable 0.7 first and enable this version fresh": true & false
	}
	if _migrate.fromEarlier if parameter.chartInstall if parameter.releaseName != _|_ {
		_refuseRelease: "0.7's objects are named for vela-workflow, and the chart names them after the release: leave releaseName unset": true & false
	}

	// The objects the migrations read and stamp, by name.
	access: [
		{apiGroups: ["apps"], resources: ["deployments"], resourceNames: ["vela-workflow"], verbs: ["get", "patch"]},
		{apiGroups: [""], resources: ["serviceaccounts"], resourceNames: ["vela-workflow"], verbs: ["get", "patch"]},
		// Stamping a role or its binding means holding what the role grants, or escalate and bind on it.
		{apiGroups: ["rbac.authorization.k8s.io"], resources: ["roles"], resourceNames: ["vela-workflow:leader-election-role"], verbs: ["get", "patch", "escalate", "bind"]},
		{apiGroups: ["rbac.authorization.k8s.io"], resources: ["rolebindings"], resourceNames: ["vela-workflow:leader-election-rolebinding"], verbs: ["get", "patch"]},
		{apiGroups: ["rbac.authorization.k8s.io"], resources: ["clusterrolebindings"], resourceNames: ["vela-workflow:manager-rolebinding"], verbs: ["get", "patch"]},
		// The API server checks an update of a binding against the role it grants, cluster-admin here.
		{apiGroups: ["rbac.authorization.k8s.io"], resources: ["clusterroles"], resourceNames: ["cluster-admin"], verbs: ["bind"]},
	]
}

// The vela installer's release is healthy once the controller is available.
_chartComponents: [for c in _install.components {
	c
	if c.type == "helmchart" {properties: healthStatus: [{resource: {kind: "Deployment", name: _fullname}, condition: type: "Available"}]}
}]

output: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	spec: {
		components: [for c in _chartComponents {c}, for c in _migrate.components {c}]
		policies: [
			for p in _install.policies {p},
			for p in _migrate.policies {p},
			{
				// The hub unless clusters says otherwise: VelaUX's pipelines run there.
				type: "topology"
				name: "deploy-vela-workflow"
				properties: clusters: [if parameter.clusters != _|_ if len(parameter.clusters) > 0 {parameter.clusters}, ["local"]][0]
			},
			if parameter.chartInstall if !_migrate.run {
				type: "override"
				name: "vela-workflow-components"
				properties: selector: [for c in _chartComponents {c.name}]
			},
			if _migrate.fromEarlier {
				// 0.x applied the controller as these components. The chart takes over what it renders under the same names,
				// and the CRD must outlive the old revision. Orphan, not strategy never: a strategy is fixed when a resource
				// is dispatched, so only propagation is read at deletion.
				type: "garbage-collect"
				name: "vela-workflow-keep-0x"
				properties: rules: [{
					selector: {
						componentTypes: ["k8s-objects"]
						componentNames: ["vela-workflow", "vela-workflow-additional-privileges", "workflowrun-crd"]
					}
					propagation: "orphan"
				}]
			},
		]
	}
}
