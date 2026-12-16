// Each case renders the YAML its docs/definitions/ page shows, character for character: change the two together.

import (
	"encoding/yaml"
	"vela/test"
)

_sre: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: sre-assistant
	  namespace: team-a
	spec:
	  components:
	    - name: runtime
	      type: kagent/v2alpha1/harness
	      properties:
	        runtime: kagent
	        workerPool: workers
	        snapshotLocation: s3://ate-snapshots/team-a/
	    - name: haiku
	      type: kagent/v2alpha1/model
	      properties:
	        provider: Anthropic
	        model: claude-haiku-4-5
	        apiKeySecret:
	          name: anthropic
	          key: ANTHROPIC_API_KEY
	    - name: sre
	      type: kagent/v2alpha1/agent
	      dependsOn: [runtime, haiku]
	      properties:
	        harness: runtime
	        template:
	          inline:
	            model:
	              name: haiku
	            description: Looks into team-a's workloads and proposes fixes
	            systemPrompt: |
	              You help team-a's on-call engineer. Look before you answer, and ask before you change anything.
	      traits:
	        - type: kagent/v2alpha1/tool-access
	          properties:
	            mcpServers:
	              - name: kagent-tool-server
	                namespace: kagent
	                tools: [k8s_get_resources, k8s_get_events, k8s_get_pod_logs, k8s_patch_resource]
	                requireApproval: [k8s_patch_resource]
	        - type: kagent/v2alpha1/egress
	          properties:
	            destinations:
	              - origin: https://api.github.com
	                credential:
	                  header: Authorization
	                  prefix: "Bearer "
	                  secret:
	                    name: github
	                    key: token
	"""#)

"the agent page's SRE agent: its Harness on the team's pool": test.#ComponentRender & {
	_c:         _sre.spec.components[0]
	definition: "kagent/v2alpha1/harness"
	context: {name: _c.name, namespace: _sre.metadata.namespace}
	parameter: _c.properties
	expect: output: spec: {kagent: {}, substrate: {workerPoolRef: name: "workers", snapshotPolicy: location: "s3://ate-snapshots/team-a/"}}
}

"the agent page's SRE agent: its model's key read from a Secret": test.#ComponentRender & {
	_c:         _sre.spec.components[1]
	definition: "kagent/v2alpha1/model"
	context: {name: _c.name, namespace: _sre.metadata.namespace}
	parameter: _c.properties
	expect: output: spec: {provider: "Anthropic", model: "claude-haiku-4-5", apiKeySecret: "anthropic", apiKeySecretKey: "ANTHROPIC_API_KEY"}
}

"the agent page's SRE agent: four tools, one waiting for approval, and GitHub through the gateway": test.#ComponentRender & {
	_c:         _sre.spec.components[2]
	definition: "kagent/v2alpha1/agent"
	context: {name: _c.name, namespace: _sre.metadata.namespace}
	parameter: _c.properties
	traits: [{definition: "kagent/v2alpha1/tool-access", parameter: _c.traits[0].properties}, {definition: "kagent/v2alpha1/egress", parameter: _c.traits[1].properties}]
	expect: {
		output: spec: {
			harnessRef: name: "runtime"
			template: inline: {
				modelConfig: name: "haiku"
				tools: [
					{mcp: {server: {kind: "RemoteMCPServer", name: "kagent-tool-server", namespace: "kagent"}, tools: ["k8s_get_resources", "k8s_get_events", "k8s_get_pod_logs"]}},
					{mcp: {tools: ["k8s_patch_resource"], requireApproval: true}},
				]
			}
			egressPolicyRefs: [{name: "sre-egress"}]
		}
		traits: "kagent-v2alpha1-egress": outputs: policy: spec: destinations: [{origin: "https://api.github.com", authentication: {header: "Authorization", prefix: "Bearer ", secretKeyRef: {name: "github", key: "token"}}}]
	}
}

_helper: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: cluster-helper
	  namespace: kagent
	spec:
	  components:
	    - name: helper
	      type: kagent/v2alpha1/agent
	      properties:
	        harness: kagent-default
	        template:
	          inline:
	            model:
	              name: default-model-config
	            description: Answers questions about the cluster
	            systemPrompt: |
	              You answer questions about this cluster. Read what you need; never change anything.
	      traits:
	        - type: kagent/v2alpha1/tool-access
	          properties:
	            mcpServers:
	              - name: kagent-tool-server
	                tools: [k8s_get_resources, k8s_describe_resource, k8s_get_events]
	"""#)

