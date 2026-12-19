package main

// What the registrar keeps in the Karmada control plane, from the addon's karmada-guardrails ConfigMap, before any
// member joins: admission policies that hold it to pull mode and each namespace to the members its grants name, and
// the resource interpreter for KubeVela's Application. Karmada's own objects live in its API server, which a policy on
// the hub can't see.

#VAP: {
	name: string
	rules: [...{...}]
	conditions: *[] | [...{name: string, expression: string}]
	validations: [...{expression: string, messageExpression: string}]
	param?: {...}
	paramRef?: {...}
	namespaces?: {...}
	objects: [{
		apiVersion: "admissionregistration.k8s.io/v1"
		kind:       "ValidatingAdmissionPolicy"
		metadata: "name": name
		spec: {
			failurePolicy: "Fail"
			if param != _|_ {paramKind: param}
			matchConstraints: resourceRules: rules
			if len(conditions) > 0 {matchConditions: conditions}
			"validations": validations
		}
	}, {
		apiVersion: "admissionregistration.k8s.io/v1"
		kind:       "ValidatingAdmissionPolicyBinding"
		metadata: "name": name
		spec: {
			policyName: name
			validationActions: ["Deny"]
			if paramRef != _|_ {"paramRef": paramRef}
			if namespaces != _|_ {matchResources: namespaceSelector: namespaces}
		}
	}]
}

_writes: ["CREATE", "UPDATE"]

// Every member name a PropagationPolicy places onto by name: its cluster affinity, each of its affinity groups, and
// the clusters its static weights name.
_namedClusters: """
	(has(object.spec.placement) && has(object.spec.placement.clusterAffinity) && has(object.spec.placement.clusterAffinity.clusterNames) ? object.spec.placement.clusterAffinity.clusterNames : []) +
	(has(object.spec.placement) && has(object.spec.placement.clusterAffinities) ? object.spec.placement.clusterAffinities.map(a, has(a.clusterNames) ? a.clusterNames : []).flatten() : []) +
	(has(object.spec.placement) && has(object.spec.placement.replicaScheduling) && has(object.spec.placement.replicaScheduling.weightPreference) && has(object.spec.placement.replicaScheduling.weightPreference.staticWeightList) ? object.spec.placement.replicaScheduling.weightPreference.staticWeightList.map(w, has(w.targetCluster.clusterNames) ? w.targetCluster.clusterNames : []).flatten() : [])
	"""

_granted: "(has(params.data) && has(params.data.clusters) && params.data.clusters != '' ? params.data.clusters.split(',') : [])"

_policies: [
	// Members join by pulling, with nothing of theirs on the hub: a Cluster in push mode, or naming a Secret of the
	// member's, is refused, and an agent writes only its own Cluster.
	#VAP & {
		name: "karmada-pull-only"
		rules: [{apiGroups: ["cluster.karmada.io"], apiVersions: ["*"], resources: ["clusters"], operations: _writes}]
		validations: [{
			expression:        "object.spec.syncMode == 'Pull'"
			messageExpression: "'Cluster ' + object.metadata.name + ' is in ' + object.spec.syncMode + ' mode: this control plane takes members in Pull mode only, joined by the karmada addon\\'s member component, so the hub holds no credential of theirs'"
		}, {
			expression:        "!has(object.spec.secretRef) && !has(object.spec.impersonatorSecretRef)"
			messageExpression: "'Cluster ' + object.metadata.name + ' names a Secret of the member\\'s: this control plane keeps no member credential'"
		}, {
			expression:        "!request.userInfo.username.startsWith('system:karmada:agent:') || request.userInfo.username == 'system:karmada:agent:' + object.metadata.name"
			messageExpression: "request.userInfo.username + ' may write only its own Cluster, not ' + object.metadata.name"
		}]
	},
	// A member's credentials would be kept here, in push mode or by an agent reporting them.
	#VAP & {
		name: "karmada-no-member-secrets"
		rules: [{apiGroups: [""], apiVersions: ["v1"], resources: ["secrets"], operations: _writes}]
		namespaces: matchLabels: "kubernetes.io/metadata.name": "karmada-cluster"
		validations: [{
			expression:        "false"
			messageExpression: "'Secrets in karmada-cluster hold member credentials, which this control plane keeps none of: ' + object.metadata.name + ' refused'"
		}]
	},
	// A namespace places onto the members its grants name, which the registrar writes into the namespace's
	// karmada-placement ConfigMap. A namespace with none places nowhere.
	#VAP & {
		name: "karmada-placement"
		rules: [{apiGroups: ["policy.karmada.io"], apiVersions: ["*"], resources: ["propagationpolicies"], operations: _writes}]
		param: {apiVersion: "v1", kind: "ConfigMap"}
		paramRef: {name: "karmada-placement", parameterNotFoundAction: "Deny"}
		validations: [{
			expression:        "(\(_namedClusters)).all(c, c in \(_granted))"
			messageExpression: "'namespace ' + object.metadata.namespace + ' may place onto ' + (\(_granted).size() == 0 ? 'no member' : \(_granted).join(', ')) + ', which its member-grants name: PropagationPolicy ' + object.metadata.name + ' names ' + (\(_namedClusters)).filter(c, !(c in \(_granted))).join(', ')"
		}]
	},
	// What the scheduler picks, label selectors and spread included, stays within the namespace's grants.
	#VAP & {
		name: "karmada-binding-placement"
		rules: [{apiGroups: ["work.karmada.io"], apiVersions: ["*"], resources: ["resourcebindings"], operations: _writes}]
		conditions: [{name: "scheduled", expression: "has(object.spec.clusters) && object.spec.clusters.size() > 0"}]
		param: {apiVersion: "v1", kind: "ConfigMap"}
		paramRef: {name: "karmada-placement", parameterNotFoundAction: "Deny"}
		validations: [{
			expression:        "object.spec.clusters.all(c, c.name in \(_granted))"
			messageExpression: "'namespace ' + object.metadata.namespace + ' may place onto ' + (\(_granted).size() == 0 ? 'no member' : \(_granted).join(', ')) + ': ' + object.metadata.name + ' was scheduled onto ' + object.spec.clusters.map(c, c.name).filter(c, !(c in \(_granted))).join(', ')"
		}]
	},
	// A join token asks for its member's certificate under the name the member's register step gives it, from the
	// client signer, and nothing else; the registrar then checks the rest.
	#VAP & {
		name: "karmada-join-requests"
		rules: [{apiGroups: ["certificates.k8s.io"], apiVersions: ["v1"], resources: ["certificatesigningrequests"], operations: ["CREATE"]}]
		conditions: [{name: "join-token", expression: "request.userInfo.username.startsWith('system:bootstrap:')"}]
		validations: [{
			expression:        "object.spec.signerName == 'kubernetes.io/kube-apiserver-client' && object.metadata.name.startsWith('karmada-agent-') && object.metadata.name.endsWith('-' + request.userInfo.username.substring(17))"
			messageExpression: "'a join token asks only for its member\\'s agent certificate, as karmada-agent-<member>-' + request.userInfo.username.substring(17) + ' from kubernetes.io/kube-apiserver-client: ' + object.metadata.name + ' refused'"
		}]
	},
]

