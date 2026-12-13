package main

import (
	"list"
	"strings"
)

_ns:     parameter.namespace
_server: parameter.server
_static: _server && parameter.unseal == "static"
_ha:     parameter.highAvailability
_registry: [if parameter.imageRegistry != _|_ {strings.TrimSuffix(parameter.imageRegistry, "/")}, ""][0]

// The unseal key, copied from vela-system beside the server, or generated there when none was made. It has no owner,
// so it stays when the addon goes, with the volume it unseals.
_copy: _secretCopy & {
	#name:      "openbao"
	#namespace: _ns
	#secret:    parameter.unsealSecret
	#on:        parameter.chartInstall && _static && parameter.secretSource == "config"
	#keys: ["key"]
	#keep: true

	// 32 random bytes as 64 hex characters: OpenBao reads the key by its length, so it has no newline.
	#generate: {
		image: "alpine/k8s:1.35.10@sha256:6b9b607247ab8f0d0bd2d6173a0b842b4d173c652475c9a715eec0c7ef27eac5"
		script: """
			head -c 32 /dev/urandom | od -An -tx1 | tr -d ' \\n' >"$OUT/key"
			"""
	}
}

// With the key from External Secrets, an ExternalSecret keeps it beside the server, in with the chart, as the
// namespace it is made in is the chart's.
if parameter.secretSource == "external-secrets" {
	_secretSource: secrets: "\(parameter.unsealSecret)": {
		namespace: _ns
		data: key: parameter.unsealKey
	}
}

// The server's configuration, as HCL: the chart runs it through Helm's tpl, so each {{ is written {{"{{"}}. Self-init's
// request blocks are read from HCL alone, not from the JSON form of the config.
_open:     "{{\"{{\"}}"
_accessor: "' + responses.kubernetes.read.data.accessor + '"
// The apps policy: a pod reads its own namespace's folder, named in the token by the service account it signed in with,
// and the secret mount's settings, which External Secrets checks before it reads.
_appsPolicy:  "'path \\\"secret/data/apps/\(_open)identity.entity.aliases.\(_accessor).metadata.service_account_namespace}}/*\\\" {\\\\n  capabilities = [\\\"read\\\"]\\\\n}\\\\npath \\\"secret/metadata/apps/\(_open)identity.entity.aliases.\(_accessor).metadata.service_account_namespace}}/*\\\" {\\\\n  capabilities = [\\\"read\\\", \\\"list\\\"]\\\\n}\\\\npath \\\"sys/mounts/secret\\\" {\\\\n  capabilities = [\\\"read\\\"]\\\\n}\\\\n'"
_adminPolicy: "path \\\"*\\\" {\\n  capabilities = [\\\"create\\\", \\\"read\\\", \\\"update\\\", \\\"patch\\\", \\\"delete\\\", \\\"list\\\", \\\"sudo\\\"]\\n}\\n"