"the agent page's cluster helper: kagent's own Harness and default model": test.#ComponentRender & {
	_c:         _helper.spec.components[0]
	definition: "kagent/v2alpha1/agent"
	context: {name: _c.name, namespace: _helper.metadata.namespace}
	parameter: _c.properties
	traits: [{definition: "kagent/v2alpha1/tool-access", parameter: _c.traits[0].properties}]
	expect: output: spec: {
		harnessRef: name: "kagent-default"
		template: inline: {modelConfig: name: "default-model-config", tools: [{mcp: {server: {name: "kagent-tool-server", namespace?: _|_}, requireApproval?: _|_}}]}
	}
}

_notes: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: release-notes
	  namespace: team-a
	spec:
	  components:
	    - name: writer
	      type: kagent/v2alpha1/agent
	      properties:
	        harness: runtime
	        template:
	          inline:
	            model:
	              name: haiku
	            systemPrompt: |
	              You draft release notes from the merged pull requests of team-a's repositories.
	      traits:
	        - type: kagent/v2alpha1/egress
	          properties:
	            destinations:
	              - origin: https://api.github.com
	                credential:
	                  header: Authorization
	                  prefix: "Bearer "
	                  secret:
	                    name: github
	                    key: token
	              - origin: https://*.githubusercontent.com
	"""#)

"the egress page's release notes writer: a credential for one origin, none for the other": test.#TraitRender & {
	_c:         _notes.spec.components[0]
	definition: "kagent/v2alpha1/egress"
	context: {name: _c.name, namespace: _notes.metadata.namespace}
	workload: {apiVersion: "api.kagent.dev/v1alpha3", kind: "Agent", metadata: name: _c.name, spec: {harnessRef: name: "runtime", template: inline: {modelConfig: name: "haiku", systemPrompt: "x"}}}
	parameter: _c.traits[0].properties
	expect: {
		output: spec: egressPolicyRefs: [{name: "writer-egress"}]
		outputs: policy: spec: destinations: [
			{origin: "https://api.github.com", authentication: secretKeyRef: {name: "github", key: "token"}},
			{origin: "https://*.githubusercontent.com", authentication?: _|_},
		]
	}
}

_everything: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: everything
	  namespace: team-a
	spec:
	  components:
	    - name: everything
	      type: webservice
	      properties:
	        image: mcp/everything
	        cmd: ["npx", "@modelcontextprotocol/server-everything", "streamableHttp"]
	        ports:
	          - port: 3001
	            expose: true
	      traits:
	        - type: kagent/v2alpha1/mcp-endpoint
	          properties:
	            description: MCP's reference server, with tools for trying out an agent
	            port: 3001
	"""#)

"the mcp-endpoint page's reference server: a RemoteMCPServer at its Service": test.#TraitRender & {
	_c:         _everything.spec.components[0]
	definition: "kagent/v2alpha1/mcp-endpoint"
	context: {name: _c.name, namespace: _everything.metadata.namespace}
	workload: {apiVersion: "apps/v1", kind: "Deployment", metadata: name: _c.name, spec: template: spec: containers: [{name: _c.name, image: _c.properties.image}]}
	parameter: _c.traits[0].properties
	expect: outputs: "mcp-server": spec: {url: "http://everything.team-a.svc.cluster.local:3001/mcp", protocol: "STREAMABLE_HTTP"}
}
