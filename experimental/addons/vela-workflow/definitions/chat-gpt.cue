import (
	"vela/op"
	"encoding/json"
	"encoding/base64"
)

"chat-gpt": {
	type: "workflow-step"
	annotations: {
		"definition.oam.dev/example-url": "https://raw.githubusercontent.com/kubevela/workflow/main/examples/workflow-run/chat-gpt.yaml"
		"category":                       "External Intergration"
	}
	// Deprecated: the request step with headersFromSecret calls any API, OpenAI's included. Kept for the runs that use it.
	labels: {
		scope:      "WorkflowRun"
		deprecated: "true"
	}
	description: "Sends a prompt to OpenAI's chat completions API. Deprecated: use the request step with a header from a Secret."
}

template: {
	token: op.#Steps & {
		if parameter.token.value != _|_ {
			value: parameter.token.value
		}
		if parameter.token.secretRef != _|_ {
			read: op.#Read & {
				value: {
					apiVersion: "v1"
					kind:       "Secret"
					metadata: {
						name:      parameter.token.secretRef.name
						namespace: context.namespace
					}
				}
			}

			stringValue: op.#ConvertString & {bt: base64.Decode(null, read.value.data[parameter.token.secretRef.key])}
			value: stringValue.str
		}
	}
	http: op.#HTTPDo & {
		method: "POST"
		url:    "https://api.openai.com/v1/chat/completions"
		request: {
			timeout: parameter.timeout
			body: json.Marshal({
				model: parameter.model
				messages: [{
					if parameter.prompt.type == "custom" {
						content: parameter.prompt.content
					}
					if parameter.prompt.type == "diagnose" {
						content: """
You are a professional kubernetes administrator.
Carefully read the provided information, being certain to spell out the diagnosis & reasoning, and don't skip any steps.
Answer in  \(parameter.prompt.lang).
---
\(json.Marshal(parameter.prompt.content))
---
What is wrong with this object and how to fix it?
"""
					}
					if parameter.prompt.type == "audit" {
						content: """
You are a professional kubernetes administrator.
You inspect the object and find out the security misconfigurations and give advice.
Write down the possible problems in bullet points, using the imperative tense.
Remember to write only the most important points and do not write more than a few bullet points.
Answer in  \(parameter.prompt.lang).
---
\(json.Marshal(parameter.prompt.content))
---
What is the secure problem with this object and how to fix it?
"""
					}
					if parameter.prompt.type == "quality-gate" {
						content: """
You are a professional kubernetes administrator.
You inspect the object and find out the security misconfigurations and rate the object. The max score is 100.
Answer with score only.
---
\(json.Marshal(parameter.prompt.content))
---
What is the score of this object?
"""
					}
					role: "user"
				}]
			})
			header: {
				"Content-Type":  "application/json"
				"Authorization": "Bearer \(token.value)"
			}
		}
	}
	response: json.Unmarshal(http.response.body)
	fail: op.#Steps & {
		if http.response.statusCode >= 400 {
			requestFail: op.#Fail & {
				message: "\(http.response.statusCode): failed to request: \(response.error.message)"
			}
		}
	}
	result: response.choices[0].message.content
	log: op.#Log & {
		data: result
	}
	parameter: {
		// +usage=The OpenAI API token, given or read from a Secret
		token: close({
			// +usage=The token itself
			value: string
		}) | close({
			secretRef: {
				// +usage=The Secret's name, in the run's namespace
				name: string
				// +usage=The key holding the token
				key: string
			}
		})
		// +usage=The model name
		model: *"gpt-3.5-turbo" | string
		// +usage=The prompt
		prompt: {
			// +usage=custom sends content as it is; diagnose, audit and quality-gate wrap an object in a question about it
			type: *"custom" | "diagnose" | "audit" | "quality-gate"
			// +usage=The language to answer in
			lang: *"English" | "Chinese"
			// +usage=The prompt, or the object to ask about
			content: string | {...}
		}
		// +usage=How long to wait for the answer
		timeout: *"30s" | string
	}
}