_listener: strings.Join([
	"listener \"tcp\" {",
	"  address = \"[::]:8200\"",
	"  cluster_address = \"[::]:8201\"",
	"  tls_disable = 1",
	if parameter.monitoring {"  telemetry {\n    unauthenticated_metrics_access = true\n  }"},
	"}",
], "\n")
_storage: [
	if !_ha {"storage \"pebbledb\" {\n  path = \"/openbao/data/pebbledb\"\n}"},
	strings.Join([
		"storage \"raft\" {",
		"  path = \"/openbao/data\"",
		for i in list.Range(0, parameter.replicas, 1) {
			"  retry_join {\n    leader_api_addr = \"http://openbao-\(i).openbao-internal:8200\"\n  }"
		},
		"}\n\nservice_registration \"kubernetes\" {}",
	], "\n"),
][0]
// Self-init runs once, on an empty store, as a root token OpenBao makes, never returns and revokes after.
_initialize: """
	initialize "kubernetes" {
	  request "enable" {
	    operation = "update"
	    path = "sys/auth/kubernetes"
	    data = {
	      type = "kubernetes"
	    }
	  }
	  request "config" {
	    operation = "update"
	    path = "auth/kubernetes/config"
	    data = {
	      kubernetes_host = "https://kubernetes.default.svc"
	    }
	  }
	  request "read" {
	    operation = "read"
	    path = "sys/auth/kubernetes"
	  }
	}

	initialize "secrets" {
	  request "kv" {
	    operation = "update"
	    path = "sys/mounts/secret"
	    data = {
	      type = "kv"
	      options = {
	        version = "2"
	      }
	    }
	  }
	}

	initialize "policies" {
	  request "apps" {
	    operation = "update"
	    path = "sys/policies/acl/apps"
	    data = {
	      policy = {
	        eval_source = "cel"
	        eval_type = "string"
	        expression = "\(_appsPolicy)"
	      }
	    }
	  }
	  request "admin" {
	    operation = "update"
	    path = "sys/policies/acl/admin"
	    data = {
	      policy = "\(_adminPolicy)"
	    }
	  }
	}

	initialize "roles" {
	  request "apps" {
	    operation = "update"
	    path = "auth/kubernetes/role/apps"
	    data = {
	      bound_service_account_names = ["*"]
	      bound_service_account_namespaces = ["*"]
	      token_policies = ["apps"]
	      token_ttl = "1h"
	    }
	  }
	  request "admin" {
	    operation = "update"
	    path = "auth/kubernetes/role/admin"
	    data = {
	      bound_service_account_names = ["openbao-admin"]
	      bound_service_account_namespaces = ["\(_ns)"]
	      token_policies = ["admin"]
	      token_ttl = "1h"
	    }
	  }
	}
	"""
_config: strings.Join([
	"ui = \(parameter.ui)",
	_listener,
	_storage,
	if _static {"seal \"static\" {\n  current_key_id = \"\(parameter.unsealKeyId)\"\n  current_key = \"file:///openbao/userconfig/\(parameter.unsealSecret)/key\"\n}"},
	if parameter.audit {"audit \"file\" \"stdout\" {\n  description = \"Audit log to the server's output\"\n  options {\n    file_path = \"stdout\"\n  }\n}"},
	if parameter.monitoring {"telemetry {\n  prometheus_retention_time = \"30s\"\n  disable_hostname = true\n}"},
	if _static {_initialize},
], "\n\n") + "\n"

// The admin's service account, which signs in to the admin role with kubectl create token.
_admin: {apiVersion: "v1", kind: "ServiceAccount", metadata: name: "openbao-admin"}
_chartObjects: [
	for o in _copy.chartObjects {o},
	if parameter.chartInstall for c in _secretSource.components for o in c.properties.objects {o},
	if _static {_admin},
]
_pods: {
	if parameter.nodeSelector != _|_ {nodeSelector: *parameter.nodeSelector | _}
	if parameter.tolerations != _|_ {tolerations: *parameter.tolerations | _}
	if parameter.affinity != _|_ {affinity: *parameter.affinity | _}
	if parameter.priorityClassName != _|_ {priorityClassName: *parameter.priorityClassName | _}
}

