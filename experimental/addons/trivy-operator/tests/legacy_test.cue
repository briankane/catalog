import "vela/test"

// 3.1.2's trivy-check, as it shipped: Applications still use it, so its template stays exactly this.
_trivyCheck312: #"""
	import (
		"vela/op"
		"strings"
		"encoding/yaml"
	)
	findResource: op.#Steps & {
		resourceType: *parameter.resource.kind | string
		resourceName: *parameter.resource.name | string
		if parameter.resource.kind == "Deployment" {
			deployment: op.#Read & {
				value: {
					apiVersion: "apps/v1"
					kind:       "Deployment"
					metadata: {
						name:      parameter.resource.name
						namespace: context.namespace
					}
				}
			}
			wait: op.#ConditionalWait & {
				continue: deployment.value.status != _|_ && deployment.value.status.updatedReplicas == deployment.value.status.availableReplicas && deployment.value.status.observedGeneration == deployment.value.metadata.generation
			}
			rs: op.#List & {
				resource: {
					apiVersion: "apps/v1"
					kind:       "ReplicaSet"
				}
				filter: {
					namespace:      context.namespace
					matchingLabels: deployment.value.spec.selector.matchLabels
				}
			}
			resourceType: "ReplicaSet"
			if rs.list != _|_ {
				if rs.list.items != _|_ {
					for _, item in rs.list.items {
						if item.status.replicas == deployment.value.status.availableReplicas {
							resourceName: item.metadata.name
						}
					}
				}
			}
		}
	}

	findVulns: op.#Steps & {
		scanPod: op.#List & {
			resource: {
				apiVersion: "v1"
				kind:       "Pod"
			}
			filter: {
				namespace: "trivy-system"
				matchingLabels: {
					"trivy-operator.resource.kind": findResource.resourceType
					"trivy-operator.resource.name": findResource.resourceName
				}
			}
		}
		wait: op.#ConditionalWait & {
			continue: len(scanPod.list.items) == 0
		}
		vulns: op.#List & {
			resource: {
				apiVersion: "aquasecurity.github.io/v1alpha1"
				kind:       "VulnerabilityReport"
			}
			filter: {
				namespace: context.namespace
				matchingLabels: {
					"trivy-operator.resource.kind": findResource.resourceType
					"trivy-operator.resource.name": findResource.resourceName
				}
			}
		}
	}

	trivyLevel: strings.Join(parameter.level, ",")
	result: {
		report: {...}
		if findVulns.vulns.list != _|_ && findVulns.vulns.list.items != _|_ for v in findVulns.vulns.list.items {
			report: "\(v.report.artifact.repository):\(v.report.artifact.tag)": {
				summary: v.report.summary
				if parameter.showDetail {
					details: [for vul in v.report.vulnerabilities if strings.Contains(trivyLevel, vul.severity) {
						"\(vul.severity) \(vul.vulnerabilityID)": {
							link:     vul.primaryLink
							title:    vul.title
							resource: vul.resource
						}
					}]
				}
			}
		}

		if len(report) > 0 {
			message: "Trivy Scan Result: \n\n" + yaml.Marshal(report)
		}
		if len(report) == 0 {
			message: "No processed trivy scanning job found for \(findResource.resourceType) \(findResource.resourceName)"
		}
	}
	parameter: {
		level: *["CRITICAL"] | [...string]
		showDetail: *true | bool
		resource: {
			kind: *"Deployment" | "StatefulSet" | "ReplicaSet" | "Job" | "Pod" | "DaemonSet" | string
			name: string
		}
	}

	"""#

"trivy-check keeps 3.1.2's template, deprecated and hidden, pointing at scan-check": test.#AddonRender & {
	addon: ".."
	expect: definitions: WorkflowStepDefinition: "trivy-check": {
		metadata: {
			labels: {"definition.oam.dev/deprecated": "true", "custom.definition.oam.dev/ui-hidden": "true"}
			annotations: "definition.oam.dev/description": =~"^Deprecated: use trivy-operator/v1alpha1/scan-check"
		}
		spec: schematic: cue: template: _trivyCheck312
	}
}

"trivy-check installs without the chart too": test.#AddonRender & {
	addon: ".."
	parameter: chartInstall: false
	expect: definitions: WorkflowStepDefinition: "trivy-check": metadata: labels: "definition.oam.dev/deprecated": "true"
}

// 3.1.2's own example: a Deployment's current ReplicaSet, scanned, with no scan Pod left in trivy-system.
_deployment: {
	apiVersion: "apps/v1"
	kind:       "Deployment"
	metadata: {name: "frontend", namespace: "shop"}
	spec: {
		selector: matchLabels: "app.oam.dev/component": "frontend"
		template: {
			metadata: labels: "app.oam.dev/component": "frontend"
			spec: containers: [{name: "frontend", image: "fogdong/simple-web-demo:v1"}]
		}
	}
	status: {observedGeneration: 1, replicas: 1, updatedReplicas: 1, readyReplicas: 1, availableReplicas: 1}
}
_replicaSet: {
	apiVersion: "apps/v1"
	kind:       "ReplicaSet"
	metadata: {name: "frontend-5d8c", namespace: "shop", labels: "app.oam.dev/component": "frontend"}
	spec: {
		selector: matchLabels: "app.oam.dev/component": "frontend"
		template: {
			metadata: labels: "app.oam.dev/component": "frontend"
			spec: containers: [{name: "frontend", image: "fogdong/simple-web-demo:v1"}]
		}
	}
	status: replicas: 1
}
_report: {
	apiVersion: "aquasecurity.github.io/v1alpha1"
	kind:       "VulnerabilityReport"
	metadata: {
		name:      "replicaset-frontend-5d8c-frontend"
		namespace: "shop"
		labels: {"trivy-operator.resource.kind": "ReplicaSet", "trivy-operator.resource.name": "frontend-5d8c"}
	}
	report: {
		artifact: {repository: "fogdong/simple-web-demo", tag: "v1"}
		os: family: "alpine"
		registry: server: "index.docker.io"
		scanner: {name: "Trivy", vendor: "Aqua Security", version: "0.67.2"}
		summary: {criticalCount: 1, highCount: 0, mediumCount: 0, lowCount: 0, unknownCount: 0}
		updateTimestamp: "2026-12-13T10:00:00Z"
		vulnerabilities: [{
			vulnerabilityID: "CVE-2026-1000", severity: "CRITICAL", resource: "openssl", installedVersion: "1.1.1n", fixedVersion: "1.1.1w"
			title: "a flaw in openssl", primaryLink: "https://avd.aquasec.com/nvd/cve-2026-1000"
			publishedDate: "2026-01-01T00:00:00Z", lastModifiedDate: "2026-01-01T00:00:00Z"
		}]
	}
}

"trivy-check still reads a Deployment's report on 1.12, as 3.1.2's example uses it": test.#WorkflowStepExec & {
	definition: "../definitions/trivy-check"
	crds: ["crds"]
	context: namespace: "shop"
	parameter: resource: name: "frontend"
	resources: [_deployment, _replicaSet, _report]
	expect: {
		phase: "succeeded"
		calls: "vela/op": "#List": [{$params: resource: kind: "Pod"}, {$params: resource: kind: "VulnerabilityReport"}] @contains()
	}
}
