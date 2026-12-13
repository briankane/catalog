Deprecated: the step still runs for the runs that use it, but a `request` step does the same with any API, OpenAI's
included, and keeps the key in a Secret. The step sends a prompt to OpenAI's chat completions API and puts the answer
in its message.

## Example

What it did, as a `request` step instead, with the key in the Secret `openai`:

```yaml
apiVersion: core.oam.dev/v1alpha1
kind: WorkflowRun
metadata:
  name: ask
  namespace: default
spec:
  workflowSpec:
    steps:
      - name: ask
        type: request
        properties:
          url: https://api.openai.com/v1/chat/completions
          method: POST
          timeout: 60s
          headersFromSecret:
            - header: Authorization
              secret: openai
              key: authorization
          body:
            model: gpt-4o-mini
            messages:
              - role: user
                content: Summarise this release's changes
```

The Secret's `authorization` key holds `Bearer <your key>`.