_install: {
	name:      "openbao"
	namespace: _ns
	chart: {
		source:  "openbao"
		repoURL: "https://openbao.github.io/openbao-helm"
		version: parameter.version
		// Chart 0.30 runs OpenBao 2.7, whose configuration the addon writes.
		minVersion: "0.30.0"
	}
	// The chart ships no CRDs.
	keepCRDs: false
	crdNames: []
	// Each parameter becomes a default, so the same key in parameter.values wins.
	values: {
		fullnameOverride: *"openbao" | _
		global: {
			// Plain HTTP inside the cluster: the injector's agents reach the server at http://openbao.<namespace>.svc:8200.
			tlsDisable: *true | _
			if !_server {externalBaoAddr: *parameter.externalAddress | _}
			if parameter.imagePullSecrets != _|_ {imagePullSecrets: *[for s in parameter.imagePullSecrets {name: s}] | _}
		}
		server: {
			enabled:  *_server | _
			logLevel: *parameter.logLevel | _
			if _server {
				// The chart's OnDelete would leave the running server as it is on every upgrade. One server rolls; raft
				// peers are replaced by hand, standbys first.
				updateStrategyType: *[if _ha {"OnDelete"}, "RollingUpdate"][0] | _
				dataStorage: {
					size: *parameter.storage.size | _
					if parameter.storage.storageClass != _|_ {storageClass: *parameter.storage.storageClass | _}
				}
				standalone: enabled: *!_ha | _
				if !_ha {standalone: config: *_config | _}
				ha: enabled: *_ha | _
				if _ha {
					ha: {
						replicas: *parameter.replicas | _
						raft: {
							enabled:   *true | _
							setNodeId: *true | _
							config:    *_config | _
						}
					}
				}
				if _static {extraVolumes: *[{type: "secret", name: parameter.unsealSecret}] | _}
				if parameter.resources != _|_ {resources: *parameter.resources | _}
				if parameter.gateway != _|_ {
					gateway: httpRoute: {
						enabled: *true | _
						hosts: *[parameter.gateway.host] | _
						parentRefs: *[parameter.gateway.parentRef] | _
					}
				}
				_pods
			}
			if _registry != "" {image: registry: *_registry | _}
		}
		injector: {
			enabled: *parameter.injector | _
			replicas: *[if _ha {2}, 1][0] | _
			logLevel: *parameter.logLevel | _
			if _ha {podDisruptionBudget: *{maxUnavailable: 1} | _}

			// The chart keeps each injector on a node of its own, so a surge pod has nowhere to go.
			strategy: *{type: "RollingUpdate", rollingUpdate: {maxSurge: 0, maxUnavailable: 1}} | _
			if parameter.agentImage != _|_ {agentImage: *parameter.agentImage | _}
			if _registry != "" {
				image: registry:      *_registry | _
				agentImage: registry: *_registry | _
			}
			_pods
		}
		ui: enabled: *parameter.ui | _
		serverTelemetry: {
			serviceMonitor: enabled:  *parameter.monitoring | _
			prometheusRules: enabled: *parameter.monitoring | _
		}
		// Left to the secrets-store-csi-driver addon, and to object-store backups in a later version.
		csi: enabled:           *false | _
		snapshotAgent: enabled: *false | _
		if len(_chartObjects) > 0 {extraObjects: *_chartObjects | _}
	}
}

// Addon templates take no errs, so a refusal is a conflict whose path is the message.
// The parameters the running addon was enabled or last changed with, as the user gave them, so without defaults.
_previous: [if context.addon.previousParameters != _|_ {context.addon.previousParameters}, {}][0]
_previousUnseal: [
	if context.addon.previousParameters != _|_ {[if _previous.unseal != _|_ {_previous.unseal}, "static"][0]},
	parameter.unseal,
][0]
_problems: [
	if _server if parameter.externalAddress != _|_ {
		"externalAddress is for server false, the injector alone against a server elsewhere: set server, or leave externalAddress unset"
	},
	if !_server if parameter.externalAddress == _|_ {
		"server false needs externalAddress, the OpenBao or Vault the injector's agents read from"
	},
	if _ha if parameter.replicas < 3 {
		"highAvailability needs replicas 3 or more, so a majority of the raft peers survives a loss"
	},
	if !_ha if parameter.replicas != 1 {
		"replicas \(parameter.replicas) needs highAvailability: one server keeps its data on a volume of its own"
	},
	if parameter.secretSource == "external-secrets" if !_static {
		"secretSource external-secrets keeps the static unseal key from the store: it needs server true and unseal static"
	},
	if _previousUnseal != parameter.unseal {
		"unseal can't change from \(_previousUnseal) to \(parameter.unseal) on a running server: moving its data between seals is a migration done by hand, and the guide has it"
	},
]
if len(_problems) > 0 {
	_refuse: "\(_problems[0])": true & false
}

output: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	spec: {
		components: [for c in _install.components {c}, for c in _copy.components {c}]
		policies: [for p in _install.policies {p}, for p in _copy.policies {p}, {
			type: "topology"
			name: "deploy-openbao"
			properties: clusters: [if parameter.clusters != _|_ {parameter.clusters}, ["local"]][0]
		}]
	}
}