// Karmada reads a KubeVela Application's health and status on each member through this. Healthy once the member's
// KubeVela has run it and every service in it is healthy; the template's status is the worst member's, with every
// member's services, each naming its member. Applications aren't divided: their replicas are their components'.
_applicationInterpreter: {
	apiVersion: "config.karmada.io/v1alpha1"
	kind:       "ResourceInterpreterCustomization"
	metadata: name: "kubevela-application"
	spec: {
		target: {apiVersion: "core.oam.dev/v1beta1", kind: "Application"}
		customizations: {
			healthInterpretation: luaScript: """
				function InterpretHealth(observedObj)
				  local s = observedObj.status
				  if s == nil then
				    return false
				  end
				  if observedObj.metadata.generation ~= nil and (s.observedGeneration == nil or s.observedGeneration < observedObj.metadata.generation) then
				    return false
				  end
				  if s.status ~= "running" then
				    return false
				  end
				  if s.services ~= nil then
				    for _, svc in ipairs(s.services) do
				      if svc.healthy ~= true then
				        return false
				      end
				    end
				  end
				  return true
				end
				"""
			statusReflection: luaScript: """
				function ReflectStatus(observedObj)
				  local s = observedObj.status
				  if s == nil then
				    return {}
				  end
				  local out = {}
				  out.status = s.status
				  out.observedGeneration = s.observedGeneration
				  out.services = s.services
				  if s.workflow ~= nil then
				    out.workflow = {finished = s.workflow.finished, suspend = s.workflow.suspend, terminated = s.workflow.terminated, message = s.workflow.message}
				  end
				  return out
				end
				"""
			statusAggregation: luaScript: """
				function AggregateStatus(desiredObj, statusItems)
				  if statusItems == nil then
				    return desiredObj
				  end
				  local status = "running"
				  local services = {}
				  local current = true
				  for i = 1, #statusItems do
				    local item = statusItems[i]
				    local s = item.status
				    if s == nil or s.status == nil then
				      if status == "running" then
				        status = "starting"
				      end
				      current = false
				    else
				      if s.status ~= "running" and status == "running" then
				        status = s.status
				      end
				      if s.services ~= nil then
				        for _, svc in ipairs(s.services) do
				          svc.cluster = item.clusterName
				          table.insert(services, svc)
				        end
				      end
				    end
				  end
				  if desiredObj.status == nil then
				    desiredObj.status = {}
				  end
				  desiredObj.status.status = status
				  desiredObj.status.services = services
				  if current then
				    desiredObj.status.observedGeneration = desiredObj.metadata.generation
				  end
				  return desiredObj
				end
				"""
			// A workflow it names by reference goes with it; Secrets and Configs never do.
			dependencyInterpretation: luaScript: """
				function GetDependencies(desiredObj)
				  local deps = {}
				  if desiredObj.spec ~= nil and desiredObj.spec.workflow ~= nil and desiredObj.spec.workflow.ref ~= nil and desiredObj.spec.workflow.ref ~= "" then
				    table.insert(deps, {apiVersion = "core.oam.dev/v1alpha1", kind = "Workflow", namespace = desiredObj.metadata.namespace, name = desiredObj.spec.workflow.ref})
				  end
				  return deps
				end
				"""
		}
	}
}

_guardrails: [for p in _policies for o in p.objects {o}, _applicationInterpreter]
